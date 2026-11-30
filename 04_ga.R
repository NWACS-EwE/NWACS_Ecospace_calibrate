#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
# Ecospace GA calibration. Walkthrough: docs/walkthrough.md section 4.
# Adapted for NWACS MICE: NO RED TIDE (parameter group, bounds and keep-list
# removed). Items to confirm are marked VERIFY. See docs/NWACS_adapting_notes.md.
#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
rm(list = ls()); try({graphics.off(); rm(.SavedPlots); windows(record=T)}, silent=TRUE); gc()
getwd()
# Suppress Windows Error Reporting dialogs so a crashed EwE.exe child returns
# control to the worker instead of a modal dialog that blocks system2(). Per-user
# registry setting; undo with:
#   shell('reg delete "HKCU\\Software\\Microsoft\\Windows\\Windows Error Reporting" /v DontShowUI /f')
shell('reg add "HKCU\\Software\\Microsoft\\Windows\\Windows Error Reporting" /v DontShowUI /t REG_DWORD /d 1 /f', intern=TRUE)

# --- Setup----
source("01_setup.R")

#USER INPUT---------------------------------------------------------------------
##run label and size----
#Quick exploratory GAs get their own labels (gaq01, gaq02, ...) with a small
#ga.popSize and ~6-10 gens. Full run: ga01.
ga.label   <- "gaq01"
ga.popSize <- NULL     #NULL = 5 x number of parameter groups (full run)
ga.resume  <- NULL     #NULL = fresh. To continue a run that died: the last completed gen; same label.
ga.n_gen   <- 10       #hard cap (small for a laptop test; 30 for a full run)
#stopping rule (fn.GA): tol = stop.rtol x |best LL|. From stop.min_gen on, stop when the best LL
#improves < tol over stop.patience gens. NWACS: IBM is OFF so runs are deterministic (noise ~0);
#there is no noise floor to set these from, so both thresholds are kept very small (rtol just a
#tight convergence guard). The noise measurement step (02) is skipped.
ga.stop    <- list(rtol = 5e-4, patience = 3, min_gen = 5)
ga.note    <- "NWACS MICE phase1 exploratory GA"
plot.initpop <- TRUE   #plot the initial population against its bounds before launching
min.dLL.rel  <- 1e-4   #drop sensitivity parameters with |dLL| < min.dLL.rel x sensitivity base LL.
                       #IBM off -> no noise floor; keep any parameter with a real effect (top-N still caps count).
paths.ga <- fn.calib_paths(ph, ga.label)

##parameters to search----
#NWACS: no red tide, so fit.redtide is removed. Keep fit.env FALSE until the
#response-file schema is confirmed and do.envpref is turned on in 03_sensitivity.R.
fit.vuls   <- TRUE
fit.disp   <- TRUE
fit.fltdyn <- TRUE
fit.env    <- FALSE    #turn on together with do.envpref in 03_sensitivity.R
fit.med    <- FALSE

##parameter bounds (fn.makeparvec)----
#vul: per-pair vuls, log-uniform initial population over [vul.min, vul.mult x base].
#env shape (slope/width) multipliers: see the WFS walkthrough for the known limitation.
bounds <- list(vul.min = 1.01, vul.mult = 200,
               env.min = 0.5,  env.max = 2,
               env.loc.sd = 1,
               fltdyn.min = 0.1, fltdyn.max = 5)

#---- Check base run ----
#dir.gui (GUI base run output) is set in config_paths.R
dir.base = file.path(paths.sens$dir.run, "run000000")   #sensitivity base run

fn.ecospace_plot_fits(dir.out     = c(dir.gui, dir.base),
                      obs.ts      = obs.ts,
                      vars        = c("biomass", "catch", "landings", "discards", "F"),
                      timestep    = "annual",
                      regions     = 0,
                      overlay     = "run",
                      run.colors  = c('black','cyan'),
                      scale2run   = 1,
                      groups      = "all",
                      group.names = group.names,
                      fleet.names = fleet.names,
                      plot2pdf    = FALSE,
                      scale.abs   = FALSE,
                      dir.plts    = file.path(paths.sens$dir.results, "plots"))

