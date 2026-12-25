"""Bounded visual typing motion; native TextEntry content and caret untouched."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.globals().py_len=len
lua.execute(r'''
now=0;function RealTime() return now end
function IsValid(p) return p and not p.invalid end
function math.Clamp(v,a,b) return math.max(a,math.min(b,v)) end
utf8={len=function(s) return py_len(s) end}
HVM={LuaRoot="humanvsmonsters/gamemode/",Chat={},Config={Chat={MessageCooldown=.5,TypingAnimation={Enabled=true,Duration=.18,MaxGlyphs=4}}}}
local hooks={};hook={Add=function(event,id,fn) hooks[event]=fn end}
function runReload() return hooks.OnReloaded() end
commands={};concommand={Add=function(name,fn) commands[name]=fn end}
incomingDuration=.31;incomingSounds=false;badConfig=false
function include(path)
 assert(path=="humanvsmonsters/gamemode/config/gameplay/chat.lua")
 if badConfig then error("partial edit") end
 return {TypingAnimation={Enabled=true,Duration=incomingDuration,MaxGlyphs=3},MessageCooldown=99,MessageSounds=incomingSounds}
end
measurements,draws,staticRuns,nativeSpans,depth,matrices=0,{},{},{},0,0
local function clip(l,t,r,b,on) scissor={l=l,t=t,r=r,b=b,on=on} end
-- Native VGUI establishes clipping independently. Any attempt by the typing
-- layer to write external render scissor state is the popup-flicker regression.
render={SetScissorRect=function() error("typing must not mutate global scissor") end}
function setNativeClip(l,t,r,b) clip(l,t,r,b,true) end
surface={SetFont=function() end,GetTextSize=function(s) measurements=measurements+1;return py_len(s)*9,20 end,
 SetTextColor=function() end,SetTextPos=function(x,y) penX,penY=x,y end,
 GetPanelPaintState=function()
  return {translate_x=screenX,translate_y=screenY,scissor_enabled=true,
    scissor_left=screenX,scissor_top=screenY+1,scissor_right=screenX+p.w-1,scissor_bottom=screenY+p.h-1}
 end,
 DrawRect=function() error('animation must not overlay a translucent rectangle') end,
 DrawText=function(s)
  if depth==0 then
    staticRuns[#staticRuns+1]={text=s,x=penX}
    return
  end
  assert(depth==1)
  -- Source surface adds absolute panel origin BEFORE applying model matrix.
  local ax,ay=screenX+penX+4.5,screenY+penY+20
  local actualX,actualY=activeMatrix.sx*ax+activeMatrix.tx,activeMatrix.sy*ay+activeMatrix.ty
  assert(math.abs(actualX-ax)<.001 and math.abs(actualY-ay)<.001,'glyph slipped away from screen-space pivot')
  assert(scissor.on and scissor.l<=ax and scissor.r>=ax,'glyph must stay inside its cell')
  local glyphTop=activeMatrix.sy*(screenY+penY)+activeMatrix.ty
  assert(math.abs((actualY-glyphTop)-20*lastScale)<.001,'glyph must rise from stationary bottom')
  draws[#draws+1]={text=s,x=penX,y=penY,scale=lastScale,screenX=actualX,screenY=actualY,top=glyphTop,clipL=scissor.l,clipR=scissor.r}
 end}
function Vector(x,y,z) return {x=x,y=y,z=z} end
function Matrix()
 matrices=matrices+1
 return {Identity=function(self) self.tx,self.ty,self.sx,self.sy=0,0,1,1 end,
 Translate=function(self,v) self.tx=self.tx+self.sx*v.x;self.ty=self.ty+self.sy*v.y end,
 Scale=function(self,v) self.sx=self.sx*v.x;self.sy=self.sy*v.y;lastScale=v.y end}
end
cam={PushModelMatrix=function(m,multiply) assert(not multiply);activeMatrix=m;depth=depth+1 end,PopModelMatrix=function() depth=depth-1 end}
KEY_LCONTROL=1;KEY_RCONTROL=2;control=false
input={IsKeyDown=function() return control end}
p={text='',caret=0,from=0,to=0,sx=0,sy=0,focus=true,w=1000,h=34}
screenX,screenY=543,713
function p:LocalToScreen(x,y) return screenX+x,screenY+y end
function p:DrawTextEntryText(text,selection,cursor)
 nativeSpans[#nativeSpans+1]={l=scissor.l,r=scissor.r,t=scissor.t,b=scissor.b,alpha=text.a,cursor=cursor.a}
end
function p:GetText() return self.text end
function p:GetCaretPos() return self.caret end
function p:GetSelectedTextRange() return self.from,self.to end
function p:GetScrollStartIndexes() return self.sx,self.sy end
function p:HasFocus() return self.focus end
function p:IsProportional() return self.proportional==true end
function p:GetWide() return self.w end
function p:GetTall() return self.h end
''')
lua.execute((ROOT/"chat/cl_typing_motion.lua").read_text("utf-8-sig"))
lua.execute(r'''
local m=HVM.Chat.CreateTypingMotion('HVM.UI.ChatOpenBody')
local function change(value,caret)
 p.text,p.caret=value,caret or utf8.len(value)
 m:Changed(p,value)
end
local function paint()
 draws,staticRuns,nativeSpans={},{},{}
 local before=measurements
 setNativeClip(screenX,screenY+1,screenX+p.w-1,screenY+p.h-1)
 local white={a=255}
 if not m:Paint(p,p.w,p.h,white,white,white) then p:DrawTextEntryText(white,white,white) end
 assert(depth==0 and measurements==before) -- no measurements on Paint
 assert(scissor.on and scissor.l==screenX and scissor.r==screenX+p.w-1
    and scissor.t==screenY+1 and scissor.b==screenY+p.h-1) -- VGUI parent clip untouched
 assert(#nativeSpans==1 and nativeSpans[1].cursor==255)
 if #draws>0 then
  assert(nativeSpans[1].alpha==0,'native text must be transparent when custom glyphs are drawn')
  -- Every visible codepoint is rendered exactly once (native glyph alpha=0),
  -- in cached stationary chunks or animated one-character records.
  local count=0
  for _,run in ipairs(staticRuns) do count=count+utf8.len(run.text) end
  assert(count+#draws==utf8.len(p.text)-p.sx)
 else assert(nativeSpans[1].alpha==255 and #staticRuns==0) end
end
paint();assert(#draws==0 and measurements==0 and matrices==1)
change('A');paint()
assert(#draws==1 and draws[1].text=='A' and draws[1].scale<.2 and draws[1].x==3 and p.text=='A' and p.caret==1)
assert(#nativeSpans==1 and nativeSpans[1].alpha==0 and #staticRuns==0)
now=.04;paint();assert(draws[1].scale<.4) -- still perceptibly small
now=.11;paint();assert(#draws==1 and draws[1].scale>1)
-- Peak at 80% of duration, then visibly settle to exactly 1 without bobbing.
now=.144;paint();assert(math.abs(draws[1].scale-1.18)<.001 and draws[1].top<screenY+7)
now=.171;paint();assert(draws[1].scale>1 and draws[1].scale<1.04)
now=.1799;paint();assert(math.abs(draws[1].scale-1)<.001)
-- Drag/resize of the chat's ancestor must not leave the glyph at old position.
screenX,screenY=1107,241;paint();assert(draws[1].screenX==screenX+7.5 and draws[1].screenY==screenY+27)
now=.19;paint();assert(#draws==0 and #m.Active==0)
change('AЖ');paint();assert(#draws==1 and draws[1].text=='Ж' and draws[1].x==12)
now=.20;change('AЖ5');paint();assert(#draws==2 and draws[2].text=='5' and draws[2].x==21 and #nativeSpans==1 and staticRuns[1].text=='A')
now=.21;change('AЖ5x');change('AЖ5xx');change('AЖ5xxx');paint();assert(#draws==4 and #m.Active==4)
local oldMeasurements=measurements;change('AЖ5xxxx');assert(measurements==oldMeasurements) -- cached character
paint();assert(#draws==4 and matrices==1)
-- Paste, delete, insertion and complex text always retain normal native drawing.
change('pasted text');paint();assert(#draws==0)
change('pasted tex');paint();assert(#draws==0)
change('Xpasted tex',1);paint();assert(#draws==0)
m:Reset('');p.text='';p.caret=0;change('😀');paint();assert(#draws==0)
change('😀A');paint();assert(#draws==0)
m:Reset('');p.text='';p.caret=0;control=true;change('A');paint();assert(#draws==0);control=false
change('AB');p.from=0;p.to=2;paint();assert(#draws==0);p.from=0;p.to=0
change('ABC');p.caret=1;paint();assert(#draws==0)
change('ABCD');p.sx=1;paint();assert(#draws==1 and draws[1].x==21);p.sx=0
change('ABCDE');p.focus=false;paint();assert(#draws==0);p.focus=true
change('ABCDEF');p.proportional=true;paint();assert(#draws==0);p.proportional=false
change('ABCDEFG');p.w=30;paint();assert(#draws==0)
-- The native scroll index changes as the caret reaches the end. Cyrillic
-- counts as one character, not two bytes. New glyph remains animated.
m:Reset('AБВГД');p.text='AБВГД';p.caret=5
p.sx=4;change('AБВГД8');paint();assert(#draws==1 and draws[1].x==12 and draws[1].text=='8')
p.sx=5;paint();assert(#draws==1 and draws[1].x==3)
p.sx=0;p.w=1000;m:Reset('ABCDEFG');p.text='ABCDEFG';p.caret=7
change('ABCDEFGH');HVM.Config.Chat.TypingAnimation.Enabled=false;paint();assert(#draws==0)
HVM.Config.Chat.TypingAnimation.Enabled=true;change('ABCDEFGHI');paint();assert(#draws==1)
m:Reset('restored draft');p.text='restored draft';paint();assert(#draws==0)
-- No timers, per-character panel creation, mutation of the native caret or
-- string, or extra work when animation is no longer active.
assert(matrices==1 and p.text=='restored draft')
-- Re-read only local visual settings on explicit command/AutoRefresh; no
-- unrelated gameplay parameters, no failed edit clobbering good values.
assert(runReload()==nil and HVM.Config.Chat.TypingAnimation.Duration==.31)
assert(HVM.Config.Chat.MessageCooldown==.5 and HVM.Config.Chat.MessageSounds==false)
badConfig=true;runReload();assert(HVM.Config.Chat.TypingAnimation.Duration==.31)
badConfig=false;incomingDuration=.26;commands.hvm_typing_motion_reload()
assert(HVM.Config.Chat.TypingAnimation.Duration==.26)
m:Reset('');p.text='';p.caret=0;change('9');assert(m.Active[1].duration==.26)
commands.hvm_typing_motion_status()
''')
print("PASS: native caret and exactly-once glyphs, fixed bottom pivot and 18% late overshoot/settle, parent clip, long-scroll Cyrillic/digits, config reload")
