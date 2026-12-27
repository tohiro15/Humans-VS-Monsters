"""Workshop registration uses only mounted resources and tolerates bad caches."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

root = Path(__file__).resolve().parents[3]
lua = LuaRuntime()
lua.execute(r"""
game={SinglePlayer=function()return false end}
function SysTime()return 1 end
function MsgN()end
function string.GetExtensionFromFilename(name)return name:match("%.([^%.]+)$")end
function table.ToString()return "fixture" end
addons={
    {title="art",wsid="11",downloaded=true,mounted=true,timeadded=7},
    {title="map",wsid="22",downloaded=true,mounted=true,models=1},
    {title="model",wsid="33",downloaded=true,mounted=true,models=1},
    {title="inactive",wsid="44",downloaded=false,mounted=true}
}
engine={GetAddons=function()return addons end}
util={SHA256=function()return "test" end,JSONToTable=function(raw)assert(raw);return cache end,
      TableToJSON=function(value)cache=value;return "cache" end}
file={Exists=function()return true end,Read=function()return raw end,
      Write=function()writes=writes+1 end,
      Find=function(path,title)
        scans=scans+1
        assert(title~="inactive")
        if title=="art" then
            if path=="*" then return {"README"},{"nested"} end
            if broken then return nil,nil end
            return {"icon.PNG"},{}
        end
        if title=="map" then return {"world.BSP","image.png"},{} end
        return {},{}
      end}
resource={AddWorkshop=function(id)sent[#sent+1]=id end}
function run()
    scans,writes,sent=0,0,{}
    register()
    return table.concat(sent,",")
end
""")
lua.globals().register = lua.compile((root/"lua/autorun/server/autoworkshop.lua").read_text("utf8"))
lua.execute(r"""
assert(run()=="11,33" and writes==1 and addons[1].timeadded==7)
raw="cached"
assert(run()=="11,33" and scans==0 and writes==0)
for _,bad in ipairs({false,"broken",{csum="test"},{csum="test",sendaddons=42},
    {csum="test",sendaddons={[2]="33"}},{csum="test",sendaddons={"11","44"}},
    {csum="test",sendaddons={"11","11"}}}) do
    cache=bad
    assert(run()=="11,33" and writes==1)
end
cache=nil;broken=true
assert(run()=="33" and writes==0,"partial scan cannot replace cache")
addons={}
assert(run()=="" and writes==1)
""")
print("PASS: cold/warm Workshop scans, maps, extensionless files and cache recovery")
