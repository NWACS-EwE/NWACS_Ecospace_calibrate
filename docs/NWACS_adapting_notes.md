# NWACS adapting notes — verify before a real run

Adapted from WFS-MICE-calibration. Tracks what still needs doing before the NWACS
calibration runs. Status updated 2026-11-30 after the first pass of edits.

Milestone order: (1) `source("01_setup.R")` loads cleanly → (2) a short `03_sensitivity.R`
with a few workers runs on the laptop → (3) a tiny `04_ga.R` (`gaq01`, small popSize, few
gens) completes → then scale up on the Titan.

## Status at a glance
- **Done:** timeseries split + `TIME_SERIES_FILE` wired through config (§2); env response file
  reformatted to the framework schema (§4); model 67020, console 1.4.4.0, years/groups/fleets,
  lead stanzas set (inactive — no type-104 F series).
- **Decided:** spatial off for now (§6); noise measurement skipped, thresholds small (§7).
- **Open before running:** confirm `01_setup.R` + a short `03` run cleanly with env on (§4);
  fleet-name match (§5); behaviours to protect (§8); run-readiness (§9 — `dir.gui`, close the
  model lock, base vuls/disp/fleet vs 67020).

## 1. Drive paths — `config_paths.R`
- `root.scratch`, `root.archive` — local disks for run output. Both can sit on local `C:` for
  the small tests. On the Titan, point them at the big/fast disks, O: and E:.
- `file.console` — confirm the installed Ecospace console version/path (now 1.4.4.0).
- `file.stconfig` — the ST config XML on OneDrive. The `.asc` grids live next to it, never copied.
- `dir.gui` — output folder of a base Ecospace run you make in the GUI. **Still a placeholder**
  (`C:/NWACS MICE/gui_base`); set it to a real run before 02/03 (see §9).
- `r4ewe.ref` — `"main"` for now; pin a commit (SHA, branch or tag) before a production run.

## 2. Timeseries / command file — DONE
The Ecosim timeseries is split into a console-forcing file and a fitting file, and wired
through config so it is portable:

- **Console forcing:** `data/ts1_1985_2023_type3_ecospace_effort forcing.csv` — stripped to the
  six **type-3 effort** series only (confirmed: Type row = `3,3,3,3,3,3`). Set in
  `config_paths.R` as `file.effort.ts`. `01_setup.R` rewrites the cmd `<TIME_SERIES_FILE>` tag
  from it per machine (added to `cmd.paths` and the exists-check), so the placeholder value in
  the committed cmd no longer matters — portable to the Titan.
- **Fitting:** the FULL reference file (types 0/1/6/61 + 3) stays as `obsts` in
  `ga_results/phase1/inputs/ts1_1985_2023_annual_effort forcing.csv`, read as `obs.ts`.

So the model is driven by effort (type 3) with no catch/index reference series loaded into the
console. `EWE_MODEL_FILE`, `SPATIAL_CONFIG_FILE` and `ECOSPACE_OUTPUT_DIR` are likewise rewritten
by `01_setup.R` from config, so their hardcoded values in the committed cmd don't matter.

## 4. Environmental responses — file reformatted to the WFS schema; testing LIVE
- `NWACS MICE v3.3-Functional responses pars.csv` was reformatted to the framework schema
  (`fxn_num, Function.name, Function.type [numeric; 9 = trapezoid], Param.1-6, used, ...`), so
  `01_setup.R` reads it directly via its framework-schema branch (the old `resp.idx/...` text
  mapping is now unused, kept only as a fallback). With `do.envpref = TRUE` this runs every
  sensitivity — confirm `source("01_setup.R")` and a short `03_sensitivity.R` complete cleanly.
- Confirm any placeholder row is excluded (`used = FALSE`), and that R4EwE's env-shape GA handling
  behaves for `trapezoid` responses (the WFS example used sigmoid/normal/logistic).
- `fit.env` is still **FALSE** in `04_ga.R` — env is tested in the sensitivity but not fitted in
  the GA. Set `fit.env = TRUE` there if you want to fit them.

## 5. Fleets / catch
- No `Catch.csv`, so `fleet.names` come from the fleet-dynamics file (`F.*` prefix stripped):
  striped bass, menhaden, spiny dogfish, bluefish, weakfish, herring. **VERIFY these match the
  fleet labels in the obs timeseries / console output.** If the objective/plot functions need a
  catch-by-fleet export, add one to `inputs` and restore the catch read in `01_setup.R`.

## 6. Spatial likelihood (NEFSC) — OFF for now (decision)
- Keeping `fit.spatial = FALSE`; the NWACS calibration runs **time-series only** for now.
- To add it later: R4EwE ships only a GFISHER loader, so write a NEFSC loader that returns the
  **same data frame** `fn.load_gfisher_sdmTMB` returns (one row per map, with the columns
  `fn.ecospace_objfxn` / `fn.spatial_LL` read). The prior NWACS attempt stacked `.gri` rasters
  and built an `obs.maps.meta` table — reuse that, mapping each map to the group/pool codes it
  covers. Then set `dir.obsmaps`, point `spatial.maps` at the maps, and replace the `stop(...)`
  in the `if(isTRUE(ph$settings$fit.spatial))` block ("SPATIAL - NWACS TODO" in `01_setup.R`).
  If multi-region obs series are added, also provide `region.areas` (`fn.read_region_areas`).

## 7. Noise / thresholds — noise measurement SKIPPED (IBM off)
- `ECOSPACE_USE_IBM = False`, so runs are deterministic — no run-to-run noise to measure.
  `02_base_noise.R` is skipped (kept only as an optional GUI-vs-console check), and
  `03_sensitivity.R` has `n.base.reps = 0` (its `base_noise` SD will be NA — ignore it).
- The noise-derived thresholds in `04_ga.R` are set small accordingly: `min.dLL.rel = 1e-4`
  (keep any parameter with a real effect; the top-N cap still limits the count) and
  `ga.stop$rtol = 5e-4` (a tight convergence guard). Tune if the GA stops too early or too late.

## 8. Behaviours to protect
- Before the first GA, write down what the NWACS model must reproduce regardless of LL (an
  assessed stock trend, recruitment variability) and confirm the weights penalise runs that
  break it. WFS walkthrough §3 shows what goes wrong otherwise.

## 9. Run readiness (environment, not script edits)
- **`dir.gui`** must point at a real GUI base-run output folder: 02/03 score and plot it at the
  top and will error if it is missing. For a first console-only smoke test you can comment out
  the GUI block in 03.
- **Close the model in EwE/Access before running.** A lock file `...67020.laccdb` is present, so
  `data/67020.eweaccdb` is open; the console writes to it every run and can fail/conflict.
- **Base inputs vs 67020.** The base vuls/dispersal/fleet-dynamics exports are `v3.3` (67019-era).
  Confirm they match the 67020 model now wired, or re-export them from 67020.
- `data/` still holds the old `67019.eweaccdb` + `_log.xml` — leftovers, removable.
