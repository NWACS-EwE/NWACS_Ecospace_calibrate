# Walkthrough: calibrating WFS MICE Ecospace

This follows the scripts in order. For each one it covers what the script does, the USER INPUT
values and how they were chosen for WFS MICE, what it writes, and the decisions to make before
the next step. The general method (how to choose weights, how to read a sensitivity or a GA
result) is written up model-independently in the R4EwE
[ecospace-calibration skill](https://github.com/dchagaris/R4EwE/tree/main/.claude/skills/ecospace-calibration),
especially the [reweighting](https://github.com/dchagaris/R4EwE/blob/main/.claude/skills/ecospace-calibration/references/reweighting.md)
and [diagnosing](https://github.com/dchagaris/R4EwE/blob/main/.claude/skills/ecospace-calibration/references/diagnosing.md)
playbooks.

## 0. Concepts

**Phases and labels.** Calibration is a loop of *phases*. A phase is one set of inputs (cmd
base, observed timeseries with weights, response parameters, base vulnerabilities/dispersal/
fleet dynamics) and settings. Each run within a phase has a *label*: `sens1` for the
sensitivity, `noise1` for the noise test, `gaq01`, `gaq02`, ... for quick exploratory GAs,
`ga01` for the full GA. A label is never a date.

```
ga_results/<phase>/inputs/            the phase's inputs; edit them here
ga_results/<phase>/<label>/           results: LL tables, plots, run_info.csv,
                                      inputs/ (frozen copy taken at launch)
<root.scratch>/<phase>/<label>/       Ecospace run folders (scratch disk)
<root.archive>/<phase>/<label>/       the same, after moving them off scratch
```

`fn.calib_start()` creates the folders, copies the inputs, and writes `run_info.csv` (input
file md5s, settings, R4EwE commit, model file md5). `fn.calib_finish()` marks it done. Reusing a
finished label stops with an error, so old results are never overwritten by accident.

**The objective.** `fn.ecospace_objfxn` returns a negative log-likelihood (lower is better):

- each timeseries: `cv = 1/weight`, `sd = sqrt(log(1 + cv^2))`,
  `cost = sum(log(pred/obs)^2) / (2 sd^2)`. Relative series have their catchability (q)
  estimated first, so they constrain shape, not level.
- spatial: `spatial.weight` × the cross-entropy between predicted biomass and each GFISHER map.

**Weights are precisions.** Weight 1 is CV 100%; weight 7 costs ~34× as much per unit of
log-residual as weight 1, weight 20 ~280×. Translate any weight to a CV and ask whether it is
defensible for that data source.

**Ecospace is stochastic.** IBM movement makes the same cmd file give a different LL each run.
Every threshold below (sensitivity cutoff, GA stopping tolerance, "is this difference real")
is set from the measured noise.

## 1. Setup — `01_setup.R`

Sourced by every other script; you rarely run it by hand except to check that it loads.

**USER INPUT**

| item | WFS MICE value | notes |
|---|---|---|
| `phase`, `label.sens` | `phase6`, `sens1` | GA labels are set in `04_ga.R` |
| `inputs` | 7 file names | all in `ga_results/<phase>/inputs/` |
| `refs` | console, GFISHER maps, region areas | from `config_paths.R`; recorded, not copied |
| `spatial.maps` | all 11 maps in `dir.obsmaps` | subset by name to drop maps |
| `styear`, `enyear` | 1985, 2024 | must match `N_ECOSPACE_YEARS` in the cmd base (checked) |
| `obj.fxn` | 3 | `fn.ecospace_objfxn` |
| `fit.abs.catch` | TRUE | absolute catch (type 6) and lead-stanza F are fit on the absolute scale |
| `relative.types` | 12, 13, 19 | forced relative regardless |
| `spatial.weight` | 15 | see the long comment in the script for how this was chosen |
| `spatial.styear/endyear` | 1993–2024 | GFISHER survey years |
| `spatial.cv.weight` | TRUE | down-weights cells with uncertain sdmTMB predictions |
| `expected_regions` | 0:16 | region files a complete run writes (truncated-run guard) |
| `stanza.groups`, `lead.stanza` | gag 0–5+, red grouper 0–5+; lead = 9, 15 | F is absolute only for the lead stanza |

**What it does.** Reads the cmd base and fills in the four machine paths from
`config_paths.R`; reads base vulnerabilities, dispersal, fleet dynamics and response
parameters; reads the observed timeseries and sets which series are relative; loads the
GFISHER maps; reads region areas (multi-region series are area-weighted means).

**Decisions.**

- *Which F series are absolute.* Ecopath sets the lead stanza's biomass from the assessment
  but derives the other stanzas from the stanza equilibrium, so base-year F for gag 0–4 is
  1.3–10× the assessment value while catch matches exactly. Fitting those F absolutely would
  ask the GA to fix an Ecopath level error with Ecospace parameters. Only the 5+ stanzas are
  absolute; the rest are relative (shape only).
- *Spatial weight.* The script comment derives an upper bound from each map's effective sample
  size and explains why 15 was chosen well below it.

## 2. Noise — `02_base_noise.R`

**Before running:** in the EwE GUI, run the base Ecospace scenario and **save the model**.
Unsaved GUI edits are the most common cause of a console/GUI mismatch (a few groups differ
from the first time step).

**USER INPUT:** `label.noise` (`noise1`), `n.reps` (10), `workers`.

**What it does.** Scores the GUI run (`dir.gui`); runs the unchanged base `n.reps` times
(once solo, then all in parallel); reports the replicate mean and SD, and where the GUI LL sits
(z = (GUI − mean) / SD).

**Writes:** `ga_results/<phase>/noise1/base_replicates.csv`, `base_noise.csv`,
`base_noise_by_group.csv`.

**Decisions.**

- |z| < 2: the console reproduces the GUI; go on. Otherwise compare per group
  (`base_noise_by_group.csv`): a few groups far off usually means unsaved GUI edits.
- Note the SD. WFS MICE phase 6: SD 21.2 LL (0.19% of 11,108), most of it from gag 0.
  It sets the sensitivity cutoff and the GA stop tolerance below.

The sensitivity script also runs `n.base.reps` base replicates, so a separate noise run is
only needed when you want the GUI check without a sensitivity.

## 3. Sensitivity — `03_sensitivity.R`

**USER INPUT**

| item | WFS MICE value | notes |
|---|---|---|
| `do.predprey`, `do.envpref`, `do.dispersal`, `do.fleetdyn` | all TRUE | parameter groups to test |
| `vul.min`, `vul.max.mult` | 1.01, 1000 | each vul pair tested at 1.01 and 1000× base |
| `vul.by` | `"pair"` | or `"pred"`: one vul per predator |
| `n.base.reps` | 10 | base replicates for noise |
| `workers` | 24 | parallel console runs |

**What it does.**

1. Plots and scores the GUI base run.
2. Builds the run list: each vul pair low/high, dispersal ±50%, fleet effective power and effort
   multiplier ±50%, each environmental and red tide response switched off; plus the base
   (run 0) and base replicates (runs −1, −2, ...).
3. Writes one cmd file per run (`fn.make_cmd_files`): the cmd base plus one tag line.
4. Runs the base alone and compares it with the GUI (`cbind(fit.gui, fit1)`), then runs
   everything in parallel (`fn.runEwE.parallel`).
5. Saves the LL of every run and the base noise; moves the run folders to the archive
   (robocopy).

**Writes:** `ga_results/<phase>/sens1/LL.rds` and `LL.xlsx` (one row per run: total LL, LL by
group and spatial map, the parameter changed), `runlist.csv`, `base_noise.csv`,
`base_replicates.csv`, `run_info.csv`.

**Reading the result.** Rank runs by ΔLL from base. This is not only parameter selection:

- A large gain from switching a response *off*, or from a run that removes a known
  behaviour (a documented decline, recruitment variability), is a warning about weights or
  model structure, not a parameter to adopt.
- Before any GA, name the behaviours the model must keep and check that the weights penalise
  the runs that break them. Run output does not depend on weights, so this is a rescore of
  `LL.rds`'s run folders, not a rerun. See the
  [reweighting playbook](https://github.com/dchagaris/R4EwE/blob/main/.claude/skills/ecospace-calibration/references/reweighting.md).

**What happened in WFS MICE.** The phase-5 GA improved LL by 40% but its best run had no gag
decline (gag 5+ ×1.13 of 1985 vs ×0.37 in base): ~90% of the gain came from gag age-0
regional indices, which rewarded smoother predictions. Raising the F weights did not help,
because Ecospace F follows the effort timeseries and barely differs between runs. The fix for
phase 6 was to pin the decline with absolute catch *and* absolute lead-stanza F
(`GAG_age6_catch` and `GAG_age6_F` weight 20, `GAG_age6_biomass` 5, non-lead F 2), chosen by
rescoring all 589 sensitivity runs under candidate weights. The age-0 index weights were left
at their CV-derived values. Under the new weights the sensitivity base LL became 11,128 and
the noise SD 21.2.

If the weights change after the sensitivity, rescore it and keep the original
(`LL_<tag>.rds`); `04_ga.R` reads `LL.rds`.

## 4. GA — `04_ga.R`

### 4.1 USER INPUT

| item | ga01 value | notes |
|---|---|---|
| `ga.label` | `ga01` | quick runs first: `gaq01`, ... with a small `ga.popSize` and ~6–10 gens |
| `ga.popSize` | NULL | NULL = 5 × number of parameter groups (370 for ga01) |
| `ga.resume` | NULL | to resume a run that died: the last completed gen; same label |
| `ga.n_gen` | 30 | hard cap |
| `ga.stop` | rtol 0.005, patience 3, min_gen 10 | see 4.4 |
| `min.dLL.rel` | 0.004 | sensitivity cutoff: 0.004 × 11,128 = 45 LL ≈ 2 × noise SD |
| `fit.*` | vuls, env, dispersal, red tide, fleet dynamics on; mediation off | parameter groups |
| `bounds` | see below | |

### 4.2 Parameter selection

From `LL.rds`: drop parameters with |ΔLL| < `min.dLL`, deduplicate (the low and high test of
a vul pair are one parameter), and keep the top `n_parsens` = number of scored data sources
(58 weighted series + 11 maps = 69). The gag and red grouper red tide parameters are kept
regardless (`rtpars.keep`), because the red tide mortality estimate is a goal of the model.
`fn.makeparvec` turns the selection into the parameter vector, bounds and groups (ga01: 98
parameters in 74 groups; a response shape counts as one group).

### 4.3 Bounds

| bound | ga01 | meaning |
|---|---|---|
| `vul.min`, `vul.mult` | 1.01, 200 | vul in [1.01, 200 × base], log-uniform draws |
| `env.min`, `env.max` | 0.5, 2 | multipliers on response shape (slope, width) |
| `env.loc.sd` | 1 | optima/midpoints move at most 1 curve width |
| `fltdyn.min`, `fltdyn.max` | 0.1, 5 | effective power / effort multiplier |
| `redtide.inf.*`, `redtide.slope.*` | 0.5–2, 0.5–5 | red tide response inflection and slope multipliers |

Individual bounds are overridden after `fn.makeparvec` by name (e.g. `L.bounds['vul_4_19']`
keeps gag 0's small-pelagics vulnerability ≥ 5 to preserve gag 0 variability). A misspelled
name silently adds an element, so check the printed table. The script comments record the
reasoning and the known limitation of the env shape bounds.

With `plot.initpop = TRUE` the script draws an initial population and plots it against the
bounds (`preview_init_pop_<label>.pdf`) before launching: check it.

### 4.4 Configuration and stopping

`myconfig` (passed to `fn.GA`): tournament selection (k = 3), elitism 5% of popSize, mutation
probability 0.03, normal draws for env/dispersal/fleet parameters, log-uniform for vuls and red
tide. Stopping: from `stop.min_gen`, stop when the best LL improves by less than
`stop.rtol × |best LL|` over `stop.patience` generations; `n_gen` is a hard cap. Set rtol so
the tolerance is 1–2 noise SD at the expected best LL (ga01: tol 32 LL). ga01 ran to the cap
at generation 30, where the stop rule was also met.

### 4.5 Launching

Run from an interactive R session at the repo root:

```r
source("04_ga.R")
```

The script first runs the GA's base individual (the cmd base alone), then generation 0, then
one generation per pass. Each generation writes its run folders to
`<root.scratch>/<phase>/<label>/gen<NN>/`; elites are carried forward with their original
fitness. Expect 1–2 hours per generation at popSize 370 on 24 workers.

The script sets a Windows registry value that stops crash dialogs from blocking workers
(comment at the top explains how to undo it).

### 4.6 Monitoring

`ga_results/<phase>/<label>/ga_results_<label>.csv` gets one row per generation (best,
median, SD, ...); `ga_evals_<label>.csv` every evaluation. Each generation, look at:

- best LL and change vs base and vs the previous generation; median and SD (convergence);
- the share of offspring worse than base and the number of failed runs;
- the protected behaviours of the current best (for WFS MICE, the gag 5+ end/start biomass
  ratio).

Known issues in R4EwE at the pinned commit: GA console runs time out at 300 s and are
replaced by fresh random draws, so slow runs are selected against; the first batch of
generation 0 can fail and lose the base individual. Neither stops a run.

### 4.7 After the run

The script then: writes the best LL to `run_info.csv`; plots base vs best
(`ecospace fits_<label>_base_vs_best.pdf`, `ecospace series fits_<label>_base_vs_best.pdf`);
and archives (`archive_ga`) into `ga_results/<phase>/<label>/<phase>_<label>/`:

- `results/` — `ga_results`, `ga_evals`, `final_ga_pop`, `final_ga_runs`, `ga_stop`,
  `init_ga_pop`, `parvec`;
- `gui_ready/` — best-fit vulnerabilities, dispersal, fleet dynamics and env responses as
  absolute values, to enter in the GUI;
- `plots/`, `code/` (script snapshots and the R4EwE commit), `README.md`.

The `if(FALSE)` block at the end is run by hand: a slim copy of the final generation (gag and
red grouper outputs only, used by `05_redtide_mortality.R`) and the robocopy move to the
archive disk.

**Reviewing the result.** Rescore base and best per series, attribute the gain to series and
groups, and check that it did not come from removing a protected behaviour. Then list the
parameters at or near their bounds: each is either an escape route the weights left open or a
bound that is too tight. See the
[diagnosing playbook](https://github.com/dchagaris/R4EwE/blob/main/.claude/skills/ecospace-calibration/references/diagnosing.md).

**ga01.** LL 11,094.6 → 6,459.5. The gain: gag age-0 indices −3,020, gag catch/F −1,063
(mostly `GAG_age6_catch`), red grouper catch/F −289, red grouper biomass/indices −169. The
gag decline was kept (gag 5+ ×0.37, catch and F within 4% of observed), and gag age-0 timing
improved (correlation with the indices up to 0.57) though variability is still damped. The
only parameters at bounds were the inflection and slope of the gag 1+ and red grouper 1+ red
tide mortality responses, both at the weak end: a candidate for tighter bounds next phase.

## 5. Red tide mortality — `05_redtide_mortality.R`

**USER INPUT:** `phase`, `ga.label`, `topN.cutoff` (100), `target_ess` (100), `plot.groups`.

**What it does.** For every run in the final generation, computes the annual M0 loss rate per
group from Ecospace's other-mortality loss and biomass (`fn.M0_loss_rate`), then summarises
three ensembles: all runs, the top N by LL, and an Akaike-weighted ensemble whose scale is
chosen to give an effective sample size of `target_ess`. Reads the slim copy if present,
otherwise the full generation on the scratch or archive disk.

**Writes** to `redtide_mortality/`: `mrt_summary_{allruns,topN,wgt}_<phase>_<label>.csv`
(year × group: mean or weighted mean, 5%, 50%, 95%) and one gag plot per ensemble.

## 6. Next phase

Close the phase by deciding what changes: weights, bounds (e.g. the red tide responses on
bounds in ga01), parameters, model structure. Edit the inputs in a new
`ga_results/<phase>/inputs/`, set `phase` in `01_setup.R`, and start again at step 2 or 3.
