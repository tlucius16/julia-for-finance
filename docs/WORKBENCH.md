# Running the finance course

Start in the repository root. Complete [Julia and PDF setup](../README.md#setup) once while online. The PDF environment uses both ReportLab and pypdf. After the dependencies are installed, the offline edition needs no market data connection.

## Choose a workflow

| Goal | Command | Where to look |
| --- | --- | --- |
| Learn without downloading market data | `julia --project=. run.jl --offline --quick --all` | `output/offline/pdf/quantitative-finance.pdf` |
| Publish the course with cached public data | `julia --project=. run.jl --all` | `output/pdf/` |
| Study a single topic | `julia --project=. run.jl 11` | `output/pdf/11-fixed-income.pdf` and `data/11_*.csv` |
| Compare disciplines | `julia --project=. run.jl 10 12 13 25 30` | Backtest, replication, allocation, shocks and decision reports |
| Update all 29 strategies | `julia --project=. run.jl --strategies` | `output/strategies/` and `output/pdf/options-atlas.pdf` |
| Change a trade | `julia --project=. strategies.jl iron_condor --spot=120 --volatility=0.28 --pdf` | `output/pdf/strategies/iron_condor.pdf` |
| Check existing results | `julia --project=. labs.jl` | Five worked checks using the market results from 09–13 |

The group runner defaults to 09–13. Use `--quick` with `--all` or `--strategies` to reduce the number of option strategy simulations. Record sample sizes when comparing tail estimates. Use `FINANCE_PDF=0` for Julia calculations and CSVs alone.

A first lesson for self-study is to run Chapter 11, shift the yield by 100 basis points in the dashboard and explain the gap between duration and full repricing. For a class, share `exercises.pdf` with the generated report collection. Keep `solutions.pdf` for grading. For a portfolio review, start at the Chapter 13 desk reports, reconcile one period against the daily ledger, then use 25 and 30 to challenge the risk limit. Chapter 30 is a separate simulated mandate.

## Explore a run

After building the course, start the server that matches the edition.

```sh
julia --project=. dashboard.jl --offline
```

Omit `--offline` for the market edition. Open [localhost](http://127.0.0.1:8765), then stop the server with Ctrl+C when finished. To run a second server in another terminal, set `FINANCE_PORT` to another available local port. The server binds to the loopback address.

- Portfolio and Market read the latest local tables. Each series can end on a different date.
- Risk, Bonds, Backtest and Options run Julia calculations. Change the inputs and apply them before downloading a custom factsheet. Options uses 10,000 seeded simulation draws in the dashboard. The library and the command line can use different sample sizes.
- Backtest momentum ranks the training window after skipping the final 21 sessions. The Chapter 10 notebook uses a fixed 126-session ranking window and the same skip. Costs, windows and rebalance frequency must match for a valid comparison.
- Reports lists the current PDFs, restores recent calculations and compares two saved strategies. The server stores inputs and results under `sessions/` as local JSON. Restoring uses recorded numbers. Applying inputs again or requesting a new PDF uses the current data and code.

## Follow the data

The market edition uses `data/` for inputs and calculation tables, and `output/` for publications. The synthetic edition writes to `output/offline/data/` and `output/offline/`. Preserve that separation when comparing results.

- Chapter 01 caches the ten-year Treasury yield in `tnx.csv`. Move this file aside before rerunning 01 to request a new copy. See [data refresh](../README.md#data-and-caching) for fund prices, index history and option snapshots.
- Chapter 03 produces features for 06. If the features are absent, the group runner inserts 03 before 06. Rerun both after changing the underlying history.
- Chapter 25 reads `crisis_spx.csv`. After loading `src/Scenarios.jl`, call `Scenarios.crisis_windows(; refresh=true)` to refresh the index. Check the start, end and source fields in `25_crises.csv`. Missing endpoints and offline examples use explicitly labeled scenarios. Rate, credit, liquidity and operational shocks are assumptions.
- The [strategy guide](STRATEGIES.md) explains the seven CSVs, modeled prices, terminal values, path assumptions and position sizing. Replay uses changes in the underlying. A missing price history triggers a labeled simulation.
- Chapters 01–09 and 14–30 save `meta.csv`, `table.csv` and `curve.csv` under `lessons/NN/`. The metadata identifies the run time and source. Several chapters use controlled simulations even in the market edition.

## Audit and reproduce

Each group execution creates a directory in `runs/` inside the active output folder. The standalone strategy command also archives by default. Setting `FINANCE_OUTPUT_DIR` on that command sends the tables directly to a custom folder. Running individual notebook cells updates current files directly.

| Entry | Contents |
| --- | --- |
| `run.toml` | UTC times, arguments, Julia version, Git revision, selected settings, status, changed data and SHA-256 file digests |
| `source/` | Snapshot of the course, calculations, project environment, tests and renderers |
| `inputs/` | Recognized cached feeds and feature inputs, including first downloads |
| `results/` | Generated data CSVs written during this execution |
| `output/` | Reports, strategy tables, lesson exports and optional workbook generated by this execution |

To check a saved run from the Julia REPL, substitute an actual directory name.

```julia
include("src/RunArchive.jl")
folder = joinpath("output", "runs", "YOUR-RUN-ID")
@assert RunArchive.verify(folder)
```

The check requires a completed run, the exact recorded set of files and matching digests. Keep personal notes outside the archive. A failed run leaves a partial archive for diagnosis. If a report cannot be replaced, the publisher restores the earlier files. Data CSVs can already have changed, so run one group at a time.

For a reproduction, copy `source/` to a fresh work directory and copy `inputs/` into its `data/` directory for a market run. Install the recorded environment. Restore the settings and rerun the arguments in `run.toml`. An offline run regenerates its own fixtures. Compare the numeric tables, allowing for rounding and solver tolerances. UTC timestamps and PDF metadata will differ. Keep the original archive intact.

## Publish and export

A complete run binds the 30 lessons to their reports, creates separate practice and solution books, and builds a strategy atlas. The report collection also includes daily risk, monthly performance, annual attribution, hedge effectiveness and stress testing. To rebind the latest market results after editing the lesson text or layout, run the following from PowerShell.

```powershell
julia --project=. reports/desk.jl
.venv\Scripts\python.exe reports/publish.py edition output
```

Rebinding uses the available tables and existing Chapter 10–13 reports. Those inputs may come from different runs. Use `--all` for an edition produced in a single execution. On macOS and Linux use `.venv/bin/python`. Set `FINANCE_PYTHON` to choose another interpreter for reports launched by Julia.

For editable Excel outputs, Node must be able to resolve `@oai/artifact-tool`. The package is available in the development environment and is separate from Julia setup. Without this optional dependency, the CSV and PDF workflows still work.

```sh
julia --project=. run.jl --all --offline --quick --xlsx
node reports/workbook.mjs
```

The first command exports `output/offline/excel/finance-course.xlsx`. The second builds `outputs/finance-course/finance-course.xlsx` from market results for Chapters 11 and 13 and all 29 option strategies. The four tabs cover portfolio results, attribution, the bond curve and strategy sizing. Changing the workbook edits local scenarios. Regenerate it after changing the Julia inputs.

## Verify the installation

```powershell
julia --project=. test/runtests.jl
julia --project=. test/forecast_timing.jl
.venv\Scripts\python.exe -m unittest discover -s reports
.venv\Scripts\python.exe test/check_publication.py output
.venv\Scripts\python.exe test/check_publication.py output/offline
node test/web.mjs
```

The forecast test runs Chapter 03 twice to check for look-ahead. The [December 2026 audit](AUDIT-2026-12-21.md) records why the training window matters. The two publication checks require the corresponding edition.

The final command uses Playwright and a running dashboard. It defaults to Edge and supports `BROWSER_CHANNEL` and `FINANCE_PORT` overrides. It tests the seven views, reconciles risk contributions, edits a yield and a volatility shock, downloads a factsheet, compares stored results and checks a narrow screen.
