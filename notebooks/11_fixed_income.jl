# 11 — The price of a bond
# Can a short position in a longer bond hedge both parallel shifts and curve twists?

## 1. Draw the payment schedule
include(joinpath(@__DIR__, "..", "common.jl"))
if !isdefined(@__MODULE__, :FixedIncome)
    include(joinpath(@__DIR__, "..", "src", "FixedIncome.jl"))
end
using .FixedIncome

# A bullet bond returns principal at maturity. Use regular half-year periods,
# annual decimal yields and semiannual compounding. Ignore default and calls.
note5 = CouponBond(0.04, 10)
face_held = 1_000_000
units_held = face_held / note5.face
flows5 = bond_flows(note5)

# At yield y, discount each cash flow k by (1+y/2)^k.
example_yield = 0.05
schedule5 = DataFrame(years = flows5.periods ./ 2, cash = flows5.amount,
                      discount = (1 + example_yield/2) .^ (-flows5.periods))
schedule5.present_value = schedule5.cash .* schedule5.discount
@assert sum(schedule5.present_value) ≈ bond_quote(note5, example_yield).dirty
schedule5

## 2. What does a buyer pay between coupon dates?
# The buyer receives the next coupon and compensates the seller for accrued
# interest using actual elapsed days over actual days in the coupon period.
elapsed5 = coupon_elapsed(Date(2026, 1, 15), Date(2026, 4, 15), Date(2026, 7, 15))
between5 = CouponBond(note5.coupon, note5.periods; face = note5.face, elapsed = elapsed5)

# Discount payment k over k - elapsed periods. The clean quote equals
# the dirty settlement price less the elapsed fraction of a coupon.
invoice5 = bond_quote(between5, example_yield)

# Bisection recovers the unique yield because PV falls with yield.
# Realizing that yield assumes full payment and reinvestment at the same rate.
solved5 = yield_to_maturity(between5, invoice5.clean)
@assert isapprox(solved5, example_yield; atol = 1e-12)
(clean = invoice5.clean, accrued = invoice5.accrued, dirty = invoice5.dirty,
 settlement_dollars = units_held * invoice5.dirty, ytm_pct = 100 * solved5)

## 3. Build a curve from two public Treasury observations
# Return to a coupon date with zero accrued interest. Use only common
# observation dates. FRED reports both par yields as annual percentages.
fi_rates = innerjoin(rename(load_fred("DGS2"), :value => :two),
                     rename(load_fred("DGS10"), :value => :ten), on = :date)
isempty(fi_rates) && error("No shared DGS2/DGS10 observations in the selected period")
fi_date, fi_two, fi_ten = last(sort!(fi_rates, :date))

# Two par observations leave the shape between and beyond them unspecified.
tenors = collect(0.5:0.5:10)
par_rates = (fi_two .+ (fi_ten - fi_two) .* clamp.((tenors .- 2) ./ 8, 0, 1)) ./ 100

# A discount factor D[k] is today's price of 1 paid at period k. Set D[0] = 1.
# A par bond maturing at n pays coupon c = par[n]/2 on each unit of face.
#   1 = c × sum(D[1:n-1]) + (1+c) × D[n]
#   D[n] = (1 - c × sum(D[1:n-1])) / (1+c)
fi_curve = bootstrap_par(par_rates)
spots = fi_curve.spot

# Spot z[n] is the yield for one payment at n. Forward f[n] is the break-even
# rate over just the last half-year, implied today by two adjacent factors.
#   (1+z[n]/2)^n = 1/D[n]       1+f[n]/2 = D[n-1]/D[n]
# Forward rates describe prices today and need not predict future short rates.
curve_table = DataFrame(years = tenors, par_pct = 100 .* par_rates,
                        discount = fi_curve.discount, spot_pct = 100 .* spots,
                        forward_pct = 100 .* fi_curve.forward)
par_check = [spot_price(CouponBond(par_rates[i], i), spots) for i in eachindex(par_rates)]
@assert maximum(abs.(par_check .- 100)) < 1e-9
curve_table[[1, 4, 10, 14, 20], :]

##
plot(tenors, curve_table.par_pct, label = "Assumed par curve", lw = 2,
     title = "Two Treasury observations and the implied rates, $fi_date",
     xlabel = "Years to payment", ylabel = "Annual rate (%)", legend = :topleft)
plot!(tenors, curve_table.spot_pct, label = "Spot", lw = 2, ls = :dash)
plot!(tenors, curve_table.forward_pct, label = "Six-month forward ending here", lw = 2)
scatter!([2, 10], [fi_two, fi_ten], color = :black, label = "FRED observations")

