module Strategies

using CSV, DataFrames, Dates, Statistics, Random
using Distributions: Normal, cdf, pdf

export strategy_names, strategy_catalog, analyze_strategy, write_strategy, strategy_stress

const ROOT = dirname(@__DIR__)
data_directory() = get(ENV, "FINANCE_DATA_DIR", joinpath(ROOT, "data"))
output_directory() = get(ENV, "FINANCE_OUTPUT_DIR", joinpath(ROOT, "output"))
include(joinpath(ROOT, "reports", "chapter_report.jl"))

# Each leg specifies its kind, signed contracts and strike offset in wing widths.
const CATALOG = [
    (:long_call, "Long call", "Bullish", "Buy upside above the strike and risk the debit.",
        [(:call, 1, 0)]),
    (:short_call, "Short call", "Neutral to bearish", "Collect a premium and bear unlimited loss as spot rises.",
        [(:call, -1, 0)]),
    (:long_put, "Long put", "Bearish", "Buy a floor on the terminal sale price. The debit is at risk.",
        [(:put, 1, 0)]),
    (:short_put, "Short put", "Neutral to bullish", "Earn a premium in exchange for absorbing losses below the strike.",
        [(:put, -1, 0)]),
    (:covered_call, "Covered call", "Mildly bullish", "Write a call on stock held at its current market value. The call caps upside.",
        [(:stock, 1, 0), (:call, -1, 1)]),
    (:buy_write, "Buy-write", "Mildly bullish", "Buy stock and sell a call together. Stock losses can exceed the premium.",
        [(:stock, 1, 0), (:call, -1, 1)]),
    (:cash_secured_put, "Cash-secured put", "Mildly bullish", "Sell a lower-strike put and reserve the full purchase price in cash.",
        [(:put, -1, -1)]),
    (:protective_put, "Protective put", "Bullish with protection", "Own stock and buy a put to limit the loss from a fall in spot.",
        [(:stock, 1, 0), (:put, 1, -1)]),
    (:collar, "Collar", "Range bound", "Protect stock with a put and sell a call to offset some of the cost.",
        [(:stock, 1, 0), (:put, 1, -1), (:call, -1, 1)]),
    (:put_spread, "Put spread hedge", "Downside protection", "Buy a put below the center and sell a lower put. Protection stops growing at the lower strike.",
        [(:put, 1, -1), (:put, -1, -2)]),
    (:bull_call_spread, "Bull call spread", "Bullish", "Sell a higher call to reduce the cost of a long call and cap the gain.",
        [(:call, 1, 0), (:call, -1, 1)]),
    (:bear_call_spread, "Bear call spread", "Bearish", "Sell the center call and buy a higher call to bound the loss on a rally.",
        [(:call, -1, 0), (:call, 1, 1)]),
    (:bull_put_spread, "Bull put spread", "Bullish", "Collect a credit from a short put with protection at a lower strike.",
        [(:put, 1, -1), (:put, -1, 0)]),
    (:bear_put_spread, "Bear put spread", "Bearish", "Buy the center put and finance part of the premium by selling a lower put.",
        [(:put, 1, 0), (:put, -1, -1)]),
    (:risk_reversal, "Bullish risk reversal", "Bullish", "Sell a lower put to help pay for a higher call. A sell-off creates downside exposure.",
        [(:put, -1, -1), (:call, 1, 1)]),
    (:straddle, "Long straddle", "Large move", "Buy a call and a put at one strike. The move must cover both premiums.",
        [(:put, 1, 0), (:call, 1, 0)]),
    (:short_straddle, "Short straddle", "Small move", "Sell a call and a put at one strike. A rally can cause unlimited losses.",
        [(:put, -1, 0), (:call, -1, 0)]),
    (:strangle, "Long strangle", "Large move", "Buy a lower put and a higher call. A finish between strikes loses the debit.",
        [(:put, 1, -1), (:call, 1, 1)]),
    (:short_strangle, "Short strangle", "Range bound", "Sell a lower put and a higher call. Losses on a rally are unbounded.",
        [(:put, -1, -1), (:call, -1, 1)]),
    (:butterfly, "Call butterfly", "Near the center", "Sell two center calls and buy both wings. The peak is at the middle strike.",
        [(:call, 1, -1), (:call, -2, 0), (:call, 1, 1)]),
    (:iron_butterfly, "Iron butterfly", "Near the center", "Sell the center straddle and buy both wings to limit a large move.",
        [(:put, 1, -1), (:put, -1, 0), (:call, -1, 0), (:call, 1, 1)]),
    (:iron_condor, "Iron condor", "Range bound", "Sell the inner put and call and buy the outer wings. Keep the net credit between the inner strikes.",
        [(:put, 1, -2), (:put, -1, -1), (:call, -1, 1), (:call, 1, 2)]),
    (:calendar_spread, "Call calendar spread", "Near the center", "Sell the near call and buy a later call at the same strike. Reprice the remaining call at first expiry.",
        [(:call, -1, 0), (:far_call, 1, 0)]),
    (:diagonal_spread, "Call diagonal spread", "Mildly bullish", "Sell a higher near call against a longer center call. Residual volatility matters at first expiry.",
        [(:call, -1, 1), (:far_call, 1, 0)]),
    (:ratio_spread, "Call ratio spread", "Moderate rise", "Buy one center call and sell two higher calls. A strong rally can cause unlimited losses.",
        [(:call, 1, 0), (:call, -2, 1)]),
    (:backspread, "Call backspread", "Large rise", "Sell one center call and buy two higher calls. The greatest loss occurs at the upper strike.",
        [(:call, -1, 0), (:call, 2, 1)]),
    (:synthetic_long, "Synthetic long", "Bullish", "Buy a call and sell a put at the same strike to replicate a long forward.",
        [(:call, 1, 0), (:put, -1, 0)]),
    (:synthetic_short, "Synthetic short", "Bearish", "Sell a call and buy a put at the same strike to replicate a short forward.",
        [(:call, -1, 0), (:put, 1, 0)]),
    (:dispersion, "Two-asset dispersion", "Diverging returns", "Buy both component straddles and sell two equal-weight basket straddles. The curve holds the basket fixed.",
        Tuple{Symbol,Int,Int}[]),
]

