# European options strategy lab

Use this lab to answer two different questions. What can one package gain or lose at the first expiry? How often does the modeled trade finish ahead under a chosen distribution of returns?

## Run a factsheet

From the project root after [setup](../README.md), run any of the following commands.

```sh
julia --project=. strategies.jl --list
julia --project=. strategies.jl iron_condor --pdf
julia --project=. strategies.jl protective_put collar --spot=150 --days-to-expiry=60
julia --project=. strategies.jl calendar_spread --days-to-expiry=30 --far-days=90 --wing=0.04
julia --project=. strategies.jl dispersion --underlying=SPY --second-underlying=IEFA
julia --project=. strategies.jl --all --quick
julia --project=. test/strategies.jl
```

The runner writes seven CSVs per strategy to `output/strategies/<strategy>/`. It archives each default run before updating the current tables. Setting `FINANCE_OUTPUT_DIR` selects a custom folder and skips automatic archiving. Add `--pdf` to render `output/pdf/strategies/<strategy>.pdf` with the project's optional Python report environment. Without `--pdf`, the calculations and CSV export use Julia alone. The runner defaults to the iron condor. Use `--quick` for 2,000 draws or set `--simulations=50000` explicitly.

In a Julia session, `include("strategies.jl")` loads the functions without running the command line.

```julia
include("strategies.jl")
strategy_catalog()             # identifiers, titles, outlooks and risks
strategy_names()               # symbols for a loop
run1 = analyze_strategy(
    strategy=:iron_condor, underlying="SPY", days_to_expiry=45,
    capital=100_000, simulations=100_000,
    spot=100.0, volatility=0.20, realized_volatility=0.20, seed=42)
run1.summary
run1.legs
run1.sensitivity[run1.sensitivity.spot .== 100, :]

# The in-memory result has six tables. Add the seventh for a stress report.
shocks = strategy_stress(run1, crisis_windows(); vol_shift=0.15)
write_strategy((; run1..., crises=shocks); generate_pdf=true)

# In memory only unless generate_pdf=true or write_strategy is called.
run2 = analyze_strategy(strategy=:iron_condor, realized_volatility=0.30)
write_strategy(run2; output_dir=joinpath("output", "high-volatility"))
```

## Read a trade

At the defaults, buy the 90 put and 110 call and sell the 95 put and 105 call. The four option premiums net to a credit of $147.31 per package. Four opening fees of $0.65 leave $144.71. Anywhere between 95 and 105 all four legs expire worthless and the trader keeps that credit. At 90 or below, the put spread pays out $500 to the counterparty. The net loss is $355.29. The call spread imposes the same loss at 110 or above. The two break-even prices are about 93.55 and 106.45.

In the seeded 100,000-draw example the trade wins about 64% of the time but loses about $3.81 on average. Compare `mean_pnl` with `pop` and the loss in the worst 5% of outcomes. A high win rate can accompany a negative mean. Raise only `realized_volatility` and verify the opening credit stays fixed while the simulated frequency of large moves changes.

## Choose a structure

