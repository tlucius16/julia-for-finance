# 06 — Machine learning: which bond ETFs will beat the others next month?

include(joinpath(@__DIR__, "..", "common.jl"))

const MARKET  = "AGG"                    # aggregate US bond index
const WINDOWS = [7, 14, 21, 63, 126, 252]  # lookbacks in trading days (≈ 1.5 weeks … 1 year)
const H       = 21                       # forecast horizon (≈ 1 month)
const CUTOFF  = Date(2024, 1, 1)

## 1. Returns and the market

function load_market(; refresh = false)
    path = joinpath(DATA_DIR, "market.csv")
    if isfile(path) && !refresh
        return CSV.read(path, DataFrame)
    end
    m = DataFrame(get_prices(MARKET, startdt = START, enddt = STOP))
    save_output(m, "market")
    m
end

(; R) = load_returns(benchmark = load_market())
tick = names(R, Not([:timestamp, :benchmark]))
X = Matrix{Float64}(R[:, tick])
xm = R.benchmark
dates = Date.(R.timestamp)
T, N = size(X)

## 2. Features
# Center returns on the history available at each date. Compare the median-to-IQR
# ratio for each fund, its relative returns and its market regression residuals.

iqr(x) = quantile(x, 0.75) - quantile(x, 0.25)
# Flat windows carry no ranking signal.
scaled_signal(x, scale) = iszero(scale) ? 0.0 : x / scale
robust(x) = scaled_signal(median(x), iqr(x))
sharpe(x) = scaled_signal(mean(x), std(x))
residuals(y, x) = (b = scaled_signal(cov(x, y), var(x)); y .- mean(y) .- b .* (x .- mean(x)))

feature_names = [Symbol(f, "_", w) for w in WINDOWS for f in ("mom", "rel", "res", "shp")]

function features(r, m)   # r, m = excess returns up to today
    vals = Float64[]
    for w in WINDOWS
        rw, mw = r[end-w+1:end], m[end-w+1:end]
        push!(vals, robust(rw), robust(rw .- mw), robust(residuals(rw, mw)), sharpe(rw))
    end
    NamedTuple{Tuple(feature_names)}(vals)
end

# Features end at t. The target covers t + 1 through t + H.
rows = []
for (j, name) in enumerate(tick), t in maximum(WINDOWS):T
    r = X[1:t, j] .- mean(X[1:t, j])
    m = xm[1:t] .- mean(xm[1:t])
    fwd = t + H <= T ? sum(X[t+1:t+H, j]) : missing
    push!(rows, (; ticker = name, t, date = dates[t], end_date = t + H <= T ? dates[t+H] : missing, fwd, features(r, m)...))
end
panel = DataFrame(rows)

## Risk features from chapter 03
# Portfolio-wide values are identical across funds on a date. Use the lagged
# per-fund EWMA forecasts for cross-sectional ranking.

risk = CSV.read(joinpath(DATA_DIR, "risk_features.csv"), DataFrame)
vols = stack(select(risk, :timestamp, r"^vol_ewma_"), Not(:timestamp),
             variable_name = :ticker, value_name = :vol)
vols.ticker = replace.(vols.ticker, "vol_ewma_" => "")
vols.date = Date.(vols.timestamp)
panel = innerjoin(panel, select(vols, :date, :ticker, :vol), on = [:date, :ticker], validate = (true, true), order = :left)
push!(feature_names, :vol)

## Why cross-sectional? PCA of the returns
# Full-sample PCA is descriptive. The ridge model uses only dated features.

pca = eigen(cov(X))                     # eigen sorts ascending, so reverse
explained = reverse(pca.values) ./ sum(pca.values)
loadings = reverse(pca.vectors, dims = 2)
loadings = loadings .* sign.(sum(loadings, dims = 1))   # flip so each mostly points "up"
round.(100 .* explained, digits = 1)    # % of variance per component

# Compare the loadings to see which funds move together.
DataFrame(ticker = tick, PC1 = loadings[:, 1], PC2 = loadings[:, 2])

## 3. Cross-sectional setup
# The target measures how far a fund outperforms the cross-sectional mean.

zscore(x) = scaled_signal.(x .- mean(x), std(x))
transform!(groupby(panel, :t), feature_names .=> zscore .=> feature_names,
           :fwd => (f -> f .- mean(f)) => :target)
first(panel, 5)

## 4. Ridge regression
# Minimize mean squared error plus λ||β||². Exclude training labels reaching the test period.

tc = findfirst(>=(CUTOFF), dates)
isnothing(tc) && error("No observations on or after the test cutoff.")
train = dropmissing(panel[panel.t .< tc - H, :], :target)
test  = dropmissing(panel[panel.t .>= tc, :], :target)

isempty(train) && error("Need complete training labels before the test cutoff.")
isempty(test) && error("Need a full test horizon after the cutoff.")
Z = Matrix(train[:, feature_names])
λ = 1.0
β = (Z'Z + λ * nrow(train) * I) \ (Z' * train.target)
test.pred = Matrix(test[:, feature_names]) * β

# Features are z-scores, so each β is the extra monthly return (vs the average ETF) for being
# 1 std above the others on that feature. Shown in basis points.
coefs = DataFrame(feature = string.(feature_names), β_bp = 1e4 .* β)
sort!(coefs, :β_bp)
bar(coefs.β_bp, color = "#2a78d6", lw = 0, legend = false, size = (800, 450),
    xticks = (1:nrow(coefs), coefs.feature), xrotation = 60, ylims = 1.15 .* extrema(coefs.β_bp),
    left_margin = 5Plots.mm, bottom_margin = 5Plots.mm,
    ylabel = "bp per month, per 1 std", title = "Ridge coefficients")

## 5. Test: rank IC
# Compare rankings every H sessions so the realized return windows do not overlap.

ranks(x) = invperm(sortperm(x))
months = sort(test[in.(test.t, Ref(tc:H:T)), :], [:date, :ticker])
ic = combine(groupby(months, :date), [:pred, :target] => ((p, y) -> cor(ranks(p), ranks(y))) => :ic)
(mean_IC = mean(ic.ic), t_stat = mean(ic.ic) / std(ic.ic) * sqrt(nrow(ic)), months = nrow(ic))

## Strategy: each month hold the 3 ETFs with the highest predictions
# Both portfolios rebalance without trading costs.

monthly = combine(groupby(months, :date, sort=true),
    :end_date => first => :end_date,
    [:pred, :fwd] => ((p, f) -> mean(exp.(f[sortperm(p, rev = true)[1:3]]))) => :top3,
    :fwd => (f -> mean(exp.(f))) => :equal)

plot(monthly.end_date, cumprod(monthly.top3), label = "top 3 predicted", lw = 2, color = "#2a78d6",
     ylabel = "Growth of \$1", title = "Out-of-sample rotation (from $CUTOFF)", legend = :topleft)
plot!(monthly.end_date, cumprod(monthly.equal), label = "equal weight", lw = 2, color = "#eb6834")

## Cumulative performance
(top3 = prod(monthly.top3) - 1, equal = prod(monthly.equal) - 1,
 months_beaten = mean(monthly.top3 .> monthly.equal))

## Chapter report
include(joinpath(@__DIR__, "..", "course", "early.jl"))
early_results(6)