strategy_names() = first.(CATALOG)
strategy_catalog() = DataFrame([(; strategy=string(key), title, outlook, description)
                               for (key, title, outlook, description, _) in CATALOG])

struct Leg
    asset::Symbol
    kind::Symbol
    quantity::Int       # shares for stock, contracts for options
    strike::Float64
    days::Int
end

function build_legs(recipe, p)
    if p.strategy == :dispersion
        return [Leg(asset, kind, asset == :basket ? -2 : 1, p.strike, p.days_to_expiry)
                for asset in (:a, :b, :basket) for kind in (:call, :put)]
    end
    legs = Leg[]
    for (kind, quantity, offset) in recipe
        if kind == :stock
            push!(legs, Leg(:a, kind, quantity*p.multiplier, 0, 0))
        else
            far = kind == :far_call
            strike = p.strike + offset*p.strike*p.wing
            push!(legs, Leg(:a, far ? :call : kind, quantity, strike, far ? p.far_days : p.days_to_expiry))
        end
    end
    legs
end

# European, zero dividends, continuously compounded interest, ACT/365.
# At expiry use intrinsic value with no post-settlement option exposure.
function quote_leg(kind, S, K, days, r, vol)
    kind == :stock && return (S, 1.0, 0.0, 0.0, 0.0)
    sign = kind == :call ? 1.0 : -1.0
    days == 0 && return (max(0.0, sign*(S-K)), 0.0, 0.0, 0.0, 0.0)
    T = days/365
    discounted = K*exp(-r*T)
    if S == 0
        return kind == :put ? (discounted, -1.0, 0.0, 0.0, r*discounted/365) :
                              (0.0, 0.0, 0.0, 0.0, 0.0)
    end
    width = vol*sqrt(T)
    d1 = (log(S/K) + r*T)/width + width/2
    d2 = d1-width
    delta = sign*cdf(Normal(), sign*d1)
    cash = sign*discounted*cdf(Normal(), sign*d2)
    density = pdf(Normal(), d1)
    price = max(0.0, S*delta - cash)
    gamma = density/(S*width)
    vega = S*density*sqrt(T)/100
    theta = (-S*density*vol/(2sqrt(T)) - r*cash)/365
    (price, delta, gamma, vega, theta)
end

