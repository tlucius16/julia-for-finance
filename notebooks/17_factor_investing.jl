include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :ResearchCourse)
    include(joinpath(@__DIR__, "..", "src", "ResearchCourse.jl"))
end
using .ResearchCourse

## 17. Factor investing. What part of a fund's return came from its exposures?
# Synthetic monthly excess returns. Positive size and value represent tilts
# toward small firms and toward firms with high book-to-market ratios.
rng17 = Xoshiro(17)
months17 = 240
market17 = 0.005 .+ 0.042 .* randn(rng17, months17)
size17 = 0.001 .+ 0.20 .* market17 .+ 0.024 .* randn(rng17, months17)
value17 = 0.002 .- 0.15 .* market17 .+ 0.028 .* randn(rng17, months17)
factors17 = hcat(market17, size17, value17)
fund17 = 0.0003 .+ factors17 * [0.90, 0.35, 0.55] .+ 0.012 .* randn(rng17, months17)

## Fit both models on the training history
train17 = 1:180
test17 = last(train17)+1:months17
capm17 = factor_fit(factors17[train17, 1:1], fund17[train17])
multi17 = factor_fit(factors17[train17, :], fund17[train17])
# A t ratio uses the model's iid standard error. It is sensitive to persistence.
diagnostics17 = DataFrame(model = ["Market", "Three factors"],
    alpha_bp = [1e4*m.alpha for m in (capm17, multi17)],
    alpha_t = [m.alpha/m.stderr[1] for m in (capm17, multi17)],
    market_beta = [m.beta[1] for m in (capm17, multi17)], r2 = [capm17.r2, multi17.r2])
display(diagnostics17)

## Attribute held-out returns using frozen coefficients
# The residual includes idiosyncratic moves and model error.
parts17 = ResearchCourse.attribution(multi17, factors17[test17, :], fund17[test17])
@assert vec(sum(parts17; dims=2)) ≈ fund17[test17]
capm_fit17 = capm17.alpha .+ only(capm17.beta) .* market17[test17]
multi_fit17 = fund17[test17] .- parts17[:, end]
monthly_bp17 = vec(mean(parts17; dims=1)) .* 1e4
table = DataFrame(Source = ["Alpha", "Market", "Size", "Value", "Residual", "Total"],
    Monthly_bp = round.([monthly_bp17; sum(monthly_bp17)]; digits=2))
# Add monthly returns to preserve exact attribution. No compounding.
curve = DataFrame(Month = 1:length(test17), Fund_pct = 100 .* cumsum(fund17[test17]),
                  CAPM_pct = 100 .* cumsum(capm_fit17), Three_pct = 100 .* cumsum(multi_fit17))

lesson(17, table, curve)
