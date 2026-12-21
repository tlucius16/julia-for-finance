# 13 — Investment committee review of a hypothetical portfolio
# Set the risk and liquidity limits before comparing the policies.

include(joinpath(@__DIR__, "..", "common.jl"))
for file in ("Backtesting", "FixedIncome", "DynamicHedging", "MultiAsset")
    isdefined(@__MODULE__, Symbol(file)) || include(joinpath(@__DIR__, "..", "src", "$file.jl"))
end
using .Backtesting, .FixedIncome, .DynamicHedging, .MultiAsset

## 1. Investment policy
# At scheduled trades the risk rule can transfer capital proportionally
# from the policy mix into bills. Weights drift between trades.
capital = 100e6
universe = ["SPY", "IEFA", "IEF", "LQD", "HYG", "GLD", "DBC", "VNQ", "BIL"]
asset_labels = ["US equities", "Developed ex-US", "Treasuries", "Corporate bonds",
                "High yield", "Gold", "Commodities", "US real estate", "T-bills"]
policy = [0.30, 0.15, 0.16, 0.10, 0.04, 0.07, 0.04, 0.06, 0.08]
benchmark_mix = [0.60, 0, 0.40, 0, 0, 0, 0, 0, 0]
mandate = (vol_limit = 0.10, max_shift = 0.25, drawdown_review = 0.15, cover = 0.50)
@assert sum(policy) ≈ 1 && all(>=(0), policy)
DataFrame(asset = asset_labels, ticker = universe, dollars = capital .* policy)

## 2. Align the inputs before forming returns
# The ETF series include distributions while SPX is a price index.
# Dividends, tracking and trading times leave basis risk in a SPY hedge.
panel = load_asset_panel(universe)
panel = sort!(innerjoin(panel, load_spx_history(), on = :date, validate = (true, true)), :date)
prices13 = Matrix{Float64}(panel[:, universe])
returns13 = prices13[2:end, :] ./ prices13[1:end-1, :] .- 1
dates13 = panel.date[2:end]
rules13 = (frequency = :quarterly, lookback = 252, cost_bps = 1.0, slippage_bps = 2.0)

## 3. Three portfolios with the same clock and execution costs
# The limit applies to estimated policy volatility in excess of bills.
# Realized volatility may exceed the limit between trades.
defensive(h) = risk_budget(h, policy; limit = mandate.vol_limit, max_shift = mandate.max_shift)
reference = walk_forward(dates13, returns13, h -> benchmark_mix; rules13...)
strategic = walk_forward(dates13, returns13, h -> policy; rules13...)
managed = walk_forward(dates13, returns13, defensive; rules13...)
days13 = managed.dates
market = panel[indexin(days13, panel.date), :]
@assert market.date == days13

## 4. Fund an SPX put overlay from the core
# Size each purchase at the prior close. Premium transfers capital to an
# option asset. The model omits extra ETF execution costs on these transfers.
overlay = protective_puts(managed, market.spx, market.vix3m ./ 100;
                          initial = capital, cover = mandate.cover, rate = 0.03, premium_bps = 50)
ledger13 = DataFrame(date = days13, reference = capital .* reference.nav,
                     strategic = capital .* strategic.nav, managed = capital .* managed.nav,
                     hedged = overlay.wealth, drawdown = overlay.drawdown, core = overlay.core,
                     contracts = overlay.qty, strike = overlay.strikes, remaining = overlay.remaining,
                     premium = overlay.premium, payoff = overlay.payoff, put_mark = overlay.mark,
                     core_pnl = overlay.core_pnl, put_pnl = overlay.option_pnl,
                     option_slippage = overlay.slippage, rebalance = managed.rebalance,
                     signal_date = managed.signal_dates,
                     etf_cost_bps = rules13.cost_bps + rules13.slippage_bps,
                     put_cover = mandate.cover)
for (j, ticker) in enumerate(universe)
    ledger13[!, ticker] = managed.weights[:, j] .* overlay.core
end
save_output(ledger13, "13_daily_ledger")
@assert isapprox(sum(overlay.option_pnl), sum(overlay.payoff) + last(overlay.mark) - sum(overlay.premium); atol = 0.01)

