-- HVM: Меню выбора стороны и класса: интро, карусель и камера.
-- Настройки: ui/team_picker.lua. Логика находится в модулях режима.
return {
    -- HVM: Enabled включает интро; Hold — пауза, MoveDuration — движение, CardsDelay — задержка карточек, CardsDuration — длительность их появления (секунды).
    Intro = { Enabled=true, Hold=0.20, MoveDuration=0.65, CardsDelay=0.48, CardsDuration=0.40 },
    -- HVM: Duration — переход в секундах; FadeStart/FadeEnd — границы исчезновения карточек относительно позиции.
    Carousel = { Duration=0.30, FadeStart=1.02, FadeEnd=1.90 },
    -- HVM: Камера по умолчанию; серверная конфигурация текущей карты может её переопределить.
    Camera = {
        -- HVM: Запас до препятствия в единицах Source.
        CollisionPadding = 8,
        -- HVM: Угол обзора в градусах.
        FOV = 75,
        -- HVM: Высота камеры в единицах Source.
        Height = 190,
        -- HVM: Высота точки взгляда в единицах Source.
        LookAtHeight = 48,
        -- HVM: Скорость перемещения по орбите.
        OrbitSpeed = 0.035,
        -- HVM: Радиус орбиты, единицы Source.
        Radius = 420,
    },
    -- HVM: Подзаголовок экрана выбора.
    Subtitle = "Выберите команду, за которую хотите играть",
    -- HVM: Заголовок экрана выбора.
    Title = "ВЫБЕРИТЕ СТОРОНУ",
}