function leg_mark(leg, p, a, b, elapsed, vol)
    # Project dispersion Greeks onto opposing spot moves and a common volatility shift.
    basket = leg.asset == :basket
    S = basket ? (a+b)/2 : leg.asset == :a ? a : b
    dx = basket ? 0 : leg.asset == :a ? 1 : -1
    dv = basket ? sqrt((1 + p.implied_correlation)/2) : 1.0
    units = leg.quantity * (leg.kind == :stock ? 1 : p.multiplier)
    price, delta, gamma, vega, theta = quote_leg(leg.kind, S, leg.strike, leg.days-elapsed, p.rate, vol*dv)
    (; price, value=units*price, delta=units*delta*dx, gamma=units*gamma*dx^2,
       vega=units*vega*dv, theta=units*theta, volatility=vol*dv)
end

function opening(legs, p)
    rows = map(legs) do leg
        mark = leg_mark(leg, p, p.spot, p.spot, 0, p.volatility)
        asset = leg.asset == :a ? p.underlying : leg.asset == :b ? p.second_underlying : "Basket"
        commission = leg.kind == :stock ? 0.0 : p.fee * abs(leg.quantity)
        cost = commission + abs(mark.value) * p.slippage_bps / 10_000
        (; asset, kind=string(leg.kind), leg.quantity, leg.strike, days_to_expiry=leg.days,
           mark.price, cash_flow=-mark.value, cost, mark.delta, mark.gamma, mark.vega, mark.theta,
           volatility=leg.kind == :stock ? 0.0 : mark.volatility)
    end
    table = DataFrame(rows)
    costs = sum(table.cost)
    premium = sum(table.cash_flow[table.kind .!= "stock"])
    entry_cost = costs - sum(table.cash_flow)
    table, (; p, legs, costs, premium, entry_cost)
end

function scenario(book, spot, elapsed, vol)
    b = book.p.strategy == :dispersion ? 2*book.p.spot-spot : spot
    value = delta = gamma = vega = theta = 0.0
    for leg in book.legs
        m = leg_mark(leg, book.p, spot, b, elapsed, vol)
        value += m.value
        delta += m.delta
        gamma += m.gamma
        vega += m.vega
        theta += m.theta
    end
    (; spot, elapsed_days=elapsed, volatility=vol, pnl=value-book.entry_cost, delta, gamma, vega, theta)
end

function expiry_pnl(book, a, b=2*book.p.spot-a)
    p = book.p
    if p.strategy == :dispersion
        # Cancel common moves analytically, avoiding roundoff on the zero-payoff plateau.
        spread = max(0.0, min(max(a,b)-p.strike, p.strike-min(a,b)))
        return 2*p.multiplier*spread - book.entry_cost
    end
    value = 0.0
    for leg in book.legs
        if leg.kind == :stock
            value += leg.quantity * a
        else
            price = first(quote_leg(leg.kind, a, leg.strike, leg.days-p.days_to_expiry, p.rate, p.volatility))
            value += leg.quantity * p.multiplier * price
        end
    end
    value - book.entry_cost
end

function crossing(f, lo, hi)
    positive = f(lo) > 0
    for _ in 1:70
        mid = (lo+hi)/2
        if (f(mid) > 0) == positive
            lo = mid
        else
            hi = mid
        end
    end
    (lo+hi)/2
end

# Risk bounds do not depend on chart limits or the largest simulated move.
function boundaries(book)
    p, legs = book.p, book.legs
    f(s) = expiry_pnl(book, s)
    if p.strategy == :dispersion
        # The triangle inequality bounds the gross payoff in [0, 2K].
        # Both bounds are attained on the fixed-basket slice through (K,K).
        knots = [0.0, p.spot, 2*p.spot]
        far_value = f(last(knots))
    elseif any(leg -> leg.days > p.days_to_expiry, legs)
        # At the short strike, call delta minus the short intrinsic slope
        # changes from positive to negative. The tail approaches parity.
        near, far = legs
        knots = [0.0, near.strike]
        residual = (far.days-near.days)/365
        far_value = p.multiplier*(near.strike - far.strike*exp(-p.rate*residual)) - book.entry_cost
    else
        knots = sort!(unique([0.0; [leg.strike for leg in legs]]))
        slope = sum(leg.kind == :stock ? leg.quantity : leg.kind == :call ?
                    leg.quantity*p.multiplier : 0 for leg in legs)
        far_value = slope == 0 ? f(last(knots)) : copysign(Inf, slope)
    end
    values = f.(knots)
    low, high = extrema([values; far_value])
    roots = Float64[]
    for i in eachindex(knots)
        a, left = knots[i], values[i]
        iszero(left) && push!(roots, a)
        right = i == length(knots) ? far_value : values[i+1]
        if left * right < 0
            b = i == length(knots) ? 2a : knots[i+1]
            while sign(f(b)) == sign(left)
                b *= 2
                isfinite(b) || error("Could not bracket the tail break-even.")
            end
            push!(roots, crossing(f, a, b))
        end
    end
    (; max_profit=max(0.0,high), max_loss=max(0.0,-low), roots)
