"""Verify the production vector icon API without a game frame.

Optional: pass --preview PATH to create a static SVG using the actual
DrawPoly/DrawRect operations at 24px and 52px. Normal test runs write nothing.
"""
import argparse
from html import escape
from pathlib import Path
import re
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
shapes = []
color = (0, 0, 0, 255)


def set_color(r, gg, b, a):
    global color
    color = (r, gg, b, a)


def polygon(points):
    shapes.append(("poly", tuple((points[i].x, points[i].y) for i in range(1, len(points)+1)), color))


def rect(x, y, w, h):
    shapes.append(("rect", (x, y, w, h), color))


def outline(x, y, w, h, width=1):
    shapes.append(("outline", (x, y, w, h, width), color))


def circle(x, y, r, tint):
    shapes.append(("circle", (x, y, r), (tint.r, tint.g, tint.b, tint.a or 255)))


g.py_color, g.py_poly, g.py_rect, g.py_outline, g.py_circle = set_color, polygon, rect, outline, circle
lua.execute(r'''
CLIENT=true
HVM={UI={}}
function Color(r,g,b,a)return {r=r,g=g,b=b,a=a or 255} end
draw={NoTexture=function()end}
surface={
 SetDrawColor=function(r,g,b,a)
  if type(r)=="table" then py_color(r.r,r.g,r.b,r.a or 255)
  else py_color(r,g,b,a or 255)end
 end,
 DrawPoly=py_poly,DrawRect=py_rect,DrawOutlinedRect=py_outline,DrawCircle=py_circle,
}
''')
lua.execute((ROOT / "ui/cl_icons.lua").read_text(encoding="utf-8-sig"))
ui = g.HVM.UI


def capture(key, x=0, y=0, size=24, tint=(174, 211, 255, 255), wrapper=None):
    shapes.clear()
    if wrapper:
        if wrapper in ("DrawClaw", "DrawAdminCrown", "DrawMonsterRevealIcon"):
            ui[wrapper](x, y, size, g.Color(*tint))
        else:
            ui[wrapper](key, x, y, size, g.Color(*tint))
    else:
        ui.DrawIcon(key, x, y, size, g.Color(*tint))
    return tuple(shapes)


def positive_convex(points):
    """Source DrawPoly needs clockwise convex vertices in screen space."""
    turns = []
    for i, a in enumerate(points):
        b, c = points[(i+1) % len(points)], points[(i+2) % len(points)]
        turns.append((b[0]-a[0])*(c[1]-b[1])-(b[1]-a[1])*(c[0]-b[0]))
    area = sum(p[0]*q[1]-q[0]*p[1] for p, q in zip(points, points[1:]+points[:1])) / 2
    assert area > 0 and min(turns) >= -1e-7, (points, turns, area)


new_keys = ("crown", "players", "skull", "admin_action", "pistol", "medkit",
            "heal_self", "heal_group", "cog", "claw", "close", "build", "repair",
            "reload", "grab", "score", "xp", "check")
for size in (14, 24, 48, 96):
    for key in new_keys:
        parts = capture(key, 13, 19, size)
        assert parts, key
        for kind, values, tint in parts:
            if kind == "poly":
                positive_convex(values)
                assert all(13-1e-6 <= px <= 13+size+1e-6 and 19-1e-6 <= py <= 19+size+1e-6
                           for px, py in values), (key, size, values)

# Stable aliases and legacy call paths, including exact approved chart at
# its actual TAB size. The native monster mask is distinct from claw marks.
assert capture("deaths") == capture("skull")
assert capture("staff") == capture("admin_shield") == capture("admin_action")
assert capture("players", size=21, wrapper="DrawScoreboardIcon") == capture("players", size=21)
assert capture("crown", wrapper="DrawAdminCrown") == capture("crown")
assert capture("claw", wrapper="DrawClaw") == capture("claws")
assert capture("monster", wrapper="DrawScoreboardIcon") == capture("claw")
assert capture("monster") == capture("monster", wrapper="DrawMonsterRevealIcon") != capture("claw")
assert capture("settings") == capture("cog")
for key, alias in (("shoot", "pistol"), ("heal_other", "medkit"), ("heal_self", "heal_self"), ("heal_group", "heal_group")):
    assert capture(key, wrapper="DrawAbilityIcon") == capture(alias)
    assert capture(key, wrapper="DrawCombatAbilityIcon") == capture(alias)
