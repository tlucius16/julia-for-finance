include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :PricingCourse)
    include(joinpath(@__DIR__, "..", "src", "PricingCourse.jl"))
end
using .PricingCourse

## 14. Stochastic calculus on a shared path
# Shared Brownian increments isolate the effect of each price equation.
model14 = (; spot = 100.0, level = 100.0, drift = 0.06, speed = 3.0, years = 1.0)
path14 = market_paths(Xoshiro(14); model14..., steps = 256)
curve = DataFrame(Year = path14.time, GBM = path14.gbm, OU = path14.ou, Jumps = path14.jumps)
jump_days14 = findall(>(0), path14.counts)
curve[sort(unique([1; jump_days14; jump_days14 .+ 1; nrow(curve)])), :]

## Rebuild the same Brownian path at several observation frequencies
# On any grid, W_T² = 2 sum(W_left dW) + sum(dW²). In the limit the last
# sum tends to T. Comparing nested grids avoids changing the endpoint by accident.
function itorow14(n)
    x = ito_check(path14.dw, n; years = model14.years)
    identity = 2 * x.integral + x.quadratic
    @assert isapprox(identity, sum(path14.dw)^2, atol = 1e-12)
    (; Steps = string(n), QV = x.quadratic, Integral = x.integral, Target = x.target,
       Error = x.integral - x.target)
end
table = DataFrame(itorow14.([4, 8, 16, 32, 64, 128, 256]))
table[!, 2:end] .= round.(table[:, 2:end], digits = 5)
table

## Why compensate the jumps?
# The compensated jump process and GBM have the same expected terminal price.
rng14 = Xoshiro(140)
ends14 = [market_paths(rng14; model14..., steps = 1) for _ in 1:10_000]
function sample14(model)
    v = [last(x[model]) for x in ends14]
    (; spot, level, drift, speed, years) = model14
    (; model, mean = mean(v), se = std(v)/sqrt(length(v)), fifth = quantile(v, 0.05),
       target = model == :ou ? level + (spot - level) * exp(-speed * years) : spot * exp(drift * years))
end
DataFrame(sample14.([:gbm, :ou, :jumps]))

## Change the speed of mean reversion
# Half-life is log(2)/speed. With no noise, the gap halves after one half-life.
last(market_paths(Xoshiro(14); spot = 125, noise = 0, speed = log(2)).ou)

lesson(14, table, curve)
