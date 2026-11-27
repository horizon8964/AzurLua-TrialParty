local bridge=require('bridge')
local api={}
local function quote(text)
    return '"'..text:gsub('[%z\1-\31\\"]',function(ch)
        if ch=='"' or ch=='\\' then return '\\'..ch end
        return string.format('\\u%04x',string.byte(ch))
    end)..'"'
end
function api.generate(ctx)
    local game=ctx.game
    local result=bridge.execute(game,bridge.environment(game),[=[
        local world=CS.Lens.Gameplay.Modules.Azur.AzurWorld
        local transactions={}
        for slot=-1,2 do
            local state=slot<0 and __AZML_TRIAL_PARTY or rawget(_G,'__AZML_TRIAL_PARTY_SLOT_'..slot)
            local tx=state and state.transaction
            if tx and world.Instance==tx.world and world.playerMgr.myPlayerData==tx.pd then transactions[tx.guid]=tx end
        end
        local owned={};local iterator=world.heroMgr:GetNormalHero():GetEnumerator()
        while iterator:MoveNext() do
            local hero=iterator.Current.Value;local tx=transactions[hero.guid]
            if tx and world.Instance==tx.world and world.playerMgr.myPlayerData==tx.pd and hero.guid==tx.guid and CS.System.Object.ReferenceEquals(hero,tx.replacement) then hero=tx.original end
            owned[hero.configId]=true
        end
        local ids=CS.Azur.Gameplay.Table.TDHeroTable.GetAllHeroList();local rows={}
        for index=0,ids.Count-1 do
            local id=ids[index];local data=CS.Azur.Gameplay.Table.TDHeroTable.GetData(id)
            local name=tostring(data.name)
            if name=='' then name=data.englishName end
            name=name:gsub('[\r\n\t]',' '):gsub(': %-?%d+$','')
            rows[#rows+1]=id..'\t'..(owned[id] and '1' or '0')..'\t'..name
        end
        return table.concat(rows,'\n')
    ]=],'@AZML/hero-catalog')
    local heroes={}
    for row in (result[1] or ''):gmatch('[^\r\n]+') do
        local id,owned,name=row:match('^(%d+)\t([01])\t(.*)$')
        if id then heroes[#heroes+1]='{"id":'..id..',"owned":'..(owned=='1' and 'true' or 'false')..',"name":'..quote(name)..'}' end
    end
    assert(#heroes>0,'The native hero catalog is not initialized')
    ctx.write_state('catalog.json','{"schema":1,"heroes":['..table.concat(heroes,',')..']}')
    return #heroes
end
function api.roster(ctx)
    local g=ctx.game
    local rows=bridge.execute(g,bridge.environment(g),[=[
        local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
        local fm=w.formationMgr;local kind=fm:GetCurFormationType()
        local formation=fm:GetFormation(kind,fm:GetUsingTeamIndex(kind))
        local count=fm:GetAllPosData(kind,fm:GetUsingTeamIndex(kind)).Count
        local transactions={}
        for slot=-1,2 do
            local state=slot<0 and __AZML_TRIAL_PARTY or rawget(_G,'__AZML_TRIAL_PARTY_SLOT_'..slot)
            local tx=state and state.transaction
            if tx and w.Instance==tx.world and w.playerMgr.myPlayerData==tx.pd then transactions[tx.guid]=tx end
        end
        local rows={}
        for slot=0,count-1 do
            local guid=formation.posData[slot]
            if guid~=0 then
                local hero=w.heroMgr:GetHero(guid);local tx=transactions[guid]
                if tx and w.Instance==tx.world and w.playerMgr.myPlayerData==tx.pd and guid==tx.guid and CS.System.Object.ReferenceEquals(hero,tx.replacement) then hero=tx.original end
                if hero and hero:GetIsNormalHero() then
                    local name=tostring(CS.Azur.Gameplay.Table.TDHeroTable.GetData(hero.configId).name):gsub(': %-?%d+$','')
                    rows[#rows+1]=slot..'\t'..hero.configId..'\t'..name
                end
            end
        end
        return table.concat(rows,'\n'),w.playerMgr.myPlayerData.formationMainControlIndex
    ]=],'@AZML/owned-party-positions')
    local items={}
    for line in (rows[1] or ''):gmatch('[^\r\n]+') do
        local slot,id,name=line:match('^(%d+)\t(%d+)\t(.*)$')
        if slot then items[#items+1]='{"slot":'..slot..',"id":'..id..',"name":'..quote(name)..'}' end
    end
    ctx.write_state('roster.json','{"schema":1,"current_slot":'..(rows[2] or 0)..',"slots":['..table.concat(items,',')..']}')
end
return api
