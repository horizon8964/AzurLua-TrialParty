local bridge=require('bridge')
local syncGuard=require('sync_guard')
local api={}
local function execute(ctx,source)
 return bridge.execute(ctx.game,bridge.environment(ctx.game),source,'@AZML/owned-role-adapter')
end
function api.refresh(ctx,adapter)
 ctx.game.invoke(adapter,'RefreshFormationData',{'System.Boolean'},true)
 ctx.game.invoke(adapter,'RefreshFormation',{'System.Action','System.Boolean'},nil,true)
end
function api.switch(ctx,adapter,index)
 ctx.game.invoke_on(assert(ctx.game.find('Azur.Gameplay.PlayerModule','PlayerUnitAdapter')),adapter,'SwitchFormationMainControlIndex',{'System.Int32','System.Boolean','System.Boolean','System.Boolean','Azur.Gameplay.PlayerModule.ESwitchSource'},index,true,true,true,0)
end
function api.begin(ctx,slot)
 assert(math.type(slot)=='integer' and slot>=-1 and slot<=3,'Invalid party position')
 local rows=execute(ctx,'local requested='..slot..';local batchMain='..tostring(ctx.game.trial_original_slot or 'nil')..';\n'..[=[
  local state=assert(__AZML_TRIAL_PARTY,'Prepare a character profile first')
  assert(not state.transaction,'Restore the previous character first')
  local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
  local pd=w.playerMgr.myPlayerData;local fm=w.formationMgr
  assert(not fm:GetFormationIsTemporary(),'Finish the native temporary team first')
  local slot=requested<0 and pd.formationMainControlIndex or requested
  local kind=fm:GetCurFormationType()
  local formation=fm:GetFormation(kind,fm:GetUsingTeamIndex(kind))
  assert(slot<fm:GetAllPosData(kind,fm:GetUsingTeamIndex(kind)).Count,'This party position is locked')
  local guid=formation.posData[slot]
  assert(guid~=0,'Select a party position containing an owned character')
  local original=w.heroMgr:GetHero(guid)
  assert(original and original:GetIsNormalHero(),'This position needs an owned character')
  local replacement=state.prepared.hero
  local syncFields={'heroExp','favorabilityExp','favorabilityLevel','storeFavorRewards','dailyGiftNum','rankReward','charKiboState','furnitures'}
  for _,field in ipairs(syncFields) do replacement[field]=original[field] end
  replacement.petId=original.petId
  local seeds={lv=replacement.lv,heroRank=replacement.heroRank,heroStar=replacement.heroStar,heroGrade=replacement.heroGrade}
  local s={pd=pd,world=w.Instance,worldId=w.Instance.CurWorldId,formation=formation,slot=slot,guid=guid,
   original=original,replacement=replacement,targetConfig=replacement.configId,targetLevel=replacement.lv,originalConfig=original.configId,
   formationType=kind,formationIndex=fm:GetUsingTeamIndex(kind),targetAttack=state.prepared.attack or CS.Azur.Gameplay.Table.TDHeroTable.GetData(replacement.configId).attackSkill,
   originalMain=batchMain or pd.formationMainControlIndex,originalMainGuid=formation.posData[batchMain or pd.formationMainControlIndex],store=pd.heroData.heroDic,adapter=w.playerMgr.myPlayerUnitAdapter,
   syncFields=syncFields,seeds=seeds}
  state.transaction=s
  replacement.guid=guid;replacement.type=original.type;replacement.serverConfigId=original.serverConfigId;replacement.playerId=original.playerId
  s.store[guid]=replacement;s.installed=true
  return s.adapter,s.originalMain,s.slot,pd
 ]=])
 ctx.game.invoke(rows[4],'RecordPosAndRotByControllingEnt',{})
 api.refresh(ctx,rows[1])
 return rows[1],rows[2],rows[3]
