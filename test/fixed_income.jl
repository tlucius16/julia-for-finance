using .FixedIncome
using Dates

@testset "Fixed income" begin
    @testset "Price, settlement and yield" begin
        b = CouponBond(0.04, 10)
        @test bond_quote(b, 0.04).dirty ≈ 100
        @test bond_quote(b, 0.0).clean ≈ 120
        @test bond_flows(b).amount == [fill(2.0, 9); 102]
        # The leap day belongs to this coupon period.
        f = coupon_elapsed(Date(2024, 1, 1), Date(2024, 4, 1), Date(2024, 7, 1))
        @test f == 91 / 182
        between = CouponBond(0.06, 2; face = 1000, elapsed = f)
        q = bond_quote(between, 0.05)
        @test q.accrued == 15
        @test q.dirty ≈ 30 / sqrt(1.025) + 1030 / 1.025^1.5
        @test q.clean ≈ q.dirty - 15
        for y in (-0.02, 0.0, 0.05, 0.35)
            @test yield_to_maturity(between, bond_quote(between, y).clean) ≈ y atol = 1e-12
        end
        @test_throws ArgumentError coupon_elapsed(Date(2024, 1, 1), Date(2024, 7, 1), Date(2024, 7, 1))
        @test_throws ArgumentError CouponBond(0.04, 0)
        @test_throws ArgumentError CouponBond(0.04, 4; elapsed = 1)
        @test_throws ArgumentError yield_to_maturity(between, -15)
        @test_throws ArgumentError bond_quote(b, -2)
    end

    @testset "Analytical risk vs independent repricing" begin
        zero = bond_quote(CouponBond(0.0, 10), 0.06)
        @test zero.dirty ≈ 100 / 1.03^10
        @test zero.macaulay ≈ 5
        @test zero.modified ≈ 5 / 1.03
        @test zero.convexity ≈ 10 * 11 / (4 * 1.03^2)
        b = CouponBond(0.045, 13; elapsed = 0.4)
        y, h = 0.05, 1e-4
        q = bond_quote(b, y)
        up, down = bond_quote(b, y+h).dirty, bond_quote(b, y-h).dirty
        @test q.dv01 ≈ (down - up) / 2 rtol = 1e-6
        @test q.modified ≈ q.dv01 / (h * q.dirty)
        @test q.convexity ≈ (up + down - 2 * q.dirty) / (h^2 * q.dirty) rtol = 1e-6
    end

    @testset "Bootstrap, forwards and corporate pricing" begin
        par = [0.02, 0.025, 0.029, 0.031]
        c = bootstrap_par(par)
        @test c.discount[1] ≈ 1 / 1.01
        @test c.discount[2] ≈ (1 - 0.0125 / 1.01) / 1.0125
        @test cumprod(1 .+ c.forward ./ 2) ≈ 1 ./ c.discount
        for i in eachindex(par)
            @test spot_price(CouponBond(par[i], i), c.spot) ≈ 100
        end
        @test bootstrap_par([-0.01]).discount[1] > 1
        b = CouponBond(0.05, 4)
        @test spot_price(b, fill(0.04, 4); spread = 0.01) ≈ 100
        @test spot_price(b, c.spot; spread = 0.02) < spot_price(b, c.spot)
        @test_throws ArgumentError bootstrap_par([0.0, 2.0])
        @test_throws ArgumentError spot_price(b, [0.01])
        @test_throws ArgumentError spot_price(CouponBond(0.05, 4; elapsed = 0.2), c.spot)
    end

    @testset "Key rates and a parallel DV01 hedge" begin
        keys = [4, 10, 20]
        w = key_weights(20, keys)
        @test w * ones(3) ≈ ones(20)
        @test w[1, :] == [1, 0, 0]
        @test w[7, :] == [0.5, 0.5, 0]
        @test w[10, :] == [0, 1, 0]
        @test_throws ArgumentError key_weights(20, [4, 4, 20])
        spot = fill(0.04, 20)
        note, hedge = CouponBond(0.04, 10), CouponBond(0.04, 20)
        k = key_dv01(note, spot, keys)
        @test k[3] == 0
        @test sum(k) ≈ bond_quote(note, 0.04).dv01 rtol = 1e-6
        size = sum(k) / sum(key_dv01(hedge, spot, keys))
        value(s) = spot_price(note, s) - size * spot_price(hedge, s)
        @test abs(value(spot .+ 1e-4) - value(spot)) < 1e-5
        @test value(spot .+ 1e-4 .* w[:, 2]) < value(spot) - 0.01
    end

    @testset "One coupon period of carry and roll-down" begin
        b = CouponBond(0.03, 6)
        flat = carry_roll(b, fill(0.05, 6); funding = 0.05)
        @test flat.carry ≈ flat.price * 0.025
        @test abs(flat.roll) < 1e-10
        @test abs(flat.net) < 1e-10
        spot = collect(0.02:0.005:0.045)
        h = carry_roll(b, spot; funding = 0.02)
        @test h.roll > 0
        @test h.sale ≈ spot_price(CouponBond(0.03, 5), spot)
        @test h.net ≈ 1.5 + h.sale - h.price * 1.01
        @test_throws ArgumentError carry_roll(CouponBond(0.03, 1), spot)
    end
end
