module Backtesting

using Dates, LinearAlgebra, Statistics

export walk_forward, equal_weight, min_variance, risk_parity, momentum,
       performance, attribution

"""Hold the same dollar amount in each asset at each rebalance."""
equal_weight(history) = fill(1 / size(history, 2), size(history, 2))

# Closest feasible weights in Euclidean distance. The common shift solves
# sum(clamp(x[i] - shift, 0, cap)) = 1. Increasing it reduces the sum.
function capped_simplex(x, cap)
    n = length(x)
    1 / n <= cap <= 1 || throw(ArgumentError("cap must be between 1/n and 1"))
    cap == 1 / n && return fill(1 / n, n)
    lo, hi = minimum(x) - cap, maximum(x)
    for _ in 1:55
        shift = (lo + hi) / 2
        if sum(clamp(v - shift, 0, cap) for v in x) > 1
            lo = shift
        else
            hi = shift
        end
    end
    clamp.(x .- (lo + hi) / 2, 0, cap)
end

# Shrink the sample covariance toward average variance times I. Dividing by
# that average first leaves both portfolio solutions unchanged.
function risk_matrix(history, shrinkage)
    0 < shrinkage <= 1 || throw(ArgumentError("shrinkage must be in (0, 1]"))
    size(history, 1) >= 2 || throw(ArgumentError("need two or more return observations"))
    S = cov(history)
    scale = mean(diag(S))
    scale == 0 && return Matrix{Float64}(I, size(S))
    (1 - shrinkage) .* (S ./ scale) + shrinkage * I
end

"""Minimize w'Σw over long-only weights that sum to one and respect the cap."""
function min_variance(history; cap = 1.0, shrinkage = 0.10)
    Σ = risk_matrix(history, shrinkage)
    # The gradient of half the variance is Σw. A step of 1/λmax is safe.
    step = 1 / eigmax(Symmetric(Σ))
    w = equal_weight(history)
    for _ in 1:5000
        next = capped_simplex(w .- step .* (Σ * w), cap)
        maximum(abs, next .- w) < 1e-10 && return next
        w = next
    end
    error("Minimum variance did not converge. Try stronger shrinkage.")
end

"""Equalize each asset's contribution to portfolio variance before position caps."""
function risk_parity(history; shrinkage = 0.10)
    Σ = risk_matrix(history, shrinkage)
    # Solve y[i] * (Σy)[i] = 1 one coordinate at a time. Each update is the
    # positive root of a*y[i]^2 + b*y[i] - 1 = 0. Normalize only at the end.
    y = 1 ./ sqrt.(diag(Σ))
    for _ in 1:1000
        for i in eachindex(y)
            a = Σ[i, i]
            b = dot(view(Σ, i, :), y) - a * y[i]
            d = sqrt(b^2 + 4a)
            y[i] = b >= 0 ? 2 / (b + d) : (d - b) / (2a)
        end
        maximum(abs, y .* (Σ * y) .- 1) < 1e-9 && return y ./ sum(y)
    end
    error("Risk parity did not converge. Try stronger shrinkage.")
end

"""Equal weight the top k cumulative returns, optionally skipping recent sessions."""
function momentum(history; k = min(3, size(history, 2)), skip = 0,
                  window = size(history, 1) - skip)
    t, n = size(history)
    k isa Integer && 1 <= k <= n || throw(ArgumentError("k must be in 1:n"))
    skip isa Integer && window isa Integer && skip >= 0 && 1 <= window <= t - skip ||
        throw(ArgumentError("window and skip must fit the available history"))
    # Log is monotone, so summing log growth factors preserves the ranking.
    scores = vec(sum(log1p.(history[t-skip-window+1:t-skip, :]), dims = 1))
    w = zeros(n)
    w[sortperm(scores, rev = true)[1:k]] .= 1 / k
    w
end

function period_key(date, frequency)
    frequency == :daily     && return date
    frequency == :weekly    && return firstdayofweek(date)
    frequency == :monthly   && return (year(date), month(date))
    frequency == :quarterly && return (year(date), quarterofyear(date))
    frequency == :yearly    && return year(date)
    throw(ArgumentError("use :daily, :weekly, :monthly, :quarterly, :yearly or a positive session count"))
end

function fit_target(strategy, history, cap)
    raw = strategy(history)
    n = size(history, 2)
    raw isa AbstractVector && length(raw) == n ||
        throw(DimensionMismatch("strategy must return one weight per asset"))
    all(x -> x isa Real && isfinite(x) && x >= 0, raw) && isapprox(sum(raw), 1; atol = 1e-8) ||
        throw(ArgumentError("strategy must return finite, nonnegative weights summing to 1"))
    w = Float64.(raw) ./ sum(raw)
    maximum(w) <= cap ? w : capped_simplex(w, cap)
end

