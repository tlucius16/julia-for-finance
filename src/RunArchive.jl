module RunArchive
using Dates, SHA, TOML
const ROOT = normpath(joinpath(@__DIR__, ".."))
const input_pattern = r"^(prices|market|options|tnx|spx_vix3m|crisis_spx|fred_\w+|multi_[A-Z0-9^][A-Z0-9.^_-]*|risk_features)\.csv$"
digest(path) = open(bytes2hex ∘ sha256, path)
function files(d)
    isdir(d) || return String[]
    [relpath(joinpath(root, name),d) for (root,_,names) in walkdir(d) for name in names]
end
function snapshot(d)
    mkpath(d)
    Dict(f=>(digest(joinpath(d,f)),mtime(joinpath(d,f))) for f in readdir(d)
         if endswith(f,".csv") && isfile(joinpath(d,f)))
end
function begin_run(requested, data, output, sample)
    t = now(UTC)
    id = Dates.format(t,"yyyymmdd-HHMMSS-sss") * "-" * string(getpid())
    dir = joinpath(output,"runs",id)
    mkpath(joinpath(dir,"results"))
    mkpath(joinpath(dir,"inputs"))
    mkpath(joinpath(dir,"source"))
    for sub in ("notebooks","src","reports","course","web","test","")
        folder=joinpath(ROOT,sub)
        isdir(folder) || continue
        for name in readdir(folder)
            p=joinpath(folder,name)
            isfile(p) && occursin(r"\.(jl|toml|py|mjs|js|md|html|css|txt)$",name) || continue
            mkpath(joinpath(dir,"source",sub))
            cp(p,joinpath(dir,"source",sub,name))
        end
    end
    before = snapshot(data)
    for f in keys(before)
        occursin(input_pattern,f) && cp(joinpath(data,f),joinpath(dir,"inputs",f))
    end
    settings = Dict(k=>ENV[k] for k in ("FINANCE_PDF",) if haskey(ENV,k))
    meta = Dict{String,Any}("utc"=>string(t),"julia"=>string(VERSION),"sample"=>sample,"arguments"=>string.(requested),
        "settings"=>settings,"status"=>"running","revision"=>try readchomp(`git -C $ROOT rev-parse HEAD`) catch; "unversioned" end)
    open(io->TOML.print(io,meta),joinpath(dir,"run.toml"),"w")
    (;dir,meta,before,output,data)
end

function publish(source, output)
    # Keep originals until every replacement succeeds, including files open in a viewer.
    pending = files(source)
    isempty(pending) && return
    backup = mktempdir(output; cleanup=false)
    updated = String[]
    try
        for rel in pending
            target = joinpath(output,rel)
            mkpath(dirname(target))
            if ispath(target)
                isfile(target) || error("Expected an output file at $target")
                prior = joinpath(backup,rel)
                mkpath(dirname(prior))
                mv(target,prior)
            end
            push!(updated,rel)
            cp(joinpath(source,rel),target)
        end
    catch
        try
            for rel in reverse(updated)
                target = joinpath(output,rel)
                prior = joinpath(backup,rel)
                isfile(target) && rm(target)
                isfile(prior) && mv(prior,target)
            end
            rm(backup; recursive=true)
        catch err
            @error "Could not restore all reports. Originals retained in backup." backup exception=err
        end
        rethrow()
    end
    try
        rm(backup; recursive=true)
    catch err
        @warn "Published reports, but could not remove temporary backups" backup exception=err
    end
end

function capture_data(state)
    (;dir,meta,before,data)=state
    after=snapshot(data)
    for (f,stamp) in after
        if occursin(input_pattern,f)
            dest=joinpath(dir,"inputs",f)
            isfile(dest) || cp(joinpath(data,f),dest)
        end
        if (!occursin(input_pattern,f) || f=="risk_features.csv") && get(before,f,nothing)!=stamp
            cp(joinpath(data,f),joinpath(dir,"results",f))
        end
    end
    meta["changed_data"]=sort([f for (f,h) in after if get(before,f,nothing)!=h])
end

function finish(state,ok)
    (;dir,meta,output)=state
    meta["status"]="failed"
    try
        capture_data(state)
        meta["sha256"]=Dict(f=>digest(joinpath(dir,f)) for f in files(dir) if f!="run.toml")
        if ok
            publish(joinpath(dir,"output"),output)
            meta["status"]="complete"
        end
    finally
        meta["completed"]=string(now(UTC))
        open(io->TOML.print(io,meta;sorted=true),joinpath(dir,"run.toml"),"w")
        println("Run archive: ",dir)
    end
end

function verify(dir)
    manifest = joinpath(dir,"run.toml")
    isfile(manifest) || return false
    m = TOML.tryparsefile(manifest)
    m isa AbstractDict && get(m,"status","")=="complete" || return false
    hashes = get(m,"sha256",nothing)
    hashes isa AbstractDict && !isempty(hashes) || return false
    recorded = filter(!=("run.toml"),files(dir))
    length(recorded)==length(hashes) &&
        all(f -> get(hashes,f,nothing)==digest(joinpath(dir,f)), recorded)
end
end
