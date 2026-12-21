using .Backtesting
using Dates, LinearAlgebra, Statistics

@testset "Information available at a trade" begin
    dates = Date(2025, 1, 27):Day(1):Date(2025, 2, 3)
    R = [0.01 0.0; 0.03 0.0; 0.0 0.40; 0.04 0.01; 0.02 -0.02;
         -0.10 0.05; 0.0 0.03; 0.0 0.02]
    seen = Matrix{Float64}[]
    function top1(h)
        push!(seen, copy(h))
        w = momentum(h; k = 1)
        h .= NaN  # a destructive transformation must not corrupt the ledger
        w
    end
    book = walk_forward(dates, R, top1; lookback = 2, frequency = :daily,
                        cost_bps = 0, slippage_bps = 0)
    @test seen == [R[t-2:t-1, :] for t in 3:8]
    @test book.dates == dates[3:end]
    @test book.signal_dates == dates[2:end-1]
    @test book.start_weights[1, :] == [0, 0]
    @test book.weights[1:2, :] == [1 0; 0 1]
    @test book.net[1:3] ≈ [0, 0.04, -0.02]
    @test ismissing(book.forecast_var[1]) && ismissing(book.breach[1])
    @test book.forecast_var[2] ≈ -quantile(R[2:3, 1], 0.05)
    @test book.breach[3]
    # Changing session 6 can affect its P&L but cannot change that close's target.
    other = copy(R)
    other[6:end, :] .= [0.50 -0.50]
    after = walk_forward(dates, other, h -> momentum(h; k = 1); lookback = 2,
                         frequency = :daily, cost_bps = 0, slippage_bps = 0)
    @test book.weights[1:4, :] == after.weights[1:4, :]
    @test book.nav[1:3] == after.nav[1:3]
    @test book.weights[5, :] != after.weights[5, :]
end

@testset "Drift, timing, turnover, and cash accounting" begin
    dates = Date.(["2024-12-26", "2024-12-27", "2024-12-30", "2024-12-31",
                   "2025-01-02", "2025-01-03", "2025-01-06"])
    R = zeros(7, 2)
    R[4, 1] = 0.50
    R[5, 2] = 0.20
    book = walk_forward(dates, R, equal_weight; lookback = 2, cost_bps = 3, slippage_bps = 7)
    @test findall(book.rebalance) == [1, 3]
    @test isequal(book.signal_dates, [dates[2], missing, dates[4], missing, missing])
    @test book.turnover[1] == book.traded[1] == 1
    @test book.fees[1] ≈ 0.0003
    @test book.slippage[1] ≈ 0.0007
    @test book.drawdown[1] ≈ -0.001  # the initial dollar counts as a peak
    @test book.weights[2, :] ≈ [0.6, 0.4]
    @test book.start_weights[2:end, :] == book.weights[1:end-1, :]
    @test book.gross[3] ≈ 0.08
    # Before the trade, the first asset has grown to 0.60/1.08 of wealth.
    @test book.turnover[3] ≈ 0.60 / 1.08 - 0.5
    @test book.traded[3] ≈ 2 * book.turnover[3]
    @test book.costs[3] ≈ 1.08 * book.traded[3] * 0.001
    @test all(iszero, book.costs[.!book.rebalance])
    @test book.nav[end] ≈ 0.999 * 1.25 * (1.08 - book.costs[3])
    @test vec(sum(book.contributions, dims = 2)) .- book.costs ≈ book.net
    a = attribution(book)
    @test a.assets ≈ 0.999 .* [0.25, 0.10]
    @test a.costs ≈ -0.001 - 0.999 * 1.25 * book.costs[3]
    @test a.total ≈ book.nav[end] - 1
    for (frequency, trades) in ((:weekly, [1, 5]), (:yearly, [1, 3]),
                                (:quarterly, [1, 3]), (2, [1, 3, 5]))
        other = walk_forward(dates, R, equal_weight; lookback = 2, frequency)
        @test findall(other.rebalance) == trades
    end
    delay = walk_forward(dates, R, equal_weight; lookback = 2, start_date = dates[5])
    @test first(delay.signal_dates) == dates[4]
    @test first(delay.dates) == dates[5]
end

