# 04 — Portfolio optimization

include(joinpath(@__DIR__, "..", "common.jl"))
using JuMP, HiGHS, Optim

(; R, X, tick) = load_returns()
T, N = size(X)
w_eq = fill(1 / N, N)

## Inputs
# Annualizing covariance assumes uncorrelated daily increments.

μa = 252 .* vec(mean(X, dims = 1))
Σa = 252 .* cov(X)

# Use the average three-month Treasury bill quote over each evaluation period.
tbill = load_fred("DTB3")
avg_rf(days) = (d = Date.(days); mean(tbill.value[first(d) .<= tbill.date .<= last(d)]) / 100)
rf = avg_rf(R.timestamp)

port_stats(w; μ = μa, Σ = Σa, rf = rf) = (ret = μ' * w, vol = sqrt(w' * Σ * w), sharpe = (μ' * w - rf) / sqrt(w' * Σ * w))

DataFrame(ticker = tick, ann_return = μa, ann_vol = sqrt.(diag(Σa)))

## Random portfolios
# A Dirichlet draw has nonnegative weights summing to one.

Random.seed!(1)
Wrand = rand(Dirichlet(ones(N)), 100_000)
rand_stats = [port_stats(w) for w in eachcol(Wrand)]

scatter([s.vol for s in rand_stats], [s.ret for s in rand_stats],
        zcolor = [s.sharpe for s in rand_stats], ms = 2, msw = 0, label = "random portfolios",
        xlabel = "Annual volatility", ylabel = "Annual return", colorbar_title = "Sharpe")

## Minimum variance: closed form (shorting allowed)
# Minimize w'Σw subject to sum(w) = 1  ->  w = Σ⁻¹1 / (1'Σ⁻¹1). Weights can be negative.

w_mv_short = Σa \ ones(N)
w_mv_short ./= sum(w_mv_short)
DataFrame(ticker = tick, weight = w_mv_short)

## Long-only efficient frontier (quadratic program)
# Minimize variance subject to: weights ≥ 0, sum to 1, and expected return ≥ target.
# Rescale the covariance matrix for the solver. Positive rescaling preserves the optimum.

scaled(Σ) = Σ ./ (tr(Σ) / size(Σ, 1))