end
function api.poll(ctx)
 local rows=execute(ctx,[=[
  local state=__AZML_TRIAL_PARTY;local s=state and state.transaction
  if not s then return 'idle',0 end
  local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
  if w.Instance~=s.world or w.Instance.CurWorldId~=s.worldId or w.playerMgr.myPlayerData~=s.pd then return 'scene_changed',0 end
  local fm=w.formationMgr;local kind=fm:GetCurFormationType()
  local current=fm:GetFormation(kind,fm:GetUsingTeamIndex(kind))
  if kind~=s.formationType or fm:GetUsingTeamIndex(kind)~=s.formationIndex or current.posData[s.slot]~=s.guid then return 'team_changed',0,'party_key_or_source_guid_changed' end
  s.formation=current
  local store=s.pd.heroData.heroDic
  if not store:ContainsKey(s.guid) then return 'data_changed',0,'source_missing' end
  local live=store[s.guid]
  local sameObject=CS.System.Object.ReferenceEquals(live,s.replacement)
  if sameObject and live.configId==s.targetConfig then s.store=store end
  local fh=s.pd.formationHeroes[s.slot]
  return 'check_entity',fh and fh.heroEntityId or 0,fh,s.pd.formationMainControlIndex==s.slot and fh and s.pd.mainControlEntityId==fh.heroEntityId,s.targetConfig,live.configId,s.originalConfig,sameObject,live.lv,s.targetAttack
 ]=])
 if rows[1]~='check_entity' then return rows end
 local decision=syncGuard.classify(rows[6],rows[7],rows[5],rows[8])
 if decision~='stable' then return {decision,rows[2],'live_config='..rows[6]..' original_config='..rows[7]..' target_config='..rows[5]..' same_object='..tostring(rows[8])..' live_level='..rows[9]} end
 if not rows[3] or rows[2]<=0 then return {'creating',rows[2],'formation_entity_pending'} end
 local handle=ctx.game.invoke(rows[3],'GetHeroEntity',{})
 if not handle or not ctx.game.invoke(handle,'IsValid',{}) then return {'creating',rows[2],'entity_handle_invalid'} end
 local entity=ctx.game.invoke(handle,'get_entity',{})
 local data=ctx.game.get(entity,'data')
 local actualConfig=ctx.game.invoke(data,'get_configId',{})
 if actualConfig~=rows[5] then return {'creating',rows[2],'entity_config='..actualConfig..' target_config='..rows[5]} end
 local skills=ctx.game.invoke(data,'get_skillProperty',{})
 local attack=skills and ctx.game.invoke(skills,'get_attackSkillId',{}) or 0
 local evade=skills and ctx.game.invoke(skills,'get_evadeSkillId',{}) or 0
 local ultra=skills and ctx.game.invoke(skills,'get_ultraSkillId',{}) or 0
 if attack<=0 or attack~=rows[10] or evade<=0 or ultra<=0 then return {'skills_pending',rows[2],'attack='..attack..' expected='..rows[10]..' evade='..evade..' ultra='..ultra} end
 return {rows[4] and 'active' or 'entity_ready',rows[2],attack,evade,ultra}
end
function api.capture_sync(ctx)
 local rows=execute(ctx,[=[
  local s=assert(__AZML_TRIAL_PARTY and __AZML_TRIAL_PARTY.transaction,'No character transaction')
  local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
  assert(w.Instance==s.world and w.Instance.CurWorldId==s.worldId and w.playerMgr.myPlayerData==s.pd,'World changed during data synchronization')
  local fm=w.formationMgr;local kind=fm:GetCurFormationType()
  assert(kind==s.formationType and fm:GetUsingTeamIndex(kind)==s.formationIndex,'Party changed during data synchronization')
  local formation=fm:GetFormation(kind,s.formationIndex)
  assert(formation.posData[s.slot]==s.guid,'Source member left the selected position')
  local store=s.pd.heroData.heroDic
  local live=assert(store[s.guid],'Source member data is unavailable')
  assert(live.configId==s.originalConfig and live:GetIsNormalHero(),'Unexpected source character configuration')
  s.original=live;s.originalConfig=live.configId;s.store=store;s.installed=false;s.formation=formation
  local fh=s.pd.formationHeroes[s.slot]
  local controlled=s.pd.formationMainControlIndex==s.slot and fh and s.pd.mainControlEntityId==fh.heroEntityId
  return s.targetConfig,s.targetLevel,controlled,live.lv
 ]=])
 ctx.log('SOURCE_SYNC captured authoritative level='..tostring(rows[4])..' local config='..rows[1])
 return rows
end
function api.rebind(ctx)
 local rows=execute(ctx,[=[
  local state=assert(__AZML_TRIAL_PARTY);local s=assert(state.transaction)
  local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
  assert(w.Instance==s.world and w.Instance.CurWorldId==s.worldId and w.playerMgr.myPlayerData==s.pd,'World changed while rebuilding local configuration')
  local fm=w.formationMgr;local kind=fm:GetCurFormationType()
  assert(kind==s.formationType and fm:GetUsingTeamIndex(kind)==s.formationIndex,'Party changed while rebuilding local configuration')
  local formation=fm:GetFormation(kind,s.formationIndex)
  assert(formation.posData[s.slot]==s.guid,'Source member left the selected position')
  local store=s.pd.heroData.heroDic;local live=assert(store[s.guid])
  assert(live.configId==s.originalConfig and live:GetIsNormalHero(),'Source configuration changed again')
  s.original=live;s.store=store;s.formation=formation
  local replacement=state.prepared.hero
  for _,field in ipairs(s.syncFields) do replacement[field]=live[field] end
  replacement.petId=live.petId;replacement.guid=s.guid;replacement.type=live.type
  replacement.serverConfigId=live.serverConfigId;replacement.playerId=live.playerId
  s.seeds={lv=replacement.lv,heroRank=replacement.heroRank,heroStar=replacement.heroStar,heroGrade=replacement.heroGrade}
  s.replacement=replacement;store[s.guid]=replacement;s.installed=true
  local fh=s.pd.formationHeroes[s.slot]
  return s.pd.heroData,replacement,s.adapter,s.slot,fh
 ]=])
 ctx.game.invoke(rows[1],'SyncHeroDataToEntity',{'Azur.Gameplay.PlayerModule.HeroData'},rows[2])
 return rows[3],rows[4]
