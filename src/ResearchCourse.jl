module ResearchCourse

using LinearAlgebra, Statistics, Random, Distributions

export factor_fit, attribution, pair_fit, pair_pnl, schedule_order, execution_cost,
       fit_forest, fit_boost, forecast_trees, permutation_rmse, expanding_folds,
       private_equity, black_litterman, full_investment, fit_excesses, gpd_risk, default_pool

"""Fit decimal excess returns. The coefficient standard errors assume iid residuals."""
function factor_fit(X::AbstractMatrix, y::AbstractVector)
    all(isfinite, X) && all(isfinite, y) || throw(ArgumentError("Use finite returns and factors"))
    A = hcat(ones(length(y)), X)
    n, k = size(A)
    n > k && rank(A) == k || throw(ArgumentError("Need more independent observations"))
    fit = qr(A)
    b = fit \ y
    e = y - A * b
    s2 = sum(abs2, e) / (n - k)
    # Form only the diagonal of R⁻¹R⁻ᵀ. Forming A'A squares the condition number.
    Rinv = UpperTriangular(fit.R) \ I(k)
    stderr = sqrt.(s2 .* vec(sum(abs2, Rinv; dims=2)))
    total = sum(abs2, y .- mean(y))
    (; alpha = b[1], beta = b[2:end], stderr, residual = e,
       r2 = iszero(total) ? missing : 1 - sum(abs2, e) / total)
end

