using .MultiAsset

@testset "Portfolio and options reconcile" begin
    @test risk_budget(zeros(20, 2), [0.6, 0.4]) ≈ [0.6, 0.4]
    @test_throws ArgumentError risk_budget(zeros(1, 2), [0.6, 0.4])
    @test_throws ArgumentError risk_budget([NaN 0.; 0. 0.], [0.6, 0.4])
    @test_throws ArgumentError risk_budget(zeros(20, 2), [0.6, 0.4]; bill=3)
    @test risk_budget([[-0.2, 0.2] zeros(2)], [0.6, 0.4]) ≈ [0.45, 0.55]
    days = Date(2020,1,1) .+ Day.(0:5)
    b = (; dates = days, net = zeros(6), weights = repeat([0.5 0.5], 6, 1))
    prices = [100.0, 100, 90, 80, 90, 100]
    vols = fill(0.25,6)
    h = protective_puts(b, prices, vols; initial = 1e6, tenor = 2, step = 1, strike_ratio = 1.0)
    @test h.qty[1:2] == [0,25]
    @test h.strikes[4] == prices[3]
    @test h.wealth[2] ≈ 1e6 - h.slippage[2]
    @test h.payoff[4] ≈ 25 * 100 * 20
    @test h.option_pnl[4] ≈ h.payoff[4] - h.mark[3]
    @test sum(h.option_pnl) ≈ sum(h.payoff) + h.mark[end] - sum(h.premium)
    @test h.wealth ≈ h.core + h.mark
    @test h.nav ≈ cumprod(1 .+ h.net)
    @test all(==(1.0), protective_puts(b, prices, vols; cover = 0).nav)
    surprise = protective_puts(b, [prices[1:3]; 120; 125; 120], vols; initial = 1e6,
                               tenor = 2, step = 1, strike_ratio = 1.0)
    @test surprise.qty[1:4] == h.qty[1:4]
    @test surprise.wealth[1:3] == h.wealth[1:3]
    @test overlay_stress(h, [0.5, 0.5], zeros(2), last(prices), last(vols)).total ≈ 0
    @test_throws ArgumentError protective_puts(b, prices, vols; cover = 2)
    @test_throws ArgumentError protective_puts(b, prices, vols; mult = Inf)
    @test_throws ArgumentError protective_puts(b, prices, vols; equity = 0)
    @test_throws DimensionMismatch protective_puts(merge(b, (dates=days[2:end],)), prices, vols)
end
