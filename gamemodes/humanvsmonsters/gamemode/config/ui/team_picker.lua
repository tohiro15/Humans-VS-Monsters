-- Настройки: ui/team_picker.lua. Логика находится в модулях режима.
return {
    Intro = { Enabled=true, Hold=0.20, MoveDuration=0.65, CardsDelay=0.48, CardsDuration=0.40 },
    Carousel = { Duration=0.30, FadeStart=1.02, FadeEnd=1.90, EdgeWidth=34,
        EdgeColor=Color(11,18,27,210) },
    Camera = {
        CollisionPadding = 8,
        FOV = 75,
        Height = 190,
        LookAtHeight = 48,
        OrbitSpeed = 0.035,
        Radius = 420,
    },
    Subtitle = "Выберите команду, за которую хотите играть",
    Title = "ВЫБЕРИТЕ СТОРОНУ",
}
