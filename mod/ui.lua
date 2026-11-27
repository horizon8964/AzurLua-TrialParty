local bridge=require('bridge')
local api={}
local caches={}
local function invoke(g,obj,name,signature,...)
 return g.invoke(obj,name,signature or {},...)
end
function api.refresh(ctx,force)
 local g=ctx.game
 local scope=g.trial_namespace or 'legacy';local cached=caches[scope]
 local rows=bridge.execute(g,bridge.environment(g),[=[
  local s=__AZML_TRIAL_PARTY and __AZML_TRIAL_PARTY.transaction
  if not s then return nil end
  local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
  if w.Instance~=s.world or w.Instance.CurWorldId~=s.worldId or w.playerMgr.myPlayerData~=s.pd then return nil end
  local store=s.pd.heroData.heroDic
  if not store:ContainsKey(s.guid) then return nil end
  local live=store[s.guid]
  local config=s.installed and s.targetConfig or s.originalConfig
  if live.configId~=config then return nil end
  return C_UIMgr.GetPage('pageMainCity'),s.guid,config,s.installed
 ]=],'@AZML/party-ui-context')
 local page=rows[1]
 if not page or not invoke(g,page,'get_bOpen') then return false end
 local ctrl=g.get(page,'moduleCtrl')
 if not ctrl then return false end
 local sub=invoke(g,ctrl,'GetSubModule',{'System.String'},'moduleHero')
 local hero=sub and g.get(sub,'script')
 if not hero or not invoke(g,hero,'get_bOpen') then return false end
 local cells=invoke(g,g.get(hero,'m_scrollRectHero'),'get_ModuleTable')
 if not cells then return false end
 local it=invoke(g,cells,'GetEnumerator')
 local changed=false
 while invoke(g,it,'MoveNext') do
  local cell=invoke(g,it,'get_Current')
  if g.get(cell,'_heroId')==rows[2] then
   local bind=invoke(g,cell,'get_bind')
   local map=g.get(bind,'m_linkerMap')
   local entry=invoke(g,map,'get_Item',{'System.String'},'imgPlayer')
   local image=g.get(entry,'obj')
   local path=g.get(image,'m_spriteLoadedPath')
   local object=invoke(g,cell,'get_gameObject')
   local id=invoke(g,object,'GetInstanceID')
   local needs=force or not cached or cached.cell~=id or cached.config~=rows[3] or cached.path~=path
   if needs then
    -- Refresh this owned combat identity through the game's own UI binding.
    -- DoRefresh also keeps HP, SP, cooldowns and click-to-switch on that identity.
    invoke(g,cell,'DoRefresh')
    changed=true
   end
   if rows[4] then invoke(g,bind,'SetBool',{'System.String','System.Boolean'},'go_trialHero',false) end
   cached={cell=id,config=rows[3],path=g.get(image,'m_spriteLoadedPath')}
   caches[scope]=cached
   if changed then
    ctx.log('UI_PROFILE config='..rows[3]..' icon='..tostring(cached.path)..' trial_badge='..tostring(invoke(g,bind,'GetBindBoolValue',{'System.String'},'go_trialHero')))
    local controlSub=invoke(g,ctrl,'GetSubModule',{'System.String'},'moduleBattleControl')
    local control=controlSub and g.get(controlSub,'script')
    if control and invoke(g,control,'get_bOpen') then invoke(g,control,'OnRefreshSkillPanel') end
   end
   return true
  end
 end
 return false
end
function api.reset(ctx) if ctx then caches[ctx.game.trial_namespace or 'legacy']=nil else caches={} end end
return api
