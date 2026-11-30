# Walkthrough: calibrating the NWACS MICE Ecospace model

How to pull this repo, test it on a laptop, run it on the Titan, and calibrate the NWACS MICE
Ecospace model at different spatial resolutions and with different environmental (ST) driver
data. It follows the scripts in order and records the choices made for NWACS.

The general, model-independent method (how to choose weights, read a sensitivity, read a GA
result) lives in the R4EwE **`ecospace-calibration` skill**
(`.claude/skills/ecospace-calibration/` in the [R4EwE repo](https://github.com/dchagaris/R4EwE)),
with playbooks for reweighting, diagnosing and EwE mechanics. This file is the NWACS-specific
companion to it.

For the list of settings still to confirm against the live model, see
[NWACS_adapting_notes.md](NWACS_adapting_notes.md).

---

## 0. The method in brief

Calibration is a loop of **phases**. A phase is one set of inputs (command file, observed
timeseries with weights, base vulnerabilities/dispersal/fleet dynamics, environmental response
parameters) and settings. Each run within a phase has a **label** — `sens1` for the sensitivity,
`gaq01`, `gaq02`, … for quick exploratory GAs, `ga01` for a full GA. A label is never a date.

```
ga_results/<phase>/inputs/          the phase's inputs; edit them here
ga_results/<phase>/<label>/         results: LL tables, plots, run_info.csv, inputs/ (frozen copy)
<root.scratch>/<phase>/<label>/     Ecospace run folders (local scratch disk, many GB)
<root.archive>/<phase>/<label>/     the same, after moving them off scratch
```

`fn.calib_start()` creates the folders, copies the inputs, and writes `run_info.csv` (input
md5s, settings, R4EwE commit, model md5). `fn.calib_finish()` marks it done. Reusing a finished
label errors, so results are never silently overwritten.

The workflow is: **sensitivity** (one-at-a-time, rank which parameters matter) → **GA** (fit the
top parameters to the data). The objective (`fn.ecospace_objfxn`, lower is better) is a lognormal
negative log-likelihood over the weighted observed timeseries; a spatial term can be added later
(off for NWACS now).

**NWACS specifics that shape everything below:**
- 17 groups (15 consumers + phytoplankton + detritus); 1985–2023 (39 years).
- **No red tide** (the WFS red-tide step and parameter group are removed).
- **IBM movement is OFF** in the command file, so runs are **deterministic** — there is no
  run-to-run noise. The noise-measurement step is skipped and the GA thresholds are small.
- The model is driven by **effort forcing** (a type-3-only timeseries the console loads); the
  full reference timeseries is used only for fitting.
- Spatial likelihood (NEFSC maps) is **off for now**; this is a time-series calibration.

---

## 1. Onboarding: getting it running on a new machine

The plan is: **clone → set paths → smoke-test on a laptop → pull onto the Titan → run for real.**

### 1.1 Prerequisites (Windows only)

The EwE console runs only on Windows, and the scripts use `shell()`, `robocopy` and `windows()`.

- **EwE 6.7** and the **Ecospace console** (NWACS was set up with **1.4.4.0 64-bit**;
  confirm your installed path/version).
- **R 4.x** (tested with 4.6.2) with: `remotes`, `openxlsx`, `foreach`, `parallel`, `snow`,
  `doSNOW`, `plyr`. `01_setup.R` installs **R4EwE** itself.
- Enough local disk for run output: at 15- or 30-min a test is modest; a full 5-min GA writes
  **hundreds of GB**.

### 1.2 Clone and let R4EwE install itself

```
git clone https://github.com/NWACS-EwE/NWACS_Ecospace_calibrate.git
```

`01_setup.R` runs `remotes::install_github("dchagaris/R4EwE@<r4ewe.ref>")`, where `r4ewe.ref` is
set in `config_paths.R`. Use `"main"` to start; **pin a commit SHA for a production run** so it is
reproducible. (If you are also editing R4EwE locally, swap the install line for
`devtools::load_all("…/R4EwE")` — see the comment at the top of `01_setup.R`.)

### 1.3 What is in the repo vs what you must bring

| | where | notes |
|---|---|---|
| EwE model database (`data/…67020.eweaccdb`) | **in the repo** | holds every Ecospace scenario (one per resolution). The console **writes to it each run**; that is why it lives in `data/` as a working copy. |
| effort forcing + full obs timeseries, base vuls/disp/fleet dynamics, response params | **in the repo** | `ga_results/phase1/inputs/` and `data/` |
| **ST driver layers + ST config XML** | **NOT in the repo** | the heavy `.asc` grids; get them from the project OneDrive or rebuild with [EnvironmentalDrivers2EwE](https://github.com/WFS-FEM/EnvironmentalDrivers2EwE). Keep them OFF the repo. |
| Ecospace run output | **NOT in the repo** | written to your local `root.scratch` / `root.archive` |
| a GUI base run (`dir.gui`) | **you make it** | an Ecospace base run saved from the EwE GUI, used by 02/03 to check the console against the GUI |

### 1.4 Set your machine paths — `config_paths.R`

`config_paths.R` is **git-ignored**: every machine has its own, and it is the *only* file with
paths to your machine. Copy the template and edit:

```
copy config_paths_template.R config_paths.R
```

Then set, for your machine:
- `root.scratch`, `root.archive` — local disks for run output. On a laptop, both on `C:` is fine.
  On the **Titan**, point them at the big/fast disks.
- `file.console` — your Ecospace console `.exe`.
- `file.model` — leave as the `data/` copy.
- `file.effort.ts` — leave as the `data/` type-3 effort file.
- `file.stconfig` — the ST config XML for the resolution/driver set you are running (see §4–§5).
  The `.asc` grids must sit where that XML expects them.
- `dir.gui` — your GUI base-run output folder (or skip for a console-only smoke test, §1.5).
- `r4ewe.ref` — `"main"` to start; a commit SHA for a real run.

`01_setup.R` fills the machine paths (`EWE_MODEL_FILE`, `SPATIAL_CONFIG_FILE`,
`TIME_SERIES_FILE`, `ECOSPACE_OUTPUT_DIR`) into the command file from `config_paths.R` at load,
so **the hardcoded paths in the committed command file do not matter** — this is what makes the
repo portable from laptop to Titan.

### 1.5 Laptop smoke test (verify the plumbing)

The laptop is for confirming everything is wired, not for a real calibration.

1. From the repo root in R: `source("01_setup.R")`. It should end with a `Setup OK:` line
   (17 groups, 39 years, N obs series, `fit.spatial = FALSE`). Fix any path/schema error it
   reports (most are in `config_paths.R` or the response file).
2. **One base run.** Either run `02_base_noise.R` with `n.reps <- 1`, or run the top of
   `03_sensitivity.R` down through the first `fn.runEwE(... runlist$cmd_file[1] ...)`. This
   confirms the console launches, reads the model + ST drivers, writes output to `root.scratch`,
   and is scored by `fn.ecospace_objfxn`. If you have no GUI base run yet, comment out the
   `dir.gui` plotting/scoring block at the top.
3. **A tiny GA** (§6): in `04_ga.R` set `ga.label <- "gaq01"`, `ga.popSize <- 20`,
   `ga.n_gen <- 4`, `workers <- 4`, and source it. If it completes and writes
   `ga_results/phase1/gaq01/…`, the whole pipeline works.

Use a coarse resolution (30- or 15-min) for the laptop so runs are quick.

### 1.6 On the Titan (the real runs)

Pull the same repo, make a `config_paths.R` with the Titan's disks and console path, raise
`workers` (e.g. 24) in `03`/`04`, and run the full sensitivity then the GA. Everything else is
identical — the scripts don't change between machines, only `config_paths.R`.

---

## 2. The scripts, in order

### `01_setup.R` — sourced by 02–04
Reads `config_paths.R`, installs/loads R4EwE, defines the phase (`phase <- "phase1"`), fills the
command-file paths from config, reads the inputs and the observed timeseries, standardises group
names, maps the environmental response file, and sets the globals the workers read. Run it alone
only to check it loads. Key NWACS settings (in the `settings` list):

| setting | value | note |
|---|---|---|
| `styear`, `enyear` | 1985, 2023 | must equal `N_ECOSPACE_YEARS` (39) in the command file |
| `obj.fxn` | 3 | `fn.ecospace_objfxn` |
| `fit.abs.catch` | TRUE | type-6 catch and type-1 biomass fit on the absolute scale |
| `relative.types` | none | NWACS obs types are 0/1/3/6/61; nothing extra to force relative |
| `fit.spatial` | FALSE | NEFSC loader not wired (see adapting notes §6) |
| `stanza.groups` / `lead.stanza` | multi-stanza groups / their lead | inactive now — no type-104 F series |

### `02_base_noise.R` — **optional for NWACS**
Measures console run-to-run LL noise and checks the console against the GUI. With **IBM off the
model is deterministic (noise ≈ 0)**, so this step is skipped in the NWACS workflow and kept only
as an optional one-off GUI-vs-console check. Needs a real `dir.gui`.

### `03_sensitivity.R`
Runs each parameter one at a time (every vulnerability pair low/high, dispersal ±50%, fleet
effective-power and effort-multiplier ±50%, each environmental response switched off) plus the
base, scores them all in parallel, and saves `LL.rds` (read by `04_ga.R`). Rank runs by ΔLL from
base to see which parameters matter. NWACS settings: `do.predprey/do.dispersal/do.fleetdyn/
do.envpref` all TRUE; `n.base.reps <- 0` (no noise to measure); `workers` small on the laptop,
~24 on the Titan. This is the big compute step — run it on the Titan for the real thing.

### `04_ga.R`
Selects the top parameters from `LL.rds`, sets bounds, configures and launches the GA, then plots
base-vs-best and archives the slim results. NWACS: **no red tide** (`fit.redtide` removed);
`fit.vuls/fit.disp/fit.fltdyn` on, `fit.env` **off** (env is tested in the sensitivity but not
fitted — set `fit.env = TRUE` to fit it). Thresholds are small because the model is deterministic:
`min.dLL.rel = 1e-4`, `ga.stop$rtol = 5e-4`. Output archives to
`ga_results/<phase>/<label>/<phase>_<label>/`, including `gui_ready/` best-fit parameters to
enter back in the EwE GUI.

---

## 3. Running different resolutions (5 / 15 / 30 min)

Resolution is a property of the **Ecospace scenario** and its **ST config**, not of the R code.
In the NWACS model each resolution is a separate Ecospace scenario, paired with its own ST config
XML and `.asc` grids:

| resolution | `ECOSPACE_SCENARIO_INDEX` | ST config (on OneDrive) |
|---|---|---|
| 30 min | 1 | `…/ST drivers/30min/NWACS MICE 30min ST config.xml` |
| 15 min | 2 | `…/ST drivers/15min/NWACS MICE 15min ST config.xml` |
| 5 min | 3 | `…/ST drivers/5min/NWACS MICE 5min ST config.xml` |

*(Scenario indices from the model's Ecospace scenario list — verify in the EwE GUI; `ECOSIM_SCENARIO_INDEX`
stays 1 and `N_ECOSPACE_TIMESTEPS_YEAR` stays 12 for all.)*

**To calibrate a given resolution, use a phase per resolution** (the phase owns the command file,
so the scenario index and run length travel with it):

1. Make `ga_results/<phase>/inputs/` for that resolution (e.g. copy `phase1/inputs/` to
   `phase_15min/inputs/`). The only command-file line that differs between resolutions is
   `<ECOSPACE_SCENARIO_INDEX>` (set it per the table); the three machine paths are rewritten from
   `config_paths.R` at load, so leave them as placeholders. Keep `N_ECOSPACE_YEARS = 39`.
2. In `config_paths.R`, point `file.stconfig` at that resolution's ST config XML (and make sure
   the `.asc` grids are where the XML expects them).
3. In `01_setup.R`, set `phase <- "<phase for this resolution>"`.
4. Run `03` then `04` as usual.

Each phase's results and run folders stay separate, so resolutions never collide. The model
database (`data/…eweaccdb`) already contains all the scenarios, so you do **not** swap models
between resolutions — only the command file's scenario index and `file.stconfig`.

Start coarse. 30-min runs are fast and good for testing the whole chain; move to 15- and 5-min
once it works. A 5-min GA is a Titan-scale job (hundreds of GB of output, 1–2 h per generation).

---

## 4. Running with different ST driver data

"Different ST driver data" means a different set of `.asc` environmental layers (a different
reanalysis product, variable set, or time span) with its own ST config XML. The repo never holds
the grids, so switching driver sets is a `config_paths.R` change:

1. Build or obtain the driver set (e.g. with
   [EnvironmentalDrivers2EwE](https://github.com/WFS-FEM/EnvironmentalDrivers2EwE)) on the correct
   grid and years, and build its ST config XML in the EwE GUI.
2. Point `file.stconfig` at that XML. The `.asc` layers must sit where the XML references them.
3. Give it its **own phase** (e.g. `phase_15min_driverB`) so the inputs, settings and results are
   recorded separately and `run_info.csv` captures which drivers were used. Run `03`/`04`.

Because `file.stconfig` is recorded in `run_info.csv` for every run, each result always says which
driver set and resolution produced it.

---

## 5. Quick runs (small population, few generations)

Quick runs are for checking the plumbing, exploring bounds and behaviour, and timing — not for the
final fit. Everything is driven from the **USER INPUT** block at the top of `04_ga.R`:

| knob | quick value | full value | effect |
|---|---|---|---|
| `ga.label` | `gaq01`, `gaq02`, … | `ga01` | separate label so quick runs never collide with the full run |
| `ga.popSize` | a small number, e.g. `20` | `NULL` (= 5 × number of parameter groups) | individuals per generation — the main cost driver |
| `ga.n_gen` | `4`–`8` | `30` | generations (hard cap; the stop rule can end it earlier) |
| `workers` | `4` (laptop) | ~`24` (Titan) | parallel console runs; leave cores for the OS |
| `plot.initpop` | `TRUE` | `TRUE` | draws the initial population vs the bounds before launching — always check it |

A quick GA still runs the base individual and generation 0 first, writes to
`<root.scratch>/<phase>/gaq01/`, and produces the same result files, so you can confirm the full
chain (selection → bounds → GA → plots → archive) in minutes rather than hours. Keep
`ga.n_gen` and `ga.popSize` small and the resolution coarse for a laptop quick run.

To shrink the **sensitivity** for a quick test, switch parameter groups off in `03_sensitivity.R`
(`do.predprey`, `do.envpref`, …) or set `vul.by <- "pred"` (one vulnerability per predator instead
of per pair). The sensitivity is otherwise a single large run per phase; do the real one on the
Titan.

---

## 6. Current setup snapshot and what's still open

Decisions already made (see git history and `config_paths.R`): model 67020; console 1.4.4.0;
effort-forcing timeseries split out and wired through config; environmental response file in the
framework schema; spatial off; noise skipped with small thresholds; env tested but not yet fitted.

Still to confirm before trusting a result (details in
[NWACS_adapting_notes.md](NWACS_adapting_notes.md)): that `01_setup.R` + a short `03` run cleanly
with env on; the multi-stanza group numbers and lead stanzas; the fleet-name match; the behaviours
the model must preserve (write these down before the first GA); and `dir.gui` / the base run. The
NEFSC spatial likelihood is a later addition (§4 of the notes).

## 7. Next phase

Close a phase by deciding what changes — weights, bounds, parameters, resolution, driver set, or
model structure — then start a new phase: new `ga_results/<phase>/inputs/`, set `phase` in
`01_setup.R`, and begin again at the sensitivity.
