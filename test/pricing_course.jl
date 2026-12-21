using Test, Random, Statistics
if !isdefined(@__MODULE__, :PricingCourse)
    include(joinpath(@__DIR__, "..", "src", "PricingCourse.jl"))
end
using .PricingCourse

@testset "14 - stochastic processes" begin
    x = market_paths(Xoshiro(14); steps = 256, intensity = 0.0)
    @test x.gbm == x.jumps
    @test last(x.gbm) ≈ 100 * exp(0.06 - 0.20^2/2 + 0.20 * sum(x.dw))
    @test x == market_paths(Xoshiro(14); steps = 256, intensity = 0.0)
    for n in (1, 16, 256)
        check = ito_check(x.dw, n)
        @test 2 * check.integral + check.quadratic ≈ sum(x.dw)^2 atol=1e-12
    end
    @test_throws ArgumentError ito_check(x.dw, 7)
    trend = market_paths(Xoshiro(2); noise = 0, spot = 125.0, speed = log(2))
    @test last(trend.ou) ≈ 112.5
    rng = Xoshiro(10)
    terminal = [last(market_paths(rng; steps = 1).jumps) for i in 1:10_000]
    @test abs(mean(terminal) - 100exp(0.06)) < 5std(terminal)/sqrt(length(terminal))
end

@testset "15 - pricing and payoff identities" begin
    inputs = (100.0, 100.0, 0.05, 0.20, 1.0)
    european = tree_put(inputs..., 500)
    @test european ≈ 5.573526 atol=0.005
    @test implicit_put(inputs...) ≈ 5.573526 atol=0.01
    @test tree_put(inputs..., 500; american = true) > european
    @test black_call(95.0, 100.0, 1.0, 0.0) == 0.0
    @test_throws ArgumentError tree_put(100, 100, 0.8, 0.01, 1.0, 2)
    @test_throws ArgumentError tree_put(inputs..., 2.5)
    @test_throws ArgumentError implicit_put(inputs...; steps=2.5)
    @test_throws ArgumentError path_calls(Xoshiro(5), inputs..., 125.0; steps=2.5)
    mc = path_calls(Xoshiro(5), inputs..., 125.0; paths = 10_000)
    @test mc.out.price + mc.knockin.price ≈ mc.vanilla.price
    @test abs(mc.vanilla.price - 10.450584) < 5mc.vanilla.se
    one = path_calls(Xoshiro(5), inputs..., 100.0; paths = 100, steps = 1)
    @test one.asian == one.vanilla
    @test one.out.price == 0
end

@testset "16 - variance, SABR and cash units" begin
    x = heston_path(Xoshiro(15); volvol = 0.0)
    @test all(==(0.04), x.variance)
    @test minimum(heston_path(Xoshiro(18); volvol = 2.0).variance) >= 0
    @test sabr_vol(100, 80, 1; alpha = 0.2, beta = 1.0, nu = 0.0) ≈ 0.2
    @test sabr_vol(100, 100, 1) ≈ sabr_vol(100, 100.00000001, 1)
    @test sabr_vol(100, 80, 1) > sabr_vol(100, 120, 1)
    @test variance_trade([0.25], 0.2; annual = 1, fee = 50).pnl ≈ 22_450
    @test_throws ArgumentError variance_trade([0.1, NaN], 0.2)
    @test_throws ArgumentError sabr_vol(100, 100, 1; rho = 1.0)
end

@testset "18 - forwards, swaps and options" begin
    t, r = [1.0, 1.5, 2.0, 2.5], fill(0.04, 4)
    strip = rate_strip(t, r)
    base = swap_book(t, r, 0.04)
    @test all(x -> isapprox(x, 2expm1(0.02)), strip.forward)
    @test base.par * base.annuity ≈ first(strip.df) - last(strip.df)
    @test swap_book(t, r, base.par).payer == 0.0
    @test base.option > max(base.payer, 0)
    @test swap_book(t, r, 0.04; vol = 0).time_value ≈ 0.0 atol=1e-14
    @test swap_book(t, r, 0.04; projection = r .+ 0.001).payer > base.payer
    @test_throws ArgumentError rate_strip([2, 2], [0.03, 0.03])
    @test_throws ArgumentError rate_strip([2, Inf], [0.03, 0.03])
end

@testset "19 - structural default and CDS legs" begin
    @test expected_loss(0.02, 0.6, 1e6) == 12_000
    @test_throws ArgumentError expected_loss(2.0, 0.6, 1e6)
    @test cds_legs(0.0, 0.4, 0.03, 5).spread == 0.0
    cds = cds_legs(0.02, 0.4, 0.03, 5)
    @test cds.spread * cds.annuity ≈ cds.protection
    @test implied_hazard(cds.spread, 0.4, 0.03, 5) ≈ 0.02
    @test cds_legs(0.02, 0.4, 0, 5).protection ≈ 0.6 * (1 - exp(-0.1))
    m = structural_credit(130, 100, 5, 0.03, 0.25; drift = 0.07)
    @test m.equity + m.debt ≈ 130
    @test m.debt_spread > 0
    @test m.physical_pd < m.pricing_pd
    safe = structural_credit(1e18, 1, 5, 0.03, 0.25)
    @test safe.debt ≈ exp(-0.03*5)
    @test safe.debt_spread ≈ 0 atol=1e-14
end

@testset "24 - surplus immunization and liquidity" begin
    t, rates, l = Float64[2, 4, 7, 10], fill(0.04, 4), [0, 500, 1000, 0]
    plan = immunize(t, l, rates, 1, 4)
    a = cashflow_risk(t, plan.assets, rates)
    b = cashflow_risk(t, l, rates)
    @test a.pv ≈ b.pv
    @test a.dv01 ≈ b.dv01
    @test plan.convexity_gap > 0
    for shock in (-1e-4, 1e-4)
        r = rates .+ shock
        @test cashflow_risk(t, plan.assets, r).pv >= cashflow_risk(t, l, r).pv
    end
    @test funding_gap(l, l) == 0
    @test funding_gap(plan.assets, l) > 0
    @test_throws ArgumentError immunize(t, l, rates, 1, 2)
    @test_throws ArgumentError cashflow_risk(t, l, fill(NaN, length(t)))
end