for key in ("build", "repair", "fortify", "reload", "focus", "strike", "grab", "jump",
            "interaction", "laugh", "swap-mode", "deactivate", "stomp", "locked"):
    assert capture(key) == capture(key, wrapper="DrawCombatAbilityIcon") and capture(key)

chart = capture("profile_chart", 6, 8, 15, wrapper="DrawScoreboardIcon")
assert [shape[1] for shape in chart] == [(8, 16, 2, 5), (11, 13, 2, 8), (14, 9, 2, 12), (7, 22, 10, 1)]
assert len(capture("claw")) == 3  # continuous convex taper for each cut, no seam segments
for size in (14,18,21,24,52):
    bars=capture("ping",13,19,size)
    assert len(bars)==4 and all(kind=="rect" for kind,_,_ in bars)
    rects=[v for _,v,_ in bars]
    assert len({y+h for x,y,w,h in rects})==1 and len({w for x,y,w,h in rects})==1
    assert len({rects[i+1][0]-rects[i][0] for i in range(3)})==1
    assert len({rects[i+1][3]-rects[i][3] for i in range(3)})==1
assert capture("score") != capture("profile_chart") and capture("xp") != capture("score")
assert capture("xp") == capture("experience") and capture("check") == capture("confirm")

heads = capture("players", size=21)
assert len(heads) == 4 and len(heads[0][1]) == 16 and len(heads[2][1]) == 12
assert len(heads[1][1]) == len(heads[3][1]) == 8
def bounds(poly):
    return min(p[0] for p in poly), min(p[1] for p in poly), max(p[0] for p in poly), max(p[1] for p in poly)
left, right = bounds(heads[0][1]), bounds(heads[2][1])
# Intentionally distinct round and softly-squared heads, but exactly
# aligned top/bottom and equal bounding-box dimensions and pixel phase.
assert left[1] == right[1] and left[3] == right[3]
assert abs(left[2]-left[0]-(right[2]-right[0])) < 1e-7
dx = right[0]-left[0]
for p, q in zip(heads[1][1], heads[3][1]):
    assert abs(q[0]-p[0]-dx) < 1e-7 and abs(q[1]-p[1]) < 1e-7
assert min(p[0] for p in heads[2][1]) > max(p[0] for p in heads[0][1])

# Grasping hand's four rounded fingers have a common top, equal width
# and spacing; they are distinct from the palm, thumb and strike fist.
for size in (14,24,52):
    hand=capture("grab",size=size)
    fingers=[bounds(part[1]) for part in hand[1:5]]
    assert len(fingers)==4 and max(f[1] for f in fingers)-min(f[1] for f in fingers)<1e-7
    assert max(f[2]-f[0] for f in fingers)-min(f[2]-f[0] for f in fingers)<1e-7
    gaps=[fingers[i+1][0]-fingers[i][2] for i in range(3)]
    assert min(gaps)>0 and max(gaps)-min(gaps)<1e-7
assert capture("grab")!=capture("strike")

# Canonical shapes do not allocate fresh poly tables while drawing.
lua.execute(r'''
local old=surface.DrawPoly;local vertices={}
surface.DrawPoly=function(p)vertices[#vertices+1]=p end
HVM.UI.DrawClaw(0,0,24,Color(255,255,255))
HVM.UI.DrawClaw(10,20,36,Color(255,255,255))
assert(#vertices==6)
for i=1,3 do assert(vertices[i]==vertices[i+3]) end
surface.DrawPoly=old
''')
assert capture("skull", size=0) == ()

# DHTML cannot use Source's surface renderer. Keep its explicit local
# monster SVG and the static F4 design mock aligned.
def f4_monster(source):
    return re.search(r'<symbol id="i-monster"[^>]*>.*?</symbol>', source).group()

actual = f4_monster((ROOT / "ui/cl_profile_markup.lua").read_text(encoding="utf-8-sig"))
assert 'fill-rule="evenodd"' in actual and 'C2.5 4.8 4.8 6.4' in actual  # curved horns, eye cutouts
design = ROOT.parent / "design/f4-profile-preview.html"
if design.exists():
    assert f4_monster(design.read_text(encoding="utf-8-sig")) == actual

print("PASS: common icon geometry (clockwise convex/bounds), distinct aligned heads, exact TAB chart, aliases and cached claw vertices")


