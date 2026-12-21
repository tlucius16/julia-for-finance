module PricingCourse

using Random, Statistics, Distributions, LinearAlgebra

export market_paths, ito_check, black_call, tree_put, implicit_put, path_calls,
       heston_path, sabr_vol, variance_trade, rate_strip, swap_book,
       expected_loss, cds_legs, implied_hazard, structural_credit,
       cashflow_risk, immunize, funding_gap

"""Exact one-step laws for GBM, an Ornstein-Uhlenbeck level and a compensated
lognormal jump diffusion. The three models share standard normal innovations."""
function market_paths(rng; steps = 252, years = 1.0, spot = 100.0, drift = 0.06, vol = 0.20,
                      speed = 3.0, level = 100.0, noise = 20.0,
                      intensity = 2.0, jump_mean = -0.10, jump_sd = 0.12)
    steps > 0 && years > 0 && spot > 0 && speed > 0 &&
        min(vol, noise, intensity, jump_sd) >= 0 || throw(ArgumentError("Check path parameters"))
    h = years / steps
    decay = exp(-speed * h)
    ou_sd = noise * sqrt(-expm1(-2speed * h) / (2speed))
    compensator = intensity * expm1(jump_mean + jump_sd^2 / 2)
    dw = randn(rng, steps) .* sqrt(h)
    counts = rand(rng, Poisson(intensity * h), steps)
    gbm, ou, jumps = (fill(float(spot), steps + 1) for _ in 1:3)
    for i in 1:steps
        growth = (drift - vol^2 / 2) * h + vol * dw[i]
        gbm[i+1] = gbm[i] * exp(growth)
        ou[i+1] = level + decay * (ou[i] - level) + ou_sd * dw[i] / sqrt(h)
        # Conditional on N jumps their log sizes sum to a single normal.
        logjump = counts[i] * jump_mean + sqrt(counts[i]) * jump_sd * randn(rng)
        jumps[i+1] = jumps[i] * exp(growth - compensator * h + logjump)
    end
    (; time = (0:steps) .* h, gbm, ou, jumps, dw, counts)
end

"""Group the same Brownian increments and check the left-point Ito sum for W²."""
function ito_check(dw, bins; years = 1.0)
    !isempty(dw) && bins > 0 && length(dw) % bins == 0 && years > 0 ||
        throw(ArgumentError("Use a positive divisor of the increment count"))
    increments = vec(sum(reshape(dw, :, bins), dims = 1))
    W = [0.0; cumsum(increments)]
    integral = dot(W[1:end-1], increments)
    (; quadratic = sum(abs2, increments), integral, target = (W[end]^2 - years) / 2)
end

"""Black call on a positive forward. Apply the appropriate discount or annuity outside."""
function black_call(F, K, T, vol)
    min(F, K) > 0 && min(T, vol) >= 0 || throw(ArgumentError("Check Black inputs"))
    width = vol * sqrt(T)
    width == 0 && return max(F - K, 0.0)
    d1 = log(F / K) / width + width / 2
    F * cdf(Normal(), d1) - K * cdf(Normal(), d1 - width)
end

"""Cox-Ross-Rubinstein put, with optional early exercise at every node."""
function tree_put(S, K, r, vol, T, steps; american = false)
    steps isa Integer && min(S, K, vol, T, steps) > 0 || throw(ArgumentError("Check tree inputs"))
    dt = T / steps
    logu = vol * sqrt(dt)
    u, d = exp(logu), exp(-logu)
    p = (exp(r * dt) - d) / (u - d)
    0 <= p <= 1 || throw(ArgumentError("Invalid tree probability, increase steps"))
    exercise(i, j) = max(K - S * exp((2j - i) * logu), 0.0)
    values = [exercise(steps, j) for j in 0:steps]
    for i in steps-1:-1:0, j in 0:i
        hold = exp(-r * dt) * ((1 - p) * values[j+1] + p * values[j+2])
        values[j+1] = american ? max(hold, exercise(i, j)) : hold
    end
    first(values)
end

"""European put by backward Euler on a uniform spot grid with linear interpolation."""
function implicit_put(S, K, r, vol, T; nodes = 400, steps = 400, ceiling = 4K)
    nodes isa Integer && steps isa Integer &&
        0 < S < ceiling && 0 < K < ceiling && min(T, vol, steps) > 0 && nodes >= 3 ||
        throw(ArgumentError("Spot and strike must lie inside a positive grid"))
    dt, ds = T / steps, ceiling / nodes
    j = 1:nodes-1
    # I - dt L, with L the Black-Scholes differential operator.
    left = -dt/2 .* (vol^2 .* j.^2 .- r .* j)
    diag = 1 .+ dt .* (vol^2 .* j.^2 .+ r)
    right = -dt/2 .* (vol^2 .* j.^2 .+ r .* j)
    solver = lu(Tridiagonal(left[2:end], diag, right[1:end-1]))
    v = max.(K .- ds .* j, 0.0)
    for i in 1:steps
        # P(0,tau) = K exp(-r tau), P(ceiling,tau) approximated by zero.
        v[1] -= left[1] * K * exp(-r * i * dt)
        ldiv!(solver, v)
    end
    grid = [K * exp(-r * T); v; 0.0]
    k = min(floor(Int, S / ds), nodes - 1)
    w = S / ds - k
    (1 - w) * grid[k+1] + w * grid[k+2]
