#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
# Machine-specific paths for the NWACS MICE Ecospace calibration.
# Copy this file to config_paths.R (git-ignored) and edit it for your machine.
# Every script sources config_paths.R; nothing else in the repo holds a path to
# your machine. See docs/data_sources.md and docs/NWACS_adapting_notes.md.
#
# THREE STORAGE TIERS (this is the whole point of the layout):
#   * this repo (git)   -> scripts, inputs, slim results. Small, versioned.
#   * OneDrive          -> the heavy ST driver .asc grids + ST config XML.
#                          Referenced by path only (file.stconfig); never copied,
#                          never in git.
#   * local disk        -> all Ecospace run output (root.scratch / root.archive).
#                          Many GB; never in git.
#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@

## R4EwE version ----
# install_github pins to this ref in 01_setup.R. Pin a specific commit for a real
# run so results are reproducible; "main" tracks the latest at your own risk.
# For laptop development you can instead load the local source: see 01_setup.R.
r4ewe.ref <- "main"

## run folders (LOCAL disk; this is where model output is piped) ----
# scratch: where the Ecospace console writes run output (fast local disk, many GB)
# archive: where finished runs are robocopy-moved to (large disk); can equal scratch.
# NB: there is no E: drive on this laptop. For the laptop test runs, scratch and
# archive both on C: is fine (small, few runs). On the Titan, point these at the
# big/fast disks there.
root.scratch <- "C:/NWACS MICE"
root.archive <- "C:/NWACS MICE/_archive"   # or a separate disk; may equal root.scratch

## EwE ----
file.console <- "C:/Program Files/EcoSpace Console 1.4.3.1 64-bit/EwEClientConsole.exe"
file.model   <- file.path(getwd(), "data", "NWACS MICE v3.3 67019.eweaccdb")  # EwE model database
# NB the console writes to the model database on every run. If you want data/ to
# stay byte-identical to the repo version, point file.model at a working copy.
# effort forcing timeseries the console loads (<TIME_SERIES_FILE>); type-3 series only.
# The FULL reference file (obsts, read for fitting) stays in ga_results/<phase>/inputs/.
file.effort.ts <- file.path(getwd(), "data", "ts1_1985_2023_type3_ecospace_effort forcing.csv")

## spatial-temporal drivers (HEAVY; stay on OneDrive, referenced only) ----
# The Ecospace scenario reads the monthly .asc driver grids through this ST config
# XML, which itself points at the .asc layers next to it on OneDrive. The
# calibration only records this path; it never reads or copies the grids.
file.stconfig <- "C:/Users/dchagaris/OneDrive - University of Florida/Atlantic menhaden/NWACS-MICE/Ecospace/ST drivers/15min/NWACS MICE 15min ST config.xml"

## spatial fitting data (NEFSC SDM rasters) ----
# NOT WIRED YET. fit.spatial defaults to FALSE in 01_setup.R so you can get the
# time-series-only calibration running first. See docs/NWACS_adapting_notes.md
# for the loader you need to add before turning spatial on.
dir.obsmaps <- NA   # e.g. "C:/.../NWACS/obs spatial data/NEFSC sdm rasters"

## GUI base run output (for the console-vs-GUI check in 02/03) ----
# Output folder of a base Ecospace run you made in the EwE GUI with the SAME model
# and scenario, after SAVING the model. Used only by 02_base_noise.R / 03.
dir.gui <- "C:/NWACS MICE/gui_base"
