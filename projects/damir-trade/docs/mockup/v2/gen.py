import sys
themes={
"1":dict(name="Латунь (текущий, тише)",bg="#0F1011",s1="#17191A",ln="#2A2D2F",tx="#ECE8DE",tx2="#8F8C84",ac="#D8A24A",ok="#62C08A",no="#EA6A5E",buy="#7FB3E8",sell="#E39A5F",font="IBM Plex Sans",mono="IBM Plex Mono",rad="8px",panel=False),
"2":dict(name="Чёрно-белый",bg="#000000",s1="#0E0E0E",ln="#1F1F1F",tx="#FFFFFF",tx2="#7A7A7A",ac="#FFFFFF",ok="#4ADE80",no="#F87171",buy="#FFFFFF",sell="#FFFFFF",font="Inter",mono="JetBrains Mono",rad="12px",panel=False),
"3":dict(name="Графит + мята",bg="#121417",s1="#1A1D21",ln="#262A2F",tx="#E6E9ED",tx2="#848B94",ac="#5FD3B4",ok="#5FD3B4",no="#F2777A",buy="#8AB4F8",sell="#F2A766",font="Manrope",mono="Roboto Mono",rad="14px",panel=True),
}
t=themes[sys.argv[1]]
fam=lambda f:f.replace(' ','+')
P=t['panel']
css=f"""
:root{{--bg:{t['bg']};--s1:{t['s1']};--ln:{t['ln']};--tx:{t['tx']};--tx2:{t['tx2']};--ac:{t['ac']};--ok:{t['ok']};--no:{t['no']};--buy:{t['buy']};--sell:{t['sell']};--r:{t['rad']}}}
*{{box-sizing:border-box;margin:0;padding:0}}
body{{background:#1c1d1f;font-family:'{t['font']}',sans-serif;color:var(--tx);padding:28px}}
.ttl{{font-size:22px;color:#ccc;margin-bottom:18px;font-family:'{t['font']}'}}
.row4{{display:flex;gap:24px}}
.ms{{font-family:'Material Symbols Outlined';font-size:20px;line-height:1;vertical-align:middle}}
.m{{font-family:'{t['mono']}',monospace;font-variant-numeric:tabular-nums}}
.ph{{width:360px;height:760px;background:var(--bg);border-radius:28px;overflow:hidden;display:flex;flex-direction:column;border:1px solid #333}}
.sb{{height:26px;font-size:12px;color:var(--tx2);display:flex;justify-content:space-between;padding:8px 20px 0}}
.ab{{display:flex;justify-content:space-between;align-items:center;padding:12px 20px 8px}}
.ab h1{{font-size:20px;font-weight:600}} .ab .ms{{color:var(--tx2)}}
.ct{{flex:1;padding:0 20px;overflow:hidden}}
.blk{{{'background:var(--s1);border-radius:var(--r);padding:2px 14px;margin-bottom:10px' if P else ''}}}
.u{{display:flex;justify-content:space-between;align-items:center;padding:11px 0;border-bottom:1px solid var(--ln);font-size:15px;gap:10px}}
.blk .u:last-child{{{'border-bottom:0' if P else ''}}}
.u label{{font-size:13px;color:var(--tx2)}} .u .v{{font-size:16px}}
.tg{{display:inline-flex;gap:14px;font-size:13px;color:var(--tx2)}} .tg .on{{color:var(--tx);border-bottom:2px solid var(--ac);padding-bottom:1px}}
.sym{{font-size:20px;font-weight:600}}
.cap{{font-size:12px;color:var(--tx2)}}
.lot{{font-size:52px;font-weight:500;line-height:1.05}}
.r{{display:flex;align-items:baseline;padding:8px 0;font-size:15px}} .r .k{{color:var(--tx2);font-size:13px;width:48px}} .r .p{{flex:1}}
.no{{color:var(--no)}} .ok{{color:var(--ok)}}
.btns{{display:flex;gap:10px;padding:10px 20px 14px}} .btns div{{flex:1;height:46px;border:1px solid var(--ln);border-radius:var(--r);display:flex;align-items:center;justify-content:center;font-size:14px}}
.pr{{background:var(--ac);color:var(--bg);border:0!important;font-weight:600}}
.nav{{height:60px;display:flex;justify-content:space-around;align-items:center;border-top:1px solid var(--ln)}}
.nav span{{font-family:'Material Symbols Outlined';font-size:24px;color:var(--tx2)}} .nav .on{{color:var(--ac)}}
.ck{{display:flex;align-items:center;gap:12px;padding:12px 0;border-bottom:1px solid var(--ln);font-size:15px}}
.blk .ck:last-child{{{'border-bottom:0' if P else ''}}}
.dot{{width:20px;height:20px;border-radius:50%;border:1.5px solid var(--tx2);flex:none;display:flex;align-items:center;justify-content:center}}
.dot.on{{background:var(--ac);border-color:var(--ac)}} .dot.on:after{{content:'';width:5px;height:9px;border:solid var(--bg);border-width:0 2px 2px 0;transform:rotate(45deg) translate(-1px,-1px)}}
.gh{{font-size:12px;color:var(--tx2);padding:14px 0 2px;display:flex;justify-content:space-between}}
.gate{{height:56px;border-radius:var(--r);display:flex;align-items:center;justify-content:center;gap:8px;font-size:16px;font-weight:600;margin:0 20px}}
.lock{{border:1px solid var(--ln);color:var(--tx2)}}
.why{{font-size:13px;color:var(--no);padding:8px 20px 8px;line-height:1.4}}
.tr{{display:flex;justify-content:space-between;align-items:center;padding:12px 0;border-bottom:1px solid var(--ln)}}
.blk .tr:last-child{{{'border-bottom:0' if P else ''}}}
.tr .a{{font-size:15px}} .tr .b{{font-size:12px;color:var(--tx2);margin-top:3px}}
.st{{display:grid;grid-template-columns:1fr 1fr;gap:{'10px' if P else '0'};margin-top:4px}}
.st>div{{padding:14px {'14px' if P else '0'};{'background:var(--s1);border-radius:var(--r)' if P else 'border-bottom:1px solid var(--ln)'}}}
.big{{font-size:30px;font-weight:500}}
.tabs{{display:flex;gap:16px;font-size:13px;color:var(--tx2);margin:16px 0 8px}} .tabs .on{{color:var(--tx)}}
"""
ck=lambda txt,on:f'<div class="ck"><i class="dot{" on" if on else ""}"></i>{txt}</div>'
nav=lambda i:'<div class="nav">'+''.join(f'<span class="{"on" if j==i else ""}">{n}</span>' for j,n in enumerate(["task_alt","calculate","menu_book","bar_chart"]))+'</div>'
head=lambda h:f'<div class="sb"><span class="m">10:40</span><span>84%</span></div><div class="ab"><h1>{h}</h1><span class="ms">settings</span></div>'
s1=f'''<div class="ph">{head("Чек-лист")}<div class="ct">
<div class="gh"><span>Структура HTF</span><span class="m">3/3</span></div><div class="blk">{ck("BOS / CHoCH на HTF",1)}{ck("Ликвидность отмечена",1)}{ck("Зона отмечена",1)}</div>
<div class="gh"><span>Вход</span><span class="m">1/3</span></div><div class="blk">{ck("Цена в зоне OB/FVG/BB/IFVG",1)}{ck("CHoCH на младшем ТФ",0)}{ck("Вход по тренду",0)}</div>
<div class="gh"><span>Психология</span><span class="m">1/2</span></div><div class="blk">{ck("Не на эмоциях",1)}{ck("Не по чуйке / догадке",0)}</div>
</div><div class="why">Не входить: CHoCH на младшем ТФ, вход по тренду, не по чуйке</div>
<div class="gate lock"><span class="ms">lock</span>Вход запрещён</div><div style="height:12px"></div>{nav(0)}</div>'''
s2=f'''<div class="ph">{head("Калькулятор")}<div class="ct"><div class="blk">
<div class="u"><span class="sym m">XAUUSD</span><span class="tg"><span class="on" style="color:var(--buy)">Buy</span><span>Sell</span></span></div>
<div class="u"><label>Баланс</label><span class="v m">10 000 $</span></div>
<div class="u"><label>Риск &nbsp;<span class="tg"><span class="on">%</span><span>$</span></span></label><span class="v m">1 %</span></div>
<div class="u"><label>Вход</label><span class="v m">2650.00</span></div>
<div class="u"><label>Стоп &nbsp;<span class="tg"><span class="on">цена</span><span>пункты</span></span></label><span class="v m">2645.00</span></div></div>
<div class="cap" style="margin-top:14px">Лот</div><div class="lot m">0.20</div>
<div style="margin-top:6px" class="blk"><div class="r"><span class="k">SL</span><span class="p m">2645.00</span><span class="m no">−100 $</span></div>
<div class="r"><span class="k">TP1</span><span class="p m">2675.00</span><span class="m ok">+500 $</span></div>
<div class="r" style="border-top:1px solid var(--ln)"><span class="k" style="width:auto;flex:1">50% на TP1 → БУ</span><span class="m ok">+250 $</span></div></div>
</div><div class="btns"><div>В дневник</div><div class="pr">Копировать</div></div>{nav(1)}</div>'''
def tr(sym,d,side,zone,res,rr,meta,bad=False):
    c="ok" if rr.startswith("+") else ("no" if rr.startswith("−") else "")
    sc="var(--buy)" if side=="Buy" else "var(--sell)"
    return f'<div class="tr"><div><div class="a"><b class="m" style="font-weight:500">{sym}</b> <span style="color:{sc}">{side}</span> <span style="color:var(--tx2)">· {zone}</span></div><div class="b m">{d} · {meta}</div></div><div style="text-align:right"><div class="m {c}">{rr}</div><div class="b" style="{"color:var(--no)" if bad else ""}">{res}</div></div></div>'
