local chat=HVM.Chat
local function config() return HVM.Config.Chat end
util.AddNetworkString(chat.SubmitNet)
util.AddNetworkString(chat.MessageNet)
util.AddNetworkString(chat.TypingNet)
-- Keep unique accepted-message IDs across partial Lua AutoRefresh.
chat.MessageSerial=chat.MessageSerial or 0
chat.MessagePrefix=chat.MessagePrefix or tostring(os.time())..":"
local prefix=chat.MessagePrefix
-- Keep live expiry entries across a partial server AutoRefresh. Replacing
-- the table would strand already-networked true flags without a timeout.
chat.ActiveTyping=chat.ActiveTyping or {}
local typing=chat.ActiveTyping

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

-- Native SAM receipts use the same formatting, prefix and personalized
-- target colors as all other moderation commands. Explicit recipients bypass
-- SAM's default public audience. Never invoke send_message(nil, ...).
function chat.ProgressionNotice(actor,target,receipt)
    if not IsValid(target) or not target:IsPlayer() or type(receipt)~="table" then return false end
    if not sam or not sam.player or not isfunction(sam.player.send_message) then return false end
    local delta=receipt.Delta
    if type(delta)~="number" or delta~=delta or delta%1~=0 or delta==0 then return false end
    local self=actor==target
    local actorText,targetText,staffText,value
    if receipt.Kind=="xp" then
        value=string.format("%.0f",math.abs(delta))
        if delta>0 then
            actorText=self and "Вы выдали себе {V} XP." or "Вы выдали игроку {T} {V} XP."
            targetText="{A} выдал вам {V} XP."
            staffText=self and "{A} выдал себе {V} XP." or "{A} выдал игроку {T} {V} XP."
        else
            actorText=self and "Вы забрали у себя {V} XP." or "Вы забрали у игрока {T} {V} XP."
            targetText="{A} забрал у вас {V} XP."
            staffText=self and "{A} забрал у себя {V} XP." or "{A} забрал у игрока {T} {V} XP."
        end
    elseif receipt.Kind=="level" and type(receipt.BeforeLevel)=="number" and type(receipt.AfterLevel)=="number" then
        value=string.format("%d → %d",receipt.BeforeLevel,receipt.AfterLevel)
        if delta>0 then
            actorText=self and "Вы повысили себе уровень: {V}." or "Вы повысили уровень игрока {T}: {V}."
            targetText="{A} повысил ваш уровень: {V}."
            staffText=self and "{A} повысил себе уровень: {V}." or "{A} повысил уровень игрока {T}: {V}."
        else
            actorText=self and "Вы понизили себе уровень: {V}." or "Вы понизили уровень игрока {T}: {V}."
            targetText="{A} понизил ваш уровень: {V}."
            staffText=self and "{A} понизил себе уровень: {V}." or "{A} понизил уровень игрока {T}: {V}."
        end
    else return false end
    local data={A=actor,T={target,admin=actor},V=value}
    if actor~=nil then sam.player.send_message(actor,actorText,data) end
    if not self then sam.player.send_message(target,targetText,data) end
    local staff,seen={},{}
    for _,ply in ipairs(player.GetAll()) do
        if ply~=actor and ply~=target and not seen[ply] and chat.CanAdmin(ply) then
            seen[ply]=true;staff[#staff+1]=ply
        end
    end
    if #staff>0 then sam.player.send_message(staff,staffText,data) end
    return true
end

local function system(ply,text)
    local now=CurTime()
    if (ply.HVM_NextChatError or 0)>now then return end
    ply.HVM_NextChatError=now+1
    broadcast(ply,nil,"system",text)
end

local function route_parsed(ply,text,channel,cfg)
    if not cfg.Enabled or not IsValid(ply) or not ply:IsPlayer() or not text then return false end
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
function chat.Route(ply,text,channel)
    local cfg=config()
    if not cfg.Enabled or not IsValid(ply) or not ply:IsPlayer() then return false end
    local normalized,normalizedChannel=chat.Parse(text,channel)
    return route_parsed(ply,normalized,normalizedChannel,cfg)
end

net.Receive(chat.SubmitNet,function(len,ply)
    local cfg=config()
    if not cfg.Enabled or not IsValid(ply) or not ply:IsPlayer() or len>math.Clamp(cfg.MaxCharacters or 280,1,1000)*32+64 then return end
    local now=CurTime()
    if (ply.HVM_NextChatRequest or 0)>now then return end
    ply.HVM_NextChatRequest=now+0.12
    local channelID=net.ReadUInt(2)
    local channel=chat.ChannelByID[channelID]
    if not channel then return end
    local text=net.ReadString()
    local normalized,normalizedChannel,explicit=chat.Parse(text,channel)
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
    -- This exact normalized result is already validated. Do not normalize
    -- again in the accepted route; all permission/rate checks still apply.
    route_parsed(ply,normalized,normalizedChannel,cfg)
end)

hook.Add("PlayerSay","HVM.Chat.RouteLegacy",function(ply,text)
    -- Dedicated server console is not a player. Let the engine deliver its
    -- native say event; clients capture that genuine server chat separately.
    if not config().Enabled or not IsValid(ply) or not ply:IsPlayer() then return end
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
    local cfg=config()
    if len~=1 or not IsValid(ply) or not ply:IsPlayer() then return end
    if not cfg.Enabled then
        if typing[ply] or ply:GetNW2Bool("HVM.ChatTyping",false) then stop_typing(ply) end
        return
    end
    local now=CurTime()
    local value=net.ReadBool()
    if not value then
        if typing[ply] or ply:GetNW2Bool("HVM.ChatTyping",false) then stop_typing(ply) end
        return
    end
    if (ply.HVM_NextTyping or 0)>now then return end
    ply.HVM_NextTyping=now+0.5
    typing[ply]=now+(cfg.TypingTimeout or 5)
    ply:SetNW2Bool("HVM.ChatTyping",true)
end)
timer.Create("HVM.Chat.TypingTimeout",1,0,function()
    local now,enabled=CurTime(),config().Enabled
    for ply,untilTime in pairs(typing) do
        if not IsValid(ply) or not enabled or type(untilTime)~="number" or untilTime<=now then stop_typing(ply) end
    end
end)
-- Reconcile flags once on installation, including an upgrade from the old
-- local-only table. Idle players incur no recurring all-player scan.
for _,ply in ipairs(player.GetAll()) do
    if not config().Enabled or (not typing[ply] and ply:GetNW2Bool("HVM.ChatTyping",false)) then stop_typing(ply) end
end
hook.Add("PlayerInitialSpawn","HVM.Chat.StopTyping",stop_typing)
hook.Add("PlayerDisconnected","HVM.Chat.StopTyping",stop_typing)
hook.Add("PlayerDeath","HVM.Chat.StopTyping",stop_typing)
hook.Add("PlayerSilentDeath","HVM.Chat.StopTyping",stop_typing)
