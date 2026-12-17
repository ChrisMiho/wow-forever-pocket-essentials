import re, os
R = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(R, "..", "gold2", "feature.html")).read()
STYLE = re.search(r"<style>(.*?)</style>", src, re.S).group(1)
COIN = re.search(r'(<svg width="44".*?</svg>)<span', src, re.S).group(1)
FONT = "'Avenir Next','Helvetica Neue',Helvetica,Arial,sans-serif"
DISP = "Optima,Candara,'Gill Sans',sans-serif"
G, GH, IV = "#e6cc80", "#f6e7b4", "#f7efd9"
SLAY, LOOT, OBJ, EVT = "#ff7366", "#ffd94d", "#80ccff", "#bf8cff"
GREEN = "#7be08a"

EXTRA = """
.slot{border-radius:10px;overflow:hidden;box-shadow:0 0 0 1px rgba(230,204,128,.3),0 0 70px 4px rgba(236,190,100,.12),0 40px 70px -24px rgba(236,180,90,.3),0 30px 80px rgba(0,0,0,.7)}
.slot svg{position:absolute;left:0;top:0}
.c{display:none}
.under{display:none}
.ill{position:absolute;left:452px;top:602px;width:768px;text-align:center;font-size:16px;letter-spacing:.22em;text-transform:uppercase;color:#c9b889}
"""

def T(x, y, s, size=14, fill=IV, w=500, anchor="start", fam=FONT, ls=0, op=1):
    return f'<text x="{x}" y="{y}" font-family="{fam}" font-weight="{w}" font-size="{size}" fill="{fill}" text-anchor="{anchor}" letter-spacing="{ls}" opacity="{op}">{s}</text>'

DEFS = """<defs>
<radialGradient id="w" cx="0.5" cy="0.4" r="0.8"><stop offset="0" stop-color="#1c1915"/><stop offset="1" stop-color="#08080a"/></radialGradient>
<linearGradient id="rim" x1="0.1" y1="0" x2="0.9" y2="1"><stop offset="0" stop-color="#fff6d2"/><stop offset="0.35" stop-color="#e6cc80"/><stop offset="0.6" stop-color="#9a6f28"/><stop offset="0.85" stop-color="#e3c471"/><stop offset="1" stop-color="#b8893a"/></linearGradient>
<linearGradient id="arr" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fffbe6"/><stop offset="1" stop-color="#d9a94a"/></linearGradient>
<linearGradient id="btn" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f6e7b4"/><stop offset="1" stop-color="#c79a45"/></linearGradient>
</defs>"""

def world():
    return ('<rect width="768" height="432" fill="url(#w)"/>'
            '<path d="M0 230 q130 -60 270 -18 t250 -28 t248 20 V432 H0z" fill="#e6cc80" fill-opacity=".045" stroke="#e6cc80" stroke-opacity=".18"/>'
            '<path d="M0 290 q200 -44 380 -12 t388 -22 V432 H0z" fill="#0b0a09" fill-opacity=".55" stroke="#e6cc80" stroke-opacity=".12"/>')

def panel(x, y, w, h, rx=6, op=.55):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="#0d0c0a" fill-opacity=".94" stroke="{G}" stroke-opacity="{op}" stroke-width="1.2"/>'

def dot(x, y, c, r=8):
    return f'<circle cx="{x}" cy="{y}" r="{r*1.75}" fill="{c}" opacity=".2"/><circle cx="{x}" cy="{y}" r="{r}" fill="{c}" stroke="#0a0a0c" stroke-width="1.5"/>'

def turnin(x, y, r=9):
    return (f'<circle cx="{x}" cy="{y}" r="{r*1.75}" fill="{LOOT}" opacity=".18"/><circle cx="{x}" cy="{y}" r="{r}" fill="#14120e" stroke="{LOOT}" stroke-width="1.5"/>'
            + T(x, y + r * .55, "?", size=r * 1.5, fill=LOOT, w=700, anchor="middle"))

