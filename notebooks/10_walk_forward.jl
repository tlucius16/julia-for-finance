# 10 — Walk-forward portfolios
# Compare repeated portfolio decisions after execution delays and trading costs.

include(joinpath(@__DIR__, "..", "common.jl"))
if !isdefined(@__MODULE__, :Backtesting)
    include(joinpath(@__DIR__, "..", "src", "Backtesting.jl"))
end
using .Backtesting

## 1. What could we know when we made a decision?
# A signal at close t trades at close t+1. The old holdings earn the
# intervening return. Convert log returns to simple returns before weighting.

(; R, X, tick) = load_returns()
save_output(R, "returns")
sessions = Date.(R.timestamp)
asset_returns = expm1.(X)
settings = (lookback = 252, frequency = :monthly, cap = 0.40,
            cost_bps = 1.0, slippage_bps = 2.0)

## 2. Four rules, one trading calendar
# The equal-weight benchmark pays the same trading costs. Minimum variance
# uses the cap during optimization. Risk parity targets equal contributions
# w[i] * (Σw)[i] before the cap. Both shrink the sample covariance toward
# average variance times the identity. Momentum skips recent sessions.

rules = ["Equal"      => equal_weight,
         "Min var"    => (h -> min_variance(h; cap = settings.cap)),
         "Risk parity" => Backtesting.risk_parity,
         "Momentum"   => (h -> momentum(h; k = 3, window = 126, skip = 21))]
books = [walk_forward(sessions, asset_returns, rule; settings...) for (_, rule) in rules]
labels10 = first.(rules)
benchmark = first(books)
rotation = last(books)

## 3. Audit an order from signal to execution
# A pair of 50-cent holdings drifting to 60 and 50 cents requires selling
# and buying 5 cents to restore equal weights. One-way turnover is 5/110,
# but both sides incur fees on 10/110. The opening purchase starts from cash.
# Costs use pre-fee trade sizes at the close. There is no terminal sale.

function daily_ledger(name, book, tick)
    df = DataFrame(strategy = name, date = book.dates, signal_date = book.signal_dates,
                   rebalance = book.rebalance, gross = book.gross, turnover = book.turnover,
                   traded = book.traded, commission = book.fees, slippage = book.slippage,
                   costs = book.costs, net = book.net, nav = book.nav, drawdown = book.drawdown,
                   forecast_var95 = book.forecast_var, breach = book.breach)
    for (j, ticker) in enumerate(tick)
        df[!, "start_" * ticker] = book.start_weights[:, j]
        df[!, "close_" * ticker] = book.weights[:, j]
        df[!, "contribution_" * ticker] = book.contributions[:, j]
    end
    df
end

ledger = vcat([daily_ledger(name, b, tick) for (name, b) in zip(labels10, books)]...)
save_output(ledger, "walk_forward")
first(ledger[(ledger.strategy .== "Momentum") .& ledger.rebalance,
             [:signal_date, :date, :turnover, :traded, :costs, :nav]], 5)

## 4. Did added risk or trading buy anything?
# Drawdown includes the initial dollar as a peak. Sharpe uses a zero
# cash hurdle. Information ratio divides annualized mean active return
# by tracking error and is undefined for the benchmark against itself.

stats10 = DataFrame([(strategy = name, performance(b; benchmark, rf = 0.0)...)
                     for (name, b) in zip(labels10, books)])
save_output(stats10, "walk_forward_summary")
select(stats10, :strategy, :cagr, :volatility, :max_drawdown, :sharpe, :information_ratio)

## Wealth and drawdown

wealth10 = DataFrame(Date = benchmark.dates)
p_wealth = plot(ylabel = "Value of USD 1", title = "After fees and slippage", legend = :topleft)
p_loss = plot(ylabel = "Drawdown (%)", legend = false)
for (name, b) in zip(labels10, books)
    wealth10[!, name] = b.nav
    plot!(p_wealth, b.dates, b.nav, lw = 1.8, label = name)
    plot!(p_loss, b.dates, 100 .* b.drawdown, lw = 1.5, label = name)
end
plot(p_wealth, p_loss, layout = (2, 1), link = :x, size = (900, 650))

## 5. Check the risk forecasts against the losses
# Opening positions applied to trailing returns give a gross loss forecast.
# Skip the entry day with no risky holdings. Summary VaR and ES include costs.

hits10 = collect(skipmissing(rotation.breach))
kupiec(hits10, 0.95)
##
plot(rotation.dates[2:end], 100 .* rotation.gross[2:end], color = :gray, alpha = 0.5,
     label = "Gross return", title = "Momentum risk forecast", ylabel = "Daily return (%)")
