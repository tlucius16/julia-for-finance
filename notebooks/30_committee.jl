# 30. Translate a decision into a trade, measure its costs and check a risk mandate.
include(joinpath(@__DIR__,"..","course","lesson.jl"))
isdefined(@__MODULE__, :Scenarios) || include(joinpath(@__DIR__,"..","src","Scenarios.jl"))
using .Scenarios

isdefined(@__MODULE__, :Backtesting) || include(joinpath(@__DIR__,"..","src","Backtesting.jl"))
using .Backtesting
## 1. Move equity exposure into cash at rebalance dates
rng30=Xoshiro(2030)
R30=randn(rng30,1500,4) .* [0.013 0.004 0.006 0.0] .+ [0.00035 0.00010 0.00015 0.00007]
R30[:,3] .+= 0.16 .* R30[:,1]
R30[750:810,1] .-= 0.004
days30=filter(d->dayofweek(d)<=5,collect(Date(2017):Day(1):Date(2024)))[axes(R30,1)]
policy30=[0.55,0.25,0.15,0.05]
function defensive30(history)
    p=last(regime_filter(history[:,1]; low=0.012,high=0.023))
    w=copy(policy30)
    shift=0.35p
    w[1]-=shift
    w[4]+=shift
    w
end
## 2. Compare executions under the same costs. Freeze holdings before stress.
windows30=crisis_windows()
capital30=100.0  # USD millions
books30=[walk_forward(days30,R30,rule;frequency=:monthly) for rule in (h->policy30,defensive30)]
mandate30=0.25
function review30(name,b)
    metrics=performance(b)
    loss=maximum(-stress(c;weights=b.weights[end,:]).total for c in windows30)
    @assert isapprox(Backtesting.attribution(b).total,last(b.nav)-1,atol=1e-10)
    (;Rule=name,End_USDm=capital30*last(b.nav),Drawdown_pct=100metrics.max_drawdown,
      Stress_pct=100loss,Decision=loss>mandate30 ? "Review" : "Within")
end
records30=DataFrame([review30(k,b) for (k,b) in zip(["Policy","Filtered"],books30)])
lesson(30,records30,DataFrame(Session=1:length(books30[1].nav),Policy=capital30*books30[1].nav,Filtered=capital30*books30[2].nav);
    source="Simulated USD millions | historical or proxy equity shocks, modeled bond losses")
