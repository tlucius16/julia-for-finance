include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :PricingCourse)
    include(joinpath(@__DIR__, "..", "src", "PricingCourse.jl"))
end
using .PricingCourse

## 24. Can the pension fund make each payment?
# Benefits in USD millions. The zero-coupon curve uses continuous compounding.
times24 = [2.0, 4.0, 7.0, 10.0, 12.0]
liabilities24 = [0.0, 3.0, 4.0, 5.0, 0.0]
rates24 = fill(0.04, length(times24))
l24 = cashflow_risk(times24, liabilities24, rates24)
l24

## Match the market value and sensitivity with two bonds
# The two bond maturities must bracket liability duration.
plan24 = immunize(times24, liabilities24, rates24, 1, lastindex(times24))
assets24 = plan24.assets
a24 = cashflow_risk(times24, assets24, rates24)
@assert isapprox(a24.pv, l24.pv) && isapprox(a24.dv01, l24.dv01)
@assert plan24.convexity_gap > 0
(; plan24.weight, short_face = first(assets24), long_face = last(assets24), plan24.convexity_gap)

## Revalue the fixed holdings. Never resize them after seeing the shock.
short24 = [l24.pv * exp(rates24[1] * times24[1]); zeros(length(times24) - 1)]
twist24 = 2 .* (times24 .- first(times24)) ./ (last(times24)-first(times24)) .- 1
function surplus24(assets, shift_bp, twist_bp = 0)
    curve = rates24 .+ (shift_bp .+ twist_bp .* twist24) ./ 10_000
    1000 * (cashflow_risk(times24, assets, curve).pv - cashflow_risk(times24, liabilities24, curve).pv)
end
function scenario24(name, shift, twist)
    values = [surplus24(x, shift, twist) for x in (short24, assets24, liabilities24)]
    (; Shock = name, Short = round(values[1], digits = 2), Barbell = round(values[2], digits = 2),
       Exact = round(values[3], digits = 2))
end
table = DataFrame([scenario24("Base", 0, 0), scenario24("Down 100 bp", -100, 0),
                   scenario24("Up 100 bp", 100, 0), scenario24("Steeper", 0, 50),
                   scenario24("Flatter", 0, -50)])
table

## A parallel shock and a twist can happen together
# Barbell surplus in USD thousands under parallel shifts with and without a twist.
shifts24 = collect(-200:10:200)
curve = DataFrame(ShiftBP = shifts24, Parallel = [surplus24(assets24, s) for s in shifts24],
                  Steeper = [surplus24(assets24, s, 50) for s in shifts24],
                  Flatter = [surplus24(assets24, s, -50) for s in shifts24])
curve[1:5:end, :]

## The treasury desk still needs cash on payment dates
# Without selling bonds or reinvesting early receipts the cash balance can go
# negative, even when both PV and interest sensitivity match perfectly.
DataFrame(Year = times24, Benefits = liabilities24, Receipts = assets24,
          Cash = cumsum(assets24 .- liabilities24))
(bridge_millions = funding_gap(assets24, liabilities24),
 exact_millions = funding_gap(liabilities24, liabilities24))

lesson(24, table, curve)
