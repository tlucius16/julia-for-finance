# Reproducible teaching market. The date labels define a calendar, never actual quotations.
using Dates, Random, Statistics, Distributions, DataFrames, CSV
function synthetic_market(folder; seed=517)
    mkpath(folder)
    rng=Xoshiro(seed)
    dates=filter(d->dayofweek(d)<=5,collect(Date(2007,1,3):Day(1):Date(2026,12,11)))
    n=length(dates)
    volatility=clamp.(0.15 .+ 0.06 .* sin.((1:n)./75) .+ 0.05 .* abs.(randn(rng,n)),0.10,0.55)
    shocks=randn(rng,n)
    shocks[103:157:end] .-= 4.2
    r=0.00055 .+ volatility .* shocks ./ sqrt(252)
    spx=1350 .* exp.(cumsum(r))
    save(tag,df)=CSV.write(joinpath(folder,tag*".csv"),df)
    save("spx_vix3m",DataFrame(date=dates,spx=spx,vix3m=100 .* volatility))
    ids=findall(d->Date(2016)<=d<Date(2026,10,1),dates)
    ds=dates[ids]
    ts=DateTime.(ds) .+ Hour(14)
    m=length(ds)
    y=3.1 .+ 0.85 .* sin.((1:m)./150) .+ 0.05 .* randn(rng,m)
    credit=4 .+ sin.((1:m)./100) .+ 0.08 .* randn(rng,m)
    for (id,val) in [("DGS10",y),("DGS2",y .- 0.35 .+ 0.4 .* cos.((1:m)./80)),("DFF",0.7 .* y),("DTB3",0.72 .* y),("BAMLH0A0HYM2",credit)]
        save("fred_"*id,DataFrame(date=ds,value=val))
    end
    md=collect(Date(2016):Month(1):Date(2026,9))
    save("fred_CPIAUCSL",DataFrame(date=md,value=200 .* exp.(0.002 .* (1:length(md)))))
    save("fred_USREC",DataFrame(date=md,value=Int.([year(d)==2020 for d in md])))
    save("tnx",DataFrame(timestamp=ts,adjclose=y))
    prices=DataFrame()
    tickers=["HYG","TLT","LQD","IEF","SHY","EMB","TIP","MBB"]
    for (i,t) in enumerate([tickers;"AGG"])
        growth=0.00017 .+ 0.00002*i .- (i+1) .* [0;diff(y)] ./ 100 .- (10-i) .* [0;diff(credit)] ./ 200 .+ 0.003 .* randn(rng,m)
        p=100 .* exp.(cumsum(growth))
        df=DataFrame(ticker=t,timestamp=ts,adjclose=p,close=p)
        t=="AGG" ? save("market",df) : append!(prices,df)
    end
    save("prices",prices)
    for (t,b) in zip(["SPY","IEFA","GLD","DBC","VNQ","BIL"],[1.0,0.8,0.1,0.2,0.65,0.0])
        z=t=="BIL" ? fill(0.0001,m) : 0.0001 .+ b .* r[ids] .+ 0.005 .* randn(rng,m)
        save("multi_"*t,DataFrame(date=ds,price=100 .* exp.(cumsum(z))))
    end
    asof=Date(2026,12,11)
    function mark(K,S,T,v,put)
        a=(log(S/K)+(0.04+v^2/2)*T)/(v*sqrt(T))
        call=S*cdf(Normal(),a)-K*exp(-0.04T)*cdf(Normal(),a-v*sqrt(T))
        put ? call-S+K*exp(-0.04T) : call
    end
    opts=DataFrame()
    for t in tickers, k in 85:2:115, put in (true,false)
        v=0.19+0.0004*(k-100)^2
        price=mark(k,100,45/365,v,put)
        push!(opts,(ticker=t,asof=DateTime(asof),expiration=DateTime(asof+Day(45)),strike=k,
                    bid=max(0.01,price-0.005),ask=price+0.01,impliedVolatility=v,
                    openInterest=rand(rng,10:400),type=put ? "put" : "call"))
    end
    save("options",opts)
end
