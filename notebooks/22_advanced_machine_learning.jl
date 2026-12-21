include(joinpath(@__DIR__, "..", "course", "lesson.jl"))
if !isdefined(@__MODULE__, :ResearchCourse)
    include(joinpath(@__DIR__, "..", "src", "ResearchCourse.jl"))
end
using .ResearchCourse

## 22. Can a tree ensemble learn a conditional return pattern?
# Synthetic daily predictors are known at close t. The response is a
# next-session return in basis points. The fourth column is pure noise.
rng22 = Xoshiro(22)
X22 = randn(rng22, 901, 4)
trend22, risk22, value22, noise22 = eachcol(X22)
y22 = 16 .* sign.(trend22) .* (risk22 .< 0.4) .+ 9 .* (abs.(value22) .> 1) .+
      24 .* randn(rng22, size(X22, 1))

## Expanding training windows separated from test labels by a gap
# Forests average bootstrapped trees. Boosting fits each next tree to
# the residuals left by the current model. Hyperparameters stay fixed.
folds22 = expanding_folds(length(y22), 400, 100; gap=1)
function compare22(fold, seed)
    tr, te = fold.train, fold.test
    x, y = X22[tr,:], y22[tr]
    xnew, ynew = X22[te,:], y22[te]
    forest = fit_forest(Xoshiro(seed), x, y; trees=48, depth=5)
    boost = fit_boost(Xoshiro(seed + 10), x, y; trees=60, depth=2, rate=0.08)
    score(pred) = sqrt(mean(abs2, pred .- ynew))
    linear = factor_fit(x, y)
    errors = [score(mean(y)), score(linear.alpha .+ xnew * linear.beta),
              score(forecast_trees(forest, xnew)), score(forecast_trees(boost, xnew))]
    # Reset to the same RNG seed for matched shuffles between the two models.
    importance = hcat([permutation_rmse(Xoshiro(seed + 20), m, xnew, ynew)
                       for m in (forest, boost)]...)
    (; errors, importance)
end
results22 = [compare22(fold, 2200+i) for (i, fold) in enumerate(folds22)]
scores22 = reduce(hcat, [r.errors for r in results22])'
curve = DataFrame(Fold = 1:length(folds22), Mean = scores22[:,1], Linear = scores22[:,2],
                  Forest = scores22[:,3], Boost = scores22[:,4])
display(curve)     # RMSE in basis points. Lower is better.

## How much does each feature help on unseen rows?
# Positive numbers mean the held-out RMSE rose after shuffling that column.
importance22 = mean(r.importance for r in results22)
table = DataFrame(Feature = ["Trend", "Risk", "Value", "Noise"],
                  Forest_bp = round.(importance22[:,1]; digits=2),
                  Boost_bp = round.(importance22[:,2]; digits=2))

lesson(22, table, curve)