@testset "Portfolio rules and limits" begin
    # Zero covariance, variance ratio 1:4. The lower-risk asset should receive
    # 4/5 of minimum-variance capital and 2/3 of equal-risk capital.
    H = [0.1 0.2; 0.1 -0.2; -0.1 0.2; -0.1 -0.2]
    @test min_variance(H; shrinkage = 1e-8) ≈ [0.8, 0.2] atol=1e-7
    @test min_variance(H; cap = 0.6) ≈ [0.6, 0.4]
    @test risk_parity(H; shrinkage = 1e-8) ≈ [2/3, 1/3] atol=1e-7
    @test min_variance(zeros(4, 2)) ≈ equal_weight(H)
    @test risk_parity(zeros(4, 2)) ≈ equal_weight(H)
    @test momentum(H; k = 1, skip = 1, window = 1) == [0, 1]
    @test momentum(H; k = 1, window = 1) == [1, 0]
    dates = Date(2025, 1, 1):Day(1):Date(2025, 1, 4)
    capped = walk_forward(dates, H, h -> [1, 0]; lookback = 2, cap = 0.6)
    @test capped.weights[1, :] ≈ [0.6, 0.4]
    @test capped.weights[2, 1] > 0.6  # cap applies only on trade dates
    @test vec(sum(capped.weights, dims = 2)) ≈ ones(2)
end

@testset "Net, relative and downside measures" begin
    dates = Date(2025, 1, 1):Day(1):Date(2025, 1, 6)
    R = [0.0 0; 0.0 0; 0.0 0; -0.2 0; 0.25 0; 0.01 0]
    runrule(f) = walk_forward(dates, R, f; lookback = 2, cost_bps = 0, slippage_bps = 0)
    book, bench = runrule(h -> [1, 0]), runrule(h -> [0, 1])
    p = performance(book; benchmark = bench, rf = 0.02)
    @test p.max_drawdown ≈ 0.20
    @test p.total_return ≈ 0.01
    @test p.cagr ≈ 1.01^63 - 1
    @test p.volatility ≈ p.tracking_error ≈ std(book.net) * sqrt(252)
    @test p.sharpe ≈ (mean(book.net) * 252 - 0.02) / p.volatility
    @test p.information_ratio ≈ mean(book.net) * 252 / p.tracking_error
    @test p.annual_turnover == 63
    @test p.annual_cost == 0
    @test p.es95 ≈ 0.20
    @test p.breach_rate ≈ 1/3
    @test ismissing(performance(bench).sharpe)
    @test ismissing(performance(book; benchmark = book).information_ratio)
    @test_throws ArgumentError performance(book; benchmark = merge(bench, (; dates = dates[1:4])))
end

@testset "Reject invalid walk-forward inputs" begin
    dates = Date(2024, 1, 1):Day(1):Date(2024, 1, 5)
    R = zeros(5, 2)
    runrule(f = equal_weight; kwargs...) = walk_forward(dates, R, f; lookback = 2, kwargs...)
    @test_throws ArgumentError runrule(; cap = 0.49)
    @test_throws ArgumentError runrule(; frequency = :sometimes)
    @test_throws ArgumentError runrule(; frequency = 0)
    @test_throws ArgumentError runrule(; cost_bps = -1)
    @test_throws ArgumentError runrule(; slippage_bps = Inf)
    @test_throws ArgumentError runrule(; start_date = last(dates))
    @test_throws ArgumentError runrule(h -> [0, 0])
    @test_throws ArgumentError runrule(h -> [-1, 2])
    @test_throws ArgumentError runrule(h -> [NaN, 1])
    @test_throws DimensionMismatch runrule(h -> [1])
    @test_throws ArgumentError walk_forward(reverse(dates), R, equal_weight; lookback = 2)
    @test_throws DimensionMismatch walk_forward(dates[2:end], R, equal_weight; lookback = 2)
    @test_throws ArgumentError walk_forward(dates, R, equal_weight; lookback = 4)
    @test_throws ArgumentError walk_forward(dates, R .- 1, equal_weight; lookback = 2)
    @test_throws ArgumentError momentum(R; skip = 3, window = 3)
    @test_throws ArgumentError momentum(R; k = 3)
end
