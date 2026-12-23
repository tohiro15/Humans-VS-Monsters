# Мини-библиотека HVM.UI

Общие компоненты загружаются перед экранами в shared.lua. Новые экраны используют их, а не копируют реализации из меню выбора. Внешних UI-зависимостей нет.

- `cl_theme.lua`: тема и шрифты из `config/ui/theme.lua`, `Accent(teamID)`, `FitText`, `WrapText`, `ArtUV`, геометрическая маска `RoundedImage`, `AngularPanel`.
- `cl_components.lua`: `Label(parent,text,font,color,height)`, `Button(parent,text,callback,accent)`, `PlaySound(key)`, `Ease`, `EntranceProgress`, `CarouselAlpha`, текстовый логотип `DrawBrand`.
- `cl_icons.lua`: векторные пиктограммы действий через `DrawAbilityIcon`.
- `PlayerEntity(ply)` выбирает реальное NPC-тело или обычного игрока. `PlayerModel(ply)` возвращает модель этого тела; пока NPC-тело не передано клиенту, используется превью активного класса, а не модель скрытого игрока. TAB использует этот же компонент и обновляет строку/профиль при смене модели или активного класса.
- `ModelIcon(parent,model,size,zoom)` создаёт локальную иконку с приближением содержимого без перестройки общего spawnicon-кэша. В TAB размеры и приближение монстров задаются MonsterIconSize/MonsterIconZoom в config/ui/scoreboard.lua.
- `DrawNameplate(name,className,accent,config,opacity)` задаёт общий стиль надписей над союзниками: ник, активный класс, лёгкая подложка и акцентная линия. Мир/видимость обрабатывает cl_player_names.lua, настройки — config/ui/player_names.lua. Обычные player, DrGBase и VJ тела проходят один путь. Подписи противников, мёртвых, дальних и скрытых стеной персонажей не показываются.

```lua
local button = HVM.UI.Button(parent, "ПРОДОЛЖИТЬ", function() end, true)
button.HVMAccent = HVM.UI.Accent(teamID)
button:Dock(BOTTOM)
button:SetTall(46)
local text = HVM.UI.Label(parent, "Описание", "Body", HVM.UI.Theme.Muted, 48)
```

Имена шрифтов в Label задаются без префикса HVM.UI. Третий элемент записи шрифта в theme.lua необязателен и задаёт семейство. Логотип использует Russo One, обычный текст — Roboto. Шрифты создаются при загрузке, не внутри Paint.

`RoundedImage(radius,x,y,w,h,paint)` вызывается только из Paint для 2D-содержимого; не оборачивайте им отдельный 3D-проход DModelPanel. Для затухания портрета выставляйте alpha самой DModelPanel: её 3D blend не наследует прозрачность родителя.

`config/ui/team_picker.lua` управляет первым появлением и краями карусели. При первом обязательном выборе заголовок переезжает из центра вверх, затем появляются стороны; повторное открытие и resize не запускают вступление заново. Исчезающие карточки достигают нулевой прозрачности до SetVisible(false); существующие панели продолжают двигаться, без копий.

По краям нет затемняющих полос/вуали: затухают только сами карточки и модели. В DrawBrand VGUI-clipping временно отключается и восстанавливается после рисования: иначе VGUI обрезает отрицательные локальные координаты центрированного текста до применения матрицы. Любые исправления общих кнопок/текста/переходов делайте здесь, а экран должен вызывать компонент.
