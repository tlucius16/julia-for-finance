# 28. How quickly can we detect an unobserved change in volatility?
include(joinpath(@__DIR__,"..","course","lesson.jl"))
isdefined(@__MODULE__, :Scenarios) || include(joinpath(@__DIR__,"..","src","Scenarios.jl"))
using .Scenarios

## 1. Hide the state from the filter. Reserve it for a diagnostic check.
rng28=Xoshiro(728)
truth28=[t in 60:85 || t in 155:199 for t in 1:252]
r28=randn(rng28,length(truth28)) .* ifelse.(truth28,0.025,0.008)
filter28=regime_filter(r28)
## 2. Yesterday's estimate may change today's exposure. Future estimates cannot.
exposure28=1 .- 0.75 .* [0;filter28[1:end-1]]
net28=exposure28 .* r28 .- 0.0003 .* abs.(diff([1;exposure28]))
table28=DataFrame(State=["Calm","Stress"],Days=[count(==(s),truth28) for s in (false,true)],
    Probability=[mean(filter28[truth28.==s]) for s in (false,true)],
    Exposure=[mean(exposure28[truth28.==s]) for s in (false,true)],
    Net_pct=[100sum(net28[truth28.==s]) for s in (false,true)])
@assert all(0 .<= filter28 .<= 1)
lesson(28,table28,DataFrame(Session=eachindex(r28),Posterior=filter28,Exposure=exposure28))
