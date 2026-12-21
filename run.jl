ENV["GKSwstype"] = get(ENV, "GKSwstype", "100")
include("src/RunArchive.jl")
include("reports/chapter_report.jl")
const chapter_files = Dict(parse(Int,f[1:2])=>f for f in readdir(joinpath(@__DIR__,"notebooks")) if occursin(r"^\d\d_.*\.jl$", f))
flags = ["--all","--quick","--offline","--xlsx","--strategies"]
requested = parse.(Int, filter(a->!(a in flags), ARGS))
"--all" in ARGS && (requested = collect(1:30))
isempty(requested) && !("--strategies" in ARGS) && (requested = collect(9:13))
"--xlsx" in ARGS && !("--all" in ARGS) && error("Build the Excel export with --all --xlsx")
all(i -> haskey(chapter_files,i), requested) || error("Choose available chapters 1 through 30")
offline = "--offline" in ARGS
output = joinpath(@__DIR__, "output", offline ? "offline" : "")
data = offline ? joinpath(output,"data") : joinpath(@__DIR__,"data")
ENV["FINANCE_DATA_DIR"] = data
ENV["FINANCE_SAMPLE"] = offline ? "synthetic" : "cached"
if 6 in requested && !isfile(joinpath(data,"risk_features.csv")) && !(3 in requested[1:findfirst(==(6),requested)])
    insert!(requested,findfirst(==(6),requested),3)
end
if offline
    include("course/synthetic.jl")
    synthetic_market(data)
end
state = RunArchive.begin_run(ARGS,data,output,ENV["FINANCE_SAMPLE"])
ENV["FINANCE_OUTPUT_DIR"] = joinpath(state.dir,"output")
println("Recording run in ",state.dir)
function run_course()
    for i in requested
        file = joinpath(@__DIR__, "notebooks", chapter_files[i])
        println("Running ", basename(file))
        # Each notebook can reuse teaching variables without modifying another chapter.
        chapter = Module(Symbol("Chapter", i))
        Core.eval(chapter, :(include(f) = Base.include(@__MODULE__, f)))
        @time Base.include(chapter, file)
    end
    if "--strategies" in ARGS || "--all" in ARGS
        command = `$(Base.julia_cmd()) --project=$(@__DIR__) $(joinpath(@__DIR__,"strategies.jl")) --all`
        "--quick" in ARGS && (command = `$command --quick`)
        run(command)
    end
    if ("--strategies" in ARGS || "--all" in ARGS) && get(ENV,"FINANCE_PDF","1")!="0"
        py = pdf_python(true)
        mode = "--all" in ARGS ? "book" : "atlas"
        if mode == "book"
            run(`$(Base.julia_cmd()) --project=$(@__DIR__) $(joinpath(@__DIR__,"reports","desk.jl"))`)
        end
        run(`$py $(joinpath(@__DIR__,"reports","publish.py")) $mode $(ENV["FINANCE_OUTPUT_DIR"])`)
    end
    if "--xlsx" in ARGS
        ENV["FINANCE_WORKBOOK_DIR"]=joinpath(ENV["FINANCE_OUTPUT_DIR"],"excel")
        run(`node $(joinpath(@__DIR__,"reports","workbook.mjs"))`)
    end
end
try
    run_course()
catch
    RunArchive.finish(state,false)
    rethrow()
end
RunArchive.finish(state,true)
