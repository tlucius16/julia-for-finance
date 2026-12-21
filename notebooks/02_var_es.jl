# 02 — Value at Risk and Expected Shortfall

include(joinpath(@__DIR__, "..", "common.jl"))

(; R, X, tick) = load_returns()
T, N = size(X)

## Historical VaR / ES
# Historical ES averages all losses at or beyond the estimated VaR, including ties.

hist_var_es(X[:, 1]; α)

## Parametric (Normal) VaR / ES
# Assume returns ~ Normal(μ, σ). Then VaR and ES have closed forms:
#   VaR = -(μ + σ z),   ES = -(μ - σ φ(z) / (1-α)),   where z = Φ⁻¹(1-α)

normal_var_es(X[:, 1]; α)

## Monte Carlo VaR
# Match the covariance of both models. MvTDist expects scale = covariance × (ν-2)/ν.

Random.seed!(42)
nsim = 10_000_000
μ̂ = vec(mean(X, dims = 1))
Σ̂ = cov(X)
ν = 4

sims_norm = permutedims(rand(MvNormal(μ̂, Σ̂), nsim))
sims_t    = permutedims(rand(MvTDist(ν, μ̂, Σ̂ .* (ν - 2) / ν), nsim))

## Compare methods across tickers

methods = [("historical", X,         hist_var_es),
           ("normal",     X,         normal_var_es),
           ("mc_normal",  sims_norm, hist_var_es),
           ("mc_t",       sims_t,    hist_var_es)]

results = DataFrame()
for (method, M, f) in methods, j in 1:N
    push!(results, (ticker = tick[j], method = method, f(M[:, j]; α)...))
end

unstack(results, :ticker, :method, :VaR)
unstack(results, :ticker, :method, :ES)

## Portfolio VaR
# Weighted log returns approximate a daily rebalanced portfolio for small moves.

w_eq = fill(1 / N, N)
rp = X * w_eq

port = DataFrame(
    method = ["historical", "normal", "mc_normal", "mc_t"],
    VaR_ES = [hist_var_es(rp; α), normal_var_es(rp; α),
              hist_var_es(sims_norm * w_eq; α), hist_var_es(sims_t * w_eq; α)])
port = select(port, :method, :VaR_ES => AsTable)

# Diversification: portfolio VaR vs. the weighted sum of each asset's own VaR
indiv = [hist_var_es(X[:, j]; α).VaR for j in 1:N]
(portfolio = hist_var_es(rp; α).VaR, sum_of_parts = w_eq' * indiv)

## Rolling VaR and backtesting
# Under correct calibration, the expected breach frequency is 1 - α.

idx = win+1:length(rp)
dates = R.timestamp

roll_hist = rolling_var(rp, hist_var_es)
roll_norm = rolling_var(rp, normal_var_es)
actual = rp[idx]
breach = actual .< -roll_hist

plot(dates[idx], actual, label = "portfolio return", color = :gray, alpha = 0.5,
     title = "Rolling $(Int(α*100))% VaR ($win-day window)", ylabel = "Daily log return")
plot!(dates[idx], -roll_hist, label = "-VaR historical", lw = 2)
plot!(dates[idx], -roll_norm, label = "-VaR normal", lw = 2)
scatter!(dates[idx][breach], actual[breach], label = "breaches", color = :red, ms = 3)

## Kupiec coverage test

kupiec(actual .< -roll_hist, α)
kupiec(actual .< -roll_norm, α)

## Chapter report
include(joinpath(@__DIR__, "..", "course", "early.jl"))
early_results(2)
