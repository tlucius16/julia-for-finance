# 01 — Data: prices, plots and the returns matrix

include(joinpath(@__DIR__, "..", "common.jl"))

## Prices

prices = load_prices()
first(prices, 5)

## Bond fund prices

@df prices plot(:timestamp, :adjclose, group = :ticker, title = "Adjusted bond fund prices",
                xlabel = "Date", ylabel = "Adj. Closing Price", legend = :topleft)

## Normalize each fund to one dollar

transform!(groupby(prices, :ticker), :adjclose => (x -> x ./ first(x)) => :norm_adjclose)

@df prices plot(:timestamp, :norm_adjclose, group = :ticker, title = "Normalized Prices (start = 1)",
                xlabel = "Date", ylabel = "Growth of \$1", legend = :topleft)

# Equal percentage changes have equal heights on a log scale.
@df prices plot(:timestamp, :norm_adjclose, group = :ticker, yscale = :log10,
                title = "Normalized Prices (log scale)", ylabel = "Growth of \$1", legend = :topleft)

## Returns matrix
# Align prices on common timestamps before taking differences of log prices.

(; R, X, tick) = load_returns()
T, N = size(X)

first(R, 5)
DataFrame(ticker = tick, ann_return = 252 .* vec(mean(X, dims = 1)), ann_vol = sqrt(252) .* vec(std(X, dims = 1)))

save_output(R, "returns")

## Duration from data
# The negative regression slope estimates duration. R² measures how much
# of each fund's return variance the ten-year yield explains.
tnx = if isfile(joinpath(DATA_DIR, "tnx.csv"))
    CSV.read(joinpath(DATA_DIR, "tnx.csv"), DataFrame)
else
    quotes = DataFrame(get_prices("^TNX", startdt = START, enddt = STOP, autoadjust = false))
    save_output(quotes, "tnx")
    quotes
end
filter!(row -> row.adjclose isa Real && isfinite(row.adjclose), tnx)
yields = DataFrame(date = Date.(tnx.timestamp), dy = tnx.adjclose)
D = MarketData.factor_changes(prices, yields)

duration = DataFrame(ticker = tick,
    duration = [-cov(D[:, t], D.dy) / var(D.dy) for t in tick],
    R2 = [cor(D[:, t], D.dy)^2 for t in tick])
sort!(duration, :duration)

bar(duration.ticker, duration.duration, color = "#2a78d6", lw = 0, legend = false,
    ylabel = "Duration (years)", title = "Duration estimated from the 10-year yield")

## Chapter report
include(joinpath(@__DIR__, "..", "course", "early.jl"))
early_results(1)
