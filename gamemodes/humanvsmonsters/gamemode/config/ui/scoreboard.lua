-- HVM: Размеры, обновление и действия панели TAB.
-- Настройки: ui/scoreboard.lua. Логика находится в модулях режима.
return {
    -- HVM: Доля свободного пространства раскрытой команды, от 0 до 1.
    ActiveTeamSpaceShare = 0.7,
    -- HVM: Базовая высота панели.
    Height = 720,
    -- HVM: Базовая ширина профиля.
    ProfileWidth = 330,
    -- HVM: Доля ширины, отведённая профилю.
    ProfileShare = 0.34,
    -- HVM: Высота предпросмотра модели.
    ProfilePreviewHeight = 150,
    -- HVM: Высота кнопки действия администратора.
    AdminButtonHeight = 36,
    -- HVM: Отступ между действиями.
    AdminButtonGap = 6,
    -- HVM: Интервал обновления данных TAB, секунды.
    RefreshInterval = 0.5,
    -- HVM: Базовая высота строки игрока.
    RowHeight = 56,
    -- HVM: Размер значка игрока.
    IconSize = 36,
    -- HVM: Размер значка монстра.
    MonsterIconSize = 44,
    -- HVM: Отдельное приближение модели внутри значка.
    MonsterIconZoom = 1.8, -- Приближение силуэта внутри иконки, отдельно от её размера.
    -- HVM: Толщина полосы прокрутки.
    ScrollbarWidth = 3,
    -- HVM: Высота заголовка стороны.
    TeamHeaderHeight = 40,
    -- HVM: Базовая ширина панели.
    Width = 1160,
    -- HVM: Читаемые подписи фактических SAM-рангов. Ключ — точное имя
    -- ранга (в нижнем регистре); не определяет права. Остальные ранги
    -- отображаются как зарегистрированы в SAM.
    RankLabels = {
        user="Игрок",
        vip="VIP",
        admin="Администратор",
        superadmin="Суперадмин",
    },
    -- Кнопки вызывают штатные команды SAM: его права и иммунитет проверяет сервер.
    -- HVM: Кнопки команд SAM; наличие кнопки не даёт разрешения. Поля команд должны соответствовать SAM.
    -- HVM: Command — зарегистрированная команда SAM, Label — подпись, Icon — ключ изображения, Danger — визуальный акцент, Reason/Duration — поля причины и срока, Muted/Frozen — серверные состояния для взаимно исключающих кнопок.
    AdminActions = {
        {Command="goto",Label="Телепорт к игроку",Icon="goto"},
        {Command="bring",Label="Призвать к себе",Icon="bring"},
        {Command="freeze",Label="Заморозить",Icon="freeze",Frozen=false},
        {Command="unfreeze",Label="Разморозить",Icon="unfreeze",Frozen=true},
        {Command="kick",Label="Кикнуть",Icon="kick",Danger=true,Reason=true},
        {Command="ban",Label="Забанить",Icon="ban",Danger=true,Reason=true,Duration=true},
        {Command="mute",Label="Замьютить",Icon="mute",Reason=true,Duration=true,Muted=false},
        {Command="unmute",Label="Размьютить",Icon="unmute",Muted=true},
    },
}
