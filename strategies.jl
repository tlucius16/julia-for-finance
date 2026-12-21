if !isdefined(@__MODULE__, :Strategies)
    include(joinpath(@__DIR__, "src", "Strategies.jl"))
end
using .Strategies
isdefined(@__MODULE__, :Scenarios) || include(joinpath(@__DIR__, "src", "Scenarios.jl"))
using .Scenarios

function run_strategies(args)
    if "--list" in args
        for row in eachrow(strategy_catalog())
            println(rpad(row.strategy, 22), row.title, "  |  ", row.outlook)
        end
        return
    end
    names = Symbol[]
    options = Dict{Symbol,Any}()
    int_keys = (:days_to_expiry, :far_days, :multiplier, :simulations, :seed)
    real_keys = (:capital, :spot, :strike, :wing, :volatility, :rate, :drift,
                 :realized_volatility, :fee, :slippage_bps, :implied_correlation, :realized_correlation)
    for arg in args
        arg in ("--pdf", "--all", "--quick") && continue
        if !startswith(arg, "--")
            push!(names, Symbol(arg))
            continue
        end
        occursin("=", arg) || error("Expected --name=value. See docs/STRATEGIES.md.")
        name, val = split(arg[3:end], "="; limit=2)
        key = Symbol(replace(name, "-"=>"_"))
        if key in int_keys
            options[key] = parse(Int, val)
        elseif key in real_keys
            options[key] = parse(Float64, val)
        elseif key in (:underlying, :second_underlying)
            options[key] = String(val)
        else
            error("Unknown parameter --$name. See docs/STRATEGIES.md.")
        end
    end
    "--quick" in args && get!(options, :simulations, 2_000)
    "--all" in args && !isempty(names) && error("Choose --all or one or more strategy names.")
    "--all" in args && append!(names, strategy_names())
    isempty(names) && push!(names, :iron_condor)
    all(in(strategy_names()), names) || error("Unknown strategy. Use --list to see the available names.")
    cases=crisis_windows()
    for strategy in unique(names)
        result = analyze_strategy(; strategy, options...)
        extended = (;result..., crises=strategy_stress(result,cases))
        folder = write_strategy(extended; generate_pdf="--pdf" in args)
        s = only(eachrow(result.summary))
        println(s.title, " | ", s.underlying, " | ", s.days_to_expiry, " days | ",
                round(100*s.pop, digits=1), "% simulated probability of profit | ",
                s.history_source, "\n  ", folder)
    end
end

if abspath(PROGRAM_FILE) == (@__FILE__)
    if "--list" in ARGS || haskey(ENV,"FINANCE_OUTPUT_DIR")
        run_strategies(ARGS)
    else
        include("src/RunArchive.jl")
        state=RunArchive.begin_run(["strategies.jl";ARGS],Strategies.data_directory(),Strategies.output_directory(),"cached")
        try
            withenv("FINANCE_OUTPUT_DIR"=>joinpath(state.dir,"output")) do
                run_strategies(ARGS)
            end
        catch
            RunArchive.finish(state,false)
            rethrow()
        end
        RunArchive.finish(state,true)
    end
end
