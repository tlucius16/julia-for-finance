include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :ResearchCourse)
    include(joinpath(@__DIR__, "..", "src", "ResearchCourse.jl"))
end
using .ResearchCourse

## 27. Simulating extreme losses and joint defaults
rng27 = Xoshiro(27)
scale27, dist27 = 0.01, TDist(4)
losses27 = scale27 .* rand(rng27, dist27, 30_000)    # Daily losses are positive.
level27 = 0.995

## Fit a generalized Pareto to the amounts exceeding each threshold
# Matching excess mean and variance requires a finite second moment.
# Here the generating distribution is known, so we can check extrapolation.
fits27 = [fit_excesses(losses27, quantile(losses27, q)) for q in (0.90, 0.95, 0.975)]
risks27 = [gpd_risk(f, level27) for f in fits27]
true27 = scale27 * quantile(dist27, level27)
println("True ", 100level27, "% VaR = ", 100*true27, "%, empirical = ", 100*quantile(losses27, level27), "%")
display(DataFrame(Threshold_pct = 100 .* getproperty.(fits27, :threshold),
                  Shape = getproperty.(fits27, :shape), VaR_pct = 100 .* getproperty.(risks27, :var),
                  ES_pct = 100 .* getproperty.(risks27, :es)))

## Compare dependence models in an equally weighted loan pool
# Under a Gaussian copula each borrower has a common economic factor plus an
# independent shock. The Student copula adds a common scale shock to the pool.
pool27 = [(name="Independent", rho=0.0, df=Inf), (name="Gaussian", rho=0.20, df=Inf),
          (name="Student t4", rho=0.20, df=4.0)]
loans27, lgd27 = 100, 0.60
samples27 = [default_pool(Xoshiro(270+i), 40_000, loans27; lgd=lgd27, rho=s.rho, df=s.df)
             for (i,s) in enumerate(pool27)]
# Include only the required number of ties at the tail cutoff.
function credit_row27(name, v)
    ordered = sort(v)
    cutoff = ceil(Int, 0.99 * length(v))
    (; Copula=name, Mean_pct=round(100*mean(v); digits=2),
       P99_pct=round(100*ordered[cutoff]; digits=2),
       Tail_pct=round(100*mean(ordered[cutoff+1:end]); digits=2))
end
table = DataFrame([credit_row27(s.name, v) for (s,v) in zip(pool27, samples27)])
# Cumulative probability of at least k defaults, in percent.
curve = DataFrame(Defaults=1:20)
for (label, v) in zip(("Independent", "Gaussian", "Student"), samples27)
    count_defaults = round.(Int, v .* loans27 ./ lgd27)
    curve[!,label] = [100 * mean(count_defaults .>= k) for k in curve.Defaults]
end

lesson(27, table, curve)
