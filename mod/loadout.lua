local bridge=require('bridge')
local api={}
api.catalog_source=[=[
 local T=CS.Azur.Gameplay.Table;local w=CS.Lens.Gameplay.Modules.Azur.AzurWorld
 local function q(s)return '"'..tostring(s):gsub(': %-?%d+$',''):gsub('[%z\1-\31\\"]',function(c)if c=='"'or c=='\\'then return '\\'..c end;return string.format('\\u%04x',c:byte())end)..'"'end
 local heroes={};local ids=T.TDHeroTable.GetAllHeroList()
 local ranks,grades={},{}
 for id,limit in pairs(__rank_limits)do local choices={};for rank=0,limit do choices[#choices+1]='{"value":'..rank..',"name":'..q('临阶 '..rank)..'}'end;ranks[id]=choices end
 local it=T.TDHeroGradeTable.GetInstance(false):GetKeysEnumerator()
 while it:MoveNext()do local r=T.TDHeroGradeTable.GetData(it.Current);grades[r.heroId]=grades[r.heroId]or{};grades[r.heroId][#grades[r.heroId]+1]='{"value":'..r.grade..',"name":'..q('定弦 '..r.grade..' · '..tostring(r.title))..'}'end
 for i=0,ids.Count-1 do local id=ids[i];heroes[#heroes+1]='{"id":'..id..',"ranks":['..table.concat(ranks[id]or{},',')..'],"grades":['..table.concat(grades[id]or{},',')..']}'end
 local gear={};it=T.TDAccessoryTable.GetInstance(false):GetKeysEnumerator()
 local function entry(row,item)
  if row.id<=0 or row.rarity<=0 or row.type<1 or row.type>5 then return end
  gear[#gear+1]='{"config_id":'..row.id..',"owned_guid":'..(item and item.guid or 0)..',"type":'..row.type..',"rarity":'..row.rarity..',"name":'..q(row.name)..',"max_level":'..w.AccessoryMgr:getAccessoryMaxLevel(row.id)..',"level":'..(item and item.level or 0)..',"quality":'..(item and item.quality or 5)..'}'
 end
 while it:MoveNext()do entry(T.TDAccessoryTable.GetData(it.Current))end
 it=__args[0]:GetEnumerator();while it:MoveNext()do local item=it.Current.Value;if item.guid>0 and item.guid<2000000000 and not item.del then entry(T.TDAccessoryTable.GetData(item.accessoryId),item)end end
 return '{"schema":1,"heroes":['..table.concat(heroes,',')..'],"equipment":['..table.concat(gear,',')..']}'
]=]
function api.catalog(ctx)
 local g=ctx.game;local manager=g.invoke(g.find('Lens.Gameplay.Modules.Azur','AzurWorld'),'get_AccessoryMgr',{})
 local heroes=g.invoke(g.find('Azur.Gameplay.Table','TDHeroTable'),'GetAllHeroList',{})
 local heroManager=g.invoke(g.find('Lens.Gameplay.Modules.Azur','AzurWorld'),'get_heroMgr',{})
 local limits={}
 for i=0,g.invoke(heroes,'get_Count',{})-1 do local id=g.invoke(heroes,'get_Item',{'System.Int32'},i);local limit=g.invoke(heroManager,'GetHeroMaxRank',{'System.Int32'},id)
  assert(math.type(limit)=='integer'and limit>=0 and limit<=12,'Native hero rank limit is unavailable');limits[#limits+1]='['..id..']='..limit
 end
 local r=bridge.execute(g,bridge.environment(g),'local __rank_limits={'..table.concat(limits,',')..'};\n'..api.catalog_source,'@AzurLua/build-catalog',{g.get(manager,'accessoryMap')})
 ctx.write_state('loadouts.json',assert(r[1]))
end
function api.read(setting,slot)
 local prefix='slot_'..slot..'_';local spec={rank=setting(prefix..'rank',1),grade=setting(prefix..'grade',0),mode=setting(prefix..'gear_mode','inherit'),equipment={}}
 assert(math.type(spec.rank)=='integer'and spec.rank>=0 and spec.rank<=12 and math.type(spec.grade)=='integer'and spec.grade>=0 and spec.grade<=6,'临阶度或定弦无效')
 assert(spec.mode=='inherit'or spec.mode=='custom'or spec.mode=='none','装备模式无效')
 for i=1,5 do local p=prefix..'gear_'..i..'_';local e={config=setting(p..'id',0),guid=setting(p..'guid',0),level=setting(p..'level',0),quality=setting(p..'quality',5)}
  for _,v in ipairs({e.config,e.guid,e.level,e.quality})do assert(math.type(v)=='integer'and v>=0,'装备配置无效')end
  assert(e.guid<2000000000 and e.quality>=1 and e.quality<=5 and e.level<=100,'装备等级或品质无效');spec.equipment[i]=e
 end
 return spec
end
function api.literal(spec)
 local rows={};for i,e in ipairs(spec.equipment)do rows[#rows+1]='{config='..e.config..',guid='..e.guid..',level='..e.level..',quality='..e.quality..'}'end
 return '{rank='..spec.rank..',grade='..spec.grade..',mode="'..spec.mode..'",equipment={'..table.concat(rows,',')..'}}'
end
-- Shared with builder and restoration; remove only objects created by this scope.
api.cleanup_source=[=[
 local state=__AZML_TRIAL_PARTY
 if state and state.localEquipment then
  for _,record in pairs(state.localEquipment)do
   if record.map:ContainsKey(record.guid)and CS.System.Object.ReferenceEquals(record.map[record.guid],record.item)then record.map:Remove(record.guid)end
  end
  state.localEquipment=nil
 end
]=]
return api
