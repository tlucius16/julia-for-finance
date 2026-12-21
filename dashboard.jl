using HTTP, JSON3, Dates, DataFrames, CSV
for file in ("FixedIncome","Backtesting","Strategies","Scenarios")
    include(joinpath(@__DIR__,"src","$file.jl"))
end
using .FixedIncome, .Backtesting, .Strategies, .Scenarios
const ROOT=@__DIR__
const WEB=joinpath(ROOT,"web")
const OFFLINE="--offline" in ARGS
const OUT=joinpath(ROOT,"output",OFFLINE ? "offline" : "")
const DATA=OFFLINE ? joinpath(OUT,"data") : joinpath(ROOT,"data")
ENV["FINANCE_SAMPLE"]=OFFLINE ? "synthetic" : "cached"
ENV["FINANCE_DATA_DIR"]=DATA
ENV["FINANCE_OUTPUT_DIR"]=OUT
const PORT=parse(Int,get(ENV,"FINANCE_PORT","8765"))
const LOG=joinpath(OUT,"sessions")
const SESSION_ID=r"^\d{8}-\d{6}-\d{3}-\d+$"
const guards=ReentrantLock()
const catalog=strategy_catalog()
rows(d)=[NamedTuple(r) for r in eachrow(d)]
readtable(s)=CSV.read(joinpath(DATA,s*".csv"),DataFrame)
function number(q,key,default,lo,hi)
    n=tryparse(Float64,get(q,key,string(default)))
    !isnothing(n) && lo<=n<=hi || throw(ArgumentError("$key must be in [$lo, $hi]"))
    n
end
function choose(q,key,values)
    s=get(q,key,first(values))
    s in values || throw(ArgumentError("Unknown $key"))
    s
end
function integer(q,key,default,lo,hi)
    n=number(q,key,default,lo,hi)
    isinteger(n) || throw(ArgumentError("$key must be a whole number"))
    Int(n)
end
function paths(dates,items)
    (;x=string.(dates),series=[(;name,values=round.(v,digits=6)) for (name,v) in items])
end
function base()
    prices=readtable("multi_SPY")
    data=readtable("13_daily_ledger")
    yields=innerjoin(rename(readtable("fred_DGS2"),:value=>:two),rename(readtable("fred_DGS10"),:value=>:ten),on=:date)
    sort!(yields,:date)
    spx=readtable("spx_vix3m")
    initial=first(data.hedged)-first(data.core_pnl)-first(data.put_pnl)+first(data.option_slippage)
    put_cover=hasproperty(data,:put_cover) ? last(data.put_cover) : nothing
    (;catalog=rows(catalog),offline=OFFLINE,dates=(first(data.date),last(data.date)),
      initial_millions=initial/1e6,put_cover,stress_names=first.(Scenarios.cases),
      holdings=rows(readtable("13_holdings")),performance=rows(readtable("13_performance")),
      charts=(wealth=paths(data.date,["Risk + puts"=>data.hedged/1e6,"Risk limit"=>data.managed/1e6,
                    "Policy"=>data.strategic/1e6,"60/40"=>data.reference/1e6]),
              drawdown=paths(data.date,["Drawdown"=>100data.drawdown]),
              market=paths(prices.date,["SPY"=>100prices.price/first(prices.price)]),
              rates=paths(yields.date,["Ten year"=>yields.ten,"Two year"=>yields.two]),
              vix=paths(spx.date,["VIX3M"=>spx.vix3m])),
      spx=last(spx.spx),vix=last(spx.vix3m),rate=last(yields.ten),
      spx_date=last(spx.date),rate_date=last(yields.date),market_date=last(prices.date))
end
function bonds(q)
    rate=number(q,"yield",5,-2,25)/100
    years=integer(q,"years",5,1,30)
    coupon=number(q,"coupon",4,0,25)/100
    b=CouponBond(coupon,years*2)
    risk=bond_quote(b,rate)
    bp=collect(-300:10:300)
    shocks=bp./1e4
    y=[bond_quote(b,rate+d).dirty for d in shocks]
    approx=risk.dirty .* (1 .- risk.modified .* shocks)
    (;risk,chart=paths(bp,["Repriced"=>y,"Duration"=>approx,"Convexity"=>approx.+risk.dirty.*risk.convexity.*shocks.^2 ./2]),
      flows=[(;year=i/2,amount=coupon*50+100(i==years*2),pv=(coupon*50+100(i==years*2))/(1+rate/2)^i) for i in 1:2years])
