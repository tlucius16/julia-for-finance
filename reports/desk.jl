using Dates, CSV, DataFrames, Statistics
include(joinpath(@__DIR__, "chapter_report.jl"))

const DESK_ROOT = normpath(joinpath(@__DIR__, ".."))
const DESK_DATA = get(ENV, "FINANCE_DATA_DIR", joinpath(DESK_ROOT, "data"))
const DESK_OUT = joinpath(get(ENV, "FINANCE_OUTPUT_DIR", joinpath(DESK_ROOT, "output")), "pdf", "desk")
const FUNDS = [:SPY, :IEFA, :IEF, :LQD, :HYG, :GLD, :DBC, :VNQ, :BIL]

function desk_data(name)
    file = joinpath(DESK_DATA, name * ".csv")
    isfile(file) || error("Missing $file. Run chapter 13 with the same data directory first.")
    CSV.read(file, DataFrame)
end

function reconcile(label, a, b)
    isapprox(a, b; atol = 0.005, rtol = 0) || error("$label failed to reconcile in USD: $a vs $b")
end

net_returns(values) = diff(values) ./ values[1:end-1]
annual_vol(r) = std(r) * sqrt(252)
function tail_risk(r)
    q = quantile(r, 0.05)
    tail = r[r .<= q]
    (var95 = -q, es95 = -mean(tail), days = length(tail))
end

function daily_report(dir, d)
    # The breach threshold must exclude the close being tested.
    r = net_returns(d.hedged)
    risk = DataFrame(map((21, 63, 126, 252)) do n
        x = r[end-n+1:end]
        (; n, vol = annual_vol(x), tail_risk(x)..., worst = -minimum(x))
    end)
    ids = length(r)-62:length(r)
    hits = DataFrame(Date = d.date[ids .+ 1], Loss = -100 .* r[ids],
                     Threshold = [100 * tail_risk(r[i-252:i-1]).var95 for i in ids])
    CSV.write(joinpath(dir, "daily.csv"), risk)
    CSV.write(joinpath(dir, "daily_chart.csv"), hits)
    (; daily_change = d.hedged[end] - d.hedged[end-1], daily_return = last(r),
       daily_window = d.date[end-252], breaches = count(hits.Loss .> hits.Threshold),
       var_usd = last(risk.var95) * last(d.hedged), es_usd = last(risk.es95) * last(d.hedged))
end

function monthly_report(dir, d)
    first_close = searchsortedfirst(d.date, firstdayofmonth(last(d.date))) - 1
    first_close > 0 || error("A prior month-end close is required")
    days = first_close:nrow(d)
    chart = DataFrame(Date = d.date[days])
    table = DataFrame()
    for (name, series) in (("60/40", d.reference), ("Policy", d.strategic),
                           ("Risk limit", d.managed), ("Risk + puts", d.hedged))
        x = series[days]
        cumulative = x ./ first(x) .- 1
        chart[!, name] = 100 .* cumulative
        push!(table, (; name, opening = first(x), closing = last(x),
                      pnl = last(x)-first(x), change = last(cumulative)))
    end
    table.active = table.change .- first(table.change)
    r = net_returns(d.hedged[days])
    CSV.write(joinpath(dir, "monthly.csv"), table)
    CSV.write(joinpath(dir, "monthly_chart.csv"), chart)
    (; monthly_start = first(chart.Date), monthly_sessions = length(r),
       best_date = chart.Date[argmax(r)+1], best = maximum(r),
       worst_date = chart.Date[argmin(r)+1], worst = minimum(r))
end

function fund_prices(dates)
    bonds = desk_data("prices")
    series = map(FUNDS) do ticker
        t = String(ticker)
        p = if ticker in (:IEF, :LQD, :HYG)
            rows = bonds[bonds.ticker .== t, :]
            DataFrame(date = Date.(rows.timestamp), price = rows.adjclose)
        else
            desk_data("multi_$t")
        end
        allunique(p.date) || error("Duplicate $t prices")
        idx = indexin(dates, p.date)
        any(isnothing, idx) && error("Missing $t prices in the attribution window")
        price = p.price[Int.(idx)]
        all(x -> !ismissing(x) && isfinite(x) && x > 0, price) || error("Invalid $t price")
        price
    end
    reduce(hcat, series)
end

