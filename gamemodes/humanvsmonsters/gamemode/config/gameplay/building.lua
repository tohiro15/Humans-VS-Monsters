-- HVM: Серверные правила строительства, прочности и возврата слотов.
-- Builder slots. Durations are seconds; props become damageable once frozen.
return {
    -- HVM: false выключает систему строительства HVM.
    Enabled=true,
    -- HVM: Максимальное число доступных слотов построек на строителя.
    MaxProps=10,
    -- HVM: Начальная прочность пропа в единицах HP, если нет особого значения.
    DefaultHealth=100,
    -- HVM: Задержка возврата слота после уничтожения, секунды.
    RecoverySeconds=30, -- Starting setting; tune without changing the implementation.
    -- HVM: Учитывать задержку возврата при уничтожении владельцем.
    SelfDamageCooldown=false,
    -- HVM: Учитывать задержку возврата при уничтожении миром.
    WorldDamageCooldown=false,
    -- HVM: Длительность визуального выделения повреждённой постройки, секунды.
    DamageFlashSeconds=2.5,
    -- Optional exact model names (lowercase) override the default HP.
    -- HVM: Особая прочность по точному пути модели в нижнем регистре; пустая таблица использует DefaultHealth.
    HealthByModel={},
}
