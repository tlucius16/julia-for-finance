# 08 — Economics with FRED: rates, the yield curve, inflation, and what moves bond ETFs

include(joinpath(@__DIR__, "..", "common.jl"))

## 1. Load FRED series
# Daily yields and spreads are quoted in percentage points.

ff   = load_fred("DFF")        # effective fed funds rate, daily, %
y2   = load_fred("DGS2")       # 2-year Treasury yield, daily, %
y10  = load_fred("DGS10")      # 10-year Treasury yield, daily, %
hy   = load_fred("BAMLH0A0HYM2") # high-yield credit spread over Treasuries, daily, %
cpi  = load_fred("CPIAUCSL")   # consumer price index, monthly
rec  = load_fred("USREC")      # 1 in NBER recession months, 0 otherwise

## 2. Policy and market rates
# Compare the overnight rate with the market yields at two maturities.

plot(ff.date, ff.value, label = "fed funds", lw = 2, color = "#2a78d6",
     ylabel = "%", title = "US interest rates", legend = :topleft)
plot!(y2.date, y2.value, label = "2-year", lw = 2, color = "#eb6834")
plot!(y10.date, y10.value, label = "10-year", lw = 2, color = "#1baf7a")

## 3. The yield curve
# A negative ten-year minus two-year spread signals an inverted curve.

curve = innerjoin(rename(y10, :value => :y10), rename(y2, :value => :y2), on = :date, order = :left)
curve.spread = curve.y10 .- curve.y2

plot(curve.date, curve.spread, label = "10y - 2y", lw = 2, color = "#2a78d6",
     ylabel = "Percentage points", title = "Yield curve slope", legend = :bottomleft)
hline!([0], color = :gray, ls = :dash, label = "")
for (i, month) in enumerate(rec.date[rec.value .== 1])
    vspan!([month, month + Month(1)], color = :gray, alpha = 0.2,
           label = i == 1 ? "recession" : "")
end

## 4. Inflation vs the fed funds rate
# Match by calendar month so missing observations cannot shorten the annual comparison.
lagged = DataFrame(date = cpi.date .+ Year(1), prior = cpi.value)
infl = innerjoin(cpi, lagged, on = :date, order = :left)
infl.inflation = 100 .* (infl.value ./ infl.prior .- 1)
ff_monthly = combine(groupby(transform(ff, :date => ByRow(firstdayofmonth) => :month), :month),
                     :value => mean => :ff)
m = innerjoin(infl, ff_monthly, on = :date => :month, order = :left)

plot(m.date, m.inflation, label = "inflation (CPI, 12-month)", lw = 2, color = "#eb6834",
     ylabel = "%", title = "Inflation and the Fed's response", legend = :topleft)
plot!(m.date, m.ff, label = "fed funds", lw = 2, color = "#2a78d6")
hline!([2], color = :gray, ls = :dash, label = "2% reference")

## 5. Back to the ETFs: rates vs credit
# Negating each slope gives rate or spread duration while holding the other factor fixed.
prices = load_prices()
tick = unique(prices.ticker)
f = innerjoin(rename(y10, :value => :dy), rename(hy, :value => :ds), on = :date)
D = MarketData.factor_changes(prices, f)

F = [ones(nrow(D)) D.dy D.ds]   # design matrix: intercept, rate change, spread change
exposures = DataFrame(map(tick) do t
    β = F \ D[:, t]             # least squares
    fitted = F * β
    (ticker = t, rate_duration = -β[2], spread_duration = -β[3],
     R2 = 1 - sum((D[:, t] .- fitted) .^ 2) / sum((D[:, t] .- mean(D[:, t])) .^ 2))
end)
sort!(exposures, :rate_duration)

## Rates vs credit exposure

groupedbar(exposures.ticker, [exposures.rate_duration exposures.spread_duration],
           label = ["rates (10y yield)" "credit (high-yield spread)"], color = ["#2a78d6" "#eb6834"],
           lw = 0, ylabel = "Years (% loss per 1pp rise)", title = "What moves each bond ETF",
           legend = :topleft)

## Chapter report
include(joinpath(@__DIR__, "..", "course", "early.jl"))
early_results(8)
