# NWACS_Ecospace_calibrate

Spatial-temporal calibration of the **Northwest Atlantic Continental Shelf (NWACS) MICE
Ecospace model** (Ecopath with Ecosim, Ecospace console) with the R package
[R4EwE](https://github.com/dchagaris/R4EwE). The method is a one-at-a-time parameter
sensitivity followed by a genetic algorithm (GA) that fits Ecospace vulnerabilities,
dispersal, fleet dynamics and environmental responses to the observed timeseries (and,
once wired, the NEFSC spatial survey maps).

This repo is adapted from the reference implementation
[WFS-FEM/WFS-MICE-calibration](https://github.com/WFS-FEM/WFS-MICE-calibration). The
general, model-independent method is documented in the R4EwE
**`ecospace-calibration` skill** (`.claude/skills/ecospace-calibration/` in the R4EwE repo),
with playbooks for reweighting, diagnosing and the EwE mechanics.

> **NWACS has no red tide.** The red-tide parameter group, bounds and the separate
> `05_redtide_mortality.R` script were removed. See `docs/NWACS_adapting_notes.md`.

## Storage layout (why the heavy files are not here)

| tier | holds | where | in git? |
|---|---|---|---|
| **this repo** | scripts, `config_paths.R`, `data/`, phase `inputs/`, slim results | git | ✅ small files only |
| **OneDrive** | the heavy ST driver `.asc` grids + the ST config XML | `…/NWACS-MICE/Ecospace/ST drivers/…` | ❌ referenced by `file.stconfig`, never copied |
| **local disk** | all Ecospace run output (hundreds of GB per GA) | `root.scratch` / `root.archive` | ❌ written outside the repo |

`.gitignore` keeps run output, plots and per-run input copies out even if they land inside
`ga_results/`.

## What is here

| path | contents |
|---|---|
| `01_setup.R` | phase definition, settings, reading inputs and fitting data (sourced by 02-04) |
| `02_base_noise.R` | repeat the base run to measure run-to-run LL noise; check GUI vs console |
| `03_sensitivity.R` | one-at-a-time parameter sensitivity |
| `04_ga.R` | parameter selection, bounds, GA config, launch, post-run plots and archive |
| `config_paths_template.R` | every machine-specific path; copy to `config_paths.R` (git-ignored) |
| `ga_results/phase1/inputs/` | cmd base, obs timeseries, base vulnerabilities, dispersal, fleet dynamics, response pars |
| `data/` | EwE model database |
| `docs/` | `walkthrough.md`, `adapting.md`, `data_sources.md` (from WFS, method is general) and `NWACS_adapting_notes.md` (NWACS-specific checklist) |

## What is NOT here

- The heavy **ST driver `.asc` layers + config XML** (on OneDrive; `file.stconfig`).
- **NEFSC SDM spatial maps** (`dir.obsmaps`; spatial loader not wired yet — see notes).
- **Ecospace run output** (local scratch/archive).

## Quick start

1. `config_paths.R` already exists with placeholder paths — **edit the drive paths**
   (`root.scratch`, `root.archive`, `file.console`, `file.stconfig`, `dir.gui`).
2. Work through `docs/NWACS_adapting_notes.md` — it lists every NWACS value to confirm
   before a real run (lead stanzas, regions, response-file schema, the spatial loader).
3. In R from the repo root, `source("01_setup.R")` should finish with a `Setup OK:` line
   (time-series-only; spatial is off by default).
4. Then `02_base_noise.R` → `03_sensitivity.R` → `04_ga.R`, following `docs/walkthrough.md`.

Developed by David Chagaris, University of Florida.
