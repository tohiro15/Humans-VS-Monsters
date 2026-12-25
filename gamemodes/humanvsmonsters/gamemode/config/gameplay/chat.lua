-- HVM: Доставка, ограничения и история собственного чата HVM.
-- Server routing and limits. Local range uses Source units.
return {
    -- HVM: Включает собственный чат HVM.
    Enabled=true,
    -- HVM: Максимальная дистанция локальных сообщений в игровых единицах Source.
    LocalRadius=800,
    -- HVM: Ограничение длины сообщения.
    MaxCharacters=280,
    -- HVM: Минимальная пауза между обычными сообщениями, секунды.
    MessageCooldown=0.65,
    -- HVM: Отдельная пауза между объявлениями, секунды. Не заменяет проверку прав.
    AnnouncementCooldown=5,
    -- HVM: Через сколько секунд сбрасывается состояние набора текста.
    TypingTimeout=5,
    -- HVM: Максимальное число записей в локальной истории интерфейса.
    HistoryLimit=100,
    -- HVM: Закрывать поле ввода после успешной отправки; false оставляет его открытым.
    CloseAfterSend=true, -- A successful submission closes the input frame.
    -- HVM: Локальная анимация новых букв/цифр, только визуальная; никаких
    -- сетевых сообщений, таймеров на символ или изменений реального ввода.
    TypingAnimation={Enabled=true,Duration=0.15,MaxGlyphs=4},
    -- HVM: Duration в секундах (0.08–0.35), MaxGlyphs — максимум активных (1–6).
    -- HVM: Старое общее значение обычных сообщений (fallback для прежней конфигурации).
    MessageSounds=true,
    -- HVM: Начальные локальные звуки по типу. Local/Global/Admin — отправка
    -- и получение сообщений; System — только реальные сообщения сервера.
    -- Typing — набор, Announcement — специальный звук объявления.
    SoundPreferences={Local=true,Global=true,Admin=true,System=true,Typing=true,Announcement=true},
    -- UI feedback for accepted announcements is configured in ui/sounds.lua.
}
