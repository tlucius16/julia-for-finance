# 29. Can selecting a winner from a group create spurious skill?
include(joinpath(@__DIR__,"..","course","lesson.jl"))
isdefined(@__MODULE__, :Scenarios) || include(joinpath(@__DIR__,"..","src","Scenarios.jl"))
using .Scenarios

## 1. Revisions and membership. A later release must never overwrite a prior signal.
releases29=[(period=Date(2020,1),published=Date(2020,2,5),value=1.1),
            (period=Date(2020,1),published=Date(2020,3,5),value=0.7)]
roster29=[(id="Delisted",entered=Date(2019),left=Date(2021)),
          (id="New listing",entered=Date(2021),left=Date(2030))]
cut29=Date(2020,2,15)
@assert only(vintage(releases29,cut29)).value==1.1
@assert members(roster29,cut29)==["Delisted"]
## 2. Reserve a holdout for fixed rules and evaluate adaptive choices separately
demo29=tournament()
holdout29, lookback29 = 252, 252
dev29=demo29.R[1:end-holdout29,:]
final29=demo29.R[end-holdout29+1:end,:]
audit29=block_check(dev29)
rolling29=rolling_selection(demo29.R; lookback=lookback29)
@assert length(rolling29.output)==length(demo29.r)-lookback29
println("Family-wise p-value = ",audit29.p,". Fixed-rule interval = ",audit29.interval)
table29=DataFrame(Lookback=demo29.windows,Fit_bp=1e4vec(mean(dev29,dims=1)),
    Holdout_bp=1e4vec(mean(final29,dims=1)),Selections=[count(==(i),rolling29.selected) for i in axes(dev29,2)])
lesson(29,table29,DataFrame(Session=1:length(rolling29.output),
    Adaptive=cumprod(1 .+ rolling29.output),Equal_rules=cumprod(1 .+ vec(mean(demo29.R[lookback29+1:end,:],dims=2)))))
