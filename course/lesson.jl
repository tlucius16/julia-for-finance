using Dates, CSV, DataFrames, Statistics, Random, Distributions, LinearAlgebra
isdefined(@__MODULE__, :report_python) || include(joinpath(@__DIR__, "..", "reports", "chapter_report.jl"))
function lesson(number, table, curve; source = "Seeded teaching model", render = true)
    key = lpad(number, 2, '0')
    root = get(ENV, "FINANCE_OUTPUT_DIR", joinpath(@__DIR__, "..", "output"))
    path = joinpath(root, "lessons", key)
    mkpath(path)
    nrow(table) > 0 && nrow(curve) >= 2 || error("Need results and a series for chapter $number")
    CSV.write(joinpath(path, "table.csv"), table)
    CSV.write(joinpath(path, "curve.csv"), curve)
    provenance = get(ENV, "FINANCE_SAMPLE", "cached") == "synthetic" ? "Synthetic inputs only" : source
    CSV.write(joinpath(path, "meta.csv"), [(; chapter=number, source=provenance, utc=string(now(UTC)))])
    if render && get(ENV, "FINANCE_PDF", "1") != "0"
        python = pdf_python(false)
        if !isnothing(python)
            renderer = joinpath(@__DIR__, "..", "reports", "publish.py")
            run(`$python $renderer lesson $number $root`)
        end
    end
    table
end
