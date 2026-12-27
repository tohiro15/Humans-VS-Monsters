-- HVM: Общая палитра и типографика HVM. Цвета задаются Color(R,G,B[,A]), каналы 0…255; A — непрозрачность.
-- Палитра и размеры шрифтов интерфейса.
return {
    -- HVM: Цветовые токены интерфейса.
    Theme = {
        -- HVM: Фон, поверхность и приподнятые элементы.
        Background=Color(31,43,58,244), Surface=Color(39,53,70,246), Raised=Color(49,67,86,248),
        -- HVM: Рамки, основной и второстепенный текст, цвет опасного действия.
        Border=Color(108,132,155,175), Text=Color(235,241,245), Muted=Color(180,195,207), Danger=Color(255,156,127),
        -- HVM: Фон и шапка открытого чата.
        ChatWindow=Color(17,24,35,245), ChatHeader=Color(30,43,60,247),
        -- HVM: Область истории, карточки и поле ввода.
        ChatLog=Color(13,20,30,175), ChatCard=Color(43,57,73,230), ChatInput=Color(24,36,52,255),
        -- HVM: Цвета каналов закрытого HUD.
        ChatLocal=Color(145,224,190), ChatGlobal=Color(133,197,255), ChatAnnouncement=Color(255,177,116),
        -- HVM: Цвет административного канала закрытого HUD.
        ChatAdmin=Color(255,103,114),
        -- The open window uses a narrower, softer palette; the approved
        -- closed-chat HUD retains the established channel/team colours.
        -- HVM: Более спокойные локальный и глобальный каналы открытого окна.
        ChatOpenLocal=Color(171,201,194), ChatOpenGlobal=Color(159,190,218),
        -- HVM: Цвета объявлений и админского канала открытого окна.
        ChatOpenAnnouncement=Color(220,188,140), ChatOpenAdmin=Color(224,149,154),
        -- HVM: Цвета ников людей и монстров в открытом чате.
        ChatOpenHumanName=Color(200,218,233), ChatOpenMonsterName=Color(214,172,165),
        -- HVM: Рамка обычного и активного поля ввода.
        ChatInputBorder=Color(81,103,127,185), ChatInputFocus=Color(145,174,201,235),
        -- HVM: Цвет выделения текста поля ввода.
        ChatInputSelection=Color(111,145,179),
        -- HVM: Порог хорошего и среднего пинга (мс): больше второго порога — плохой пинг.
        PingGoodMax=80, PingMediumMax=150,
        -- HVM: Цвета трёх уровней качества соединения.
        PingGood=Color(145,224,190),PingMedium=Color(255,201,125),PingPoor=Color(255,103,114)
    },
    -- HVM: Кортежи {размер, насыщенность[, семейство шрифта]}. При замене проверяйте наличие кириллицы и читаемость.
    Fonts = {Title={30,800},RoleRevealTitle={34,400,"Russo One"},Heading={23,700},Body={16,500},Small={13,600},
        -- HVM: Названия карточек и сторон.
        CardTitle={18,400,"Russo One"},CardSideTitle={20,400,"Russo One"},
        -- HVM: Заголовок, описание и сводка класса.
        ClassHeading={23,400,"Russo One"},ClassBody={18,400,"PT Sans"},CardSummary={16,400,"PT Sans"},
        PickerDescription={18,500,"Roboto"},PickerSummary={16,500,"Roboto"},PickerCTA={18,600,"Roboto"},
        -- HVM: Шрифты логотипа и интро.
        Brand={16,400,"Russo One"},IntroBrand={38,400,"Russo One"},
        -- HVM: Шапка, текст сообщений и никнейм открытого чата.
        ChatTitle={19,400,"Russo One"},ChatBody={17,500,"Roboto"},ChatName={16,400,"Russo One"},
        -- HVM: Время и вкладки чата.
        ChatMeta={13,500,"Roboto"},ChatTab={16,700,"PT Sans"},
        -- HVM: Подписи каналов и теги.
        ChatChannelTab={14,400,"Russo One"},ChatChannelTag={12,400,"Russo One"},
        -- HVM: Текст и время открытого окна.
        ChatOpenBody={18,500,"Roboto"},ChatOpenTime={14,500,"Roboto"},
        -- HVM: Заголовки TAB и сторон.
        ScoreboardTitle={23,400,"Russo One"},ScoreboardTeamTitle={16,400,"Russo One"},
        -- HVM: Имя и роль игрока в строке TAB.
        ScoreboardPlayerName={18,700,"PT Sans"},ScoreboardRole={15,600,"PT Sans"},
        -- HVM: Второстепенные данные и имя профиля.
        ScoreboardMeta={14,500,"PT Sans"},ScoreboardProfileName={23,700,"PT Sans"},
        -- HVM: Разделы профиля и числовые показатели.
        ScoreboardSection={14,700,"PT Sans"},ScoreboardStatValue={21,700,"PT Sans"},
        -- HVM: Действия администратора и Steam ID.
        ScoreboardAction={16,700,"PT Sans"},ScoreboardID={16,600,"PT Sans"},
        -- HVM: Счётчик игроков.
        ScoreboardCount={16,700,"PT Sans"},
        -- HVM: Название и значение шкалы здоровья/брони.
        StatusLabel={14,400,"Russo One"},StatusValue={22,400,"Russo One"},
        -- HVM: Название способности: плотный читаемый шрифт, компактный размер для длинной строки.
        AbilityTitle={18,400,"Russo One"},AbilityTitleCompact={16,400,"Russo One"},
        -- HVM: Подпись клавиши способности; не зависит от заголовка.
        AbilityKey={16,400,"Russo One"},
        -- HVM: Оставшееся время и подсказка способности.
        AbilityCooldown={21,400,"Russo One"},AbilityHint={15,600,"PT Sans"}}
}