end

function profiles(book, roots)
    p = book.p
    if p.strategy == :dispersion
        low, high = 0.0, 2*p.spot
    else
        low, high = 0.65*p.spot, 1.35*p.spot
        for x in [roots; [leg.strike for leg in book.legs if leg.kind != :stock]]
            low, high = min(low, 0.95x), max(high, 1.05x)
        end
    end
    grid = sort!(unique([collect(range(low, high; length=141)); p.spot; roots;
                         [leg.strike for leg in book.legs if leg.kind != :stock]]))
    curve = DataFrame(map(grid) do spot
        t0 = scenario(book, spot, 0, p.volatility)
        mid = scenario(book, spot, p.days_to_expiry/2, p.volatility)
        pnl_expiry = expiry_pnl(book, spot)
        (; spot, pnl_today=t0.pnl, pnl_halfway=mid.pnl, pnl_expiry, payoff_expiry=pnl_expiry+book.entry_cost,
           t0.delta, t0.gamma, t0.vega, t0.theta)
    end)
    sensitivity = DataFrame([scenario(book, p.spot*s, p.days_to_expiry*t, p.volatility*v)
        for t in (0, 0.25, 0.5, 0.75, 1) for v in (0.75, 1.0, 1.25)
        for s in (0.80, 0.90, 0.95, 1.0, 1.05, 1.10, 1.20)])
    curve, sensitivity
end

function draw_spots(rng, p)
    T = p.days_to_expiry/365
    d = (p.drift - p.realized_volatility^2/2)*T
    width = p.realized_volatility*sqrt(T)
    z = randn(rng)
    a = p.spot*exp(d + width*z)
    p.strategy != :dispersion && return a, a
    rho = p.realized_correlation
    b = p.spot*exp(d + width*(rho*z + sqrt(1-rho^2)*randn(rng)))
    a, b
end

function simulation(book)
    p = book.p
    rng = MersenneTwister(p.seed)
    pnl = sort!([expiry_pnl(book, draw_spots(rng, p)...) for _ in 1:p.simulations])
    all(isfinite, pnl) || throw(ArgumentError("Nonfinite simulated P&L. Check drift, volatility and tenor."))
    p05, p50, p95 = quantile(pnl, [0.05, 0.50, 0.95], sorted=true)
    # Use exactly 5% of the empirical mass, including any fractional observation.
    mass = length(pnl)/20
    k = floor(Int, mass)
    es95 = -(sum(@view pnl[1:k]) + (mass-k)*pnl[k+1])/mass
    pop = mean(>(0), pnl)
    stats = (; pop, mean_pnl=mean(pnl), p05, p50, p95, es95,
               pop_se=sqrt(pop*(1-pop)/length(pnl)))
    low, high = extrema(pnl)
    if low == high
        dist = DataFrame(lower=[low], upper=[high], count=[length(pnl)], probability=[1.0])
    else
        edges = range(low, high; length=41)
        counts = zeros(Int, 40)
        for x in pnl
            counts[clamp(searchsortedlast(edges, x), 1, 40)] += 1
        end
        dist = DataFrame(lower=edges[1:end-1], upper=edges[2:end], count=counts, probability=counts/length(pnl))
    end
    stats, dist
end

function series(dir, ticker, name)
    path = joinpath(dir, "multi_$ticker.csv")
    isfile(path) || return nothing
    df = CSV.read(path, DataFrame; select=[:date, :price], types=Dict(:date=>Date, :price=>Float64), strict=true)
    allunique(df.date) && !any(ismissing, df.date) &&
        all(x -> !ismissing(x) && isfinite(x) && x > 0, df.price) ||
        throw(ArgumentError("Require unique dates and finite positive prices in $path"))
    rename!(df, :price=>name)
end

