-- Shared canonical paths for built-in portraits. Both the renderer and
-- resource registration use this manifest; old .png aliases still resolve.
HVM.Assets=HVM.Assets or {}
local assets=HVM.Assets
local builtins={
    "faction_humans","faction_monsters","builder","fighter","medic",
}
local paths={}
for _,key in ipairs(builtins) do paths[key]="hvm/art/"..key..".jpg" end

function assets.PortraitPath(key)
    if type(key)~="string" or key=="" then return end
    key=key:gsub("^hvm/art/","")
    if key:find("..",1,true) or key:find("\\",1,true) or key:sub(1,1)=="/" then return end
    local bare=key:gsub("%.png$",""):gsub("%.jpe?g$","")
    if paths[bare] then return paths[bare] end
    -- User-supplied art is not converted. Preserve the existing default
    -- custom PNG convention, or accept an explicit JPEG in the art folder.
    if not key:match("%.png$") and not key:match("%.jpe?g$") then key=key..".png" end
    return "hvm/art/"..key
end

function assets.PortraitPaths()
    local result={}
    for _,key in ipairs(builtins) do result[#result+1]=paths[key] end
    return result
end
