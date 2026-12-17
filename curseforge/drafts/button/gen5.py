import os
R = os.path.dirname(os.path.abspath(__file__))
D = "Optima,Candara,'Gill Sans',sans-serif"
PAL = {
 "gold":     dict(ring=["#fff6d2", "#e6cc80", "#a87a2c", "#e3c471", "#8a6524"], text=["#fffbe6", "#f0d68c", "#c79a45"], needle="#f6e7b4", fill=["#1f1b14", "#070707"], glow="#ecba60"),
 "horde":    dict(ring=["#ffd9cf", "#f0513f", "#8f1a10", "#e8493a", "#6e120b"], text=["#fff3ee", "#ffb9a8", "#e8604d"], needle="#ffd0c4", fill=["#24100d", "#080505"], glow="#e8402e"),
 "alliance": dict(ring=["#e6f1ff", "#74aefc", "#23529c", "#6ba6f5", "#1b3f7a"], text=["#f4f9ff", "#b9d6ff", "#6ea4ee"], needle="#d2e5ff", fill=["#0e1626", "#04060a"], glow="#4f93f5"),
}
n = [0]
def btn(theme, size, badge=False, pressed=False, k=.55):
    n[0] += 1; u = f"g{n[0]}"; p = PAL[theme]; r = p["ring"]; t = p["text"]
    gk = k * (2.2 if pressed else 1)
    defs = (f'<defs><linearGradient id="{u}r" x1=".15" y1="0" x2=".85" y2="1"><stop offset="0" stop-color="{r[0]}"/><stop offset=".3" stop-color="{r[1]}"/><stop offset=".6" stop-color="{r[2]}"/><stop offset=".85" stop-color="{r[3]}"/><stop offset="1" stop-color="{r[4]}"/></linearGradient>'
            f'<linearGradient id="{u}t" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{t[0]}"/><stop offset=".5" stop-color="{t[1]}"/><stop offset="1" stop-color="{t[2]}"/></linearGradient>'
            f'<radialGradient id="{u}f" cx=".5" cy=".3" r=".8"><stop offset="0" stop-color="{p["fill"][0]}"/><stop offset="1" stop-color="{p["fill"][1]}"/></radialGradient>'
            f'<radialGradient id="{u}g" cx=".5" cy="1" r="{.95 if pressed else .7}"><stop offset="0" stop-color="{p["glow"]}" stop-opacity="{.38*gk:.3f}"/><stop offset="1" stop-color="{p["glow"]}" stop-opacity="0"/></radialGradient>'
            f'<linearGradient id="{u}s" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="{.2*k:.3f}"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient></defs>')
    a = f'x="50.500" y="65" text-anchor="middle" font-family="{D}" font-weight="700" font-size="44" letter-spacing="1.5"'
    star = lambda x, y, an: f'<path transform="rotate({an} {x} {y})" d="M{x} {y-9} L{x+3.200} {y} L{x} {y+5} L{x-3.200} {y}z" fill="{p["needle"]}" stroke="#0a0a0c" stroke-width=".8"/>'
    b = (f'<circle cx="50" cy="50" r="47" fill="url(#{u}f)" fill-opacity=".86"/><circle cx="50" cy="50" r="47" fill="none" stroke="#000" stroke-opacity=".6" stroke-width="5"/>'
         f'<circle cx="50" cy="50" r="47" fill="none" stroke="url(#{u}r)" stroke-width="{3.4 if pressed else 2.6}"/><circle cx="50" cy="50" r="45" fill="url(#{u}g)"/>'
         f'<path d="M9 44 A42 42 0 0 1 91 44 Q50 30 9 44z" fill="url(#{u}s)"/>'
         f'<text {a} fill="none" stroke="#000" stroke-opacity=".75" stroke-width="3.5" stroke-linejoin="round">PE</text><text {a} fill="url(#{u}t)">PE</text>'
         + star(50, 3, 0) + star(97, 50, 90) + star(50, 97, 180) + star(3, 50, 270))
    if badge:
        b += '<circle cx="82" cy="18" r="15" fill="#e5483f" stroke="#fff" stroke-width="2"/><text x="82" y="24.500" text-anchor="middle" font-family="Avenir Next,Helvetica,sans-serif" font-weight="700" font-size="19" fill="#fff">2</text>'
    return f'<svg width="{size}" height="{size}" viewBox="-10 -10 120 120" style="overflow:visible">{defs}{b}</svg>'

