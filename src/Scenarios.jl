module Scenarios
using CSV, Dates, DataFrames, LinearAlgebra, Statistics, Distributions, Random
import YFinance
export stress, reverse_stress, stress_grid, crisis_windows, regime_filter, vintage, members, tournament, rolling_selection, block_check
# Only equity moves can be observed. The remaining shocks are scenario assumptions.
const cases=[
    ("Black Monday", Date(1987,10,16),Date(1987,10,19),-0.20,-50,90,0.02,0.0005),
    ("Dot-com unwind",Date(2000,3,24),Date(2002,10,9),-0.48,-150,220,0.01,0.001),
    ("Credit crisis", Date(2007,10,9),Date(2009,3,9),-0.55,-200,550,0.06,0.003),
    ("Euro debt", Date(2011,4,29),Date(2011,10,3),-0.19,-100,180,0.02,0.001),
    ("Volatility spike",Date(2018,2,2),Date(2018,2,8),-0.08,15,60,0.015,0.0004),
    ("Pandemic",Date(2020,2,19),Date(2020,3,23),-0.34,-90,450,0.05,0.002),
    ("Inflation",Date(2022,1,3),Date(2022,10,12),-0.25,250,130,0.018,0.0007),
    ("Banking stress",Date(2023,3,8),Date(2023,3,13),-0.04,-65,110,0.025,0.002)]
function crisis_windows(;folder=get(ENV,"FINANCE_DATA_DIR",joinpath(@__DIR__,"..","data")),refresh=false)
    path=joinpath(folder,"crisis_spx.csv")
    synthetic=get(ENV,"FINANCE_SAMPLE","")=="synthetic"
    if !synthetic && (refresh || !isfile(path))
        try
            p=DataFrame(YFinance.get_prices("^GSPC",startdt="1987-01-01",enddt="2024-01-01",autoadjust=false))
            nrow(p)>9000 || error("incomplete series")
            mkpath(folder)
            CSV.write(path,DataFrame(date=Date.(p.timestamp),spx=p.close))
        catch err
            @warn "No new index download. Missing windows will be labeled as scenarios." exception=err
        end
    end
    closes=Dict{Date,Float64}()
    if !synthetic && isfile(path)
        for row in CSV.File(path)
            !ismissing(row.spx) && isfinite(row.spx) && row.spx>0 && (closes[row.date]=row.spx)
        end
    end
    map(cases) do (name,start,stop,proxy,rates,spread,haircut,ops)
        found = haskey(closes,start) && haskey(closes,stop)
        equity = found ? closes[stop]/closes[start]-1 : proxy
        (;name,start,stop,equity,rates,spread,haircut,ops,source=found ? "SPX closes" : "Scenario")
    end
end
"""Instantaneous change in NAV. Bonds use a continuous zero-coupon proxy.
Only an assumed forced-sale fraction incurs the liquidity haircut."""
function stress(c; weights=[0.55,0.25,0.15,0.05], duration=6.0, sale=0.25, scale=1.0)
    length(weights)==4 && all(>=(0),weights) && sum(weights)≈1 || throw(ArgumentError("weights must sum to one"))
    0<=sale<=1 && duration>0 && scale>=0 || throw(ArgumentError("invalid stress settings"))
    e,b,k,cash=weights
    equity=e*max(-1.0,c.equity*scale)
    riskfree=expm1(-duration*c.rates*scale/1e4)
    rates=(b+k)*riskfree
    credit=k*(1+riskfree)*expm1(-duration*c.spread*scale/1e4)
    liquidity=-sale*min(1.0,c.haircut*scale)*max(0,1-cash+equity+rates+credit)
    operations=-c.ops*scale
    (;equity,rates,credit,liquidity,operations,total=equity+rates+credit+liquidity+operations)
end
function stress_grid(c;step=0.01)
    isfinite(step) && step>0 || throw(ArgumentError("stress step must be finite and positive"))
    levels=collect(0:step:5.0)
    last(levels)<5 && push!(levels,5.0)
    # A clipped equity loss or liquidation haircut creates a corner where the
    # portfolio can breach a limit and recover between adjacent grid points.
    for move in (-c.equity,c.haircut)
        move>0 && 1/move<5 && push!(levels,1/move)
    end
    sort!(unique!(levels))
