module PortfolioInsuranceTests
using Test, CSV, DataFrames

@testset "Portfolio insurance at expiry" begin
    mktempdir() do folder
        withenv("FINANCE_OUTPUT_DIR"=>folder, "FINANCE_DATA_DIR"=>folder, "FINANCE_PDF"=>"0") do
            include(joinpath(@__DIR__, "..", "notebooks", "09_portfolio_insurance.jl"))
        end
        out = joinpath(folder, "lessons", "09")
        t = CSV.read(joinpath(out, "table.csv"), DataFrame)
        c = CSV.read(joinpath(out, "curve.csv"), DataFrame)
        @test t.Spot == [80, 95, 100, 105, 120]
        @test t.Stock ≈ [-2000, -500, 0, 500, 2000]
        @test t.Protective_put[1] ≈ t.Protective_put[2]
        @test t.Collar[1] ≈ t.Collar[2]
        @test t.Protective_put[5] - t.Protective_put[4] ≈ 1500
        @test t.Collar[5] ≈ t.Collar[4]
        @test t.Protective_put[3] ≈ -82.60 atol=0.005
        @test t.Collar[3] ≈ 33.02 atol=0.005
        @test issorted(c.Spot) && allunique(c.Spot)
        @test c[in.(c.Spot, Ref(t.Spot)), :] == t
        @test readdir(folder) == ["lessons"]
    end
end
end