function replay(book, dir)
    p = book.p
    paired = p.strategy == :dispersion
    panel = series(dir, p.underlying, :a)
    if paired && !isnothing(panel)
        other = series(dir, p.second_underlying, :b)
        panel = isnothing(other) ? nothing : innerjoin(panel, other; on=:date)
    end
    function row(start_date, end_date, a, b)
        (; start_date, end_date, underlying_return=a/p.spot-1, spot=a, pnl=expiry_pnl(book, a, b),
           second_return=paired ? b/p.spot-1 : missing)
    end
    rows = NamedTuple[]
    if !isnothing(panel)
        sort!(panel, :date)
        i = 1
        while i < nrow(panel)
            j = searchsortedfirst(panel.date, panel.date[i]+Day(p.days_to_expiry))
            j > nrow(panel) && break
            a = p.spot * panel.a[j] / panel.a[i]
            b = paired ? p.spot * panel.b[j] / panel.b[i] : a
            push!(rows, row(panel.date[i], panel.date[j], a, b))
            i = j
        end
    end
    if isempty(rows)
        rng = MersenneTwister("strategy replay $(p.seed)")
        for _ in 1:120
            push!(rows, row(missing, missing, draw_spots(rng, p)...))
        end
        source = "Synthetic GBM (no complete cached window)"
    else
        names = paired ? "$(p.underlying) + $(p.second_underlying)" : p.underlying
        source = get(ENV,"FINANCE_SAMPLE","") == "synthetic" ? "Synthetic returns and option marks" :
                 "Historical prices ($names), modeled options"
    end
    history = DataFrame(rows)
    stats = (; history_source=source, history_count=nrow(history),
               history_pop=mean(>(0), history.pnl), history_mean_pnl=mean(history.pnl))
    stats, history
end

function sizing(book, max_loss)
    p = book.p
    reserve = p.strategy == :cash_secured_put ? only(book.legs).strike*p.multiplier : 0.0
    capital_required = max(reserve, book.entry_cost, max_loss)
    packages = 0 < capital_required < Inf ? floor(Int, p.capital/capital_required) : 0
    allocated_capital = packages == 0 ? 0.0 : packages*capital_required
    (; capital_required, packages, allocated_capital)
end

"""
    analyze_strategy(; strategy=:iron_condor, underlying="SPY", days_to_expiry=45,
                     spot=100.0, volatility=0.20, capital=100_000, simulations=100_000,
                     generate_pdf=false, ...)

Compute one package of European options through the first expiry, with physical
Monte Carlo and a non-overlapping price replay. Return DataFrames for summary,
legs, curve, sensitivity, history and distribution. Rates and vols are decimals.
Set `generate_pdf=true` to save all tables and render the factsheet. See
`docs/STRATEGIES.md` for the full API, units, assumptions and limitations.
"""
function analyze_strategy(; strategy=:iron_condor, underlying="SPY", days_to_expiry=45,
        spot=100.0, volatility=0.20, capital=100_000, simulations=100_000, seed=42,
        rate=0.04, drift=0.07, realized_volatility=volatility, multiplier=100, fee=0.65,
        slippage_bps=0.0, strike=spot, wing=0.05, far_days=2*days_to_expiry,
        second_underlying=uppercase(underlying)=="IEFA" ? "SPY" : "IEFA",
        implied_correlation=0.60, realized_correlation=0.30, data_dir=data_directory(),
        generate_pdf=false, output_dir=joinpath(output_directory(), "strategies"))
    key = Symbol(strategy)
    idx = findfirst(==(key), strategy_names())
    isnothing(idx) && throw(ArgumentError("Unknown strategy $key. See strategy_names()."))
    _, title, outlook, description, recipe = CATALOG[idx]
    underlying, second_underlying = uppercase(underlying), uppercase(second_underlying)
    all(x -> occursin(r"^[A-Z0-9^][A-Z0-9.^_-]*$", x), (underlying, second_underlying)) ||
        throw(ArgumentError("Invalid ticker."))
    all(x -> x isa Integer && x > 0, (days_to_expiry, far_days, multiplier, simulations)) &&
        far_days > days_to_expiry || throw(ArgumentError("Need positive integral days, multiplier and simulation count, with a later far expiry."))
    seed isa Integer && seed >= 0 || throw(ArgumentError("Require a nonnegative integer seed."))
    all(x -> isfinite(x) && x > 0, (spot, strike, volatility, capital)) ||
        throw(ArgumentError("Spot, strike, volatility and capital must be finite and positive."))
    all(x -> isfinite(x) && x >= 0, (fee, slippage_bps, realized_volatility)) &&
        all(isfinite, (drift, rate)) || throw(ArgumentError("Invalid fees, volatilities or rates."))
    0 < wing < 0.5 || throw(ArgumentError("Wing must lie strictly between 0 and 0.5."))
    -1 < implied_correlation <= 1 && -1 <= realized_correlation <= 1 ||
        throw(ArgumentError("Correlations must lie in [-1,1] and basket IV must be positive."))
    if key == :dispersion
        strike == spot || throw(ArgumentError("Dispersion requires at-the-money straddles."))
        underlying != second_underlying || throw(ArgumentError("Dispersion needs distinct underlyings."))
    end
    p = (; strategy=key, underlying, days_to_expiry, spot=Float64(spot), volatility=Float64(volatility),
           capital, simulations, seed, rate, drift, realized_volatility, multiplier, fee, slippage_bps,
           strike, wing, far_days, second_underlying=key == :dispersion ? second_underlying : "",
           implied_correlation, realized_correlation)
    legs, book = opening(build_legs(recipe, p), p)
    bounds = boundaries(book)
    curve, sensitivity = profiles(book, bounds.roots)
    stats, distribution = simulation(book)
    replay_stats, history = replay(book, data_dir)
    size_info = sizing(book, bounds.max_loss)
    greeks = scenario(book, p.spot, 0, p.volatility)
    axis = key == :dispersion ? "$underlying spot ($second_underlying moves inversely)" : "$underlying spot"
    break_evens = isempty(bounds.roots) ? "None" : join(round.(bounds.roots, sigdigits=9), " | ")
    summary = DataFrame([(; p..., strategy=string(key), title, outlook, description, axis,
        book.premium, book.entry_cost, book.costs, bounds.max_profit, bounds.max_loss, break_evens,
        greeks.delta, greeks.gamma, greeks.vega, greeks.theta, stats..., replay_stats..., size_info...)])
    result = (; summary, legs, curve, sensitivity, history, distribution)
    generate_pdf && write_strategy(result; output_dir, generate_pdf=true)
    result
