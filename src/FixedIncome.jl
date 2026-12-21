module FixedIncome

using Dates

export CouponBond, coupon_elapsed, bond_flows, bond_quote, yield_to_maturity,
       bootstrap_par, spot_price, key_weights, key_dv01, carry_roll

"""Regular semiannual bullet. `periods` counts remaining payments including redemption.
`elapsed` is the fraction of the current coupon period already earned by the seller."""
struct CouponBond
    coupon::Float64
    periods::Int
    face::Float64
    elapsed::Float64

    function CouponBond(coupon::Real, periods::Integer; face::Real = 100, elapsed::Real = 0)
        isfinite(coupon) && coupon >= 0 || throw(ArgumentError("Use a nonnegative coupon"))
        periods > 0 || throw(ArgumentError("At least one payment must remain"))
        isfinite(face) && face > 0 || throw(ArgumentError("Face value must be positive"))
        0 <= elapsed < 1 || throw(ArgumentError("Elapsed fraction must be in [0, 1)"))
        new(coupon, periods, face, elapsed)
    end
end

"""Actual days elapsed divided by actual days in a regular coupon period."""
function coupon_elapsed(previous::Date, settlement::Date, following::Date)
    previous <= settlement < following || throw(ArgumentError("Check coupon dates around settlement"))
    Dates.value(settlement - previous) / Dates.value(following - previous)
end

coupon_payment(b::CouponBond) = b.face * b.coupon / 2
accrued(b::CouponBond) = coupon_payment(b) * b.elapsed

function bond_flows(b::CouponBond)
    amount = fill(coupon_payment(b), b.periods)
    amount[end] += b.face
    (; periods = (1:b.periods) .- b.elapsed, amount)
end

function check_rate(y)
    isfinite(y) && y > -2 || throw(ArgumentError("Semiannual discount base 1 + y/2 must be positive"))
end

"""Prices, durations in years, convexity in years² and positive DV01 in face currency.
Yields are annual decimals compounded twice a year."""
function bond_quote(b::CouponBond, y::Real)
    check_rate(y)
    (; periods, amount) = bond_flows(b)
    base = 1 + y / 2
    pv = amount ./ base .^ periods
    dirty = sum(pv)
    macaulay = sum(periods .* pv) / (2 * dirty)
    modified = macaulay / base
    # Two derivatives of base^(-k) wrt annual y give k(k+1) base^(-k-2) / 4.
    convexity = sum(periods .* (periods .+ 1) .* pv) / (4 * base^2 * dirty)
    (; clean = dirty - accrued(b), accrued = accrued(b), dirty,
       macaulay, modified, convexity, dv01 = dirty * modified * 1e-4)
end

"""Recover YTM from the clean price. Positive future payments make the PV decreasing."""
function yield_to_maturity(b::CouponBond, clean::Real)
    target = clean + accrued(b)
    isfinite(target) && target > 0 || throw(ArgumentError("Dirty price must be positive"))
    (; periods, amount) = bond_flows(b)
    pv(y) = sum(amount ./ (1 + y / 2) .^ periods)
    lo, hi = -2.0, 0.1
    while pv(hi) > target
        hi *= 2
        isfinite(hi) || throw(ArgumentError("Yield exceeds floating-point range"))
    end
    # The lower endpoint is singular. Only evaluate interior points.
    while true
        mid = lo + (hi - lo) / 2
        (mid == lo || mid == hi) && return hi
        price = pv(mid)
        price == target && return mid
        if price > target
            lo = mid
        else
            hi = mid
        end
    end
end

"""One par coupon per half-year maturity, starting at six months. Forwards are
annualized rates for the single half-year ending at each node."""
function bootstrap_par(par::AbstractVector)
    isempty(par) && throw(ArgumentError("Provide at least one par rate"))
    discount = zeros(length(par))
    total = 0.0
    for (i, y) in enumerate(par)
        check_rate(y)
        c = y / 2
        discount[i] = (1 - c * total) / (1 + c)
        isfinite(discount[i]) && discount[i] > 0 ||
            throw(ArgumentError("Nonpositive or invalid discount factor at period $i"))
        total += discount[i]
    end
    spot = 2 .* expm1.(-log.(discount) ./ (1:length(par)))
    forward = 2 .* ([1.0; discount[1:end-1]] ./ discount .- 1)
    (; discount, spot, forward)
end

"""Price on a coupon date with one semiannual spot per payment.
An optional annual decimal Z-spread is added to each spot before discounting."""
function spot_price(b::CouponBond, spot::AbstractVector; spread::Real = 0)
    iszero(b.elapsed) || throw(ArgumentError("The spot grid starts one full period from settlement"))
    b.periods <= length(spot) || throw(ArgumentError("Curve ends before maturity"))
    rates = spot[1:b.periods] .+ spread
    foreach(check_rate, rates)
    sum(bond_flows(b).amount ./ (1 .+ rates ./ 2) .^ (1:b.periods))
end

"""Piecewise linear spot shocks. Keys are sorted half-year indices. Extend the
first and last shocks flat to the edges. Equal key shocks make a parallel move."""
function key_weights(n::Integer, keys::AbstractVector{<:Integer})
    !isempty(keys) && issorted(keys) && allunique(keys) && 1 <= first(keys) <= last(keys) <= n ||
        throw(ArgumentError("Use distinct ascending key periods within the grid"))
    weights = zeros(n, length(keys))
    weights[1:first(keys), 1] .= 1
    weights[last(keys):end, end] .= 1
    for j in 1:length(keys)-1
        a, b = keys[j], keys[j+1]
        for i in a:b
            weights[i, j] = (b - i) / (b - a)
            weights[i, j+1] = (i - a) / (b - a)
        end
    end
    weights
end

"""Central dollar sensitivity to a 1 bp change at each spot key, positive for a loss."""
function key_dv01(b::CouponBond, spot::AbstractVector, keys::AbstractVector{<:Integer})
    weights = key_weights(length(spot), keys)
    [(spot_price(b, spot .- 1e-4 .* w) - spot_price(b, spot .+ 1e-4 .* w)) / 2
     for w in eachcol(weights)]
end

"""Hold one coupon period. Split cash P&L into unchanged-YTM carry, extra price
change from rolling down an unchanged spot curve, and simple financing cost."""
function carry_roll(b::CouponBond, spot::AbstractVector; funding::Real = 0)
    b.periods >= 2 || throw(ArgumentError("The bond must survive the holding period"))
    check_rate(funding)
    price = spot_price(b, spot)
    aged = CouponBond(b.coupon, b.periods - 1; face = b.face)
    same_yield = bond_quote(aged, yield_to_maturity(b, price)).dirty
    sale = spot_price(aged, spot)
    carry = coupon_payment(b) + same_yield - price
    roll = sale - same_yield
    financing = price * funding / 2
    (; price, sale, carry, roll, financing, net = carry + roll - financing)
end

end # module
