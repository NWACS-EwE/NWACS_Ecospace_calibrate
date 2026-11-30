#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
# Setup for the NWACS MICE Ecospace calibration. Sourced by 02-04; run from the
# repo root. Defines the phase (inputs, settings), reads the inputs and the
# fitting data, and sets the globals R4EwE and its cluster workers read.
#
# Adapted from WFS-FEM/WFS-MICE-calibration (docs/walkthrough.md section 1) for
# NWACS MICE. Differences from the WFS version are marked "NWACS". Items you must
# confirm against the NWACS model before a real run are marked "VERIFY" and
# listed in docs/NWACS_adapting_notes.md.
#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
#rm(list=ls())
if(!file.exists("config_paths.R"))
  stop("config_paths.R not found in ", getwd(), ": copy config_paths_template.R to config_paths.R and edit it")
source("config_paths.R")

# R4EwE: install the pinned commit from GitHub (skips if unchanged). For local
# development on the laptop you can instead load the working tree directly:
#   devtools::load_all("C:/Users/dchagaris/Github/R4EwE")   # then comment out the install line
remotes::install_github(paste0("dchagaris/R4EwE@", r4ewe.ref), upgrade=FALSE)
library(R4EwE)
library('openxlsx')   #write.xlsx (sensitivity results)
#parallel: R4EwE calls foreach / registerDoSNOW / clusterExport unqualified
library('foreach'); library('parallel'); library('snow'); library('doSNOW')

#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
#USER INPUT---------------------------------------------------------------------
#A phase owns its input files and settings; each run in it has a label, never a date.
#  inputs   ga_results/<phase>/inputs/          edit / export the phase's inputs HERE
#  results  ga_results/<phase>/<label>/         LL tables, plots, run_info.csv, inputs/ (frozen copy)
#  scratch  <root.scratch>/<phase>/<label>      Ecospace run dirs (local disk)
#  archive  <root.archive>/<phase>/<label>      same tree after the manual robocopy
#Nothing is created until fn.calib_start() at launch. Reusing a done label errors.

##phase and run labels----
phase      <- "phase1"
label.sens <- "sens1"     #read by both run scripts; GA labels are set in 04_ga.R (ga.label)

##roots----
dir.main     <- getwd()
root.results <- file.path(dir.main, "ga_results")   #root.scratch, root.archive: config_paths.R

##input files (in ga_results/<phase>/inputs/)----
#NWACS: no separate Catch.csv (fleet names come from the fleet-dynamics file below);
#no red tide response file. "envpars" here is the environmental functional-response file.
inputs <- c(cmdbase  = "NWACS MICE CommandFile_template_15min.txt",
            obsts    = "ts1_1985_2023_annual_effort forcing.csv",
            envpars  = "NWACS MICE v3.3-Functional responses pars.csv",
            basevul  = "NWACS MICE v3.3-Vulnerabilities_base.csv",
            basedisp = "NWACS MICE v3.3-Dispersal_base.csv",
            fleetdyn = "NWACS MICE v3.3-Fleet dynamics_base.csv")

##shared reference files (recorded, not copied)----
#NWACS: spatial obs maps and region areas are not wired yet (see settings below).
refs <- c(console = file.console)

##spatial obs----
#NWACS: WFS used GFISHER sdmTMB maps (fn.gfisher_sdmTMB_codes / fn.load_gfisher_sdmTMB).
#NWACS uses NEFSC SDM rasters, for which no loader exists in R4EwE yet. Spatial is
#OFF by default so the time-series calibration runs first. To turn it on, write a
#loader that returns the same data frame fn.load_gfisher_sdmTMB does and wire it in
#the PROCESSING section (grep "SPATIAL - NWACS TODO"). See docs/NWACS_adapting_notes.md.
spatial.maps <- NULL

##settings----
#NWACS obs types present: 0 (relative biomass index), 1 (absolute biomass),
#3 (relative effort forcing, not scored), 6 (absolute catch), 61 (relative catch).
#There is no type 104 (F) and no 12/13/19, so relative.types has nothing extra to
#force relative, and the stanza F logic below is inactive (kept for when F series
#are added). IBM movement is OFF in the cmd base, so run-to-run noise should be ~0.
settings <- list(styear           = 1985,
                 enyear           = 2023,                 #NWACS: 1985-2023 (39 yrs)
                 obj.fxn          = 3,                    #fn.ecospace_objfxn
                 fit.abs.catch    = TRUE,                 #type 6 catch + type 1 biomass absolute
                 relative.types   = numeric(0),           #NWACS: none extra (see note above)
                 fit.spatial      = FALSE,                #NWACS: NEFSC loader not wired yet
                 spatial.weight   = 15,                   #used only when fit.spatial = TRUE
                 spatial.styear   = 1993,
                 spatial.endyear  = 2023,
                 spatial.maps     = spatial.maps,
                 spatial.cv.weight = TRUE,
                 expected_regions = 0,                    #VERIFY: add region ids if NWACS uses sub-regions
                 stanza.groups    = c(1,2,3, 4,5, 7,8, 9,10, 11,12),  #VERIFY: multi-stanza group numbers
                 lead.stanza      = c(2, 5, 8, 10, 12))               #VERIFY: leading (plus-group) stanza of each


