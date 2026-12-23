-- Настройки: ui/player_names.lua. Логика находится в модулях режима.
return {
    BackgroundAlpha = 70, -- Лёгкая подложка из общей темы, без плотной цветной плашки.
    Enabled = true,
    FontSize = 48,
    FontWeight = 600,
    ClassFontSize = 28,
    HeightOffset = 8,
    MaxDistance = 650,
    FadeStart = 450,
    MaxWidth = 420, -- Длинные никнеймы и классы сокращаются, а не растягивают плашку.
    PaddingX = 20,
    PaddingY = 10,
    LineGap = 6,
    Scale = 0.05,
    ShowTyping = true,
    ShowVoice = true,
    CommunicationSize = 48, -- Размер значка в координатах 3D2D, до применения Scale.
    CommunicationPadding = 8,
    CommunicationGap = 10,
}
