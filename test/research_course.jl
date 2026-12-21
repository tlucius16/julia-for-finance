using Test, LinearAlgebra, Statistics, Random
if !isdefined(@__MODULE__, :ResearchCourse)
    include(joinpath(@__DIR__, "..", "src", "ResearchCourse.jl"))
end
using .ResearchCourse

@testset "Research course" begin
    @testset "17 | Factor attribution" begin
        x = [1.0 2; 2 3; 4 5; 3 2; 6 3]
        y = 0.1 .+ x * [0.5, -0.2]
        fit = factor_fit(x, y)
        @test fit.alpha ≈ 0.1
        @test fit.beta ≈ [0.5, -0.2]
        @test fit.r2 ≈ 1
        z = collect(1.0:10.0)
        near_collinear = hcat(z, z .+ 1e-9 .* sin.(z))
        sensitive = factor_fit(near_collinear, cos.(z))
        @test all(isfinite, sensitive.stderr)
        @test sensitive.stderr[2] > 1e6
        @test_throws ArgumentError factor_fit(x, fill(Inf, length(y)))
        @test vec(sum(ResearchCourse.attribution(fit, x, y .+ 1); dims=2)) ≈ y .+ 1
        @test_throws ArgumentError factor_fit(ones(5, 1), y)
    end

    @testset "20 | Execution lag, costs and liquidation" begin
        x = fill(10.0, 6)
        y = [12.0, 11, 10, 9, 8, 10]
        model = (intercept=0.0, hedge=1.0, scale=1.0)
        a = pair_pnl(x, y, model, 2; fee_bp=10)
        @test a.position == [-1, -1, 0, 0]
        @test a.gross == [1, 1, 0, 0]
        @test sum(a.cost) ≈ (21 + 19) / 1000
        @test sum(a.net) ≈ 1.96
        b = pair_pnl(x[1:3], [12.0, 11, 10], model, 2; fee_bp=10)
        @test sum(b.cost) ≈ (21 + 20) / 1000
        fit = pair_fit(collect(1:100), 2 .* (1:100) .+ 0.3 .* sin.(1:100))
        @test fit.hedge ≈ 2 atol=1e-3
        @test fit.statistic < -3
    end

    @testset "21 | VWAP and shortfall" begin
        @test sum(schedule_order(83, ones(7))) == 83
        @test schedule_order(10, [2, 3]) == [4, 6]
        f = execution_cost([4, 6], [100, 101], [40, 60]; spread_bp=0, impact_bp=0)
        @test f.vs_vwap ≈ 0 atol=1e-9
        @test f.shortfall ≈ 60
        g = execution_cost([1, 5], [100, 102], [40, 60])
        @test g.shortfall ≈ g.timing + g.impact + g.spread
        @test_throws ArgumentError execution_cost([4], [10], [0])
    end

    @testset "22 | Tree learning and chronological validation" begin
        X = hcat(repeat([-1.0, 1.0], 60), zeros(120))
        y = 3 .+ 2 .* X[:, 1]
        f = fit_forest(Xoshiro(42), X, y; trees=8, depth=1, mtry=2)
        g = fit_boost(Xoshiro(42), X, y; trees=4, depth=1, rate=0.5)
        @test forecast_trees(f, X) ≈ y
        @test forecast_trees(g, X) ≈ 3 .+ (1-0.5^4) .* (y .- 3)
        importance = permutation_rmse(Xoshiro(3), f, X, y)
        @test importance[1] > 1
        @test importance[2] == 0
        folds = expanding_folds(901, 400, 100)
        @test length(folds) == 5
        @test all(first(f.test) - last(f.train) == 2 for f in folds)
        @test last(folds).test == 802:901
        @test_throws ArgumentError fit_boost(Xoshiro(42), X, y; rate=0)
        @test_throws ArgumentError fit_forest(Xoshiro(42), X, y; trees=2.5)
    end

    @testset "23 | Capital accounting" begin
        r = private_equity([100,0], [0,80], 30, [100,110])
        @test r.irr ≈ 0.1
        @test r.dpi ≈ 0.8
        @test r.tvpi ≈ r.dpi + r.rvpi
        @test r.pme ≈ 1
        @test r.peak == 100
        @test private_equity([10,0], [0,8], 0, [1,1]).irr ≈ -0.2
        @test private_equity(UInt[10,0], UInt[0,8], 0, [1,1]).irr ≈ -0.2
        @test_throws ArgumentError private_equity([10,0], [0,8], Inf, [1,1])
        @test_throws ArgumentError private_equity([10,0,2], [0,20,0], 0, [1,1,1])
    end

    @testset "26 | Black-Litterman" begin
        C = [0.04 0; 0 0.01]
        w = [0.6, 0.4]
        P = [1.0 -1.0]
        prior = 3 * C * w
        same = black_litterman(C, w, P, P*prior, fill(0.01, 1, 1))
        @test same.posterior ≈ prior
        @test full_investment(C, same.prior) ≈ w
        equal_var = 0.05 .* P * C * P'
        revised = black_litterman(C, w, P, [0.1], equal_var)
        @test only(P*revised.posterior) ≈ (only(P*prior) + 0.1)/2
        @test isposdef(revised.uncertainty)
        @test sum(full_investment(C, revised.posterior)) ≈ 1
    end

    @testset "27 | Threshold and pool losses" begin
        f = (threshold=1.0, scale=0.5, shape=0.0, frequency=0.1)
        q = gpd_risk(f, 0.99)
        @test q.var ≈ 1 + 0.5log(10)
        @test q.es ≈ q.var + 0.5
        @test isinf(gpd_risk(merge(f, (shape=1.0,)), 0.99).es)
        @test_throws ArgumentError gpd_risk(f, 0.8)
        @test fit_excesses([0, 0, 1, 2, 3, 7], 0).frequency == 4/6
        @test_throws ArgumentError fit_excesses([0, NaN, 1, 2, 3, 7], 0)
        @test_throws ArgumentError gpd_risk(merge(f, (frequency=10.0,)), 0.99)
        a = default_pool(Xoshiro(22), 12_000, 40; rho=0.0)
        b = default_pool(Xoshiro(23), 12_000, 40; rho=0.3)
        c = default_pool(Xoshiro(24), 12_000, 40; rho=0.3, df=4)
        @test all(v -> abs(mean(v) - 0.012) < 0.002, [a,b,c])
        @test std(a) < std(b) < std(c)
        @test_throws ArgumentError default_pool(Xoshiro(22), 1, 10; pd=1.2)
        @test_throws ArgumentError default_pool(Xoshiro(22), 1, 10.5)
    end
end