end
"""First bracketed crossing of a loss budget along a specified stress direction."""
function reverse_stress(c; loss=0.25,kwargs...)
    0<loss<1 || throw(ArgumentError("loss must be between zero and one"))
    f(s) = stress(c;scale=s,kwargs...).total + loss
    levels=stress_grid(c)
    hi=findfirst(s->f(s)<=0,levels)
    isnothing(hi) && return missing
    a,b=levels[hi-1],levels[hi]
    for _ in 1:45
        m=(a+b)/2
        f(m)>0 ? (a=m) : (b=m)
    end
    b
end
"""Bayes filter with known emission scales. Output[t] may first affect positions after t."""
function regime_filter(r; low=0.008, high=0.025, enter=0.02, stay=0.91)
    0<enter<1 && 0<stay<1 && 0<low<high<Inf || throw(ArgumentError("invalid regimes"))
    p=enter/(1-stay+enter)
    out=Float64[]
    for x in r
        isfinite(x) || throw(ArgumentError("regime observations must be finite"))
        prior=p*stay+(1-p)*enter
        logodds=log(prior)-log1p(-prior)+logpdf(Normal(0,high),x)-logpdf(Normal(0,low),x)
        p=1/(1+exp(-logodds))
        push!(out,p)
    end
    out
end
"""Keep the last publication per observation available by a decision date."""
function vintage(rows, asof)
    seen=Dict{Date,eltype(rows)}()
    for x in rows
        x.period<=x.published<=asof || continue
        if !haskey(seen,x.period) || seen[x.period].published < x.published
            seen[x.period]=x
        end
    end
    sort!(collect(values(seen)),by=x->x.period)
end
members(roster,day)=[x.id for x in roster if x.entered<=day<x.left]
"""Lag each signal by one execution session and align net returns after the longest warm-up."""
function tournament(;seed=940,n=1400)
    windows=[5,10,21,42,63,126]
    start=maximum(windows)+2
    n isa Integer && n>=start || throw(ArgumentError("need at least $start sessions"))
    rng=Xoshiro(seed)
    r=0.00018 .+ 0.011 .* randn(rng,n)
    for t in 2:n
        r[t]+=(t<=800 ? 0.08 : -0.04)*r[t-1]
    end
    returns=zeros(n,length(windows))
    for (j,w) in enumerate(windows)
        prev=0.0
        for t in w+2:n
            target=sum(view(r,t-w-1:t-2))>0 ? 1.0 : 0.0
            returns[t,j]=target*r[t]-0.0003abs(target-prev)
            prev=target
        end
    end
    (;r=r[start:end],R=returns[start:end,:],windows)
end
function rolling_selection(R; lookback=252,step=63)
    n,m=size(R)
    0<lookback<n && step>0 && m>0 && all(isfinite,R) || throw(ArgumentError("invalid training history"))
    output=Float64[]; selected=Int[]
    for t in lookback+1:step:n
        pick=argmax(vec(mean(R[t-lookback:t-1,:],dims=1)))
        for i in t:min(t+step-1,n)
            push!(output,R[i,pick]);push!(selected,pick)
        end
    end
    (;output,selected)
end
"""Joint moving-block bootstrap under the null of zero mean excess for all candidates."""
function block_check(R; reps=500,block=21,seed=91)
    n,m=size(R)
    reps isa Integer && reps>0 && block isa Integer && 1<=block<=n && m>0 && all(isfinite,R) ||
        throw(ArgumentError("check block length, replicate count and finite returns"))
    rng=Xoshiro(seed)
    means=vec(mean(R,dims=1))
    winner=argmax(means)
    centered=R .- means'
    peaks=zeros(reps); raw=zeros(reps)
    for b in 1:reps
        idx=reduce(vcat,[collect(s:s+block-1) for s in rand(rng,1:n-block+1,cld(n,block))])[1:n]
        z=vec(mean(centered[idx,:],dims=1))
        peaks[b]=maximum(z)
        raw[b]=z[winner]+means[winner]
    end
    (;winner,mean=means[winner],p=(1+count(>=(means[winner]),peaks))/(reps+1),
      interval=quantile(raw,[0.025,0.975]))
end
end
