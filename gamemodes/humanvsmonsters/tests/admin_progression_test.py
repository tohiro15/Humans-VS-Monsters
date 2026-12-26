"""Actual HVM SAM command descriptors, shared cached XP and real SQLite persistence."""
from pathlib import Path
from runpy import run_path
root=Path(__file__).resolve().parents[1]
fixture=run_path(str(root/"tests/profile_stats_test.py"))
lua,db=fixture["lua"],fixture["db"]
lua.globals().HVM.Config.Progression=lua.execute((root/"tests/fixtures/progression.lua").read_text("utf-8"))
lua.execute((root/"gamemode/players/sv_progression.lua").read_text("utf-8"))
lua.execute(r"""
SERVER=true;SAM_LOADED=false;commands={};sam={command={}}
function sam.command.new(name)
 local c={name=name,args={}}
 function c:SetCategory(v) self.category=v;return self end
 function c:SetPermission(v,rank) self.permission=v;self.rank=rank;return self end
 function c:AddArg(name,options) self.args[#self.args+1]={name,options};return self end
 function c:Help(v)self.help=v;return self end
 function c:OnExecute(fn)self.run=fn;return self end
 function c:End()commands[name]=self end
 return c
end
p.invalid=false;hook.Run("PlayerInitialSpawn",p)
""")
lua.execute((root.parents[1]/"addons/[admin-system] sam/lua/sam/modules/hvm_progression.lua").read_text("utf-8"))
lua.execute(r"""
local s=HVM.Stats
for _,name in ipairs({'addxp','removexp','addlevel','removelevel'}) do
 local c=commands[name];assert(c and c.category=='Система уровня' and c.rank=='superadmin' and c.permission~='')
 assert(c.args[1][1]=='player' and c.args[1][2]==nil and c.args[2][1]=='number')
end
local function current()return s.EffectiveXP(s.Cached(p.id))end
local function command(name,n) commands[name].run(q,{p},n) end
local prev=current();command('addxp',25);assert(current()==prev+25)
command('removexp',25);assert(current()==prev)
command('removexp',2147483647);assert(current()==0)
command('addxp',50);assert(current()==50 and s.ProfileSnapshot(p).profile.level==0)
command('addlevel',1);assert(current()==175 and s.ProfileSnapshot(p).profile.level==1)
command('removelevel',1);assert(current()==50)
command('addlevel',100);assert(s.ProfileSnapshot(p).profile.level==100)
command('addlevel',1);assert(s.ProfileSnapshot(p).profile.level==100)
command('removelevel',100);assert(current()==0)
command('addxp',75);assert(current()==75)
commands.addxp.run(q,{bot},100);assert(current()==75 and not s.Records[bot.id])
commands.addxp.run(q,{p},0/0);assert(current()==75)
commands.removexp.run(q,{p},-1);assert(current()==75)
assert(s.ProfileSnapshot(p).profile.xp==75 and s.Records[p.id].ProfileDirty)
s.FlushAll();assert(current()==75)
-- Lose process cache to mimic restart; replay actual saved SQLite row.
s.Records[p.id]=nil;hook.Run("PlayerInitialSpawn",p)
assert(current()==75 and s.ProfileSnapshot(p).profile.xp==75)
-- Earn normal positive progress after a debit, without modifying debit.
assert(s.CreditXP(p.id,30)==30 and current()==105 and s.ProfileSnapshot(p).profile.level==1)
s.FlushAll();assert(current()==105)
""")
gross,debit=db.execute("SELECT xp,xp_debited FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()
assert gross-debit==105 and debit>0
print("PASS real SAM commands/category/default permissions, +/- XP/levels, no underflow/bots, F4 dirty and SQLite restart/debit persistence")

# Actual SQLite COMMIT failure must not be reported as durable; cache keeps
# the mutation exactly once and the normal flush retries that same delta.
lua.execute(r"""
local s=HVM.Stats;local query=sql.Query;local fail=true
sql.Query=function(statement) if fail and statement=="COMMIT" then fail=false;return false end;return query(statement) end
local ok,message,changed,durable=s.AdjustXP(p,"xp",-5)
assert(ok and changed and not durable and message:find("не сохранено",1,true))
assert(s.EffectiveXP(s.Cached(p.id))==100 and s.Records[p.id].Pending.xp_debited==5)
sql.Query=query
""")
assert db.execute("SELECT xp-xp_debited FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()[0]==105
lua.execute(r"""
local s=HVM.Stats;s.FlushAll();s.FlushAll()
assert(s.EffectiveXP(s.Cached(p.id))==100 and not s.Records[p.id].Pending.xp_debited)
local ok,message,changed,durable=s.AdjustXP(p,"xp",1)
assert(ok and changed and durable and message:find("Сохранено на диск",1,true))
""")
assert db.execute("SELECT xp-xp_debited FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()[0]==101
print("PASS real SQLite commit failure reports pending, normal retry commits once, success explicitly durable")