Each template uses a center strike K and a wing width W = K × `wing`. A positive quantity buys the leg. Calls and puts use the first expiry except where marked later. A stock leg represents one contract multiplier of shares. The [Options Industry Council guide](https://www.optionseducation.org/strategies/all-strategies-en) illustrates the standard constructions.

| Key | Position |
|---|---|
| `long_call`, `short_call`, `long_put`, `short_put` | Buy or sell one option at K. |
| `covered_call`, `buy_write` | Stock plus a short call at K + W. Both mark the stock at opening spot. |
| `cash_secured_put` | Short put at K − W with the full strike amount reserved. |
| `protective_put`, `collar` | Stock and a long put at K − W. The collar also sells the call at K + W. |
| `put_spread` | Buy the put at K − W and sell the put at K − 2W. This is the overlay alone. |
| `bull_call_spread`, `bear_call_spread` | Buy the K call and sell the K + W call for the bull spread. Reverse the legs for the bear spread. |
| `bear_put_spread`, `bull_put_spread` | Buy the K put and sell the K − W put for the bear spread. Reverse the legs for the bull spread. |
| `risk_reversal` | Sell the K − W put and buy the K + W call. |
| `straddle`, `short_straddle` | Buy or sell both options at K. |
| `strangle`, `short_strangle` | Buy or sell the K − W put and K + W call. |
| `butterfly` | Buy calls at K ± W and sell two calls at K. |
| `iron_butterfly`, `iron_condor` | Sell a straddle and buy wings one W away, or sell a strangle at K ± W and buy wings at K ± 2W. |
| `calendar_spread`, `diagonal_spread` | Buy the later call at K and sell the near call at K or K + W, respectively. |
| `ratio_spread`, `backspread` | Buy one call at K and sell two at K + W for the ratio spread. Reverse the legs for the backspread. |
| `synthetic_long`, `synthetic_short` | Buy a call and sell a put at K for a long forward. Reverse both for a short forward. |
| `dispersion` | Buy one straddle on each of two assets and sell two on their equal-weight basket. |

## Adjust the model

Command-line flags use the Julia keyword names with hyphens in place of underscores. Enter rates and volatilities as decimals.

| Julia keywords | Defaults | Meaning |
|---|---|---|
| `underlying`, `spot`, `strike`, `wing` | SPY, 100, spot, 0.05 | Ticker for replay, reference price, center strike and relative width. Width lies strictly between zero and 0.50. |
| `days_to_expiry`, `far_days` | 45, twice the near tenor | Positive calendar days from entry. The second date must be later. |
| `volatility`, `rate` | 0.20, 0.04 | Annual implied volatility and continuously compounded annual risk-free rate for pricing. |
| `realized_volatility`, `drift` | volatility, 0.07 | Annual physical volatility and expected proportional growth rate for simulation. |
| `simulations`, `seed` | 100,000, 42 | Draw count and local random seed. |
| `capital`, `multiplier` | 100,000, 100 | Dollar budget and units per contract. |
| `fee`, `slippage_bps` | 0.65, 0 | Dollars per option contract plus basis points of gross traded value, both charged at entry. |
| `second_underlying`, `implied_correlation`, `realized_correlation` | IEFA, 0.60, 0.30 | Dispersion second asset, basket pricing correlation and simulation correlation. When IEFA is first, SPY is second by default. |

### What the tables measure

* **summary.csv** reports one package in USD. A positive `premium` is an option credit before costs. A positive `entry_cost` is the total debit including any stock and opening costs. The maximum loss is positive, and `Inf` indicates an unbounded outcome. Sizing reserves the largest of entry debit, modeled maximum loss and any full cash-secured strike reserve. Whole packages fit within the budget. Unbounded losses receive zero packages. This convention excludes broker margin rules, collateral calls and diversification.
* **legs.csv** shows per-share prices, signed quantities, gross cash flows, costs and position Greeks. The stock row uses shares, with zero in the strike and expiry fields. Add the leg Greeks to obtain package exposure.
* **curve.csv** compares today, halfway through the trade and first expiry. `payoff_expiry` is gross value including any stock or later option. Subtract `entry_cost` once to obtain `pnl_expiry`. Time spreads use a model mark for the surviving call. Interest on cash balances, dividends, closing costs and early exercise are excluded.
* **sensitivity.csv** varies spot, elapsed days and implied volatility together. The [Greeks](https://www.optionseducation.org/advancedconcepts/volatility-the-greeks) report dollar changes per $1 spot move for delta, change in delta per $1 for gamma, per one percentage point of implied volatility for vega and per calendar day for theta. Settled options carry zero remaining exposure.
* **distribution.csv** contains simulated P&L bin counts and probabilities. `pop` measures strictly positive net P&L, `pop_se` its Monte Carlo standard error, and `p05`, `p50`, `p95` the P&L quantiles. `es95` is minus the average of the lowest 5% of P&L, with fractional weighting at the boundary.
* **history.csv** uses non-overlapping price windows. Each window starts at the previous endpoint and ends at the first available close at least the requested number of calendar days later. The return scales the reference spot. Each trade starts with the same strikes, tenor, implied volatility and costs. This tests historical underlying moves with modeled option prices. No historical option chains or fills enter this replay.
* **crises.csv** reprices one package in eight stress windows. Apply the same index move immediately and at the first expiry with an assumed rate shift and a 15 percentage point increase in implied volatility. Later legs retain time value. The two columns represent separate scenarios. The source column identifies measured S&P 500 moves or proxy scenarios. Dispersion applies the move to both assets together. The dashboard's IV shock control changes the shift in both the table and custom PDF.

The cache is `data/multi_<TICKER>.csv` with `date,price` columns, or the same file under `FINANCE_DATA_DIR`. Chapter 13 builds the default ETF caches. Adjusted prices include distribution effects, so the historical returns approximate total returns. A missing file or no complete window triggers 120 separately seeded synthetic observations with blank dates. Always inspect `history_source` and `history_count`. Invalid cached prices or duplicate dates raise an error.

### Pricing, simulation and bounds

The [Black–Scholes formula](https://math.osu.edu/~ban.1/5632/black_scholes.pdf) sets opening and interim marks with zero dividends and a flat volatility. Each simulation draws a standard normal Z and computes `spot * exp((drift - realized_volatility^2/2)*T + realized_volatility*sqrt(T)*Z)` for T in calendar years of 365 days. The drift affects the simulated outcomes. It does not set the option price.

Same-expiry portfolios have linear payoffs between strikes. Testing spot zero, the strikes and the final slope gives the bounds independently of the chart. For a [calendar or diagonal](https://www.optionseducation.org/strategies/all-strategies/long-call-calendar-spread-call-horizontal), the surviving call retains time value. With the assumed fixed residual volatility, the maximum at first expiry occurs at the short strike. The right limit equals the short strike less the discounted long strike, scaled by contract size and adjusted for the debit. Break-evens are roots of net P&L along each monotone interval. A flat zero interval can have multiple break-even prices. The table gives its finite endpoints.

### Dispersion

The [Cboe discussion of dispersion](https://www.cboe.com/insights/posts/inside-volatility-trading-market-knowledge/) describes trading index volatility against components. The lab uses two rebased components A and B, both initially K. The basket is their arithmetic mean. The basket pricing volatility approximates its initial volatility as `volatility * sqrt((1 + implied_correlation)/2)`. An arithmetic basket of lognormal prices generally departs from a lognormal model. This simplified trade leaves directional and volatility risk.

The gross payoff per unit is `abs(A-K) + abs(B-K) - abs(A+B-2K)`, bounded between 0 and 2K for nonnegative prices. In the curve and sensitivity tables, A rises by a dollar while B falls by a dollar. Break-evens, delta and gamma refer to this slice. Vega holds implied correlation fixed. The simulation draws correlated component shocks. Historical replay joins the two price series on common dates before forming returns. Both of those exercises let the basket move.