## 4. Which price and yield belong to the client's note?
# Value each payment at its own spot rate. Then compress those prices into one
# equivalent YTM. The five-year par coupon and YTM can differ for a non-par bond.
price5 = spot_price(note5, spots)
ytm5 = yield_to_maturity(note5, price5)
risk5 = bond_quote(note5, ytm5)
@assert risk5.dirty ≈ price5
(date = fi_date, price_per_100 = price5, market_value = units_held * price5,
 ytm_pct = 100 * ytm5, par_pct = 100 * par_rates[10], spot_pct = 100 * spots[10])

## 5. How much does one basis point cost?
# Let P be full price, v[k] the PV of payment k, t[k] its time in years.
# Macaulay duration is the average wait, with more weight on larger PVs.
#   D_mac = sum(t[k] × v[k]) / P
# Modified duration measures the slope with respect to annual yield.
#   D_mod = -P'(y) / P = D_mac / (1+y/2)
#   DV01  = P × D_mod × 0.0001          positive dollars lost per bp, locally
# Curvature matters for larger changes. Differentiate the PVs a second time.
#   C = P''(y) / P = sum(k × (k+1) × v[k]) / (4 × P × (1+y/2)²)
#   change in P / P ≈ -D_mod × dy + 0.5 × C × dy²
# Use decimals for dy. A 100 bp increase adds 0.01 to a yield.
yield_bp = collect(-300:10:300)
dy5 = yield_bp .* 1e-4
exact5 = [bond_quote(note5, ytm5 + d).dirty for d in dy5]
linear5 = price5 .* (1 .- risk5.modified .* dy5)
quadratic5 = linear5 .+ 0.5 .* price5 .* risk5.convexity .* dy5.^2
loss100 = units_held * (price5 - bond_quote(note5, ytm5 + 0.01).dirty)
(macaulay_years = risk5.macaulay, modified_years = risk5.modified,
 convexity_years_squared = risk5.convexity, dv01_dollars = units_held * risk5.dv01,
 linear_loss_100bp = units_held * risk5.dv01 * 100, exact_loss_100bp = loss100)

##
plot(yield_bp, exact5, label = "Exact price", title = "Five-year note repriced at a new YTM",
     lw = 3, xlabel = "Yield change (bp)", ylabel = "Price per 100 face")
plot!(yield_bp, linear5, label = "Duration", ls = :dash, lw = 2)
plot!(yield_bp, quadratic5, label = "Duration + convexity", ls = :dot, lw = 2)

## 6. A hedge that fails when the curve bends
# Key shocks interpolate linearly between nodes with flat ends. Equal
# shocks at every key recover a parallel shift. Divide a key DV01 by
# 0.0001 × P to obtain the corresponding key rate duration.
fi_keys = [4, 10, 20]                     # indices count half-years
fi_weights = key_weights(length(spots), fi_keys)
note10 = CouponBond(0.05, 20)
keys5 = key_dv01(note5, spots, fi_keys)
keys10 = key_dv01(note10, spots, fi_keys)

# Match aggregate DV01. Offsetting key exposures can leave curve risk.
units_short = units_held * sum(keys5) / sum(keys10)
residual = units_held .* keys5 .- units_short .* keys10
@assert abs(sum(residual)) < 1e-7
key_table = DataFrame(year = fi_keys ./ 2, long_dv01 = units_held .* keys5,
                      short_dv01 = -units_short .* keys10, net_dv01 = residual)
key_table

##
# Instant repricing excludes financing and coupon carry.
function hedge_scenario(label, key_moves_bp)
    shocked = spots .+ fi_weights * key_moves_bp .* 1e-4
    long_pnl = units_held * (spot_price(note5, shocked) - price5)
    short_pnl = -units_short * (spot_price(note10, shocked) - spot_price(note10, spots))
    (; Move = label, Unhedged = round(Int, long_pnl), Hedge = round(Int, short_pnl),
       Combined = round(Int, long_pnl + short_pnl))
end
hedge_cases = DataFrame([
    hedge_scenario("All +1 bp", [1, 1, 1]),
    hedge_scenario("All +100 bp", [100, 100, 100]),
    hedge_scenario("5y +50 bp", [0, 50, 0]),
    hedge_scenario("10y +50 bp", [0, 0, 50]),
    hedge_scenario("2y -25, 10y +25", [-25, 0, 25]),
])
println("Short ten-year face amount in dollars = ", round(Int, units_short * note10.face))
hedge_cases

