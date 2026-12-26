-- HVM: Серверные настройки одной карты; загружаются только при совпадении имени карты.
-- Настройки только этой карты. Указывайте проверенные в игре координаты.
-- При пустом Spawns используются стандартные точки Sandbox.
return {
    -- HVM: Необязательная камера карты: Position и LookAt — координаты Vector, Orbit — движение по орбите, FOV — угол обзора в градусах.
    -- TeamPickerCamera = {
    --     Position=Vector(0,0,0), LookAt=Vector(0,0,0), Orbit=false, FOV=75
    -- },
    -- HVM: Массив точек появления по ключам сторон. Pos — Vector в единицах Source, Ang — Angle в градусах. Пусто = обычные точки карты.
    Spawns = {
        -- humans = {{Pos=Vector(0,0,64),Ang=Angle(0,0,0)}},
        -- monsters = {{Pos=Vector(256,0,64),Ang=Angle(0,180,0)}},
        -- HVM: administration — только реальные проверенные координаты базы.
        -- Без точек !adminbase сообщает, что база ещё не настроена.
        -- administration = {{Pos=Vector(0,0,64),Ang=Angle(0,0,0)}}
    }
}
