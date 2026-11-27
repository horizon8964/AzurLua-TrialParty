import pathlib,subprocess,time,json,re
import os
loader=pathlib.Path(os.environ["AZURLUA_LOADER_ROOT"]).resolve()
p=pathlib.Path(__file__).resolve().parents[1]
base=p/'build'/('team-tests-'+str(time.time_ns()));base.mkdir()
def run(name,main,files,long_run=False):
 root=base/name;(root/'runtime').mkdir(parents=True);(root/'mods/probe').mkdir(parents=True)
 (root/'runtime/bootstrap.lua').write_bytes((loader/'runtime/bootstrap.lua').read_bytes())
 (root/'mods/probe/mod.ini').write_text('[mod]\napi=azlua1\nid=probe\nname=Party regression\nentry=main.lua\nenabled=true\n',encoding='utf8')
 (root/'mods/probe/main.lua').write_text(main,encoding='utf8')
 for name,source in files.items():
  f=root/'mods/probe'/name;f.parent.mkdir(parents=True,exist_ok=True);f.write_text(source,encoding='utf8')
 r=subprocess.run([str(loader/'build/VMFixture.exe'),str(root)]+(['--long-run']if long_run else []),capture_output=True,timeout=8)
 assert r.returncode==0,(r.stdout,r.stderr)
 assert (root/'state/probe/proof.txt').exists(),(root/'status.json').read_text(encoding='utf8',errors='replace')
 print((root/'state/probe/proof.txt').read_text(encoding='utf8'));return root
