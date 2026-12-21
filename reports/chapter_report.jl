function report_python()
    haskey(ENV, "FINANCE_PYTHON") && return ENV["FINANCE_PYTHON"]
    venv = joinpath(@__DIR__, "..", ".venv", Sys.iswindows() ? "Scripts/python.exe" : "bin/python")
    isfile(venv) && return venv
    something(Sys.which("python"), Sys.which("python3"), "")
end

function pdf_python(required)
    python = report_python()
    if isempty(python) || !success(pipeline(`$python -c "import reportlab"`, stderr = devnull))
        msg = "PDF requires Python with ReportLab. See reports/requirements.txt and FINANCE_PYTHON in README.md."
        required && error(msg)
        @warn "No new report was written. $msg"
        return nothing
    end
    python
end

function chapter_report(slug, title; subtitle, takeaway, chart_title, chart,
                        table_title, table, notes, appendix = nothing, required = false)
    get(ENV, "FINANCE_PDF", "1") == "0" && return
    python = pdf_python(required)
    isnothing(python) && return
    renderer = joinpath(@__DIR__, "chapter_pdf.py")
    pdf = normpath(joinpath(get(ENV, "FINANCE_OUTPUT_DIR", joinpath(@__DIR__, "..", "output")), "pdf", "$slug.pdf"))
    mktempdir() do dir
        generated = string(Dates.now(Dates.UTC), "Z")
        CSV.write(joinpath(dir, "heading.csv"), [(; slug, title, subtitle, takeaway, chart_title, table_title, generated)])
        CSV.write(joinpath(dir, "notes.csv"), (; note = collect(notes)))
        CSV.write(joinpath(dir, "chart.csv"), chart)
        CSV.write(joinpath(dir, "table.csv"), table)
        if !isnothing(appendix)
            (; heading, intro, first_title, first_table, second_title, second_table, conclusion) = appendix
            CSV.write(joinpath(dir, "appendix.csv"), [(; heading, intro, first_title, second_title, conclusion)])
            CSV.write(joinpath(dir, "first.csv"), first_table)
            CSV.write(joinpath(dir, "second.csv"), second_table)
        end
        run(`$python $renderer $dir $pdf`)
    end
    @info "Wrote chapter report" pdf
    pdf
end
