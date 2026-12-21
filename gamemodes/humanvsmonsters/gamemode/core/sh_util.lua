-- HumanVsMonsters | Shared utility functions

HVM = HVM or {}
HVM.Util = HVM.Util or {}

function HVM.Util.IsValidPlayer(ply)
    return IsValid(ply) and ply:IsPlayer()
end

function HVM.Util.GetCurrentMapKey()
    return string.lower(game.GetMap() or "unknown")
end

HVM.Log = HVM.Log or {}

function HVM.Log.Info(message)
    MsgC(Color(80, 190, 130), "[HVM] ", color_white, tostring(message), "\n")
end

function HVM.Log.Warn(message)
    MsgC(Color(235, 175, 70), "[HVM] WARNING: ", color_white, tostring(message), "\n")
end

function HVM.Log.Error(message)
    MsgC(Color(230, 85, 85), "[HVM] ERROR: ", color_white, tostring(message), "\n")
end


function HVM.Util.FindPlayerByName(query)
    if not isstring(query) or query == "" then return nil end
    local needle = string.lower(query)
    local match

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and string.find(string.lower(ply:Nick()), needle, 1, true) then
            if IsValid(match) then return nil end -- Ambiguous names must not target an arbitrary player.
            match = ply
        end
    end

    return match
end