def svg_shape(part):
    kind, values, tint = part
    fill = "#" + "".join(f"{int(c):02x}" for c in tint[:3])
    opacity = float(tint[3])/255
    f = lambda n: f"{n:.3f}".rstrip("0").rstrip(".")
    if kind == "poly":
        pts = " ".join(f"{f(x)},{f(y)}" for x, y in values)
        return f'<polygon points="{pts}" fill="{fill}" opacity="{opacity:.3f}"/>'
    if kind in ("rect", "outline"):
        x, y, w, h = map(f, values[:4])
        style = f'fill="{fill}"' if kind == "rect" else f'fill="none" stroke="{fill}" stroke-width="{f(values[4])}"'
        return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" {style} opacity="{opacity:.3f}"/>'
    x, y, r = map(f, values)
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="none" stroke="{fill}" opacity="{opacity:.3f}"/>'


def preview(path):
    items = [
        ("players", "Игроки", "blue"), ("crown", "Администратор", "gold"),
        ("admin_action", "Действия админа", "blue"), ("profile_chart", "Подробнее", "blue"),
        ("skull", "Смерти", "red"), ("kills", "Убийства", "blue"),
        ("monster", "Монстр", "red"), ("claw", "Удар монстра", "red"),
        ("shoot", "Пистолет", "blue"), ("medkit", "Лечение союзника", "blue"),
        ("heal_self", "Самолечение", "blue"), ("heal_group", "Массовое лечение", "blue"),
        ("settings", "Настройки", "blue"), ("close", "Закрыть", "red"),
        ("build", "Молоток строителя", "blue"), ("repair", "Ремонт", "blue"),
        ("fortify", "Укрепление", "blue"), ("reload", "Перезарядка", "blue"),
        ("focus", "Концентрация", "blue"), ("strike", "Удар кулаком", "red"),
        ("grab", "Хват", "red"), ("jump", "Прыжок", "blue"),
        ("interaction", "Взаимодействие", "blue"), ("laugh", "Звук / смех", "red"),
        ("swap-mode", "Смена режима", "blue"), ("deactivate", "Отключить", "red"),
        ("stomp", "Топот", "red"), ("locked", "Заблокировано", "blue"),
        ("typing", "Набор сообщения", "blue"), ("voice", "Голос", "blue"),
        ("human", "Человек (TAB)", "blue"), ("human_reveal", "Роль человека", "blue"),
        ("role", "Класс игрока", "blue"), ("id", "Идентификатор", "blue"),
        ("copy", "Копировать", "blue"), ("ping", "Пинг", "blue"),
        ("goto", "Телепорт к игроку", "blue"), ("bring", "Призвать к себе", "blue"),
        ("freeze", "Заморозить", "blue"), ("unfreeze", "Разморозить", "blue"),
        ("kick", "Исключить", "red"), ("ban", "Заблокировать", "red"),
        ("mute", "Выключить голос", "red"), ("unmute", "Включить голос", "blue"),
        ("score", "Очки", "blue"), ("xp", "Опыт / XP", "gold"), ("check", "Подтвердить", "blue"),
    ]
    palette = {"blue": (174, 211, 255, 255), "red": (255, 143, 148, 255), "gold": (251, 204, 82, 255)}
    height=70+((len(items)+3)//4)*124+10
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="960" height="{height}" viewBox="0 0 960 {height}">',
           '<title>HVM: единая библиотека иконок</title>',
           f'<rect width="960" height="{height}" rx="12" fill="#101a27"/>',
           '<text x="20" y="34" fill="#f3f6fa" font-family="sans-serif" font-size="21">HVM · Иконки интерфейса</text>',
           '<text x="20" y="55" fill="#9eb1c8" font-family="sans-serif" font-size="12">Реальные Lua-примитивы · 24 px и 52 px · без игровых ресурсов</text>']
    for i, (key, label, tone) in enumerate(items):
        x, y = 16+(i % 4)*232, 70+(i//4)*124
        out.append(f'<rect x="{x}" y="{y}" width="226" height="116" rx="8" fill="#1e2d3f" stroke="#354860"/>')
        out.append(f'<text x="{x+12}" y="{y+17}" fill="#b9c9db" font-family="sans-serif" font-size="11">{escape(key)}</text>')
        out.extend(svg_shape(part) for part in capture(key, x+29, y+43, 24, palette[tone]))
        out.extend(svg_shape(part) for part in capture(key, x+106, y+29, 52, palette[tone]))
        out.append(f'<text x="{x+12}" y="{y+103}" fill="#eef2f8" font-family="sans-serif" font-size="14">{escape(label)}</text>')
    out.append("</svg>")
    path.write_text("\n".join(out)+"\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--preview", type=Path)
    args = parser.parse_args()
    if args.preview:
        preview(args.preview)