def sc_quests():
    s = world() + panel(24, 24, 500, 384)
    s += T(42, 52, "WORLD MAP", 13, G, 600, ls=2.4)
    s += f'<path d="M44 66H504" stroke="{G}" stroke-opacity=".3"/>'
    s += f'<path d="M70 150 q30 -60 110 -56 q60 -30 130 -6 q90 -10 140 50 q40 60 10 130 q-30 70 -120 78 q-70 30 -150 4 q-90 -6 -120 -80 q-24 -60 0 -120z" fill="#1c1912" stroke="{G}" stroke-opacity=".4" stroke-width="1.2"/>'
    s += f'<path d="M120 330 q60 -90 150 -80 t190 -90" fill="none" stroke="{G}" stroke-opacity=".3" stroke-width="2" stroke-dasharray="7 7"/>'
    s += f'<path d="M300 90 q-30 70 10 130 t-20 170" fill="none" stroke="#6fa8c8" stroke-opacity=".3" stroke-width="5" stroke-linecap="round"/>'
    for x, y in [(150, 180), (176, 204), (138, 222), (196, 170), (170, 236)]: s += dot(x, y, SLAY)
    for x, y in [(380, 150), (410, 172), (366, 186)]: s += dot(x, y, LOOT)
    for x, y in [(420, 290), (392, 312)]: s += dot(x, y, OBJ)
    s += dot(250, 318, EVT) + turnin(318, 128)
    s += f'<circle cx="286" cy="242" r="15" fill="{GH}" opacity=".14"/><path d="M286 228 l9 24 -9 -6 -9 6z" fill="{IV}" stroke="#0a0a0c" stroke-width="1"/>'
    # arrow card
    s += panel(544, 24, 200, 150)
    s += f'<circle cx="644" cy="82" r="38" fill="{G}" opacity=".1"/><path d="M644 50 l24 56 -24 -14 -24 14z" fill="url(#arr)"/>'
    s += T(644, 152, "120 yd", 24, GH, 600, "middle")
    # key card
    s += panel(544, 190, 200, 218)
    s += T(560, 216, "ICON KEY", 13, G, 600, ls=2.4)
    for i, (c, l) in enumerate([(SLAY, "Kill"), (LOOT, "Loot"), (OBJ, "Use"), (EVT, "Explore"), (None, "Turn in")]):
        y = 244 + i * 35
        s += (turnin(570, y, 8) if c is None else dot(570, y, c, 7)) + T(594, y + 6, l, 17, IV, 500)
    return s

def sc_bags():
    s = world() + panel(24, 24, 330, 250)
    s += T(42, 52, "VENDOR", 13, G, 600, ls=2.4) + f'<path d="M44 66H334" stroke="{G}" stroke-opacity=".3"/>'
    for i in range(4):
        y = 82 + i * 46
        s += f'<rect x="44" y="{y}" width="34" height="34" rx="4" fill="#14120e" stroke="{G}" stroke-opacity=".5"/><rect x="51" y="{y+7}" width="20" height="20" rx="3" fill="#8f8878" opacity=".55"/>'
        s += f'<rect x="92" y="{y+8}" width="{[150,120,170,104][i]}" height="5" rx="2.5" fill="#8f8878" opacity=".7"/><rect x="92" y="{y+21}" width="60" height="4" rx="2" fill="{G}" opacity=".45"/>'
        s += T(334, y + 23, "SOLD", 12, G, 600, "end", ls=1.6)
    s += panel(24, 292, 330, 116)
    for i, (a, b) in enumerate([("Junk sold", "+1g 24s"), ("Gear repaired", "−48s")]):
        y = 334 + i * 44
        s += f'<path d="M50 {y-6} l7 7 -7 7 -7 -7z" fill="{GH}"/>' + T(70, y + 7, a, 19, IV, 500) + T(334, y + 7, b, 19, GH, 600, "end")
    # bag
    s += panel(380, 24, 364, 384)
    for i in range(5):
        x = 396 + i * 44
        s += f'<rect x="{x}" y="38" width="38" height="38" rx="19" fill="#14120e" stroke="{G}" stroke-opacity=".6"/><path d="M{x+12} {x*0+52} h14 l2 12 h-18z" fill="{G}" opacity=".5"/>'
    s += f'<rect x="622" y="36" width="108" height="42" rx="8" fill="url(#btn)" stroke="#fff6d2"/>' + T(676, 64, "SORT", 18, "#1a1408", 700, "middle", ls=2.5)
    cols = [("#4a8fe0", 2), ("#4fc46a", 7), ("#d9d2c0", 17), (None, 22)]
    seq = [c for c, n in cols for _ in range(n)]
    for r in range(6):
        for c in range(8):
            x, y, k = 395 + c * 42.6, 92 + r * 43.5, seq[r * 8 + c]
            s += f'<rect x="{x:.1f}" y="{y:.1f}" width="37" height="37" rx="4" fill="#14120e" stroke="{k or G}" stroke-opacity="{.75 if k else .28}"/>'
            if k: s += f'<rect x="{x+7:.1f}" y="{y+7:.1f}" width="23" height="23" rx="3" fill="{k}" opacity=".5"/>'
    s += T(730, 392, "12g 40s 15c", 16, GH, 600, "end")
    return s