fit.base <- fn.ecospace_objfxn(dir.pred=dir.base,  obs.ts=obs.ts, group.names=group.names,
                           fleet.names=fleet.names, fit.abs.catch=ph$settings$fit.abs.catch,
                           spatial.weight=ph$settings$spatial.weight, return='vector')
fit.gui  <- fn.ecospace_objfxn(dir.pred=dir.gui,   obs.ts=obs.ts, group.names=group.names,
                           fleet.names=fleet.names, fit.abs.catch=ph$settings$fit.abs.catch,
                           spatial.weight=ph$settings$spatial.weight, return='vector')
cbind(fit.gui, fit.base)

#---- Prepare parameters ----
#number of parameters to estimate = number of data sources actually scored.
#NWACS obs types scored: 0 (rel biomass index), 1 (abs biomass), 6 (abs catch),
#61 (rel catch). (Type 3 effort forcing is unscored. No type 104 F / 12 / 13 / 19.)
n_parsens <- sum(obs.ts$ts.head$Type %in% c(0,1,6,61) & obs.ts$ts.head$Weight > 0)
n_parsens <- n_parsens + if(is.null(spatial.obs)) 0 else nrow(spatial.obs)

file.parsens <- file.path(paths.sens$dir.results, "LL.rds")
runlist.LL = readRDS(file.parsens)
#NWACS: only the env relabel (no red tide)
runlist.LL$tag.type <- ifelse(runlist.LL$tag.type=='env response off', 'environmental response', runlist.LL$tag.type)
runlist.LL$delta.LL = abs(runlist.LL$LL.total - runlist.LL$LL.total[runlist.LL$run.num==0])
min.dLL <- min.dLL.rel * abs(runlist.LL$LL.total[runlist.LL$run.num==0])
cat(sprintf("min.dLL = %.4f x sensitivity base LL %.1f = %.1f LL\n",
            min.dLL.rel, runlist.LL$LL.total[runlist.LL$run.num==0], min.dLL))

runlist.sub = data.frame()
if(fit.vuls)   runlist.sub = rbind(runlist.sub, runlist.LL[which(runlist.LL$tag.type=='predprey'),])
if(fit.env)    runlist.sub = rbind(runlist.sub, runlist.LL[which(runlist.LL$tag.type=='environmental response'),])
if(fit.disp)   runlist.sub = rbind(runlist.sub, runlist.LL[which(runlist.LL$tag.type=='dispersal'),])
if(fit.med)    runlist.sub = rbind(runlist.sub, runlist.LL[which(runlist.LL$tag.type=='mediation'),])
if(fit.fltdyn) runlist.sub = rbind(runlist.sub, runlist.LL[which(runlist.LL$tag.type%in%c('effective power','effort multiplier')),])
runlist.sub = runlist.sub[order(-runlist.sub$delta.LL),]
runlist.sub$dup = duplicated(runlist.sub[,c('prey','pred','tag.type','fleet.idx','fxn_num')])
if(length(which(runlist.sub$dup))>0) runlist.sub = runlist.sub[-which(runlist.sub$dup),]
runlist.top = runlist.sub[runlist.sub$delta.LL >= min.dLL,]
parsens.topN = runlist.top[seq_len(min(n_parsens,nrow(runlist.top))),
                           c('run.num','tag.type','prey','pred','fleet.idx','fxn_num','Function.name','shape','base.val','Param.1','Param.2','Param.3','Param.4','LL.total','delta.LL')]
parsens.topN = unique(parsens.topN)
parsens.topN = parsens.topN[order(-parsens.topN$delta.LL),]