end

"""Reprice now and at first expiry. Dispersion shocks both assets by the same percentage."""
function strategy_stress(result, cases; vol_shift=0.15)
    p=only(eachrow(result.summary))
    isfinite(p.volatility+vol_shift) && p.volatility+vol_shift>0 ||
        throw(ArgumentError("shocked volatility must be finite and positive"))
    function pnl(c,elapsed)
        isfinite(c.equity) && c.equity>=-1 && isfinite(c.rates) ||
            throw(ArgumentError("Require finite shocks and a nonnegative stressed spot"))
        S=p.spot*(1+c.equity)
        value=sum(eachrow(result.legs)) do leg
            vol=(p.volatility+vol_shift)*(leg.asset=="Basket" ? sqrt((1+p.implied_correlation)/2) : 1.0)
            price=first(quote_leg(Symbol(leg.kind),S,leg.strike,leg.days_to_expiry-elapsed,p.rate+c.rates/1e4,vol))
            price*leg.quantity*(leg.kind=="stock" ? 1 : p.multiplier)
        end
        value-p.entry_cost
    end
    DataFrame([(;event=c.name,move=c.equity,source=c.source,rate_bp=c.rates,vol_shift,
                 immediate=pnl(c,0),expiry=pnl(c,p.days_to_expiry)) for c in cases])
end

"""Save each result table as CSV in a per-strategy directory and optionally render a PDF."""
function write_strategy(result; output_dir=joinpath(output_directory(), "strategies"),
                        generate_pdf=false, pdf_dir=joinpath(dirname(normpath(output_dir)), "pdf", "strategies"))
    name = only(result.summary.strategy)
    Symbol(name) in strategy_names() || throw(ArgumentError("Unknown strategy $name."))
    folder = mkpath(joinpath(output_dir, name))
    # Do not attach an earlier run's stress table to a new trade.
    old_stress = joinpath(folder,"crises.csv")
    !hasproperty(result,:crises) && isfile(old_stress) && rm(old_stress)
    for (table, frame) in pairs(result)
        CSV.write(joinpath(folder, "$table.csv"), frame)
    end
    if generate_pdf
        python = pdf_python(true)
        renderer = joinpath(ROOT, "reports", "strategy_pdf.py")
        filename = joinpath(mkpath(pdf_dir), "$name.pdf")
        run(`$python $renderer $folder $filename`)
    end
    folder
end

end