"""
    walk_forward(dates, simple_returns, strategy; lookback=252, frequency=:monthly,
                 cap=1.0, cost_bps=1.0, slippage_bps=2.0, start_date=nothing)

Each row is one session of simple close-to-close returns. After at least
`lookback` observations, buy from cash at the next close. For later trades use
the first session of each new calendar period or every N sessions. The callback
`strategy(history)` sees a copy of exactly the previous `lookback` rows. A
target selected at close t earns returns only after the close of t+1.

Targets must be long-only and fully invested. Overweight positions are projected
onto the capped simplex at a trade and may drift between trades. The opening
allocation has turnover 1. Later turnover is half the absolute weight change.
Commission and slippage are charged per dollar bought AND per dollar sold,
using pre-cost trade sizes. The first day earns no cash interest. No exit trade
is assumed. Supply `start_date` to compare different windows on a common sample.

The ledger records start and closing weights, net and gross simple returns,
NAV from an initial dollar and signed drawdown. Dollar costs divided by opening
NAV are positive. The historical 95% VaR forecast uses the opening positions and
past returns only. Its breach indicator compares the day's gross market loss.
"""
function walk_forward(dates, simple_returns::AbstractMatrix, strategy;
                      lookback::Integer = 252, frequency = :monthly, cap = 1.0,
                      cost_bps = 1.0, slippage_bps = 2.0, start_date = nothing)
    T, n = size(simple_returns)
    length(dates) == T || throw(DimensionMismatch("one date per return row is required"))
    days = Date.(dates)
    all(days[t-1] < days[t] for t in 2:T) ||
        throw(ArgumentError("dates must be unique and strictly increasing"))
    all(x -> x isa Real && isfinite(x) && x > -1, simple_returns) ||
        throw(ArgumentError("simple returns must be finite and above -100%"))
    n > 0 && 1 / n <= cap <= 1 || throw(ArgumentError("infeasible long-only cap"))
    1 <= lookback <= T - 2 || throw(ArgumentError("need a lookback and two subsequent sessions"))
    cost_bps >= 0 && slippage_bps >= 0 && cost_bps + slippage_bps < 5000 ||
        throw(ArgumentError("per-side costs must be nonnegative and total less than 5000 bp"))
    if frequency isa Integer
        frequency > 0 || throw(ArgumentError("session count must be positive"))
    else
        period_key(first(days), frequency)  # validate the calendar rule
    end
    firstday = lookback + 1
    if !isnothing(start_date)
        firstday = max(firstday, searchsortedfirst(days, Date(start_date)))
    end
    firstday < T || throw(ArgumentError("need an entry day and at least one holding day"))
    R = Matrix{Float64}(simple_returns)
    m = T - firstday + 1
    start_weights, weights, contributions = zeros(m, n), zeros(m, n), zeros(m, n)
    gross, turnover, traded, fees, slippage = (zeros(m) for _ in 1:5)
    rebalance = falses(m)
    signal_dates = Vector{Union{Missing,Date}}(missing, m)
    forecast_var = Vector{Union{Missing,Float64}}(missing, m)
    breach = Vector{Union{Missing,Bool}}(missing, m)

    w = zeros(n)  # initial capital is entirely in cash
    for (i, t) in enumerate(firstday:T)
        scheduled = frequency isa Integer ? (i - 1) % frequency == 0 :
            period_key(days[t], frequency) != period_key(days[t-1], frequency)
        rebalance[i] = i == 1 || scheduled
        history = view(R, t-lookback:t-1, :)
        # A copy keeps even a mutating fit routine isolated from the return series.
        if rebalance[i]
            signal_dates[i] = days[t-1]
            target = fit_target(strategy, copy(history), cap)
        end
        start_weights[i, :] = w
        if i > 1
            forecast_var[i] = -quantile(history * w, 0.05)
        end

        # Today's return belongs to yesterday's closing positions. Mark them
        # to market before computing how much we actually need to trade.
        contributions[i, :] = w .* view(R, t, :)
        gross[i] = sum(view(contributions, i, :))
        if i > 1
            breach[i] = gross[i] < -forecast_var[i]
            w = w .* (1 .+ view(R, t, :)) ./ (1 + gross[i])
        end
        if rebalance[i]
            traded[i] = sum(abs, target .- w)
            turnover[i] = i == 1 ? 1.0 : traded[i] / 2
            # The trade happens at the close. Express both charges as a
            # fraction of the day's opening wealth, like the gross return.
            notional = (1 + gross[i]) * traded[i]
            fees[i] = notional * cost_bps / 1e4
            slippage[i] = notional * slippage_bps / 1e4
            w = target
        end
        weights[i, :] = w
    end
    costs = fees .+ slippage
    net = gross .- costs
    nav = cumprod(1 .+ net)
    drawdown = nav ./ accumulate(max, nav; init = 1.0) .- 1
    (; dates = days[firstday:end], signal_dates, rebalance, start_weights, weights,
       contributions, gross, traded, turnover, fees, slippage, costs, net, nav,
       drawdown, forecast_var, breach)
end

"""Annualized statistics from daily net returns. rf is an annual decimal hurdle."""
function performance(book; benchmark = nothing, rf = 0.0)
    r = book.net
    years = length(r) / 252
    volatility = std(r) * sqrt(252)
    sharpe = volatility > 0 ? (252 * mean(r) - rf) / volatility : missing
    tracking_error, information_ratio = missing, missing
    if !isnothing(benchmark)
        book.dates == benchmark.dates || throw(ArgumentError("benchmark dates must match"))
        active = r .- benchmark.net
        tracking_error = std(active) * sqrt(252)
        information_ratio = tracking_error > 0 ? 252 * mean(active) / tracking_error : missing
    end
    q = quantile(r, 0.05)
    (; total_return = last(book.nav) - 1, cagr = last(book.nav)^(1 / years) - 1,
       volatility, sharpe, max_drawdown = -minimum(book.drawdown),
       annual_turnover = sum(book.turnover) / years, annual_cost = sum(book.costs) / years,
       tracking_error, information_ratio, var95 = -q, es95 = -mean(r[r .<= q]),
       breach_rate = mean(skipmissing(book.breach)))
end

"""Additive profit per initial dollar, by asset and trading costs, over the whole run."""
function attribution(book)
    opening = [1.0; book.nav[1:end-1]]
    assets = book.contributions' * opening
    costs = -dot(opening, book.costs)
    (; assets, costs, total = sum(assets) + costs)
end

end # module
