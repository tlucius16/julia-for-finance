# 25. What would exhaust a loss budget?
include(joinpath(@__DIR__,"..","course","lesson.jl"))
isdefined(@__MODULE__, :Scenarios) || include(joinpath(@__DIR__,"..","src","Scenarios.jl"))
using .Scenarios

## 1. Reprice the portfolio under each conditional shock
windows25=crisis_windows()
weights25=[0.55,0.25,0.15,0.05]  # US equity, sovereign bonds, credit and bills
shocks25=DataFrame([(;c..., stress(c;weights=weights25)..., index_move=c.equity,
                       rate_bp=c.rates,spread_bp=c.spread) for c in windows25])
dir25=get(ENV,"FINANCE_DATA_DIR",joinpath(@__DIR__,"..","data"))
mkpath(dir25)
CSV.write(joinpath(dir25,"25_crises.csv"),shocks25)
@assert all(isapprox.(shocks25.total,shocks25.equity .+ shocks25.rates .+ shocks25.credit .+ shocks25.liquidity .+ shocks25.operations))
## 2. Scale all shocks together until the loss budget is exhausted
inflation25=only(c for c in windows25 if c.name=="Inflation")
pandemic25=only(c for c in windows25 if c.name=="Pandemic")
budget25=0.25
threshold25=reverse_stress(inflation25;loss=budget25,weights=weights25)
println("Inflation stress multiple for a ",100budget25,"% loss = ",threshold25)
scales25=0:0.05:3
results25=DataFrame(Event=shocks25.name,Equity_pct=100shocks25.equity,
                    Rates_pct=100shocks25.rates,Credit_pct=100shocks25.credit,Total_pct=100shocks25.total)
path25(c)=[100stress(c;weights=weights25,scale=x).total for x in scales25]
curve25=DataFrame(Multiple=scales25,Inflation_pct=path25(inflation25),Pandemic_pct=path25(pandemic25))
for (event, path) in ((inflation25,curve25.Inflation_pct), (pandemic25,curve25.Pandemic_pct))
    @assert path[findfirst(==(1),scales25)] ≈ only(results25.Total_pct[results25.Event .== event.name])
end
lesson(25,results25,curve25;source=all(c.source=="SPX closes" for c in windows25) ?
    "SPX close changes plus modeled bond, liquidity and operating losses" : "Includes proxy equity scenarios | see 25_crises.csv")
