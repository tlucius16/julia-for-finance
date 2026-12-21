"""Render the five desk reports from the reconciled Julia exports in desk.jl."""

import os
import sys
from pathlib import Path

from press import Press, read, STAMP, L, R, BOLD, SERIF, SUB, TEAL, RUST, INK


def pct(value):
    return f"{float(value):.2%}"


def points(value):
    return f"{float(value)*100:+.2f} pp"


def usd(value):
    return f"{float(value):,.0f}"


def mm(value):
    return f"{float(value)/1e6:,.2f}M"


class Desk:
    def __init__(self, data, destination):
        self.data = data
        self.destination = destination
        self.m = self.rows("meta")[0]
        self.synthetic = os.getenv("FINANCE_SAMPLE", "").lower() == "synthetic"

    def rows(self, name):
        return read(self.data / f"{name}.csv")

    def start(self, title, overview, fields, chart_title, chart=None):
        p = Press(title)
        source = "Synthetic inputs only" if self.synthetic else "Yahoo Finance and FRED inputs"
        tag = "Synthetic  /  " if self.synthetic else "As of  "
        p.start("Portfolio desk", title, tag + self.m["asof"],
                f"{source}    /    Chapter 13 model portfolio    /    Generated {STAMP}")
        p.paragraph(110, overview, 10.5, INK, 14)
        p.band(144, fields)
        p.fit(chart_title, L, 223, size=15.5, font=SERIF)
        if chart:
            p.chart(261, self.rows(chart + "_chart"), 125)
        return p

    def finish(self, p, name, table_title, rows, interpretation, method):
        p.fit(table_title, L, 447, size=15.5, font=SERIF)
        p.grid(470, rows, height=136, size=9.7)
        p.line(L, 629, R, 629)
        p.text(L, 651, "Desk reading", 10.2, BOLD, TEAL)
        p.paragraph(669, interpretation, 10.25, INK, 13)
        p.paragraph(714, method, 9.25, SUB, 12)
        p.end()
        p.save(self.destination / (name + ".pdf"))

    def daily(self):
        m = self.m
        p = self.start("Daily risk",
            f"The portfolio returned {pct(m['daily_return'])} at the last close. Risk estimates apply the distribution of "
            f"daily net returns since {m['daily_window']} to closing asset value.",
            [("NAV / USD", mm(m["nav"])), ("Day P&L / USD", usd(m["daily_change"])),
             ("95% VaR / USD", usd(m["var_usd"])), ("95% ES / USD", usd(m["es_usd"]))],
            "One-day loss and prior 95% threshold (%)  /  63 sessions", "daily")
        rows = [{"Sessions": r["n"], "Vol, annual": pct(r["vol"]), "VaR 95%": pct(r["var95"]),
                 "ES 95%": pct(r["es95"]), "Tail days": r["days"], "Worst loss": pct(r["worst"])}
                for r in self.rows("daily")]
        self.finish(p, "daily-risk", "Historical loss estimates by lookback", rows,
            f"Losses exceeded the prior threshold on {m['breaches']} of 63 sessions. The portfolio is "
            f"{pct(-float(m['drawdown']))} below its high. The 252-session ES averages the {rows[-1]['Tail days']} "
            "losses at or beyond the fifth percentile of returns.",
            "The chart uses the preceding 252 sessions for each threshold. Positive values denote losses. "
            "These are realised portfolio returns with changing positions and modelled puts. Annual volatility uses 252 sessions.")

    def monthly(self):
        m, data = self.m, self.rows("monthly")
        a = data[-1]
        p = self.start("Monthly performance",
            f"From the prior month-end close on {m['monthly_start']} through {m['asof']}, "
            f"the hedged portfolio returned {pct(a['change'])} over {m['monthly_sessions']} sessions.",
            [("Opening / USD", mm(a["opening"])), ("Closing / USD", mm(a["closing"])),
             ("Month P&L / USD", usd(a["pnl"])), ("Versus 60/40", points(a["active"]))],
            "Cumulative net return since the prior month-end (%)", "monthly")
        rows = [{"Mandate": r["name"], "Open USD M": f"{float(r['opening'])/1e6:,.2f}",
                 "Close USD M": f"{float(r['closing'])/1e6:,.2f}", "P&L USD": usd(r["pnl"]),
                 "Return": pct(r["change"]), "Vs 60/40": points(r["active"])} for r in data]
        self.finish(p, "monthly-performance", "Month-to-date results after costs", rows,
            f"The best session for the hedged portfolio was {m['best_date']} at {pct(m['best'])}. "
            f"The weakest was {m['worst_date']} at {pct(m['worst'])}. The risk-limit portfolio without puts returned "
            f"{pct(data[-2]['change'])} over the same month-to-date window.",
            "The benchmark holds 60% SPY and 40% IEF. Each portfolio starts the month at its own prior close. "
            "Relative returns are in percentage points (pp). Option values are model estimates.")

    def annual(self):
        m = self.m
        p = self.start("Annual profit attribution",
            f"Trailing year from the {m['annual_start']} close through {m['asof']}. "
            f"{m['leading']} contributed the most at USD {usd(m['leader'])}. Each group includes its distributions.",
            [("Opening / USD", mm(m["opening"])), ("Closing / USD", mm(m["nav"])),
             ("Net P&L / USD", usd(m["pnl"])), ("Net return", pct(m["annual_return"]))],
            "Cumulative contributions before ETF costs (USD millions)", "annual")
        rows = [{"Profit source": r["source"], "Period P&L / USD": f"{float(r['usd']):,.2f}",
                 "Basis points of opening NAV": f"{float(r['bp']):,.2f}"} for r in self.rows("annual")]
        self.finish(p, "annual-attribution", "Profit by source, including execution costs", rows,
            f"Opening NAV of USD {float(m['opening']):,.2f} plus net profit of USD {float(m['pnl']):,.2f} "
            f"gives closing NAV of USD {float(m['nav']):,.2f}. The difference between the unrounded contributions "
            f"and the NAV change is USD {abs(float(m['difference'])):.2f}.",
            f"Prior holdings earn each day's adjusted ETF return. ETF trades cost {float(m['cost_bps']):g} bp per side. Put profit includes "
            "settlements, the change in model value, premiums and slippage. Rounded rows may differ by a cent.")

    def hedge(self):
        m, data = self.m, self.rows("hedge")
        base, protected = data
        cover = f"The put target is {pct(m['put_cover'])} of US equities. " if m.get("put_cover") else ""
        p = self.start("Hedge effectiveness",
            f"Compare the risk-limit portfolio with and without SPX puts from inception on {m['inception']} "
            f"through {m['asof']}. Both started with USD {mm(m['initial'])}.",
            [("Drawdown reduction", points(m["drawdown_gain"])),
             ("Wealth gap / USD", mm(m["wealth_gap"])), ("Put P&L / USD", mm(m["put_net"])),
             ("Closing puts / USD", usd(m["mark"]))],
            "Decline from each portfolio's own peak (%)", "hedge")
        fields = [("Ending NAV / USD", "closing", mm), ("Compound growth per year", "growth", pct),
                  ("Annual volatility", "vol", pct), ("Maximum drawdown", "drawdown", pct),
                  ("Daily ES 95%", "tail", pct), ("Loss on common tail days", "common", pct)]
        rows = [{"Measure": title, "Risk limit": fmt(base[key]), "Risk + puts": fmt(protected[key])}
                for title, key, fmt in fields]
        self.finish(p, "hedge-effectiveness", "Cost and protection on the same calendar", rows,
            f"The puts cost USD {mm(m['premiums'])} in premiums plus USD {usd(m['option_cost'])} in slippage. "
            f"They settled for USD {mm(m['settlements'])}. The wealth gap also reflects returns on capital used "
            "to fund premiums and on reinvested settlements.",
            cover + "ES averages each portfolio's worst 5% of days. "
            f"The common sample uses the {m['common_days']} days in the bottom 5% for the portfolio without puts.")

    def stress(self):
        m, data = self.m, self.rows("stress")
        worst = data[0]
        p = self.start("Portfolio stress tests",
            f"Instant repricing at the {m['asof']} close. Hold all ETF positions and {m['contracts']} SPX puts fixed. "
            f"The puts have strike {usd(m['strike'])} and {m['remaining']} sessions remaining.",
            [("NAV / USD", mm(m["nav"])), ("Largest loss", worst["scenario"]),
             ("Shock P&L / USD", mm(worst["total"])), ("After shock / USD", mm(worst["after"]))],
            "Immediate change in portfolio value (USD millions)")
        extent = max(abs(float(r[k])) for r in data for k in ("core_change", "total")) or 1
        left, right = L+100, R-5
        mid, radius = (left+right)/2, (right-left)/2
        for i, (label, color) in enumerate([("ETF core", RUST), ("Core plus puts", TEAL)]):
            x = L+130*i
            p.box(x, 238, 12, 7, color)
            p.text(x+18, 245, label, 9, BOLD, color)
        for i, r in enumerate(data):
            y = 269 + i*36
            p.text(L, y+5, r["scenario"], 9.5, BOLD)
            for j, (k, color) in enumerate([("core_change", RUST), ("total", TEAL)]):
                width = radius * float(r[k]) / extent
                p.box(mid + min(0, width), y-9+j*11, abs(width), 9, color)
        for fraction in (-1, -0.5, 0, 0.5, 1):
            x = mid + radius*fraction
            p.line(x, 254, x, 395, SUB, 0.5, None if fraction == 0 else [1, 3])
            p.text(x, 409, f"{fraction*extent/1e6:.1f}", 8.5, color=SUB,
                   align="right" if fraction == 1 else "center")
        rows = [{"Scenario": r["scenario"], "Core": usd(r["core_change"]), "Puts": usd(r["option_change"]),
                 "Net P&L": usd(r["total"]), "NAV change": f"{float(r['pct_of_nav']):.2f}%"} for r in data]
        self.finish(p, "stress-testing", "Change in USD and percentage of closing NAV", rows,
            f"In the {worst['scenario'].lower()} scenario, core assets change by USD {usd(worst['core_change'])}. "
            f"The puts contribute USD {usd(worst['option_change'])}, leaving a net change of {float(worst['pct_of_nav']):.2f}% of NAV. "
            "No probability is assigned to the shocks.",
            "Chapter 13 applies the specified market shocks to closing ETF holdings and reprices representative "
            "bonds and modelled puts. The difference between the two bars is the change in the option position.")


if __name__ == "__main__":
    desk = Desk(Path(sys.argv[1]), Path(sys.argv[2]))
    desk.daily()
    desk.monthly()
    desk.annual()
    desk.hedge()
    desk.stress()
