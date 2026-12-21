include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :ResearchCourse)
    include(joinpath(@__DIR__, "..", "src", "ResearchCourse.jl"))
end
using .ResearchCourse

## 26. Black-Litterman. How much should a relative view move a portfolio?
# Annual decimal excess returns in equity, bond and real asset order.
weights26 = [0.55, 0.35, 0.10]
vol26 = [0.18, 0.07, 0.15]
corr26 = [1.0 0.1 0.45; 0.1 1.0 -0.10; 0.45 -0.10 1.0]
cov26 = Symmetric(Diagonal(vol26) * corr26 * Diagonal(vol26))
delta26 = 3.0
tau26 = 0.05

## Incorporate a view on the equity premium over bonds
# P translates asset means into a view. Omega holds the variance of the
# analyst's error about this difference, in annual decimal units squared.
P26 = [1.0 -1.0 0.0]
view26 = [0.06]
function allocate26(error_pct)
    omega = reshape([(error_pct/100)^2], 1, 1)
    fit = black_litterman(cov26, weights26, P26, view26, omega;
                          tau=tau26, risk_aversion=delta26)
    # Hold return covariance fixed to isolate the effect of revised means.
    w = full_investment(cov26, fit.posterior; risk_aversion=delta26)
    @assert sum(w) ≈ 1
    (; fit, w)
end
case26 = allocate26(3.0)
@assert full_investment(cov26, case26.fit.prior; risk_aversion=delta26) ≈ weights26
println("Prior equity minus bond premium = ", only(P26 * case26.fit.prior),
        ". Posterior = ", only(P26 * case26.fit.posterior))
table = DataFrame(Asset=["Equities", "Bonds", "Real assets"],
    Prior_pct=round.(100 .* case26.fit.prior; digits=2),
    Post_pct=round.(100 .* case26.fit.posterior; digits=2),
    Market_pct=100 .* weights26, New_pct=round.(100 .* case26.w; digits=2))

## Raise uncertainty in the view while leaving the view itself unchanged
errors26 = 0.5:0.5:10.0
mix26 = hcat([allocate26(e).w for e in errors26]...) .* 100
curve = DataFrame(Error_pct=errors26, Equities=mix26[1,:], Bonds=mix26[2,:], Real=mix26[3,:])

lesson(26, table, curve)