#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
#PROCESSING---------------------------------------------------------------------
##phase and run paths----
ph <- fn.calib_phase(phase, inputs, refs, settings, root.scratch, root.archive, root.results)
paths.sens <- fn.calib_paths(ph, label.sens)

##globals read by R4EwE / the cluster workers----
file.console     <- ph$refs$console
styear           <- ph$settings$styear
enyear           <- ph$settings$enyear
nyrs             <- enyear - styear + 1
model_styear     <- styear
spatial.weight   <- ph$settings$spatial.weight
expected_regions <- ph$settings$expected_regions

##read and prepare inputs----
cmd_base <- as.character(read.delim(ph$files$cmdbase, header=F, blank.lines.skip = T)[,1])

#machine paths in the cmd base come from config_paths.R. The output dir is
#rewritten per run by R4EwE; root.scratch is just a default.
#NWACS: TIME_SERIES_FILE is the type-3 EFFORT FORCING file in data/ (file.effort.ts),
#NOT the full reference file (that is obsts, read below for fitting). The cmd base must
#have a <TIME_SERIES_FILE> line (any placeholder value); it is rewritten here per machine.
cmd.paths <- c(EWE_MODEL_FILE      = file.model,
               SPATIAL_CONFIG_FILE = file.stconfig,
               TIME_SERIES_FILE    = file.effort.ts,
               ECOSPACE_OUTPUT_DIR = root.scratch)
for(tag in names(cmd.paths)){
  i <- startsWith(cmd_base, paste0("<", tag, ">"))
  if(sum(i) != 1) stop("cmd base must have exactly one <", tag, "> line")
  cmd_base[i] <- paste0("<", tag, ">, ", normalizePath(cmd.paths[[tag]], winslash="\\", mustWork=FALSE), ", System.String")
}
missing <- cmd.paths[c("EWE_MODEL_FILE","SPATIAL_CONFIG_FILE","TIME_SERIES_FILE")]
missing <- missing[!file.exists(missing)]
if(length(missing)) stop("not found (set in config_paths.R): ", paste(names(missing), missing, sep=" = ", collapse="; "))

#run length: fn.make_cmd_files overwrites N_ECOSPACE_YEARS with nyrs for the
#sensitivity runs, but the GA runs off cmd_base as written, so they must agree
cmd.nyrs <- as.integer(trimws(strsplit(grep("^<N_ECOSPACE_YEARS>", cmd_base, value=TRUE), ",")[[1]][2]))
if(!identical(cmd.nyrs, as.integer(nyrs)))
  stop("Run length mismatch: ", styear, "-", enyear, " is ", nyrs, " years but ",
       basename(ph$files$cmdbase), " has N_ECOSPACE_YEARS = ", cmd.nyrs)

vuls.base <- read.csv(ph$files$basevul, row.names=1)

#Standardize FG names (prey column of the vul matrix = all model groups)
group.names <- gsub(" ","_",vuls.base[,1])
df.names <- data.frame(group.names = group.names, num = 1:length(group.names))
write.csv(df.names, paste0(dir.main,"/FG_names_standardized.csv"), row.names = FALSE)

#Rename columns of vul matrix (predator columns = the consumer groups)
n_consumers <- ncol(vuls.base)-1
names(vuls.base)[1:n_consumers+1] <- group.names[1:n_consumers]
names(vuls.base)[1] <- "prey"
vuls.base[1] <- gsub(" ","_",vuls.base[,1])
vuls.base$prey <- as.factor(vuls.base$prey)

#dispersal rates
disp.base <- read.csv(ph$files$basedisp, row.names=1)
disp.base <- disp.base[,1:5]
names(disp.base) <- c('group','disp','ibm_hab_mult','rel_vul_mult','fitness_mult')

#fleet dynamics
fleetdyn.base <- read.csv(ph$files$fleetdyn)
names(fleetdyn.base) <- c('fleet.idx','fleet','effective.power','effort.mult')

#NWACS: fleet.names come from the fleet-dynamics file (no Catch.csv). Strip the
#"F." prefix so they match the fleet labels in the obs timeseries / output.
fleet.names <- trimws(sub("^F\\.", "", as.character(fleetdyn.base$fleet)))

