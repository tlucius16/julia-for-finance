using Test, CSV, DataFrames, Dates, Random

function chapter_forecasts(folder, prices)
    CSV.write(joinpath(folder,"prices.csv"), prices)
    chapter = Module(gensym(:Volatility))
    Core.eval(chapter, :(include(file) = Base.include(@__MODULE__, file)))
    Base.include(chapter, joinpath(@__DIR__, "..", "notebooks", "03_volatility_models.jl"))
    CSV.read(joinpath(folder,"risk_features.csv"), DataFrame)
end

@testset "Changing the last close cannot change its own forecast" begin
    mktempdir() do dir
        withenv("GKSwstype"=>"100", "FINANCE_PDF"=>"0", "FINANCE_DATA_DIR"=>dir,
                "FINANCE_OUTPUT_DIR"=>dir, "FINANCE_SAMPLE"=>"synthetic") do
            rng = Xoshiro(43)
            dates = Date(2020,1,1) .+ Day.(0:359)
            prices = DataFrame(ticker="FUND", timestamp=dates,
                adjclose=100 .* exp.(cumsum(0.01 .* randn(rng,length(dates)))))
            baseline = chapter_forecasts(dir,prices)
            prices.adjclose[end] *= 0.6
            shocked = chapter_forecasts(dir,prices)
            @test baseline.timestamp == shocked.timestamp
            @test last(baseline.port_ret) != last(shocked.port_ret)
            @test last(shocked.breach_garch)
            for name in (:vol_garch,:var_garch,:var_fhs,:var_ewma,:var_historical,:var_normal)
                @test baseline[!,name] == shocked[!,name]
            end
        end
    end
end
