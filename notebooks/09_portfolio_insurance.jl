include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
isdefined(@__MODULE__, :Strategies) || include(joinpath(@__DIR__, "..", "src", "Strategies.jl"))
using .Strategies

## 09. What does a floor on a stock position cost?
inputs09 = (underlying="XYZ", spot=100.0, multiplier=100, wing=0.05,
            days_to_expiry=45, volatility=0.20, rate=0.04, fee=0.65,
            simulations=10_000, seed=9)
insured09 = analyze_strategy(; strategy=:protective_put, inputs09...)
collar09 = analyze_strategy(; strategy=:collar, inputs09...)
collar09.legs

## Reconcile the option prices with the initial cost of each position
shares09 = inputs09.multiplier
spot09 = inputs09.spot
put09 = only(collar09.legs.strike[collar09.legs.kind .== "put"])
call09 = only(collar09.legs.strike[collar09.legs.kind .== "call"])
function option_cost09(trade)
    # Positive means cash paid for the options, including opening costs.
    net = only(trade.summary.entry_cost) - spot09 * shares09
    @assert isapprox(net, only(trade.summary.costs) - only(trade.summary.premium); atol=1e-8)
    net
end
put_cost09, collar_cost09 = option_cost09.((insured09, collar09))
(; put_cost09, collar_cost09)

## Compare profit at the same terminal stock price
function comparison09(prices)
    stock = shares09 .* (prices .- spot09)
    put = shares09 .* max.(put09 .- prices, 0)
    call = shares09 .* max.(prices .- call09, 0)
    DataFrame(Spot=prices, Stock=stock, Protective_put=stock .+ put .- put_cost09,
              Collar=stock .+ put .- call .- collar_cost09)
end

# Independently compare each piecewise payoff with the strategy engine.
@assert comparison09(insured09.curve.spot).Protective_put ≈ insured09.curve.pnl_expiry
@assert comparison09(collar09.curve.spot).Collar ≈ collar09.curve.pnl_expiry

## Check both strikes, a fall, a flat close and a rally
outer09 = max(0.20 * spot09, 1.5 * (spot09 - put09))
table09 = comparison09([spot09-outer09, put09, spot09, call09, spot09+outer09])
span09 = max(0.35 * spot09, outer09)
grid09 = sort!(unique([collect(range(spot09-span09, spot09+span09; length=141)); table09.Spot]))
curve09 = comparison09(grid09)
@assert minimum(curve09.Protective_put) ≈ -only(insured09.summary.max_loss)
@assert minimum(curve09.Collar) ≈ -only(collar09.summary.max_loss)
@assert maximum(curve09.Collar) ≈ only(collar09.summary.max_profit)

lesson(9, table09, curve09; source="European model | $(inputs09.days_to_expiry) days | put $put09, call $call09 | USD per $shares09 shares after opening costs")
