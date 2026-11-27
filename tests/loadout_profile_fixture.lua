-- Native contract fixture: empty slots, borrowing, reservation collision and sync.
local function dictionary(values)
 local d=values or {};function d:ContainsKey(k)return self[k]~=nil end;function d:Add(k,v)assert(self[k]==nil);self[k]=v end;function d:Remove(k)self[k]=nil end
 function d:GetType()return {GetGenericArguments=function()return {[1]='item'}end}end
 function d:GetEnumerator()local keys={};for k in pairs(self)do if type(k)=='number'then keys[#keys+1]=k end end;local i=0;local e={};function e:MoveNext()i=i+1;local k=keys[i];if not k then return false end;self.Current={Key=k,Value=d[k]};return true end;return e end;return d
end
local function list(values)local l={Count=0};function l:Add(v)self[self.Count]=v;self.Count=self.Count+1 end;for _,v in ipairs(values or {})do l:Add(v)end;return l end
local function tableOf(rows)
 return {GetInstance=function()return {GetKeysEnumerator=function()local i=0;local e={};function e:MoveNext()i=i+1;self.Current=i;return rows[i]~=nil end;return e end}end,GetData=function(id)return rows[id]end}
end
local owned={accessoryId=1150211,level=2,quality=2,wearHero=123,del=false};local foreign={};local map=dictionary({[2]=owned})
local original={accessoryGuidList=list({0,0,0,0,2})};local tx={original=original}
local manager={getAccessoryMaxLevel=function()return 15 end,getAccessoryListAttDic=function(_,equipment)for i=0,equipment.Count-1 do assert(equipment[i]>0 and map[equipment[i]],'Empty slot or invalid equipment passed to native stats')end;return dictionary({[2005]=equipment.Count*100})end}
local world={AccessoryMgr=manager,heroMgr={GetHero=function()return original end},formationMgr={GetCurFormationType=function()return 0 end,GetUsingTeamIndex=function()return 0 end,GetFormation=function()return {posData={[0]=123}}end}}
local T={TDHeroRankTable=tableOf({{heroId=101014,rank=0,attribute='1#22|5#354',skill=list()},{heroId=101014,rank=1,attribute='',skill=list({10101461})}}),TDHeroGradeTable=tableOf({{heroId=101014,grade=0,mainAttr=list()},{heroId=101014,grade=6,mainAttr=list({list({1,50})})}}),TDHeroGradeEffectTable={GetData=function()return {heroId=101014}end},TDAccessoryTable={GetData=function(id)return {id=id,rarity=4,type=id==1468111 and 1 or 5,mainAttr=111}end}}
local CS={Azur={Gameplay={Table=T}},Lens={Gameplay={Modules={Azur={AzurWorld=world}}}},System={Activator={CreateInstance=function(t)return t=='list'and list()or{}end},Convert={ToUInt32=function(v)return v end},Object={ReferenceEquals=function(a,b)return a==b end}}}
local Player={HeroData={}};local function typeof()return {GetField=function()return {FieldType='list'}end}end
local __AZML_TRIAL_PARTY
local preview={configId=101014};local properties;local hero;local __loadout;local __preserve_transaction=false;local __requested_slot=0;local __native_max_rank=12;local __args={[5]=map}
local function profile()
 __PROFILE_SOURCE__
end
local function cleanup()
 __CLEANUP_SOURCE__
end
local function prepare(mode,custom,rank)
 properties=dictionary({[1]=100,[5]=1000});hero={};__loadout={rank=rank or 1,grade=6,mode=mode,equipment=custom or {}};profile();return hero
end
local h=prepare('inherit');assert(h.accessoryGuidList.Count==1 and h.accessoryGuidList[0]==2 and owned.wearHero==123 and owned.level==2,'Inheritance lost empty-slot handling or changed ownership');assert(properties[1]==172 and properties[5]==1354 and properties[2005]==100,'Progression and native equipment stats missing')
cleanup();__AZML_TRIAL_PARTY=nil
prepare('none',{},12);assert(hero.accessoryGuidList.Count==0,'Native rank12 with no old breakthrough row was rejected');cleanup();__AZML_TRIAL_PARTY=nil
assert(not pcall(prepare,'none',{},13),'Rank beyond native limit was accepted');cleanup();__AZML_TRIAL_PARTY=nil
__native_max_rank=5;assert(not pcall(prepare,'none',{},12),'Native per-hero limit was ignored');__native_max_rank=12;cleanup();__AZML_TRIAL_PARTY=nil
local custom={{config=1468111,guid=0,level=15,quality=5},{config=0},{config=0},{config=0},{config=1150211,guid=2,level=0,quality=5}}
prepare('custom',custom);local created=map[2000000001];assert(created and hero.accessoryGuidList.Count==2 and map[2]==owned and owned.quality==2,'Custom build modified the owned item')
__AZML_TRIAL_PARTY.transaction=tx;__preserve_transaction=true;prepare('custom',custom);assert(map[2000000001]==created,'Source synchronization allocated a duplicate local item')
cleanup();assert(map[2000000001]==nil and map[2]==owned);__AZML_TRIAL_PARTY=nil;__preserve_transaction=false
map[2000000001]=foreign;local ok=pcall(prepare,'custom',custom);assert(not ok and map[2000000001]==foreign,'Reserved ID collision overwrote a foreign object');cleanup();assert(map[2000000001]==foreign and map[2]==owned)
ctx.write_state('profile-proof.txt','PASS native rank12 despite absent old breakthrough row, native cap rejection, empty equipment slots, read-only borrowing, progression/native equipment stats, isolated trial creation, source-sync reuse, restoration and foreign collision')