if __name__ == "__main__":
    cols = ""
    for k, t in [("gold", "Gold"), ("horde", "Horde"), ("alliance", "Alliance")]:
        cols += f'''<div class="col"><div class="big">{btn(k, 150)}<div class="pr">{btn(k, 104, pressed=True)}<span>Pressed</span></div></div><h2 class="disp">{t}</h2>
<div class="strips"><div class="st dk">{btn(k, 80, True)}</div><div class="st lt">{btn(k, 80)}</div></div>
<div class="strips"><div class="st dk2">{btn(k, 62)}</div><div class="st gr">{btn(k, 62)}</div></div></div>'''
    cols += f'<div class="col logo"><div class="lg">{btn("gold", 330)}</div><h2 class="disp">The logo</h2><p>The same mark at store size, 400 by 400, replacing the struck coin.</p></div>'
    html = f'''<!DOCTYPE html><html><head><meta charset="utf-8"><style>*{{margin:0;padding:0;box-sizing:border-box}}
body{{width:1400px;height:640px;background:#09090b;color:#e6dfce;font-family:"Avenir Next","Helvetica Neue",sans-serif;-webkit-font-smoothing:antialiased;position:relative;overflow:hidden}}
.disp{{font-family:{D}}}
h1{{position:absolute;left:36px;top:26px;font-weight:400;font-size:38px;color:#f6e7b4;letter-spacing:.02em}}
.sub{{position:absolute;left:36px;top:78px;font-size:18px;color:#c9c2b0}}
.grid{{position:absolute;left:36px;top:122px;width:1328px;display:grid;grid-template-columns:1fr 1fr 1fr 1.35fr;gap:12px}}
.col{{background:#100f0d;border-radius:10px;box-shadow:0 0 0 1px rgba(230,204,128,.18);padding:18px 16px 16px;height:490px}}
.big{{height:170px;display:flex;align-items:center;justify-content:center;gap:26px}}
.pr{{display:flex;flex-direction:column;align-items:center;gap:2px;font-size:14px;color:#b8b1a0;letter-spacing:.08em;text-transform:uppercase}}
h2{{margin-top:8px;font-weight:400;font-size:22px;letter-spacing:.08em;text-transform:uppercase;color:#f6e7b4}}
p{{margin-top:8px;font-size:17px;line-height:1.3;color:#ddd6c5}}
.strips{{display:flex;gap:8px;margin-top:12px}}
.st{{flex:1;height:104px;border-radius:6px;display:flex;align-items:center;justify-content:center}}
.dk{{background:linear-gradient(160deg,#2a3324,#14190f)}}.lt{{background:linear-gradient(160deg,#e9edf0,#b9c3c9)}}
.dk2{{background:linear-gradient(160deg,#3a2a1c,#20140c)}}.gr{{background:linear-gradient(160deg,#8fa35e,#5d7a3c)}}
.logo{{background:radial-gradient(ellipse 300px 260px at 50% 38%,rgba(236,186,96,.13),rgba(9,9,11,0)),#09090b}}
.lg{{height:350px;display:flex;align-items:center;justify-content:center}}
</style></head><body><h1 class="disp">The chosen button, in the three colours</h1>
<p class="sub">Top: enlarged, with the pressed look beside it. Below: real size at 720p (Large, then Small). Right: the same mark as the store logo.</p>
<div class="grid">{cols}</div></body></html>'''
    open(os.path.join(R, "button5.html"), "w").write(html)
