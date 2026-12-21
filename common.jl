using DataFrames, Dates, CSV, Statistics, LinearAlgebra, Random, Distributions
using Plots, StatsPlots
using YFinance

## Settings

const TICKERS  = ["HYG", "TLT", "LQD", "IEF", "SHY", "EMB", "TIP", "MBB"]
const START    = "2016-01-01"
const STOP     = "2026-10-01"
const DATA_DIR = get(ENV, "FINANCE_DATA_DIR", joinpath(@__DIR__, "data"))

α   = 0.95   # VaR / ES confidence level
win = 252    # rolling window length (≈ one trading year)

if !isdefined(@__MODULE__, :MarketData)
    include(joinpath(@__DIR__, "src", "MarketData.jl"))
end
if !isdefined(@__MODULE__, :Risk)
    include(joinpath(@__DIR__, "src", "Risk.jl"))
end
using .MarketData
using .Risk: hist_var_es, normal_var_es, kupiec, christoffersen
rolling_var(r, f; win = win, α = α) = Risk.rolling_var(r, f; win, α)

include(joinpath(@__DIR__, "reports", "chapter_report.jl"))
