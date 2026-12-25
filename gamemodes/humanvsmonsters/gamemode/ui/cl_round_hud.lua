-- HumanVsMonsters | Upper round HUD (approved transparent prototype).
-- Reads the local preview or authoritative round snapshot; never drives gameplay.
if not CLIENT then return end

local HOOK = "HVM.RoundHUD"
local OUTLINE = Color(6, 9, 13, 190)
local DIVIDER = Color(196, 210, 223, 170)
local HUMAN = Color(119, 178, 250)
local MONSTER = Color(249, 149, 129)
local TEXT = Color(235, 241, 245)
local MUTED = Color(193, 209, 223)
local URGENT = Color(255, 208, 147)

-- Keep phase names separate from the server state names.
local PHASES = {
    idle="Ожидание", waiting="Ожидание", hub="Разминка", warmup="Разминка",
    prep="Подготовка", preparation="Подготовка", preparing="Подготовка",
    active="Охота", hunt="Охота",
    ending="Результат", result="Результат", finished="Результат",
    intermission="Перерыв"
}

local scale, width, height
local fonts = {
    Number = {33, 400, "Russo One"},
    Label = {14, 400, "Russo One"},
    Phase = {16, 700, "PT Sans"},
}

local function refresh_layout()
    local w, h = ScrW(), ScrH()
    if w == width and h == height then return end
    width, height = w, h
    local nextScale = math.Clamp(math.min(h / 1080, w / 560), .60, 1.60)
    if nextScale == scale then return end
    scale = nextScale
    -- Font creation is limited to initial load/resolution changes, never per frame.
    for name, font in pairs(fonts) do
        surface.CreateFont(HOOK .. "." .. name, {
            font=font[3], size=math.floor(font[1] * scale + .5),
            weight=font[2], extended=true, antialias=true
        })
    end
end

local function nonnegative(value)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge or value == -math.huge then return 0 end
    return math.max(0, math.floor(value))
end

local function snapshot()
    local config = HVM.Config and HVM.Config.Rounds
    if not config then return end
    -- Disabled mode does not masquerade as an active server-owned round.
    -- Preview only reads explicit demo values and never advances time.
    if config.Enabled ~= true then
        if config.Preview == true and istable(config.PreviewState) then
            return config.PreviewState, config.PreviewState.Remaining, true
        end
        return
    end
    if HVM.Round and HVM.Round.GetState and HVM.Round.GetRemaining then
        local state=HVM.Round.GetState()
        -- A single immutable snapshot is the source of timer and scores.
        return state,HVM.Round.GetRemaining(state),false
    end
end

local function ready()
    local player = LocalPlayer()
    return IsValid(player) and player:Alive()
        and not (HVM.AdminDuty and HVM.AdminDuty.IsSuspended and HVM.AdminDuty.IsSuspended(player))
        and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        and not (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame))
        and (not gui.IsGameUIVisible or not gui.IsGameUIVisible())
end

HVM.RoundHUD=HVM.RoundHUD or {}
-- Other HUD widgets can reserve the exact occupied upper strip only while
-- this HUD draws. Read-only and identical to paint()'s visibility rule.
function HVM.RoundHUD.GetBottomY()
    local state=snapshot()
    if not istable(state) or not ready() then return end
    refresh_layout()
    return height*.032 + 66*scale
end

local function text(value, kind, x, y, color)
    draw.SimpleTextOutlined(value, HOOK .. "." .. kind, x, y, color,
        TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 1, OUTLINE)
end

local function paint()
    local state, remaining, preview = snapshot()
    if not istable(state) or not ready() then return end
    refresh_layout()

    local s, cx = scale, width * .5
    local y = height * .032
    local numberY, labelY = y + 29 * s, y + 57 * s
    local left, right = cx - 145 * s, cx + 145 * s
    local phase = PHASES[state.Phase] or PHASES.idle
    if preview then phase = phase .. " · ТЕСТ" end

    local seconds = nonnegative(remaining)
    local timer = string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
    local timeTint = (state.Phase == "active" or state.Phase == "hunt")
        and seconds <= 30 and URGENT or TEXT

    text(string.format("%02d", nonnegative(state.HumanScore)), "Number", left, numberY, HUMAN)
    text("ЛЮДИ", "Label", left, labelY, HUMAN)
    local roundNumber=nonnegative(state.Round)
    if roundNumber>0 then text("РАУНД "..roundNumber,"Label",cx,y, MUTED) end
    text(timer, "Number", cx, numberY, timeTint)
    text(phase, "Phase", cx, labelY, MUTED)
    text(string.format("%02d", nonnegative(state.MonsterScore)), "Number", right, numberY, MONSTER)
    text("МОНСТРЫ", "Label", right, labelY, MONSTER)

    -- Only two small optical separators; the game scene remains fully visible.
    local lineY = math.floor(y + 25 * s)
    local lineHeight = math.max(1, math.floor(35 * s))
    surface.SetDrawColor(DIVIDER)
    surface.DrawRect(math.floor(cx - 81 * s), lineY, 1, lineHeight)
    surface.DrawRect(math.floor(cx + 81 * s), lineY, 1, lineHeight)
end

-- Some Workshop HUDPaint hooks can stop later callbacks. Mirror the combat
-- HUD's fallback while ensuring a single draw per rendered frame.
local lastPaintFrame
hook.Add("HUDPaint", HOOK .. ".Paint", function()
    paint()
    if FrameNumber then lastPaintFrame = FrameNumber() end
end)
hook.Add("PostDrawHUD", HOOK .. ".Fallback", function()
    if FrameNumber and lastPaintFrame ~= FrameNumber() then
        paint()
        lastPaintFrame = FrameNumber()
    end
end)
hook.Add("OnScreenSizeChanged", HOOK .. ".Resize", refresh_layout)
refresh_layout()
