include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :ResearchCourse)
    include(joinpath(@__DIR__, "..", "src", "ResearchCourse.jl"))
end
using .ResearchCourse

## 23. A private equity commitment and the cash to support it
# Annual investor flows in millions. Unrealized NAV cannot pay capital calls.
commitment23 = 12.0
calls23 = [3.0, 2.5, 2.0, 1.5, 1.0, 0, 0, 0, 0]
paid23 = [0.0, 0, 0, 0.5, 1.0, 2.0, 3.5, 4.5, 2.5]
nav23 = 3.0
index23 = 100 .* cumprod([1.0, 1.12, 0.82, 1.26, 1.09, 1.04, 1.17, 0.95, 1.11])
base23 = private_equity(calls23, paid23, nav23, index23)
@assert base23.tvpi ≈ base23.dpi + base23.rvpi
println("Uncalled commitment = ", commitment23-sum(calls23), " million. Peak net cash need = ",
        base23.peak, " million.")

## Stress the valuation and the timing of exits independently
# Extend the public benchmark through the delayed exit. Keep call dates fixed.
delay23, growth23, haircut23 = 2, 0.07, 0.40
calls_late23 = [calls23; zeros(delay23)]
paid_late23 = [zeros(delay23); paid23]
late23 = private_equity(calls_late23, paid_late23, nav23,
                        [index23; index23[end] .* (1 + growth23) .^ (1:delay23)])
cases23 = ["Base" => base23,
           "NAV -$(round(Int, 100haircut23))%" => private_equity(calls23, paid23, (1-haircut23)*nav23, index23),
           "Delay $(delay23)y" => late23]
table = DataFrame([(; Scenario=name, TVPI=round(r.tvpi; digits=2), IRR_pct=round(100*r.irr; digits=2),
                    KS_PME=round(r.pme; digits=3), Need_m=round(r.peak; digits=2))
                   for (name, r) in cases23])
# Distributions can immediately fund other calls.
curve = DataFrame(Year = 0:length(calls_late23)-1,
                  Calls_m = cumsum(calls_late23),
                  Paid_m = cumsum([paid23; zeros(delay23)]),
                  Late_m = cumsum(paid_late23))

## Real assets. What happens if the valuation multiple or futures basis changes?
# Net operating income is annual USD millions. The approximation ignores debt.
cap_rates23 = [0.045, 0.05, 0.055, 0.06]
income23, base_cap23 = 0.6, 0.05
property23 = DataFrame(Cap_rate=cap_rates23, Value_m=income23 ./ cap_rates23)
property23.Change = property23.Value_m ./ (income23/base_cap23) .- 1
@assert property23.Value_m .* cap_rates23 ≈ fill(income23, length(cap_rates23))
property23

## Hold a long futures contract to delivery, ignoring collateral interest.
futures23 = DataFrame(Open=[98.,100.,102.], Final_spot=100.)
futures23.PnL_per_unit = futures23.Final_spot .- futures23.Open
@assert futures23.Open .+ futures23.PnL_per_unit ≈ futures23.Final_spot
futures23

lesson(23, table, curve)