## 7. Six months pass. What if today's spot curve stays in place?
# Carry includes the coupon and price change at constant YTM. Roll-down
# is the additional price change under the unchanged spot curve.
# Finance the purchase for one period at the first spot rate.
hold5 = carry_roll(note5, spots; funding = spots[1])
@assert isapprox(hold5.net, flows5.amount[1] + hold5.sale - hold5.price - hold5.financing; atol = 1e-10)
(carry = hold5.carry, roll_down = hold5.roll, funding_cost = hold5.financing,
 net_per_100 = hold5.net, net_dollars = units_held * hold5.net)

## 8. Same promised cash flows, different issuer
# Model a Z-spread by adding s to each spot rate before discounting.
# A Treasury hedge still leaves the portfolio exposed to changes in s.
credit_spreads = [0, 100, 150, 200, 250]     # bp
credit_values = [spot_price(note5, spots; spread = bp * 1e-4) for bp in credit_spreads]
credit_base = spot_price(note5, spots; spread = 0.015)
credit_table = DataFrame(spread_bp = credit_spreads, price = credit_values,
                         pnl_vs_150bp = units_held .* (credit_values .- credit_base))
credit_table

## Exercise
# Replace the coupon with zero. Predict Macaulay duration and each key
# exposure before rerunning. Compare the parallel and single-key shocks.
# The carry example omits changes in funding, bid-ask costs and default.
#
# Sources for the observed yields and conventions
# https://fred.stlouisfed.org/series/DGS2
# https://fred.stlouisfed.org/series/DGS10
# https://home.treasury.gov/policy-issues/financing-the-government/interest-rate-statistics/interest-rates-frequently-asked-questions
# https://www.cfainstitute.org/insights/professional-learning/refresher-readings/2026/fixed-income-bond-valuation-prices-and-yields
# https://www.cfainstitute.org/insights/professional-learning/refresher-readings/2026/term-structure-and-interest-rate-dynamics
# https://www.cfainstitute.org/insights/professional-learning/refresher-readings/2026/curve-based-and-empirical-fixed-income-risk-measures

## Audit files and PDF summary
save_output(schedule5, "11_cash_flows")
save_output(curve_table, "11_curve")
save_output(key_table, "11_key_rates")
save_output(hedge_cases, "11_hedge_cases")
save_output(credit_table, "11_credit")
sample_curve = curve_table[[1, 2, 4, 6, 10, 14, 20], :]
for col in names(sample_curve)[2:end]
    sample_curve[!, col] = round.(sample_curve[!, col], digits = 4)
end
credit_cases = DataFrame(Spread_bp = credit_spreads, Price_per_100 = round.(credit_values, digits = 3),
                         Change_USD = round.(Int, credit_table.pnl_vs_150bp))
chapter_report("11-fixed-income", "The price of a bond";
    subtitle = "Illustrative $(round(100 * note5.coupon, digits=2))% five-year note with USD $(round(face_held / 1e6, digits=3)) million face. Treasury inputs on $fi_date.",
    takeaway = "At $(round(price5, digits=2)) per 100 face, a 1 bp rise in yield costs about USD $(round(Int, units_held * risk5.dv01)). " *
               "A 100 bp rise costs USD $(round(Int, loss100)) after full repricing.",
    chart_title = "Five-year price per 100 face vs. change in yield (bp)",
    chart = DataFrame(Shock = yield_bp, Exact = exact5, Duration = linear5, Quadratic = quadratic5),
    table_title = "Instant changes in value from spot rate shocks (USD)",
    table = hedge_cases,
    appendix = (heading = "From rates to cash flows",
        intro = "On $fi_date, the five-year note yields $(round(100 * ytm5, digits=3))%. " *
                "The discount column gives the value today of USD 1 at each maturity. " *
                "Each forward rate applies to the final six months before that date.",
        first_title = "Selected maturities and annual rates (%)", first_table = sample_curve,
        second_title = "Credit spread sensitivity versus a 150 bp spread", second_table = credit_cases,
        conclusion = "Adding the same spread to every spot rate changes the price of the promised payments. " *
                     "For the Treasury example at zero spread, six months on an unchanged curve earns " *
                     "USD $(round(Int, units_held * hold5.carry)) in carry plus USD $(round(Int, units_held * hold5.roll)) from roll-down, " *
                     "less USD $(round(Int, units_held * hold5.financing)) in financing."),
    notes = [
        "Par rates are flat through year two ($fi_two%) and linear to year ten ($fi_ten%). Each half-year payment gets its own discount factor.",
        "The hedge shorts USD $(round(Int, units_short * note10.face)) face of a $(round(100 * note10.coupon, digits=2))% ten-year bond. It offsets small parallel shifts but leaves exposure to the five-year rate.",
        "Only the two Treasury rates are observed. The examples assume full payment and omit trading costs. Dollar amounts are rounded independently.",
    ])
