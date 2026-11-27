-- Executed in the game's Lua environment before constructing entity birth data.
return [=[
 local T=CS.Azur.Gameplay.Table
 local spec=__loadout
 local state=__AZML_TRIAL_PARTY or {active=false}
 assert(__preserve_transaction or not state.transaction,'Restore the existing character first')
 __AZML_TRIAL_PARTY=state
 local gradeRow
 assert(spec.rank>=0 and spec.rank<=__native_max_rank,'The selected rank exceeds the native hero limit')
 local rankSkills,allowedRankSkills={},{}
 local it=T.TDHeroRankTable.GetInstance(false):GetKeysEnumerator()
 local rankAttrs={}
 while it:MoveNext()do local r=T.TDHeroRankTable.GetData(it.Current)
  if r.heroId==preview.configId then
   -- Each row describes the reward for crossing this rank's breakthrough.
   if r.rank<spec.rank then for id,value in tostring(r.attribute):gmatch('(%d+)#([%d%.%-]+)')do id=tonumber(id);rankAttrs[id]=(rankAttrs[id]or 0)+tonumber(value)end end
   for i=0,r.skill.Count-1 do local id=r.skill[i];rankSkills[id]=true;if r.rank<=spec.rank then allowedRankSkills[id]=true end end
  end
 end
 it=T.TDHeroGradeTable.GetInstance(false):GetKeysEnumerator();local gradeAttrs={}
 while it:MoveNext()do local r=T.TDHeroGradeTable.GetData(it.Current)
  if r.heroId==preview.configId then
   if r.grade==spec.grade then gradeRow=r end
   if r.grade<=spec.grade then for i=0,r.mainAttr.Count-1 do local a=r.mainAttr[i];if a.Count>=2 then gradeAttrs[a[0]]=(gradeAttrs[a[0]]or 0)+a[1]end end end
  end
 end
 assert(gradeRow,'The selected grade is absent from local tables')
 -- Level is independently retained for compatibility with existing trial builds.
 local function merge(values)
  if not values then return end
  local iterator=values:GetEnumerator();while iterator:MoveNext()do local p=iterator.Current;properties[p.Key]=(properties:ContainsKey(p.Key)and properties[p.Key]or 0)+p.Value end
 end
 local function mergeLua(values)for id,value in pairs(values)do properties[id]=(properties:ContainsKey(id)and properties[id]or 0)+value end end
 mergeLua(rankAttrs);mergeLua(gradeAttrs);merge(__args[4])
 local world=CS.Lens.Gameplay.Modules.Azur.AzurWorld
 local tx=state.transaction;local original=tx and tx.original
 if not original then
  local f=world.formationMgr;local kind=f:GetCurFormationType();local formation=f:GetFormation(kind,f:GetUsingTeamIndex(kind))
  local slot=__requested_slot<0 and world.playerMgr.myPlayerData.formationMainControlIndex or __requested_slot
  original=assert(world.heroMgr:GetHero(formation.posData[slot]),'Source member is unavailable')
 end
 local manager=world.AccessoryMgr;local map=__args[5]
 local listType=typeof(Player.HeroData):GetField('accessoryGuidList',60).FieldType
 local equipment=CS.System.Activator.CreateInstance(listType)
 if spec.mode=='inherit' then
  if original.accessoryGuidList then for i=0,original.accessoryGuidList.Count-1 do local id=original.accessoryGuidList[i];if id>0 then assert(map:ContainsKey(id),'Source equipment is unavailable');equipment:Add(id)end end end
 elseif spec.mode=='custom' then
  state.localEquipment=state.localEquipment or {}
  local itemType=map:GetType():GetGenericArguments()[1]
  for i,e in ipairs(spec.equipment)do if e.config>0 then
   local row=T.TDAccessoryTable.GetData(e.config)
   assert(row.id==e.config and row.rarity>0 and row.type==i,'Equipment configuration does not match its slot')
   local id=e.guid;local item
   if id>0 then
    assert(id<2000000000 and map:ContainsKey(id),'Owned equipment is no longer available')
    item=map[id];assert(not item.del and item.accessoryId==e.config,'Owned equipment changed; select it again')
   else
    assert(e.level<=manager:getAccessoryMaxLevel(e.config),'Equipment level exceeds its native cap')
    id=2000000000+math.max(__requested_slot,0)*16+i
    local record=state.localEquipment[i]
    if record then
     assert(record.map==map and map:ContainsKey(id)and CS.System.Object.ReferenceEquals(map[id],record.item),'Local equipment reservation changed')
     item=record.item;assert(item.accessoryId==e.config and item.level==e.level and item.quality==e.quality,'Restore before changing the local equipment build')
    else
     assert(not map:ContainsKey(id),'Local equipment ID is already in use')
     item=CS.System.Activator.CreateInstance(itemType)
     item.guid=id;item.accessoryId=e.config;item.rarity=row.rarity;item.group=row.mainAttr;item.level=e.level;item.quality=CS.System.Convert.ToUInt32(e.quality);item.grade=0
     map:Add(id,item);state.localEquipment[i]={map=map,guid=id,item=item}
    end
   end
   equipment:Add(id)
  end end
 end
 hero.accessoryGuidList=equipment
 merge(manager:getAccessoryListAttDic(equipment))
 local gradeEffect=T.TDHeroGradeEffectTable.GetData(preview.configId*100+spec.grade)
 assert(gradeEffect.heroId==preview.configId,'Local grade effect data is unavailable')
]=]
