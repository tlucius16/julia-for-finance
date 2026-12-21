using .DynamicHedging

@testset "European put and hedge ratios" begin
    S, K, T, r, vol = 104.0, 100.0, 0.35, 0.03, 0.24
    p = put_greeks(S, K, T, r, vol)
    price(s, t, v) = put_greeks(s, K, t, r, v).price
    h, dv = 0.01, 1e-5
    @test p.delta ≈ (price(S+h, T, vol) - price(S-h, T, vol)) / (2h) atol=1e-7
    @test p.gamma ≈ (price(S+h, T, vol) - 2p.price + price(S-h, T, vol)) / h^2 atol=1e-7
    @test p.vega ≈ (price(S, T, vol+dv) - price(S, T, vol-dv)) / (2dv) atol=1e-6
    @test p.theta ≈ (price(S, T-dv, vol) - price(S, T+dv, vol)) / (2dv) atol=1e-6
    @test put_greeks(95.0, K, 0.0, r, vol).price == 5.0
    @test_throws ArgumentError put_greeks(S, K, T, r, 0)

    spots = [100.0, 99.0, 101.0, 97.0, 100.5, 98.0]
    vols = [0.20, 0.25, 0.24, 0.27, 0.23, 0.26]
    for s in (:delta, :gamma, :vega, :gamma_vega)
        rows = hedge_ledger(spots, vols; strategy = s)
        @test all(abs(x.delta) < 1e-12 for x in rows)
        if s in (:gamma, :gamma_vega)
            @test all(abs(x.gamma) < 1e-12 for x in rows)
        end
        if s in (:vega, :gamma_vega)
            @test all(abs(x.vega) < 1e-10 for x in rows)
        end
        @test (rows[1].near > 0) == (s != :delta)
        @test (rows[1].far < 0) == (s == :gamma_vega)
    end
    @test_throws ArgumentError hedge_ledger(spots, vols; every = 0)
    @test_throws ArgumentError hedge_ledger(spots, vols; strategy = :unknown)
    @test_throws ArgumentError hedge_ledger(spots, vols[1:end-1])
    @test_throws ArgumentError hedge_ledger(Float64[], Float64[])
    @test_throws ArgumentError hedge_ledger(spots, vols; option_bps = -1.0)
    @test_throws ArgumentError hedge_ledger([100., 100.], fill(0.0001, 2);
                                             strategy = :gamma_vega, rate = 0.03,
                                             strike = 100 * exp(0.03 / 252))
    deep = hedge_ledger([100.0, 40.0, 45.0], fill(0.1, 3); strategy = :gamma_vega)
    @test isfinite(last(deep).cash)
    @test deep[2].units == -1.0
end

@testset "Self-financing positions and daily attribution" begin
    spots = [100.0, 100.5, 101.5, 94.0, 96.0, 98.0]
    vols = [0.20, 0.18, 0.19, 0.42, 0.31, 0.25]
    r = 0.03
    unhedged = hedge_ledger(spots, vols; strategy = :none, rate = r, option_bps = 0)
    @test unhedged[end].cash ≈ unhedged[1].put_price * exp(r * 5/252) - 2.0
    @test unhedged[end].cost == 0.0

    for s in (:none, :delta, :gamma, :vega, :gamma_vega)
        rows = hedge_ledger(spots, vols; strategy = s, every = 2, rate = r)
        @test rows[1].equity ≈ -rows[1].cost atol=1e-12
        @test rows[2].units == rows[1].units
        @test rows[2].cost == 0.0
        @test rows[3].delta_pnl ≈ rows[2].delta * (spots[3] - spots[2])
        @test rows[4].vega_pnl ≈ rows[3].vega * (vols[4] - vols[3])
        @test rows[end].cash == rows[end].equity
        @test rows[end].primary == rows[end].near == rows[end].far == rows[end].units == 0.0
        @test sum(x.pnl for x in rows) ≈ rows[end].cash atol=1e-10
        for x in rows
            approx = x.delta_pnl + x.gamma_pnl + x.vega_pnl + x.theta_pnl
            @test x.pnl ≈ approx + x.residual + x.interest - x.cost atol=1e-10
            @test x.cost ≈ (x.index_turnover + 50 * x.option_turnover) / 10_000
        end

        # At a fixed horizon, changing future observations cannot change today's trades.
        other = hedge_ledger([spots[1:3]; 80.0; 90.0; 91.0], vols; strategy = s, every = 2)
        @test rows[1:3] == other[1:3]
        free = hedge_ledger(spots, vols; strategy = s, every = 2, rate = r, spot_bps = 0, option_bps = 0)
        costs_at_expiry = sum(x.cost * exp(r * (5 - x.day)/252) for x in rows)
        @test free[end].cash - rows[end].cash ≈ costs_at_expiry atol=1e-10
    end
end
