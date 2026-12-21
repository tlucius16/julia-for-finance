# 07 — Option pricing: Black-Scholes, Greeks, implied volatility, Monte Carlo

include(joinpath(@__DIR__, "..", "common.jl"))

const CALL_COLOR = "#2a78d6"
const PUT_COLOR  = "#eb6834"
r = 0.04   # Illustrative annual risk-free rate.

## 1. Black-Scholes prices
#   d1 = [ln(S/K) + (r + σ²/2)T] / (σ√T),   d2 = d1 - σ√T
#   call = S·Φ(d1) - K·e^(-rT)·Φ(d2)
#   put  = K·e^(-rT)·Φ(-d2) - S·Φ(-d1)
# S = spot, K = strike, T = years to expiry, σ = annual volatility, Φ = standard normal CDF,
# φ = standard normal density. Assume zero dividends and constant rates and volatility.

Φ(x) = cdf(Normal(), x)
φ(x) = pdf(Normal(), x)
d1(S, K, T, r, σ) = (log(S / K) + (r + σ^2 / 2) * T) / (σ * sqrt(T))
d2(S, K, T, r, σ) = d1(S, K, T, r, σ) - σ * sqrt(T)

bs_call(S, K, T, r, σ) = S * Φ(d1(S, K, T, r, σ)) - K * exp(-r * T) * Φ(d2(S, K, T, r, σ))
bs_put(S, K, T, r, σ)  = K * exp(-r * T) * Φ(-d2(S, K, T, r, σ)) - S * Φ(-d1(S, K, T, r, σ))

S, K, T, σ = 100.0, 100.0, 1.0, 0.20
c, p = bs_call(S, K, T, r, σ), bs_put(S, K, T, r, σ)
# Put-call parity (C - P = S - K·e^(-rT)) must hold exactly: a check on the formulas
(call = c, put = p, parity_error = (c - p) - (S - K * exp(-r * T)))

## Price vs spot
# Before expiry the price sits above the payoff (max(S-K, 0)): that gap is time value,
# biggest at the money where the option is most uncertain to finish in or out.

Ss = 60:0.5:140
plot(Ss, bs_call.(Ss, K, T, r, σ), label = "call, 1 year", lw = 2, color = CALL_COLOR,
     xlabel = "Spot", ylabel = "Option price", title = "Black-Scholes call, K = $K, σ = $σ")
plot!(Ss, bs_call.(Ss, K, 0.1, r, σ), label = "call, 0.1 year", lw = 2, color = CALL_COLOR, ls = :dash)
plot!(Ss, max.(Ss .- K, 0), label = "payoff at expiry", lw = 1, color = :gray)

## 2. Greeks: how the price moves when one input changes
#   delta = ∂C/∂S = Φ(d1)                     put: Φ(d1) - 1
#   gamma = ∂²C/∂S² = φ(d1) / (S σ √T)         same for puts
#   vega  = ∂C/∂σ = S φ(d1) √T                  same for puts
#   theta = -∂C/∂T per year of elapsed time, with T measured as time remaining.

delta(S, K, T, r, σ) = Φ(d1(S, K, T, r, σ))
gamma(S, K, T, r, σ) = φ(d1(S, K, T, r, σ)) / (S * σ * sqrt(T))
vega(S, K, T, r, σ)  = S * φ(d1(S, K, T, r, σ)) * sqrt(T)
theta(S, K, T, r, σ) = -S * φ(d1(S, K, T, r, σ)) * σ / (2 * sqrt(T)) -
                       r * K * exp(-r * T) * Φ(d2(S, K, T, r, σ))

# Check each formula against a finite difference: nudge one input, reprice, divide.
h = 1e-4
DataFrame(greek = ["delta", "gamma", "vega", "theta"],
    formula = [delta(S, K, T, r, σ), gamma(S, K, T, r, σ), vega(S, K, T, r, σ), theta(S, K, T, r, σ)],
    finite_difference = [
        (bs_call(S + h, K, T, r, σ) - bs_call(S - h, K, T, r, σ)) / 2h,
        (bs_call(S + h, K, T, r, σ) - 2c + bs_call(S - h, K, T, r, σ)) / h^2,
        (bs_call(S, K, T, r, σ + h) - bs_call(S, K, T, r, σ - h)) / 2h,
        -(bs_call(S, K, T + h, r, σ) - bs_call(S, K, T - h, r, σ)) / 2h])

## Delta and gamma vs spot
# Delta goes from 0 (far out of the money) to 1 (deep in): it's the number of shares that
# hedges one call. Gamma is how fast delta changes - it peaks at the money, and sharpens as
# expiry approaches, which is why short-dated at-the-money options are hard to hedge.

p1 = plot(Ss, delta.(Ss, K, T, r, σ), label = "1 year", lw = 2, color = CALL_COLOR, title = "Delta",
          xlabel = "Spot", legend = :topleft)
plot!(p1, Ss, delta.(Ss, K, 0.1, r, σ), label = "0.1 year", lw = 2, color = CALL_COLOR, ls = :dash)
p2 = plot(Ss, gamma.(Ss, K, T, r, σ), label = "1 year", lw = 2, color = CALL_COLOR, title = "Gamma",
          xlabel = "Spot")
