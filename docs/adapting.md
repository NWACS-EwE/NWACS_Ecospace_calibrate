# Adapting the scripts to another Ecospace model

The scripts are general R4EwE workflow; what ties them to WFS MICE is listed here. Work
through this list, then run `01_setup.R` until it loads cleanly before running anything else.

## Files

- **cmd base.** Start from your model's own console command file, or copy the one in
  `ga_results/phase6/inputs/` and edit: scenario indices (`ECOSIM_SCENARIO_INDEX`,
  `ECOSPACE_SCENARIO_INDEX`), `N_ECOSPACE_YEARS` (must equal `enyear − styear + 1`), time steps,
  IBM and spin-up settings, thread counts. Keep the four path tags; `01_setup.R` fills them in
  from `config_paths.R`. The cmd base must reproduce your hand-tuned GUI base by itself: the GA's
  base run is the cmd base with only the output folder changed.
- **Base vulnerabilities, dispersal, fleet dynamics, catch.** Export from the EwE GUI in the
  same layout as the files here (vulnerability matrix with prey in rows and predators in columns;
  catch with fleet names in the header row).
- **Env and red tide response parameters.** One row per response function with `fxn_num`,
  `Function.name`, `Function.type` (EwE shape code), `Param.1`–`Param.6` and `used`. Red tide
  responses are identified by name (`red_tide_M0`, `red_tide_foraging`) in `04_ga.R`.
- **Observed timeseries.** Ecosim CSV format with the weight row. Region-specific series need
  the region code; multi-pool series need the pool codes.

## Settings in `01_setup.R`

| setting | WFS MICE | what to change |
|---|---|---|
| `styear`, `enyear` | 1985, 2024 | your run years |
| `relative.types` | 12, 13, 19 | obs types your Ecospace run cannot predict on an absolute scale |
| `stanza.groups`, `lead.stanza` | 4:15; 9, 15 | your multi-stanza group numbers and their lead stanzas |
| `expected_regions` | 0:16 | 0 plus your region ids |
| `spatial.maps`, `spatial.weight`, years | 11 GFISHER maps, 15, 1993–2024 | your spatial data, or `fit.spatial = FALSE` |
| `fn.gfisher_sdmTMB_codes`, `fn.load_gfisher_sdmTMB` | GFISHER file naming | replace with a reader for your maps, returning the same data frame |
| region areas | 5-min WFS regions | your region areas, or drop if you have no multi-region series |

## Choices in `03_sensitivity.R` and `04_ga.R`

- **Test values** (`vul.max.mult`, ±50%): fine as defaults.
- **`rtpars.keep`** in `04_ga.R` keeps the gag and red grouper red tide parameters regardless
  of the sensitivity. Replace with the parameters your study needs estimated, or remove.
- **Bound overrides** after `fn.makeparvec` (`L.bounds['vul_4_19']`, `rt50`–`rt52`) are
  WFS-specific: delete them and add your own after looking at the initial population plot.
- **`min.dLL.rel` and `ga.stop$rtol`**: set from your measured noise (step 2 of the
  walkthrough), not copied.
- **`workers`**: number of parallel console runs; leave cores for the OS. Each console run
  also uses the thread counts in the cmd base.
- **Plots** (`plot.groups` in `05_redtide_mortality.R`): your group names.

## Behaviours to protect

Before the first GA, write down what the model must reproduce regardless of LL (a stock
decline, recruitment variability, a spatial gradient) and how you will measure it. For WFS
MICE this was the gag decline and gag age-0 variability. Check every sensitivity ranking and
GA best against them; the walkthrough's section 3 shows what happens when you don't.

## Things that look like bugs but are EwE behaviour

- Ecospace F follows the effort timeseries; F series barely differ between parameter sets.
- The predicted-effort relaxation weight multiplies map effort by (1 − w) every time step
  (default w = 0.9 → 10× less effort).
- Habitat capacity is normalised by its maximum at t = 0.
- The console writes to the model database on every run.
- A run that dies mid-write leaves only Region_0 files; the `expected_regions` guard stops it
  scoring a falsely low LL.

Details: R4EwE's
[ewe_mechanics.md](https://github.com/dchagaris/R4EwE/blob/main/.claude/skills/ecospace-calibration/references/ewe_mechanics.md).
