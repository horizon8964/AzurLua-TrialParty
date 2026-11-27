return function()
local bridge=require('bridge')
local mod={manages_status=true}
local worker,started,elapsed
function mod.on_start(ctx)
 worker=nil;started=false;elapsed=0
 ctx.report('waiting_world','等待大世界与主控实体就绪')
end
local function world_ready(ctx)
 if ctx.world_ready and not ctx.world_ready()then return false end
 local w=ctx.game.find('Lens.Gameplay.Modules.Azur','AzurWorld')
 if not w or not ctx.game.invoke(w,'get_WorldCreated',{}) then return false end
 local instance=ctx.game.invoke(w,'get_Instance',{})
 if not instance or not ctx.game.invoke(instance,'get_inGame',{}) then return false end
 local rows=bridge.execute(ctx.game,bridge.environment(ctx.game),[=[
  local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
  return w.playerMgr~=nil and w.playerMgr.myPlayerData~=nil and w.playerMgr.myPlayerData.mainControlEntityId>0
 ]=],'@AZML/world-ready')
 return rows[1]==true
end
local party=require('party')
local phase,revision,actionTime,pollTime,adapter,target,selected,problem,keyWasDown
local rosterElapsed,catalogElapsed=0,0
local recoveryWasMain,recoveryRebuilt=false,false
local function refresh_ui(ctx,force)
 local ok,err=pcall(function() require('ui').refresh(ctx,force) end)
 if not ok then ctx.log('UI refresh deferred: '..tostring(err)) end
end
local function report(ctx,state,message) phase=state;ctx.report(state,message);ctx.log('STATE '..state..' '..message) end
local function restore(ctx)
 local ok,message=party.restore(ctx)
 if ok then adapter=nil;report(ctx,'ready','原角色已还原，可继续选择角色')
 else report(ctx,'restoring',message) end
 return ok
end
local function begin(ctx)
 target=ctx.setting('slot',-1);selected=ctx.setting('hero_id',101003)
 local level=ctx.setting('level',40)
 assert(math.type(selected)=='integer' and math.type(level)=='integer' and level>=1 and level<=100,'Invalid hero ID or level (1-100)')
 actionTime=0
 worker=coroutine.create(function()
  require('builder').prepare(ctx,selected,level)
  adapter,_,target=party.begin(ctx,target)
  report(ctx,'creating','正在通过原生编队流程创建试用角色')
 end)
 report(ctx,'preparing','正在生成原生试用属性和技能')
end
local function synchronize(ctx,detail)
 actionTime=0;recoveryRebuilt=false
 worker=coroutine.create(function()
  local source=party.capture_sync(ctx)
  recoveryWasMain=source[3]==true
  require('builder').prepare(ctx,source[1],source[2],true)
  adapter,target=party.rebind(ctx)
  ctx.log('SOURCE_SYNC rebound local profile without replacing the actor')
  report(ctx,'recovering','已补回试用配置，等待战斗状态就绪')
 end)
 ctx.log('SOURCE_SYNC detected '..tostring(detail))
 report(ctx,'syncing','同步原角色数据并保持试用角色')
end
local original_start=mod.on_start
function mod.on_start(ctx)
 original_start(ctx);phase='waiting_world';revision=ctx.setting('revision','');actionTime=0;pollTime=0
 adapter=nil;problem=nil;keyWasDown=false
 rosterElapsed=0;catalogElapsed=0
 recoveryWasMain=false;recoveryRebuilt=false
 require('ui').reset(ctx)
 assert(ctx.game.invoke_on and ctx.game.reflection_type,'This mod needs AzurLuaHost 0.2.1 or later')
