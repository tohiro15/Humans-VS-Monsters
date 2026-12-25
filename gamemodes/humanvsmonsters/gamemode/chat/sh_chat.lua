HVM.Chat=HVM.Chat or {}
local chat=HVM.Chat
chat.SubmitNet="HVM.Chat.Submit"
chat.MessageNet="HVM.Chat.Message"
chat.TypingNet="HVM.Chat.Typing"
chat.ChannelByID={[0]="local",[1]="global",[2]="admin",[3]="announce"}
chat.ChannelID={}
for id,channel in pairs(chat.ChannelByID) do chat.ChannelID[channel]=id end

local function has_staff_permission(ply,permission)
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    if not sam then return ply:IsAdmin() end
    return sam.permissions and sam.permissions.exists and sam.permissions.exists(permission)
        and isfunction(ply.HasPermission) and ply:HasPermission(permission)==true
end

function chat.CanAnnounce(ply) return has_staff_permission(ply,"hvm_chat_announce") end
function chat.CanAdmin(ply) return has_staff_permission(ply,"see_admin_chat") end

local aliases={["/g"]="global",["!g"]="global",["/b"]="global",
    ["/a"]="admin",["!a"]="admin",["/announce"]="announce",["!announce"]="announce"}
function chat.ChannelAlias(token)
    return isstring(token) and aliases[token:lower()] or nil
end

function chat.Parse(text,channel)
    if not isstring(text) then return end
    local max=math.Clamp(tonumber(HVM.Config.Chat.MaxCharacters) or 280,1,1000)
    if #text>max*4 or not utf8.len(text) then return end
    -- Explicit ASCII control bytes preserve valid Cyrillic/Unicode in every locale.
    text=string.Trim(text:gsub("[%z\1-\31\127]"," "))
    if text=="" then return end
    local prefix,rest=text:match("^(%S+)%s+(.+)$")
    local explicit=chat.ChannelAlias(prefix)
    if explicit then channel,text=explicit,string.Trim(rest)
    elseif chat.ChannelAlias(text) then return end
    if channel~="local" and channel~="global" and channel~="announce" and channel~="admin" then return end
    if text=="" or utf8.len(text)>max then return end
    return text,channel,explicit~=nil
end

function chat.IsMuted(ply)
    if not IsValid(ply) or not ply.sam_get_pdata then return false end
    local unmute=ply:sam_get_pdata("unmute_time")
    return type(unmute)=="number" and (unmute==0 or unmute>SysTime())
end

function chat.SAMCommand(text)
    if not isstring(text) or not sam or not sam.command or not sam.command.get_command then return end
    if text:sub(1,1)=="@" then
        if sam.command.get_command("asay") then return text end
        return
    end
    local sigil,name=text:match("^([!/])(%S+)")
    if name and not chat.ChannelAlias(sigil..name) and sam.command.get_command(name:lower()) then
        return sigil=="!" and text or "!"..text:sub(2)
    end
end

function chat.IsSAMCommand(text) return chat.SAMCommand(text)~=nil end
