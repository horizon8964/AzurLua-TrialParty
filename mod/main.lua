local mod={manages_status=true}
local team=require('team')
local children,stage,pending,originalMain,revision,elapsed,catalogElapsed,statusElapsed,deadline,stopping,problem,hotkey,label,skippedSlots
local function count()local n=0;for _ in pairs(children)do n=n+1 end;return n end
local function skippedMessage()
 local rows={};for slot=0,2 do if skippedSlots[slot]then rows[#rows+1]=slot+1 end end
 return #rows>0 and '；空位 '..table.concat(rows,'、')..' 已跳过，配置保留' or ''
end
local function activeMessage()return '已应用 '..count()..' 位试用队员'..skippedMessage()..'；'..label..' 还原'end
local function all(value)
 for _,child in pairs(children)do if child.phase~=value then return false end end
 return true
end
local function report(ctx,state,message)
 local key=state..':'..message
 if ctx.team_report~=key then ctx.team_report=key;ctx.report(state,message);ctx.log('TEAM '..state..' '..message)end
end
local function request(child,action)child.action=action;child.revision=child.revision+1 end
local function restore(ctx,message)
 problem=message or problem
 if stage~='restoring' then for _,child in pairs(children)do request(child,'restore')end end
 stage='restoring';deadline=0;report(ctx,'restoring','正在还原全部试用队员')
end
local function spawn(ctx,items,world)
 children={};originalMain=world[2];deadline=0;skippedSlots={}
 for _,slot in ipairs(items.skipped or {})do skippedSlots[slot]=true end
 for _,item in ipairs(items)do
  local child={item=item,phase='waiting_world',message='',revision=0,action='',seen=false}
  local game={};for k,v in pairs(ctx.game)do game[k]=v end
  game.trial_namespace='__AZML_TRIAL_PARTY_SLOT_'..item.slot;game.trial_original_slot=originalMain
  game.trial_loadout=item.loadout
  local sub={id=ctx.id,game=game,is_team_child=true}
  sub.setting=function(key,default)
   if key=='hero_id' then return item.hero elseif key=='level' then return item.level elseif key=='slot' then return item.slot elseif key=='revision' then return tostring(child.revision) elseif key=='action' then return child.action end
   return ctx.setting(key,default)
  end
  sub.log=function(message)ctx.log('位置 '..(item.slot+1)..' '..tostring(message):gsub('F8',label))end
  sub.report=function(state,message)
   child.phase=state;child.message=tostring(message or ''):gsub('F8',label)
   if state=='preparing' then child.seen=true end
  end
  sub.key_down=function()return false end
  sub.write_state=function(name,text)ctx.write_state('slot-'..(item.slot+1)..'-'..name,text)end
  child.ctx=sub;child.mod=require('single')();child.mod.on_start(sub);children[item.slot]=child
 end
 if #items==0 then stage='ready';report(ctx,'ready',next(skippedSlots)and '当前没有已配置的可替换队员'..skippedMessage()or '三个位置均保留原角色；选择角色后应用')
 else stage='starting';report(ctx,'preparing','正在准备 '..#items..' 位试用队员')end
end
local function begin(ctx)
 local world=team.context(ctx);assert(world[1],'请先进入大世界')
 local items=team.selection(ctx,world)
 pending={items=items}
 if count()>0 then restore(ctx)else pending=nil;spawn(ctx,items,world)end
end
local function quote(value)
 return '"'..tostring(value):gsub('[%z\1-\31\\"]',function(c)if c=='"' or c=='\\' then return '\\'..c end;return string.format('\\u%04x',c:byte())end)..'"'
end
local function publish(ctx)
 local rows={}
 for slot=0,2 do local child=children[slot]
  local build=child and child.item.loadout
  rows[#rows+1]='{"slot":'..slot..',"hero_id":'..(child and child.item.hero or 0)..',"level":'..(child and child.item.level or 0)..',"rank":'..(build and build.rank or 1)..',"grade":'..(build and build.grade or 0)..',"gear_mode":'..quote(build and build.mode or 'inherit')..',"state":'..quote(child and child.phase or skippedSlots[slot]and 'skipped'or 'original')..',"message":'..quote(child and child.message or skippedSlots[slot]and '空位已跳过，配置保留'or '保留原角色')..'}'
 end
 ctx.write_state('team.json','{"schema":2,"phase":'..quote(stage)..',"hotkey":'..quote(label)..',"slots":['..table.concat(rows,',')..']}')
end
function mod.on_start(ctx)
 children={};skippedSlots={};stage='waiting_world';pending=nil;originalMain=nil;revision=ctx.setting('revision','');elapsed=0;catalogElapsed=10;statusElapsed=0;deadline=0;stopping=false;problem=nil;hotkey=require('hotkey').new();label=require('hotkey').binding(ctx.setting).label
 ctx.team_report=nil;report(ctx,'waiting_world','等待大世界编队就绪')
end
function mod.on_tick(ctx,dt)
 if stopping then return end
 dt=math.min(dt,1);elapsed=elapsed+dt;catalogElapsed=catalogElapsed+dt;statusElapsed=statusElapsed+dt;deadline=deadline+dt
 for _,child in pairs(children)do
  local ok,err=pcall(child.mod.on_tick,child.ctx,dt)
  if not ok then child.phase='failed';child.message=tostring(err);problem=child.message;pending=nil;restore(ctx,problem)end
 end
 if stage=='waiting_world' and elapsed>=1 then
  elapsed=0;local ok,world=pcall(team.context,ctx)
  if ok and world[1] then stage='ready';report(ctx,'ready','三个位置可分别选角；'..label..' 应用或还原')end
 end
 if stage=='waiting_world' then
  if statusElapsed>=.5 then statusElapsed=0;local ok,err=pcall(publish,ctx);if not ok then ctx.log('Team status deferred: '..tostring(err))end end
  return
 end
 if stage=='starting' then
  if all('ready') then for _,child in pairs(children)do request(child,'apply')end;stage='applying';deadline=0 end
 elseif stage=='applying' or stage=='switching' then
  local failed
  for _,child in pairs(children)do if child.phase=='restoring' or child.phase=='failed' or child.seen and child.phase=='ready' then failed=child.message end end
  if failed or deadline>35 then pending=nil;restore(ctx,failed or '编队创建超时')
  elseif all('active') then
   local ok,verified=pcall(team.control,ctx,originalMain)
   if ok and verified then stage='active';report(ctx,'active',activeMessage())else stage='switching' end
  end
 elseif stage=='active' then
  local lost=false
  for _,child in pairs(children)do if child.phase=='ready' or child.phase=='restoring' or child.phase=='failed' then lost=true;problem=child.message end end
  if lost then pending=nil;restore(ctx,problem)
  elseif all('active') then report(ctx,'active',activeMessage())
  else report(ctx,'syncing','正在保持三位试用配置；'..label..' 可还原')end
 elseif stage=='restoring' then
  if all('ready') then
   local clear=true
   for _,child in pairs(children)do local ok,value=pcall(child.mod.on_stop,child.ctx);if not ok or value==false then clear=false end end
   if clear then
    children={};skippedSlots={};stage='ready'
    if pending then local items=pending.items;pending=nil;local ok,world=pcall(team.context,ctx)
     if ok and world[1] then spawn(ctx,items,world)else report(ctx,'ready','已还原；请进入大世界后重新应用')end
    else report(ctx,'ready',problem and '已还原全部队员：'..problem or '原队伍已还原；'..label..' 可再次应用');problem=nil end
   end
  end
 end
 if stage~='waiting_world' and elapsed>=2 then
  elapsed=0
  local ok,err=pcall(function()require('catalog').roster(ctx);if catalogElapsed>=10 then require('catalog').generate(ctx);catalogElapsed=0 end end)
  if ok and catalogElapsed==0 then local good,why=pcall(function()require('loadout').catalog(ctx)end);if not good then ctx.log('Build catalog deferred: '..tostring(why))end end
  if not ok then ctx.log('Team catalog refresh deferred: '..tostring(err))end
 end
 local pressed;pressed,label=hotkey(ctx.setting,ctx.key_down,team.focused(ctx),function()return team.typing(ctx)end)
 local current=ctx.setting('revision','');local action
 if current~=revision then revision=current;action=ctx.setting('action','')end
 if pressed then action=count()>0 and 'restore' or 'apply' end
 if action=='restore' then pending=nil;restore(ctx)
 elseif action=='apply' then
  local ok,err=pcall(begin,ctx)
  if not ok then report(ctx,stage=='active' and 'active' or 'ready','配置未应用：'..tostring(err))end
 end
 if statusElapsed>=.5 then statusElapsed=0;local ok,err=pcall(publish,ctx);if not ok then ctx.log('Team status deferred: '..tostring(err))end end
end
function mod.on_stop(ctx)
 stopping=true;pending=nil
 local errors={}
 for _,child in pairs(children)do local ok,value=pcall(child.mod.on_stop,child.ctx);if not ok or value==false then errors[#errors+1]=tostring(value)end end
 assert(#errors==0,'等待全部原队员还原：'..table.concat(errors,'；'))
 children={};return true
end
return mod