#make the parameter vector
if(fit.vuls)   {predprey_pars <- parsens.topN[parsens.topN$tag.type=='predprey',c('pred','prey','base.val')]} else {predprey_pars<-NULL}
if(fit.disp)   {disp_pars     <- parsens.topN[parsens.topN$tag.type=='dispersal',c('pred','base.val')]} else {disp_pars<-NULL}
if(fit.fltdyn) {fltdyn_pars   <- parsens.topN[parsens.topN$tag.type%in%c('effective power','effort multiplier'),c('fleet.idx','tag.type','base.val')]} else {fltdyn_pars<-NULL}
if(fit.env) {
  env_fxn  <- unique(parsens.topN$fxn_num[parsens.topN$tag.type=='environmental response'])
  env_pars <- envpars.base[envpars.base$fxn_num %in% env_fxn,
                           c('fxn_num','Function.name','shape','Param.1','Param.2','Param.3','Param.4','Param.5','Param.6')]
} else env_pars <- NULL

fn.makeparvec(do.vuls=fit.vuls, vul_pars=predprey_pars, vul.min=bounds$vul.min, vul.mult=bounds$vul.mult, vul.cv=0.5, vul.bounds.mode='relative',
              do.env=fit.env, env_pars=env_pars, env.min=bounds$env.min, env.max=bounds$env.max, env.cv=0.2, env.loc.sd=bounds$env.loc.sd,
              do.disp=fit.disp, disp_pars=disp_pars, disp.cv=0.2,
              do.med=fit.med, med_pars=NULL, med.xbase.cv = .1,
              do.fltdyn=fit.fltdyn, fltdyn_pars=fltdyn_pars, fltdyn.min=bounds$fltdyn.min, fltdyn.max=bounds$fltdyn.max, fltdyn.cv=0.3)
cat("estimating", length(est_par_vec), "parameters in", length(unique(par.groups)), "groups (n_parsens =", n_parsens, ")\n")
names(L.bounds) <- names(U.bounds) <- names(est_par_vec)

#modify individual parameter bounds here, by name, AFTER checking the printed table.
#A misspelled name silently ADDS an element, so always inspect the cbind() below.
#Example (NWACS group numbers; delete/replace with your own behaviour-preserving bounds):
#  L.bounds['vul_4_1'] <- 5     #floor menhaden-juv's vuln on a key prey to keep it variable
cbind(1:length(est_par_vec), L.bounds, est_par_vec, U.bounds)


# create output directory------------------------------------------------------
timestamp <- paths.ga$label
dir.results.ga <- paths.ga$dir.results
run_dir <<- paths.ga$dir.scratch
paths.ga <- fn.calib_start(paths.ga, timestamp = timestamp, note = ga.note,
               sens_label = paths.sens$label, n_pars = length(est_par_vec),
               bounds = paste(names(bounds), unlist(bounds), sep = "=", collapse = " "))
message(sprintf("Output will be saved in: %s\n", run_dir))
write.csv(data.frame(L.bounds, est_par_vec, U.bounds, par_cv_vec, par.groups),
          file.path(paths.ga$dir.results, paste0("parvec_", paths.ga$label, ".csv")), row.names=T)

#--- cluster setup ----
workers <- 4     #laptop test value; bump to ~24 on the Titan
if (exists("cl")) { try(stopCluster(cl), silent = TRUE); rm(cl) }
gc(); closeAllConnections()
cl <- parallel::makePSOCKcluster(workers, outfile = "cluster_workers.log")
doSNOW::registerDoSNOW(cl)

popSize <- if(is.null(ga.popSize)) 5 * length(unique(par.groups)) else ga.popSize
myconfig <- list(popSize       = popSize,
                 n_gen         = ga.n_gen,
                 resume.gen    = ga.resume,
                 stop.rtol     = ga.stop$rtol,
                 stop.patience = ga.stop$patience,
                 stop.min_gen  = ga.stop$min_gen,
                 workers       = workers,
                 pmutation     = 0.03,
                 elitism       = ceiling(0.05 * popSize),
                 selection.method = 'tournament',
                 tournament.k  = 3,
                 do.penalty    = FALSE,
                 pen.wt.mult   = 0.001,
                 gapop.pardist = 'normal',
                 gapop.vuldist = 'log-uniform',
                 gapop.fltdist = 'normal',
                 mutate.margin = 0.2,
                 dir.ga_results = dir.results.ga,
                 obj.fxn       = ph$settings$obj.fxn,
                 fit.abs.catch = ph$settings$fit.abs.catch,
                 preserve.final.output = TRUE,
                 fit.spatial    = ph$settings$fit.spatial,
                 spatial.weight = ph$settings$spatial.weight)

