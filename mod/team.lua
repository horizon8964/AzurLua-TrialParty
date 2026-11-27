local bridge=require('bridge')
local api={}
function api.context(ctx)
 if ctx.world_ready and not ctx.world_ready()then return {false}end
 local g=ctx.game;local t=g.find('Lens.Gameplay.Modules.Azur','AzurWorld')
 if not t or not g.invoke(t,'get_WorldCreated',{}) then return {false} end
 local instance=g.invoke(t,'get_Instance',{});if not instance or not g.invoke(instance,'get_inGame',{}) then return {false} end
 return bridge.execute(ctx.game,bridge.environment(ctx.game),[=[
  local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
  if not w.playerMgr or not w.heroMgr or not w.playerMgr.myPlayerData or w.playerMgr.myPlayerData.mainControlEntityId<=0 then return false end
  local p=w.playerMgr.myPlayerData;local f=w.formationMgr;local kind=f:GetCurFormationType();local index=f:GetUsingTeamIndex(kind)
  local formation=f:GetFormation(kind,index);local rows={}
  for slot=0,math.min(2,f:GetAllPosData(kind,index).Count-1) do if formation.posData[slot]~=0 then rows[#rows+1]=slot end end
  return true,p.formationMainControlIndex,table.concat(rows,','),w.playerMgr.myPlayerUnitAdapter,p
 ]=],'@AzurLua/team-context')
end
function api.selection(ctx,world)
 local items={skipped={}};local positions={};for n in (world[3] or ''):gmatch('%d+') do positions[tonumber(n)]=true end
 if ctx.setting('team_schema',0)==2 then
  for slot=0,2 do local id=ctx.setting('slot_'..slot..'_hero',0);local level=ctx.setting('slot_'..slot..'_level',60)
   if id~=0 then
    if positions[slot] then items[#items+1]={slot=slot,hero=id,level=level,loadout=require('loadout').read(ctx.setting,slot)}
    else items.skipped[#items.skipped+1]=slot end
   end
  end
 else
  local slot=ctx.setting('slot',-1);if slot<0 then slot=world[2] end
  items[1]={slot=slot,hero=ctx.setting('hero_id',101003),level=ctx.setting('level',40)}
 end
 local heroes={}
 for _,item in ipairs(items) do
  assert(positions[item.slot],'所选位置没有可替换的队员')
  assert(math.type(item.hero)=='integer' and item.hero>0 and math.type(item.level)=='integer' and item.level>=1 and item.level<=100,'角色或试用等级无效（等级范围 1～100）')
  assert(not heroes[item.hero],'三个位置请选择不同角色');heroes[item.hero]=true
 end
 return items
end
function api.control(ctx,slot)
 local world=api.context(ctx);if not world[1] then return false end
 require('party').switch(ctx,world[4],slot)
 return bridge.execute(ctx.game,bridge.environment(ctx.game),'local requested='..slot..';'..[=[
  local p=CS.Lens.Gameplay.Modules.Azur.AzurWorld.playerMgr.myPlayerData
  local f=p.formationHeroes[p.formationMainControlIndex]
  return p.formationMainControlIndex==requested and f~=nil and p.mainControlEntityId==f.heroEntityId
 ]=],'@AzurLua/team-control')[1]==true
end
function api.focused(ctx)
 local ok,value=pcall(function()return ctx.game.invoke(ctx.game.find('UnityEngine','Application'),'get_isFocused',{})end)
 return ok and value==true
end
function api.typing(ctx)
 local ok,value=pcall(function()
  local g=ctx.game;local system=g.find('UnityEngine.EventSystems','EventSystem');if not system then return false end
  local current=g.invoke(system,'get_current',{});if not current then return false end
  local object=g.invoke(current,'get_currentSelectedGameObject',{});if not object then return false end
  for _,kind in ipairs({{'TMPro','TMP_InputField'},{'UnityEngine.UI','InputField'}}) do
   local t=g.find(kind[1],kind[2]);local input=t and g.invoke(object,'GetComponent',{'System.Type'},g.reflection_type(t))
   if input and g.invoke(input,'get_isFocused',{}) then return true end
  end
  return false
 end)
 return ok and value==true
end
return api
