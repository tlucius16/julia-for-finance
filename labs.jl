# Run one cell at a time to try each exercise before reading the solution.

using CSV, DataFrames, Statistics

function results(name; folder=joinpath(@__DIR__, "data"))
    file = joinpath(folder, name * ".csv")
    isfile(file) || error("Missing $file. Run julia --project=. run.jl first.")
    CSV.read(file, DataFrame)
end

## 09. How much does the call reduce the cost of protection?
# Infer the net cost of each overlay at an unchanged stock price. What
# happens to the collar's P&L if the stock rises above the call strike?

## 09. Solution
# With both options out of the money, the difference from stock alone
# is the net opening cost. A negative cost indicates a credit.
positions = results("table"; folder=joinpath(@__DIR__, "output", "lessons", "09"))
flat = only(eachrow(positions[iszero.(positions.Stock), :]))
put_cost = -flat.Protective_put
collar_cost = -flat.Collar
@assert positions.Protective_put[1] ≈ positions.Protective_put[2]
@assert positions.Collar[1] ≈ positions.Collar[2]
@assert positions.Collar[end] ≈ positions.Collar[end-1]
println("09  Net cost in USD. Protective put ", round(put_cost, digits=2),
        ", collar ", round(collar_cost, digits=2),
        ", difference ", round(put_cost - collar_cost, digits=2), ".")

## 10. Can we recover a trade from its daily statement?
# Choose the second momentum allocation. Did it use any data from its
# execution day? Compute the trading charge per dollar of opening wealth.

## 10. Solution
# The signal precedes the trade. The old holdings earn today's return first.
# A dollar sold and reinvested counts as two dollars traded. Entering from
# cash is different, which is why this example skips the first allocation.
trades = results("walk_forward")
trade = trades[(trades.strategy .== "Momentum") .& trades.rebalance, :][2, :]
@assert trade.signal_date < trade.date
@assert trade.traded ≈ 2 * trade.turnover
@assert isapprox(trade.net, trade.gross - trade.commission - trade.slippage, atol=1e-12)
println("10  Signal on ", trade.signal_date, ", fill on ", trade.date,
        ", costs of ", round(1e4 * trade.costs, digits=3), " bp of opening wealth.")

## 11. Does a zero net DV01 hedge a five-year yield shock?
# Predict the change if just the five-year spot rate rises 50 bp.
# Compare the linear estimate with repricing both bonds.

## 11. Solution
# Positive DV01 means dollars lost per basis point. The offsetting short
# sits mostly at ten years, so the five-year exposure remains. Curvature
# explains why full repricing differs from the first-order estimate.
keys11 = results("11_key_rates")
shocks11 = results("11_hedge_cases")
@assert abs(sum(keys11.net_dv01)) < 1e-6
linear = -50 * only(keys11.net_dv01[keys11.year .== 5])
repriced = only(shocks11.Combined[shocks11.Move .== "5y +50 bp"])
println("11  Five-year shock in USD. Linear ", round(Int, linear),
        ", repriced ", repriced, ", difference ", round(Int, repriced - linear), ".")

## 12. Where did the largest daily loss come from?
# For the daily delta hedge, identify the largest loss and its largest
# negative driver. How much would be left unexplained without the residual?

## 12. Solution
# The daily ledger uses index points. Trading has a negative sign already.
# The residual measures the gap between the Greek approximation and the
# model revaluation. It is separate from both interest and execution costs.
daily = results("12_daily_attribution")
delta = daily[daily.strategy .== "Delta daily", :]
drivers = [:Delta, :Gamma, :Vega, :Theta, :Residual, :Interest, :Trading]
explained = vec(sum(Matrix(delta[:, drivers]), dims=2))
@assert maximum(abs.(delta.net .- explained)) < 1e-8
loss = delta[argmin(delta.net), :]
driver = argmin(k -> loss[k], drivers)
println("12  On ", loss.date, " the daily delta book earned ", round(loss.net, digits=2),
        " index points. Largest drag was ", driver, " at ", round(loss[driver], digits=2),
        ". Residual was ", round(loss.Residual, digits=2), ".")

## 13. Did the puts pay for themselves?
# Reconcile final wealth before comparing the two risk-managed portfolios.
# Express the wealth difference in millions and the drawdown difference
# in percentage points. Would the answer change under a different mandate?

## 13. Solution
# A put premium purchases an asset. Deducting premiums again from the
# marked portfolio would double-count the outlay. The final wealth gap
# also reflects returns on the money diverted from the underlying funds.
ledger = results("13_daily_ledger")
contributions = results("13_attribution")
review = results("13_performance")
initial = first(ledger.hedged) - first(ledger.core_pnl) - first(ledger.put_pnl) + first(ledger.option_slippage)
@assert isapprox(initial + sum(contributions.dollars), last(ledger.hedged), atol=0.01)
@assert isapprox(sum(ledger.put_pnl), sum(ledger.payoff) + last(ledger.put_mark) -
                 sum(ledger.premium), atol=0.01)
uncovered = only(eachrow(review[review.strategy .== "Risk limit", :]))
covered = only(eachrow(review[review.strategy .== "Risk + puts", :]))
println("13  Adding puts changed ending wealth by USD ",
        round(covered.end_millions - uncovered.end_millions, digits=2),
        " million and maximum drawdown by ",
        round(100 * (covered.drawdown - uncovered.drawdown), digits=2), " percentage points.")

# Discussion. Write a three-sentence committee note. Set a drawdown limit,
# compare the cost of reaching it to the unhedged portfolio, then name one
# reason why the historical result might fail to repeat.