end
function simulate(q)
    weights=[number(q,"equity",55,0,90),number(q,"bonds",25,0,90),number(q,"credit",15,0,90)]/100
    sum(weights)<=1+1e-10 || throw(ArgumentError("Weights exceed 100%. Lower a sleeve."))
    push!(weights,max(0,1-sum(weights)))
    loss=number(q,"loss",25,1,95)/100
    duration=number(q,"duration",6,1,20)
    cases=crisis_windows(;folder=DATA)
    selected=cases[integer(q,"case",7,1,length(cases))]
    results=[(;name=c.name,start=c.start,stop=c.stop,index=c.equity,source=c.source,stress(c;weights,duration)...) for c in cases]
    threshold=reverse_stress(selected;loss,weights,duration)
    x=stress_grid(selected;step=0.025)
    (;results,threshold,weights,chart=paths(x,[selected.name=>[100stress(selected;scale,weights,duration).total for scale in x],"Loss budget"=>fill(-100loss,length(x))]))
end
function test_rule(q)
    data=readtable("returns")
    dates=Date.(data.timestamp)
    X=expm1.(Matrix{Float64}(data[:,2:end]))
    frequency=Symbol(choose(q,"frequency",["monthly","quarterly","yearly"]))
    cost=number(q,"cost",3,0,100)
    lookback=integer(q,"lookback",252,150,756)
    name=choose(q,"rule",["Momentum","Min variance","Risk parity"])
    rule=name=="Momentum" ? (h->momentum(h;k=3,window=lookback-21,skip=21)) :
        name=="Risk parity" ? Backtesting.risk_parity : (h->min_variance(h;cap=0.4))
    args=(;lookback,frequency,cost_bps=cost,slippage_bps=0.,cap=0.4)
    ref=walk_forward(dates,X,equal_weight;args...)
    b=walk_forward(dates,X,rule;args...)
    contributions=attribution(b).assets
    (;metrics=performance(b;benchmark=ref),comparison=performance(ref),
      chart=paths(b.dates,[name=>b.nav,"Equal"=>ref.nav]),
      weights=[(;ticker=t,weight=b.weights[end,i],profit=contributions[i]) for (i,t) in enumerate(names(data)[2:end])])
end
function option_result(q)
    strategy=Symbol(choose(q,"name",string.(strategy_names())))
    s=number(q,"spot",100,5,5000)
    v=number(q,"vol",20,5,150)/100
    days=integer(q,"days",45,7,365)
    wing=number(q,"wing",5,1,20)/100
    strike=number(q,"strike",100,60,140)/100*s
    r=analyze_strategy(;strategy,spot=s,volatility=v,days_to_expiry=days,wing,strike,
        capital=number(q,"capital",100000,100,1e8),simulations=10000)
    cases=crisis_windows(;folder=DATA)
    crises=strategy_stress(r,cases;vol_shift=number(q,"bump",15,0,75)/100)
    (;r...,crises)
end
function opt(q)
    r=option_result(q)
    s=only(eachrow(r.summary))
    summary=Dict(String(k)=>(v isa AbstractFloat && !isfinite(v) ? "Unbounded" : v) for (k,v) in pairs(NamedTuple(s)))
    (;summary,legs=rows(r.legs),stresses=rows(r.crises),chart=paths(r.curve.spot,["First expiry"=>r.curve.pnl_expiry,"Halfway"=>r.curve.pnl_halfway,"Today"=>r.curve.pnl_today]),
      greeks=Dict(k=>paths(r.curve.spot,[uppercasefirst(k)=>r.curve[:,k]]) for k in ["delta","gamma","vega","theta"]))
end
# Only serve current course publications, even if older or unrelated PDFs share the folder.
function library(pdf=joinpath(OUT,"pdf"))
    titles = ["quantitative-finance", "exercises", "solutions", "report-collection", "options-atlas"]
    chapters = [replace(splitext(f)[1], "_"=>"-") for f in readdir(joinpath(ROOT,"notebooks"))
                if occursin(r"^\d\d_.*\.jl$", f)]
    desk = ["daily-risk", "monthly-performance", "annual-attribution", "hedge-effectiveness", "stress-testing"]
    files = vcat(titles, chapters, "desk/" .* desk, "strategies/" .* catalog.strategy) .* ".pdf"
    filter(f -> isfile(joinpath(pdf,f)), files)