hotkey=(p/'mod/hotkey.lua').read_text(encoding='utf8')
run('hotkey','''return {on_start=function(ctx)
 local hotkey=require('hotkey');local values={};local keys={};local focused=true;local editing=false
 local function setting(k,d)if values[k]~=nil then return values[k]end;return d end
 local function down(k)return keys[k]==true end
 local poll=hotkey.new();local function tick()return poll(setting,down,focused,function()return editing end)end
 assert(not tick());keys[119]=true;assert(tick());assert(not tick(),'Held key repeated');keys[119]=false;tick()
 focused=false;keys[119]=true;assert(not tick());focused=true;assert(not tick(),'Focus gain replayed a held key');keys[119]=false;tick()
 editing=true;keys[119]=true;assert(not tick());editing=false;assert(not tick(),'Closing input field replayed a held key');keys[119]=false;tick()
 values.hotkey_vk=120;values.hotkey_ctrl=true;values.hotkey_shift=true;keys[120]=true;keys[17]=true;keys[16]=true;assert(not tick(),'Binding change fired held key');keys[120]=false;tick();keys[120]=true;local pressed,label=tick();assert(pressed and label=='Ctrl + Shift + F9');assert(not tick());keys[120]=false;tick();keys[18]=true;keys[120]=true;assert(not tick(),'Extra modifier unexpectedly matched')
 values.hotkey_vk=27;assert(hotkey.binding(setting).key==119,'Invalid shortcut did not fall back safely')
 ctx.write_state('proof.txt','PASS F8/combination shortcuts, one action per press, modifier matching, held-key binding change, focus/input guards, invalid binding fallback')
end}''',{'hotkey.lua':hotkey})
files={n:(p/'mod'/n).read_text(encoding='utf8') for n in ['single.lua','hotkey.lua','team.lua','loadout.lua']}
files['production.lua']=(p/'mod/main.lua').read_text(encoding='utf8')
run('sparse-selection','''return {on_start=function(ctx)
 local team=require('team');local values={team_schema=2,slot_0_hero=101010,slot_0_level=100,slot_0_rank=12,slot_1_hero=103002,slot_2_hero=107003,slot_1_grade=99}
 local function setting(k,d)if values[k]~=nil then return values[k]end;return d end
 local context={setting=setting};local items=team.selection(context,{true,0,'0,2'})
 assert(#items==2 and items[1].slot==0 and items[2].slot==2 and #items.skipped==1 and items.skipped[1]==1,'Empty middle slot blocked or moved another slot')
 assert(items[1].level==100 and items[1].loadout.rank==12,'Level100/rank12 was not selectable');values.slot_0_level=101;assert(not pcall(team.selection,context,{true,0,'0,2'}),'Level101 was accepted');values.slot_0_level=100
 assert(values.slot_1_hero==103002 and values.slot_1_grade==99,'Skipped configuration was changed')
 assert(not pcall(team.selection,context,{true,0,'0,1,2'}),'Reappearing slot silently accepted invalid saved build');values.slot_1_grade=6
 local full=team.selection(context,{true,0,'0,1,2'});assert(#full==3 and #full.skipped==0 and full[2].hero==103002 and full[2].loadout.grade==6,'Refilled slot lost its saved configuration')
 local empty=team.selection(context,{true,0,''});assert(#empty==0 and #empty.skipped==3,'All-empty selection created transactions')
 ctx.write_state('proof.txt','PASS missing middle slot is skipped without modifying settings, remaining positions preserved, returning member uses saved build, all-empty and invalid-returned-build behavior')
end}''',{**{n:files[n]for n in ['team.lua','loadout.lua']},'bridge.lua':'return {}'})
files['bridge.lua']="return {environment=function()return {}end,execute=function()return {true}end}"
files['catalog.lua']="return {generate=function()end,roster=function()end}"
files['ui.lua']="return {refresh=function()end,reset=function()end}"
files['builder.lua']='''return {prepare=function(ctx,id,level,preserve)
 local s=ctx.game.test;local slot=ctx.setting('slot',-1);assert(ctx.game.trial_namespace=='__AZML_TRIAL_PARTY_SLOT_'..slot,'Namespace collided')
 if s.fail and slot==1 then error('Missing native trial profile')end
 coroutine.yield();coroutine.yield();if preserve then s.repairs[slot]=(s.repairs[slot] or 0)+1 end
end}'''
files['party.lua']='''local api={}
function api.begin(ctx)
 local s=ctx.game.test;local slot=ctx.setting('slot',-1);assert(ctx.game.trial_original_slot==1,'Per-slot switch changed original main member')
 assert(not s.records[slot]);local r={hero=ctx.setting('hero_id',0),level=ctx.setting('level',0),polls=0,guid=900+slot}
 s.records[slot]=r;s.roles[slot]=r.hero;s.ids[slot]=r.guid;return {},1,slot
end
function api.poll(ctx)
 local s=ctx.game.test;local slot=ctx.setting('slot',-1);local r=assert(s.records[slot]);r.polls=r.polls+1
 if slot==(s.controlled and 1 or 0) and r.polls==4 and not s.fail then s.roles[slot]=10+slot;return {'source_sync',70+slot,'same-object authoritative sync'}end
 return {slot==1 and not r.lost and 'active' or 'entity_ready',70+slot,r.hero*100+1,r.hero*100+14,r.hero*100+13}
end
function api.capture_sync(ctx)return {ctx.setting('hero_id',0),ctx.setting('level',0),false,1}end
function api.rebind(ctx)local slot=ctx.setting('slot',-1);local s=ctx.game.test;s.roles[slot]=ctx.setting('hero_id',0);if s.controlled and slot==1 then s.records[slot].lost=true end;return {},slot end
function api.switch(ctx) local s=ctx.game.test;local slot=ctx.setting('slot',-1);assert(slot==1 and s.records[slot].lost,'Child competed for main control');s.records[slot].lost=false;s.recoverySwitch=(s.recoverySwitch or 0)+1 end
function api.is_selected(ctx)return ctx.setting('slot',-1)==1 end
function api.is_controlling(ctx)return ctx.setting('slot',-1)==1 end
function api.rebuild_entity()error('Healthy actor must be retained')end
function api.restore(ctx)
 local s=ctx.game.test;local slot=ctx.setting('slot',-1);local r=s.records[slot]
 if r then s.roles[slot]=10+slot;r.restoring=(r.restoring or 0)+1;if r.restoring==1 then return false,'Waiting for native original entity'end;s.records[slot]=nil end
 return true,'Original member restored'
end
return api'''
wrapper='''local actual=require('production');local tick=0;local phase;local shared={roles={[0]=10,[1]=11,[2]=12},records={},repairs={},ids={},fail=FAIL,controlled=CONTROLLED};local control=0
return {manages_status=true,on_start=function(ctx)
 ctx.world_ready=function()return true end
 ctx.game.test=shared;ctx.game.find=function()return {}end;ctx.game.invoke=function(_,name)if name=='get_Instance' then return {}end;return true end;ctx.game.invoke_on=function()end;ctx.game.reflection_type=function()return {}end
 ctx.key_down=function()return false end
 ctx.setting=function(k,d)
  if k=='team_schema' then return 2 end
  for i=0,2 do if k=='slot_'..i..'_hero' then return DUPLICATE and tick>=24 and 101010 or ({101010,107003,101014})[i+1]elseif k=='slot_'..i..'_level' then return ({100,45,40})[i+1]end end
  if k=='revision' then return RESTORE and tick>=25 and '3' or DUPLICATE and tick>=24 and '2' or tick>=6 and '1' or '0' end
  if k=='action' then return RESTORE and tick>=25 and 'restore' or 'apply'end
  return d
 end
 local report=ctx.report;ctx.report=function(s,m)phase=s;report(s,m)end
 local team=require('team');team.context=function()return {true,1,'0,1,2',{},{} }end;team.focused=function()return true end;team.typing=function()return false end
 team.control=function(_,slot)assert(slot==1);control=control+1;return true end
 actual.on_start(ctx)
end,on_tick=function(ctx)
 tick=tick+1;actual.on_tick(ctx,.25)
 if tick==34 then
  if RESTORE or FAIL then assert(phase=='ready','Group did not finish restoration');for i=0,2 do assert(shared.roles[i]==10+i,'Partial replacement survived restoration')end;assert(next(shared.records)==nil,'A transaction survived rollback')
  else assert(phase=='active','Group did not become active');for i=0,2 do assert(shared.roles[i]==({101010,107003,101014})[i+1] and shared.ids[i]==900+i,'A slot lost its profile or owned identity')end;assert(control==1,'Children competed for main control');local repairSlot=CONTROLLED and 1 or 0;assert(shared.repairs[repairSlot]==1 and shared.repairs[2]==nil and (not CONTROLLED or shared.recoverySwitch==1),'Source sync crossed slot namespaces or failed controlled-entity recovery')end
  ctx.write_state('proof.txt','PASS CASE three independent profiles, per-slot source sync, shared main control, asynchronous all-member restoration and rollback')
 end
end,on_stop=actual.on_stop}'''
for name,restore,duplicate,fail,controlled in [('active',False,False,False,False),('restore',True,False,False,False),('duplicate',False,True,False,False),('failure',False,False,True,False),('controlled-recovery',False,False,False,True)]:
 source=wrapper.replace('RESTORE',str(restore).lower()).replace('DUPLICATE',str(duplicate).lower()).replace('FAIL',str(fail).lower()).replace('CONTROLLED',str(controlled).lower()).replace('CASE',name)
 run(name,source,files)
