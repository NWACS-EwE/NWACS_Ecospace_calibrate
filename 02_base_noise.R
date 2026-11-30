#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
# Base-run noise test + GUI/console check. Walkthrough: docs/walkthrough.md section 2.
# NWACS: IBM movement is OFF in the cmd base, so runs are deterministic (noise ~0) and the
# noise measurement is SKIPPED in this workflow (min.dLL / GA stop tolerance set small in 04).
# This script is kept only as an optional GUI-vs-console check: it confirms the console
# reproduces the saved GUI base LL. Run it once if you want that check; it is not required.
#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
rm(list=ls()); graphics.off(); try(rm(.SavedPlots), silent=TRUE); gc(); try(windows(record=T), silent=TRUE)
source("01_setup.R")
print(getwd())

#USER INPUT---------------------------------------------------------------------
label.noise <- "noise1"
n.reps      <- 5      #base runs, all identical (fewer needed with IBM off)
workers     <- 5
#dir.gui (GUI base run output) is set in config_paths.R

#GUI base LL--------------------------------------------------------------------
fit.gui <- fn.ecospace_objfxn(dir.pred=dir.gui,
                              obs.ts=obs.ts,
                              group.names=group.names,
                              fleet.names=fleet.names,
                              fit.abs.catch=ph$settings$fit.abs.catch,
                              spatial.weight = ph$settings$spatial.weight,
                              return='vector')

#RUN LIST-----------------------------------------------------------------------
paths.noise <- fn.calib_paths(ph, label.noise)
paths.noise <- fn.calib_start(paths.noise, overwrite=TRUE, note = "base replicate noise test")
unlink(list.dirs(paths.noise$dir.scratch, full.names=T, recursive=F), recursive=T)

runlist <- data.frame(run.num = 1:n.reps, tag = NA, tag.type = 'base replicate')
run.id <- sprintf("base_rep%02d", runlist$run.num)
runlist$dir.out  = file.path(paths.noise$dir.scratch, paste0("run", run.id))
runlist$cmd_file = file.path(runlist$dir.out, paste0("EwE cmd file ", run.id, ".txt"))
lapply(runlist$dir.out, function(x) if(!dir.exists(x)) dir.create(x, recursive=TRUE))
fn.make_cmd_files(runlist=runlist, nyrs = nyrs)

#RUN----------------------------------------------------------------------------
#rep 1 solo first, then all reps in parallel (rep 1 reruns, so solo vs parallel compare too)
solo <- fn.runEwE(cmdfile=runlist$cmd_file[1], do.obj=ph$settings$obj.fxn, timeout=1800,
                  stdout_target=file.path(runlist$dir.out[1],"runlog.txt"), fit.abs.catch=ph$settings$fit.abs.catch)
runlist.LL <- fn.runEwE.parallel(runlist=runlist,
                                 obj.fxn=ph$settings$obj.fxn,
                                 cl.export=list("runlist","obs.ts"),
                                 fit.abs.catch=ph$settings$fit.abs.catch,
                                 n_cores = workers)

#SUMMARY------------------------------------------------------------------------
LL <- runlist.LL$LL.total
noise <- data.frame(n = length(LL), mean = mean(LL), sd = sd(LL), min = min(LL), max = max(LL),
                    sd.rel = sd(LL)/abs(mean(LL)),
                    solo = solo[1], gui = fit.gui[1],
                    gui.z = (fit.gui[1] - mean(LL))/sd(LL))   #|z| < 2: GUI within console noise
print(runlist.LL[, c('run.num','LL.total')]); print(noise)
#per-group spread: which groups carry the noise / the GUI-console gap
grp <- runlist.LL[, grep("^LL\\.", names(runlist.LL)), drop=FALSE]
spread <- data.frame(group = names(grp), gui = fit.gui[match(names(grp), names(fit.gui))],
                     mean = colMeans(grp), sd = apply(grp, 2, sd))
spread$gui.minus.mean <- spread$gui - spread$mean
print(spread[order(-abs(spread$gui.minus.mean)), ][1:min(15,nrow(spread)), ], row.names=FALSE)

write.csv(runlist.LL, file.path(paths.noise$dir.results, 'base_replicates.csv'), row.names=F)
write.csv(noise,      file.path(paths.noise$dir.results, 'base_noise.csv'), row.names=F)
write.csv(spread,     file.path(paths.noise$dir.results, 'base_noise_by_group.csv'), row.names=F)
fn.calib_finish(paths.noise, base_LL = round(mean(LL), 2))
