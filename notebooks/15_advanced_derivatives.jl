include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :PricingCourse)
    include(joinpath(@__DIR__, "..", "src", "PricingCourse.jl"))
end
using .PricingCourse

## 15. Three numerical pricing methods
# Zero dividends and continuous compounding.
spot15 = 100.0
K15, r15, vol15, T15 = 100.0, 0.05, 0.20, 1.0
inputs15 = (K15, r15, vol15, T15)
function put15(s)
    # The put follows from put-call parity on the discounted forward payoff.
    f = s * exp(r15 * T15)
    exp(-r15 * T15) * (black_call(f, K15, T15, vol15) + K15 - f)
end

## Compare exact, lattice and finite difference prices at different resolutions
# Test convergence at the strike, where the payoff has a kink.
grids15 = [40, 80, 160, 320, 640]
convergence15 = DataFrame([(steps = n, tree_error = tree_put(K15, inputs15..., n) - put15(K15),
    pde_error = implicit_put(K15, inputs15...; nodes = n, steps = n) - put15(K15)) for n in grids15])
convergence15

## What does the right to exercise early add?
# A put holder can take K-S now when it exceeds the continuation value.
spots15 = collect(60.0:1:145)
curve = DataFrame(Spot = spots15, European = put15.(spots15),
                  American = [tree_put(s, inputs15..., 400; american = true) for s in spots15],
                  Intrinsic = max.(K15 .- spots15, 0.0))
@assert all(curve.American .>= curve.Intrinsic .- 1e-9)
curve[1:10:end, :]

## Asian and barrier calls on the same paths
mc15 = path_calls(Xoshiro(15), spot15, inputs15..., 125.0; paths = 50_000, steps = 12)
@assert isapprox(mc15.out.price + mc15.knockin.price, mc15.vanilla.price)
table = DataFrame(Contract = ["European put", "European put", "European put", "American put",
                              "Asian call", "Up-and-out call", "Up-and-in call"],
                  Method = ["Formula", "Tree", "PDE", "Tree", "MC", "MC", "MC"],
                  Value = round.([put15(spot15), tree_put(spot15, inputs15..., 400),
                                  implicit_put(spot15, inputs15...), tree_put(spot15, inputs15..., 400; american = true),
                                  mc15.asian.price, mc15.out.price, mc15.knockin.price], digits = 4),
                  SE = [fill("-", 4); [string(round(x.se, digits = 4)) for x in (mc15.asian, mc15.out, mc15.knockin)]])
table

(call = mc15.vanilla.price, se = mc15.vanilla.se, exact = put15(spot15) + spot15 - K15 * exp(-r15*T15))

lesson(15, table, curve)
