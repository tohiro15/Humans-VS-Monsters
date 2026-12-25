HVM.Chat=HVM.Chat or {}
local chat=HVM.Chat
chat.SubmitNet="HVM.Chat.Submit"
chat.MessageNet="HVM.Chat.Message"
chat.TypingNet="HVM.Chat.Typing"

function chat.CanAnnounce(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    if not sam then return ply:IsAdmin() end
    return sam.permissions and sam.permissions.exists and sam.permissions.exists("hvm_chat_announce")
        and isfunction(ply.HasPermission) and ply:HasPermission("hvm_chat_announce")==true
end

function chat.Parse(text,channel)
    if not isstring(text) then return end
    local max=math.Clamp(tonumber(HVM.Config.Chat.MaxCharacters) or 280,1,1000)
    if #text>max*4 or not utf8.len(text) then return end
    text=string.Trim(text:gsub("[%c]"," "))
    if text=="" then return end
    local prefix,rest=text:match("^(%S+)%s+(.+)$")
    if prefix=="/g" then channel,text="global",string.Trim(rest)
    elseif prefix=="/announce" then channel,text="announce",string.Trim(rest)
    elseif text=="/g" or text=="/announce" then return end
    if channel~="local" and channel~="global" and channel~="announce" then return end
    if text=="" or utf8.len(text)>max then return end
    return text,channel
end

function chat.IsMuted(ply)
    if not IsValid(ply) or not ply.sam_get_pdata then return false end
    local unmute=ply:sam_get_pdata("unmute_time")
    return type(unmute)=="number" and (unmute==0 or unmute>SysTime())
end

function chat.IsSAMCommand(text)
    if not sam or not sam.command or not sam.command.get_command then return false end
    if text:sub(1,1)=="@" then return not not sam.command.get_command("asay") end
    local name=text:match("^!(%S+)")
    return name~=nil and not not sam.command.get_command(name:lower())
end
