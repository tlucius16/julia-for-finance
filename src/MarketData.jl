module MarketData
using CSV, DataFrames, Dates, YFinance

export load_prices, load_returns, load_fred, load_options_data, implied_spot, clean_quotes,
       save_output, load_spx_history, load_asset_panel

import ..TICKERS, ..START, ..STOP, ..DATA_DIR

function load_prices(; refresh = false)
    path = joinpath(DATA_DIR, "prices.csv")
    if isfile(path) && !refresh
        return sort!(CSV.read(path, DataFrame), [:ticker, :timestamp])
    end
    prices = vcat(DataFrame.(get_prices.(TICKERS, startdt = START, enddt = STOP))...)
    sort!(prices, [:ticker, :timestamp])
    save_output(prices, "prices")
    prices
end

# Align both endpoints so a missing quote cannot pair a two-session return with a one-session return.
function price_panel(prices)
    levels = dropmissing(unstack(prices, :timestamp, :ticker, :adjclose))
    sort!(levels, :timestamp)
    nrow(levels) >= 2 || throw(ArgumentError("Need at least two common price dates"))
    for column in eachcol(select(levels, Not(:timestamp), copycols=false))
        all(x -> isfinite(x) && x > 0, column) || throw(ArgumentError("Invalid adjusted price"))
    end
    levels
end

function log_returns(levels)
    R = DataFrame(timestamp=levels.timestamp[2:end])
    for name in names(levels, Not(:timestamp))
        R[!, name] = diff(log.(levels[!, name]))
    end
    R
end

function load_returns(; refresh = false, benchmark = nothing)
    prices = load_prices(; refresh)
    levels = price_panel(prices)
    if !isnothing(benchmark)
        quotes = dropmissing(select(benchmark, :timestamp, :adjclose => :benchmark))
        levels = innerjoin(levels, quotes, on=:timestamp, validate=(true,true), order=:left)
        nrow(levels) >= 2 || throw(ArgumentError("Need at least two common benchmark dates"))
    end
    R = log_returns(levels)
    tick = names(R, Not(:timestamp))
    X = Matrix{Float64}(R[:, tick])
    (; prices, R, X, tick)
end

"""Match price returns to changes in percentage-point quotes over identical date intervals."""
function factor_changes(prices, factors)
    levels = price_panel(prices)
    levels.date = Date.(levels.timestamp)
    common = innerjoin(levels, dropmissing(factors), on=:date, validate=(true,true), order=:left)
    nrow(common) >= 2 || throw(ArgumentError("Need at least two common factor dates"))
    D = log_returns(select(common, Not(names(factors))))
    D.date = common.date[2:end]
    for name in names(factors, Not(:date))
        D[!, name] = diff(common[!, name]) ./ 100
    end
    D
end

save_output(df, name) = (mkpath(DATA_DIR); CSV.write(joinpath(DATA_DIR, "$name.csv"), df))

# FRED uses blanks or periods for missing observations.
function load_fred(id; refresh = false)
    path = joinpath(DATA_DIR, "fred_$id.csv")
    if isfile(path) && !refresh
        return sort!(CSV.read(path, DataFrame), :date)
    end
    url = "https://fred.stlouisfed.org/graph/fredgraph.csv?id=$id&cosd=$START&coed=$STOP"
    d = CSV.read(download(url), DataFrame; missingstring = ["", "."])
    d = dropmissing(DataFrame(date = d[:, 1], value = d[:, 2]))
    d.value = Float64.(d.value)   # USREC comes as integers
    save_output(d, "fred_$id")
    d
end

# The nearest expiry is a snapshot. Use its download time for pricing.
function load_options_data(; refresh = false)
    path = joinpath(DATA_DIR, "options.csv")
    if isfile(path) && !refresh
        return CSV.read(path, DataFrame)
    end
    asof = now()
    opts = mapreduce(vcat, TICKERS) do t
        chain = get_Options(t, throw_error = true)
        df = vcat(DataFrame(chain["calls"]), DataFrame(chain["puts"]))
        insertcols!(df, 1, :ticker => t, :asof => asof)
    end
    opts = identity.(opts)   # narrow the Vector{Any} columns YFinance builds
    sort!(opts, [:ticker, :type, :expiration, :strike])
    save_output(opts, "options")
    opts
end

function clean_quotes(opts)
    clean = dropmissing(opts, [:bid, :ask, :strike, :impliedVolatility])
    filter!(r -> 0 < r.bid < r.ask < Inf && 0 < r.strike < Inf &&
                 0 < r.impliedVolatility < Inf && r.type in ("call", "put"), clean)
    isempty(clean) && error("No usable two-sided option quotes. Refresh the chain.")
    clean.mid = (clean.bid .+ clean.ask) ./ 2
    clean
end

function implied_spot(df)
    c = df[df.type .== "call", [:strike, :mid]]
    p = df[df.type .== "put",  [:strike, :mid]]
    both = innerjoin(c, p, on = :strike, renamecols = "_c" => "_p")
    isempty(both) && return missing
    i = argmin(abs.(both.mid_c .- both.mid_p))
    both.strike[i] + both.mid_c[i] - both.mid_p[i]
end


# Daily unadjusted index and volatility closes.
function load_spx_history(; refresh = false)
    path = joinpath(DATA_DIR, "spx_vix3m.csv")
    isfile(path) && !refresh && return CSV.read(path, DataFrame)
    function closes(ticker, name)
        d = DataFrame(get_prices(ticker, startdt = "2007-01-01", enddt = string(today() + Day(1)), autoadjust = false))
        DataFrame(:date => Date.(d.timestamp), name => d.close)
    end
    h = innerjoin(closes("^GSPC", :spx), closes("^VIX3M", :vix3m), on = :date)
    h = h[[x isa Real && isfinite(x) && v isa Real && isfinite(v) && v > 0 for (x, v) in zip(h.spx, h.vix3m)], :]
    h.spx, h.vix3m = Float64.(h.spx), Float64.(h.vix3m)
    sort!(h, :date)
    mkpath(DATA_DIR)
    CSV.write(path, h)
    h
end


# Join on dates before taking returns. Each series then spans the same sessions.
# Reuse chapter 01 adjusted prices, and cache additional ETF histories individually.
function load_asset_panel(symbols; refresh = false)
    length(unique(symbols)) == length(symbols) || throw(ArgumentError("duplicate asset"))
    prices = any(in(TICKERS), symbols) ? load_prices(; refresh) : nothing
    series = map(symbols) do t
        ismatch = occursin(r"^[A-Z0-9.]+$", t)
        ismatch || throw(ArgumentError("expected an ETF ticker"))
        file = joinpath(DATA_DIR, "multi_$t.csv")
        if t in TICKERS
            p = prices[prices.ticker .== t, :]
            d = DataFrame(date = Date.(p.timestamp), price = p.adjclose)
        elseif !refresh && isfile(file)
            d = CSV.read(file, DataFrame)
        else
            p = DataFrame(get_prices(t, startdt = START, enddt = STOP))
            d = DataFrame(date = Date.(p.timestamp), price = p.adjclose)
        end
        d = dropmissing(d)
        filter!(r -> Date(START) <= r.date < Date(STOP) && isfinite(r.price) && r.price > 0, d)
        isempty(d) && error("No prices for $t in this date range. Check the cache or refresh.")
        allunique(d.date) || error("Duplicate session for $t")
        if !(t in TICKERS) && (refresh || !isfile(file))
            save_output(d, "multi_$t")
        end
        rename(d, :price => Symbol(t))
    end
    sort!(reduce((a, b) -> innerjoin(a, b, on = :date), series), :date)
end

end