sparse_files=dict(files)
sparse_files['party.lua']=files['party.lua'].replace("ctx.game.trial_original_slot==1","ctx.game.trial_original_slot==0")
run('sparse-f8-apply-restore','''local actual=require('production');local tick=0;local phase;local shared={roles={[0]=10,[1]=11,[2]=12},records={},repairs={},ids={}};local controls=0
return {manages_status=true,on_start=function(ctx)
 ctx.world_ready=function()return true end
 ctx.game.test=shared;ctx.game.find=function()return {}end;ctx.game.invoke=function(_,name)if name=='get_Instance'then return {}end;return true end;ctx.game.invoke_on=function()end;ctx.game.reflection_type=function()return {}end
 ctx.setting=function(k,d)
  if k=='team_schema'then return 2 end
  for i=0,2 do if k=='slot_'..i..'_hero'then return ({101010,103002,107003})[i+1]elseif k=='slot_'..i..'_level'then return 60 end end
  if k=='revision'then return 'no-config-command'end;return d
 end
 ctx.key_down=function(key)return key==119 and ((tick>=6 and tick<=8)or(tick>=26 and tick<=28)or(tick>=45 and tick<=47))end
 local report=ctx.report;ctx.report=function(s,m)phase=s;report(s,m)end
 local team=require('team');team.context=function()return {true,0,tick>=40 and '0,1,2'or'0,2',{},{} }end;team.focused=function()return true end;team.typing=function()return false end;team.control=function(_,slot)assert(slot==0);controls=controls+1;return true end
 actual.on_start(ctx)
end,on_tick=function(ctx)
 tick=tick+1;actual.on_tick(ctx,.25)
 if tick==22 then assert(phase=='active'and shared.roles[0]==101010 and shared.roles[2]==107003 and shared.roles[1]==11 and shared.records[1]==nil,'F8 did not replace only occupied slots')
 elseif tick==38 then assert(phase=='ready'and next(shared.records)==nil and shared.roles[0]==10 and shared.roles[1]==11 and shared.roles[2]==12,'Second F8 did not restore occupied slots')
 elseif tick==68 then assert(phase=='active'and shared.roles[0]==101010 and shared.roles[1]==103002 and shared.roles[2]==107003 and controls==2,'Refilled slot was lost or held F8 repeated');ctx.write_state('proof.txt','PASS production F8 applies sparse positions 1/3, held key does not repeat, second press restores, filling position2 then reapplying restores all three saved choices')end
end,on_stop=actual.on_stop}''',sparse_files,long_run=True)
sources=re.findall(r'\[=\[(.*?)\]=\]',(p/'mod/catalog.lua').read_text(encoding='utf8'),re.S)
assert len(sources)==2
run('owned-catalog','''return {on_start=function(ctx)
 local instance={};local pd={formationMainControlIndex=1};local original,live={},{}
 for i=0,2 do original[i]={guid=900+i,configId=10+i};live[i]={guid=900+i,configId=100+i};original[i].GetIsNormalHero=function()return true end;live[i].GetIsNormalHero=function()return true end
  rawset(_G,'__AZML_TRIAL_PARTY_SLOT_'..i,{transaction={guid=900+i,world=instance,pd=pd,original=original[i],replacement=live[i]}})
 end
 local function iterator(values)local index=0;return {MoveNext=function(self)index=index+1;self.Current=values[index];return self.Current~=nil end}end
 local w={Instance=instance,playerMgr={myPlayerData=pd},heroMgr={GetNormalHero=function()return {GetEnumerator=function()return iterator({{Value=live[0]},{Value=live[1]},{Value=live[2]}})end}end,GetHero=function(_,guid)return live[guid-900]end},formationMgr={GetCurFormationType=function()return 0 end,GetUsingTeamIndex=function()return 0 end,GetFormation=function()return {posData={[0]=900,[1]=901,[2]=902}}end,GetAllPosData=function()return {Count=3}end}}
 _G.CS={Lens={Gameplay={Modules={Azur={AzurWorld=w}}}},System={Object={ReferenceEquals=function(a,b)return a==b end}},Azur={Gameplay={Table={TDHeroTable={GetAllHeroList=function()return {Count=6,[0]=10,[1]=11,[2]=12,[3]=100,[4]=101,[5]=102}end,GetData=function(id)return {name='Hero '..id}end}}}}}
 local heroes=require('catalog_generate');for i=0,2 do assert(heroes:find((10+i)..'\t1\t',1,true),'Owned member disappeared');assert(heroes:find((100+i)..'\t0\t',1,true),'Trial role was misclassified as owned')end
 local roster=require('catalog_roster');for i=0,2 do assert(roster:find(i..'\t'..(10+i)..'\t',1,true),'Roster published a replacement as its source member')end
 ctx.write_state('proof.txt','PASS all three namespaces preserve original roster labels and unowned-role catalog classification')
end}''',{'catalog_generate.lua':sources[0],'catalog_roster.lua':sources[1]})
run('namespace-bridge','''return {on_start=function(ctx)
 local bridge=require('bridge');local captures={}
 local g={invoke=function(object,name,signature,...)
  if name=='DoString' then captures[#captures+1]=(...);return {}end
  if name=='GetEnumerator' then return {}end
  if name=='MoveNext' then return false end
 end}
 for i=0,2 do g.trial_namespace='__AZML_TRIAL_PARTY_SLOT_'..i;bridge.execute(g,{},'__AZML_TRIAL_PARTY.transaction={slot='..i..'}')end
 for i=0,2 do local source=captures[i+1];assert(source:find('rawset(_G',1,true) and source:find('__AZML_TRIAL_PARTY_SLOT_'..i..'.transaction',1,true),'Namespace rewrite or strict-global initialization failed')end
 g.trial_namespace='arbitrary_global';assert(not pcall(bridge.execute,g,{},'return true'),'Arbitrary global scope accepted')
 ctx.write_state('proof.txt','PASS bridge isolates three slot transactions and initializes strict game globals')
end}''',{'bridge.lua':(p/'mod/bridge.lua').read_text(encoding='utf8')})
print('Team regression evidence:',base)
