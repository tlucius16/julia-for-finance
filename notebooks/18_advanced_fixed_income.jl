include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :PricingCourse)
    include(joinpath(@__DIR__, "..", "src", "PricingCourse.jl"))
end
using .PricingCourse

## 18. Forward-starting interest rate hedges
# Compare a binding payer swap with the right to enter it at the first reset.
dates18 = collect(1.0:0.5:6.0)
zeros18 = 0.03 .+ 0.002 .* (dates18 .- 1)   # continuously compounded teaching curve
nominal18 = 10_000_000.0
vol18 = 0.20                               # lognormal swap rate volatility
strip18 = rate_strip(dates18, zeros18)
schedule18 = DataFrame(Reset = dates18[1:end-1], Pay = dates18[2:end],
    ForwardPct = 100 .* strip18.forward, DF = strip18.df[2:end],
    FloatPV = nominal18 .* strip18.df[2:end] .* strip18.accrual .* strip18.forward)
schedule18

## Fix the strike once, then reprice both contracts
# With one curve, the discounted floating coupons telescope. This shortcut
# stops working when the projection and discount curves move independently.
annuity18 = dot(strip18.accrual, strip18.df[2:end])
fixed18 = (first(strip18.df) - last(strip18.df)) / annuity18
@assert sum(schedule18.FloatPV) ≈ nominal18 * annuity18 * fixed18
function deal18(bp; basis = 0.0)
    rates = zeros18 .+ bp / 10_000
    swap_book(dates18, rates, fixed18; projection = rates .+ basis / 10_000,
              notional = nominal18, vol = vol18)
end
base18 = deal18(0)
@assert abs(base18.payer) < 1e-6
(base_fixed_pct = 100fixed18, annuity = annuity18, upfront_premium = base18.option)

## Scenario PV in dollars, excluding any premium already paid
function row18(name, bp, basis)
    x = deal18(bp; basis)
    (; Scenario = name, ParPct = round(100x.par, digits = 3), SwapUSD = round(x.payer),
       OptionUSD = round(x.option), TimeUSD = round(x.time_value))
end
table = DataFrame([row18("Down 100 bp", -100, 0), row18("Base", 0, 0),
                   row18("Up 100 bp", 100, 0), row18("Basis +30 bp", 0, 30)])
table

## Local sensitivities and the cost of retaining choice
up18, down18 = deal18(1), deal18(-1)
(swap_per_bp = (up18.payer - down18.payer)/2, option_per_bp = (up18.option - down18.option)/2)
shocks18 = collect(-150:5:150)
books18 = deal18.(shocks18)
curve = DataFrame(ShiftBP = shocks18, Swap = [x.payer / 1000 for x in books18],
                  Swaption = [x.option / 1000 for x in books18],
                  Intrinsic = [max(x.payer, 0) / 1000 for x in books18])
curve[1:10:end, :]

lesson(18, table, curve)
