include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :ResearchCourse)
    include(joinpath(@__DIR__, "..", "src", "ResearchCourse.jl"))
end
using .ResearchCourse

## 20. A rule for two prices sharing one stochastic trend
# Freeze the hedge ratio before trading the synthetic prices.
rng20 = Xoshiro(20)
sessions20, train20 = 800, 500
x20 = 100 .+ cumsum(0.75 .* randn(rng20, sessions20))
noise20 = zeros(sessions20)
for t in 2:sessions20
    noise20[t] = 0.87 * noise20[t-1] + 0.50 * randn(rng20)
end
y20 = 12 .+ 1.15 .* x20 .+ noise20
fit20 = pair_fit(x20[1:train20], y20[1:train20])

## Calibrate a residual unit-root diagnostic under a specific null
# Refit each independent pair so the null includes estimation error.
null20 = [pair_fit(cumsum(randn(rng20, train20)), cumsum(randn(rng20, train20))).statistic
          for _ in 1:999]
p20 = (1 + count(<=(fit20.statistic), null20)) / (length(null20) + 1)
println("Hedge shares = ", fit20.hedge, ", residual persistence = ", fit20.persistence,
        ", DF statistic = ", fit20.statistic, ", Monte Carlo p under toy null = ", p20)

## Signal after one close, trade at the next, liquidate at the end
book20 = pair_pnl(x20, y20, fit20, train20+1; fee_bp=5)
@assert book20.net ≈ book20.gross - book20.cost
# P&L is per spread unit. The first change accrues after the execution close.
curve = DataFrame(Day = train20+2:sessions20, Gross_USD = cumsum(book20.gross), Net_USD = cumsum(book20.net))
table = DataFrame([begin
    b = pair_pnl(x20, y20, fit20, train20+1; fee_bp=bp)
    (; Fee = "$bp bp", Gross_USD = round(sum(b.gross); digits=2),
       Costs_USD = round(sum(b.cost); digits=2), Net_USD = round(sum(b.net); digits=2))
end for bp in (0, 5, 10, 20)])

lesson(20, table, curve)
