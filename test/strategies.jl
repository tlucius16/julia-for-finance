using Test, Dates, CSV, DataFrames
if !isdefined(@__MODULE__, :Strategies)
    include(joinpath(@__DIR__, "..", "src", "Strategies.jl"))
end
using .Strategies

@testset "European strategy library" begin
    mktempdir() do dir
        analyze(key; kwargs...) = analyze_strategy(; strategy=key, simulations=500, data_dir=dir, kwargs...)
        summary_row(result) = only(eachrow(result.summary))
        @testset "Catalog, costs, risk bounds and table reconciliation" begin
            @test strategy_names() == Symbol.(strategy_catalog().strategy)
            @test allunique(strategy_names())
            for key in strategy_names()
                result = analyze(key)
                s, legs, curve = summary_row(result), result.legs, result.curve
                @test s.strategy == string(key)
                @test s.costs ≈ sum(legs.cost)
                @test s.entry_cost ≈ s.costs - sum(legs.cash_flow)
                @test s.premium ≈ sum(legs.cash_flow[legs.kind .!= "stock"])
                @test all(isapprox(sum(legs[!, g]), s[g]; atol=1e-10) for g in (:delta, :gamma, :vega, :theta))
                @test only(curve.pnl_today[curve.spot .== s.spot]) ≈ -s.costs atol=1e-9
                @test curve.payoff_expiry .- s.entry_cost ≈ curve.pnl_expiry
                @test minimum(curve.pnl_expiry) >= -s.max_loss - 1e-8
                @test maximum(curve.pnl_expiry) <= s.max_profit + 1e-8
                @test s.p05 <= s.p50 <= s.p95
                @test 0 <= s.pop <= 1
                @test s.es95 <= s.max_loss + 1e-8
                @test sum(result.distribution.count) == s.simulations
                @test sum(result.distribution.probability) ≈ 1
                @test s.allocated_capital <= s.capital
                @test startswith(s.history_source, "Synthetic")
                @test all(ismissing, result.history.start_date)
                for x in parse.(Float64, split(s.break_evens, " | "))
                    @test abs(curve.pnl_expiry[argmin(abs.(curve.spot .- x))]) < 1e-8
                end
            end
        end

        @testset "European prices, Greeks and parity" begin
            # S=K=100, one year, sigma=20%, r=5%, no dividends.
            args = (; days_to_expiry=365, rate=0.05, fee=0.0, multiplier=1)
            call = summary_row(analyze(:long_call; args...))
            put = summary_row(analyze(:long_put; args...))
            @test call.entry_cost ≈ 10.450583572185565
            @test put.entry_cost ≈ 5.573526022256971
            @test call.entry_cost - put.entry_cost ≈ 100*(1 - exp(-0.05))
            @test call.delta - put.delta ≈ 1
            @test call.gamma ≈ put.gamma
            @test call.vega ≈ put.vega
            @test call.max_loss == call.entry_cost && isinf(call.max_profit)
            @test put.max_profit ≈ 100-put.entry_cost
            price(S, days, vol) = first(Strategies.quote_leg(:call, S, 100.0, days, 0.05, vol))
            h = 0.01
            up, down = price(100+h, 365, .2), price(100-h, 365, .2)
            @test call.delta ≈ (up-down)/(2h) rtol=1e-6
            @test call.gamma ≈ (up+down-2*call.entry_cost)/h^2 rtol=1e-6
            @test call.vega ≈ (price(100, 365, .2001) - price(100, 365, .1999))/0.02 rtol=1e-6
            @test call.theta ≈ (price(100, 365-h, .2) - price(100, 365+h, .2))/(2h) rtol=1e-6
            syn = analyze(:synthetic_long; args...)
            @test syn.curve.payoff_expiry ≈ syn.curve.spot .- 100
            @test summary_row(syn).delta ≈ 1
            @test summary_row(syn).vega ≈ 0
            @test summary_row(syn).gamma ≈ 0
        end

        @testset "Sizing, exercise and time spreads" begin
            condor = analyze(:iron_condor; capital=825.0, fee=1.0)
            s = summary_row(condor)
            @test condor.legs.strike ≈ [90, 95, 105, 110]
            @test s.max_profit ≈ s.premium - 4
            @test s.max_profit+s.max_loss ≈ 500
            @test s.packages == 2
            @test s.capital_required ≈ s.max_loss
            @test parse.(Float64, split(s.break_evens, " | ")) ≈ [95-s.max_profit/100, 105+s.max_profit/100]
            @test summary_row(analyze(:cash_secured_put)).capital_required ≈ 9500
            @test summary_row(analyze(:short_call)).packages == 0
            @test isinf(summary_row(analyze(:ratio_spread)).max_loss)
            @test isinf(summary_row(analyze(:backspread)).max_profit)
            covered = analyze(:covered_call; slippage_bps=5)
            @test covered.curve == analyze(:buy_write; slippage_bps=5).curve
            @test summary_row(covered).costs ≈ 0.65 + sum(abs, covered.legs.cash_flow)*5/10000
            cal = analyze(:calendar_spread; far_days=90)
            at_the_money = only(cal.curve.payoff_expiry[cal.curve.spot .== 100])
            @test at_the_money ≈ -summary_row(analyze(:long_call)).premium
            @test summary_row(cal).max_profit ≈ at_the_money - summary_row(cal).entry_cost
            @test length(split(summary_row(cal).break_evens, " | ")) == 2
            diagonal = analyze(:diagonal_spread)
            @test diagonal.curve.spot[argmax(diagonal.curve.pnl_expiry)] == 105
            v = cal.sensitivity
            @test issorted(v.pnl[(v.spot .== 100) .& (v.elapsed_days .== 45)])
        end

        @testset "Physical scenarios, dispersion and repeatability" begin
            a = analyze(:long_call; realized_volatility=0.0, drift=0.0, simulations=1)
            @test summary_row(a).pop == 0
            @test summary_row(a).es95 ≈ summary_row(a).entry_cost
            @test summary_row(analyze(:long_call; realized_volatility=0.0, drift=1.0)).pop == 1
            @test isequal(analyze(:straddle), analyze(:straddle))
            @test analyze(:straddle; seed=1).distribution != analyze(:straddle; seed=2).distribution
            disp = analyze(:dispersion; realized_correlation=1.0)
            d = summary_row(disp)
            @test d.max_loss ≈ d.entry_cost
            @test d.max_profit ≈ 20000-d.entry_cost
            @test d.mean_pnl ≈ -d.entry_cost
            @test d.pop == 0
            @test d.delta ≈ 0 atol=1e-9
            @test disp.curve.payoff_expiry ≈ 200 .* abs.(disp.curve.spot .- 100)
        end

        @testset "Cached replay, paired dates and export" begin
            dates = [Date(2024,1,1) + Day(i) for i in (0, 3, 7, 8, 17)]
            CSV.write(joinpath(dir, "multi_SPY.csv"), (; date=reverse(dates), price=[99, 95, 110, 103, 100]))
            CSV.write(joinpath(dir, "multi_IEFA.csv"), (; date=dates[[1,3,5]], price=[100, 90, 99]))
            replay = analyze(:long_call; days_to_expiry=7)
            h, s = replay.history, summary_row(replay)
            @test startswith(s.history_source, "Historical")
            @test h.start_date == dates[[1,3]]
            @test h.end_date == dates[[3,5]]
            @test h.spot ≈ [110, 90]
            @test h.pnl ≈ [1000, 0] .- s.entry_cost
            spread = analyze(:dispersion; days_to_expiry=7)
            @test spread.history.second_return ≈ [-.1, .1]
            @test spread.history.pnl ≈ [2000, 2000] .- summary_row(spread).entry_cost
            cases=[(name="Flat",equity=0.0,rates=0,source="Scenario")]
            extended=(;replay...,crises=strategy_stress(replay,cases))
            out = write_strategy(extended; output_dir=dir)
            @test isfile(joinpath(out,"crises.csv"))
            out = write_strategy(replay; output_dir=dir)
            @test !isfile(joinpath(out,"crises.csv"))
            for table in keys(replay)
                @test isfile(joinpath(out, "$table.csv"))
            end
            @test only(CSV.read(joinpath(out, "summary.csv"), DataFrame).pop) ≈ s.pop
        end
        @testset "Invalid inputs" begin
            for k in strategy_names()
                book=analyze(k)
                s=only(eachrow(strategy_stress(book,[(name="Flat",equity=0.0,rates=0,source="Scenario")];vol_shift=0.0)))
                @test isapprox(s.immediate,-only(book.summary.costs);atol=1e-8)
            end
            @test_throws ArgumentError analyze(:unknown)
            @test_throws ArgumentError analyze(:long_call; underlying="../bad")
            @test_throws ArgumentError analyze(:long_call; volatility=NaN)
            @test_throws ArgumentError analyze(:long_call; simulations=0)
            @test_throws ArgumentError analyze(:long_call; fee=-1)
            @test_throws ArgumentError analyze(:iron_condor; wing=0.5)
            @test_throws ArgumentError analyze(:diagonal_spread; far_days=45)
            @test_throws ArgumentError analyze(:dispersion; second_underlying="SPY")
            @test_throws ArgumentError analyze(:dispersion; implied_correlation=-1)
            @test_throws ArgumentError analyze(:dispersion; strike=90)
            @test summary_row(analyze(:butterfly; fee=200)).max_profit == 0
            call = analyze(:long_call)
            shock = (name="Stress",equity=-1.0,rates=0,source="Scenario")
            @test only(strategy_stress(call,[shock]).expiry) ≈ -summary_row(call).entry_cost
            @test_throws ArgumentError strategy_stress(call,[shock];vol_shift=Inf)
            @test_throws ArgumentError strategy_stress(call,[merge(shock,(;equity=-1.1))])
            @test_throws ArgumentError strategy_stress(call,[merge(shock,(;rates=NaN))])
        end
    end
end
