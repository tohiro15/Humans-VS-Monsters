-- HVM: Настройки клиентского прицела.
-- Настройки: ui/crosshair.lua. Логика находится в модулях режима.
return {
    -- HVM: Цвет центра прицела RGBA (0…255).
    Color = Color(255, 255, 255, 235),
    -- HVM: false выключает собственный прицел.
    Enabled = true,
    -- HVM: Цвет обводки RGBA.
    OutlineColor = Color(0, 0, 0, 210),
    -- HVM: Толщина обводки.
    OutlineSize = 1,
    -- HVM: Размер центральной точки.
    Size = 2,
}
