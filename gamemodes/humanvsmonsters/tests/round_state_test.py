"""Passive authoritative round foundation, atomic public snapshot and late join."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
server=LuaRuntime(unpack_returned_tuples=True)
server.execute(r'''
SERVER=true CLIENT=false
now=100
function CurTime() return now end
HVM={Config={}}
wire=nil;writes=0
function SetGlobalString(k,v) assert(k=='HVM.Round.State');wire=v;writes=writes+1 end
''')
server.globals().HVM.Config.Rounds=server.execute((ROOT/"config/gameplay/rounds.lua").read_text("utf-8-sig"))
# The new beta defaults enable the driver on a fresh map. This focused test
# deliberately exercises the independent disabled/passive state contract.
server.execute("assert(HVM.Config.Rounds.Enabled and HVM.Config.Rounds.Automatic and not HVM.Config.Rounds.Preview);HVM.Config.Rounds.Enabled=false;HVM.Config.Rounds.Preview=true")
def load(runtime,path):
    runtime.execute((ROOT/path).read_text("utf-8-sig"),name=path)
load(server,"rounds/sh_round_state.lua")
load(server,"rounds/sv_round_state.lua")
server.execute(r'''
local r=HVM.Round
local s=r.GetState()
assert(not HVM.Config.Rounds.Enabled and HVM.Config.Rounds.Preview)
assert(s.Phase=='idle' and s.Round==0 and s.HumanScore==0 and s.MonsterScore==0 and r.GetRemaining()==0)
assert(writes==1 and not r.Begin() and not r.SetPhase('active') and not r.SetScores(2,3) and not r.Reset())
assert(writes==1)
HVM.Config.Rounds.Enabled=true
assert(r.Begin())
s=r.GetState();assert(s.Phase=='warmup' and s.Round==1 and s.EndsAt==115 and r.GetRemaining()==15)
s.Phase='active';assert(r.GetState().Phase=='warmup')
assert(not r.Begin() and not r.SetPhase('active') and not r.SetPhase('preparation',-1))
assert(writes==2)
now=120;assert(r.GetRemaining()==0 and r.GetState().Phase=='warmup') -- passive expiry
assert(r.SetPhase('preparation',30));assert(r.GetState().EndsAt==150)
now=151;assert(r.GetRemaining()==0 and r.GetState().Phase=='preparation')
assert(r.SetPhase('active',300));assert(r.GetRemaining()==300)
assert(not r.SetScores(nil,2) and not r.SetScores(-1,0) and not r.SetScores(1/0,0) and not r.SetScores(0.5,0))
assert(r.SetScores(2,3));assert(r.SetScores(2,3))
assert(writes==5) -- same score never duplicates network writes
s=r.GetState();assert(s.Phase=='active' and s.HumanScore==2 and s.MonsterScore==3 and s.Revision==4)
assert(r.Decode(wire).HumanScore==2)
assert(not r.Decode('garbage') and not r.Decode('1|active|1|0.000|999999|0|1'))
''')
load(server,"rounds/sv_round_state.lua")
server.execute("assert(HVM.Round.GetState().Phase=='active' and writes==5)")
client=LuaRuntime(unpack_returned_tuples=True)
client.execute(r'''
SERVER=false CLIENT=true
now=151
function CurTime() return now end
HVM={Config={Rounds={Enabled=true}}}
function GetGlobalString(k,d) assert(k=='HVM.Round.State');return wire or d end
''')
client.globals().wire=server.globals().wire
load(client,"rounds/sh_round_state.lua")
client.execute(r'''
local r=HVM.Round;local s=r.GetState()
assert(s.Phase=='active' and s.Round==1 and s.HumanScore==2 and s.MonsterScore==3)
assert(r.GetRemaining(s)==300 and not r.SetScores and not r.Begin and not r.SetPhase)
HVM.Config.Rounds.Enabled='false'
assert(r.GetState().Phase=='idle' and r.GetRemaining()==0)
HVM.Config.Rounds.Enabled=true
s.HumanScore=123;assert(r.GetState().HumanScore==2)
wire='broken';assert(r.GetState().Phase=='idle' and r.GetRemaining()==0)
''')
server.execute(r'''
local r=HVM.Round
assert(r.SetPhase('finished',10) and not r.SetScores(3,3))
assert(r.SetPhase('mapvote',30) and r.SetDeadline(now+5) and r.GetState().EndsAt==now+5)
assert(r.Reset(true) and r.GetState().Round==1 and r.GetState().Phase=='idle' and r.GetState().HumanScore==2)
assert(r.Begin(0,true) and r.GetState().Round==2 and r.GetRemaining()==0 and r.GetState().MonsterScore==3)
assert(r.SetPhase('preparation',0) and r.CancelStart() and r.GetState().Round==1)
assert(r.ResetMapCounters() and r.GetState().Round==0 and r.GetState().HumanScore==0)
HVM.Config.Rounds.Enabled=false
''')
load(server,"rounds/sv_round_state.lua")
server.execute("assert(HVM.Round.GetState().Phase=='idle' and not HVM.Round.Begin())")
client.globals().wire=server.globals().wire
client.execute("assert(HVM.Round.GetState().Phase=='idle')")
print("PASS: passive disabled mode, explicit server-only phase/score API, atomic snapshot, late join, expiry, refresh, validation and reset")

# Version 3 publishes a preparation substage and its deadline atomically.
server.execute(r"""
local r=HVM.Round;HVM.Config.Rounds.Enabled=true
assert(r.Decode('2|preparation|1|120.000|0|0|1|3').PrepStage=='grace')
assert(not r.Decode('3|preparation|1|120.000|0|0|1|3|none'))
assert(not r.Decode('3|active|1|120.000|0|0|1|3|grace'))
assert(r.Begin(1));assert(r.SetPhase('preparation',30,'selection'))
local a=r.GetState();local n=writes
assert(a.PrepStage=='selection' and wire:sub(1,2)=='3|')
assert(not r.SetPreparationStage('release',now+10) and writes==n)
assert(r.SetPreparationStage('setup',now+3));local b=r.Decode(wire)
assert(b.PrepStage=='setup' and b.EndsAt==now+3 and b.Revision==a.Revision+1 and writes==n+1)
assert(r.SetPreparationStage('reveal',now+3));local reveal=r.Decode(wire)
assert(reveal.PrepStage=='reveal' and reveal.EndsAt==now+3 and reveal.Revision==b.Revision+1 and writes==n+2)
assert(r.SetPreparationStage('grace',now+20));local c=r.Decode(wire)
assert(c.PrepStage=='grace' and c.EndsAt==now+20 and c.Revision==reveal.Revision+1 and writes==n+3)
assert(r.SetPreparationStage('release',now+6));assert(r.SetPhase('active',20))
assert(r.GetState().PrepStage=='none')
""")
client.globals().wire=server.globals().wire
client.execute("assert(HVM.Round.GetState().Phase=='active' and HVM.Round.GetState().PrepStage=='none')")
print("PASS: v3 preparation stage/deadline atomicity, invalid transition and v2 compatibility")

server.execute(r"""
local r=HVM.Round;local a=r.GetState();local n=writes
assert(a.Phase=="active")
assert(not r.Finish(15,0,-1,3) and not r.Finish(15,0,1,21) and not r.Finish(-1,1,0,3))
assert(writes==n and r.GetState().Revision==a.Revision)
assert(r.Finish(15,2,1,4))
local b=r.Decode(wire)
assert(writes==n+1 and b.Revision==a.Revision+1 and b.Phase=="finished" and b.EndsAt==now+15)
assert(b.HumanScore==2 and b.MonsterScore==1 and b.PlannedRounds==4)
assert(not r.Finish(15,5,0,4) and writes==n+1)
""")
print("PASS: atomic finish phase/score/planned/deadline one revision; failed and duplicate transitions do not write")
