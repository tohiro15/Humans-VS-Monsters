-- HVM: Звуки интерфейса, чата и выбора оружия. Файлы должны существовать в sound/ и доставляться клиентам.
-- Настройки: ui/sounds.lua. Логика находится в модулях режима.
return {
    -- HVM: Служебная ревизия совместимости обновлений; не настройка громкости.
    Revision=11,
    -- Мягкое наведение Kenney, тактильный клик, клавиатура и уведомления Mildly Useless (CC0).
    -- Volume 0 отключает конкретный эффект.
    -- HVM: Открытие и закрытие TAB без звука, только кнопки и наведение озвучены.
    -- HVM: Наведение на заголовок стороны TAB; путь относительно sound/.
    ScoreboardCategoryHover = "hvm/ui/kenney_hover.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    ScoreboardCategoryHoverVolume = 0.065,
    -- HVM: Сворачивание/разворачивание стороны TAB; путь относительно sound/.
    ScoreboardCategoryToggle = "hvm/ui/tactile_click.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    ScoreboardCategoryToggleVolume = 0.11,
    -- HVM: Наведение на строку игрока; путь относительно sound/.
    ScoreboardPlayerHover = "hvm/ui/kenney_hover.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    ScoreboardPlayerHoverVolume = 0.065,
    -- HVM: Выбор игрока; путь относительно sound/.
    ScoreboardPlayerSelect = "hvm/ui/tactile_click.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    ScoreboardPlayerSelectVolume = 0.11,
    -- HVM: Наведение в меню выбора; путь относительно sound/.
    TeamPickerHover = "hvm/ui/kenney_hover.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    TeamPickerHoverVolume = 0.065,
    -- HVM: Открытие меню выбора; путь относительно sound/.
    TeamPickerOpen = "hvm/ui/tactile_click.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    TeamPickerOpenVolume = 0.09,
    -- HVM: Подтверждение выбора/кнопки меню; путь относительно sound/.
    TeamPickerSelect = "hvm/ui/tactile_click.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    TeamPickerSelectVolume = 0.11,
    -- HVM: Прокрутка оружия; путь относительно sound/.
    WeaponSelectorMove = "hvm/ui/weapon_scroll.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    WeaponSelectorMoveVolume = 0.08,
    -- HVM: Подтверждение выбора оружия; путь относительно sound/.
    WeaponSelectorSelect = "hvm/ui/weapon_select.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    WeaponSelectorSelectVolume = 0.135,
    -- HVM: Отказ при недоступном выборе; путь относительно sound/.
    WeaponSelectorDeny = "hvm/ui/weapon_reject.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    WeaponSelectorDenyVolume = 0.13,
    -- HVM: Наведение на элемент чата; путь относительно sound/.
    ChatHover = "hvm/ui/kenney_hover.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    ChatHoverVolume = 0.065,
    -- HVM: Клик по элементу чата; путь относительно sound/.
    ChatClick = "hvm/ui/tactile_click.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    ChatClickVolume = 0.11,
    -- HVM: Звук набора текста; путь относительно sound/.
    ChatKey = "hvm/ui/typing_tick.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    ChatKeyVolume = 0.04,
    -- HVM: Echo принятого сервером local/global/admin сообщения отправителю; путь относительно sound/.
    ChatSend = "hvm/ui/chat_send_pop.wav", -- SFXMint Soft Pop UI Element Appear 02
    -- HVM: Громкость 0…0.2; 0 отключает этот звук.
    ChatSendVolume = 0.18,
    -- HVM: Звук принятого local/global/admin сообщения остальным получателям.
    ChatReceive = "hvm/ui/chat_receive_pop.wav", -- SFXMint Text Appear UI Pop 73
    -- HVM: Громкость 0…0.2; 0 отключает этот звук.
    ChatReceiveVolume = 0.2,
    -- HVM: Отдельный сигнал объявления, без обычного звука отправки; путь относительно sound/.
    ChatAnnouncement = "hvm/ui/announcement_chime.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    ChatAnnouncementVolume = 0.17,
    -- Оригинальный лёгкий UI-whoosh, WAV 0.320 с, только локально.
    -- HVM: Появление памятки; путь относительно sound/.
    OnboardingOpen = "hvm/ui/onboarding_whoosh.wav",
    -- HVM: Громкость 0…1; 0 отключает этот звук.
    OnboardingOpenVolume = 0.12,
}
