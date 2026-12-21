include(joinpath(@__DIR__, "lesson.jl"))
function early_results(i)
    if i == 1
        chart = DataFrame(Date=Date.(R.timestamp))
        for (j,t) in enumerate(tick[1:min(4, end)])
            chart[!,t] = exp.(cumsum(X[:,j]))
        end
        lesson(i,duration,chart; source="Yahoo Finance | growth per dollar and estimated duration")
    elseif i == 2
        lesson(i,port,DataFrame(Date=Date.(dates[idx]),Historical=roll_hist,Normal=roll_norm);
               source="Yahoo Finance | daily loss as a decimal, $(100α)% confidence")
    elseif i == 3
        lesson(i,select(backtest,:model,:breaches,:expected,:pvalue,:pvalue_ind),
               DataFrame(Date=Date.(dates[idx]),Rolling=σ_roll,EWMA=σ_ewma[idx],GARCH=σ_garch[idx]);
               source="ETF portfolio | daily volatility, decimal")
    elseif i == 4
        lesson(i,select(summary_tbl,:portfolio,:ret,:vol,:sharpe,:ES),
               DataFrame(Volatility=[x.vol for x in frontier],Return=[x.ret for x in frontier]);
               source="Yahoo Finance and FRED | long-only frontier, annual decimals")
    elseif i == 5
        quotes = combine(groupby(clean,:ticker),nrow=>:quotes,:spot=>first=>:spot,:mid=>mean=>:mean_mid)
        g = groupby(otm,:ticker)
        smile = g[argmax(nrow.(collect(g)))]
        lesson(i,quotes,DataFrame(Moneyness=smile.moneyness,IV=smile.impliedVolatility);
               source="Yahoo option snapshot | $(first(smile.ticker)) smile by strike / spot")
    elseif i == 6
        biggest = sort(coefs,:β_bp,by=abs,rev=true)
        lesson(i,rename(first(biggest,7),:β_bp=>:Effect_bp),
               DataFrame(Date=monthly.end_date,Top_three=cumprod(monthly.top3),Equal=cumprod(monthly.equal));
               source="Ridge model | largest absolute coefficients and growth per dollar")
    elseif i == 7
        lesson(i,mc,DataFrame(Spot=Ss,Call=bs_call.(Ss,K,T,r,σ),Put=bs_put.(Ss,K,T,r,σ));
               source="European model | USD per unit, strike $K")
    elseif i == 8
        lesson(i,exposures,DataFrame(Date=curve.date,Two_year=curve.y2,Ten_year=curve.y10);
               source="FRED and Yahoo Finance | Treasury yields in percent")
    end
end
