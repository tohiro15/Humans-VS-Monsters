if SAM_LOADED then return end
if not SERVER then return end

local sam = sam

-- =========================================================
-- HUMAN VS MONSTERS | SAM NOTIFICATION VISIBILITY
-- =========================================================

local CONFIG = {
    -- Разрешение на просмотр административных уведомлений.
    staff_permission = "see_admin_chat",

    -- Все уведомления, не перечисленные ниже, публичные.
    default_mode = "all",

    commands = {
        -- =================================================
        -- Только администрация + исполнитель + цели
        -- =================================================

        slap         = { mode = "staff_and_targets" },
        slap_damage  = { mode = "staff_and_targets" },
        slay         = { mode = "staff_and_targets" },

        set_hp       = { mode = "staff_and_targets" },
        set_armor    = { mode = "staff_and_targets" },

        ignite       = { mode = "staff_and_targets" },
        unignite     = { mode = "staff_and_targets" },

        god          = { mode = "staff_and_targets" },
        ungod        = { mode = "staff_and_targets" },

        buddha       = { mode = "staff_and_targets" },
        unbuddha     = { mode = "staff_and_targets" },

        freeze       = { mode = "staff_and_targets" },
        unfreeze     = { mode = "staff_and_targets" },

        cloak        = { mode = "staff_and_targets" },
        uncloak      = { mode = "staff_and_targets" },

        strip        = { mode = "staff_and_targets" },
        respawn      = { mode = "staff_and_targets" },
        setmodel     = { mode = "staff_and_targets" },
        giveammo     = { mode = "staff_and_targets" },
        scale        = { mode = "staff_and_targets" },

        bring        = { mode = "staff_and_targets" },
        goto         = { mode = "staff_and_targets" },
        returned     = { mode = "staff_and_targets" },
        exit_vehicle = { mode = "staff_and_targets" },

        -- =================================================
        -- Полностью скрытые уведомления
        -- =================================================

        noclip = { mode = "none" },

        -- =================================================
        -- Публичные уведомления
        -- =================================================

        mute       = { mode = "all" },
        unmute     = { mode = "all" },

        jail       = { mode = "all" },
        unjail     = { mode = "all" },

        freezeprops = { mode = "all" },

        setrank     = { mode = "all" },
        addrank     = { mode = "all" },
        removerank  = { mode = "all" },
        renamerank  = { mode = "all" },

        map_change  = { mode = "all" },
        map_change2 = { mode = "all" },

        kick        = { mode = "all" },
        ban         = { mode = "all" },
        banid       = { mode = "all" },

        stopsound   = { mode = "all" },
    }
}

-- =========================================================
-- HELPERS
-- =========================================================

local function is_player(value)
    return IsValid(value)
        and value:IsPlayer()
end

local function add_player(result, lookup, ply)
    if not is_player(ply) then return end
    if lookup[ply] then return end

    lookup[ply] = true
    result[#result + 1] = ply
end

local function add_player_or_table(result, lookup, value)
    if is_player(value) then
        add_player(result, lookup, value)
        return
    end

    if istable(value) then
        for _, entry in pairs(value) do
            add_player_or_table(result, lookup, entry)
        end
    end
end

local function get_rank(ply)
    local rank

    if ply.sam_getrank then
        rank = ply:sam_getrank()
    elseif ply.GetUserGroup then
        rank = ply:GetUserGroup()
    end

    return string.lower(tostring(rank or "user"))
end

local function has_staff_permission(ply)
    return ply.HasPermission
        and ply:HasPermission(CONFIG.staff_permission)
end

-- =========================================================
-- RECIPIENT RESOLUTION
-- =========================================================

local function get_staff_and_targets(data)
    local recipients = {}
    local lookup = {}

    -- Все администраторы с необходимым разрешением.
    for _, ply in ipairs(player.GetAll()) do
        if has_staff_permission(ply) then
            add_player(recipients, lookup, ply)
        end
    end

    -- Исполнитель команды.
    if data then
        add_player_or_table(recipients, lookup, data.A)

        -- Все игроки, которых затронула команда.
        add_player_or_table(recipients, lookup, data.T)
    end

    return recipients
end

local function get_all_except_ranks(excluded_ranks)
    local excluded = {}

    for _, rank in ipairs(excluded_ranks or {}) do
        excluded[string.lower(rank)] = true
    end

    local recipients = {}

    for _, ply in ipairs(player.GetAll()) do
        if not excluded[get_rank(ply)] then
            recipients[#recipients + 1] = ply
        end
    end

    return recipients
end

-- =========================================================
-- INSTALL NOTIFICATION HANDLER
-- =========================================================

local function install()
    if not sam or not sam.player
        or not isfunction(sam.player.send_message) then

        ErrorNoHalt(
            "[HVM SAM] Could not install notification handler.\n"
        )

        return
    end

    if sam.__hvm_visibility_installed then return end

    local original_send_message = sam.player.send_message

    sam.player.send_message = function(ply, msg, data)

        -- Не вмешиваемся в личные сообщения и сообщения
        -- с явно указанным получателем.
        if ply ~= nil or not isstring(msg) then
            return original_send_message(ply, msg, data)
        end

        local rule = CONFIG.commands[msg]
        local mode = rule and rule.mode or CONFIG.default_mode

        -- Полностью отключено.
        if mode == "none" then
            return
        end

        -- Публичное сообщение.
        if mode == "all" then
            return original_send_message(nil, msg, data)
        end

        local recipients

        -- Администраторы + исполнитель + затронутые игроки.
        if mode == "staff_and_targets" then
            recipients = get_staff_and_targets(data)

        -- Все, кроме перечисленных рангов.
        elseif mode == "except_ranks" then
            recipients = get_all_except_ranks(
                rule.excluded_ranks
            )

        else
            -- Неизвестный режим: безопасный откат к публичному.
            return original_send_message(nil, msg, data)
        end

        -- Не отправляем пустую рассылку.
        if #recipients == 0 then return end

        return original_send_message(recipients, msg, data)
    end

    sam.__hvm_visibility_installed = true

    sam.print(
        "HumanVsMonsters notification visibility module loaded."
    )
end

-- Устанавливаем перехват после завершения загрузки SAM
-- и всех его стандартных модулей.
timer.Simple(0, install)
