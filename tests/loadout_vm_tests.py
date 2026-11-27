import pathlib,subprocess,time
import os
loader=pathlib.Path(os.environ["AZURLUA_LOADER_ROOT"]).resolve()
p=pathlib.Path(__file__).resolve().parents[1]
root=p/'build'/('loadout-vm-'+str(time.time_ns()))
(root/'runtime').mkdir(parents=True);(root/'mods/probe').mkdir(parents=True)
(root/'runtime/bootstrap.lua').write_bytes((loader/'runtime/bootstrap.lua').read_bytes())
(root/'mods/probe/mod.ini').write_text('[mod]\napi=azlua1\nid=probe\nname=Build lifecycle\nentry=main.lua\nenabled=true\n',encoding='utf8')
(root/'mods/probe/loadout.lua').write_bytes((p/'mod/loadout.lua').read_bytes())
(root/'mods/probe/bridge.lua').write_text('return {}',encoding='utf8')
(root/'mods/probe/main.lua').write_text('''return {on_start=function(ctx)
 local api=require('loadout');local values={slot_0_rank=5,slot_0_grade=6,slot_0_gear_mode='custom',slot_0_gear_5_id=1150211,slot_0_gear_5_quality=4}
 local function setting(k,d)if values[k]~=nil then return values[k]end;return d end
 local spec=api.read(setting,0);assert(spec.rank==5 and spec.grade==6 and spec.equipment[5].config==1150211 and spec.equipment[5].quality==4)
 local literal=api.literal(spec);assert(literal:find('rank=5,grade=6',1,true)and literal:find('config=1150211',1,true))
 values.slot_0_rank='5';assert(not pcall(api.read,setting,0));values.slot_0_rank=5
 values.slot_0_gear_5_guid=2000000005;assert(not pcall(api.read,setting,0));values.slot_0_gear_5_guid=0
 values.slot_0_gear_mode='custom";fail()';assert(not pcall(api.read,setting,0))
 local map={};function map:ContainsKey(k)return self[k]~=nil end;function map:Remove(k)self[k]=nil end
 local ours,foreign,owned={},{},{};map[2000000002]=ours;map[2000000005]=foreign;map[2]=owned
 local scope={localEquipment={[2]={map=map,guid=2000000002,item=ours},[5]={map=map,guid=2000000005,item={}}}}
 local __AZML_TRIAL_PARTY=scope;local CS={System={Object={ReferenceEquals=function(a,b)return a==b end}}}
 local function cleanup()
 __CLEANUP_SOURCE__
 end
 cleanup();assert(map[2000000002]==nil and map[2000000005]==foreign and map[2]==owned and scope.localEquipment==nil,'Cleanup leaked sparse slots or deleted foreign/owned objects')
 cleanup()
 ctx.write_state('proof.txt','PASS rank/grade and five-slot configuration, numeric/namespace validation, sparse temporary-equipment cleanup, foreign object preservation, owned inventory preservation, repeated cleanup')
 __PROFILE_FIXTURE__
end}'''.replace('__PROFILE_FIXTURE__',(p/'tests/loadout_profile_fixture.lua').read_text(encoding='utf8')).replace('__PROFILE_SOURCE__',(p/'mod/build_profile.lua').read_text(encoding='utf8').split('return [=[',1)[1].rsplit(']=]',1)[0]).replace('__CLEANUP_SOURCE__',(p/'mod/loadout.lua').read_text(encoding='utf8').split('api.cleanup_source=[=[',1)[1].split(']=]',1)[0]),encoding='utf8')
r=subprocess.run([str(loader/'build/VMFixture.exe'),str(root)],capture_output=True,timeout=8)
assert r.returncode==0,(r.stdout,r.stderr)
assert (root/'state/probe/proof.txt').exists(),(root/'status.json').read_text(encoding='utf8',errors='replace')
assert (root/'state/probe/profile-proof.txt').exists(),(root/'status.json').read_text(encoding='utf8',errors='replace')
print((root/'state/probe/proof.txt').read_text());print((root/'state/probe/profile-proof.txt').read_text());print('Loadout regression evidence:',root)
