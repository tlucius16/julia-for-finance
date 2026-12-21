# Quant finance in Julia

Thirty runnable chapters cover financial mathematics, investment research, derivatives and portfolio decisions. The examples use free market data, simulated scenarios and a hypothetical USD 100 million portfolio. Julia computes the analytics and serves the local dashboard. Python draws the reports. The Excel export adds editable calculations for selected scenarios.

**Start here.** Install the Julia and optional PDF environments below. Then run the whole course on a reproducible synthetic market. The first run includes Julia compilation.

```sh
julia --project=. run.jl --all --offline --quick
julia --project=. dashboard.jl --offline
```

Open [the local dashboard](http://127.0.0.1:8765). Stop it with Ctrl+C. Remove `--offline` from both commands for the cached market edition. For a scripts-only run set `FINANCE_PDF=0`. The [operating guide](docs/WORKBENCH.md) covers data provenance, run archives, publishing, Excel and verification.

- **For self-study**, start with chapters 01–04. Run the cells and compare your results with the worked examples. Keep the [formula reference](CHEATSHEET.md) nearby.
- **For a class**, work through 05–08, then compare a protective put and a collar in 09. Chapters 10–13 include worked calculations, limitations and exercises.
- **For practitioners**, start with the execution ledger in 10 or the committee review in 13. Trace one result back to its signal date, costs, pricing assumptions and risk exposures before changing the policy.

Each [chapter text](course/) contains intuition, mathematics, a worked example, three exercises, limitations and reading. The published book interleaves these lessons with the latest run reports. The exercise book omits the answers. [Five additional worked exercises](labs.jl) use the market edition CSVs from Chapters 09–13.

## Chapters

| File | Topic | Covers |
| --- | --- | --- |
| [01_data.jl](notebooks/01_data.jl) | Data | Downloading prices, normalised and log-scale plots, the returns matrix, and estimating duration from the 10-year yield |
| [02_var_es.jl](notebooks/02_var_es.jl) | VaR and expected shortfall | Historical, Normal and Monte Carlo (Normal and Student-t) methods, portfolio VaR and diversification, the Kupiec backtest |
| [03_volatility_models.jl](notebooks/03_volatility_models.jl) | Volatility | EWMA, GARCH(1,1) by maximum likelihood, filtered historical simulation, the Christoffersen backtest |
| [04_portfolio_optimization.jl](notebooks/04_portfolio_optimization.jl) | Portfolios | Efficient frontier, max Sharpe, min ES (linear program), weight caps, Ledoit–Wolf shrinkage, risk parity, out-of-sample tests |
| [05_option_data.jl](notebooks/05_option_data.jl) | Options data | Cleaning an option chain, implied spot from put–call parity, the volatility smile, open interest |
| [06_machine_learning.jl](notebooks/06_machine_learning.jl) | Machine learning | Momentum and risk features, PCA, cross-sectional ridge regression, rank IC, a rotation backtest, and how to avoid look-ahead |
| [07_option_pricing.jl](notebooks/07_option_pricing.jl) | Option pricing | Black–Scholes, Greeks checked by finite differences, implied vol by Newton's method, Monte Carlo pricing |
| [08_economics.jl](notebooks/08_economics.jl) | Economics | FRED data: rates, the yield curve and recessions, inflation and the Fed, a rates-plus-credit model of the ETFs |
| [09_portfolio_insurance.jl](notebooks/09_portfolio_insurance.jl) | Portfolio insurance | Stock alone, a protective put and a collar, with expiry P&L after premiums and costs |
| [10_walk_forward.jl](notebooks/10_walk_forward.jl) | Walk-forward backtesting | Four allocation rules, delayed execution, drift, turnover, transaction costs, contribution and forecast checks |
| [11_fixed_income.jl](notebooks/11_fixed_income.jl) | Fixed income | Accrued interest, yield, curve construction, duration, convexity, key rates, hedging, carry, roll-down and credit |
| [12_dynamic_hedging.jl](notebooks/12_dynamic_hedging.jl) | Dynamic hedging | Short-put replication, delta, gamma and vega hedges, daily P&L attribution, financing and execution costs |
| [13_multi_asset.jl](notebooks/13_multi_asset.jl) | Portfolio management | Nine ETFs, policy weights, volatility limits, a funded put overlay, attribution, stress testing and a committee report |
| [14_stochastic_calculus.jl](notebooks/14_stochastic_calculus.jl) | Stochastic calculus | Brownian motion, quadratic variation, Itô correction, geometric growth, mean reversion and jumps |
| [15_advanced_derivatives.jl](notebooks/15_advanced_derivatives.jl) | Pricing methods | Lattice and finite differences, American exercise, Asian and barrier options |
| [16_volatility_trading.jl](notebooks/16_volatility_trading.jl) | Volatility | Heston paths, variance trade P&L and SABR smiles |
| [17_factor_investing.jl](notebooks/17_factor_investing.jl) | Factor investing | Market and three-factor regressions, alpha, attribution and residuals |
| [18_advanced_fixed_income.jl](notebooks/18_advanced_fixed_income.jl) | Interest rates | Forward rates, swaps, caps, floors, swaptions and rate shocks |
| [19_credit_risk.jl](notebooks/19_credit_risk.jl) | Credit risk | Survival probabilities, recovery, CDS pricing and firm value |
| [20_algorithmic_trading.jl](notebooks/20_algorithmic_trading.jl) | Trading rules | Cointegration, spread signals, execution delay and turnover |
| [21_market_microstructure.jl](notebooks/21_market_microstructure.jl) | Execution | Participation, VWAP, timing, bid-ask spread and market impact |
| [22_advanced_machine_learning.jl](notebooks/22_advanced_machine_learning.jl) | Tree models | Random forests, boosting, chronological folds and feature importance |
| [23_alternative_investments.jl](notebooks/23_alternative_investments.jl) | Alternatives | Private equity cash flows, IRR, public equivalents, property and commodity examples |
| [24_asset_liability_management.jl](notebooks/24_asset_liability_management.jl) | Liabilities | Discounting obligations, matching cash flows, duration hedges and twists |
| [25_enterprise_risk.jl](notebooks/25_enterprise_risk.jl) | Enterprise stress | Eight crises, rate and spread shocks, forced sales, operations and reverse stress |
| [26_bayesian_portfolios.jl](notebooks/26_bayesian_portfolios.jl) | Bayesian allocation | Black–Litterman priors, confidence, views and portfolio weights |
| [27_extreme_values_copulas.jl](notebooks/27_extreme_values_copulas.jl) | Dependence | Threshold losses, generalized Pareto tails and correlated defaults |
| [28_regimes.jl](notebooks/28_regimes.jl) | Regimes | Hidden states, Bayesian filtering and lagged exposure |
| [29_validation.jl](notebooks/29_validation.jl) | Research validation | Data vintages, historical membership, rule selection and joint bootstrap |
| [30_committee.jl](notebooks/30_committee.jl) | Final investment decision | Policy and defensive portfolios, P&L reconciliation and mandate review |

Shared settings are in [common.jl](common.jl). Chapter 06 reads the features exported by 03. Chapters 05 and 07 share an option snapshot. Chapters 12 and 13 share SPX and VIX3M history. Chapter 13 combines the code from 10–12. The [strategy lab](docs/STRATEGIES.md) extends the derivatives chapters with 29 structures, including calendars, ratio spreads and two-asset dispersion.

## Setup

1. Install [Julia](https://julialang.org/downloads/). The code was written on Julia 1.12.
2. Install the packages once. This installs the exact versions recorded in [Manifest.toml](Manifest.toml) into the folder's own environment ([Project.toml](Project.toml)), so your global Julia environment is left alone:

   ```bash
   julia setup.jl
   ```

3. Run a chapter. The best way is to open the repository folder in VS Code with the [Julia extension](https://www.julia-vscode.org/), which picks up the folder's environment (check the Julia env in the status bar). Then open a chapter and run it cell by cell: cells are separated by `##`, and shift+enter runs one. Each cell's last plot or table appears in the plot pane or REPL.

   You can also run a whole file from the terminal, but the plots won't appear. Run it from the repository folder, where `--project` tells Julia to use the folder's environment:

   ```bash
   julia --project notebooks/01_data.jl
   ```

No API keys are needed. Prices and option chains come from Yahoo Finance via [YFinance.jl](https://github.com/eohne/YFinance.jl), and economic data comes from [FRED](https://fred.stlouisfed.org/)'s public CSV downloads.

## Run a group of chapters

Run these commands from the project root after setup. The runner gives each chapter its own Julia namespace so teaching variables do not conflict.

```bash
julia --project=. run.jl                # chapters 09-13
julia --project=. labs.jl               # check the most recent results for 09-13
julia --project=. run.jl 10 11 12 13    # choose the chapters and their order
julia --project=. run.jl --all          # all 30 chapters and option strategies
julia --project=. run.jl --strategies   # strategy library and factsheets only
julia --project=. run.jl 25 28 29 30    # selected advanced chapters
julia --project=. test/runtests.jl      # offline tests using synthetic inputs
```

Add `--quick` to `--all` or `--strategies` to use 2,000 simulation draws per option strategy. Chapter calculations are unchanged. Use `julia --project=. labs.jl` to check existing results without replacing them.

## Reports and audit files

Every chapter can generate a PDF. Main outputs are in `output/pdf/`, `output/lessons/`, `output/strategies/` and `data/`. The offline edition has its own `output/offline/` tree. The input snapshot and the report run may have different dates. These outputs stay local and are ignored by Git. The group runner snapshots code, inputs, settings and generated results under `runs/` in the active output directory.

| Chapter | PDF | What to inspect alongside it |
| --- | --- | --- |
| 09 | `09-portfolio-insurance.pdf` | `output/lessons/09/table.csv`, `curve.csv` and `meta.csv` |
| 10 | `10-walk-forward.pdf` | `walk_forward.csv`, `walk_forward_summary.csv`, `walk_forward_attribution.csv`, `walk_forward_costs.csv` |
| 11 | `11-fixed-income.pdf` | `11_cash_flows.csv`, `11_curve.csv`, `11_key_rates.csv`, `11_hedge_cases.csv`, `11_credit.csv` |
| 12 | `12-dynamic-hedging.pdf` | `12_daily_attribution.csv` for the 2020 example, `12_periods.csv` and `12_scores.csv` for all periods |
| 13 | `13-multi-asset.pdf` | `13_daily_ledger.csv`, `13_holdings.csv`, `13_performance.csv`, `13_attribution.csv`, `13_stresses.csv` |

Chapter 09 compares the net profit or loss on the same number of shares with and without options. Check the slope of each line below the put strike and above the call strike. Use `output/lessons/09/curve.csv` for the full set of terminal prices.

### PDF setup

Install the optional PDF dependency once in the repository root. In PowerShell, run

```powershell
python -m venv .venv
.venv\Scripts\python.exe -m pip install -r reports/requirements.txt
```

On macOS or Linux, use `python3 -m venv .venv` and `.venv/bin/python -m pip install -r reports/requirements.txt`. To select another interpreter with the PDF dependencies, set `FINANCE_PYTHON` to its executable path.

Run `julia --project=. run.jl 9` to create the portfolio insurance report or `julia --project=. run.jl --all` to build the complete course. Set `FINANCE_PDF=0` to skip PDF generation. Test the renderers with `.venv\Scripts\python.exe -m unittest discover -s reports`.

## Reusing the calculations

The [source directory](src/) separates financial calculations from plotting and narration. [Strategies](src/Strategies.jl) prices the positions in Chapter 09. [Backtesting](src/Backtesting.jl) accepts a function of trailing simple returns. [FixedIncome](src/FixedIncome.jl) uses semiannual cash flows. [DynamicHedging](src/DynamicHedging.jl) supplies put marks and a self-financing hedge ledger. [MultiAsset](src/MultiAsset.jl) uses that pricing module for the funded overlay. [MarketData](src/MarketData.jl) reads settings from `common.jl`, which also exposes the [risk functions](src/Risk.jl).

The time series are historical observations. Option marks in the replays are modeled. Chapter 11 interpolates illustrative par rates between two Treasury observations. Chapter 13 uses example bullet bonds to approximate ETF shocks. Its 60/40 benchmark is SPY and IEF. The asset mix, stress sizes, costs and risk limits are teaching assumptions, with no assigned probabilities or suitability claims.

## Data and caching

Downloads are cached as CSV files in `data/`, which is not committed: every file in it is regenerated by running the chapters. Each `load_*` function reads its cached file if one exists. To download fresh data, pass `refresh = true`, or delete the file.

For the bond ETF examples, edit `TICKERS`, `START` and `STOP` in [common.jl](common.jl), then refresh the cached files. The capstone has its own ordered universe and corresponding policy weights. Call `load_asset_panel(universe; refresh = true)` to refresh its ETF data. Use `load_spx_history(; refresh = true)` for index history and `load_options_data(; refresh = true)` for the ETF option snapshot used in Chapters 05 and 07. Rerun the dependent cells after a refresh.

- **Option chains are a snapshot.** `options.csv` records the moment it was downloaded in its `asof` column, so refresh it to see today's market.

## Notes

- [archive/yahoo_finance_original.jl](archive/yahoo_finance_original.jl) is the original single-file exploration that the chapters grew out of. It's kept for reference and isn't maintained.
- **`UndefVarError` with an "ambiguity" hint, or a `MethodError` right after installing a package:** restart the Julia REPL. The session may still have an old package version loaded, or two loaded packages may export the same name.
- **`401 Unauthorized` ("Invalid Crumb") when downloading option chains:** YFinance is older than 0.1.15, which Yahoo no longer accepts. Use the folder's environment, which pins 0.1.15.

## License

[MIT](LICENSE): free to use, copy and modify, including commercially, as long as the copyright notice is kept.
