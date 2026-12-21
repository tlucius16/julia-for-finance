using Test, Dates
include(joinpath(@__DIR__,"..","src","Scenarios.jl"))
using .Scenarios
include(joinpath(@__DIR__,"..","src","RunArchive.jl"))
@testset "Scenario, timing and run integrity" begin
    cases=withenv("FINANCE_SAMPLE"=>"synthetic") do
        crisis_windows()
    end
    @test length(cases)==8
    for c in cases
        z=stress(c)
        @test isapprox(z.total,z.equity+z.rates+z.credit+z.liquidity+z.operations)
        @test stress(c;scale=0).total == 0
        @test stress(c; sale=0).liquidity == 0
    end
    @test_throws ArgumentError stress(first(cases);weights=[1.,1.,0.,0.])
    c=cases[7]
    @test last(stress_grid(c;step=0.3))==5
    @test_throws ArgumentError stress_grid(c;step=-1)
    @test stress(c;scale=reverse_stress(c)).total ≈ -0.25
    @test ismissing(reverse_stress(c;weights=[0.,0.,0.,1.]))
    corner=merge(cases[2],(equity=-0.4914694789846552,))
    mix=[0.29,0.22,0.01,0.48]
    @test reverse_stress(corner;weights=mix) < -1/corner.equity
    @test regime_filter([0.,.1,.01])[1:2] == regime_filter([0.,.1])
    @test last(regime_filter([0.,1.]))>0.999
    @test_throws ArgumentError regime_filter([0.,NaN])
    x=[(id="old",entered=Date(2020),left=Date(2021))]
    @test members(x,Date(2020))==["old"]
    @test isempty(members(x,Date(2021)))
    releases=[(period=Date(2020),published=Date(2020,2),value=1.),
              (period=Date(2020),published=Date(2020,3),value=2.)]
    @test only(vintage(releases,Date(2020,2))).value==1
    @test only(vintage(reverse(releases),Date(2020,4))).value==2
    @test isempty(vintage(releases,Date(2020)))
    R=tournament().R
    @test_throws ArgumentError tournament(n=50)
    @test_throws ArgumentError block_check([0.1 NaN; 0.1 0.2];block=1)
    @test_throws ArgumentError rolling_selection([0.1 Inf; 0.1 0.2];lookback=1)
    @test rolling_selection(R[1:300,:]).selected==rolling_selection(R).selected[1:48]
    @test block_check(zeros(30,2);reps=5).p==1
    @test block_check(R;reps=15)==block_check(R;reps=15)
    @test_throws ArgumentError block_check(R;block=0)
    mktempdir() do folder
        mkpath(joinpath(folder,"in","personal"))
        write(joinpath(folder,"in","personal","private.csv"),"ignored")
        write(joinpath(folder,"in","old_results.csv"),"value\n2\n")
        state=RunArchive.begin_run(["--quick"],joinpath(folder,"in"),folder,"synthetic")
        write(joinpath(state.data,"prices.csv"),"value\n1\n")
        write(joinpath(state.data,"new_results.csv"),"value\n1\n")
        RunArchive.finish(state,true)
        @test readdir(joinpath(state.dir,"results"))==["new_results.csv"]
        @test RunArchive.verify(state.dir)
        write(joinpath(state.dir,"inputs","prices.csv"),"value\n2\n")
        @test !RunArchive.verify(state.dir)
    end
end
