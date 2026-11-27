import json,pathlib,subprocess,sys,time
import os
loader=pathlib.Path(os.environ["AZURLUA_LOADER_ROOT"]).resolve()
project=pathlib.Path(__file__).resolve().parents[1]
suite=project/'build'/('vm-tests-'+str(time.time_ns()))
def case(name,modules,disable=False,files=None):
    root=suite/name;(root/'runtime').mkdir(parents=True)
    (root/'runtime'/'bootstrap.lua').write_bytes((loader/'runtime'/'bootstrap.lua').read_bytes())
    for mid,source,deps in modules:
        folder=root/'mods'/mid;folder.mkdir(parents=True)
        (folder/'mod.ini').write_text(f'[mod]\napi=azlua1\nid={mid}\nname={mid}\nentry=main.lua\ndepends={deps}\nenabled=true\n',encoding='utf8')
        (folder/'main.lua').write_text(source,encoding='utf8')
    for relative,source in (files or {}).items():
        path=root/'mods'/relative;path.parent.mkdir(parents=True,exist_ok=True);path.write_text(source,encoding='utf8')
    command=[str(loader/'build'/'VMFixture.exe'),str(root)]
    if disable:command.append('disable')
    p=subprocess.run(command,capture_output=True,timeout=8)
    if p.returncode:raise AssertionError((name,p.returncode,p.stdout.decode('utf8','replace'),p.stderr.decode('utf8','replace')))
    status=json.loads((root/'status.json').read_text(encoding='utf8'));states={x['id']:x['state'] for x in status['mods']}
    return root,states
# Create a local module file before executing this case.
root=suite/'modules';(root/'runtime').mkdir(parents=True);(root/'runtime'/'bootstrap.lua').write_bytes((loader/'runtime'/'bootstrap.lua').read_bytes())
for mid,deps,src in [('base','','return {answer=42}'),('child','base',"local x=require('part');return {on_start=function(ctx) assert(ctx.import('base').answer==42);ctx.write_state('proof.txt',x) end}")]:
 folder=root/'mods'/mid;folder.mkdir(parents=True);(folder/'mod.ini').write_text(f'[mod]\napi=azlua1\nid={mid}\nentry=main.lua\ndepends={deps}\nenabled=true\n');(folder/'main.lua').write_text(src)
(root/'mods'/'child'/'part.lua').write_text("return 'module-ok'")
p=subprocess.run([str(loader/'build'/'VMFixture.exe'),str(root)],capture_output=True,timeout=8);assert p.returncode==0,p.stderr
assert (root/'state'/'child'/'proof.txt').read_text()=='module-ok'
print('PASS Lua dependency exports and mod-local require')
root,states=case('failure-isolation',[('bad',"return {on_start=function() error('intentional failure') end}",''),('healthy','return {}',''),('dependent','return {}','bad')])
assert states=={'bad':'failed','dependent':'blocked','healthy':'running'},states
log=''.join(p.read_text(encoding='utf8') for p in (root/'logs').glob('*.log'));assert log.count('intentional failure')==1,log
print('PASS Lua failed-start isolation and no automatic retry loop')
_,states=case('dependency-cycle',[('a','return {}','b'),('b','return {}','a')]);assert states=={'a':'blocked','b':'blocked'},states
print('PASS Lua cycle rejection')
_,states=case('require-traversal',[('bad',"require('../outside');return {}",'')]);assert states['bad']=='failed',states
print('PASS Lua require traversal rejection')
root,states=case('callback-budget',[('loop','return {on_tick=function() while true do end end}','')]);assert states['loop']=='failed',states
print('PASS Lua infinite callback is interrupted')
root,states=case('startup-rollback',[('bad',"return {on_start=function(ctx) ctx.write_state('state.txt','started');error('failed after side effect') end,on_stop=function(ctx) ctx.write_state('state.txt','restored') end}",'')])
assert (root/'state'/'bad'/'state.txt').read_text()=='restored'
print('PASS failed startup calls restoration')
root,states=case('retained-provider',[
 ('base',"return {on_stop=function(ctx) ctx.write_state('stopped.txt','unsafe stop') end}",''),
 ('child',"return {on_stop=function()return false end}",'base')],disable=True)