end
function api.rebuild_entity(ctx)
 local rows=execute(ctx,'local s=assert(__AZML_TRIAL_PARTY.transaction);return s.adapter,s.pd')
 ctx.game.invoke(rows[2],'RecordPosAndRotByControllingEnt',{})
 api.refresh(ctx,rows[1])
end
function api.is_controlling(ctx)
 return execute(ctx,[=[local s=__AZML_TRIAL_PARTY and __AZML_TRIAL_PARTY.transaction
  if not s then return false end
  local fh=s.pd.formationHeroes[s.slot]
  return fh~=nil and s.pd.formationMainControlIndex==s.slot and s.pd.mainControlEntityId==fh.heroEntityId]=])[1]==true
end
function api.is_selected(ctx)
 return execute(ctx,[=[local s=__AZML_TRIAL_PARTY and __AZML_TRIAL_PARTY.transaction
  return s~=nil and s.pd.formationMainControlIndex==s.slot]=])[1]==true
end
function api.restore(ctx)
 local rows=execute(ctx,[=[
  local state=__AZML_TRIAL_PARTY;local s=state and state.transaction
  if not s then return nil end
  local store=s.pd.heroData.heroDic
  if store:ContainsKey(s.guid) then
   local live=store[s.guid]
   if s.installed and CS.System.Object.ReferenceEquals(live,s.replacement) and live.configId==s.targetConfig then
    for _,field in ipairs(s.syncFields) do s.original[field]=s.replacement[field] end
    for field,seed in pairs(s.seeds) do if s.replacement[field]~=seed then s.original[field]=s.replacement[field] end end
    store[s.guid]=s.original
   else
    -- A full game synchronization can mutate our installed object in place.
    -- Its authoritative values supersede the pre-combat backup.
    s.original=live;s.originalConfig=live.configId
   end
  end
  s.store=store;s.installed=false
  local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
  local same=w.Instance==s.world and w.Instance.CurWorldId==s.worldId and w.playerMgr.myPlayerData==s.pd
  local activeSlot=-1;local desired=s.pd.formationMainControlIndex
  if same then
   local fm=w.formationMgr;local kind=fm:GetCurFormationType()
   local formation=fm:GetFormation(kind,fm:GetUsingTeamIndex(kind))
   for slot=0,formation.posData.Count-1 do if formation.posData[slot]==s.guid then activeSlot=slot;break end end
   if formation==s.formation and formation.posData[s.originalMain]==s.originalMainGuid then desired=s.originalMain end
  end
  return s.adapter,desired,same,s.refreshed,activeSlot,s.originalConfig,activeSlot>=0 and s.pd.formationHeroes[activeSlot] or nil,s.pd
 ]=])
 if not rows[1] then execute(ctx,require('loadout').cleanup_source..'\n__AZML_TRIAL_PARTY=nil');return true,'No live character replacement' end
 if rows[3] then
  if not rows[4] then
   ctx.game.invoke(rows[8],'RecordPosAndRotByControllingEnt',{})
   api.refresh(ctx,rows[1])
   execute(ctx,'__AZML_TRIAL_PARTY.transaction.refreshed=true')
  end
  local fh=rows[7]
  if fh then
   local h=ctx.game.invoke(fh,'GetHeroEntity',{})
   if not h or not ctx.game.invoke(h,'IsValid',{}) then return false,'Waiting for original character entity' end
   local entity=ctx.game.invoke(h,'get_entity',{})
   if ctx.game.invoke(ctx.game.get(entity,'data'),'get_configId',{})~=rows[6] then return false,'Waiting for original character configuration' end
  end
  api.switch(ctx,rows[1],rows[2])
  local confirmed=execute(ctx,'local s=__AZML_TRIAL_PARTY.transaction;local p=s.pd;local fh=p.formationHeroes['..rows[2]..'];return p.formationMainControlIndex=='..rows[2]..' and fh~=nil and p.mainControlEntityId==fh.heroEntityId')
  if not confirmed[1] then return false,'Waiting for original main control entity' end
 end
 local ok,err=pcall(function() require('ui').refresh(ctx,true);require('ui').reset(ctx) end)
 if not ok then ctx.log('UI restoration deferred: '..tostring(err)) end
 execute(ctx,require('loadout').cleanup_source..'\n__AZML_TRIAL_PARTY=nil')
 return true,'Original party character and control restored'
end
return api
