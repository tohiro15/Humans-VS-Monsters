-- Настройки: ui/scoreboard.lua. Логика находится в модулях режима.
return {
    ActiveTeamSpaceShare = 0.7,
    Height = 720,
    ProfileWidth = 330,
    ProfileShare = 0.34,
    ProfilePreviewHeight = 150,
    AdminButtonHeight = 36,
    AdminButtonGap = 6,
    RefreshInterval = 0.5,
    RowHeight = 56,
    IconSize = 36,
    MonsterIconSize = 44,
    MonsterIconZoom = 1.8, -- Приближение силуэта внутри иконки, отдельно от её размера.
    ScrollbarWidth = 3,
    TeamHeaderHeight = 40,
    Width = 1160,
    -- Кнопки вызывают штатные команды SAM: его права и иммунитет проверяет сервер.
    AdminActions = {
        {Command="goto",Label="Телепорт к игроку",Icon="goto"},
        {Command="bring",Label="Призвать к себе",Icon="bring"},
        {Command="freeze",Label="Заморозить",Icon="freeze"},
        {Command="unfreeze",Label="Разморозить",Icon="unfreeze"},
        {Command="kick",Label="Кикнуть",Icon="kick",Danger=true,Reason=true},
        {Command="ban",Label="Забанить",Icon="ban",Danger=true,Reason=true,Duration=true},
        {Command="mute",Label="Замьютить",Icon="mute",Reason=true,Duration=true,Muted=false},
        {Command="unmute",Label="Размьютить",Icon="unmute",Muted=true},
    },
}
