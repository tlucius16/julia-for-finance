module MultiAsset

using Statistics, LinearAlgebra
using ..DynamicHedging: put_greeks

export risk_budget, protective_puts, overlay_stress

"""Tilt toward bills when trailing annualized volatility exceeds a policy target.
Estimate the volatility of the excess over bills and cap the defensive transfer."""
function risk_budget(history, target; bill = length(target), limit = 0.10, max_shift = 0.25)
    length(target) == size(history, 2) || throw(DimensionMismatch())
    size(history, 1) >= 2 && all(isfinite, history) ||
        throw(ArgumentError("need at least two finite observations per asset"))
    bill isa Integer && 1 <= bill <= length(target) || throw(ArgumentError("invalid bill column"))
    all(>=(0), target) && sum(target) ≈ 1 || throw(ArgumentError("invalid policy weights"))
    isfinite(limit) && 0 < limit && 0 <= max_shift <= 1 || throw(ArgumentError("invalid risk limits"))
    risk = std(history * target .- history[:, bill]) * sqrt(252)
    shift = risk > limit ? min(1 - limit / risk, max_shift) : 0.0
    w = (1 - shift) .* target
    w[bill] += shift
    w
end

"""
Buy puts from the core portfolio at the next close using the previous close's
spot, wealth and US equity weight to determine strikes and whole contracts.
The core earns its own net returns. Premium transfers wealth into options,
so only the fill cost reduces NAV at purchase. Keep the last open put marked.
"""
function protective_puts(book, spx, vol; initial = 100e6, equity = 1, cover = 0.50,
                         tenor = 63, strike_ratio = 0.95, step = 25, mult = 100,
                         rate = 0.03, premium_bps = 50.0)
    n = length(book.net)
    length(vol) == length(spx) == length(book.dates) == size(book.weights, 1) == n > 0 ||
        throw(DimensionMismatch("book, spot and volatility rows must align"))
    equity isa Integer && 1 <= equity <= size(book.weights, 2) || throw(ArgumentError("invalid equity column"))
    all(x -> isfinite(x) && x > -1, book.net) && all(x -> 0 <= x <= 1, view(book.weights, :, equity)) ||
        throw(ArgumentError("invalid core returns or equity exposure"))
    all(x -> isfinite(x) && x > 0, spx) && all(x -> isfinite(x) && x > 0, vol) ||
        throw(ArgumentError("invalid price or volatility"))
    all(isfinite, (mult, initial, step, strike_ratio, premium_bps, rate)) &&
        0 <= cover <= 1 && tenor isa Integer && tenor > 0 && mult > 0 && initial > 0 &&
        step > 0 && strike_ratio > 0 && premium_bps >= 0 || throw(ArgumentError("invalid hedge settings"))
    core, wealth, mark, premium, slippage, payoff, strikes, option_pnl, core_pnl =
        (zeros(n) for _ in 1:9)
    qty, remaining = zeros(Int, n), zeros(Int, n)
    units, expiry, strike = 0, 0, 0.0
    for t in 1:n
        invested = t == 1 ? initial : core[t-1]
        core_pnl[t] = invested * book.net[t]
        core[t] = invested + core_pnl[t]
        if units > 0
            value = units * mult * put_greeks(spx[t], strike, (expiry-t)/252, rate, vol[t]).price
            option_pnl[t] = value - mark[t-1]
            if t == expiry
                payoff[t] = value
                core[t] += value
            else
                mark[t] = value
            end
        end
        if t >= 2 && (t-2) % tenor == 0
            exposure = book.weights[t-1, equity] * core[t-1]
            units = floor(Int, cover * exposure / (spx[t-1] * mult))
            strike = max(step, step * round(spx[t-1] * strike_ratio / step))
            expiry = t + tenor
            premium[t] = units * mult * put_greeks(spx[t], strike, tenor/252, rate, vol[t]).price
            slippage[t] = premium[t] * premium_bps / 1e4
            core[t] -= premium[t] + slippage[t]
            mark[t] = premium[t]
        end
        core[t] >= 0 || error("premium exceeds available capital")
        qty[t], strikes[t], remaining[t] = units, strike, max(0, expiry-t)
        wealth[t] = core[t] + mark[t]
    end
    pnl = diff([initial; wealth])
    @assert isapprox(pnl, core_pnl .+ option_pnl .- slippage; atol = initial * 1e-11)
    nav = wealth ./ initial
    net = pnl ./ [initial; wealth[1:end-1]]
    drawdown = nav ./ accumulate(max, nav; init = 1.0) .- 1
    (; dates = book.dates, net, nav, drawdown, wealth, core, qty, strikes, remaining,
       mark, premium, slippage, payoff, option_pnl, core_pnl, mult, rate)
end

"""Instantaneous repricing at the last close. Hold the open strike and size fixed."""
function overlay_stress(overlay, weights, shocks, new_spx, new_vol; rate_shift = 0.0)
    core_change = last(overlay.core) * dot(weights, shocks)
    value = if last(overlay.qty) == 0
        0.0
    else
        last(overlay.qty) * overlay.mult * put_greeks(new_spx, last(overlay.strikes),
            last(overlay.remaining)/252, overlay.rate + rate_shift, new_vol).price
    end
    option_change = value - last(overlay.mark)
    (; core_change, option_change, total = core_change + option_change)
end

end
