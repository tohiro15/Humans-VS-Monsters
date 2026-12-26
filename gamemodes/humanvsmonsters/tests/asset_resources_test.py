"""Canonical built-in artwork, actual JPEG metadata and resource paths.

Only Python standard library + existing Lua test runtime are required.
"""
from pathlib import Path
import hashlib
import re
import struct
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]
GM=ROOT/"gamemode"
CONTENT=ROOT/"content"
ART=CONTENT/"materials/hvm/art"
EXPECTED={
    "builder":(514553,"c5f85326804abfed35ff3ed77c124c955d81b5533607097b723e6c761c75130f"),
    "faction_humans":(615991,"ba3ddcd89854fc6682540bc24da457037a348e48c3ba4af2c35eb3143bd9e01e"),
    "faction_monsters":(454525,"120b5598e680d151c1ecc1e45949ad08b5892bdd72c0fe3b37849e4fc057156c"),
    "fighter":(479575,"0ceffc662603f82e74a1ff528c52a28d488a45370124dae20bc14896b20bf32e"),
    "medic":(502086,"05be8dbbf29034b536d291f06ea18ac909ec95d3fc10f0bcec7eba5d4357eaff"),
}

def jpeg_info(data):
    assert data[:2]==b"\xff\xd8" and data[-2:]==b"\xff\xd9"
    offset=2
    while offset<len(data):
        assert data[offset]==0xff
        while data[offset]==0xff:
            offset+=1
        marker=data[offset];offset+=1
        length=struct.unpack_from(">H",data,offset)[0]
        if marker==0xc0:  # baseline 8-bit JPEG: compatible decoder, 4:4:4
            precision,height,width,components=struct.unpack_from(">BHHB",data,offset+2)
            sampling=[data[offset+9+i*3] for i in range(components)]
            return precision,width,height,components,sampling
        offset+=length
    raise AssertionError("JPEG SOF0 missing")

for name,(size,digest) in EXPECTED.items():
    raw=(ART/(name+".jpg")).read_bytes()
    assert len(raw)==size and hashlib.sha256(raw).hexdigest()==digest
    assert jpeg_info(raw)==(8,1024,1536,3,[0x11,0x11,0x11])
    assert not (ART/(name+".png")).exists(), "Do not ship the backup twice"
    if name in {"builder","fighter","medic"}:
        text=(GM/"config/classes/humans"/(name+".lua")).read_text("utf-8-sig")
        assert 'Art = "hvm/art/'+name+'.jpg"' in text

lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute("HVM={}; paths={}; resource={AddFile=function(p) paths[#paths+1]=p end}")
lua.execute((GM/"core/sh_assets.lua").read_text("utf-8-sig"))
lua.execute((GM/"core/sv_resources.lua").read_text("utf-8-sig"))
paths=list(lua.globals().paths.values())
assert len(paths)==len(set(paths))
assert {p for p in paths if p.startswith("materials/hvm/art/")}=={
    "materials/hvm/art/"+name+".jpg" for name in EXPECTED
}
assert all((CONTENT/p).is_file() for p in paths)
lua.execute("""
local assets=HVM.Assets
for _,key in ipairs({'builder','fighter','medic','faction_humans','faction_monsters'}) do
 local path='hvm/art/'..key..'.jpg'
 assert(assets.PortraitPath(key)==path and assets.PortraitPath('hvm/art/'..key..'.png')==path)
 assert(assets.PortraitPath(path)==path)
end
assert(assets.PortraitPath('my_monster')=='hvm/art/my_monster.png')
assert(assets.PortraitPath('hvm/art/my_monster.png')=='hvm/art/my_monster.png')
assert(assets.PortraitPath('custom/my_monster.jpg')=='hvm/art/custom/my_monster.jpg')
assert(assets.PortraitPath('custom/my_monster.jpeg')=='hvm/art/custom/my_monster.jpeg')
assert(assets.PortraitPath('../secret')==nil and assets.PortraitPath('/secret')==nil)
""")
html=(ROOT/"design/selection-preview.html").read_text("utf-8-sig")
references=re.findall(r"art:'([^']+)'",html)
assert references and set(references)=={name+".jpg" for name in EXPECTED}
assert all((ART/name).is_file() for name in references)
print("PASS: five actual 1024x1536 baseline JPEG Q96/4:4:4 hashes, canonical legacy aliases, custom PNG/JPEG, client resources and original preview links")

# Optional original animation dependencies: no client download for a missing
# server mount; when present, request only Workshop IDs, never repackage files.
resources=(GM/"core/sv_resources.lua").read_text("utf-8-sig")
lua.execute(r"""
HVM.Config={Rounds={Enabled=true,Downed={Enabled=true,Animation={Enabled=true}}}}
workshop={};warnings=0;infos=0
resource.AddWorkshop=function(id)workshop[#workshop+1]=id end
file={Exists=function(path,realm)assert(path=="models/player/wiltos/anim_extension_l4d.mdl" and realm=="GAME");return mounted end}
HVM.Log={Warn=function()warnings=warnings+1 end,Info=function()infos=infos+1 end}
""")
lua.execute(resources);lua.execute(resources)
lua.execute("assert(#workshop==0 and warnings==1);mounted=true")
lua.execute(resources);lua.execute(resources)
lua.execute('assert(#workshop==3 and workshop[1]=="2916561591" and workshop[2]=="2917050373" and workshop[3]=="1540221855" and warnings==2);wOS={DynaBase={GetSource=function(_,name)assert(name=="L4D Extension");return {} end}}')
lua.execute(resources);lua.execute(resources)
lua.execute("assert(#workshop==3 and infos==1 and warnings==2);HVM.Config.Rounds.Downed.Animation.Enabled=false;HVM.Assets._DownedWorkshopSent=nil")
lua.execute(resources);lua.execute(resources)
lua.execute("assert(#workshop==3 and infos==1 and warnings==2 and HVM.Assets._DownedWorkshopSent==nil)")
print("PASS: original wOS Workshop dependencies requested only on server mount and startup diagnostics distinguish missing source")
