local bridge=require('bridge')
local api={}
api.source=[=[
    local preview,properties,skills=__args[0],__args[1],__args[2]
    local world=CS.Lens.Gameplay.Modules.Azur.AzurWorld
    local Player=CS.Azur.Gameplay.PlayerModule
    local Native=CS.Lens.Gameplay.Modules.BigWorld
    -- EntityManager.GetFightObjType decodes the high byte; trial heroes use tag 5.
    -- HeroData.SetConfigIds decodes the configuration from bits 32..55.
    local guid=CS.System.UInt64.Parse(__trial_guid_text)
    assert(world.heroMgr:GetHero(guid)==nil,'Reserved local trial GUID is already present')
    local hero=Player.HeroData(guid)
    local trialId,trialDistance
    local trials=CS.Azur.Gameplay.Table.TDHeroInterimTable.GetInstance(false):GetKeysEnumerator()
    while trials:MoveNext() do
        local key=trials.Current;local row=CS.Azur.Gameplay.Table.TDHeroInterimTable.GetData(key)
        if row.heroId==preview.configId and key~=preview.configId then
            local distance=math.abs(row.level-preview.lv)
            if not trialDistance or distance<trialDistance then trialId=key;trialDistance=distance end
        end
    end
    assert(trialId,'No native trial template exists for this hero')
    hero:SetConfigIds(true,trialId)
    assert(hero.configId==preview.configId,'Native trial configuration normalization failed')
    hero.type=CS.System.Convert.ToUInt32(CS.Protocal.Cs.HeroType.HtTrial)
    assert(hero:GetIsTrialHero(),'Native trial GUID was not recognized')
    hero.lv=preview.lv;hero.heroRank=preview.heroRank;hero.heroGrade=preview.heroGrade
    hero.playerId=world.playerMgr.myPlayerId
    hero.systemSkillLevel=preview.systemSkillLevel;hero.runeIds=preview.runeIds
    __BUILD_PROFILE__
    local it=properties:GetEnumerator()
    while it:MoveNext() do
        local pair=it.Current
        local attr=Native.AttrInfo()
        attr.id=pair.Key;attr.baseValue=pair.Value;attr.extraValue=0;attr.percent=0
        hero.attrInfoDic:Add(pair.Key,attr)
        hero.displayAttrInfoDic:Add(pair.Key,attr)
    end
    local row=CS.Azur.Gameplay.Table.TDHeroTable.GetData(hero.configId)
    local infoType=hero.skillInfoDic:GetType():GetGenericArguments()[1]
    local slotBySkill={}
    slotBySkill[row.attackSkill]=1
    for _,map in ipairs({row.skillList,row.aerialSkillList}) do
        local it=map:GetEnumerator()
        while it:MoveNext() do slotBySkill[it.Current.Value]=it.Current.Key end
    end
    local function addSkill(id,level,slot)
        if id<=0 then return end
        local skill
        if hero.skillInfoDic:ContainsKey(id) then skill=hero.skillInfoDic[id]
        else skill=CS.System.Activator.CreateInstance(infoType) end
        skill.skillId=id;skill.level=math.max(level,1)
        hero.skillInfoDic[id]=skill;hero.skillDic[id]=math.max(level,1)
    end
    local skillIterator=skills:GetEnumerator()
    while skillIterator:MoveNext() do
        local value=skillIterator.Current.Value
        if not rankSkills[value.skillId] or allowedRankSkills[value.skillId] then addSkill(value.skillId,value.skillLevel,slotBySkill[value.skillId]) end
    end
    for id,slot in pairs(slotBySkill) do
        addSkill(id,hero.skillDic:ContainsKey(id) and hero.skillDic[id] or 1,slot)
    end
    for _,list in ipairs({row.passiveSkillList,row.backupSkillList}) do
        for index=0,list.Count-1 do
            local id=list[index]
            if (not rankSkills[id]or allowedRankSkills[id])and not hero.skillInfoDic:ContainsKey(id) then addSkill(id,1,slotBySkill[id]) end
        end
    end
    for i=0,gradeEffect.gradeSkill.Count-1 do addSkill(gradeEffect.gradeSkill[i],1)end
    local switches=gradeEffect.switchSkill:GetEnumerator()
    while switches:MoveNext()do local pair=switches.Current;local slot=slotBySkill[pair.Key]
        if slot then slotBySkill[pair.Key]=nil;slotBySkill[pair.Value]=slot end
        hero.skillInfoDic:Remove(pair.Key);hero.skillDic:Remove(pair.Key);addSkill(pair.Value,1,slot)
    end
    local required={}
    local slotRows={}
    for id,slot in pairs(slotBySkill) do required[slot]=true;slotRows[#slotRows+1]=id..','..slot end
    for _,slot in ipairs({1,2,3,4,101}) do assert(required[slot],'Missing native skill slot '..slot) end
    assert(properties:ContainsKey(5) and properties[5]>0,'Native HP attribute is unavailable')
    local maxHp=math.max(1,math.floor(properties[5]))
    local entity=world.service.entity
    local cache=entity:GetType():GetField('m_SyncBlockDatas',36):GetValue(entity)
    assert(not cache:ContainsKey(guid),'Reserved trial battle cache already exists')
    local block=__args[3]
    block.hp=maxHp
    local store=world.playerMgr.myPlayerData.heroData.heroDic
    store:Add(guid,hero)
    local inserted=false
    local ok,champion=pcall(function()
        local entries=world.AccessoryMgr:getHeroSubSkillEntry(guid,0,false)
        for i=0,entries.Count-1 do local e=entries[i]
            if not e.bLock and e.skillLv>0 then
                local entry=CS.Azur.Gameplay.Table.TDSkillEntryTable.GetData(e.skillEntryId)
                if entry.id>0 and entry.skillId>0 then addSkill(entry.skillId,e.skillLv);hero.ornamentSkillDic[entry.skillId]=hero.skillInfoDic[entry.skillId];hero.skillInfoDic:Remove(entry.skillId);hero.skillDic:Remove(entry.skillId)end
            end
        end
        cache:Add(guid,block);inserted=true
        return Player.HeroHelper.GetChampionFormationData(hero,hero.configId)
    end)
    if inserted then cache:Remove(guid) end
    store:Remove(guid)
    assert(ok,tostring(champion))
    assert(champion.hp==maxHp and champion.attrs.Count>0 and champion.skillLevel.Count>0,'Native trial birth data is incomplete')
    local state=__AZML_TRIAL_PARTY
    assert(__preserve_transaction or not (state and state.transaction),'Restore the existing character before preparing another')
    if not state then state={active=false} end
    state.prepared={hero=hero,champion=champion,preview=preview,block=block,cache=cache,attack=0}
    for id,slot in pairs(slotBySkill)do if slot==1 then state.prepared.attack=id end end
    __AZML_TRIAL_PARTY=state
    return 'PROFILE_READY config='..hero.configId..' level='..hero.lv..' rank='..hero.heroRank..' grade='..hero.heroGrade..' equipment='..hero.accessoryGuidList.Count..' attrs='..champion.attrs.Count..' skills='..champion.skillLevel.Count..' hp='..champion.hp..' trial='..tostring(hero:GetIsTrialHero()),hero,champion,table.concat(slotRows,';')
]=]
api.source=api.source:gsub('__BUILD_PROFILE__',function()return require('build_profile')end)
function api.prepare(ctx,config,level,preserveTransaction)
    assert(math.type(level)=='integer'and level>=1 and level<=100,'Trial hero level must be between 1 and 100')
    local game=ctx.game
    local environment=bridge.environment(game)
    local world=assert(game.find('Lens.Gameplay.Modules.Azur','AzurWorld'))
    local manager=game.invoke(world,'get_heroMgr',{})
    local preview=game.new(assert(game.find('Azur.Gameplay.PlayerModule','HeroPreviewData')), {})
    game.set(preview,'configId',config)
    game.invoke(manager,'InitHeroPreviewDataAll',{'Azur.Gameplay.PlayerModule.HeroPreviewData','System.Boolean'},preview,false)
    local spec=game.trial_loadout or require('loadout').read(ctx.setting,ctx.setting('slot',0))
    local maxRank=game.invoke(manager,'GetHeroMaxRank',{'System.Int32'},config)
    assert(math.type(maxRank)=='integer'and maxRank>=0 and maxRank<=12 and spec.rank>=0 and spec.rank<=maxRank,'Invalid native trial rank')
    game.set(preview,'lv',level);game.set(preview,'heroRank',spec.rank);game.set(preview,'heroGrade',spec.grade)
    coroutine.yield()
    local properties=game.invoke(manager,'GetHeroConfigProperty',{'Azur.Gameplay.PlayerModule.HeroPreviewData','System.Int32','System.Int32'},preview,level,spec.rank)
    local gifts=game.invoke(manager,'GetHeroStarGiftByHeroIdAndRank',{'System.Int32','System.Int32','System.Collections.Generic.List<System.Int32>'},config,spec.rank,game.get(preview,'runeIds'))
    local skills=game.invoke(manager,'GetHeroAllSystemSkills',{'Azur.Gameplay.PlayerModule.HeroPreviewData'},preview)
    coroutine.yield()
    local identity=bridge.execute(game,environment,'local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld;return w.playerMgr.myPlayerId,w.playerMgr.myPlayerData:GetFormationHero().createData.heroGuid','@AZML/player-identity')
    local playerId=assert(identity[1],'Local player identity is unavailable')
    assert(math.type(playerId)=='integer' and playerId>0 and playerId<=0xffffffff,'Invalid local player identity')
    assert((identity[2] & 0xffffffff)==playerId,'Native hero GUID owner layout differs from this adapter')
    local guidText=string.format('%u',(5 << 56) | (config << 32) | playerId)
    local source="local __trial_guid_text='"..guidText.."';local __native_max_rank="..maxRank..";local __preserve_transaction="..tostring(preserveTransaction==true)..";local __requested_slot="..ctx.setting('slot',-1)..";local __loadout="..require('loadout').literal(spec)..";\n"..api.source
    local activator=assert(game.find('System','Activator'))
    local blockType=assert(game.find('Azur.Gameplay.World.Service','EntitySyncBlock'))
    local block=game.invoke(activator,'CreateInstance',{'System.Type'},game.reflection_type(blockType))
    local health=game.invoke(properties,'get_Item',{'System.Int32'},5)
    assert(health and health>0,'Native HP property is unavailable')
    game.set(block,'hasHp',true);game.set(block,'hp',math.floor(health))
    game.set(block,'hasSp',true);game.set(block,'sp',0)
    local gearManager=game.invoke(world,'get_AccessoryMgr',{})
    local result=bridge.execute(game,environment,source,'@AZML/build-local-trial',{preview,properties,skills,block,gifts,game.get(gearManager,'accessoryMap')})
    local skillDictionary=game.get(result[2],'skillInfoDic')
    local setter
    for _,method in ipairs(game.methods(skillDictionary)) do
        if method.name=='set_Item' and method.params[1]=='System.Int32' then setter=method.params;break end
    end
    assert(setter,'Native skill dictionary setter is unavailable')
    local count=0
    for id,slot in result[4]:gmatch('(%d+),(%d+)') do
        id=tonumber(id);slot=tonumber(slot)
        local skill=game.invoke(skillDictionary,'get_Item',{'System.Int32'},id)
        game.set(skill,'skillSlot',slot)
        assert(game.get(skill,'skillSlot')==slot,'Native skill slot write did not round-trip')
        game.invoke(skillDictionary,'set_Item',setter,id,skill)
        count=count+1;if count%4==0 then coroutine.yield() end
    end
    result[1]=result[1]..' bound_slots='..count
    ctx.write_state('prepared.txt',result[1] or 'No profile report returned')
    ctx.log(result[1] or 'No profile report returned')
    return result
end
return api