end
function mod.on_tick(ctx,dt)
 rosterElapsed=rosterElapsed+math.min(dt,1);catalogElapsed=catalogElapsed+math.min(dt,1)
 if started and (phase=='syncing' or phase=='recovering' or phase=='preparing' or phase=='creating' or phase=='switching') then
  local down=ctx.key_down(0x77);local pressed=down and not keyWasDown;keyWasDown=down
  local current=ctx.setting('revision','')
  if pressed or (current~=revision and ctx.setting('action','')=='restore') then
   revision=current;worker=nil;restore(ctx);return
  end
 end
 if not started then
  elapsed=elapsed+dt;if elapsed<1 then return end;elapsed=0
  local ok,ready=pcall(world_ready,ctx);if not ok or not ready then return end
  started=true
  worker=coroutine.create(function()
   if not ctx.is_team_child then require('catalog').generate(ctx);require('catalog').roster(ctx) end
   report(ctx,'ready','选择未获得角色和一个已有角色位置；F8 应用或还原')
  end)
 end
 if worker then
  local ok,err=coroutine.resume(worker)
  if coroutine.status(worker)=='dead' or not ok then worker=nil end
  if not ok then
   problem=tostring(err);ctx.log(problem)
   local restored,message=party.restore(ctx)
   if restored then report(ctx,'ready','操作未完成，已清理：'..problem)
   else report(ctx,'restoring',message) end
  end
  return
 end
 if phase=='restoring' then
  pollTime=pollTime+dt;if pollTime<0.25 then return end;pollTime=0
  if restore(ctx) and problem then ctx.report('ready','操作未完成，已还原：'..problem);problem=nil end
  return
 end
 if rosterElapsed>=2 and (phase=='ready' or phase=='active') then
  rosterElapsed=0
  local ok,err=pcall(function()
   if world_ready(ctx) then
    if not ctx.is_team_child then require('catalog').roster(ctx) end
    if phase=='active' then refresh_ui(ctx,false) end
    if not ctx.is_team_child and catalogElapsed>=10 then require('catalog').generate(ctx);catalogElapsed=0 end
   end
  end)
  if not ok then ctx.log('Roster refresh deferred: '..tostring(err)) end
 end
 pollTime=pollTime+dt
 if phase=='creating' or phase=='switching' or phase=='active' or phase=='recovering' then
  actionTime=actionTime+dt
  if pollTime<0.2 then return end;pollTime=0
  local state=party.poll(ctx)
  if state[1]=='source_sync' then
   synchronize(ctx,state[3]);return
  elseif state[1]=='entity_ready' and (phase=='creating' or phase=='recovering') then
   if ctx.is_team_child then
    if phase=='recovering' and party.is_selected(ctx) then
     party.switch(ctx,adapter,target);report(ctx,'switching','恢复当前试用队员的主控实体')
    else refresh_ui(ctx,true);report(ctx,'active','试用队员实体及技能已就绪') end
   elseif phase=='recovering' and not recoveryWasMain then
    report(ctx,'active','试用配置已同步，保留当前队员操控')
   else
   party.switch(ctx,adapter,target);report(ctx,'switching','实体已创建，等待主控切换回执')
   end
  elseif state[1]=='entity_ready' and phase=='switching' and ctx.is_team_child and not party.is_selected(ctx) then
   report(ctx,'active','试用队员已就绪，保留当前队员操控')
  elseif state[1]=='active' then
   if phase~='active' then
    refresh_ui(ctx,true)
    report(ctx,'active','已切换至试用角色 '..selected..'，实体 '..state[2]..'；F8 还原')
    ctx.write_state('active.json','{"schema":1,"hero_id":'..selected..',"slot":'..target..',"entity_id":'..state[2]..',"main_control_verified":true,"reuses_owned_combat_identity":true,"skill_bindings_verified":true,"attack_skill_id":'..state[3]..',"evade_skill_id":'..state[4]..',"ultimate_skill_id":'..state[5]..',"skills_user_verified":false}')
   end
  elseif (state[1]=='creating' or state[1]=='skills_pending') and (phase=='active' or phase=='recovering') then
   if phase=='active' then
    recoveryWasMain=party.is_controlling(ctx);recoveryRebuilt=false;actionTime=0
    report(ctx,'recovering','等待战斗实体刷新，保持试用状态')
   elseif actionTime>20 then
    problem='战斗实体刷新超时';restore(ctx)
   elseif actionTime>=0.6 and not recoveryRebuilt then
    recoveryRebuilt=true;party.rebuild_entity(ctx)
    ctx.log('SOURCE_SYNC native entity rebuild requested')
   end
  elseif state[1]=='scene_changed' or state[1]=='team_changed' or state[1]=='data_changed' or (phase~='active' and actionTime>20) then
   local detail='state='..tostring(state[1])..' detail='..tostring(state[3])
   ctx.log('ADAPTER_EXIT '..detail)
   pcall(ctx.write_state,'last-transition.txt',detail)
   problem='角色数据、队伍或场景已变化，或实体创建超时';restore(ctx)
  end
  if phase~='active' then return end
 end
 local down=ctx.key_down(0x77);local pressed=down and not keyWasDown;keyWasDown=down
 local current=ctx.setting('revision','');local changed=current~=revision
 if changed then revision=current end
 if not changed and not pressed then return end
 local action=pressed and (phase=='active' and 'restore' or 'apply') or ctx.setting('action','')
 if action=='restore' then restore(ctx)
 elseif action=='apply' then
  if phase=='active' then
   if not restore(ctx) then return end
  end
  if phase=='ready' then begin(ctx) end
 end
end
function mod.on_stop(ctx)
 worker=nil;phase='restoring'
 if not started then return true end
 local ok,message=party.restore(ctx)
 ctx.log(message or 'Trial restoration')
 assert(ok,message or 'Native entity restoration is still pending')
 started=false
 return true
end
return mod

end