## 5. Performance, risk, and contribution to profit
# The drawdown threshold triggers review without changing historical trades.
strategies13 = ["60/40", "Policy", "Risk limit", "Risk + puts"]
books13 = [reference, strategic, managed, overlay]
function score13(name, book)
    r = book.net
    (; strategy = name, end_millions = capital * last(book.nav) / 1e6,
       cagr = last(book.nav)^(252 / length(r)) - 1, annual_vol = sqrt(252) * std(r),
       drawdown = -minimum(book.drawdown), es95 = hist_var_es(r).ES,
       tracking_error = sqrt(252) * std(r .- reference.net),
       days_beyond_limit = count(<(-mandate.drawdown_review), book.drawdown),
       drawdown_review = mandate.drawdown_review)
end
review = DataFrame([score13(k, b) for (k, b) in zip(strategies13, books13)])
save_output(review, "13_performance")
prior_core = [capital; overlay.core[1:end-1]]
profit = managed.contributions' * prior_core
contrib13 = DataFrame(source = [asset_labels; "ETF trading costs"; "Put P&L"; "Option slippage"],
                      dollars = [profit; -dot(managed.costs, prior_core); sum(overlay.option_pnl); -sum(overlay.slippage)])
@assert isapprox(sum(contrib13.dollars), last(overlay.wealth) - capital; atol = 0.01)
save_output(contrib13, "13_attribution")
review

## 6. What if markets jump at the last close?
# Reprice illustrative bonds for IEF, LQD and HYG. The Treasury inputs
# must be available at the review date. Corporate spreads are assumptions.
function closing_yield(id, date)
    d = load_fred(id)
    eligible = sort(d[d.date .<= date, :], :date)
    isempty(eligible) && error("No $id observation on or before $date")
    last(eligible.value) / 100
end
short13, long13 = [closing_yield(id, last(days13)) for id in ("DGS2", "DGS10")]
curve13 = bootstrap_par([short13 + (long13 - short13) * clamp((j/2 - 2) / 8, 0, 1) for j in 1:20]).spot
function bond_move(years, spread, dy, ds)
    b = CouponBond(0.05, 2 * years)
    spot_price(b, curve13 .+ dy; spread = spread + ds) / spot_price(b, curve13; spread) - 1
end

function stress13(name, us, intl, dy, ig, hy, gold, commodity, reit, dvol)
    moves = [us, intl, bond_move(7, 0.0, dy, 0.0), bond_move(9, 0.012, dy, ig),
             bond_move(4, 0.035, dy, hy), gold, commodity, reit, 0.0]
    result = overlay_stress(overlay, managed.weights[end, :], moves,
                            last(market.spx) * (1 + us), last(market.vix3m)/100 + dvol; rate_shift = dy)
    (; scenario = name, result..., pct_of_nav = 100 * result.total / last(overlay.wealth))
end
# All shocks are decimals. SPY and SPX receive the same equity shock.
stresses = DataFrame([
    stress13("Recession", -0.25, -0.28, -0.01, 0.015, 0.04, 0.08, -0.15, -0.22, 0.20),
    stress13("Inflation", -0.12, -0.10, 0.02, 0.005, 0.012, 0.05, 0.20, -0.20, 0.08),
    stress13("Credit squeeze", -0.10, -0.12, 0.0, 0.02, 0.06, 0.02, -0.10, -0.12, 0.12),
    stress13("Rally", 0.18, 0.16, 0.005, -0.003, -0.015, -0.04, 0.05, 0.12, -0.03)])
save_output(stresses, "13_stresses")
stresses

## 7. Decision record
wealth13 = DataFrame(Date = days13)
for (name, b) in zip(strategies13, books13)
    wealth13[!, name] = capital .* b.nav ./ 1e6
end
plot(days13, Matrix(wealth13[:, 2:end]), label = permutedims(strategies13),
     title = "Investment policy comparison", ylabel = "USD millions", legend = :topleft)
##
plot(days13, 100 .* hcat(managed.drawdown, overlay.drawdown),
     label = ["Risk limit" "Risk + puts"], ylabel = "Drawdown (%)")