assert states['child']=='stop_failed',states
assert not (root/'state'/'base'/'stopped.txt').exists()
print('PASS a failed dependent stop retains its provider')
root,states=case('coroutine-budget',[('loop',"local co=coroutine.create(function()while true do end end);return {on_tick=function()local ok,err=coroutine.resume(co);assert(ok,err) end}",'')])
assert states['loop']=='failed',states
print('PASS coroutine callback budget')
guard_source=(project/'mod/sync_guard.lua').read_text(encoding='utf8')
_,states=case('source-sync-classification',[('probe',"""
local guard=require('sync_guard')
return {on_start=function()
 assert(guard.classify(101010,108005,101010,true)=='stable')
 assert(guard.classify(108005,108005,101010,true)=='source_sync','Recorded in-place kill reward update was treated as an exit')
 assert(guard.classify(108005,108005,101010,false)=='source_sync','New authoritative object was treated as an exit')
 assert(guard.classify(112002,108005,101010,true)=='data_changed','Unexpected member must not be overwritten')
end}
""",'')],files={'probe/sync_guard.lua':guard_source})
assert states['probe']=='running',states
print('PASS recorded in-place and replacement source updates are distinguished from another character')
production_main=(project/'mod/single.lua').read_text(encoding='utf8')
production_main='return ('+production_main.removeprefix('return ')+')()'
for manual_restore in [False,True]:
    wrapper="""
local actual=require('production_main');local tick=0
return {manages_status=true,on_start=function(ctx)
 ctx.world_ready=function()return true end
 ctx.game.find=function()return {}end
 ctx.game.invoke=function(_,name)if name=='get_Instance' then return {} end;return true end
 ctx.setting=function(key,default)
  if key=='revision' then if MANUAL and tick>=18 then return '2' end;return tick>=6 and '1' or '0' end
  if key=='action' then return MANUAL and tick>=18 and 'restore' or 'apply' end
  if key=='hero_id' then return 101010 end;if key=='level' then return 60 end;if key=='slot' then return 0 end
  return default
 end
 actual.on_start(ctx)
end,on_tick=function(ctx)tick=tick+1;actual.on_tick(ctx,0.25)end,on_stop=actual.on_stop}
""".replace('MANUAL','true' if manual_restore else 'false')
    fake_party="""
local api={};local polls=0;local context;local repairs=0
function api.begin(ctx)context=ctx;return {},0,0 end
function api.poll(ctx)
 polls=polls+1
 if polls==2 then return {'source_sync',77,'same_object=true live_config=108005 target_config=101010'} end
 return {'active',77,10101001,10101014,10101013}
end
function api.capture_sync(ctx)return {101010,60,true,1}end
function api.rebind(ctx)repairs=repairs+1;ctx.write_state('repairs.txt',repairs);return {},0 end
function api.restore(ctx)ctx.write_state('restored.txt','manual');return true,'restored'end
function api.switch()end
function api.is_controlling()return true end
function api.rebuild_entity()error('Healthy actor must not be rebuilt')end
return api
"""
    fake_builder="return {prepare=function(ctx,id,level,preserve)if preserve then ctx.write_state('preserved.txt','yes') end end}"
    files={'probe/production_main.lua':production_main,'probe/party.lua':fake_party,'probe/builder.lua':fake_builder,
           'probe/bridge.lua':"return {environment=function()return {}end,execute=function()return {true}end}",
           'probe/catalog.lua':"return {generate=function()end,roster=function()end}",
           'probe/ui.lua':"return {refresh=function()end,reset=function()end}"}
    root,states=case('source-sync-recovery-'+str(manual_restore),[('probe',wrapper,'')],files=files)
    assert (root/'state/probe/repairs.txt').read_text()=='1'
    assert (root/'state/probe/preserved.txt').read_text()=='yes'
    assert (root/'state/probe/restored.txt').exists()==manual_restore
    assert states['probe']==('ready' if manual_restore else 'active'),states
print('PASS production state machine keeps a healthy actor after source sync and still permits manual restoration')
root=suite/'locked-status';(root/'runtime').mkdir(parents=True)
(root/'runtime'/'bootstrap.lua').write_bytes((loader/'runtime'/'bootstrap.lua').read_bytes())
folder=root/'mods'/'counter';folder.mkdir(parents=True)
(folder/'mod.ini').write_text('[mod]\napi=azlua1\nid=counter\nentry=main.lua\nenabled=true\n')
(folder/'main.lua').write_text("local n=0;return {on_tick=function(ctx)n=n+1;ctx.write_state('ticks.txt',n)end}")
p=subprocess.run([str(loader/'build'/'VMFixture.exe'),str(root),'--lock-status'],capture_output=True,timeout=8)
assert p.returncode==0,(p.returncode,p.stderr)
assert int((root/'state'/'counter'/'ticks.txt').read_text())>=75
assert json.loads((root/'status.json').read_text())['runtime']=='ready'
log=''.join(p.read_text(encoding='utf8') for p in (root/'logs').glob('*.log'))
assert 'STATUS_WRITE_DEFERRED' in log,log
print('PASS locked status never stops Lua ticks and publication resumes after release')
print('Test evidence:',suite)
