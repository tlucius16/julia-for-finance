include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :PricingCourse)
    include(joinpath(@__DIR__, "..", "src", "PricingCourse.jl"))
end
using .PricingCourse

## 16. Stochastic volatility, a smile and a variance trade
example16 = heston_path(Xoshiro(16))
path16 = DataFrame(Day = 0:length(example16.prices)-1, Spot = example16.prices, VolPct = 100 .* sqrt.(example16.variance))
path16[1:21:end, :]

## The variance contract settles on daily log returns
# One variance point is one squared percentage point.
terms16 = (; units = 100.0, fee = 50.0)
trade16(p, k) = variance_trade(diff(log.(p.prices)), k; terms16...)
trade16(example16, 0.20)

## Same paths at different trade strikes
# Drift is a scenario assumption.
function sample16(rng, n)
    [trade16(heston_path(rng; drift = 0.06), 0.0).realised for _ in 1:n]
end
vols16 = sample16(Xoshiro(160), 5_000)
function trade_summary16(k)
    pnl = terms16.units * 10_000 .* (vols16.^2 .- k^2) .- terms16.fee
    (; Strike = "$(round(Int, 100k))%", MeanUSD = round(mean(pnl)), P05 = round(quantile(pnl, 0.05)),
       P95 = round(quantile(pnl, 0.95)), WinPct = round(100 * mean(pnl .> 0), digits = 1))
end
table = DataFrame(trade_summary16.([0.16, 0.18, 0.20, 0.22, 0.24]))
table
(mean_vol = mean(vols16), root_mean_variance = sqrt(mean(abs2, vols16)))

## How does correlation change the SABR smile?
# At F = K the ratio z/x(z) converges to one.
strikes16 = collect(65.0:1:140)
smile16(rho) = [100 * sabr_vol(100, k, 1; rho) for k in strikes16]
curve = DataFrame(Strike = strikes16, Negative = smile16(-0.5), Zero = smile16(0.0), Positive = smile16(0.5))
curve[1:5:end, :]

lesson(16, table, curve)
