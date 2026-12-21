include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :PricingCourse)
    include(joinpath(@__DIR__, "..", "src", "PricingCourse.jl"))
end
using .PricingCourse

## 19. How much can a lender lose and what does protection cost?
# One-year expected loss uses physical default probability without discounting.
ead19, pd19, recovery19 = 1_000_000.0, 0.02, 0.40
expected_loss(pd19, 1 - recovery19, ead19)

## Infer a flat hazard from the annual CDS spread paid quarterly
spread19, rate19, years19 = 0.012, 0.03, 5
function quote19(recovery)
    h = implied_hazard(spread19, recovery, rate19, years19)
    x = cds_legs(h, recovery, rate19, years19)
    @assert isapprox(spread19 * x.annuity, x.protection, atol = 1e-12)
    (; Recovery = "$(round(Int, 100recovery))%", HazardPct = round(100h, digits = 3),
       PDpct = round(100x.pd, digits = 2), PremiumPV = round(ead19 * spread19 * x.annuity),
       CoverPV = round(ead19 * x.protection))
end
table = DataFrame(quote19.([0.0, 0.20, 0.40, 0.60, 0.80]))
rename!(table, :PDpct => Symbol("PD", years19, "pct"))
table

## How much does the recovery assumption change the inferred default curve?
# These are cumulative pricing probabilities in percent, under a fixed CDS quote.
times19 = collect(0.0:0.1:years19)
function cumulative19(recovery)
    h = implied_hazard(spread19, recovery, rate19, years19)
    -100 .* expm1.(-h .* times19)
end
curve = DataFrame(Years = times19, R20 = cumulative19(0.20), R40 = cumulative19(0.40), R60 = cumulative19(0.60))
curve[1:10:end, :]

## Merton's model of the balance sheet
# Equity is a call on the firm's assets. Use physical drift for default forecasts.
assets19, face19 = 130.0, 100.0
function firm19(vol)
    x = structural_credit(assets19, face19, years19, rate19, vol; drift = 0.07)
    @assert x.equity + x.debt ≈ assets19
    (; vol, x.equity, x.debt, x.physical_pd, x.pricing_pd, spread_bp = 10_000x.debt_spread)
end
DataFrame(firm19.([0.15, 0.20, 0.25, 0.30, 0.35]))

lesson(19, table, curve)
