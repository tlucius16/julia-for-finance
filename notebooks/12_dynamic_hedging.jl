# 12 — Dynamic option hedging and daily P&L attribution
# How much replication error do extra hedges remove after trading costs?

include(joinpath(@__DIR__, "..", "common.jl"))
if !isdefined(@__MODULE__, :DynamicHedging)
    include(joinpath(@__DIR__, "..", "src", "DynamicHedging.jl"))
end
using .DynamicHedging

## 1. What is observed and what is modelled?
# VIX3M sets one annual volatility for all strikes and maturities. This
# ignores skew and term structure. Prices and fills use model marks.
# Assume a tradable index tracker, fractional positions, zero dividends
# and identical borrowing and lending rates. Weekends count as one step.
# https://www.cboe.com/tradable_products/vix/term_structure

market12 = sort(load_spx_history(), :date)
market12.vol = market12.vix3m ./ 100
tenor12 = 63
terms12 = (rate = 0.03, spot_bps = 1.0, option_bps = 50.0)
rules12 = [(name = "No hedge",      strategy = :none,       every = 1),
           (name = "Delta daily",   strategy = :delta,      every = 1),
           (name = "Delta 5 days",  strategy = :delta,      every = 5),
           (name = "Delta + G",     strategy = :gamma,      every = 1),
           (name = "Delta + V",     strategy = :vega,       every = 1),
           (name = "Delta + G + V", strategy = :gamma_vega, every = 1)]

# Select a stress window in advance and use all complete windows for comparison.
start12 = findfirst(>=(Date(2020, 1, 1)), market12.date)
!isnothing(start12) && year(market12.date[start12]) == 2020 && start12 + tenor12 <= nrow(market12) ||
    error("The stress example needs a complete window starting in 2020")
stress12 = market12[start12:start12+tenor12, :]
strike12 = first(stress12.spx)       # fixed at the opening spot, even after a sell-off
put_greeks(strike12, strike12, tenor12/252, terms12.rate, first(stress12.vol))

## 2. Hedge one short put
# The tracker has unit delta and zero gamma and vega. Puts A and B
# have the same strike as the short put P but expire later. All Greeks
# below refer to one long instrument.
#   Gamma hedge alone      a = G_P/G_A, b = 0
#   Vega hedge alone       a = V_P/V_A, b = 0
#   Both together          a G_A + b G_B = G_P,   a V_A + b V_B = V_P
#   Finish with the index  units = delta_P - a delta_A - b delta_B
#
# In this model V = S² sigma T G. At one maturity, every option has the same
# vega/gamma ratio. Two different maturities give two independent controls.
# The joint solution is a = (G_P/G_A)(T_B-T_P)/(T_B-T_A) and
# b = (G_P/G_B)(T_P-T_A)/(T_B-T_A). Notice the short position in B.
# See the University of Minnesota's examples on pp. 35-36 of
# https://www-users.cse.umn.edu/~spirn/5076/Lecture3.pdf

function run_book12(path, rule)
    hedge_ledger(path.spx, path.vol; strategy = rule.strategy, every = rule.every, terms12...)
end
books12 = [DataFrame(run_book12(stress12, rule)) for rule in rules12]

# Post-trade exposures at inception. A one-point vol move means 20% to 21%, or 0.01.
opening12 = DataFrame([(hedge = rule.name, tracker = b.units[1], put_A = b.near[1], put_B = b.far[1],
                        delta = b.delta[1], gamma = b.gamma[1], vega_per_point = b.vega[1] / 100,
                        cash = b.cash[1]) for (rule, b) in zip(rules12, books12)])
opening12

## The cash account
# Mark the previous holdings and accrue interest before trading.
#   cash_today = cash_yesterday exp(r/252) - sum(change in units × price) - costs
#   equity     = cash + sum(units × price)
# The primary put settles at intrinsic value without a spread. Liquidating
# the other positions incurs costs. All figures are index points per put.

joint12 = books12[end]
cash12 = select(joint12, :day, :spot, :primary, :units, :near, :far, :cash, :cost, :equity)
insertcols!(cash12, 1, :date => stress12.date)
cash12[[1, 2, end-1, end], :]

## 3. Where did the money go?
# Approximate the change in yesterday's holdings using their net Greeks.
#   price change ≈ delta dS + ½ gamma dS² + vega dσ + theta/252
# Theta is annual. The residual captures higher-order and joint moves.
# Reconcile the decomposition independently to the cash ledger.

function attribution12(b)
    parts = DataFrame(Delta = b.delta_pnl, Gamma = b.gamma_pnl, Vega = b.vega_pnl,
                      Theta = b.theta_pnl, Residual = b.residual, Interest = b.interest,
                      Trading = -b.cost)
    explained = vec(sum(Matrix(parts), dims = 2))
    @assert maximum(abs.(explained .- b.pnl)) < 1e-8
    @assert isapprox(sum(explained), last(b.cash), atol = 1e-8)
    parts
end
parts12 = attribution12.(books12)

# Compare the same large down day across hedges. The date is selected for diagnosis
# after the replay. It never enters the trading rule.
shock12 = argmin(diff(log.(stress12.spx))) + 1
shock_table12 = reduce(vcat, [p[shock12:shock12, :] for p in parts12])
insertcols!(shock_table12, 1, :hedge => [rule.name for rule in rules12])
shock_table12.Net = [b.pnl[shock12] for b in books12]
(date = stress12.date[shock12], attribution = shock_table12)

## Chart the hedged books, after costs
# Scale by initial index notional because opening equity is near zero.

function paths12(dates, books)
    lines = DataFrame(Date = dates)
    for (rule, book) in zip(rules12[2:end], books[2:end])
        lines[!, rule.name] = book.equity .* (10_000 / book.spot[1])
    end
    lines
