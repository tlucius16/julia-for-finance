# 05 — Option data: cleaning, implied spot, volatility smile, open interest

include(joinpath(@__DIR__, "..", "common.jl"))

const CALL_COLOR = "#2a78d6"
const PUT_COLOR  = "#eb6834"

## 1. Load and clean
# Require finite, two-sided quotes and use their midpoint as the mark.

opts = load_options_data()
first(opts, 10)

clean = clean_quotes(opts)
println("kept $(nrow(clean)) of $(nrow(opts)) contracts")
combine(groupby(clean, [:ticker, :type]), nrow => :contracts)

## 2. Implied spot from put-call parity
# Ignore discounting and dividends for a short-tenor estimate S ≈ K + C - P.
# Use the strike with the smallest call-put price gap.

spots = combine(sdf -> (spot = implied_spot(sdf),), groupby(clean, :ticker))
leftjoin!(clean, spots, on = :ticker)
dropmissing!(clean, :spot)
clean.moneyness = clean.strike ./ clean.spot   # K/S: < 1 below spot, > 1 above
spots

## 3. Volatility smile
# Use the out-of-the-money side at each strike to limit sensitivity to intrinsic value.

otm = filter(r -> (r.type == "put" && r.moneyness < 1) || (r.type == "call" && r.moneyness >= 1), clean)
filter!(r -> 0.8 <= r.moneyness <= 1.2, otm)   # ±20% of spot; the wings are thin
isempty(otm) && error("No paired strikes with usable out-of-the-money quotes. Refresh the chain.")
sort!(otm, [:ticker, :strike])

function smile_panel(t)
    d = otm[otm.ticker .== t, :]
    p = plot(title = "$t · $(Date(first(d.expiration)))", xlabel = "Strike / spot", ylabel = "Implied vol", legend = false,
             ylims = (0, 1.1 * maximum(d.impliedVolatility)),
             yformatter = y -> "$(round(100y, digits = 1))%")
    for (type, color) in (("put", PUT_COLOR), ("call", CALL_COLOR))
        s = d[d.type .== type, :]
        plot!(p, s.moneyness, s.impliedVolatility, color = color, lw = 2,
              marker = :circle, ms = 4, msw = 0, label = type)
    end
    vline!(p, [1.0], color = :gray, ls = :dash, lw = 1, label = "spot")
    p
end

tickers = sort(unique(otm.ticker))
panels = smile_panel.(tickers)
plot!(panels[1], legend = :topright)   # one legend is enough for the grid
plot(panels..., layout = length(panels), size = (1200, 750), left_margin = 5Plots.mm, bottom_margin = 3Plots.mm,
     plot_title = "Volatility smile by nearest expiry")

## 4. Open interest by strike
# Show outstanding call contracts above zero and puts below zero.

# Missing open interest is unknown. Keep those quotes for the smile only.
observed = dropmissing(clean, :openInterest)
function oi_panel(t)
    d = observed[(observed.ticker .== t) .& (0.8 .<= observed.moneyness .<= 1.2), :]
    isempty(d) && return plot(title = "$t (no open interest reported)", legend = false)
    c, p = d[d.type .== "call", :], d[d.type .== "put", :]
    gaps = diff(sort(unique(d.strike)))
    w = 0.8 * (isempty(gaps) ? 1 : minimum(gaps))
    top, bottom = maximum(c.openInterest; init = 1), maximum(p.openInterest; init = 1)
    pl = plot(title = t, xlabel = "Strike", ylabel = "Open interest", legend = false,
              ylims = (-1.05 * bottom, 1.05 * top),
              yformatter = y -> string(round(Int, abs(y))))
    bar!(pl, c.strike, c.openInterest, bar_width = w, color = CALL_COLOR, lw = 0, label = "call")
    bar!(pl, p.strike, -p.openInterest, bar_width = w, color = PUT_COLOR, lw = 0, label = "put")
    vline!(pl, [first(d.spot)], color = :gray, ls = :dash, lw = 1, label = "spot")
    pl
end

panels = oi_panel.(tickers)
plot!(panels[1], legend = :topright)
plot(panels..., layout = length(panels), size = (1200, 750), left_margin = 5Plots.mm, bottom_margin = 3Plots.mm,
     plot_title = "Open interest (calls up, puts down), strikes within ±20% of spot")

## Put/call open-interest ratio
# Outstanding contracts alone do not establish trade direction.

pc = combine(groupby(observed, :ticker)) do group
    calls = sum(group.openInterest[group.type .== "call"])
    puts = group.openInterest[group.type .== "put"]
    (; put_call_oi = calls > 0 && !isempty(puts) ? sum(puts) / calls : missing)
end

## Chapter report
include(joinpath(@__DIR__, "..", "course", "early.jl"))
early_results(5)
