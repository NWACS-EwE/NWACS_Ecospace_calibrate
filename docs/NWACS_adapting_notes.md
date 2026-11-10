# NWACS adapting notes — verify before a real run

This scaffold was adapted from WFS-MICE-calibration. The scripts load and run the
time-series-only calibration with the NWACS inputs as copied, but several NWACS-specific
choices were made from the example files, not confirmed against the live model. Work
through this list. Every item is tagged `VERIFY` or `NWACS TODO` in the scripts.

Milestone order: (1) `source("01_setup.R")` loads cleanly → (2) a short `03_sensitivity.R`
with a few workers runs on the laptop → (3) a tiny `04_ga.R` (`gaq01`, small popSize, few
gens) completes → then scale up on the Titan.

## 1. Drive paths (you said you'd set these) — `config_paths.R`
- `root.scratch`, `root.archive` — local disks for run output. **No `E:` on this laptop**;
  both can sit on `C:` for the small tests. On the Titan, point them at the big/fast disks.
- `file.console` — confirm the installed Ecospace console version/path (template guesses
  `1.4.3.1`).
- `file.stconfig` — the ST config XML on OneDrive (already set to the path from your cmd
  template). The `.asc` grids live next to it and are never copied.
- `dir.gui` — output folder of a base Ecospace run you make in the GUI (needed by 02/03/04).
- `r4ewe.ref` — `"main"` for now; pin a commit before a production run. For laptop dev you
  can instead `devtools::load_all("C:/Users/dchagaris/Github/R4EwE")` (see the top of
  `01_setup.R`).

## 2. Model / cmd base
- The cmd base (`NWACS MICE CommandFile_template_15min.txt`) has **no `<TIME_SERIES_FILE>`
  tag** — NWACS effort/forcing lives in the Ecosim scenario in the database, so `01_setup.R`
  does not set one. Confirm this is intended (WFS loaded an external effort CSV; NWACS does
  not).
- `01_setup.R` fills `<EWE_MODEL_FILE>`, `<SPATIAL_CONFIG_FILE>` and `<ECOSPACE_OUTPUT_DIR>`
  from `config_paths.R`; the output dir is then rewritten per run to scratch. `N_ECOSPACE_YEARS`
  must stay 39 (1985-2023).
- **`ECOSPACE_USE_IBM` is False** → runs are (near) deterministic, so base-run noise should be
  ~0. That is expected; it just means the sensitivity cutoff and GA stop tolerance can be small.
- The console writes to the model database on every run. If you want `data/` to stay
  byte-identical to the repo, point `file.model` at a working copy.

## 3. Groups, stanzas, regions — `01_setup.R` settings
- `stanza.groups = c(1,2,3, 4,5, 7,8, 9,10, 11,12)` and `lead.stanza = c(3,5,8,10,12)` were
  inferred from `FG_names_standardized.csv` (striped bass 1-3, menhaden 4-5, bluefish 7-8,
  weakfish 9-10, Atlantic herring 11-12; spiny dogfish = 6 single stanza). **VERIFY the group
  numbers and which stanza is the *leading* one for each in the EwE model.** Note: NWACS has no
  type-104 F series in the obs file, so this setting is currently inactive (kept for when F
  series are added).
- `expected_regions = 0` (whole grid only). **VERIFY whether the NWACS Ecospace scenario uses
  sub-regions.** If it does, set this to `c(0, <region ids>)` and add region areas (see §6).
- `relative.types = numeric(0)` — the NWACS obs types present are 0, 1, 3, 6, 61; nothing extra
  needs forcing to the relative scale (type 0 index and type 61 are already relative; type 1
  biomass and type 6 catch are absolute under `fit.abs.catch = TRUE`). Confirm the obs file's
  Type row matches.

## 4. Environmental responses — `01_setup.R`, `03`, `04`
- `NWACS MICE v3.3-Functional responses pars.csv` uses a different schema than the framework
  expects (`resp.idx, resp.name, shape[text], par1-4` vs `fxn_num, Function.name,
  Function.type[numeric], Param.1-6, used`). `01_setup.R` maps it and converts the shape text
  to the EwE code (all rows are `trapezoid` = 9). **VERIFY the shape→code map and the `used`
  flags** — e.g. row 53 `Environmental response 53` looks like a placeholder; set `used = FALSE`
  for any such rows (edit the file or the mapping in `01_setup.R`).
- Env fitting is **off by default** (`do.envpref = FALSE` in 03, `fit.env = FALSE` in 04). Turn
  both on together once the schema is confirmed. Also confirm R4EwE's env-shape GA handling
  behaves for `trapezoid` responses (the WFS example used sigmoid/normal/logistic shapes).

## 5. Fleets / catch
- There is no `Catch.csv` in the NWACS example, so `fleet.names` are taken from the
  fleet-dynamics file (`F.striped bass`, `F.menhaden`, `F.spiny dogfish`, `F.bluefish`,
  `F.weakfish`, `F.herring`, with the `F.` prefix stripped). **VERIFY these match the fleet
  labels in the obs timeseries and the console output.** If the objective/plot functions need a
  catch-by-fleet export, add one to `inputs` and restore the catch read in `01_setup.R`.

## 6. Spatial likelihood (NEFSC) — `01_setup.R` "SPATIAL - NWACS TODO"
- `fit.spatial = FALSE` for now. R4EwE only ships a GFISHER sdmTMB loader
  (`fn.load_gfisher_sdmTMB`, `fn.gfisher_sdmTMB_codes`); there is no NEFSC loader.
- To turn spatial on: write a loader that reads your NEFSC SDM rasters and returns the **same
  data frame** `fn.load_gfisher_sdmTMB` returns (one row per map, with the columns
  `fn.ecospace_objfxn` / `fn.spatial_LL` read — inspect those functions and a GFISHER example).
  The prior NWACS attempt stacked `.gri` rasters directly and built an `obs.maps.meta` table —
  reuse that reader, mapping each map to the group/pool codes it covers. Then set `dir.obsmaps`
  in `config_paths.R`, point `spatial.maps` at the maps, and replace the `stop(...)` in the
  `if(isTRUE(ph$settings$fit.spatial))` block.
- If NWACS has multi-region obs series, also provide `region.areas` (a
  `combined_regions_*_attributes.csv` read by `fn.read_region_areas`) and set it on `refs` /
  `region.areas` in `01_setup.R`.

## 7. Thresholds set from measured noise
- `min.dLL.rel` (04) and `ga.stop$rtol` (04) are placeholders. After 02/03 give you the
  base-replicate SD, set them so the cutoff ≈ 2× noise SD and the stop tolerance ≈ 1-2× noise SD
  at the expected best LL (see the walkthrough and the skill's reweighting playbook).

## 8. Behaviours to protect
- Before the first GA, write down what the NWACS model must reproduce regardless of LL (e.g. an
  assessed stock trend, recruitment variability) and confirm the weights penalise runs that
  break it. The WFS walkthrough §3 shows what goes wrong otherwise.
