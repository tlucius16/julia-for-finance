module DashboardChecks
using Test

withenv("FINANCE_SAMPLE"=>nothing, "FINANCE_DATA_DIR"=>nothing, "FINANCE_OUTPUT_DIR"=>nothing) do
    include(joinpath(@__DIR__, "..", "dashboard.jl"))
end

@testset "Dashboard inputs and saved sessions" begin
    mktempdir() do dir
        for file in ("notes.pdf","09-previous.pdf","09-portfolio-insurance.pdf","exercises.pdf")
            touch(joinpath(dir,file))
        end
        @test Set(library(dir)) == Set(["09-portfolio-insurance.pdf","exercises.pdf"])
    end
    @test_throws ArgumentError bonds(Dict("years"=>"2.5"))
    @test_throws ArgumentError option_result(Dict("days"=>"NaN"))
    @test_throws ArgumentError test_rule(Dict("lookback"=>"275.5"))
    @test bonds(Dict("coupon"=>"4","yield"=>"4")).risk.dirty ≈ 100
    mktempdir() do dir
        id = "20261221-100000-001-123"
        header = (; id, utc="2026-12-21T10:00:00", inputs=Dict("years"=>"2"), path="/api/bond")
        write(joinpath(dir,id*".json"), JSON3.write((;header,result=(;price=100))))
        write(joinpath(dir,"20261221-110000-002-123.json"), "{")
        write(joinpath(dir,"unrelated.json"), "{}")
        records = @test_logs (:warn, "Skipping unreadable dashboard session") history(dir)
        @test only(records).id == id
    end
end
end