#environmental response pars
#NWACS "Functional responses pars.csv" schema: resp.idx, resp.name, shape(TEXT),
#par1..par4. The framework expects: fxn_num, Function.name, shape(numeric EwE code),
#Param.1..Param.6, used. Map it here. VERIFY the shape->code map (all NWACS rows are
#"trapezoid" = 9) and the `used` flags before fitting env responses.
envpars.raw <- read.csv(ph$files$envpars)
if(all(c("resp.idx","resp.name","shape") %in% names(envpars.raw))){
  shape.code <- c(notset=0, linear=1, sigmoid_legacy=2, hyperbolic=3, exponential=4,
                  betapdf=5, normal=6, rightshoulder=7, leftshoulder=8, trapezoid=9,
                  sigmoid=10, logistic4params=11)
  key <- gsub("[^a-z0-9]", "", tolower(envpars.raw$shape))
  if(anyNA(shape.code[key]))
    stop("Unmapped response shape(s) in ", basename(ph$files$envpars), ": ",
         paste(unique(envpars.raw$shape[is.na(shape.code[key])]), collapse=", "))
  envpars.base <- data.frame(fxn_num       = envpars.raw$resp.idx,
                             Function.name = envpars.raw$resp.name,
                             shape         = unname(shape.code[key]),
                             Param.1 = envpars.raw$par1, Param.2 = envpars.raw$par2,
                             Param.3 = envpars.raw$par3, Param.4 = envpars.raw$par4,
                             Param.5 = NA, Param.6 = NA,
                             used    = TRUE,                #VERIFY: drop placeholder rows (e.g. resp 53) by setting FALSE
                             stringsAsFactors = FALSE)
} else {
  #already in the framework schema (fxn_num, Function.name, Function.type, Param.*, used)
  envpars.base <- envpars.raw
  envpars.base <- envpars.base[which(envpars.base$used),]
  names(envpars.base)[which(names(envpars.base)=='Function.type')] <- 'shape'
}
envpars.base <- envpars.base[which(envpars.base$used),]
envpars.base$shape.idx <- as.integer(envpars.base$shape)
if(anyNA(envpars.base$shape.idx))
  stop("Non-numeric Function type in ", basename(ph$files$envpars))

##load reference data-----
#read observed timeseries csv file input to Ecosim
obs.ts <- fn.read_ecosim_timeseries(ph$files$obsts)

#types fit on the relative scale regardless of fit.abs.catch (NWACS: none extra)
if(length(ph$settings$relative.types)){
  sel.rel <- which(obs.ts$ts.head$Type %in% ph$settings$relative.types)
  obs.ts$ts.head$Absolute[sel.rel] <- FALSE
  cat("relative.types", paste(ph$settings$relative.types, collapse="/"), ":", length(sel.rel), "series set relative\n")
}

#fishing mortality (type 104): relative for the non-leading stanzas.
#NWACS currently has no type-104 F series, so this is a no-op; kept so the behaviour
#is ready if F series are added. Validation still checks the group numbers.
stanza.groups <- ph$settings$stanza.groups
lead.stanza   <- ph$settings$lead.stanza
if(!all(c(stanza.groups, lead.stanza) %in% seq_along(group.names)))
  stop("stanza.groups / lead.stanza hold group numbers outside 1..", length(group.names))
if(!all(lead.stanza %in% stanza.groups))
  stop("lead.stanza must be a subset of stanza.groups: ",
       paste(setdiff(lead.stanza, stanza.groups), collapse=", "))
cat("multi-stanza groups:", paste0(stanza.groups, "=", group.names[stanza.groups], collapse=", "),
    "\nleading stanzas:    ", paste0(lead.stanza, "=", group.names[lead.stanza], collapse=", "), "\n")
sel.relF <- which(obs.ts$ts.head$Type == 104 &
                  obs.ts$ts.head$Poolcode %in% setdiff(stanza.groups, lead.stanza))
if(length(sel.relF)) obs.ts$ts.head$Absolute[sel.relF] <- FALSE
cat("type 104 (F) series:", sum(obs.ts$ts.head$Type == 104), "\n")

#reweight timeseries data here (edit the weight row in the obs file, or adjust here)

#spatial data ------------------------------------------------------------------
# SPATIAL - NWACS TODO: build spatial.obs for the NEFSC SDM rasters. It must be the
# same data frame fn.load_gfisher_sdmTMB returns (one row per map, with the columns
# fn.ecospace_objfxn / fn.spatial_LL read). Until then fit.spatial stays FALSE and
# spatial.obs is NULL, which switches the spatial LL off everywhere.
spatial.obs <- NULL
if(isTRUE(ph$settings$fit.spatial)){
  stop("fit.spatial = TRUE but the NEFSC spatial loader is not wired yet; see 01_setup.R 'SPATIAL - NWACS TODO' and docs/NWACS_adapting_notes.md")
  # spatial.obs <- fn.load_nefsc_sdmTMB(sdm_dir = ph$refs$obsmaps, maps = spatial.maps,
  #                                     styear = ph$settings$spatial.styear,
  #                                     endyear = ph$settings$spatial.endyear,
  #                                     cv.weight = ph$settings$spatial.cv.weight)
}

#region areas (km^2) for area-weighting multi-region series.
#NWACS: whole-grid only (expected_regions = 0), so no region-areas file is needed.
#If you add sub-regions, set refs['region.areas'] and read it here.
region.areas <- NULL

cat("\nSetup OK:", length(group.names), "groups,", nyrs, "years (", styear, "-", enyear, "),",
    nrow(obs.ts$ts.head), "obs series, fit.spatial =", ph$settings$fit.spatial, "\n")
