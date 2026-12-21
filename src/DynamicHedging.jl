module DynamicHedging

using Distributions: Normal, cdf, pdf

export put_greeks, hedge_ledger

"""European put with zero dividends. T is in years, vega per unit of decimal volatility,
theta per year elapsed. At expiry return the cash payoff and zero post-settlement risk."""
function put_greeks(S, K, T, r, sigma)
    all(isfinite, (S, K, T, r, sigma)) && S > 0 && K > 0 && T >= 0 && sigma > 0 ||
        throw(ArgumentError("require finite inputs, positive spot, strike, volatility and nonnegative time"))
    T == 0 && return (price = max(K - S, 0.0), delta = 0.0, gamma = 0.0, vega = 0.0, theta = 0.0)
    width = sigma * sqrt(T)
    d1 = (log(S / K) + r * T) / width + width / 2
    d2 = d1 - width
    delta = -cdf(Normal(), -d1)
    discounted = K * exp(-r * T) * cdf(Normal(), -d2)
    density = pdf(Normal(), d1)
    (price = discounted + S * delta, delta = delta, gamma = density / (S * width),
     vega = S * density * sqrt(T), theta = r * discounted - S * density * sigma / (2 * sqrt(T)))
end

# All puts share K and sigma. Since vega = S^2 * sigma * T * gamma, matching gamma
# and vega means matching both gamma and time-weighted gamma. Use different maturities.
function hedge_positions(strategy, p, a, b, T, Ta, Tb)
    near, far = 0.0, 0.0
    if p.gamma > 0   # the option can be so far from its strike that gamma underflows to zero
        if strategy == :gamma
            near = p.gamma / a.gamma
        elseif strategy == :vega
            near = p.vega / a.vega
        elseif strategy == :gamma_vega
            near = (p.gamma / a.gamma) * (Tb - T) / (Tb - Ta)
            far  = (p.gamma / b.gamma) * (T - Ta) / (Tb - Ta)
        end
    end
    isfinite(near) && isfinite(far) ||
        throw(ArgumentError("hedge sensitivities are too small to size finite option positions"))
    units = strategy == :none ? 0.0 : p.delta - near * a.delta - far * b.delta
    (units = units, primary = -1.0, near = near, far = far)
end

"""
    hedge_ledger(spots, vols; strategy=:delta, every=1, strike=first(spots),
                 rate=0.03, spot_bps=1.0, option_bps=50.0)

Sell one put at the first close and cash-settle at the last. Each interval is 1/252
year. Vols are decimals. Strategies :none, :delta, :gamma, :vega and :gamma_vega
use progressively different instruments. All but :none reset delta every `every`
sessions. Costs are one-way basis points of index turnover and option premium traded.
Rows give post-trade positions and exposures, with P&L in index points earned on the
previous close's holdings. The opening row includes entry costs.
"""
function hedge_ledger(spots, vols; strategy = :delta, every = 1, strike = nothing,
                      rate = 0.03, spot_bps = 1.0, option_bps = 50.0)
    n = length(spots)
    n == length(vols) && n >= 2 || throw(ArgumentError("need at least two paired observations"))
    isnothing(strike) && (strike = first(spots))
    strategy in (:none, :delta, :gamma, :vega, :gamma_vega) || throw(ArgumentError("unknown strategy"))
    every isa Integer && every >= 1 || throw(ArgumentError("every must be a positive integer"))
    all(x -> isfinite(x) && x >= 0, (spot_bps, option_bps)) || throw(ArgumentError("invalid costs"))

    flat = (units = 0.0, primary = 0.0, near = 0.0, far = 0.0)
    old = flat
    cash, equity = 0.0, 0.0
    rows = NamedTuple[]
    for i in 1:n
        S, sigma = spots[i], vols[i]
        T = (n - i) / 252
        Ta, Tb = T + 21/252, T + 63/252
        p = put_greeks(S, strike, T, rate, sigma)
        a = put_greeks(S, strike, Ta, rate, sigma)
        b = put_greeks(S, strike, Tb, rate, sigma)

        # Reprice yesterday's book before trading. Estimate its change independently
        # with yesterday's Greeks, so the residual cannot hide a cash accounting error.
        interest = delta_pnl = gamma_pnl = vega_pnl = theta_pnl = residual = 0.0
        if i > 1
            prev = last(rows)
            dS = S - prev.spot
            repriced = old.units * dS + old.primary * (p.price - prev.put_price) +
                       old.near * (a.price - prev.near_price) + old.far * (b.price - prev.far_price)
            delta_pnl = prev.delta * dS
            gamma_pnl = prev.gamma * dS^2 / 2
            vega_pnl = prev.vega * (sigma - prev.vol)
            theta_pnl = prev.theta / 252
            residual = repriced - (delta_pnl + gamma_pnl + vega_pnl + theta_pnl)
            interest = cash * expm1(rate / 252)
        end

        # The put settles at intrinsic value without a spread. Liquidate both hedges.
        new = if i == n
            flat
        elseif (i - 1) % every == 0
            hedge_positions(strategy, p, a, b, T, Ta, Tb)
        else
            old
        end
        index_trade = (new.units - old.units) * S
        put_trade = (new.primary - old.primary) * p.price
        near_trade = (new.near - old.near) * a.price
        far_trade = (new.far - old.far) * b.price
        option_turnover = (i == n ? 0.0 : abs(put_trade)) + abs(near_trade) + abs(far_trade)
        cost = (spot_bps * abs(index_trade) + option_bps * option_turnover) / 10_000
        cash += interest - index_trade - put_trade - near_trade - far_trade - cost
        value = cash + new.units * S + new.primary * p.price + new.near * a.price + new.far * b.price
        risk(g) = new.primary * p[g] + new.near * a[g] + new.far * b[g]
        push!(rows, (; day = i - 1, spot = S, vol = sigma, put_price = p.price,
                     near_price = a.price, far_price = b.price, new..., cash, equity = value,
                     delta = new.units + risk(:delta), gamma = risk(:gamma), vega = risk(:vega),
                     theta = risk(:theta), index_turnover = abs(index_trade), option_turnover,
                     delta_pnl, gamma_pnl, vega_pnl, theta_pnl, residual, interest, cost,
                     pnl = value - equity))
        old, equity = new, value
    end
    rows
end

end