s3=f'''<div class="ph">{head("Дневник")}<div class="ct"><div class="tabs" style="margin-top:4px"><span class="on">Неделя</span><span>Месяц</span><span>Всё</span><span>Нарушения</span></div><div class="blk">
{tr("XAUUSD","11.12","Buy","OB","TP1","+5.0","Нью-Йорк")}{tr("NAS100","11.12","Sell","FVG","SL · нарушено 2","−1.0","Лондон",True)}{tr("EURUSD","10.12","Buy","IFVG","BE","0.0","Лондон")}{tr("GER40","09.12","Sell","BB","TP2","+8.4","Лондон")}{tr("XAUUSD","09.12","Sell","OB","Част. · нарушено 1","+2.5","Азия",True)}{tr("GBPUSD","08.12","Buy","FVG","TP1","+5.0","Нью-Йорк")}
</div></div><div class="btns"><div class="pr" style="flex:none;width:100%"><span class="ms" style="color:inherit">add</span>&nbsp;Сделка</div></div>{nav(2)}</div>'''
pts="0,90 12,76 24,79 36,80 48,64 60,66 72,68 84,54 96,57 108,58 120,47 132,50 144,38 156,41 168,43 180,32 192,35 204,27 216,29 228,31 240,23 252,19 264,21 280,12"
s4=f'''<div class="ph">{head("Статистика")}<div class="ct"><div class="tabs" style="margin-top:4px"><span>Неделя</span><span class="on">Месяц</span><span>Инструмент</span><span>Зона</span><span>Сессия</span></div>
<div class="st"><div><div class="big m">24</div><div class="cap">сделок</div></div><div><div class="big m">58%</div><div class="cap">винрейт</div></div><div><div class="big m">+1.9</div><div class="cap">средний RR</div></div><div><div class="big m" style="color:var(--ac)">79%</div><div class="cap">по плану</div></div></div>
<div class="cap" style="margin:18px 0 6px">Накопленный RR</div>
<div class="blk" style="padding:10px"><svg width="290" height="100"><line x1="0" y1="90" x2="290" y2="90" stroke="{t['ln']}" stroke-dasharray="3 4"/><polyline fill="none" stroke="{t['ac']}" stroke-width="2" points="{pts}"/></svg></div>
<div class="cap" style="margin:14px 0 6px">По плану, % по неделям</div>
<div class="blk" style="display:flex;gap:14px;align-items:flex-end;height:90px;padding:10px 14px">{''.join(f'<div style="flex:1;text-align:center"><div class="cap m">{v}</div><div style="height:{v*0.55}px;background:{t["ac"] if i==3 else t["tx2"]};opacity:{1 if i==3 else .5};border-radius:3px"></div></div>' for i,v in enumerate([72,88,55,95]))}</div>
</div>{nav(3)}</div>'''
print(f'''<!doctype html><html><head><meta charset="utf-8"><link href="https://fonts.googleapis.com/css2?family={fam(t['font'])}:wght@400;500;600&family={fam(t['mono'])}:wght@400;500&family=Material+Symbols+Outlined:opsz,wght,FILL,GRAD@24,300,0,0&display=block" rel="stylesheet"><style>{css}</style></head><body><div class="ttl">Вариант {sys.argv[1]} — {t['name']}</div><div class="row4">{s1}{s2}{s3}{s4}</div></body></html>''')
