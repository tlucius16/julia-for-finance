"""Payoffs, time decay, Greeks and stress windows from Julia's valuation tables."""
from pathlib import Path
from sys import argv
from math import isfinite
from press import Press, read, num, L, R, TEAL, SUB, BOLD, SERIF, INK, STAMP


def dollars(x):
    v=float(x)
    return f"{v:,.2f}" if isfinite(v) else "Unbounded"


def factsheet(doc, directory):
    s=read(directory/"summary.csv")[0]
    legs=read(directory/"legs.csv")
    curves=read(directory/"curve.csv")
    sensitivity=read(directory/"sensitivity.csv")
    title=s["title"]
    pct=lambda k:f'{float(s[k]):.1%}'
    net=sum(float(l["cash_flow"])-float(l["cost"]) for l in legs)
    if abs(net+float(s["entry_cost"]))>0.01:
        raise ValueError(f"{title} entry cash did not reconcile")
    doc.start("Strategy atlas",title,s["outlook"],f'{STAMP}    /    {s["history_source"]}    /    USD per package')
    doc.paragraph(109,s["description"],10.4,INK,13)
    doc.band(139,[("Spot",dollars(s["spot"])),("Net entry cost",dollars(s["entry_cost"])),
                  ("Max gain",dollars(s["max_profit"])),("Max loss",dollars(s["max_loss"])),
                  ("Sim. profit odds",pct("pop"))])
    marks=[{s["axis"]:r["spot"],"Today":r["pnl_today"],"Halfway":r["pnl_halfway"],
            "First expiry":r["pnl_expiry"]} for r in curves]
    doc.chart(231,marks,108)
    doc.fit(f'Break-even at first expiry   {s["break_evens"]}   /   Costs {dollars(s["costs"])}   /   Capital per package {dollars(s["capital_required"])}',
            L,387,size=9.5,font=BOLD,color=TEAL)
    doc.grid(412,[{"Asset":r["asset"],"Leg":r["kind"],"Units":r["quantity"],
                   "Strike":num(r["strike"]),"Days":r["days_to_expiry"],"Mark":dollars(r["price"]),
                   "Cash":dollars(r["cash_flow"])} for r in legs],98)
    doc.text(L,539,"Opening sensitivities and results",16,SERIF)
    doc.fit("     /     ".join(k.title()+"  "+dollars(s[k]) for k in ["delta","gamma","vega","theta"])+
            "     /     Implied vol  "+pct("volatility")+"     /     Rate  "+pct("rate"),L,560,size=10,font=BOLD)
    doc.fit(f'Physical simulation   {int(s["simulations"]):,} paths    |    Drift {pct("drift")}    |    Vol {pct("realized_volatility")}    |    Mean P&L {dollars(s["mean_pnl"])}    |    95% ES {dollars(s["es95"])}',L,583,size=9.8)
    doc.fit(f'Replay   {s["history_count"]} windows    |    Profit odds {pct("history_pop")}    |    Mean P&L {dollars(s["history_mean_pnl"])}    |    Multiplier {s["multiplier"]}',L,601,size=9.8)
    near=[r for r in sensitivity if abs(float(r["spot"])-float(s["spot"]))<1e-6 and abs(float(r["elapsed_days"])-float(s["days_to_expiry"])/2)<1e-6]
    doc.fit("Halfway at unchanged spot    /    "+"      ".join(f'IV {float(r["volatility"]):.1%}   {dollars(r["pnl"])}' for r in near),L,622,size=9.6,font=BOLD,color=TEAL)
    doc.line(L,643,R,643)
    limits="The dispersion chart and break-evens assume opposing moves. Both asset prices vary in simulation." if s["strategy"]=="dispersion" else "The chart shows net P&L. Later legs retain their modeled time value at the first expiry."
    doc.paragraph(663,limits+" A negative entry cost is a credit. Vega is per volatility point and theta per calendar day. "
                  "The model uses European exercise and omits margin calls, dividends and early assignment. "
                  "Sizing uses a capital proxy. Replay uses modeled fills. Profit odds do not measure the severity of losses.",9.5,SUB,13)
    doc.end()
    doc.start("Strategy atlas",title+"  /  Risk detail","Sensitivities",
              f'{STAMP}    /    {s["history_source"]}    /    USD per package',mark=False)
    doc.text(L,121,"Time decay at unchanged spot, net P&L in USD",15,SERIF)
    times={}
    for row in sensitivity:
        if abs(float(row["spot"])-float(s["spot"]))<1e-7:
            t=float(row["elapsed_days"])
            times.setdefault(t,{"Elapsed days":str(t)})[f'IV {float(row["volatility"]):.2%}']=row["pnl"]
    doc.chart(156,list(times.values()),95)
    doc.text(L,313,"Opening Greeks across spot levels",15,SERIF)
    doc.grid(335,[{"Spot":dollars(r["spot"]),**{k.title():num(r[k]) for k in ("delta","gamma","vega","theta")}}
                  for r in sensitivity if float(r["elapsed_days"])==0 and
                  abs(float(r["volatility"])-float(s["volatility"]))<1e-8],118)
    if (directory/"crises.csv").exists():
        shocks=read(directory/"crises.csv")
        doc.text(L,492,"Conditional P&L by stress window",15,SERIF)
        doc.grid(514,[{"Event":r["event"],"Equity":f'{float(r["move"]):.1%}',"Rate bp":r["rate_bp"],
                       "Immediate":dollars(r["immediate"]),"First expiry":dollars(r["expiry"])}
                      for r in shocks],138)
        source="S&P 500 close changes" if all(r["source"]=="SPX closes" for r in shocks) else "Equity scenarios including proxies"
        text=(source+f' are applied to the underlying with modeled rate shifts. The volatility shift is {100*float(shocks[0]["vol_shift"]):+g} percentage points. '
              "The two columns apply the same shock now or at first expiry. Dispersion shocks both assets together. "
              "These hypothetical marks exclude exit fees and intraperiod trading.")
    else:
        doc.text(L,492,"Halfway through the trade, change spot and volatility",15,SERIF)
        half={}
        for r in sensitivity:
            if float(r["elapsed_days"])==float(s["days_to_expiry"])/2:
                col=f'IV {float(r["volatility"]):.2%}'
                half.setdefault(r["spot"],{"Spot":dollars(r["spot"])})[col]=dollars(r["pnl"])
        doc.grid(514,list(half.values()),138)
        text="Each value is net P&L on one package halfway to the first expiry. Elapsed days change the time value of all live options. The scenarios hold rate and dividend assumptions fixed."
    doc.paragraph(685,text,9.4,SUB,13)
    doc.end()


def render(folder,output):
    doc=Press("Options strategy analysis")
    factsheet(doc,folder)
    doc.save(output)


if __name__=="__main__":
    render(Path(argv[1]),Path(argv[2]))