function annual_report(dir, d, cost_bps)
    anchor = searchsortedlast(d.date, last(d.date) - Year(1))
    anchor > 0 || error("Need a prior-year closing value for annual attribution")
    w = d[anchor:end, :]
    prices = fund_prices(w.date)
    positions = Matrix{Float64}(w[:, FUNDS])
    # Reconstruct ETF trades before any cash flows from the options.
    invested = positions[1:end-1, :]
    earned = invested .* (prices[2:end, :] ./ prices[1:end-1, :] .- 1)
    drifted = invested .+ earned
    target = positions[2:end, :] ./ w.core[2:end]
    traded = vec(sum(abs.(target .* sum(drifted, dims = 2) .- drifted), dims = 2))
    etf_cost = -(cost_bps / 1e4) .* traded .* w.rebalance[2:end]
    puts = diff(w.put_mark) .+ w.payoff[2:end] .- w.premium[2:end]
    put_net = puts .- w.option_slippage[2:end]
    for i in eachindex(puts)
        reconcile("ETF profit on $(w.date[i+1])", sum(earned[i, :]) + etf_cost[i], w.core_pnl[i+1])
        reconcile("Put profit on $(w.date[i+1])", puts[i], w.put_pnl[i+1])
    end
    components = [earned[:, 1], earned[:, 2], earned[:, 3], earned[:, 4] + earned[:, 5],
                  vec(sum(earned[:, 6:8], dims = 2)), earned[:, 9], etf_cost, put_net]
    labels = ["US equities", "Developed ex-US", "Treasuries", "Corporate and high yield",
              "Gold, commodities, REITs", "Treasury bills", "ETF trading costs", "SPX puts after slippage"]
    amounts = sum.(components)
    opening, closing = first(w.hedged), last(w.hedged)
    pnl = closing - opening
    reconcile("Annual portfolio profit", sum(amounts), pnl)
    table = DataFrame(source = labels, usd = amounts, bp = 10_000 .* amounts ./ opening)
    chart = DataFrame(Date = w.date)
    for (label, values) in (("Equities", components[1] + components[2]),
                            ("Bonds and bills", components[3] + components[4] + components[6]),
                            ("Real assets", components[5]), ("Puts, net", put_net))
        chart[!, label] = [0.0; cumsum(values)] ./ 1e6
    end
    CSV.write(joinpath(dir, "annual.csv"), table)
    CSV.write(joinpath(dir, "annual_chart.csv"), chart)
    (; annual_start = first(w.date), opening, pnl, annual_return = pnl / opening,
       difference = sum(amounts) - pnl, leading = labels[argmax(amounts)], leader = maximum(amounts))
end

function hedge_report(dir, d, initial)
    # Select common stress dates using the unprotected portfolio only.
    without = [initial; d.managed]
    with_puts = [initial; d.hedged]
    base = net_returns(without)
    stress = base .<= quantile(base, 0.05)
    table = DataFrame()
    chart = DataFrame(Date = d.date)
    for (name, x) in (("Risk limit", without), ("Risk + puts", with_puts))
        r = net_returns(x)
        dd = x ./ accumulate(max, x) .- 1
        chart[!, name] = dd[2:end] .* 100
        push!(table, (; name, closing = last(x), growth = (last(x)/initial)^(252/length(r)) - 1,
                       vol = annual_vol(r), drawdown = -minimum(dd), tail = tail_risk(r).es95,
                       common = -mean(r[stress])))
    end
    net = sum(d.payoff) + last(d.put_mark) - sum(d.premium) - sum(d.option_slippage)
    reconcile("Option result", net, sum(d.put_pnl) - sum(d.option_slippage))
    CSV.write(joinpath(dir, "hedge.csv"), table)
    CSV.write(joinpath(dir, "hedge_chart.csv"), chart)
    (; inception = first(d.date), initial, common_days = count(stress),
       drawdown_gain = first(table.drawdown) - last(table.drawdown),
       wealth_gap = last(d.hedged) - last(d.managed), put_net = net, premiums = sum(d.premium),
       settlements = sum(d.payoff), mark = last(d.put_mark), option_cost = sum(d.option_slippage))
end

function stress_report(dir, d)
    tests = desk_data("13_stresses")
    for s in eachrow(tests)
        reconcile("Stress $(s.scenario)", s.core_change + s.option_change, s.total)
        reconcile("Stress NAV $(s.scenario)", last(d.hedged) * s.pct_of_nav / 100, s.total)
    end
    tests.after = last(d.hedged) .+ tests.total
    sort!(tests, :total)
    CSV.write(joinpath(dir, "stress.csv"), tests)
    (; contracts = last(d.contracts), strike = last(d.strike), remaining = last(d.remaining))
end

function desk_reports()
    d = desk_data("13_daily_ledger")
    issorted(d.date) && allunique(d.date) || error("Require unique, increasing ledger dates")
    nrow(d) >= 316 || error("At least 316 closing values are needed for rolling risk")
    initial = d.hedged[1] - d.core_pnl[1] - d.put_pnl[1] + d.option_slippage[1]
    # Older ledgers started entirely in cash, so the first fill reveals the unit cost.
    cost_bps = hasproperty(d,:etf_cost_bps) ? only(unique(d.etf_cost_bps)) : -1e4 * d.core_pnl[1] / initial
    put_cover = hasproperty(d,:put_cover) ? only(unique(d.put_cover)) : missing
    python = pdf_python(true)
    renderer = joinpath(@__DIR__, "desk.py")
    mktempdir() do dir
        meta = (; asof = last(d.date), nav = last(d.hedged), drawdown = last(d.drawdown),
                 cost_bps, put_cover,
                 daily_report(dir, d)..., monthly_report(dir, d)..., annual_report(dir, d, cost_bps)...,
                 hedge_report(dir, d, initial)..., stress_report(dir, d)...)
        CSV.write(joinpath(dir, "meta.csv"), [meta])
        run(`$python $renderer $dir $DESK_OUT`)
    end
    @info "Wrote five desk reports" directory = DESK_OUT
end

desk_reports()