#preview the initial population against the bounds (no Ecospace runs)
if(plot.initpop){
  tmp.init.pop <- fn.GApop(run_config = myconfig,
                           pardist = myconfig$gapop.pardist,
                           vuldist = myconfig$gapop.vuldist,
                           fltdist = myconfig$gapop.fltdist)
  fn.plot_ga_pop_responses(tmp.init.pop, est_par_vec, par.groups, par.labels,
                           env_pars = env_pars,
                           file = file.path(dir.results.ga, paste0("preview_init_pop_", timestamp, ".pdf")))
}

#run the GA---------------------------------------------------------------------
# expected_regions comes from 01_setup.R and is a REQUIRED worker export (the
# truncated-output guard). fn.cluster_export sends it along with everything else.
fn.cluster_export(cl)
fn.GA(myconfig)

final.runs <- read.csv(file.path(dir.results.ga, paste0("final_ga_runs_", timestamp, ".csv")), stringsAsFactors = FALSE)
fn.calib_finish(paths.ga, best_LL = round(min(final.runs$fitness), 2))

#plot fits: base vs best. Run BEFORE archive_ga -- it reads the results.
base.LL <- read.csv(file.path(dir.results.ga, paste0("ga_results_", timestamp, ".csv")), skip = 6)
base.LL <- base.LL$min_LL[base.LL$gen == -1]
plt.dirs <- c(file.path(paths.ga$dir.run, "run_base"),
              dirname(final.runs$cmd_file[which.min(final.runs$fitness)]))
plt.labs <- c(sprintf("base (LL %.1f)", base.LL),
              sprintf("%s best (LL %.1f)", timestamp, min(final.runs$fitness)))
fn.ecospace_plot_fits(dir.out = plt.dirs, obs.ts = obs.ts, vars = c("biomass","catch","landings","discards","F"),
                      timestep = "annual", regions = 0, overlay = "run", scale2run = 2, groups = "all",
                      group.names = group.names, fleet.names = fleet.names, plot2pdf = TRUE, scale.abs = FALSE,
                      dir.plts = dir.results.ga, run.label = paste0(timestamp, "_base_vs_best"),
                      sim.labels = plt.labs, run.colors = c("black","cyan3"))
fn.ecospace_plot_series_fits(dir.out = plt.dirs, obs.ts = obs.ts, timestep = "annual", regions = NULL, types = NULL,
                             groups = "all", series = NULL, scale.abs = FALSE, group.names = group.names, scale2run = 2,
                             fleet.names = fleet.names, output = "pdf", plt.dims = c(3,3), dir.plts = dir.results.ga,
                             run.label = paste0(timestamp, "_base_vs_best"), sim.labels = plt.labs,
                             run.colors = c("black","cyan3"))

#archive the slim results into ga_results/<phase>/<label>/<phase>_<label>/
archive_ga(phase = as.numeric(gsub("\\D","",paths.ga$phase[1])), timestamp = timestamp, dir.results.ga = dir.results.ga,
           code_files = file.path(dir.main, c("01_setup.R", "04_ga.R", "03_sensitivity.R")))

#POST-RUN (by hand)-------------------------------------------------------------
#Wrapped in if(FALSE) so sourcing never moves output. Frees scratch by moving the
#run folders to root.archive (skip if archive == scratch on the laptop).
if(FALSE){
  src <- paths.ga$dir.scratch
  dst <- paths.ga$dir.archive
  if(!identical(normalizePath(src, mustWork=FALSE), normalizePath(dst, mustWork=FALSE))){
    dir.create(dst, recursive = TRUE, showWarnings = FALSE)
    log <- file.path(tempdir(), "robocopy_ga.log")
    system(sprintf('robocopy "%s" "%s" /E /MOVE /MT:16 /R:2 /W:5 /NFL /NDL /NP /TEE /LOG:"%s"', src, dst, log))
  }
}