plot!(p2, Ss, gamma.(Ss, K, 0.1, r, σ), label = "0.1 year", lw = 2, color = CALL_COLOR, ls = :dash)
plot(p1, p2, layout = (1, 2), size = (1000, 400), bottom_margin = 5Plots.mm)

## 3. Implied volatility
# Newton updates volatility by the pricing error divided by vega. Fall back to
# bisection when the derivative is flat or the proposed step leaves the bracket.

function implied_vol(price, S, K, T, r, type; σ = 0.2)
    type in ("call", "put") || throw(ArgumentError("Expected call or put"))
    S > 0 && K > 0 && T > 0 || return NaN
    bs = type == "call" ? bs_call : bs_put
    discounted = K * exp(-r*T)
    lower, upper = type == "call" ? (max(S-discounted, 0), S) : (max(discounted-S, 0), discounted)
    lower <= price < upper || return NaN
    price == lower && return 0.0
    lo, hi = 0.0, 1.0
    while bs(S, K, T, r, hi) < price
        hi *= 2
    end
    σ = 0 < σ < hi ? σ : hi / 2
    for _ in 1:80
        err = bs(S, K, T, r, σ) - price
        abs(err) < 1e-8 && return σ
        if err < 0
            lo = σ
        else
            hi = σ
        end
        slope = vega(S, K, T, r, σ)
        step = slope > 0 ? σ - err / slope : NaN
        σ = lo < step < hi ? step : (lo + hi) / 2
    end
    NaN
end

# Recover the volatility used to generate the quote.
implied_vol(bs_call(S, K, T, r, 0.2), S, K, T, r, "call", σ = 0.5)

## Implied vol on the real chain from ch. 05
# Use out-of-the-money quotes near spot to reduce sensitivity to small price errors.

opts = load_options_data()
clean = clean_quotes(opts)
spots = combine(sdf -> (spot = implied_spot(sdf),), groupby(clean, :ticker))
clean = dropmissing(leftjoin(clean, spots, on = :ticker), :spot)
otm = filter(row -> (row.type == "put") == (row.strike < row.spot) && abs(row.strike / row.spot - 1) <= 0.1, clean)

otm.T = Dates.value.(otm.expiration .- otm.asof) ./ (1000 * 60 * 60 * 24 * 365)
# The feed only supplies the expiry date. Omit same-day contracts with ambiguous hours.
filter!(row -> row.T > 0, otm)
isempty(otm) && error("No future expirations with usable quotes. Refresh the chain on a different trading day.")
otm.iv = implied_vol.(otm.mid, otm.spot, otm.strike, otm.T, r, otm.type)
select(otm, :ticker, :type, :strike, :spot, :mid, :T, :iv, :impliedVolatility)

## Our implied vol vs Yahoo's
# Different marks, rates and expiry times can move the estimated volatility.

ok = otm[isfinite.(otm.iv), :]
isempty(ok) && error("No implied volatilities recovered. Check quote bounds and expiration dates.")
lim = (0, 1.05 * maximum(vcat(ok.iv, ok.impliedVolatility)))
scatter(ok.impliedVolatility, ok.iv, group = ok.type, color = [CALL_COLOR PUT_COLOR], ms = 4, msw = 0,
        xlabel = "Yahoo implied vol", ylabel = "Our implied vol", xlims = lim, ylims = lim,
        title = "Implied vol: ours vs Yahoo", legend = :topleft, aspect_ratio = 1, size = (550, 500))
plot!(collect(lim), collect(lim), color = :gray, ls = :dash, label = "agree")

## 4. Monte Carlo pricing
# Under Black-Scholes the stock at expiry is S_T = S·exp((r - σ²/2)T + σ√T·Z), Z ~ Normal(0,1).
# Simulate many S_T, average the payoff, discount: price ≈ e^(-rT)·mean(max(S_T - K, 0)).
# The error shrinks like 1/√n: 100× more paths for 10× more accuracy.

function mc_call(S, K, T, r, σ, n; rng = Xoshiro(1))
    Z = randn(rng, n)
    ST = S .* exp.((r - σ^2 / 2) * T .+ σ * sqrt(T) .* Z)
    payoff = exp(-r * T) .* max.(ST .- K, 0)
    (price = mean(payoff), se = std(payoff) / sqrt(n))   # se = standard error of the mean
end

ns = [10^k for k in 2:6]
mc = DataFrame([(n = n, mc_call(S, K, T, r, σ, n)...) for n in ns])
mc.error = mc.price .- c
mc

## Convergence
# The ribbon spans two estimated standard errors on either side of the simulation mean.

plot(mc.n, mc.price, ribbon = 2 .* mc.se, xscale = :log10, lw = 2, marker = :circle, ms = 4,
     msw = 0, color = CALL_COLOR, fillalpha = 0.2, label = "Monte Carlo ± 2 se",
     xlabel = "Number of paths", ylabel = "Call price", title = "Monte Carlo converges to Black-Scholes")
hline!([c], color = :gray, ls = :dash, label = "Black-Scholes")

## Chapter report
include(joinpath(@__DIR__, "..", "course", "early.jl"))
early_results(7)
