using Test, Dates, Statistics

for component in ("Risk", "Backtesting", "FixedIncome", "DynamicHedging", "MultiAsset")
    include(joinpath(@__DIR__, "..", "src", "$component.jl"))
end

@testset "Julia for Finance" begin
    @testset "Tail risk and reporting boundaries" begin
        for x in (falses(252), trues(252))
            k = Risk.kupiec(x, 0.95)
            @test isfinite(k.LR) && k.LR >= 0 && 0 <= k.pvalue <= 1
        end
        @test_throws ArgumentError Risk.kupiec(Bool[], 0.95)
        r = [0.0, -0.02, 0.01, 0.03, -0.5]
        @test Risk.rolling_var(r, Risk.hist_var_es; win = 4) ==
              Risk.rolling_var([r[1:4]; 0.5], Risk.hist_var_es; win = 4)
        @test Risk.hist_var_es(r).ES == 0.5
    end
    include("early_audit.jl")
    include("portfolio_insurance.jl")
    include("backtesting.jl")
    include("fixed_income.jl")
    include("dynamic_hedging.jl")
    include("multi_asset.jl")
    include("scenarios.jl")
    include("run_archive.jl")
    include("pricing_course.jl")
    include("research_course.jl")
    include("strategies.jl")
    include("dashboard.jl")
end
