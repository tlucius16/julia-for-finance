using Test, TOML
isdefined(@__MODULE__, :RunArchive) || include(joinpath(@__DIR__, "..", "src", "RunArchive.jl"))

@testset "Archive completeness and interrupted publication" begin
    mktempdir() do root
        input = mkpath(joinpath(root,"data"))
        write(joinpath(input,"multi_BRK.B.csv"),"date,price\n2024-01-02,100\n")
        write(joinpath(input,"other_study.csv"),"value\n1\n")
        write(joinpath(root,"a.csv"),"previous")
        state = RunArchive.begin_run(["--strategies"],input,root,"cached")
        @test isfile(joinpath(state.dir,"inputs","multi_BRK.B.csv"))
        @test !isfile(joinpath(state.dir,"inputs","other_study.csv"))
        @test !ispath(joinpath(state.dir,"source","experiments"))
        output = mkpath(joinpath(state.dir,"output"))
        write(joinpath(output,"a.csv"),"replacement")
        write(joinpath(output,"b.csv"),"new")
        write(joinpath(output,"c.csv"),"blocked")
        mkpath(joinpath(root,"c.csv"))
        @test_throws ErrorException RunArchive.finish(state,true)
        @test read(joinpath(root,"a.csv"),String) == "previous"
        @test !ispath(joinpath(root,"b.csv"))
        @test isdir(joinpath(root,"c.csv"))
        @test TOML.parsefile(joinpath(state.dir,"run.toml"))["status"] == "failed"
        @test !RunArchive.verify(state.dir)
    end
    mktempdir() do root
        @test !RunArchive.verify(root)
        manifest = joinpath(root,"run.toml")
        for data in ("invalid", "status = \"complete\"", "status = \"complete\"\n[sha256]")
            write(manifest,data)
            @test !RunArchive.verify(root)
        end
        state = RunArchive.begin_run(["--offline"],joinpath(root,"data"),root,"synthetic")
        output = mkpath(joinpath(state.dir,"output"))
        write(joinpath(output,"summary.csv"),"current")
        write(joinpath(root,"summary.csv"),"previous")
        RunArchive.finish(state,true)
        @test read(joinpath(root,"summary.csv"),String) == "current"
        @test RunArchive.verify(state.dir)
        write(joinpath(output,"unexpected.csv"),"untracked")
        @test !RunArchive.verify(state.dir)
    end
end