plot!(rotation.dates[2:end], -100 .* rotation.forecast_var[2:end], label = "5th percentile", lw = 1.5)
scatter!(rotation.dates[2:end][hits10], 100 .* rotation.gross[2:end][hits10],
         label = "Breach", color = :red, ms = 2)

## 6. Which positions earned each dollar?
# Weight each day's contributions by opening wealth to reconcile terminal profit.

function profit_breakdown(name, book, tick)
    a = Backtesting.attribution(book)
    @assert isapprox(a.total, last(book.nav) - 1; atol = 1e-10)
    DataFrame(strategy = name, source = [tick; "Trading costs"; "Total"],
              profit_per_dollar = [a.assets; a.costs; a.total])
end

profit10 = vcat([profit_breakdown(name, b, tick) for (name, b) in zip(labels10, books)]...)
save_output(profit10, "walk_forward_attribution")
unstack(profit10, :source, :strategy, :profit_per_dollar)

## 7. What if fills cost more?
# Signals and fractional positions are independent of fees. Repricing
# the same trades captures the effect of fees on future invested wealth.

function repriced_wealth(book, bp)
    prod((1 .+ book.gross) .* (1 .- book.traded .* (bp / 1e4)))
end

base_bp = settings.cost_bps + settings.slippage_bps
@assert all(repriced_wealth(b, base_bp) ≈ last(b.nav) for b in books)
cost_test = DataFrame(strategy = labels10, turnover_per_year = stats10.annual_turnover,
                      free = repriced_wealth.(books, 0), base = repriced_wealth.(books, base_bp),
                      stressed = repriced_wealth.(books, 10))
save_output(cost_test, "walk_forward_costs")
cost_test

## Exercises
# Rebuild pre-trade weights, turnover and net return for a rebalance in
# walk_forward.csv. Compare frequencies over identical dates with a fixed
# turnover budget. Reserve a new period before changing rule parameters.
# The surviving ETF universe, fractional shares and fixed spreads limit
# how closely this exercise represents live execution.

## Review and trading costs

pct10(x) = string(round(100 * x, digits = 2), "%")
drivers10 = unstack(profit10, :source, :strategy, :profit_per_dollar)
for name in labels10
    drivers10[!, name] = round.(100 .* drivers10[!, name], digits = 2)
end
fills10 = DataFrame(Rule = labels10, Free = round.(cost_test.free, digits = 4),
                    Base = round.(cost_test.base, digits = 4),
                    Stressed = round.(cost_test.stressed, digits = 4),
                    Annual_turnover = pct10.(cost_test.turnover_per_year))
report10 = DataFrame(Rule = labels10, CAGR = pct10.(stats10.cagr),
                     Vol = pct10.(stats10.volatility), Drawdown = pct10.(stats10.max_drawdown),
                     Turnover = pct10.(stats10.annual_turnover),
                     Breaches = pct10.(stats10.breach_rate))
chapter_report("10-walk-forward", "Walk-forward portfolios";
    subtitle = "$(length(tick)) bond ETFs | $(first(benchmark.dates)) to $(last(benchmark.dates)) | $(count(benchmark.rebalance)) scheduled allocations",
    takeaway = "Momentum grew at $(pct10(last(stats10.cagr))) a year versus $(pct10(first(stats10.cagr))) for equal weight. Their worst drawdowns were $(pct10(last(stats10.max_drawdown))) and $(pct10(first(stats10.max_drawdown))).",
    chart_title = "Value of USD 1 after trading costs", chart = wealth10,
    table_title = "Annual growth, volatility and turnover, worst drawdown and daily VaR breaches",
    table = report10,
    appendix = (heading = "Where the returns came from",
        intro = "Each column starts with USD 100 on $(first(benchmark.dates)). Each fund earns its opening weight times its return times opening wealth. " *
                "The rows sum to profit through $(last(benchmark.dates)), subject to rounding.",
        first_title = "Cumulative profit per USD 100 invested", first_table = drivers10,
        second_title = "Ending wealth per dollar at three trading costs", second_table = fills10,
        conclusion = "Free, base and stressed trades cost 0, $(base_bp) and 10 bp per side. " *
                     "The second table compounds the same positions under each assumption. " *
                     "The difference in final wealth includes the gains or losses on money that would have been spent on fees."),
    notes = ["Fit on $(settings.lookback) sessions. Trade at the next close, then $(settings.frequency). Targets are capped at $(pct10(settings.cap)). Each buy and sale costs $(base_bp) bp.",
             "Turnover includes initial purchases. Breaches count losses beyond the prior 95% historical VaR on invested days, before trading costs.",
             "At 10 bp per side, momentum ends at USD $(round(last(cost_test.stressed), digits = 3)) per dollar. Fixed spreads and a surviving ETF universe limit this comparison."])
