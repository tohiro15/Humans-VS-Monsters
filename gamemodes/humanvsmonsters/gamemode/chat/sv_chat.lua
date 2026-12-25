local cfg,chat=HVM.Config.Chat,HVM.Chat
util.AddNetworkString(chat.SubmitNet)
util.AddNetworkString(chat.MessageNet)
util.AddNetworkString(chat.TypingNet)
-- Keep unique accepted-message IDs across partial Lua AutoRefresh.
chat.MessageSerial=chat.MessageSerial or 0
chat.MessagePrefix=chat.MessagePrefix or tostring(os.time())..":"
local prefix=chat.MessagePrefix
local typing={}

local function position(ply)
    local body=HVM.Monsters.GetBody(ply)
    return (IsValid(body) and body or ply):GetPos()
end

local function broadcast(recipients,ply,channel,text)
    if istable(recipients) and #recipients==0 then return end
    chat.MessageSerial=chat.MessageSerial+1
    net.Start(chat.MessageNet)
    -- Append the engine connection UserID, not a nick or SteamID. It lets
    -- clients distinguish their own accepted echo without another broadcast
    -- or a wire-format change; old clients still treat the ID as opaque.
    local sender=IsValid(ply) and ply:IsPlayer() and (":u"..ply:UserID()) or ":s"
    net.WriteString(prefix..chat.MessageSerial..sender)
    net.WriteString(IsValid(ply) and ply:Nick() or "Сервер")
    net.WriteUInt(IsValid(ply) and ply:Team() or 0,16)
    net.WriteString(channel)
    net.WriteString(text)
    net.WriteString(os.date("%H:%M"))
    net.Send(recipients)
end

local function system(ply,text)
    local now=CurTime()
    if (ply.HVM_NextChatError or 0)>now then return end
    ply.HVM_NextChatError=now+1
    broadcast(ply,nil,"system",text)
end

function chat.Route(ply,text,channel)
    if not cfg.Enabled or not IsValid(ply) or not ply:IsPlayer() then return false end
    text,channel=chat.Parse(text,channel)
    if not text then return false end
    if chat.IsMuted(ply) then system(ply,"Текстовый чат ограничен администрацией.") return false end
    if channel=="announce" and not chat.CanAnnounce(ply) then system(ply,"Нет права на объявления.") return false end
    if channel=="admin" and not chat.CanAdmin(ply) then system(ply,"Нет доступа к чату администрации.") return false end
    local announcement=channel=="announce"
    local key=announcement and "HVM_NextChatAnnouncement" or "HVM_NextChatMessage"
    local now=CurTime()
    if (ply[key] or 0)>now then system(ply,"Слишком часто. Подождите немного.") return false end
    ply[key]=now+(announcement and cfg.AnnouncementCooldown or cfg.MessageCooldown)
    if ply.HVM_NextChatMessage and announcement then
        ply.HVM_NextChatMessage=math.max(ply.HVM_NextChatMessage,now+cfg.MessageCooldown)
    end
    local recipients={}
    local origin=channel=="local" and position(ply)
    local rangeSq=(tonumber(cfg.LocalRadius) or 800)^2
    for _,target in ipairs(player.GetAll()) do
        if IsValid(target)
            and (channel~="admin" or chat.CanAdmin(target))
            and (target==ply or not origin or position(target):DistToSqr(origin)<=rangeSq) then
            recipients[#recipients+1]=target
        end
    end
    broadcast(recipients,ply,channel,text)
    -- Activity history observes only the fact of an accepted staff input,
    -- never message contents, recipients, or rejected/spam submissions.
    if HVM.AdminActivity and HVM.AdminActivity.RecordInput then HVM.AdminActivity.RecordInput(ply) end
    return true
end

net.Receive(chat.SubmitNet,function(len,ply)
    if not cfg.Enabled or not IsValid(ply) or len>math.Clamp(cfg.MaxCharacters or 280,1,1000)*32+64 then return end
    local now=CurTime()
    if (ply.HVM_NextChatRequest or 0)>now then return end
    ply.HVM_NextChatRequest=now+0.12
    local channelID=net.ReadUInt(2)
    local channel=chat.ChannelByID[channelID]
    if not channel then return end
    local text=net.ReadString()
    local normalized,_,explicit=chat.Parse(text,channel)
    local command=normalized and not explicit and chat.SAMCommand(normalized)
    if command then
        -- Preserve the installed SAM PlayerSay handler, permissions, immunity,
        -- command cooldown and private responses. Never execute arbitrary Lua.
        local now=CurTime()
        if (ply.HVM_NextChatCommand or 0)>now then return end
        ply.HVM_NextChatCommand=now+0.66
        ply:Say(command)
        return
    end
    chat.Route(ply,text,channel)
end)

hook.Add("PlayerSay","HVM.Chat.RouteLegacy",function(ply,text)
    -- Dedicated server console is not a player. Let the engine deliver its
    -- native say event; clients capture that genuine server chat separately.
    if not cfg.Enabled or not IsValid(ply) or not ply:IsPlayer() then return end
    local command=chat.SAMCommand(text)
    if command then
        -- Native ! commands and @ reports are already handled by SAM.
        -- Its parser expects !, so only forward a recognized slash form.
        if text:sub(1,1)=="/" then ply:Say(command);return "" end
        return
    end
    chat.Route(ply,text,"local")
    return ""
end)

local function stop_typing(ply)
    typing[ply]=nil
    if IsValid(ply) then ply:SetNW2Bool("HVM.ChatTyping",false) end
end
net.Receive(chat.TypingNet,function(len,ply)
    if not cfg.Enabled or len~=1 or not IsValid(ply) then return end
    local now=CurTime()
    local value=net.ReadBool()
    if not value then
        if typing[ply] then stop_typing(ply) end
        return
    end
    if (ply.HVM_NextTyping or 0)>now then return end
    ply.HVM_NextTyping=now+0.5
    typing[ply]=now+(cfg.TypingTimeout or 5)
    ply:SetNW2Bool("HVM.ChatTyping",true)
end)
timer.Create("HVM.Chat.TypingTimeout",1,0,function()
    local now=CurTime()
    for ply,untilTime in pairs(typing) do
        if not IsValid(ply) or untilTime<=now then stop_typing(ply) end
    end
end)
hook.Add("PlayerDisconnected","HVM.Chat.StopTyping",stop_typing)
hook.Add("PlayerDeath","HVM.Chat.StopTyping",stop_typing)
hook.Add("PlayerSilentDeath","HVM.Chat.StopTyping",stop_typing)