end

"""Calls on the same risk-neutral paths. Average and barrier use future fixing dates.
The barrier is also checked at inception. Output standard errors are across paths."""
function path_calls(rng, S, K, r, vol, T, barrier; paths = 30_000, steps = 12)
    paths isa Integer && steps isa Integer && min(S, K, T, barrier, steps) > 0 && vol >= 0 && paths >= 2 ||
        throw(ArgumentError("Check simulation inputs"))
    dt = T / steps
    values = zeros(paths, 4)
    for i in 1:paths
        price, total, high = S, 0.0, S
        for _ in 1:steps
            price *= exp((r - vol^2/2) * dt + vol * sqrt(dt) * randn(rng))
            total += price
            high = max(high, price)
        end
        vanilla = max(price - K, 0)
        values[i, 1] = vanilla
        values[i, 2] = max(total / steps - K, 0)
        values[i, high >= barrier ? 4 : 3] = vanilla
    end
    values .*= exp(-r * T)
    estimate(x) = (price = mean(x), se = std(x) / sqrt(paths))
    vanilla, asian, out, knockin = estimate.(eachcol(values))
    (; vanilla, asian, out, knockin)
end

"""Log-price Euler and full truncation for the Heston variance process.
Keep the raw variance state. Use its positive part in the coefficients and output."""
function heston_path(rng; steps = 252, years = 1.0, spot = 100.0, drift = 0.03,
                     v0 = 0.04, speed = 2.0, longvar = 0.04, volvol = 0.4, rho = -0.7)
    min(steps, years, spot, speed) > 0 && min(v0, longvar, volvol) >= 0 && abs(rho) <= 1 ||
        throw(ArgumentError("Invalid Heston inputs"))
    dt = years / steps
    prices, variance = fill(float(spot), steps + 1), fill(float(v0), steps + 1)
    raw = v0
    for i in 1:steps
        z = randn(rng)
        zv = rho * z + sqrt(1 - rho^2) * randn(rng)
        v = variance[i]
        prices[i+1] = prices[i] * exp((drift - v/2) * dt + sqrt(v * dt) * z)
        raw += speed * (longvar - v) * dt + volvol * sqrt(v * dt) * zv
        variance[i+1] = max(raw, 0.0)
    end
    (; prices, variance)
end

"""Hagan et al. lognormal SABR approximation with a stable at-the-money limit."""
function sabr_vol(F, K, T; alpha = 0.5, beta = 0.8, rho = -0.5, nu = 0.6)
    min(F, K, alpha) > 0 && T >= 0 && 0 <= beta <= 1 && abs(rho) < 1 && nu >= 0 ||
        throw(ArgumentError("Invalid SABR inputs"))
    b = 1 - beta
    m = log(F / K)
    f = (F * K)^(b / 2)
    z = nu * f * m / alpha
    ratio = if abs(z) < 1e-6
        1 - rho*z/2 + (2 - 3rho^2)*z^2/12
    else
        z / log((sqrt(1 - 2rho*z + z^2) + z - rho) / (1 - rho))
    end
    correction = b^2 * alpha^2 / (24f^2) + rho * beta * nu * alpha / (4f) + (2 - 3rho^2) * nu^2 / 24
    alpha * ratio * (1 + T * correction) / (f * (1 + (b*m)^2 / 24 + (b*m)^4 / 1920))
end

"""Long variance payoff, with dollar notional per squared percentage point.
Returns and the quoted volatility strike are decimals."""
function variance_trade(returns, strike; units = 100.0, annual = 252, fee = 0.0)
    !isempty(returns) && all(isfinite, returns) && min(strike, units, fee) >= 0 && annual > 0 ||
        throw(ArgumentError("Check variance trade inputs"))
    rv = annual * mean(abs2, returns)
    (; realised = sqrt(rv), pnl = units * 10_000 * (rv - strike^2) - fee)
end

"""Continuously compounded spot rates at reset and payment dates, in years."""
function rate_strip(times, rates)
    length(times) == length(rates) >= 2 && first(times) >= 0 && isfinite(last(times)) && all(diff(times) .> 0) &&
        all(isfinite, rates) || throw(ArgumentError("Use increasing times and one rate per date"))
    df = exp.(-times .* rates)
    accrual = diff(times)
    forward = (df[1:end-1] ./ df[2:end] .- 1) ./ accrual
    (; df, accrual, forward)
end