end
const ANALYSES=Dict("/api/risk"=>simulate,"/api/options"=>opt,"/api/bond"=>bonds,"/api/backtest"=>test_rule)
function history(folder=LOG)
    isdir(folder) || return []
    records=JSON3.Object[]
    for f in reverse(readdir(folder))
        id,ext=splitext(f)
        ext==".json" && occursin(SESSION_ID,id) || continue
        # One incomplete session must not hide the remaining reports.
        try
            record=JSON3.read(read(joinpath(folder,f),String))
            h=record.header
            h.id==id && haskey(ANALYSES,h.path) && h.utc isa String &&
                h.inputs isa JSON3.Object && record.result isa JSON3.Object || continue
            push!(records,h)
            length(records)==100 && break
        catch err
            err isa InterruptException && rethrow()
            @warn "Skipping unreadable dashboard session" file=f
        end
    end
    records
end
function compute(path,q)
    f=get(ANALYSES,path,nothing)
    isnothing(f) && throw(ArgumentError("Unknown analysis"))
    result=f(q)
    path=="/api/options" && get!(q,"name",result.summary["strategy"])
    id=Dates.format(now(UTC),"yyyymmdd-HHMMSS-sss")*"-"*string(rand(UInt32))
    header=(;id,utc=string(now(UTC)),path,inputs=q,sample=ENV["FINANCE_SAMPLE"])
    payload=JSON3.write((;header,result))
    mkpath(LOG)
    write(joinpath(LOG,id*".json"),payload)
    payload
end
function answer(body,type="application/json";code=200)
    HTTP.Response(code,["Content-Type"=>type,"Cache-Control"=>"no-store","X-Content-Type-Options"=>"nosniff",
      "Content-Security-Policy"=>"default-src 'self'; style-src 'self' 'unsafe-inline'; object-src 'none'; frame-ancestors 'none'"],body)
end
function respond(req)
    req.method=="GET" || return answer("","text/plain";code=405)
    host=HTTP.header(req,"Host","")
    host in ("localhost:$PORT","127.0.0.1:$PORT") || return answer("","text/plain";code=403)
    parts=split(req.target,'?';limit=2)
    path=first(parts)
    q=length(parts)==2 ? HTTP.queryparams(last(parts)) : Dict{String,String}()
    path=="/favicon.ico" && return answer("","text/plain";code=204)
    if path in ("/","/app.js","/style.css")
        file=path=="/" ? "index.html" : path[2:end]
        return answer(read(joinpath(WEB,file)),path=="/" ? "text/html; charset=utf-8" : path=="/app.js" ? "text/javascript; charset=utf-8" : "text/css")
    elseif path=="/api/base"
        return answer(JSON3.write(base()))
    elseif path=="/api/library"
        return answer(JSON3.write((;files=library(),history=history())))
    elseif path=="/api/saved"
        id=get(q,"id","")
        occursin(SESSION_ID,id) || throw(ArgumentError("Invalid run"))
        return answer(read(joinpath(LOG,id*".json")))
    elseif path=="/api/pdf"
        f=get(q,"file","")
        f in library() || throw(ArgumentError("Report unavailable"))
        return answer(read(joinpath(OUT,"pdf",f)),"application/pdf")
    elseif path=="/api/factsheet"
        return mktempdir() do folder
            r=option_result(q)
            write_strategy(r;output_dir=joinpath(folder,"tables"),pdf_dir=folder,generate_pdf=true)
            answer(read(joinpath(folder,first(r.summary.strategy)*".pdf")),"application/pdf")
        end
    end
    haskey(ANALYSES,path) || return answer("","text/plain";code=404)
    answer(compute(path,q))
end
function handler(req)
    try
        lock(guards) do
            respond(req)
        end
    catch e
        @warn "Could not complete analysis" exception=(e,catch_backtrace())
        answer(JSON3.write((;error=e isa ArgumentError ? e.msg : "Unable to calculate. Check inputs and local data."));code=400)
    end
end
if abspath(PROGRAM_FILE)==@__FILE__
    isfile(joinpath(DATA,"13_daily_ledger.csv")) || error("Run the course first. See README.md.")
    println("Opening Julia for Finance at http://127.0.0.1:$PORT")
    HTTP.serve(handler,"127.0.0.1",PORT)
end