end
lines12 = paths12(stress12.date, books12)
plot(lines12.Date, Matrix(lines12[:, 2:end]), label = permutedims(names(lines12)[2:end]),
     lw = 2, title = "Short put from $(first(stress12.date)) to $(last(stress12.date))", ylabel = "Net P&L (bp)",
     legend = :bottomleft, size = (940, 460), left_margin = 5Plots.mm)

## Chart the sources of the daily delta hedge's P&L

bar(names(parts12[2]), vec(sum(Matrix(parts12[2]), dims = 1)), legend = false,
    color = "#2a78d6", lw = 0, ylabel = "Index points", title = "Delta daily, full period",
    size = (800, 400), left_margin = 5Plots.mm)
hline!([0], color = :black, lw = 0.5, label = "")

## 4. Cost and replication error over the full history
# Adjacent books share a close and no return interval. Drop the incomplete
# final window. Hedge sizes are independent of fees, so funding the costs
# until expiry recovers the difference from the same trades with free fills.

starts12 = 1:tenor12:(nrow(market12) - tenor12)
function period_result12(i, rule)
    path = market12[i:i+tenor12, :]
    rows = run_book12(path, rule)
    bp = 10_000 / first(path.spx)
    cost = bp * sum(x.cost * exp(terms12.rate * (tenor12 - x.day) / 252) for x in rows)
    net = bp * last(rows).cash
    (; hedge = rule.name, sale = first(path.date), expiry = last(path.date), net, cost,
       gross = net + cost, option_peak = maximum(abs(x.near) + abs(x.far) for x in rows))
end
periods12 = DataFrame([period_result12(i, rule) for rule in rules12 for i in starts12])

# RMS includes bias. Trading costs can lower RMS when they offset positive
# P&L. Check mean profit and tail loss alongside the replication error.
function score12(d)
    rms(x) = sqrt(mean(abs2, x))
    (Mean = mean(d.net), GrossRMS = rms(d.gross), NetRMS = rms(d.net),
     ES95 = hist_var_es(d.net).ES, Cost = mean(d.cost))
end
scores12 = combine(score12, groupby(periods12, :hedge, sort = false))
rename!(scores12, :hedge => "Hedge", :GrossRMS => "Gross RMS", :NetRMS => "Net RMS")
for c in names(scores12)[2:end]
    scores12[!, c] = round.(scores12[!, c], digits = 1)
end
scores12

## How much option inventory might we need?
# Near expiry, a small book may need large offsetting positions.

first(sort(periods12, :option_peak, rev = true), 5)

## Exercise
# Double both cost inputs. Compare the rerun with gross P&L minus twice
# the original funded costs. How does the hedge with the lowest net RMS
# compare on tail loss, peak inventory and funding needs?

dates12 = "$(first(periods12.sale)) to $(last(periods12.expiry))"
rms12 = scores12[!, "Net RMS"]
save_output(periods12, "12_periods")
save_output(scores12, "12_scores")
daily12 = reduce(vcat, [hcat(DataFrame(date = stress12.date, strategy = rule.name, net = b.pnl), parts)
                         for (b, rule, parts) in zip(books12, rules12, parts12)])
save_output(daily12, "12_daily_attribution")
drivers12 = DataFrame(Driver = [names(parts12[1]); "Net P&L"])
for (idx, label) in [(2,"Delta"), (3,"5-day delta"), (5,"Delta + V"), (6,"Delta + G + V")]
    effects = vec(sum(Matrix(parts12[idx]), dims = 1))
    drivers12[!, label] = round.([effects; sum(effects)] .* (1e4 / strike12), digits = 2)
end
inventory12 = DataFrame(Hedge = opening12.hedge,
                        Tracker = round.(opening12.tracker, digits = 3),
                        Put_A = round.(opening12.put_A, digits = 3),
                        Put_B = round.(opening12.put_B, digits = 3),
                        Vega_per_point = round.(opening12.vega_per_point, digits = 3))
chapter_report("12-dynamic-hedging", "Dynamic option hedging";
    subtitle = "SPX and VIX3M, $dates12 | $(length(starts12)) non-overlapping $tenor12-session periods",
    takeaway = "Net RMS error was $(rms12[2]) bp for daily delta hedging, $(rms12[3]) bp for five-day delta and $(rms12[6]) bp for daily delta, gamma and vega hedging.",
    chart_title = "Hedged P&L from $(first(stress12.date)) (bp of opening SPX notional)",
    chart = lines12,
    table_title = "Short put at expiry (bp of opening SPX notional)",
    table = scores12,
    appendix = (heading = "Where the hedge earned or lost money",
        intro = "One short put from $(first(stress12.date)) to $(last(stress12.date)). The first table adds daily contributions over the entire period. " *
                "One basis point equals 0.01% of opening index notional.",
        first_title = "Profit by driver, in basis points", first_table = drivers12,
        second_title = "Opening hedge units per short put", second_table = inventory12,
        conclusion = "A negative quantity is a short position. Vega per point measures index points for a one percentage point volatility rise. " *
                     "The residual captures price moves left unexplained by the Greeks. Trading includes opening, rebalancing and closing costs."),
    notes = ["G means gamma and V means vega. Hedge puts expire 21 and 63 sessions after the short put. Cash earns or pays $(round(100 * terms12.rate, digits=2))% with zero dividends.",
             "Historical closes feed model prices. VIX3M sets all vols. Costs are $(terms12.spot_bps) bp of tracker turnover and $(terms12.option_bps) bp of option premium traded.",
             "Lower RMS means closer replication. Cost includes financing to expiry. ES95 averages losses in the worst 5% of periods, a small sample."])