function frontier_portfolio(μ, Σ; target = nothing, cap = 1.0)
    n = length(μ)
    m = Model(HiGHS.Optimizer); set_silent(m)
    @variable(m, 0 <= w[1:n] <= cap)
    @constraint(m, sum(w) == 1)
    target === nothing || @constraint(m, μ' * w >= target)
    @objective(m, Min, w' * scaled(Σ) * w)
    optimize!(m)
    assert_is_solved_and_feasible(m)
    value.(w)
end

w_mv = frontier_portfolio(μa, Σa)   # no target -> long-only minimum variance
targets = range(port_stats(w_mv).ret, maximum(μa), length = 40)
frontier = [port_stats(frontier_portfolio(μa, Σa; target = tg)) for tg in targets]

## Maximum Sharpe ratio
# Maximizing (μ'w - rf) / √(w'Σw) is not convex, but substituting y = w / ((μ - rf)'w) turns it
# into a quadratic program: minimize y'Σy subject to (μ - rf)'y = 1, y ≥ 0. Then w = y / sum(y).
# A cap w ≤ cap becomes y ≤ cap * sum(y), since w = y / sum(y).
# The trick needs some allowed portfolio to beat rf; if none does, the problem is infeasible.

function max_sharpe(μ, Σ; rf = rf, cap = 1.0)
    n = length(μ)
    m = Model(HiGHS.Optimizer); set_silent(m)
    @variable(m, y[1:n] >= 0)
    @constraint(m, (μ .- rf)' * y == 1)
    @constraint(m, y .<= cap * sum(y))
    @objective(m, Min, y' * scaled(Σ) * y)
    optimize!(m)
    assert_is_solved_and_feasible(m)
    value.(y) ./ sum(value.(y))
end

w_ms = max_sharpe(μa, Σa)

## Minimum expected shortfall (Rockafellar-Uryasev linear program)
# The objective adds the average excess tail loss to an optimized threshold.

function min_es(X; α = 0.95, cap = 1.0)
    T, n = size(X)
    m = Model(HiGHS.Optimizer); set_silent(m)
    @variable(m, 0 <= w[1:n] <= cap)
    @variable(m, ζ)              # becomes the VaR at the optimum
    @variable(m, u[1:T] >= 0)    # losses beyond ζ
    @constraint(m, sum(w) == 1)
    @constraint(m, [t = 1:T], u[t] >= -X[t, :]' * w - ζ)
    @objective(m, Min, ζ + sum(u) / ((1 - α) * T))
    optimize!(m)
    assert_is_solved_and_feasible(m)
    value.(w)
end

w_es = min_es(X; α)

## Compare portfolios

ports = ["equal" => w_eq, "min var" => w_mv, "max Sharpe" => w_ms, "min ES" => w_es]

summary_tbl = DataFrame([(portfolio = name, port_stats(w)..., hist_var_es(X * w; α)...)
                         for (name, w) in ports])

weights_tbl = DataFrame(ticker = tick)
for (name, w) in ports
    weights_tbl[!, name] = round.(w, digits = 3)
end
weights_tbl

## Plot: frontier with the chosen portfolios

scatter([s.vol for s in rand_stats], [s.ret for s in rand_stats], color = :lightgray, ms = 2, msw = 0,
        label = "random", xlabel = "Annual volatility", ylabel = "Annual return",
        title = "Long-only efficient frontier", legend = :topleft)
plot!([s.vol for s in frontier], [s.ret for s in frontier], lw = 3, color = :black, label = "frontier")
for (name, w) in ports
    s = port_stats(w)
    scatter!([s.vol], [s.ret], ms = 7, label = name)
end
current()

## Plot: weights of each portfolio

groupedbar(first.(ports), reduce(hcat, last.(ports))', bar_position = :stack,
           label = permutedims(tick), ylabel = "Weight", title = "Portfolio weights", legend = :outerright)

## Out-of-sample test
# Freeze weights before the cutoff and measure performance on later observations.

cutoff = Date(2024, 1, 1)
is_train = R.timestamp .< cutoff
Xtr, Xte = X[is_train, :], X[.!is_train, :]
μtr, Σtr = 252 .* vec(mean(Xtr, dims = 1)), 252 .* cov(Xtr)
rf_tr, rf_te = avg_rf(R.timestamp[is_train]), avg_rf(R.timestamp[.!is_train])

oos_ports = ["equal" => w_eq, "min var" => frontier_portfolio(μtr, Σtr),
             "max Sharpe" => max_sharpe(μtr, Σtr; rf = rf_tr), "min ES" => min_es(Xtr; α)]

oos_tbl = DataFrame([(portfolio = name,
                      predicted = port_stats(w; μ = μtr, Σ = Σtr, rf = rf_tr),
                      realized  = port_stats(w; μ = 252 .* vec(mean(Xte, dims = 1)), Σ = 252 .* cov(Xte), rf = rf_te),
                      test_ES   = hist_var_es(Xte * w; α).ES)
                     for (name, w) in oos_ports])
select(oos_tbl, :portfolio, :predicted => ByRow(p -> p.sharpe) => :pred_sharpe,
       :realized => ByRow(r -> r.ret) => :real_ret, :realized => ByRow(r -> r.vol) => :real_vol,
       :realized => ByRow(r -> r.sharpe) => :real_sharpe, :test_ES)

plot(title = "Out-of-sample growth of \$1 (from $cutoff)", ylabel = "Growth of \$1", legend = :topleft)
for (name, w) in oos_ports
    plot!(R.timestamp[.!is_train], exp.(cumsum(Xte * w)), label = name, lw = 2)
end
current()

## Fix 1: weight caps
# A cap reduces concentration and can raise minimum variance at a given return target.

cap = 0.4

# Highest return reachable under the cap: fill the best assets up to `cap` each
function max_return(μ, cap)
    r, left = 0.0, 1.0
    for μi in sort(μ, rev = true)
        x = min(cap, left)
        r += x * μi
        left -= x
    end
    r
end

w_mv_cap = frontier_portfolio(μa, Σa; cap)
targets_cap = range(port_stats(w_mv_cap).ret, max_return(μa, cap), length = 40)
frontier_cap = [port_stats(frontier_portfolio(μa, Σa; target = tg, cap)) for tg in targets_cap]

plot([s.vol for s in frontier], [s.ret for s in frontier], lw = 3, label = "no cap",
     xlabel = "Annual volatility", ylabel = "Annual return", title = "Frontier with a $(Int(cap*100))% cap", legend = :topleft)
plot!([s.vol for s in frontier_cap], [s.ret for s in frontier_cap], lw = 3, label = "cap $(Int(cap*100))%")

## Fix 2: Ledoit-Wolf covariance shrinkage
# The sample covariance S is noisy. Shrink it toward a simple target F = (average variance) * I:
#   Σ_shrunk = δ F + (1-δ) S
# Ledoit & Wolf (2004) give a formula for the δ that minimizes expected estimation error:
# δ grows when S is noisy (the b² term) and shrinks when S is far from F (the d² term).

function ledoit_wolf(X)
    T, n = size(X)
    Y = X .- mean(X, dims = 1)
    S = Y' * Y / T
    F = (tr(S) / n) * I(n)
    d² = sum(abs2, S - F)                                              # distance from S to F
    b̄² = sum(sum(abs2, Y[t, :] * Y[t, :]' - S) for t in 1:T) / T^2    # noise in S
    δ = iszero(d²) ? 0.0 : min(b̄², d²) / d²
    (Σ = δ * F + (1 - δ) * S, δ = δ)
end

lw_fit = ledoit_wolf(X)
Σa_lw = 252 .* lw_fit.Σ
lw_fit.δ   # shrinkage intensity: 0 = keep S, 1 = use F

## Fix 3: risk parity (equal risk contribution)
# Minimize ½ y'Σy - (1/n) Σ log(y_i) over y > 0, then normalize y to sum to one.
# At the optimum y_i (Σy)_i = 1/n. Parameterizing y as exp(x) preserves positivity.

risk_contrib(w, Σ) = w .* (Σ * w) ./ (w' * Σ * w)

function risk_parity(Σ)
    n = size(Σ, 1)
    f(x) = 0.5 * exp.(x)' * Σ * exp.(x) - sum(x) / n
    y = exp.(Optim.minimizer(optimize(f, zeros(n), LBFGS())))
    y ./ sum(y)
end

w_rp = risk_parity(Σa_lw)

DataFrame(ticker = tick,
          w_equal = w_eq,  risk_equal = risk_contrib(w_eq, Σa_lw),
          w_rp    = w_rp,  risk_rp    = risk_contrib(w_rp, Σa_lw))

groupedbar(tick, hcat(risk_contrib(w_eq, Σa_lw), risk_contrib(w_rp, Σa_lw)), label = ["equal weight" "risk parity"],
           ylabel = "Share of portfolio risk", title = "Risk contributions")

## Compare everything, in-sample and out-of-sample
# Estimate the covariance matrix and all portfolios again within the training window.

function build_portfolios(X; α = 0.95, cap = cap, rf = rf)
    n = size(X, 2)
    μ, Σ = 252 .* vec(mean(X, dims = 1)), 252 .* cov(X)
    Σlw = 252 .* ledoit_wolf(X).Σ
    ["equal"                => fill(1 / n, n),
     "min var"              => frontier_portfolio(μ, Σ),
     "max Sharpe"           => max_sharpe(μ, Σ; rf),
     "min var (cap+LW)"     => frontier_portfolio(μ, Σlw; cap),
     "max Sharpe (cap+LW)"  => max_sharpe(μ, Σlw; rf, cap),
     "min ES (cap)"         => min_es(X; α, cap),
     "risk parity (LW)"     => risk_parity(Σlw)]
end

function evaluate(ports, X; α = 0.95, rf = rf)
    DataFrame([(portfolio = name,
                ret       = 252 * mean(X * w),
                vol       = sqrt(252) * std(X * w),
                sharpe    = (252 * mean(X * w) - rf) / (sqrt(252) * std(X * w)),
                ES        = hist_var_es(X * w; α).ES,
                max_dd    = Risk.log_drawdown(X * w),
                max_w     = maximum(w))
               for (name, w) in ports])
end

ports_in  = build_portfolios(X; α)
ports_oos = build_portfolios(Xtr; α, rf = rf_tr)

evaluate(ports_in, X; α)
evaluate(ports_oos, Xte; α, rf = rf_te)

weights_oos = DataFrame(ticker = tick)
for (name, w) in ports_oos
    weights_oos[!, name] = w
end
weights_oos

plot(title = "Out-of-sample growth of \$1 (from $cutoff)", ylabel = "Growth of \$1",
     legend = :outerright, size = (900, 450), left_margin = 5Plots.mm)
for (name, w) in ports_oos
    plot!(R.timestamp[.!is_train], exp.(cumsum(Xte * w)), label = name, lw = 2)
end
current()

## Export full-precision training weights

save_output(weights_oos, "portfolio_weights")

## Chapter report
include(joinpath(@__DIR__, "..", "course", "early.jl"))
early_results(4)
