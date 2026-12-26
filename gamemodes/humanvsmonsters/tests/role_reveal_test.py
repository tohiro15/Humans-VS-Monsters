"""Authoritative role reveal visibility/clock, independent of client menu actions."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
r=LuaRuntime(unpack_returned_tuples=True)
r.execute(r"""
CLIENT=true;now=100;calls=0
state={Phase='preparation',PrepStage='reveal',Round=2,EndsAt=103}
player={participant=true,team=1,status='alive'}
function player:GetNW2Bool()return self.participant end
function player:GetNW2Int()return self.team end
function player:GetNW2String()return self.status end
function LocalPlayer()return player end
function IsValid(p)return p~=nil end
function CurTime()return now end
function ScrW()return 2048 end function ScrH()return 864 end
math.Clamp=function(v,a,b)return math.max(a,math.min(b,v))end
HVM={UI={DrawRoleReveal=function(monster,w,h,elapsed,duration)assert(not monster and w==2048 and h==864 and duration>0 and duration<=3);calls=calls+1;last=elapsed;lastDuration=duration end},Constants={Team={HUMANS=1}},Round={GetState=function()return state end},Config={Rounds={Roles={HumanRevealSeconds=3}}}}
hook={Add=function(event,id,f)assert(event=='PostRenderVGUI' and id=='HVM.Round.HumanRoleReveal');paint=f end,Remove=function(event,id)assert(event=='PostDrawHUD' and id=='HVM.Round.HumanRoleReveal');removed=true end}
""")
r.execute((Path(__file__).resolve().parents[1]/'gamemode/ui/cl_round_role_reveal.lua').read_text('utf-8-sig'))
r.execute(r"""
paint();assert(removed and calls==1 and last==0 and lastDuration==3)
now=101.5;paint();assert(calls==2 and last==1.5)
player.team=2;paint();assert(calls==2)
player.team=1;player.status='waiting_human';paint();assert(calls==2)
player.status='alive';player.participant=false;paint();assert(calls==2)
player.participant=true;state.PrepStage='grace';paint();assert(calls==2)
state.PrepStage='reveal';state.Phase='active';paint();assert(calls==2)
state.Phase='preparation';state.EndsAt=104;state.Round=3;paint();assert(calls==3 and last==0 and lastDuration==2.5)
now=102.5;paint();assert(calls==4 and last==1 and lastDuration==2.5)
now=104;paint();assert(calls==4,"expired state cannot keep covering actual gameplay")
-- Phase replication may lead the NW2 role tuple. Late valid humans still get
-- the complete normalized visual timeline within the real remaining time.
state.Round=4;state.EndsAt=107;player.status='waiting_human';paint();assert(calls==4)
now=106;player.status='alive';paint();assert(calls==5 and last==0 and lastDuration==1)
now=106.4;paint();assert(calls==6 and math.abs(last-.4)<1e-6)
state.PrepStage='grace';paint();assert(calls==6)
""")
print('PASS: final VGUI human reveal priority, authoritative time, late role compression, expiry and spectator cleanup')