def pe_button(x, y, r):
    return (f'<circle cx="{x}" cy="{y}" r="{r*1.5}" fill="{G}" opacity=".1"/><circle cx="{x}" cy="{y}" r="{r}" fill="#0f0e0c" stroke="url(#rim)" stroke-width="{r*.2:.1f}"/>'
            + T(x, y + r * .3, "PE", r * .85, GH, 700, "middle", DISP))

def chip(x, y, w, h, label, on=False, size=18):
    f = 'fill="url(#btn)" stroke="#fff6d2"' if on else f'fill="#17140f" stroke="{G}" stroke-opacity=".6"'
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="7" {f}/>' + T(x + w / 2, y + h / 2 + size * .36, label, size, "#1a1408" if on else IV, 600, "middle")

def sc_quick():
    s = world() + pe_button(66, 330, 34)
    s += f'<path d="M108 314 L150 290" stroke="{G}" stroke-opacity=".5" stroke-dasharray="4 5"/>'
    s += panel(150, 24, 568, 384)
    s += T(172, 56, "TALK IN", 13, G, 600, ls=2.4)
    for i, l in enumerate(["Say", "Party", "Guild", "General", "Trade", "Raid"]):
        s += chip(172 + (i % 3) * 178, 68 + (i // 3) * 56, 166, 46, l, i == 1)
    s += T(172, 206, "QUICK MESSAGES: TO PARTY", 13, G, 600, ls=2.4)
    for i, l in enumerate(["Hello", "Bye", "Handheld"]):
        s += chip(172 + i * 178, 218, 166, 44, l)
    s += T(172, 298, "WHISPERS", 13, G, 600, ls=2.4)
    for i, l in enumerate(["Tavi", "Morrow", "Bexley"]):
        s += chip(172 + i * 148, 310, 136, 44, l)
    s += f'<circle cx="302" cy="313" r="9" fill="{SLAY}" stroke="#0a0a0c" stroke-width="1.5"/>' + T(302, 318, "2", 12, "#1a0806", 700, "middle")
    s += f'<rect x="626" y="296" width="72" height="72" rx="8" fill="#17140f" stroke="url(#rim)" stroke-width="2"/>'
    s += f'<path d="M648 346 v-18 a14 14 0 0 1 28 0 v18" fill="none" stroke="{GH}" stroke-width="6" stroke-linecap="round"/>'
    s += T(662, 388, "MOUNT", 12, G, 600, "middle", ls=2)
    return s

def sc_layout():
    b = open(os.path.join(R, "..", "gold2", "banner.html")).read()
    defs = re.search(r'(<defs>.*?</defs>)', b[b.find('<svg class="dev"'):], re.S).group(1)
    g = re.search(r'<g clip-path="url\(#dClip\)">(.*?)</g>', b, re.S).group(1)
    return (defs + '<rect width="768" height="432" fill="#08080a"/>'
            '<g transform="translate(9.3,0) scale(2.204) translate(-110,-32)"><rect x="110" y="32" width="340" height="196" fill="url(#dScr)"/>' + g + '</g>')

def switch(x, y, on, w=78, h=34):
    if on:
        return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{h/2}" fill="url(#btn)" stroke="#fff6d2"/>' + T(x + w / 2, y + h / 2 + 6, "On", 16, "#1a1408", 700, "middle")
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{h/2}" fill="#17140f" stroke="{G}" stroke-opacity=".5"/>' + T(x + w / 2, y + h / 2 + 6, "Off", 16, "#b8a67a", 600, "middle")

def sc_settings():
    s = world() + '<rect width="768" height="432" fill="#000" opacity=".35"/>' + panel(36, 20, 696, 392, 8, .8)
    s += T(58, 52, "POCKET ESSENTIALS", 17, GH, 600, fam=DISP, ls=3) + f'<path d="M56 64H712" stroke="{G}" stroke-opacity=".3"/>'
    tabs = ["Quests", "Bags", "Vendors", "Chat", "Quick Menu", "Screen layout", "Combat", "Game fixes", "General", "Help"]
    on = {0, 1, 2, 4, 5}
    for i, t in enumerate(tabs):
        y = 76 + i * 32.6
        sel = i == 0
        s += f'<rect x="56" y="{y:.1f}" width="176" height="28" rx="5" fill="{"#2a2212" if sel else "#14120e"}" stroke="{G}" stroke-opacity="{1 if sel else .3}" stroke-width="{1.5 if sel else 1}"/>'
        if i < 8: s += f'<circle cx="72" cy="{y+14:.1f}" r="4.5" fill="{GREEN if i in on else "#3a352b"}"/>'
        s += T(86, y + 19.5, t, 15, GH if sel else IV, 600 if sel else 500)
    for i, (t, d) in enumerate([("Quest icons", "Icons on the map and minimap for your objectives."), ("Quest arrow", "Points to your next objective, with the distance.")]):
        y = 76 + i * 104
        s += f'<rect x="248" y="{y}" width="464" height="92" rx="6" fill="#14120e" stroke="{G}" stroke-opacity=".4"/>'
        s += T(266, y + 36, t, 20, GH, 600) + T(266, y + 64, d, 13.5, "#ddd6c5", 500) + switch(618, y + 14, True)
    y = 284
    s += f'<rect x="248" y="{y}" width="464" height="112" rx="6" fill="#14120e" stroke="{G}" stroke-opacity=".4"/>' + T(266, y + 26, "SMALL TWEAKS", 12, G, 600, ls=2.2)
    for i, (t, o) in enumerate([("Quest XP preview", True), ("Quest marks", False)]):
        yy = y + 38 + i * 36
        s += T(266, yy + 21, t, 16, IV, 500) + switch(634, yy, o, 62, 28)
    return s

FEATURES = [
 ("quests", "I", "Quests", ["Know where", "every quest", "leads."],
  ["Quest icons on the map and minimap", "An arrow to your next objective", "One colour for each kind of objective"], sc_quests),
 ("bags-vendors", "II", "Bags and vendors", ["Bags sorted.", "Junk sold.", "Gear fixed."],
  ["One big bag, in three sizes", "Sort with one tap or a stick click", "Junk sold and gear repaired at any vendor"], sc_bags),
 ("quick-menu", "III", "Quick Menu", ["Say it", "in one tap."],
  ["Pick who to talk to, one big button each", "Reply to the last people who whispered you", "Send a quick message without typing"], sc_quick),
 ("screen-layout", "IV", "Screen layout", ["Your screen,", "cleared for", "the fight."],
  ["The map in the middle, spells on either side", "Slim health bars for you and your target", "Hold a trigger to swap that side’s spells"], sc_layout),
 ("settings", "V", "Settings", ["Switch on", "only what", "you want."],
  ["A short setup guide the first time you log in", "A green dot shows what is on", "Works by touch or by controller"], sc_settings),
]

def feature(key, num, chap, head, caps, scene):
    corners = ''.join(f'<div class="c" style="{a}:-17px;{b}:-17px;border-{c}:0;border-{d}:0"></div>' for a, b, c, d in
                      [("left", "top", "right", "bottom"), ("right", "top", "left", "bottom"), ("left", "bottom", "right", "top"), ("right", "bottom", "left", "top")])
    return f"""<!DOCTYPE html><html><head><meta charset="utf-8"><title>{chap}</title><style>{STYLE}{EXTRA}</style></head><body><div class="bg"></div>
<div class="left"><div class="chap"><div class="num disp">{num}</div><span>{chap}</span></div>
<h1 class="disp">{''.join(f'<span>{h}</span>' for h in head)}</h1>
<div class="rule"><b></b><i></i></div>
<ul>{''.join(f'<li>{c}</li>' for c in caps)}</ul>
<div class="brand">{COIN}<span class="disp">Pocket Essentials</span></div></div>
<div class="slot"><svg width="768" height="432" viewBox="0 0 768 432">{DEFS}{scene()}</svg>{corners}</div>
<div class="ill">Illustration &middot; a real screenshot goes here</div>
</body></html>"""

ICONS = {
 "Quests": '<path d="M22 4 a13 13 0 0 1 13 13 c0 10 -13 23 -13 23 s-13 -13 -13 -23 a13 13 0 0 1 13 -13z"/><circle cx="22" cy="17" r="4.5"/>',
 "Bags": '<path d="M10 16 h24 l3 22 h-30z"/><path d="M16 16 v-4 a6 6 0 0 1 12 0 v4"/>',
 "Vendors": '<ellipse cx="22" cy="12" rx="13" ry="5"/><path d="M9 12 v9 c0 3 6 5 13 5 s13 -2 13 -5 v-9"/><path d="M9 21 v9 c0 3 6 5 13 5 s13 -2 13 -5 v-9"/>',
 "Chat": '<path d="M6 8 h32 v20 h-18 l-8 8 v-8 h-6z"/><path d="M13 15 h18 M13 21 h11"/>',
 "Quick Menu": '<circle cx="22" cy="22" r="16"/><circle cx="22" cy="22" r="9"/><path d="M22 2 v4 M22 38 v4 M2 22 h4 M38 22 h4"/>',
 "Screen layout": '<rect x="2" y="9" width="40" height="26" rx="13"/><rect x="12" y="14" width="20" height="16" rx="2"/><circle cx="7.5" cy="22" r="1.6"/><circle cx="36.500" cy="22" r="1.6"/>',
 "Combat": '<rect x="4" y="9" width="36" height="9" rx="3"/><path d="M7 13.5 h22"/><rect x="4" y="26" width="36" height="9" rx="3"/><path d="M7 30.5 h12"/>',
 "Game fixes": '<path d="M22 4 l4 14 14 4 -14 4 -4 14 -4 -14 -14 -4 14 -4z"/>',
}
TILES = [("Quests", "Map icons and an arrow to every objective"), ("Bags", "One big bag, sorted with one tap"),
         ("Vendors", "Junk sold and gear repaired for you"), ("Chat", "Chat text at a size you can read"),
         ("Quick Menu", "Talk, whisper and mount from one button"), ("Screen layout", "The map and your spells, out of the way"),
         ("Combat", "Slim health bars for you and your target"), ("Game fixes", "Readable menus, and errors kept out of fights")]

def overview():
    css = """
.hd{position:absolute;left:56px;top:40px;display:flex;align-items:center;gap:22px}
.hd h1{margin:0;font-size:56px}
.hd h1 span{display:inline}
.sub{position:absolute;left:56px;top:122px;font-size:24px;font-weight:500;color:#e6dfce}
.grid{position:absolute;left:56px;top:182px;width:1168px;display:grid;grid-template-columns:repeat(4,1fr);gap:16px}
.tile{height:233px;padding:22px 22px 0;background:linear-gradient(180deg,rgba(34,28,18,.9),rgba(14,13,11,.9));border-radius:10px;box-shadow:0 0 0 1px rgba(230,204,128,.22),0 18px 40px -18px rgba(236,180,90,.3)}
.tile svg{display:block;fill:none;stroke:#f0d993;stroke-width:2.2;stroke-linejoin:round;stroke-linecap:round}
.tile h2{margin-top:14px;font-weight:400;font-size:24px;letter-spacing:.12em;text-transform:uppercase;color:#f6e7b4;white-space:nowrap}
.tile p{margin-top:8px;font-size:24px;line-height:1.25;font-weight:500;color:#e6dfce}
"""
    tiles = ''.join(f'<div class="tile"><svg width="44" height="44" viewBox="0 0 44 44">{ICONS[t]}</svg><h2 class="disp">{t}</h2><p>{p}</p></div>' for t, p in TILES)
    coin = COIN.replace('width="44" height="44"', 'width="64" height="64"')
    return f"""<!DOCTYPE html><html><head><meta charset="utf-8"><title>Overview</title><style>{STYLE}{css}</style></head><body><div class="bg" style="background:radial-gradient(ellipse at 50% 50%,rgba(0,0,0,0) 45%,rgba(0,0,0,.5) 100%),radial-gradient(ellipse 900px 520px at 640px 420px,rgba(236,186,96,.13) 0%,rgba(9,9,11,0) 100%),#09090b"></div>
<div class="hd">{coin}<h1 class="disp"><span>Everything, in one addon.</span></h1></div>
<p class="sub">Use what you want. Every feature has its own switch, and everything starts off.</p>
<div class="grid">{tiles}</div>
</body></html>"""

open(os.path.join(R, "0-overview.html"), "w").write(overview())
for i, f in enumerate(FEATURES, 1):
    open(os.path.join(R, f"{i}-{f[0]}.html"), "w").write(feature(*f))
print("ok")