hline!([-100 * mandate.drawdown_review], label = "Review threshold", linestyle = :dash)
##
pct13(x) = string(round(100x, digits = 2), "%")
mm13(x) = string(round(x / 1e6, digits = 2), "M")
report13 = DataFrame(Portfolio = strategies13, End_USDm = round.(review.end_millions, digits = 2),
                     CAGR = pct13.(review.cagr), Vol = pct13.(review.annual_vol),
                     Drawdown = pct13.(review.drawdown), Daily_ES95 = pct13.(review.es95))
worst = stresses[argmin(stresses.total), :]
holdings13 = DataFrame(Asset = asset_labels, Ticker = universe, Policy = pct13.(policy),
                      Final_core = pct13.(managed.weights[end, :]),
                      Value_USDm = round.(managed.weights[end, :] .* last(overlay.core) ./ 1e6, digits=2),
                      Profit_USDm = round.(profit ./ 1e6, digits=2))
cases13 = DataFrame(Shock = stresses.scenario, Core = round.(stresses.core_change ./ 1e6, digits=2),
                    Puts = round.(stresses.option_change ./ 1e6, digits=2),
                    Total = round.(stresses.total ./ 1e6, digits=2),
                    NAV_change = pct13.(stresses.pct_of_nav ./ 100))
save_output(holdings13, "13_holdings")
chapter_report("13-multi-asset", "Multi-asset portfolio review";
    subtitle = "USD $(mm13(capital)) mandate | $(length(universe)) ETFs | $(first(days13)) to $(last(days13)) | $(titlecase(string(rules13.frequency))) allocation",
    takeaway = "With puts, maximum drawdown was $(pct13(review.drawdown[4])) versus $(pct13(review.drawdown[3])) without. " *
               "Ending wealth was USD $(mm13(last(overlay.wealth))) versus USD $(mm13(capital * last(managed.nav))).",
    chart_title = "Portfolio value after costs (USD millions)", chart = wealth13,
    table_title = "Growth and downside risk", table = report13,
    appendix = (heading = "Holdings and stress tests",
        intro = "At $(last(days13)), the portfolio holds USD $(mm13(last(overlay.core))) in ETFs plus $(last(overlay.qty)) SPX puts struck at " *
                "$(round(Int,last(overlay.strikes))) with $(last(overlay.remaining)) sessions left. Profit is cumulative before ETF transaction costs.",
        first_title = "Policy targets and closing positions", first_table = holdings13,
        second_title = "Immediate change in market value (USD millions)", second_table = cases13,
        conclusion = "Over this sample, put P&L was USD $(mm13(sum(overlay.option_pnl))) before USD $(mm13(sum(overlay.slippage))) of option slippage. " *
                     "ETF trades cost USD $(mm13(dot(managed.costs, prior_core))). Each shock reprices the existing puts and bond proxies without trading. " *
                     "The scenarios have no assigned probabilities."),
    notes = ["Policy holds $(pct13(sum(policy[1:2]))) equities, $(pct13(sum(policy[3:5]))) bonds, $(pct13(sum(policy[6:8]))) real assets and $(pct13(policy[9])) bills. Risk above $(pct13(mandate.vol_limit)) shifts assets toward bills at a scheduled trade.",
             "The hedged portfolio spent $(review.days_beyond_limit[4]) days more than $(pct13(mandate.drawdown_review)) below its peak. Puts target $(pct13(mandate.cover)) of US equities. Daily ES95 averages the worst 5% of days.",
             "Largest modeled shock at the final close was $(worst.scenario) at USD $(mm13(worst.total)), including USD $(mm13(worst.option_change)) from puts. Bond and option marks are estimates."])

# Exercise. Vary put coverage and calculate the cost per point of drawdown avoided.
# Compare two stress periods, accounting for survivor bias and fixed trading spreads.
# Product references for the equity, gold and index option proxies
# https://www.ishares.com/us/products/244049/ishares-core-msci-eafe-etfz
# https://www.ssga.com/us/en/individual/etfs/spdr-gold-shares-gld
# https://www.cboe.com/tradable-products/sp-500/spx-options/spx-specifications/
