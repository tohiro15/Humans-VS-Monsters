"""Managed Huggy: gesture cycle, one native delayed batch, session authority."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
function IsValid(p)return type(p)=="table" and not p.removed end
function isfunction(f)return type(f)=="function" end
function isnumber(n)return type(n)=="number" end
local vec={};vec.__index=vec;function Vector(x,y,z)return setmetatable({x=x,y=y,z=z},vec)end
function vec.__mul(a,n)return Vector(a.x*n,a.y*n,a.z*n)end
now=100;function CurTime()return now end
chosen=1;math.random=function(a,b)assert(a==1 and b==2);return chosen end
local mon={FindSpawn=function()return Vector(0,0,0)end};HVM={Monsters=mon,Round={},AdminDuty={}}
function mon.ResolvePlayer(b)return b.owner and b.owner.HVM_BodySession and b.owner.HVM_BodySession.body==b and b.owner or nil end
function mon.IsRestrictedOwner(p)return p.restricted end
function HVM.AdminDuty.IsNonCombatant(p)return p.duty end
function HVM.Round.CanCombat(p)return p.combat end
function HVM.Round.GetParticipant(p)return p.record end
local noop=function()end
function ErrorNoHalt(s)errors=(errors or 0)+1 end
local methods={}
function methods:Timer(delay,fn) self.timers[#self.timers+1]={delay=delay,fn=fn} end
function methods:GetTable() return self end
function methods:AttackFunction()
 self.attacks=self.attacks+1
 if self.failAttack then error("native failure") end
 self:Timer(.4,function(ent)ent.hitBatches=ent.hitBatches+1;ent.hits=ent.hits+2;ent.sounds=ent.sounds+1 end)
end
function methods:FaceEnemy(cycle,layer) self.faced=self.faced+1;self.lastLayer=layer end
function methods:GetCooldown()return self.cooldown end
function methods:SetCooldown(k,v)assert(k=="Wat" and v==1);self.cooldown=v end
function methods:IsPlayingSequence(s)return self.playing==s end
function methods:PlaySequence(s,rate,fn)
 assert(rate==1);self.plays=self.plays+1;self.seq=s;self.cb=fn
 if self.failGesture then return 0 end
 self.playing=s;return 1.5
end
function methods:Spawn()
 -- Mirrors native CustomInitialize capture of both event handlers by value.
 self.nativeEvents={attack1=self.AttackFunction,attack2=self.AttackFunction}
end
function methods:Possess(p)assert(self:CanPossess(p));self.owner=p;return "ok" end
function methods:IsPossessor(p)return self.owner==p end
function methods:IsMarkedForDeletion()return self.marked end
function methods:OnMeleeAnims()error("unpatched native path")end
function make()
 local b=setmetatable({IsDrGNextbot=true,CollisionBounds=Vector(10,10,20),ModelScale=1,
  SetPos=noop,Activate=noop,SetAIDisabled=noop,Dispossess=noop,attacks=0,hits=0,hitBatches=0,sounds=0,plays=0,faced=0,timers={},cooldown=0},{__index=methods})
 local p={DrG_IsPossessing=noop,Alive=function(self)return self.alive end,alive=true,combat=true,record={}}
 local session={body=b,linked=false};p.HVM_BodySession=session
 assert(HVM.Monsters.DrG.Spawn(p,{EntityClass="npc_drg_huggy_wuggy"},session));session.linked=true
 return b,p,session
end
function finish(b) b.playing=nil;b.cooldown=0 end
function deliver(b) local t=table.remove(b.timers,1);assert(t and t.delay==.4);t.fn(b) end
function begin(b,which) chosen=which;b:OnMeleeAnims();assert(b.seq=="attack"..which);return b.cb end
''')
lua.execute((ROOT/"monsters/sv_drg.lua").read_text(encoding="utf-8"))
lua.execute(r'''
b,p,s=make();local cb=begin(b,1);assert(b.cooldown==1 and b.plays==1)
for i=1,30 do b.nativeEvents.attack1(b);cb(b,.44,7) end
assert(b.attacks==0 and #b.timers==0 and b.faced==30 and b.lastLayer==7)
for i=1,30 do cb(b,.45,7);b.nativeEvents.attack1(b) end
assert(b.attacks==1 and #b.timers==1 and b.faced==60)
b.cooldown=0;b:OnMeleeAnims();assert(b.plays==1) -- still playing, even cooldown expired
deliver(b);assert(b.hits==2 and b.hitBatches==1 and b.sounds==1)
assert(b:Timer(.1,function()end)==nil and b.timers[1].delay==.1);table.remove(b.timers,1)
finish(b);local old=cb;cb=begin(b,2);old(b,.9,7);assert(b.attacks==1)
cb(b,.049,8);assert(b.attacks==1);for i=1,30 do cb(b,.05,8);b.nativeEvents.attack2(b) end
assert(b.attacks==2 and #b.timers==1);deliver(b);assert(b.hits==4 and b.sounds==2)
assert(cb(b,1,8)==true) -- DrG stalled terminal cycle can finish
-- Failed/aborted gestures do not fire, even stale callbacks.
finish(b);b.failGesture=true;cb=begin(b,1);cb(b,.9,7);assert(b.attacks==2);b.failGesture=false
finish(b);cb=begin(b,1);now=102.1;assert(cb(b,.9,7)==true and b.attacks==2)
-- Delayed native batch is denied before damage, force or audio on lost authority.
for _,case in ipairs({"combat","restricted","duty","alive","record","session","dying","releasing","marked"}) do
 now=100;local body,owner,session=make();local f=begin(body,1);f(body,.45,3);assert(body.attacks==1 and #body.timers==1)
 if case=="combat" then owner.combat=false elseif case=="restricted" then owner.restricted=true elseif case=="duty" then owner.duty=true elseif case=="alive" then owner.alive=false elseif case=="record" then owner.record={} elseif case=="session" then owner.HVM_BodySession={} elseif case=="dying" then session.dying=true elseif case=="releasing" then session.releasing=true else body.marked=true end
 deliver(body);assert(body.hits==0 and body.sounds==0,case)
end
-- Invalid request/cooldown and mid-gesture restrictions never schedule a hit.
now=100;b,p,s=make();p.restricted=true;b:OnMeleeAnims();assert(b.plays==0);p.restricted=false;b.cooldown=1;b:OnMeleeAnims();assert(b.plays==0)
b.cooldown=0;cb=begin(b,1);p.combat=false;assert(cb(b,.45,3)==true and b.attacks==0);p.combat=true;assert(cb(b,.9,3)==true and b.attacks==0) -- denied gesture cannot resume
finish(b);b.failAttack=true;cb=begin(b,1);assert(cb(b,.45,3)==true and errors==1);assert(rawget(b,"Timer")==nil);b:Timer(.1,function()end);assert(b.timers[1].delay==.1)
''')
print("PASS: managed Huggy pre-spawn event capture, actual cycle thresholds, exact-once native multi-hit + audio, overlap/stale/failed gesture and delayed combat restrictions")
