# 03 — Volatility models: EWMA, GARCH(1,1) and filtered historical simulation

include(joinpath(@__DIR__, "..", "common.jl"))
using Optim

(; R, X, tick) = load_returns()
T, N = size(X)

w_eq = fill(1 / N, N)
rp = X * w_eq            # equal-weight portfolio, as in chapter 02
idx = win+1:length(rp)
dates = R.timestamp
actual = rp[idx]

training = @view rp[1:win]
μp = mean(training)
z = quantile(Normal(), 1 - α)

## EWMA (RiskMetrics) volatility
# For t > win the EWMA update uses only previously observed returns.
# σ²[t] = λ σ²[t-1] + (1-λ) r[t-1]²

function ewma_var(r; λ = 0.94, init = var(r[1:win]))
    σ² = similar(r)
    σ²[1] = init
    for t in 2:length(r)
        σ²[t] = λ * σ²[t-1] + (1 - λ) * r[t-1]^2
    end
    σ²
end

σ_ewma = sqrt.(ewma_var(rp))
μ_ewma = [mean(@view rp[t-win:t-1]) for t in idx]
var_ewma = -(μ_ewma .+ z .* σ_ewma[idx])

## GARCH(1,1) volatility
#   σ²[t] = ω + a ε[t-1]² + b σ²[t-1]
# Freeze the mean, initial variance and fitted parameters before scoring any forecast.

ε = rp .- μp

function garch_var(ε, ω, a, b; init = var(ε))
    σ² = similar(ε)
    σ²[1] = init
    for t in 2:length(ε)
        σ²[t] = ω + a * ε[t-1]^2 + b * σ²[t-1]
    end
    σ²
end

# Optimize over unconstrained θ and map it to valid parameters: ω > 0, a, b > 0, a + b < 1
function garch_params(θ)
    e = exp.(θ[2:3])
    (ω = exp(θ[1]), a = e[1] / (1 + sum(e)), b = e[2] / (1 + sum(e)))
end

function garch_nll(θ, ε)   # negative Normal log-likelihood
    p = garch_params(θ)
    σ² = garch_var(ε, p.ω, p.a, p.b)
    0.5 * sum(log.(2π .* σ²) .+ ε .^ 2 ./ σ²)
end

εtrain = @view ε[1:win]
θ0 = [log(var(εtrain) * 0.05), log(0.1), log(8.0)]
garch_fit = optimize(θ -> garch_nll(θ, εtrain), θ0, NelderMead())
gp = garch_params(Optim.minimizer(garch_fit))
(gp..., persistence = gp.a + gp.b, longrun_annual_vol = sqrt(gp.ω / (1 - gp.a - gp.b) * 252))

σ_garch = sqrt.(garch_var(ε, gp.ω, gp.a, gp.b; init = var(εtrain)))
var_garch = -(μp .+ z .* σ_garch[idx])

## Filtered historical simulation (GARCH volatility + empirical tails)
# Replace the Normal quantile with the trailing quantile of standardized surprises.

zres = ε ./ σ_garch
var_fhs = [-(μp + σ_garch[t] * quantile(zres[t-win:t-1], 1 - α)) for t in idx]

## Volatility over time

σ_roll = [std(rp[t-win:t-1]) for t in idx]

plot(dates[idx], sqrt(252) .* σ_ewma[idx], label = "EWMA", lw = 1.5,
     title = "Portfolio volatility (annualized)", ylabel = "Volatility")
plot!(dates[idx], sqrt(252) .* σ_garch[idx], label = "GARCH(1,1)", lw = 1.5)
plot!(dates[idx], sqrt(252) .* σ_roll, label = "$win-day rolling", lw = 1.5)

## Compare all VaR models

roll_hist = rolling_var(rp, hist_var_es)
roll_norm = rolling_var(rp, normal_var_es)

plot(dates[idx], actual, label = "portfolio return", color = :gray, alpha = 0.4,
     title = "$(Int(α*100))% VaR models", ylabel = "Daily log return")
plot!(dates[idx], -roll_hist, label = "historical (rolling)", lw = 1.5)
plot!(dates[idx], -var_ewma, label = "EWMA", lw = 1.5)
plot!(dates[idx], -var_garch, label = "GARCH", lw = 1.5)

## Breach frequency and independence

models = ["historical" => roll_hist, "normal" => roll_norm, "EWMA" => var_ewma,
          "GARCH" => var_garch, "FHS" => var_fhs]

backtest = DataFrame([(model = name, kupiec(actual .< -v, α)..., christoffersen(actual .< -v)...)
                      for (name, v) in models])
select(backtest, :model, :breaches, :expected, :pvalue, :P_breach_after_breach, :pvalue_ind)

## Export risk features for machine learning
# Each row combines a forecast for day t with realized port_ret and breach outcomes.
# Chapter 06 uses only the individual funds' lagged volatility forecasts.

risk_features = DataFrame(timestamp = dates[idx], port_ret = actual,
                          vol_roll = σ_roll, vol_ewma = σ_ewma[idx], vol_garch = σ_garch[idx])
for (name, v) in models
    risk_features[!, "var_" * lowercase(name)] = v
    risk_features[!, "breach_" * lowercase(name)] = actual .< -v
end
for j in 1:N
    risk_features[!, "vol_ewma_" * tick[j]] = sqrt.(ewma_var(X[:, j]))[idx]
end

save_output(risk_features, "risk_features")
first(risk_features, 5)

## Chapter report
include(joinpath(@__DIR__, "..", "course", "early.jl"))
early_results(3)