"""Each row adds to that period's observed excess return. Last column is unexplained."""
function attribution(fit, X, y)
    parts = hcat(fill(fit.alpha, length(y)), X .* fit.beta')
    hcat(parts, y .- vec(sum(parts; dims = 2)))
end

"""Engle-Granger residual test with no intercept or lagged differences in the second stage."""
function pair_fit(x, y)
    fit = factor_fit(reshape(x, :, 1), y)
    lag, change = fit.residual[1:end-1], diff(fit.residual)
    xx = dot(lag, lag)
    xx > 0 || throw(ArgumentError("Degenerate spread"))
    slope = dot(lag, change) / xx
    s2 = sum(abs2, change - slope * lag) / (length(lag) - 1)
    (; intercept = fit.alpha, hedge = only(fit.beta), scale = std(fit.residual),
       persistence = 1 + slope, statistic = slope / sqrt(s2 / xx))
end

"""Signal at t-1, fill at t, earn changes until t+1. One spread holds one y
and short b shares of x. Costs apply on both legs including final liquidation."""
function pair_pnl(x, y, fit, start; entry = 1.8, exit = 0.3, fee_bp = 5.0)
    2 <= start < length(x) == length(y) || throw(ArgumentError("Check start and series lengths"))
    entry > exit >= 0 && fee_bp >= 0 || throw(ArgumentError("Invalid trading rule"))
    z = (y .- fit.intercept .- fit.hedge .* x) ./ fit.scale
    n = length(x) - start
    position, gross, cost = zeros(Int, n), zeros(n), zeros(n)
    ticket(t) = (abs(fit.hedge * x[t]) + abs(y[t])) * fee_bp / 1e4
    old = 0
    for (i, t) in enumerate(start:length(x)-1)
        signal = z[t-1]
        if old == 0
            pos = signal > entry ? -1 : signal < -entry ? 1 : 0
        else
            pos = old * signal >= -exit ? 0 : old
        end
        position[i] = pos
        gross[i] = pos * ((y[t+1] - y[t]) - fit.hedge * (x[t+1] - x[t]))
        cost[i] = abs(pos - old) * ticket(t)
        old = pos
    end
    cost[end] += abs(old) * ticket(length(x))
    (; position, gross, cost, net = gross - cost, signal = z[start-1:end-2])
end

# Rounding cumulative targets conserves the share count.
function schedule_order(shares::Integer, weights)
    shares > 0 && all(>=(0), weights) && 0 < sum(weights) < Inf ||
        throw(ArgumentError("Need positive shares and a valid volume forecast"))
    diff([0; round.(Int, shares .* (cumsum(weights) ./ sum(weights)))])
end

"""Buy order. Return signed trading costs in basis points of arrival notional.
Market VWAP uses an external reference tape, excluding this order."""
function execution_cost(q, mid, market; spread_bp = 4.0, impact_bp = 18.0)
    length(q) == length(mid) == length(market) || throw(DimensionMismatch())
    all(>(0), market) && all(>(0), mid) && all(>=(0), q) && sum(q) > 0 &&
        spread_bp >= 0 && impact_bp >= 0 || throw(ArgumentError("Invalid order or tape"))
    participation = q ./ market
    arrival = first(mid)
    halfspread = mid .* (spread_bp / 2e4)
    impact = mid .* (impact_bp / 1e4) .* sqrt.(participation)
    fills = mid + halfspread + impact
    avg = dot(q, fills) / sum(q)
    vwap = dot(market, mid) / sum(market)
    bp = 1e4 / (arrival * sum(q))
    (; participation, fills, avg, vwap,
       timing = bp * dot(q, mid .- arrival), spread = bp * dot(q, halfspread),
       impact = bp * dot(q, impact), shortfall = 1e4 * (avg / arrival - 1),
       vs_vwap = 1e4 * (avg / vwap - 1))
end

abstract type RegressionTree end
struct Leaf <: RegressionTree
    value::Float64
end
struct Split <: RegressionTree
    feature::Int
    cut::Float64
    left::RegressionTree
    right::RegressionTree
end

function grow_tree(rng, X, y, rows, depth, mtry, minleaf)
    n = length(rows)
    total = sum(i -> y[i], rows)
    (depth == 0 || n < 2minleaf) && return Leaf(total / n)
    gain, feature, cut = 0.0, 0, 0.0
    for j in randperm(rng, size(X, 2))[1:mtry]
        ids = sort(rows; by = i -> X[i,j])
        left = 0.0
        for k in 1:n-minleaf
            left += y[ids[k]]
            k >= minleaf && X[ids[k],j] < X[ids[k+1],j] || continue
            # The sum of squared labels cancels between parent and child errors.
            improvement = left^2/k + (total-left)^2/(n-k) - total^2/n
            if improvement > gain
                gain, feature = improvement, j
                cut = X[ids[k],j] / 2 + X[ids[k+1],j] / 2
                cut >= X[ids[k+1],j] && (cut = X[ids[k],j])
            end
        end
    end
    feature == 0 && return Leaf(total / n)
    child(ids) = grow_tree(rng, X, y, ids, depth-1, mtry, minleaf)
    Split(feature, cut, child([i for i in rows if X[i,feature] <= cut]),
          child([i for i in rows if X[i,feature] > cut]))
end

tree_value(t::Leaf, x) = t.value
tree_value(t::Split, x) = tree_value(x[t.feature] <= t.cut ? t.left : t.right, x)
forecast_trees(model, X) = [model.base + model.step * sum(t -> tree_value(t, x), model.trees)
                            for x in eachrow(X)]

function check_tree_inputs(X, y, trees, depth, mtry, minleaf)
    all(v -> v isa Integer, (trees, depth, mtry, minleaf)) &&
        size(X, 1) == length(y) >= minleaf >= 1 && 1 <= mtry <= size(X, 2) &&
        depth >= 0 && trees > 0 && all(isfinite, X) && all(isfinite, y) ||
        throw(ArgumentError("Check training data, tree count, depth and leaf size"))
end

function fit_forest(rng, X, y; trees = 48, depth = 5, mtry = ceil(Int, sqrt(size(X,2))), minleaf = 8)
    check_tree_inputs(X, y, trees, depth, mtry, minleaf)
    models = [grow_tree(rng, X, y, rand(rng, 1:length(y), length(y)), depth, mtry, minleaf)
              for _ in 1:trees]
    (; trees = models, base = 0.0, step = 1 / trees)
end

function fit_boost(rng, X, y; trees = 60, depth = 2, rate = 0.08, minleaf = 8)
    p = size(X, 2)
    check_tree_inputs(X, y, trees, depth, p, minleaf)
    0 < rate <= 1 || throw(ArgumentError("Learning rate outside (0,1]"))
    models = RegressionTree[]
    base = mean(y)
    residual = y .- base
    for _ in 1:trees
        t = grow_tree(rng, X, residual, collect(eachindex(y)), depth, p, minleaf)
        residual .-= rate .* [tree_value(t, x) for x in eachrow(X)]
        push!(models, t)
    end
    (; trees = models, base, step = rate)
end

"""Average increase in held-out root mean squared error after shuffling one feature."""
function permutation_rmse(rng, model, X, y; repeats = 8)
    repeats > 0 || throw(ArgumentError("Need at least one permutation"))
    score(A) = sqrt(mean(abs2, forecast_trees(model, A) - y))
    baseline = score(X)
    map(axes(X, 2)) do j
        altered = copy(X)
        mean(1:repeats) do _
            altered[:, j] = shuffle(rng, X[:, j])
            score(altered) - baseline
        end
    end
end

function expanding_folds(n, initial, block; gap = 1)
    initial > 0 && block > 0 && gap >= 0 && initial + gap + block <= n ||
        throw(ArgumentError("Cannot form a complete chronological fold"))
    [(train = 1:i-gap-1, test = i:i+block-1) for i in initial+gap+1:block:n-block+1]
end

"""Use annual private equity cash flows with one sign change for a unique IRR. Treat final NAV as a sale."""
function private_equity(calls, distributions, nav, index)
    length(calls) == length(distributions) == length(index) >= 2 || throw(DimensionMismatch())
    all(x -> 0 <= x < Inf, calls) && all(x -> 0 <= x < Inf, distributions) &&
        all(x -> 0 < x < Inf, index) && 0 <= nav < Inf ||
        throw(ArgumentError("Cash flows are unsigned and index levels must be positive"))
    cash = Float64.(distributions) .- Float64.(calls)
    peak = maximum(-cumsum(cash))
    cash[end] += nav
    first(cash) < 0 && any(>(0), cash) && issorted(sign.(filter(!iszero, cash))) ||
        throw(ArgumentError("Use one change from negative to positive net cash flow"))
    npv(r) = sum(cash ./ (1+r) .^ (0:length(cash)-1))
    lo, hi = -1.0, 1.0
    while npv(hi) > 0
        hi *= 2
    end
    for _ in 1:80
        mid = (lo + hi) / 2
        npv(mid) > 0 ? (lo = mid) : (hi = mid)
    end
    growth = last(index) ./ index
    dpi, rvpi = sum(distributions) / sum(calls), nav / sum(calls)
    (; dpi, rvpi, tvpi = dpi + rvpi, irr = hi, peak,
       pme = (dot(distributions, growth) + nav) / dot(calls, growth))
end

"""Black-Litterman with annual excess returns and a Gaussian mean prior."""
function black_litterman(covariance, market, P, views, omega; risk_aversion = 3.0, tau = 0.05)
    n, k = length(market), length(views)
    size(covariance) == (n,n) && size(P) == (k,n) && size(omega) == (k,k) ||
        throw(DimensionMismatch())
    isposdef(covariance) && isposdef(omega) && risk_aversion > 0 && tau > 0 &&
        sum(market) ≈ 1 || throw(ArgumentError("Check covariance, view uncertainty, prior and market weights"))
    prior = risk_aversion * covariance * market
    V = tau * covariance
    gain = (V * P') / (P * V * P' + omega)
    posterior = prior + gain * (views - P * prior)
    (; prior, posterior, uncertainty = Symmetric(V - gain * P * V))
end

"""Maximize mean minus risk_aversion/2 times variance, subject to sum(weights)=1."""
function full_investment(covariance, excess; risk_aversion = 3.0)
    isposdef(covariance) && risk_aversion > 0 || throw(ArgumentError("Check covariance and risk aversion"))
    raw = covariance \ excess / risk_aversion
    tilt = covariance \ ones(length(excess))
    raw + (1 - sum(raw)) * tilt / sum(tilt)
end

"""Estimate the excess distribution by moments, assuming shape below one half."""
function fit_excesses(losses, threshold)
    isfinite(threshold) && all(isfinite, losses) || throw(ArgumentError("Use finite losses and threshold"))
    excess = losses[losses .> threshold] .- threshold
    length(excess) >= 2 && var(excess) > 0 || throw(ArgumentError("Insufficient distinct excesses"))
    m = mean(excess)
    shape = (1 - m^2 / var(excess)) / 2
    scale = m * (1 - shape)
    scale + shape * maximum(excess) > 0 ||
        throw(ArgumentError("Fitted support excludes a sample loss. Revisit threshold or estimator."))
    (; threshold, shape, scale, frequency = length(excess) / length(losses))
end

function gpd_risk(fit, level)
    (; threshold, shape, scale, frequency) = fit
    0 < level < 1 && 0 < frequency <= 1 && 1-level <= frequency + eps() &&
        0 < scale < Inf && isfinite(shape) && isfinite(threshold) ||
        throw(ArgumentError("Confidence must reach the modeled tail"))
    logratio = log(frequency / (1 - level))
    var = threshold + scale * (iszero(shape) ? logratio : expm1(shape * logratio) / shape)
    es = shape >= 1 ? Inf : var + (scale + shape * (var - threshold)) / (1 - shape)
    (; var, es)
end

"""Portfolio loss fractions. Setting finite df adds a Student copula with a
shared random scale per scenario. rho controls latent dependence."""
function default_pool(rng, paths, names; pd = 0.02, lgd = 0.6, rho = 0.2, df = Inf)
    paths isa Integer && names isa Integer && paths > 0 && names > 0 &&
        0 < pd < 1 && 0 <= lgd <= 1 && 0 <= rho < 1 && df > 0 ||
        throw(ArgumentError("Check pool parameters"))
    threshold = quantile(isinf(df) ? Normal() : TDist(df), pd)
    map(1:paths) do _
        common = sqrt(rho) * randn(rng)
        scale = isinf(df) ? 1.0 : sqrt(rand(rng, Chisq(df)) / df)
        defaults = count(_ -> common + sqrt(1-rho) * randn(rng) < threshold * scale, 1:names)
        lgd * defaults / names
    end
end

end
