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
HVM={UI={DrawRoleReveal=function(monster,w,h,elapsed,duration)assert(not monster and w==2048 and h==864 and duration==3);calls=calls+1;last=elapsed end},Constants={Team={HUMANS=1}},Round={GetState=function()return state end},Config={Rounds={Roles={HumanRevealSeconds=3}}}}
hook={Add=function(_,_,f)paint=f end}
""")
r.execute((Path(__file__).resolve().parents[1]/'gamemode/ui/cl_round_role_reveal.lua').read_text('utf-8-sig'))
r.execute(r"""
paint();assert(calls==1 and last==0)
now=101.5;paint();assert(calls==2 and last==1.5)
player.team=2;paint();assert(calls==2)
player.team=1;player.status='waiting_human';paint();assert(calls==2)
player.status='alive';player.participant=false;paint();assert(calls==2)
player.participant=true;state.PrepStage='grace';paint();assert(calls==2)
state.PrepStage='reveal';state.Phase='active';paint();assert(calls==2)
state.Phase='preparation';state.EndsAt=104;state.Round=3;paint();assert(calls==3 and last==.5)
""")
print('PASS: authoritative human-only reveal, time progression, phase and spectator cleanup')
