# Data sources

What each script expects, where it comes from, and whether it is in this repo. Paths for the
files that are not in the repo are set in `config_paths.R`.

| item | in repo | set in | source |
|---|---|---|---|
| EwE model database (`MICE WFS 2.13 v67020.eweaccdb`) | `data/` | `file.model` | WFS MICE model, Ecosim and Ecospace scenario 8 |
| Ecospace effort timeseries (`ts_mice_ecospace_effort.csv`) | `data/` | `file.effort.ts` | loaded by the console every run (`<TIME_SERIES_FILE>`) |
| Region areas (`combined_regions_5min_attributes.csv`) | `data/` | `file.region.areas` | area of each Ecospace region, km² |
| Observed timeseries with weights | `ga_results/phase6/inputs/` | `01_setup.R` `inputs` | see below |
| Base vulnerabilities, dispersal, fleet dynamics, catch | `ga_results/phase6/inputs/` | `01_setup.R` `inputs` | exported from the EwE GUI |
| Env and red tide response parameters | `ga_results/phase6/inputs/` | `01_setup.R` `inputs` | response shapes used in the model |
| cmd base (console command file) | `ga_results/phase6/inputs/` | `01_setup.R` `inputs` | paths filled in from `config_paths.R` |
| ST driver layers + config XML | **no** | `file.stconfig` | [EnvironmentalDrivers2EwE](https://github.com/WFS-FEM/EnvironmentalDrivers2EwE), [RedTideMaps](https://github.com/WFS-FEM/RedTideMaps) |
| GFISHER sdmTMB maps | **no** | `dir.obsmaps` | [GFISHER](https://github.com/WFS-FEM/GFISHER) |
| GUI base run output | **no** | `dir.gui` | your own Ecospace run in the GUI |
| Ecospace console | **no** | `file.console` | EwE installation |

## Spatial-temporal drivers

The Ecospace scenario reads monthly environmental and red tide layers through the
spatial-temporal framework, configured by an XML file (`WFS_5min_STconfig2.xml` for the 5-min
grid). The layers are not distributed here (size, and some underlying data are not ours to
redistribute). To rebuild them:

- **Environmental layers** (temperature, salinity, chlorophyll and other MODIS/GLORYS
  variables, dbSEABED substrate): [EnvironmentalDrivers2EwE](https://github.com/WFS-FEM/EnvironmentalDrivers2EwE).
- **Red tide layers** (monthly *Karenia brevis* concentration from the FWC HAB monitoring
  program): [RedTideMaps](https://github.com/WFS-FEM/RedTideMaps).

Build them on the same grid (5-min WFS) and years (1985–2024), then build the ST config in the
EwE GUI and point `file.stconfig` at it.

## Fitting data

**Timeseries** (`ts_mice_v5_discards_ecospace_regions_sedar105.csv`, Ecosim CSV format):
regional and whole-shelf biomass indices, catch, landings, discards and fishing mortality.
Stock-assessment-derived series come from SEDAR Stock Synthesis output, processed with
[SS2EwE](https://github.com/WFS-FEM/SS2EwE); survey indices with
[Survey2EwE](https://github.com/WFS-FEM/Survey2EwE). Weights are in the file's weight row
(weight = 1/CV, see the walkthrough). In phase 6, 58 series are scored: type 0 biomass
indices (31), 6 catch on the absolute scale (2), 61 catch on the relative scale (13) and 104
fishing mortality (12). Landings (12), discards (13, total discards) and types 19/20 are in
the file at weight 0: recorded and plotted, not scored. Types 3, 10 and 11 are forcing series
for Ecosim and are not scored.

**Spatial** (GFISHER video survey): sdmTMB-predicted relative MaxN maps on the Ecospace grid,
one per map unit, named by the pool codes they cover
(`GFISHER_sdmTMB_est_mod6-7-8_...asc` = groups 6–8 summed). Built with
[GFISHER](https://github.com/WFS-FEM/GFISHER) (`fn.make_GFISHER_maxn_sdmTMB_maps`).
