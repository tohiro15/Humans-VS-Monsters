-- Approved F4 profile prototype; only local asset placeholders and modal bridge.
return [=[
<!doctype html>
<html lang="ru">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; font-src data: asset:; img-src data: asset:; connect-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none';">
<title>HVM — Профиль игрока (F4)</title>
<style>
@font-face{font-family:Russo HVM;src:url("__HVM_RUSSO_FONT__") format('truetype');font-style:normal;font-weight:400;font-display:swap}
@font-face{font-family:PT HVM;src:url("__HVM_PT_FONT__") format('truetype');font-style:normal;font-weight:400;font-display:swap}
:root{color-scheme:dark;--bg:#111c29;--surface:#273546;--raised:#314356;--line:#6c849b;--text:#ebf1f5;--muted:#b4c3cf;--blue:#8ebcd6;--coral:#ff9c7f;--sub:#90a5b8;--edge:rgba(108,132,155,.34);--soft:rgba(108,132,155,.12)}
*{box-sizing:border-box;-webkit-user-select:none;user-select:none}html{min-height:100%;overflow-y:auto}html,body,*{scrollbar-width:none}html::-webkit-scrollbar,body::-webkit-scrollbar,*::-webkit-scrollbar{display:none;width:0;height:0}body{margin:0;min-height:100vh;background:radial-gradient(ellipse at 48% -15%,#2a4157,transparent 58%),radial-gradient(ellipse at 100% 100%,#1d303d,transparent 52%),#101a27;font-family:"PT HVM","PT Sans","Segoe UI",Arial,sans-serif;color:var(--text);font-size:16px;line-height:1.35}
body:before{content:"";position:fixed;inset:0;pointer-events:none;background:linear-gradient(90deg,transparent 98%,#9fb5cd06 98%),linear-gradient(transparent 98%,#9fb5cd04 98%);background-size:64px 64px;-webkit-mask-image:linear-gradient(#000,transparent 95%);mask-image:linear-gradient(#000,transparent 95%)}
button{font:inherit;color:inherit;cursor:pointer}button:focus{outline:none}button:focus-visible{outline:2px solid white;outline-offset:4px}button:hover{border-color:var(--blue)}.hidden,[hidden]{display:none!important}.page{position:relative;max-width:1450px;margin:auto;padding:28px 32px 32px;animation:open .34s cubic-bezier(.2,.8,.2,1) both}.shell{position:relative}
header{display:grid;grid-template-columns:1fr auto 1fr;align-items:center;gap:20px;margin:0 0 23px}.brand{font-family:"Russo HVM","Russo One",sans-serif;font-size:15px;letter-spacing:.25px;white-space:nowrap;display:flex;align-items:center;justify-content:center;gap:6px}.brand b{font-weight:400;color:#8ebcd6}.brand i{font-style:normal;color:var(--text);font-size:12px}.brand span{color:var(--coral)}.header-left,.header-right{display:flex;align-items:center;gap:9px}.header-right{justify-content:flex-end}.key{font-family:"Russo HVM",sans-serif;font-size:12px;border:1px solid #6c849b88;border-radius:4px;padding:4px 8px;line-height:1.2;color:var(--text);background:#25384b}.header-label{font-size:12px;color:var(--muted);letter-spacing:1px}.btn-outline{background:#1b2b3c;border:1px solid var(--edge);border-radius:5px;padding:8px 11px;font-size:12px;display:inline-flex;align-items:center;gap:7px;transition:background .18s,border .18s}.btn-outline:hover{background:#314356}.btn-outline svg{width:17px;height:17px;flex:none}.eyebrow{color:var(--sub);font-size:11px;letter-spacing:2px;font-weight:700;text-transform:uppercase}.heading-row{display:flex;align-items:flex-end;justify-content:space-between;margin-bottom:16px;gap:16px}.heading-row h1{font-family:"Russo HVM","Russo One",sans-serif;font-weight:400;font-size:32px;font-size:clamp(28px,2.1vw,38px);letter-spacing:1px;margin:3px 0 0}.demo{display:flex;align-items:center;gap:8px;color:#c5d3dd;font-size:12px;background:#1a2939;border:1px solid var(--edge);padding:7px 11px;border-radius:4px}.demo:before{content:"";height:7px;width:7px;background:var(--coral);border-radius:50%;box-shadow:0 0 8px #ff9c7f55}.panel{position:relative;background:linear-gradient(140deg,#273546f7,#1f2b3af7);border:1px solid var(--edge);border-radius:7px;overflow:hidden}.panel:after{content:"";position:absolute;inset:0;pointer-events:none;border-top:1px solid #9db6c712;border-radius:inherit}.hero{display:grid;grid-template-columns:1.2fr .8fr;gap:12px;margin-bottom:18px}.identity{display:grid;grid-template-columns:84px 1fr;gap:18px;padding:20px;align-items:center;min-height:146px}.avatar{display:grid;place-items:center;width:84px;height:84px;background:radial-gradient(circle,#3c536c,#253649);border:1px solid #8ebcd680;border-radius:5px;position:relative}.avatar svg{width:50px;height:50px;color:#a6c8dd;opacity:.82}.avatar:after{content:"";position:absolute;width:18px;height:5px;bottom:-1px;left:-1px;background:var(--blue)}.identity .profile-name{font-family:"Russo HVM",sans-serif;font-size:26px;font-size:clamp(20px,1.8vw,31px);letter-spacing:.5px;line-height:1.15;overflow-wrap:anywhere;margin:3px 0 10px}.profile-tags{display:flex;align-items:center;gap:7px;flex-wrap:wrap}.tag{border:1px solid var(--edge);border-radius:4px;padding:3px 9px;background:#1c2b3b;font-size:12px;white-space:nowrap}.tag.blue{color:var(--blue);border-color:#8ebcd65c}.tag-value{color:var(--text);font-weight:bold}.identity-data{display:flex;gap:14px;flex-wrap:wrap;align-items:center;margin-top:12px;color:var(--muted);font-size:13px}.identity-data b{color:var(--text);font-weight:600}.identity-data .data-pipe{width:1px;height:14px;background:var(--edge)}.chance{display:grid;grid-template-columns:1fr 126px;align-items:center;padding:17px 19px;gap:14px;min-height:146px;border-color:#ff9c7f52;background:radial-gradient(ellipse at 100% 45%,#654c4655,transparent 61%),linear-gradient(115deg,#273546,#26303e)}
.chance .eyebrow{color:var(--coral);letter-spacing:1.5px}.chance h2{font-family:"Russo HVM",sans-serif;font-size:21px;font-weight:400;margin:6px 0 5px}.chance p{font-size:12px;max-width:270px;color:var(--muted);line-height:1.45;margin:0}.chance-ring{width:124px;height:124px;position:relative;display:grid;place-items:center;justify-self:end}.chance-ring svg{width:100%;height:100%;transform:rotate(-90deg)}.chance-ring .track{fill:none;stroke:#8da0af2f;stroke-width:6}.chance-ring .arc{fill:none;stroke:var(--coral);stroke-width:6;stroke-linecap:round;stroke-dasharray:0 100;transition:stroke-dasharray 1.15s cubic-bezier(.2,.8,.2,1)}.chance-ring.loaded .arc{stroke-dasharray:0 100}.ring-value{position:absolute;text-align:center}.ring-value strong{font-family:"Russo HVM",sans-serif;font-weight:400;color:var(--coral);font-size:30px;line-height:1}.ring-value small{display:block;color:var(--muted);font-size:10px;margin-top:5px;letter-spacing:1px}.tabbar{display:flex;align-items:center;gap:7px;border-bottom:1px solid var(--edge);margin-bottom:13px}.tabs{display:flex;gap:4px;flex:1}.tab{position:relative;min-width:145px;background:transparent;border:0;border-bottom:3px solid transparent;padding:11px 18px;font-size:15px;font-weight:700;color:var(--muted);display:flex;gap:9px;justify-content:center;align-items:center;transition:color .2s,background .2s,border .2s}.tab svg{width:19px;height:19px}.tab:hover{color:var(--text);background:var(--soft)}.tab[aria-selected=true]{color:var(--text);border-color:var(--text);background:linear-gradient(0deg,#9eb5cc15,transparent)}.tab[data-tab=human][aria-selected=true]{border-color:var(--blue);color:var(--blue)}.tab[data-tab=monster][aria-selected=true]{border-color:var(--coral);color:var(--coral)}
.contents{min-height:340px}.view{animation:none}.overview-top{display:grid;grid-template-columns:1fr 1fr 1.27fr;gap:12px;margin-bottom:12px}.stat-panel{padding:15px 17px 17px}.panel-label{font-size:11px;letter-spacing:1.5px;color:var(--muted);text-transform:uppercase;display:flex;align-items:center;gap:7px}.panel-label svg{width:18px;height:18px;color:var(--blue)}.big-num{font-family:"Russo HVM",sans-serif;font-size:29px;font-weight:400;line-height:1.1;margin:7px 0 10px;display:flex;gap:9px;align-items:baseline;color:var(--text)}.big-num small{font-family:"PT HVM","Segoe UI",sans-serif;font-size:12px;font-weight:400;color:var(--muted)}.trackbar{display:flex;height:5px;background:#8299ae22;border-radius:2px;overflow:hidden;gap:2px}.trackbar span{height:100%;display:block;border-radius:1px;transform-origin:left}.trackbar .won{background:var(--blue)}.trackbar .lost{background:#ff9c7fa8}.trackbar .draw{background:#9eafbf77}.legend{display:flex;justify-content:space-between;align-items:center;gap:6px;font-size:12px;color:var(--muted);margin:7px 0 0;flex-wrap:wrap}.legend strong{font-weight:700;color:var(--text)}.dot{display:inline-block;width:6px;height:6px;border-radius:50%;margin-right:5px;vertical-align:1px}.dot.won{background:var(--blue)}.dot.lost{background:var(--coral)}.dot.draw{background:#9eafbf}.metric-split{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin-top:13px}.metric-split > div:last-child{padding-left:12px;border-left:1px solid var(--edge)}.metric-split b{display:block;font-family:"Russo HVM",sans-serif;font-size:23px;font-weight:400;color:var(--text);white-space:nowrap}.metric-split span{font-size:12px;color:var(--muted)}
.kpis{display:grid;grid-template-columns:repeat(4,1fr);gap:10px;margin-bottom:12px}.kpi{padding:13px 15px;border-radius:6px;background:#1e2d3e;border:1px solid var(--edge);display:flex;align-items:center;gap:12px;min-width:0}.kpi svg{width:23px;height:23px;color:var(--blue);flex:none}.kpi strong{font-family:"Russo HVM",sans-serif;font-weight:400;display:block;font-size:22px;line-height:1.15;white-space:nowrap}.kpi span{display:block;font-size:12px;color:var(--muted);margin-top:3px}.roles{display:grid;grid-template-columns:1fr 1fr;gap:12px}.role-panel{--accent:var(--blue);padding:16px 18px 15px;border-left:3px solid var(--accent)}.role-panel.monster{--accent:var(--coral)}.role-header{display:flex;justify-content:space-between;align-items:center;gap:10px;padding-bottom:12px;border-bottom:1px solid var(--edge)}.role-name{display:flex;gap:10px;align-items:center;min-width:0}.role-symbol{width:34px;height:34px;flex:0 0 34px;border-radius:5px;background:#152230;border:1px solid var(--accent);display:grid;place-items:center;color:var(--accent)}.role-symbol svg{width:22px;height:22px;display:block;flex:none;overflow:visible}.role-name h2{font-family:"Russo HVM",sans-serif;font-size:19px;color:var(--accent);margin:0;font-weight:400}.role-name small{display:block;font-size:11px;line-height:1.3;color:var(--muted)}.role-more{border:none;background:none;color:var(--accent);font-size:12px;font-weight:700;padding:8px 0 8px 8px}.role-more:hover{text-decoration:underline}.role-more:focus-visible{outline-offset:2px}.role-metrics{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;padding-top:12px}.role-metric{min-width:0}.role-metric b{font-family:"Russo HVM",sans-serif;font-weight:400;font-size:20px;white-space:nowrap}.role-metric span{display:block;color:var(--muted);font-size:12px;margin-top:3px}.role-metric:nth-child(n+4){border-top:1px solid var(--edge);padding-top:10px}.detail-top{display:grid;grid-template-columns:1.25fr 1fr 1fr;gap:12px;margin-bottom:12px}.detail-intro{padding:20px;border-left:3px solid var(--accent);background:radial-gradient(ellipse at 80% 10%,var(--glow),transparent 80%),linear-gradient(140deg,#273546,#1f2b3a)}.detail-intro h2{font-family:"Russo HVM",sans-serif;font-weight:400;font-size:29px;margin:4px 0 6px;color:var(--accent)}.detail-intro p{font-size:13px;color:var(--muted);margin:0}.detail-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:12px}.detail-grid .detail-metric{padding:19px;min-height:105px;border-top:2px solid var(--accent)}.detail-metric b{font-family:"Russo HVM",sans-serif;font-size:28px;font-weight:400;display:block;margin:5px 0 2px}.detail-metric span{font-size:13px;color:var(--muted)}.detail-metric small{font-size:11px;color:var(--sub)}.role-view.human{--accent:var(--blue);--glow:#8ebcd620}.role-view.monster{--accent:var(--coral);--glow:#ff9c7f20}.detail-section-title{display:flex;align-items:center;justify-content:space-between;margin:18px 0 8px}.detail-section-title h3{margin:0;font-size:17px}
.closed{min-height:85vh;display:grid;place-items:center;text-align:center}.closed h2{font-family:"Russo HVM",sans-serif;font-size:24px;color:var(--muted);font-weight:400}.closed .btn-outline{font-size:14px;padding:12px 20px}.closed small{display:block;margin-top:16px;color:var(--muted)}.sr-only{position:absolute;clip:rect(0,0,0,0);white-space:nowrap;width:1px;height:1px;overflow:hidden}
@keyframes open{from{opacity:0;transform:translateY(12px)}to{opacity:1;transform:none}}@media(min-width:1700px){.page{max-width:1440px;padding-top:50px}.hero{margin-bottom:19px}.identity,.chance{min-height:155px}.stat-panel{padding:20px}.kpi{padding:17px}.role-panel{padding:19px 22px}.overview-top,.kpis{margin-bottom:15px}.role-metric b{font-size:24px}.detail-grid .detail-metric{min-height:125px}}@media(max-width:1000px){.page{padding:22px 24px}.header-label{display:none}.hero{grid-template-columns:1fr 1fr}.identity{grid-template-columns:62px 1fr;padding:16px;gap:12px}.avatar{width:62px;height:62px}.avatar svg{width:40px;height:40px}.identity-data{gap:7px}.data-pipe{display:none}.chance{grid-template-columns:1fr 90px;padding:14px}.chance-ring{width:90px;height:90px}.ring-value strong{font-size:23px}.chance h2{font-size:18px}.overview-top{grid-template-columns:1fr 1fr}.points-panel{grid-column:span 2}.points-panel .metric-split{margin-top:8px}.kpis{grid-template-columns:repeat(2,1fr)}.role-metrics{grid-template-columns:repeat(2,1fr)}.role-metric:nth-child(3){border-top:1px solid var(--edge);padding-top:10px}.detail-top{grid-template-columns:1fr 1fr}.detail-intro{grid-column:span 2}.detail-grid{grid-template-columns:repeat(2,1fr)}}@media(max-width:680px){.page{padding:16px}.brand{font-size:11px;gap:3px}.header-left{display:none}header{grid-template-columns:1fr auto;gap:6px}.brand{justify-content:flex-start}.btn-outline{font-size:11px;padding:7px}.heading-row{align-items:flex-start;gap:10px;flex-direction:column}.heading-row h1{font-size:25px}.hero,.roles,.overview-top,.detail-top,.detail-grid{grid-template-columns:1fr}.points-panel,.detail-intro{grid-column:auto}.chance{grid-template-columns:1fr 100px}.chance-ring{width:100px;height:100px}.identity{min-height:115px}.chance{min-height:120px}.tabs{width:100%;gap:2px}.tab{min-width:0;flex:1;padding:10px 5px;gap:4px;font-size:13px}.tab svg{width:16px;height:16px}.kpis{gap:7px}.kpi{padding:12px 10px;gap:7px}.kpi svg{width:18px;height:18px}.kpi strong{font-size:19px}.kpi span{font-size:11px}.role-panel{padding:14px 15px}.role-metrics{grid-template-columns:repeat(3,1fr)}.detail-grid{grid-template-columns:repeat(2,1fr)}.detail-grid .detail-metric{padding:13px}.detail-metric b{font-size:21px}}
@media(prefers-reduced-motion:reduce){*,*:after,*:before{animation:none!important;transition:none!important}.chance-ring .arc{stroke-dasharray:0 100}}
.page.hvm-enter{animation:profileOpen .26s ease-out both}@keyframes profileOpen{from{opacity:.82}to{opacity:1}} .hero{grid-template-columns:1.1fr .85fr .65fr}.xp-card{padding:18px 19px;min-height:146px;background:radial-gradient(ellipse at 85% 12%,#456b8050,transparent 70%),linear-gradient(140deg,#253849,#202d3b);border-color:#8ebcd655}.xp-card .eyebrow{color:var(--blue)} .xp-top{display:grid;grid-template-columns:104px minmax(0,1fr);align-items:center;gap:14px;margin:12px 0 10px}.xp-top>div{min-width:0}.level-badge{width:96px;height:96px;border-radius:50%;border:1px solid #8ebcd6a0;background:radial-gradient(circle,#405d7385 0,#223548 65%,#1a2a3a 100%);box-shadow:0 0 20px #8ebcd61b,inset 0 0 0 5px #1e3246,inset 0 0 0 6px #8ebcd64a;position:relative;display:grid;place-content:center;text-align:center}.level-badge:before,.level-badge:after{content:"";position:absolute;left:50%;width:7px;height:7px;background:#a5c7dc;border-radius:1px;transform:translateX(-50%) rotate(45deg)}.level-badge:before{top:-3px}.level-badge:after{bottom:-3px}.level-badge strong{font:400 42px "Russo HVM",sans-serif;line-height:1;color:#f0f7fa;text-shadow:0 0 18px #9dc8df55}.level-ring{position:absolute;inset:0;width:100%;height:100%;transform:rotate(-90deg);pointer-events:none}.level-ring circle{fill:none;stroke-width:3}.level-track{stroke:#8ebcd62a}.level-arc{stroke:#a8defa;stroke-linecap:round;stroke-dasharray:0 100;filter:drop-shadow(0 0 2px #8ebcd6)}.level-badge strong{position:relative;transition:transform .15s ease,text-shadow .18s ease}.level-badge[data-flash=true]{border-color:#fff;box-shadow:0 0 34px #fff9,inset 0 0 20px #e0f6ff77!important}.level-badge[data-flash=true] strong{color:white;transform:scale(1.09);text-shadow:0 0 20px white}.level-badge[data-flash=true] .level-arc{stroke:white;filter:drop-shadow(0 0 5px white)}.page[data-reduced=true] .level-badge,.page[data-reduced=true] .level-badge strong{transition:none!important}.level-badge span{font-size:10px;font-weight:700;color:var(--blue);letter-spacing:1.3px;margin-top:3px}.xp-readout span{display:block;color:var(--muted);font-size:11px;letter-spacing:1px}.xp-readout strong{display:block;color:var(--blue);font:400 27px "Russo HVM",sans-serif;line-height:1.3;overflow-wrap:anywhere}#xpGain{display:block;min-height:14px;color:#b6dfb9;font-size:12px;font-weight:700;letter-spacing:.3px}.xp-progress{margin-top:7px}.xp-progress-label{display:flex;align-items:center;justify-content:space-between;gap:8px;color:var(--muted);font-size:11px;line-height:1.2}.xp-progress-label strong{font-weight:700;color:var(--blue);white-space:nowrap}.xp-progress-track{margin-top:6px;border-radius:4px;height:7px;background:#102234;overflow:hidden;border:1px solid #8ebcd630}.xp-progress-track>div{height:100%;width:0;background:linear-gradient(90deg,#527e98,#b2d9ed);transition:none;border-radius:3px}.page[data-reduced=true] .xp-progress-track>div{transition:none}.xp-card[data-earned=true]{border-color:#a6cedb;transition:border-color .4s}.xp-readout strong,.level-badge{transition:color .25s,box-shadow .3s}.xp-card[data-earned=true] .xp-readout strong{color:#e0f1f8}.xp-card[data-earned=true] .level-badge{box-shadow:0 0 24px #8ebcd655,inset 0 0 0 5px #1e3246,inset 0 0 0 6px #8ebcd68a}@media(max-width:1250px){.xp-top{grid-template-columns:86px minmax(0,1fr);gap:9px}.level-badge{width:80px;height:80px}.level-badge strong{font-size:35px}.xp-readout strong{font-size:23px}}@media(max-width:1100px){.hero{grid-template-columns:1fr 1fr}.identity{grid-column:span 2}}@media(max-width:680px){.hero{grid-template-columns:1fr}.identity{grid-column:auto}.xp-card{min-height:120px}}
.steam-copy{display:inline-flex;align-items:center;gap:4px;max-width:100%;min-width:0;background:none;border:0;padding:0;color:var(--muted);font:inherit;text-align:left;overflow-wrap:anywhere}.steam-copy b{min-width:0}.steam-copy .copy-glyph{display:block;flex:none;width:14px;height:14px;color:var(--muted);transition:color .15s}.steam-copy .copy-check{display:none}.steam-copy:not(:disabled):hover b,.steam-copy:not(:disabled):hover .copy-glyph,.steam-copy:focus-visible .copy-glyph{color:var(--blue)}.steam-copy:not(:disabled):active{transform:translateY(1px)}.steam-copy:disabled{cursor:default}.steam-copy[data-copied=true] .copy-glyph{color:#b6dfb9}.steam-copy[data-copied=true] .copy-outline{display:none}.steam-copy[data-copied=true] .copy-check{display:block}.copy-feedback{position:absolute;width:1px;height:1px;padding:0;overflow:hidden;clip:rect(0,0,0,0);white-space:nowrap} .demo[data-ready="true"]{display:none}.big-num [data-stat]{display:inline} </style>
</head>
<body>
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="0" height="0" style="position:absolute" aria-hidden="true">
<defs>
<symbol id="i-user" viewBox="0 0 24 24"><circle cx="12" cy="7" r="4" fill="none" stroke="currentColor" stroke-width="1.7"/><path d="M4.5 21v-2a7.5 7.5 0 0 1 15 0v2Z" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/></symbol>
<symbol id="i-monster" viewBox="0 0 24 24"><path fill="currentColor" d="M1.7 1.2C2.5 4.8 4.8 6.4 7.6 7.4L5 10.1C2.8 8.1 1.1 5.2 1.7 1.2ZM22.3 1.2C21.5 4.8 19.2 6.4 16.4 7.4l2.6 2.7c2.2-2 3.9-4.9 3.3-8.9ZM8.1 5.7 12 1.8l3.9 3.9Z"/><path fill="currentColor" fill-rule="evenodd" d="M4 9.5 8.4 6.8 12 7.5l3.6-.7L20 9.5l-.8 6.2-3.2 4.1-4 2.8-4-2.8-3.2-4.1L4 9.5Zm2.4 1.3 4.9 1.6-2.5 1.7-2.4-3.3Zm11.2 0-4.9 1.6 2.5 1.7 2.4-3.3ZM9.7 17.2l2.3 1.2 2.3-1.2H9.7Z"/></symbol>
<symbol id="i-grid" viewBox="0 0 24 24"><rect x="3" y="3" width="7" height="7" rx="1" fill="none" stroke="currentColor" stroke-width="1.7"/><rect x="14" y="3" width="7" height="7" rx="1" fill="none" stroke="currentColor" stroke-width="1.7"/><rect x="3" y="14" width="7" height="7" rx="1" fill="none" stroke="currentColor" stroke-width="1.7"/><rect x="14" y="14" width="7" height="7" rx="1" fill="none" stroke="currentColor" stroke-width="1.7"/></symbol>
<symbol id="i-flag" viewBox="0 0 24 24"><path d="M5 22V3h14l-2 5 2 5H5" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/></symbol>
<symbol id="i-round" viewBox="0 0 24 24"><path d="M19.5 9A8 8 0 1 0 20 15M19 3v6h-6" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" stroke-linecap="round"/></symbol>
<symbol id="i-star" viewBox="0 0 24 24"><path d="m12 3 2.6 5.5 6 .8-4.3 4.2 1 6-5.3-2.9L6.7 19l1-5.5-4.3-4.2 6-.8Z" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/></symbol>
<symbol id="i-target" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8" fill="none" stroke="currentColor" stroke-width="1.7"/><circle cx="12" cy="12" r="3" fill="none" stroke="currentColor" stroke-width="1.7"/><path d="M12 1v6m0 10v6M1 12h6m10 0h6" stroke="currentColor" stroke-width="1.7"/></symbol>
<symbol id="i-skull" viewBox="0 0 24 24"><path d="M6 17a8 8 0 1 1 12 0v4h-3v-3h-6v3H6Z" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/><circle cx="9" cy="12" r="1.5" fill="currentColor"/><circle cx="15" cy="12" r="1.5" fill="currentColor"/></symbol>
<symbol id="i-bolt" viewBox="0 0 24 24"><path d="m13 2-9 12h7l-1 8 10-13h-7Z" stroke="currentColor" stroke-width="1.7" fill="none" stroke-linejoin="round"/></symbol>
<symbol id="i-sound" viewBox="0 0 24 24"><path d="M3 9h4l5-4v14l-5-4H3ZM16 8c2 2 2 6 0 8m3-11c4 4 4 10 0 14" stroke="currentColor" stroke-width="1.7" fill="none" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="i-mute" viewBox="0 0 24 24"><path d="M3 9h4l5-4v14l-5-4H3ZM16 9l5 6m0-6-5 6" stroke="currentColor" stroke-width="1.7" fill="none" stroke-linecap="round" stroke-linejoin="round"/></symbol>
</defs></svg>
<div class="page" id="app">
<header>
<div class="header-left"><span class="key">F4</span><span class="header-label">МЕНЮ ИГРОКА</span></div>
<div class="brand"><b>ЛЮДИ</b><i>VS</i><span>МОНСТРЫ</span></div>
<div class="header-right"><button type="button" class="btn-outline" id="close"><span class="key">ESC</span> Закрыть</button></div>
</header>
<main id="shell" class="shell">
<div class="heading-row"><div><div class="eyebrow">Статистика</div><h1>ПРОФИЛЬ ИГРОКА</h1></div><div class="demo" data-stat="loading">ЗАГРУЖАЕМ СТАТИСТИКУ</div></div>
<div class="hero">
<section class="panel identity" aria-label="Данные профиля">
<div id="avatarAnchor" class="avatar" aria-hidden="true"><svg><use href="#i-user" xlink:href="#i-user"/></svg></div>
<div><div class="eyebrow">Твой профиль</div><div class="profile-name" data-stat="nickname">—</div>
<div class="profile-tags"><span class="tag">Ранг: <span class="tag-value" data-stat="rank">—</span></span><span class="tag blue" data-stat="role">—</span></div>
<div class="identity-data"><span>В игре <b data-stat="playSeconds">—</b></span><span class="data-pipe" aria-hidden="true"></span><button class="steam-copy" id="copySteam" type="button" title="Скопировать SteamID" aria-label="Скопировать SteamID" disabled>SteamID <b data-stat="steamID">—</b><svg class="copy-glyph" viewBox="0 0 24 24" aria-hidden="true"><g class="copy-outline" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 5V4a1 1 0 0 0-1-1H5a2 2 0 0 0-2 2v10a1 1 0 0 0 1 1h1"/></g><path class="copy-check" d="m4 12 5 5 11-11" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/></svg></button><span class="copy-feedback" id="copyFeedback" role="status" aria-live="polite"></span></div></div>
</section>
<section class="panel chance" aria-label="Вероятность стать монстром">
<div><div class="eyebrow">Прогноз следующего раунда</div><h2>ШАНС СТАТЬ МОНСТРОМ</h2><p data-stat="chanceNote">Расчёт пока недоступен.</p></div>
<div class="chance-ring" id="chanceRing" aria-hidden="true"><svg viewBox="0 0 120 120"><circle class="track" cx="60" cy="60" r="50"/><circle class="arc" cx="60" cy="60" r="50" pathLength="100"/></svg><div class="ring-value"><strong data-stat="chancePercent">—</strong><small data-stat="chanceState">НЕТ ДАННЫХ</small></div></div>
</section>
<section class="panel xp-card" aria-label="Уровень и опыт"><div class="eyebrow">Твой прогресс</div><div class="xp-top"><div class="level-badge" id="levelBadge"><svg class="level-ring" viewBox="0 0 100 100" aria-hidden="true"><circle class="level-track" cx="50" cy="50" r="46"/><circle id="levelArc" class="level-arc" cx="50" cy="50" r="46" pathLength="100"/></svg><strong data-stat="level">—</strong><span>УРОВЕНЬ</span></div><div class="xp-readout"><span>НАКОПЛЕНО ОПЫТА</span><strong data-stat="xp">—</strong><small id="xpGain" aria-live="polite"></small></div></div><div class="xp-progress"><div class="xp-progress-label"><span data-stat="levelProgressLabel">Прогресс уровня</span><strong data-stat="levelProgress">—</strong></div><div class="xp-progress-track" aria-hidden="true"><div data-bar="levelProgress"></div></div></div></section>
</div>
<nav class="tabbar" aria-label="Разделы статистики">
<div class="tabs" role="tablist">
<button role="tab" class="tab" id="tab-overview" type="button" data-tab="overview" aria-controls="view-overview" aria-selected="true"><svg><use href="#i-grid" xlink:href="#i-grid"/></svg> Общая</button>
<button role="tab" class="tab" id="tab-human" type="button" data-tab="human" aria-controls="view-human" aria-selected="false" tabindex="-1"><svg><use href="#i-user" xlink:href="#i-user"/></svg> Люди</button>
<button role="tab" class="tab" id="tab-monster" type="button" data-tab="monster" aria-controls="view-monster" aria-selected="false" tabindex="-1"><svg><use href="#i-monster" xlink:href="#i-monster"/></svg> Монстры</button>
</div>
</nav>
<div class="contents" id="contents">
<section class="view" id="view-overview" role="tabpanel" aria-labelledby="tab-overview" tabindex="0">
<div class="overview-top">
<div class="panel stat-panel"><div class="panel-label" title="Личный итог матча по большинству естественно завершённых раундов"><svg><use href="#i-flag" xlink:href="#i-flag"/></svg> Матчи</div><div class="big-num"><span data-stat="matches.completed">—</span> <small>завершено</small></div><div class="trackbar"><span class="won" data-bar="matches.won" style="width:0"></span><span class="lost" data-bar="matches.lost" style="width:0"></span><span class="draw" data-bar="matches.draw" style="width:0"></span></div><div class="legend"><span><i class="dot won"></i><strong data-stat="matches.won">—</strong> побед</span><span><i class="dot lost"></i><strong data-stat="matches.lost">—</strong> пораж.</span><span><strong data-stat="matches.winRate">—</strong> побед</span><span><i class="dot draw"></i><strong data-stat="matches.drawn">—</strong> ничьих</span></div></div>
<div class="panel stat-panel"><div class="panel-label"><svg><use href="#i-round" xlink:href="#i-round"/></svg> Раунды</div><div class="big-num"><span data-stat="rounds.completed">—</span> <small>завершено</small></div><div class="trackbar"><span class="won" data-bar="rounds.won" style="width:0"></span><span class="lost" data-bar="rounds.lost" style="width:0"></span><span class="draw" data-bar="rounds.draw" style="width:0"></span></div><div class="legend"><span><i class="dot won"></i><strong data-stat="rounds.won">—</strong> побед</span><span><i class="dot lost"></i><strong data-stat="rounds.lost">—</strong> пораж.</span><span><i class="dot draw"></i><strong data-stat="rounds.drawn">—</strong> ничьих</span></div></div>
<div class="panel stat-panel points-panel"><div class="panel-label"><svg><use href="#i-star" xlink:href="#i-star"/></svg> Вклад в игру</div><div class="metric-split"><div><b data-stat="overall.points">—</b><span>Всего очков</span></div><div><b data-stat="overall.bestPoints">—</b><span>Лучший счёт за раунд</span></div></div></div>
</div>
<div class="kpis">
<div class="kpi"><svg><use href="#i-target" xlink:href="#i-target"/></svg><div><strong data-stat="overall.kills">—</strong><span>Убийства</span></div></div>
<div class="kpi"><svg><use href="#i-skull" xlink:href="#i-skull"/></svg><div><strong data-stat="overall.deaths">—</strong><span>Смерти</span></div></div>
<div class="kpi"><svg><use href="#i-bolt" xlink:href="#i-bolt"/></svg><div><strong data-stat="overall.kd">—</strong><span>Убийства / смерти</span></div></div>
<div class="kpi"><svg><use href="#i-target" xlink:href="#i-target"/></svg><div><strong data-stat="overall.damage">—</strong><span>Нанесено урона</span></div></div>
</div>
<div class="roles">
<section class="panel role-panel human"><div class="role-header"><div class="role-name"><div class="role-symbol"><svg viewBox="0 0 24 24" preserveAspectRatio="xMidYMid meet" aria-hidden="true"><use href="#i-user" xlink:href="#i-user" x="0" y="0" width="24" height="24"/></svg></div><div><h2>ЛЮДИ</h2><small>Выживание и поддержка</small></div></div><button type="button" class="role-more" data-go="human">Подробнее →</button></div><div class="role-metrics">
<div class="role-metric"><b data-stat="human.starts">—</b><span>Раз за людей</span></div><div class="role-metric"><b data-stat="human.kills">—</b><span>Монстров убито</span></div><div class="role-metric"><b data-stat="human.damage">—</b><span>Нанесено урона</span></div><div class="role-metric"><b data-stat="human.propsBuilt">—</b><span>Построек создано</span></div><div class="role-metric"><b data-stat="human.repairs">—</b><span>Ремонт, ед. прочности</span></div><div class="role-metric"><b data-stat="human.revives">—</b><span>Союзников поднято</span></div>
</div></section>
<section class="panel role-panel monster"><div class="role-header"><div class="role-name"><div class="role-symbol"><svg viewBox="0 0 24 24" preserveAspectRatio="xMidYMid meet" aria-hidden="true"><use href="#i-monster" xlink:href="#i-monster" x="0" y="0" width="24" height="24"/></svg></div><div><h2>МОНСТРЫ</h2><small>Охота и разрушение</small></div></div><button type="button" class="role-more" data-go="monster">Подробнее →</button></div><div class="role-metrics">
<div class="role-metric"><b data-stat="monster.starts">—</b><span>Сыграно за монстров</span></div><div class="role-metric"><b data-stat="monster.kills">—</b><span>Людей убито</span></div><div class="role-metric"><b data-stat="monster.damage">—</b><span>Нанесено урона</span></div><div class="role-metric"><b data-stat="monster.propsDestroyed">—</b><span>Построек разрушено</span></div><div class="role-metric"><b data-stat="monster.kpr">—</b><span>Убийств за раунд</span></div><div class="role-metric"><b data-stat="monster.bestPoints">—</b><span>Лучший счёт за раунд</span></div>
</div></section>
</div>
</section>
<section class="view role-view human" id="view-human" role="tabpanel" aria-labelledby="tab-human" tabindex="0" hidden>
<div class="detail-top">
<div class="panel detail-intro"><div class="eyebrow">Твои результаты / Люди</div><h2>ВЫЖИВАНИЕ</h2><p>Отражает вклад за человеческие классы. Каждый раунд учитывается отдельно.</p></div>
<div class="panel stat-panel"><div class="panel-label">Раунды за людей</div><div class="big-num"><span data-stat="human.completed">—</span> <small>завершено из <span data-stat="human.starts">—</span> стартов</small></div><div class="trackbar"><span class="won" data-bar="human.won" style="width:0"></span><span class="lost" data-bar="human.lost" style="width:0"></span><span class="draw" data-bar="human.draw" style="width:0"></span></div><div class="legend"><span><i class="dot won"></i><strong data-stat="human.won">—</strong> побед</span><span><i class="dot lost"></i><strong data-stat="human.lost">—</strong> пораж.</span><span><i class="dot draw"></i><strong data-stat="human.drawn">—</strong> ничьих</span></div></div>
<div class="panel stat-panel"><div class="panel-label">Очки за людей</div><div class="metric-split"><div><b data-stat="human.points">—</b><span>Всего</span></div><div><b data-stat="human.bestPoints">—</b><span>Лучший раунд</span></div></div></div>
</div>
<div class="detail-section-title"><h3>Боевые показатели и поддержка</h3></div>
<div class="detail-grid">
<div class="panel detail-metric"><span>Монстров убито</span><b data-stat="human.kills">—</b></div><div class="panel detail-metric"><span>Смерти</span><b data-stat="human.deaths">—</b></div><div class="panel detail-metric"><span>Урон</span><b data-stat="human.damage">—</b><small>Единиц здоровья</small></div><div class="panel detail-metric"><span>Построек создано</span><b data-stat="human.propsBuilt">—</b></div><div class="panel detail-metric"><span>Восстановлено построек</span><b data-stat="human.repairs">—</b><small>Единиц прочности</small></div><div class="panel detail-metric"><span>Союзников поднято</span><b data-stat="human.revives">—</b></div><div class="panel detail-metric"><span>Восстановлено здоровья</span><b data-stat="human.healed">—</b><small>Единиц здоровья</small></div><div class="panel detail-metric"><span>Раундов пережито</span><b data-stat="human.survived">—</b></div><div class="panel detail-metric"><span>Убийства / смерти</span><b data-stat="human.kd">—</b></div>
</div></section>
<section class="view role-view monster" id="view-monster" role="tabpanel" aria-labelledby="tab-monster" tabindex="0" hidden>
<div class="detail-top">
<div class="panel detail-intro"><div class="eyebrow">Твои результаты / Монстры</div><h2>ОХОТА</h2><p>Результаты за классы монстров, назначенные при начале охоты.</p></div>
<div class="panel stat-panel"><div class="panel-label">Раунды за монстров</div><div class="big-num"><span data-stat="monster.completed">—</span> <small>завершено из <span data-stat="monster.starts">—</span> стартов</small></div><div class="trackbar"><span class="won" data-bar="monster.won" style="width:0"></span><span class="lost" data-bar="monster.lost" style="width:0"></span><span class="draw" data-bar="monster.draw" style="width:0"></span></div><div class="legend"><span><i class="dot won"></i><strong data-stat="monster.won">—</strong> побед</span><span><i class="dot lost"></i><strong data-stat="monster.lost">—</strong> пораж.</span><span><strong data-stat="monster.winRate">—</strong> побед</span><span><i class="dot draw"></i><strong data-stat="monster.drawn">—</strong> ничьих</span></div></div>
<div class="panel stat-panel"><div class="panel-label">Очки за монстров</div><div class="metric-split"><div><b data-stat="monster.points">—</b><span>Всего</span></div><div><b data-stat="monster.bestPoints">—</b><span>Лучший раунд</span></div></div></div>
</div>
<div class="detail-section-title"><h3>Боевые показатели и разрушение</h3></div>
<div class="detail-grid">
<div class="panel detail-metric"><span>Людей убито</span><b data-stat="monster.kills">—</b></div><div class="panel detail-metric"><span>Смерти</span><b data-stat="monster.deaths">—</b></div><div class="panel detail-metric"><span>Урон</span><b data-stat="monster.damage">—</b><small>Единиц здоровья</small></div><div class="panel detail-metric"><span>Построек разрушено</span><b data-stat="monster.propsDestroyed">—</b></div><div class="panel detail-metric"><span>Убийства / смерти</span><b data-stat="monster.kd">—</b></div><div class="panel detail-metric"><span>Убийств за раунд</span><b data-stat="monster.kpr">—</b></div>
</div></section>
</div>
</main></div>


<script>
"use strict";
// Profile UI: cached self-only snapshots, tab navigation and native close/SFX.
(function(){
  var selected='overview',lastHover=0,epoch=0;
  var copyButton=document.getElementById('copySteam'),copyFeedback=document.getElementById('copyFeedback'),copyTimer=null;
  function resetCopyFeedback(){
    if(copyTimer!==null){clearTimeout(copyTimer);copyTimer=null;}
    if(copyButton){copyButton.setAttribute('data-copied','false');copyButton.setAttribute('title','Скопировать SteamID');}
    if(copyFeedback)copyFeedback.textContent='';
  }
  window.HVMProfileCopied=function(currentEpoch){
    if(!visible||currentEpoch!==epoch||!copyButton||copyButton.disabled)return;
    resetCopyFeedback();copyButton.setAttribute('data-copied','true');copyButton.setAttribute('title','Скопировано');
    if(copyFeedback)copyFeedback.textContent='SteamID скопирован';
    copyTimer=setTimeout(resetCopyFeedback,1300);
  };
  var tabs=Array.prototype.slice.call(document.querySelectorAll('.tab'));
  var panels=Array.prototype.slice.call(document.querySelectorAll('.view'));
  // Static DOM nodes are indexed once. Duplicate metrics across overview and
  // detail tabs share the same last formatted value, never re-render on navigation.
  function indexNodes(selector,attr){var nodes=document.querySelectorAll(selector),map=Object.create(null);for(var i=0;i<nodes.length;i++){var key=nodes[i].getAttribute(attr);if(!map[key])map[key]={nodes:[],last:null};map[key].nodes.push(nodes[i]);}return map;}
  var stats=indexNodes('[data-stat]','data-stat'),bars=indexNodes('[data-bar]','data-bar');
  var statKeys=Object.keys(stats),barKeys=Object.keys(bars),xpNodes=stats.xp&&stats.xp.nodes||[];
  var ring=document.getElementById('chanceRing'),arc=ring&&ring.querySelector&&ring.querySelector('.arc'),lastArc=null;
  var tabEntries=Object.create(null);
  for(var ti=0;ti<tabs.length;ti++){var tabName=tabs[ti].getAttribute('data-tab');tabEntries[tabName]={tab:tabs[ti],panel:null};}
  for(var pi=0;pi<panels.length;pi++){var viewName=panels[pi].id.replace(/^view-/, '');if(tabEntries[viewName])tabEntries[viewName].panel=panels[pi];}
  var revision=-1,visible=false,reduced=false,xpTarget=null,xpShown=null,xpToken=0,animatingXP=false;
  var progressTarget=null,progressShown=null;
  var levelBadge=document.getElementById('levelBadge'),levelArc=document.getElementById('levelArc');
  var gain=document.getElementById('xpGain'),xpCard=document.querySelector('.xp-card'),lastLevelArc=null;
  function xpText(value){var text=value===null?'—':fmt(value)+' XP';for(var i=0;i<xpNodes.length;i++)if(xpNodes[i].textContent!==text)xpNodes[i].textContent=text;}
  function writeStat(key,value){var item=stats[key];if(!item||item.last===value)return;item.last=value;for(var i=0;i<item.nodes.length;i++)if(item.nodes[i].textContent!==value)item.nodes[i].textContent=value;}
  function readProgress(p,total){
    var level=number(p.level),max=number(p.maxLevel),within=number(p.levelXP),cost=number(p.nextLevelXP);
    if(total===null||level===null||max===null||max<1||max>100||level>max||within===null||within>total||cost===null)return null;
    if(level===max){if(within!==0||cost!==0)return null;}
    else if(cost===0||within>=cost)return null;
    return {level:level,max:max,within:within,cost:cost,base:total-within,atMax:level===max};
  }
  function sameProgress(a,b){return a===b||!!(a&&b&&a.level===b.level&&a.max===b.max&&a.within===b.within&&a.cost===b.cost&&a.base===b.base);}
  function setFlash(on){if(levelBadge)levelBadge.setAttribute('data-flash',String(on));}
  function setEarned(on){if(xpCard)xpCard.setAttribute('data-earned',String(on));}
  function paintFill(fill){
    var pct=Math.max(0,Math.min(100,fill)),bar=bars.levelProgress,width=pct+'%',arc=pct+' 100';
    if(bar&&bar.last!==width){bar.last=width;for(var i=0;i<bar.nodes.length;i++)bar.nodes[i].style.width=width;}
    if(levelArc&&lastLevelArc!==arc){lastLevelArc=arc;levelArc.style.strokeDasharray=arc;}
  }
  function paintProgress(p,within,fill){
    if(!p){progressShown=null;writeStat('level','—');writeStat('levelProgressLabel','Прогресс уровня');writeStat('levelProgress','—');fill=0;}
    else {
      var actual=p.atMax?0:Math.min(p.cost,Math.max(0,within===undefined?p.within:within));
      within=Math.floor(actual);
      progressShown={level:p.level,max:p.max,within:within,visualWithin:actual,cost:p.cost,base:p.base,atMax:p.atMax};
      writeStat('level',fmt(p.level));writeStat('levelProgressLabel',p.atMax?'Максимальный уровень':'Прогресс уровня');
      writeStat('levelProgress',p.atMax?'MAX':fmt(within)+' / '+fmt(p.cost)+' XP');
      // The integer readout is honest; the graphical indicators interpolate
      // continuously, even when the earned delta is only one point.
      if(fill===undefined)fill=p.atMax?100:actual/p.cost*100;
    }
    paintFill(fill);
  }
  function paintIntermediate(level,fill){
    // These are actual reached levels, but their private costs aren't known.
    // This is explicitly a transition indicator, not fabricated XP progress.
    progressShown=null;writeStat('level',fmt(level));writeStat('levelProgressLabel','Переход уровня');writeStat('levelProgress','—');paintFill(fill);
  }
  function showXP(n){xpShown=n;xpText(n);}
  function snapXP(clearGain){animatingXP=false;showXP(xpTarget);paintProgress(progressTarget);setFlash(false);setEarned(false);if(clearGain&&gain)gain.textContent='';scheduleRect();}
  function ease(t){t=Math.min(1,Math.max(0,t));return t*t*(3-2*t);}
  function visualBetween(a,b,t){return Math.min(b,Math.max(a,a+(b-a)*ease(t)));}
  function between(a,b,t){return Math.floor(visualBetween(a,b,t));}
  function animateXP(){
    if(!visible||animatingXP)return;
    var token=++xpToken,start=xpShown,end=xpTarget,old=progressShown,next=progressTarget;
    if(end===null||start===null||end<=start||reduced){snapXP(true);return;}
    var delta=end-start,began=Date.now();
    var same=old&&next&&!old.atMax&&!next.atMax&&old.level===next.level&&old.max===next.max&&old.cost===next.cost&&old.base===next.base&&next.within>=old.within;
    var boundary=old&&next&&!old.atMax&&next.level>old.level&&next.max===old.max&&old.base<=9007199254740991-old.cost&&old.base+old.cost<=next.base&&old.base+old.cost>=start;
    var duration=900,segments=[];
    function segment(kind,ms,level){segments.push({kind:kind,from:duration,to:duration+ms,ms:ms,level:level});duration+=ms;}
    if(boundary){
      duration=0;segment('first',780,old.level);
      var count=next.level-old.level;
      // Each small jump gets a full transition. A large gain uses one
      // accelerating counter through reached levels instead of jumping to MAX
      // or animating 97 separate fills. The sweep is explicitly visual, with
      // no invented intermediate thresholds or per-level XP amounts.
      if(count>3){
        segment('hold',100,old.level+1);
        segment('flip',160,old.level+1);
        segment('sweep',Math.min(2400,Math.max(1000,count*42)),next.level-1);
        segment('hold',100,next.level);
        segment('flip',160,next.level);
      }else for(var level=old.level+1;level<=next.level;level++){
        segment('hold',100,level);
        segment('flip',160,level);
        if(level<next.level)segment('middle',650,level);
      }
      segment('final',850,next.level);
    }
    animatingXP=true;
    if(gain)gain.textContent='+'+fmt(delta)+' XP';setEarned(true);setFlash(false);
    if(!same&&!boundary)paintProgress(next);
    function finish(){
      showXP(end);paintProgress(next);setFlash(false);setEarned(false);animatingXP=false;scheduleRect();
      // Concurrent dirty snapshots coalesce behind the in-flight visual; a
      // decrease or invalid snapshot cancels it immediately in setXP.
      if(xpTarget!==end||!sameProgress(progressTarget,next))animateXP();
    }
    function step(){
      if(!visible||token!==xpToken)return;
      var elapsed=Math.max(0,Date.now()-began);
      if(elapsed>=duration){finish();return;}
      if(boundary){
        var seg=segments[0];for(var i=1;i<segments.length&&elapsed>=segments[i].from;i++)seg=segments[i];
        var t=(elapsed-seg.from)/seg.ms,at=old.base+old.cost;
        if(seg.kind==='first'){
          var v=visualBetween(old.visualWithin,old.cost,t);showXP(Math.max(start,old.base+Math.floor(v)));paintProgress(old,v);setFlash(false);
        }else if(seg.kind==='hold'){
          if(seg.level===old.level+1){showXP(at);paintProgress(old,old.cost,100);}
          else {showXP(next.level-old.level>3?next.base:at);paintIntermediate(seg.level-1,100);}
          setFlash(true);
        }else if(seg.kind==='flip'){
          if(seg.level===next.level){showXP(next.base);paintProgress(next,0,0);}
          else {showXP(at);paintIntermediate(seg.level,0);}
          setFlash(true);
        }else if(seg.kind==='middle'){
          showXP(at);paintIntermediate(seg.level,100*ease(t));setFlash(false);
        }else if(seg.kind==='sweep'){
          var amount=ease(t),level=Math.min(seg.level,old.level+1+Math.floor((seg.level-old.level-1)*amount));
          showXP(Math.floor(at+(next.base-at)*amount));paintIntermediate(level,100*amount);setFlash(false);
        }else{
          var v=visualBetween(0,next.within,t);showXP(next.atMax?end:next.base+Math.floor(v));paintProgress(next,v,next.atMax?100*ease(t):undefined);setFlash(false);
        }
      }else if(same){
        var v=visualBetween(old.visualWithin,next.within,elapsed/duration);
        showXP(next.base+Math.floor(v));paintProgress(next,v);
      }else showXP(between(start,end,elapsed/duration));
      raf(step);
    }
    raf(step);
  }
  function setXP(p){
    var n=number(p.xp),next=readProgress(p,n),prior=xpTarget;
    if(prior===n&&sameProgress(progressTarget,next))return;
    xpTarget=n;progressTarget=next;
    // Compare against the last authoritative total, not a lagging render.
    if(n===null||(prior!==null&&n<=prior)){xpToken++;snapXP(true);return;}
    if(visible)animateXP();
  }

  function number(n){return typeof n==='number'&&isFinite(n)&&n>=0&&n<=9007199254740991&&Math.floor(n)===n?n:null;}
  function fmt(n){return number(n)===null?'—':String(Math.floor(n)).replace(/\B(?=(\d{3})+(?!\d))/g,' ');}
  function ratio(a,b){if(number(a)===null||number(b)===null)return '—';if(b===0)return a>0?'Без смертей':'—';return (a/b).toFixed(2).replace('.',',');}
  function duration(n){if(number(n)===null)return '—';return Math.floor(n/3600)+' ч '+Math.floor(n%3600/60)+' мин';}
  var rectQueued=false,lastRect=null;
  function avatarRect(){
    var bridge=window.hvmProfile,slot=document.getElementById('avatarAnchor');
    if(!visible||!epoch||!slot||!bridge||typeof bridge.avatarRect!=='function')return;
    var rect=slot.getBoundingClientRect(),values=[epoch,rect.left,rect.top,rect.width,rect.height,window.innerWidth,window.innerHeight];
    var key=values.map(function(v){return Math.round(v*10)/10;}).join(':');
    if(key===lastRect)return;lastRect=key;
    bridge.avatarRect(values[0],values[1],values[2],values[3],values[4],values[5],values[6]);
  }
  function scheduleRect(){if(!visible||rectQueued)return;rectQueued=true;raf(function(){rectQueued=false;avatarRect();});}
  window.HVMProfileRefreshAvatar=function(){lastRect=null;scheduleRect();};
  if(window.addEventListener){window.addEventListener('resize',scheduleRect);window.addEventListener('scroll',scheduleRect);window.addEventListener('load',scheduleRect);}
  if(document.fonts&&document.fonts.ready&&document.fonts.ready.then)document.fonts.ready.then(scheduleRect);
  var identity=document.querySelector('.identity');if(identity&&window.ResizeObserver){var avatarObserver=new window.ResizeObserver(scheduleRect);avatarObserver.observe(identity);}
  function render(d){
    if(!d||d.v!==1||number(d.revision)===null||d.revision<=revision)return;
    revision=d.revision;
    var f={},widths={},p=d.profile||{},c=d.chance||{},o=d.overall||{},h=d.human||{},m=d.monster||{};
    function series(key,v){v=v||{};var total=number(v.won)!==null&&number(v.lost)!==null&&number(v.drawn)!==null?v.won+v.lost+v.drawn:null;
      f[key+'.completed']=fmt(total);f[key+'.won']=fmt(v.won);f[key+'.lost']=fmt(v.lost);f[key+'.drawn']=fmt(v.drawn);f[key+'.winRate']=total>0?Math.round(v.won/total*100)+'%':'—';
      widths[key+'.won']=total>0?v.won/total*100:0;widths[key+'.lost']=total>0?v.lost/total*100:0;widths[key+'.draw']=total>0?v.drawn/total*100:0;return total;}
    function group(key,obj,fields){for(var i=0;i<fields.length;i++)f[key+'.'+fields[i]]=fmt(obj[fields[i]]);}
    f.nickname=p.nickname||'—';f.rank=p.rank||'—';f.role=[p.team,p.className].filter(function(x){return typeof x==='string'&&x.length;}).join(' · ')||'—';f.steamID=p.steamID||'—';f.playSeconds=duration(p.playSeconds);setXP(p);
    if(copyButton){var canCopy=typeof p.steamID==='string'&&/^STEAM_\d:[01]:\d+$/.test(p.steamID);if(copyButton.disabled===canCopy){copyButton.disabled=!canCopy;if(!canCopy)resetCopyFeedback();}}
    if(d.ready){group('overall',o,['kills','deaths','damage','points','bestPoints']);group('human',h,['starts','kills','deaths','damage','points','bestPoints','propsBuilt','repairs','revives','healed','survived']);group('monster',m,['starts','kills','deaths','damage','points','bestPoints','propsDestroyed']);
      series('matches',o.matches);series('rounds',o.rounds);series('human',h);var finished=series('monster',m);
      f['overall.kd']=ratio(o.kills,o.deaths);f['human.kd']=ratio(h.kills,h.deaths);f['monster.kd']=ratio(m.kills,m.deaths);f['monster.kpr']=finished>0&&number(m.kills)!==null?(m.kills/finished).toFixed(2).replace('.',','):'—';}
    var percent=d.ready&&c.state==='estimate'&&typeof c.percent==='number'&&isFinite(c.percent)?Math.max(0,Math.min(100,c.percent)):0;
    f.chancePercent=d.ready&&c.state==='estimate'?String(Math.round(percent*10)/10).replace('.',',')+'%':'—';f.chanceState=c.state==='assigned'?'РОЛЬ НАЗНАЧЕНА':c.state==='estimate'?'ОЦЕНКА':'НЕТ ДАННЫХ';f.chanceNote=c.state==='assigned'?'Решение на этот раунд уже принято.':c.state==='estimate'?'Оценка шанса при текущем составе · раундов ожидания: '+fmt(c.waitRounds):'Расчёт пока недоступен.';f.loading=d.ready?'':'ЗАГРУЖАЕМ СТАТИСТИКУ';
    var identityChanged=false;
    for(var i=0;i<statKeys.length;i++){var key=statKeys[i];if(key==='xp'||key==='level'||key==='levelProgress'||key==='levelProgressLabel')continue;var item=stats[key],value=Object.prototype.hasOwnProperty.call(f,key)?f[key]:'—';if(item.last!==value){item.last=value;for(var n=0;n<item.nodes.length;n++)if(item.nodes[n].textContent!==value)item.nodes[n].textContent=value;if(['nickname','rank','role','steamID','playSeconds','level','loading'].indexOf(key)!==-1)identityChanged=true;}if(key==='loading'&&item.ready!==d.ready){item.ready=d.ready;for(var j=0;j<item.nodes.length;j++)item.nodes[j].setAttribute('data-ready',String(d.ready===true));}}
    for(var k=0;k<barKeys.length;k++){var barKey=barKeys[k];if(barKey==='levelProgress')continue;var bar=bars[barKey],width=(widths[barKey]||0)+'%';if(bar.last===width)continue;bar.last=width;for(var bi=0;bi<bar.nodes.length;bi++)if(bar.nodes[bi].style.width!==width)bar.nodes[bi].style.width=width;}
    var nextArc=percent+' 100';if(arc&&lastArc!==nextArc){lastArc=nextArc;arc.style.strokeDasharray=nextArc;}
    if(identityChanged)scheduleRect();
  }
  var pendingData=null,renderQueued=false;
  function flushPending(){var data=pendingData;pendingData=null;if(data)render(data);}
  function decodeSnapshot(encoded){try{if(typeof encoded!=='string'||encoded.length>12000)return null;var raw=window.atob(encoded),escape='';for(var i=0;i<raw.length;i++)escape+='%'+('0'+raw.charCodeAt(i).toString(16)).slice(-2);var data=JSON.parse(decodeURIComponent(escape));return data&&data.v===1&&number(data.revision)!==null?data:null;}catch(e){return null;}}
  window.HVMProfilePrimeXP=function(encoded){var data=decodeSnapshot(encoded);if(!data||!data.ready)return;var p=data.profile||{},n=number(p.xp);if(n===null)return;xpToken++;xpTarget=n;progressTarget=readProgress(p,n);snapXP(true);};
  window.HVMProfileSetData=function(encoded){var data=decodeSnapshot(encoded);if(!data||data.revision<=revision||pendingData&&data.revision<=pendingData.revision)return;pendingData=data;if(!visible||renderQueued)return;renderQueued=true;raf(function(){renderQueued=false;if(visible)flushPending();});};
  function button(target){while(target&&target!==document){if(target.tagName==='BUTTON')return target;target=target.parentNode;}return null;}
  function sound(key){var bridge=window.hvmProfile;if(bridge&&typeof bridge.sound==='function')bridge.sound(key,epoch);}
  function close(){var bridge=window.hvmProfile;if(bridge&&typeof bridge.close==='function')bridge.close(epoch);}
  function selectTab(name,focus){
    var next=tabEntries[name];if(!next||!next.panel)return;
    if(name!==selected){
      var old=tabEntries[selected];if(old){old.tab.setAttribute('aria-selected','false');old.tab.tabIndex=-1;if(old.panel)old.panel.hidden=true;}
      selected=name;next.tab.setAttribute('aria-selected','true');next.tab.tabIndex=0;next.panel.hidden=false;
      // Tab height/scroll may shift the fixed-profile header. Measure only
      // after layout, and let geometry dedup suppress identical native calls.
      scheduleRect();
    }
    if(focus)next.tab.focus();
  }
  document.addEventListener('keydown',function(e){
    var code=e.keyCode||e.which;
    if(e.key==='F4'||e.key==='Escape'||e.key==='Esc'||code===115||code===27){e.preventDefault();sound('click');close();}
  });
  document.addEventListener('mouseover',function(e){
    var b=button(e.target),now=Date.now();if(!b||b.disabled||(e.relatedTarget&&b.contains(e.relatedTarget))||now-lastHover<90)return;
    lastHover=now;sound('hover');
  });
  document.addEventListener('click',function(e){
    var b=button(e.target);if(!b||b.disabled)return;
    var tab=b.getAttribute('data-tab'),go=b.getAttribute('data-go');
    if(tab){sound('click');selectTab(tab,false);}
    else if(go){sound('click');selectTab(go,true);}
    else if(b.id==='close'){sound('click');close();}else if(b.id==='copySteam'){var bridge=window.hvmProfile;if(bridge&&typeof bridge.copySteamID==='function')bridge.copySteamID(epoch);}
  });
  document.querySelector('.tabs').addEventListener('keydown',function(e){
    var key=e.key,code=e.keyCode||e.which;
    if(!key){key=({37:'ArrowLeft',39:'ArrowRight',36:'Home',35:'End'})[code];}
    if(key!=='ArrowLeft'&&key!=='ArrowRight'&&key!=='Home'&&key!=='End')return;
    e.preventDefault();var index=0;
    for(var i=0;i<tabs.length;i++)if(tabs[i].getAttribute('data-tab')===selected){index=i;break;}
    var next=key==='Home'?0:key==='End'?2:(index+3+(key==='ArrowRight'?1:-1))%3;
    sound('click');selectTab(tabs[next].getAttribute('data-tab'),true);
  });
  function raf(fn){return window.requestAnimationFrame?window.requestAnimationFrame(fn):setTimeout(fn,16);}
  window.HVMProfileReady=function(){var bridge=window.hvmProfile;if(bridge&&typeof bridge.ready==='function')bridge.ready();};
  window.HVMProfileShow=function(currentEpoch,reduceMotion){epoch=currentEpoch;visible=false;resetCopyFeedback();reduced=reduceMotion===true||!!(window.matchMedia&&window.matchMedia('(prefers-reduced-motion: reduce)').matches);var page=document.querySelector('.page');if(page)page.setAttribute('data-reduced',String(reduced));lastRect=null;flushPending();visible=true;animateXP();selectTab("overview",false);if(window.scrollTo)window.scrollTo(0,0);var page=document.querySelector('.page');if(page&&page.classList){page.classList.remove('hvm-enter');void page.offsetWidth;page.classList.add('hvm-enter');}scheduleRect();};
  window.HVMProfileHide=function(currentEpoch){if(currentEpoch!==epoch)return;visible=false;lastRect=null;resetCopyFeedback();xpToken++;snapXP(true);};
  window.HVMProfileReady();
  raf(function(){raf(function(){document.getElementById('chanceRing').classList.add('loaded');});});
})();
</script>
</body>
</html>]=]
