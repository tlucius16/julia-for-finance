module EarlyAudit
using CSV, DataFrames, Dates, Test
using ..Risk

const TICKERS = ["A", "B"]
const START = "2024-01-01"
const STOP = "2024-02-01"
const DATA_DIR = mktempdir()
include(joinpath(@__DIR__, "..", "src", "MarketData.jl"))
using .MarketData

@testset "Shared price intervals and rate changes" begin
    dates = Date(2024,1,1) .+ Day.(0:3)
    prices = DataFrame(ticker=["A","A","A","A","B","B","B"],
                       timestamp=dates[[4,2,3,1,4,1,3]], adjclose=[120,105,110,100,95,100,90])
    CSV.write(joinpath(DATA_DIR, "prices.csv"), prices)
    panel = load_returns()
    @test panel.R.timestamp == dates[3:4]
    @test panel.R.A ≈ log.([110/100,120/110])
    @test panel.R.B ≈ log.([90/100,95/90])
    benchmark = DataFrame(timestamp=dates[[4,2,1]], adjclose=[65,55,50])
    r = load_returns(;benchmark).R
    @test only(r.A) ≈ log(120/100)
    @test only(r.benchmark) ≈ log(65/50)
    changes = MarketData.factor_changes(prices, DataFrame(date=dates[[4,1]], dy=[4.2,4.0]))
    @test only(changes.dy) ≈ 0.002
    @test only(changes.B) ≈ log(95/100)
end

@testset "Downside risk boundaries" begin
    @test Risk.log_drawdown(log.([0.8,1.25,0.9])) ≈ 0.2
    @test Risk.log_drawdown([0.1]) == 0
    @test ismissing(christoffersen(falses(10)).pvalue_ind)
    @test ismissing(christoffersen(trues(10)).P_breach_after_calm)
    @test christoffersen([1,0,0,1]) == christoffersen(Bool[1,0,0,1])
    @test_throws ArgumentError kupiec([0,2],0.95)
    @test_throws ArgumentError hist_var_es([0.1]; α=1.0)
    @test_throws ArgumentError normal_var_es([0.1])
    @test_throws ArgumentError rolling_var([0.1], hist_var_es; win=0)
end

@testset "Unusable option marks" begin
    quotes = DataFrame(type="call", strike=100.0, bid=1.0,
                       ask=[1.1, Inf, NaN, 2.0, 0.8], impliedVolatility=[0.2,0.2,0.2,0.0,0.2])
    @test only(clean_quotes(quotes).mid) ≈ 1.05
end
end