"""Payer swap and European payer swaption. First date is the forward start
and option expiry, followed by actual payment dates. Cash amounts are today’s PV."""
function swap_book(times, rates, strike; projection = rates, notional = 1.0, vol = 0.20)
    notional > 0 || throw(ArgumentError("Notional must be positive"))
    curve = rate_strip(times, rates)
    forwards = rate_strip(times, projection).forward
    weights = curve.accrual .* curve.df[2:end]
    annuity = sum(weights)
    par = dot(weights, forwards) / annuity
    payer = notional * annuity * (par - strike)
    option = notional * annuity * black_call(par, strike, first(times), vol)
    (; par, annuity, payer, option, time_value = option - max(payer, 0.0))
end

function expected_loss(pd, lgd, exposure)
    0 <= pd <= 1 && 0 <= lgd <= 1 && exposure >= 0 || throw(ArgumentError("Check PD, LGD and exposure"))
    pd * lgd * exposure
end

"""Flat hazard CDS with midpoint default payments and half-period accrued premium."""
function cds_legs(hazard, recovery, rate, years; frequency = 4)
    hazard >= 0 && 0 <= recovery < 1 && years > 0 && frequency > 0 && isinteger(years * frequency) ||
        throw(ArgumentError("Check hazard, recovery and coupon schedule"))
    dt = 1 / frequency
    annuity, protection = 0.0, 0.0
    for i in 1:Int(years * frequency)
        t = i * dt
        survival = exp(-hazard * t)
        default = exp(-hazard * (t - dt)) * (-expm1(-hazard * dt))
        discounted_default = default * exp(-rate * (t - dt/2))
        annuity += dt * (survival * exp(-rate * t) + discounted_default / 2)
        protection += (1 - recovery) * discounted_default
    end
    (; annuity, protection, spread = protection / annuity, pd = -expm1(-hazard * years))
end

function implied_hazard(spread, recovery, rate, years; frequency = 4)
    spread >= 0 || throw(ArgumentError("Spread must be nonnegative"))
    price(h) = cds_legs(h, recovery, rate, years; frequency).spread
    lo, hi = 0.0, 1.0
    while price(hi) < spread && hi < 1_024
        hi *= 2
    end
    price(hi) >= spread || throw(ArgumentError("Spread is outside the model range"))
    spread == 0 && return 0.0
    for _ in 1:70
        mid = (lo + hi) / 2
        price(mid) < spread ? (lo = mid) : (hi = mid)
    end
    (lo + hi) / 2
end

"""Merton zero-coupon debt. Default occurs only if assets finish below face."""
function structural_credit(assets, face, T, rate, vol; drift = rate)
    min(assets, face, T, vol) > 0 || throw(ArgumentError("Use positive inputs"))
    d2(mu) = (log(assets / face) + (mu - vol^2 / 2) * T) / (vol * sqrt(T))
    d = d2(rate)
    equity = exp(-rate * T) * black_call(assets * exp(rate * T), face, T, vol)
    # Price recovery and repayment directly to avoid cancellation when debt is small.
    debt = assets * cdf(Normal(), -d - vol * sqrt(T)) + face * exp(-rate * T) * cdf(Normal(), d)
    (; equity, debt, physical_pd = cdf(Normal(), -d2(drift)), pricing_pd = cdf(Normal(), -d),
       debt_spread = -log(debt / face) / T - rate)
end

function cashflow_risk(times, flows, rates)
    length(times) == length(flows) == length(rates) && !isempty(times) &&
        first(times) > 0 && isfinite(last(times)) && all(diff(times) .> 0) &&
        all(isfinite, rates) && all(x -> 0 <= x < Inf, flows) && any(flows .> 0) ||
        throw(ArgumentError("Use increasing dates, nonnegative flows and matching curves"))
    discounted = flows .* exp.(-times .* rates)
    pv = sum(discounted)
    duration = dot(times, discounted) / pv
    convexity = dot(times.^2, discounted) / pv
    (; pv, duration, convexity, dv01 = pv * duration * 1e-4)
end

"""Match PV and dollar duration using zero-coupon bonds at two grid indices.
Check convexity separately before treating the match as local immunization."""
function immunize(times, liabilities, rates, i, j)
    l = cashflow_risk(times, liabilities, rates)
    1 <= i < j <= length(times) && times[i] <= l.duration <= times[j] ||
        throw(ArgumentError("The maturities must bracket liability duration"))
    weight = (times[j] - l.duration) / (times[j] - times[i])
    assets = zeros(length(times))
    assets[i] = l.pv * weight * exp(rates[i] * times[i])
    assets[j] = l.pv * (1 - weight) * exp(rates[j] * times[j])
    a = cashflow_risk(times, assets, rates)
    (; assets, weight, convexity_gap = a.convexity - l.convexity)
end

"""Largest cumulative cash shortfall assuming idle receipts earn zero."""
function funding_gap(assets, liabilities)
    length(assets) == length(liabilities) && !isempty(assets) ||
        throw(ArgumentError("Match each receipt date with a payment date"))
    max(0.0, maximum(cumsum(liabilities .- assets)))
end

end
