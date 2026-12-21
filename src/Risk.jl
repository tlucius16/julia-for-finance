module Risk
using Statistics, Distributions
export hist_var_es, normal_var_es, rolling_var, kupiec, christoffersen, log_drawdown

check_confidence(α) = 0 < α < 1 || throw(ArgumentError("confidence must lie in (0, 1)"))

function hist_var_es(r; α = 0.95)
    check_confidence(α)
    isempty(r) && throw(ArgumentError("empty sample"))
    q = quantile(r, 1 - α)
    (VaR = -q, ES = -mean(r[r .<= q]))
end

function normal_var_es(r; α = 0.95)
    check_confidence(α)
    length(r) >= 2 || throw(ArgumentError("Need two returns to estimate volatility"))
    μ, σ = mean(r), std(r)
    z = quantile(Normal(), 1 - α)
    (VaR = -(μ + σ * z), ES = -(μ - σ * pdf(Normal(), z) / (1 - α)))
end

function rolling_var(r, f; win = 252, α = 0.95)
    win isa Integer && 0 < win < length(r) || throw(ArgumentError("Need a positive window and a later observation"))
    [f(r[t-win:t-1]; α).VaR for t in win+1:length(r)]
end

function log_drawdown(r)
    # Include the initial investment in the running high-water mark.
    wealth = [0.0; cumsum(r)]
    -expm1(minimum(wealth .- accumulate(max, wealth)))
end

function kupiec(breaches, α)
    isempty(breaches) && throw(ArgumentError("empty sample"))
    check_confidence(α)
    all(x -> x in (0,1), breaches) || throw(ArgumentError("Expected binary breach indicators"))
    T, x = length(breaches), sum(breaches)
    p, π̂ = 1 - α, x / T
    LR = -2 * ((T - x) * log(1 - p) + x * log(p) - xlogp(T - x, 1 - π̂) - xlogp(x, π̂))
    (breaches = x, expected = p * T, rate = π̂, LR = LR, pvalue = ccdf(Chisq(1), LR))
end

xlogp(n, p) = n == 0 ? 0.0 : n * log(p)   # treats 0 * log(0) as 0

function christoffersen(breaches)
    length(breaches) >= 2 || throw(ArgumentError("Need two observations for transitions"))
    all(x -> x in (0,1), breaches) || throw(ArgumentError("Expected binary breach indicators"))
    prev, curr = Bool.(breaches[1:end-1]), Bool.(breaches[2:end])
    n00 = sum(.!prev .& .!curr); n01 = sum(.!prev .& curr)
    n10 = sum(prev .& .!curr);   n11 = sum(prev .& curr)
    # The independence test requires observations following both states.
    π01 = n00 + n01 == 0 ? missing : n01 / (n00 + n01)
    π11 = n10 + n11 == 0 ? missing : n11 / (n10 + n11)
    if ismissing(π01) || ismissing(π11)
        return (P_breach_after_calm = π01, P_breach_after_breach = π11, LR_ind = missing, pvalue_ind = missing)
    end
    π̂ = (n01 + n11) / (n00 + n01 + n10 + n11)
    LR = -2 * (xlogp(n00 + n10, 1 - π̂) + xlogp(n01 + n11, π̂) -
               xlogp(n00, 1 - π01) - xlogp(n01, π01) - xlogp(n10, 1 - π11) - xlogp(n11, π11))
    (P_breach_after_calm = π01, P_breach_after_breach = π11, LR_ind = LR, pvalue_ind = ccdf(Chisq(1), LR))
end

end
