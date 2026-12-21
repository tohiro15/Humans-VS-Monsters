-- HumanVsMonsters | Central configuration
-- Edit gameplay balance and presentation here. Server capacity remains controlled by start.bat.

HVM = HVM or {}
HVM.Config = HVM.Config or {}

HVM.Config.General = {
    Name = "Люди VS Монстры",
    Version = HVM.Version or "0.1.0"
}

HVM.Config.Teams = {
    Humans = {
        ID = HVM.Constants.Team.HUMANS,
        Key = "humans",
        Name = "Люди",
        Color = Color(70, 145, 235),
        TextColor = Color(165, 205, 255),
        Joinable = true,
        Unlimited = true,
        Model = "models/player/Group01/male_04.mdl",
        DefaultWeapon = "weapon_fists"
    },
    Monsters = {
        ID = HVM.Constants.Team.MONSTERS,
        Key = "monsters",
        Name = "Монстры",
        Color = Color(225, 85, 65),
        TextColor = Color(255, 175, 155),
        Joinable = true,
        Unlimited = false,
        Model = "models/player/zombie_fast.mdl",
        DefaultWeapon = "weapon_fists"
    },

    -- Bots cannot interact with the Derma team picker.
    -- "auto" fills available Monster slots first, then assigns remaining bots to Humans.
    BotDefaultTeam = "auto"
}

-- One initial monster slot remains available through four connected players.
-- Each additional block of PlayersPerMonster connected players unlocks another slot.
-- With PlayersPerMonster = 3: 1-4 players => 1 slot; 5-7 => 2; 8-10 => 3.
HVM.Config.MonsterSlots = {
    Initial = 1,
    PlayersPerMonster = 3
}

HVM.Config.Progression = {
    MaxLevel = 100,
    -- XP rewards and level thresholds will be tuned in a separate balance pass.
    XP = {}
}

HVM.Config.Rounds = {
    -- Round timing will be configured when the Round Manager is implemented.
}

-- Map-specific camera configuration.
-- Add actual Vector coordinates after inspecting the map in-game; no coordinates are guessed here.
HVM.Config.Maps = {
    ByName = {
        ["gm_bigcity_winter"] = {
            -- Example:
            -- TeamPickerCamera = {
            --     Position = Vector(0, 0, 0), -- exact camera position
            --     LookAt = Vector(0, 0, 0),   -- point the camera looks at
            --     Orbit = false,             -- true rotates around LookAt
            --     FOV = 75
            -- }
        }
    }
}

HVM.Config.Spawns = {
    -- Optional per-map custom spawn points. If a team list is absent or empty,
    -- inherited Sandbox/Base spawn selection is preserved.
    ByMap = {
        -- Example (only enter coordinates verified in the actual map):
        -- ["gm_bigcity_winter"] = {
        --     humans = {
        --         { Pos = Vector(0, 0, 64), Ang = Angle(0, 0, 0) }
        --     },
        --     monsters = {
        --         { Pos = Vector(256, 0, 64), Ang = Angle(0, 180, 0) }
        --     }
        -- }
    }
}

HVM.Config.Storage = {
    Backend = "sqlite",
    SQLite = {
        DatabaseName = "hvm"
    }
}

HVM.Config.UI = {
    StatusHUD = {
        Enabled = true,
        Width = 460,
        Height = 42,
        CenterGap = 20,
        BarHeight = 12,
        TipWidth = 13,
        BottomOffset = 34,
        ArmorMax = 100,
        -- Durations in seconds, peak displacement in pixels at 1080p.
        Motion = {
            FillTime = 0.13,
            TrailDelay = 0.18,
            TrailTime = 0.38,
            ShakeTime = 0.23,
            ShakePixels = 5
        },
        HealthTrailColor = Color(255, 183, 162, 225),
        ArmorTrailColor = Color(167, 229, 255, 225),
        HealthColor = Color(235, 78, 82, 245),
        ArmorColor = Color(73, 166, 235, 245),
        HealthTrackColor = Color(235, 78, 82, 62),
        ArmorTrackColor = Color(73, 166, 235, 62),
        LabelColor = Color(225, 232, 241, 240)
    },

    PlayerNames = {
        Enabled = true,
        MaxDistance = 650,
        HeightOffset = 5,
        Scale = 0.045,
        FontSize = 96,
        FontWeight = 650,
        PaddingX = 13,
        PaddingY = 7,
        CornerRadius = 12,
        BackgroundColor = Color(8, 13, 20, 218),
        BorderAlpha = 135
    },

    Crosshair = {
        Enabled = true,
        Size = 2,
        OutlineSize = 1,
        Color = Color(255, 255, 255, 235),
        OutlineColor = Color(0, 0, 0, 210)
    },

    TeamPicker = {
        Title = "ВЫБЕРИТЕ СТОРОНУ",
        Subtitle = "Выберите команду, за которую хотите играть",
        Camera = {
            Radius = 420,
            Height = 190,
            LookAtHeight = 48,
            OrbitSpeed = 0.035,
            FOV = 75,
            CollisionPadding = 8
        }
    },

    Scoreboard = {
        RefreshInterval = 0.5,
        Width = 1160,
        Height = 720,
        RowHeight = 48,
        TeamHeaderHeight = 40,
        ProfileWidth = 340,
        ActiveTeamSpaceShare = 0.70,
        ScrollbarWidth = 3
    },

    -- Quiet, minimal UI sounds. Paths use stock Garry's Mod / Source sounds.
    Sounds = {
        TeamPickerOpen = "ui/buttonrollover.wav",
        TeamPickerHover = "ui/buttonrollover.wav",
        TeamPickerSelect = "ui/buttonclick.wav",
        ScoreboardPlayerHover = "ui/buttonrollover.wav",
        ScoreboardPlayerSelect = "ui/buttonclick.wav",
        ScoreboardCategoryHover = "ui/buttonrollover.wav",
        ScoreboardCategoryToggle = "ui/buttonclick.wav"
    }
}
