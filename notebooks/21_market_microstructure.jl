include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :ResearchCourse)
    include(joinpath(@__DIR__, "..", "src", "ResearchCourse.jl"))
end
using .ResearchCourse

## 21. How should a buyer split an order across a trading day?
# Fix half-hour allocations before observing the external volume tape.
forecast21 = [16, 11, 9, 7, 6, 5, 5, 5, 6, 7, 8, 10, 18]
buckets21 = eachindex(forecast21)
order21 = 60_000
schedules21 = ["Uniform" => schedule_order(order21, ones(length(buckets21))),
               "Forecast" => schedule_order(order21, forecast21),
               "Early" => schedule_order(order21, forecast21 .* exp.(-0.12 .* buckets21))]

## A hypothetical tape arrives after scheduling
rng21 = Xoshiro(21)
volume21 = round.(Int, 12_000 .* forecast21 .* exp.(0.25 .* randn(rng21, length(buckets21))))
mid21 = 50 .+ cumsum([0.0; 0.015 .+ 0.035 .* randn(rng21, length(buckets21)-1)])
# Spread is quoted full width in bp. Impact is temporary and increases
# with the square root of the fraction of market volume purchased.
results21 = [execution_cost(q, mid21, volume21; spread_bp=4, impact_bp=18)
             for (_, q) in schedules21]
@assert all(sum(q) == order21 for (_, q) in schedules21)
@assert all(isapprox(r.shortfall, r.timing+r.spread+r.impact; atol=1e-9) for r in results21)
display(DataFrame(Bucket=buckets21, Mid=mid21, Volume=volume21,
                  Target=schedules21[2].second, Fill=results21[2].fills))

## Two benchmarks can disagree
# Positive costs hurt a buyer. Arrival shortfall is relative to the first mid.
# VWAP slippage is relative to the market's actual volume-weighted mid.
table = DataFrame([(; Schedule=name, Arrival_bp=round(r.shortfall; digits=2),
                    VWAP_bp=round(r.vs_vwap; digits=2), Impact_bp=round(r.impact; digits=2),
                    Peak_pct=round(100*maximum(r.participation); digits=1))
                   for ((name, _), r) in zip(schedules21, results21)])
# Cumulative completion in percent.
curve = DataFrame(Bucket=buckets21, Tape=100 .* cumsum(volume21) ./ sum(volume21))
for (label, shares) in schedules21
    curve[!, label] = 100 .* cumsum(shares) ./ order21
end

lesson(21, table, curve)
