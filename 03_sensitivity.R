#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
# One-at-a-time parameter sensitivity. Walkthrough: docs/walkthrough.md section 3.
# Adapted for NWACS MICE (no red tide). Items to confirm are marked VERIFY.
#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
rm(list=ls()); graphics.off(); try(rm(.SavedPlots), silent=TRUE); gc(); try(windows(record=T), silent=TRUE)
source("01_setup.R")
print(getwd())

#USER INPUT---------------------------------------------------------------------
##parameter groups to test----
do.predprey  <- TRUE
do.dispersal <- TRUE
do.fleetdyn  <- TRUE
do.envpref   <- FALSE   #NWACS: turn on once the response-file schema / shape codes are confirmed (see 01_setup.R, NWACS_adapting_notes.md)

##vulnerability test values----
vul.min      <- 1.01    #low test value
vul.max.mult <- 1000    #high test value = vul.max.mult x base vul
vul.by       <- "pair"  #"pair": one vul per predator-prey pair; "pred": one per predator

##base replicates----
n.base.reps  <- 5       #extra base runs to measure noise (IBM off -> small); 0 = none

##compute----
workers      <- 4       #parallel console runs; laptop test value. Bump to ~24 on the Titan.


#---- Check base run ----
#Get the model to a good starting point in the GUI, SAVE it, then proceed.
#dir.gui (GUI base run output) is set in config_paths.R
graphics.off(); try(rm(.SavedPlots), silent=TRUE); gc(); try(windows(record=T), silent=TRUE)
fn.ecospace_plot_fits(dir.out     = dir.gui,
                      obs.ts      = obs.ts,
                      vars        = c("biomass", "catch", "landings", "discards", "F"),
                      timestep    = "annual",
                      regions     = 0,            #NWACS: whole grid (NULL auto-detects sub-regions if any)
                      overlay     = "region",
                      groups      = "all",
                      group.names = group.names,
                      fleet.names = fleet.names,
                      plot2pdf    = FALSE,
                      scale.abs   = FALSE,
                      dir.plts    = dir.gui)

fit.gui <- fn.ecospace_objfxn(dir.pred=dir.gui,
                   obs.ts=obs.ts,
                   group.names=group.names,
                   fleet.names=fleet.names,
                   fit.abs.catch=ph$settings$fit.abs.catch,
                   spatial.weight = ph$settings$spatial.weight,
                   return='vector')
fit.gui


#PREPARE RUN LIST---------------------------------------------------------------
#groups switched off stay NULL and drop out of rbind.fill
predprey.vuls <- dispersal <- fleetdyn <- envpars <- NULL

##predator prey vuls-----
if(do.predprey){
  predprey.vuls = fn.longvuls(vuls=vuls.base, by=vul.by)
  tags = fn.vul_testval_tags(predprey=predprey.vuls, maxvul=vul.max.mult, minvul=vul.min, is.maxvul.mult=TRUE, pct.change = 0.5, test.type = 'absolute')
  predprey.vuls <- predprey.vuls[rep(1:nrow(predprey.vuls), each = 2), ]
  predprey.vuls$tag <- tags
  predprey.vuls$tag.type <- 'predprey'
  names(predprey.vuls)[3] <- 'base.val'
}
##dispersal rates----
if(do.dispersal){
  tags.disp <- fn.disp_testval_tags(disp.base=disp.base, pct.change=0.5)
  dispersal <- disp.base
  dispersal$group <- 1:nrow(dispersal)
  dispersal <- dispersal[rep(1:nrow(dispersal),each=2),1:2]
  dispersal$tag <- tags.disp
  dispersal$tag.type = 'dispersal'
  names(dispersal)[1] <- 'pred'
  names(dispersal)[2] <- 'base.val'
}
##fleet dynamics----
if(do.fleetdyn){
  tags.fleetdyn <- fn_fleetdyn_testval_tags(fleetdyn.base=fleetdyn.base, pct.change=0.5)
  fleetdyn <- fleetdyn.base
  fleetdyn <- rbind(fleetdyn[rep(1:nrow(fleetdyn),each=2),1:4],fleetdyn[rep(1:nrow(fleetdyn),each=2),1:4])
  fleetdyn$base.val <- c(fleetdyn$effective.power[1:(nrow(fleetdyn)/2)],fleetdyn$effort.mult[((nrow(fleetdyn)/2)+1):nrow(fleetdyn)])
  fleetdyn$tag <- tags.fleetdyn
  fleetdyn$tag.type = c(rep('effective power',nrow(fleetdyn.base)*2),rep('effort multiplier',nrow(fleetdyn.base)*2))
  fleetdyn <- fleetdyn[,c(1,5:7)]
}
##environmental response functions----
if(do.envpref){
  envpars <- fn.envresp_offval_tags(envpars.base)
  envpars$tag.type <- 'env response off'
}

##final runlist-----
runlist <- plyr::rbind.fill(predprey.vuls, dispersal, fleetdyn, envpars)
ord.cols <- intersect(c('prey','pred','fleet.idx','fxn_num'), names(runlist))
runlist <- runlist[do.call(order, unname(as.list(runlist[ord.cols]))),]
runlist$run.num = 1:nrow(runlist)

#add base run (run 0)
runlist = rbind(runlist, rep(NA, ncol(runlist)))
runlist$run.num[nrow(runlist)] = 0

#add base replicates (run.num -1, -2, ...)
if(n.base.reps > 0){
  reps <- runlist[rep(nrow(runlist), n.base.reps),]
  reps$run.num  <- -(1:n.base.reps)
  reps$tag.type <- 'base replicate'
  runlist <- rbind(runlist, reps)
}
runlist = runlist[order(runlist$run.num < 0, abs(runlist$run.num)),]
row.names(runlist) <- 1:nrow(runlist)
run.id <- ifelse(runlist$run.num < 0, sprintf("base_rep%02d", -runlist$run.num), formatC(runlist$run.num,width=6,flag=0))
runlist$dir.out  = file.path(paths.sens$dir.scratch, paste0("run",run.id))
runlist$cmd_file = file.path(runlist$dir.out, paste0("EwE cmd file ",run.id,".txt"))

#PREPARE FOLDERS----------------------------------------------------------------
paths.sens <- fn.calib_start(paths.sens, overwrite=TRUE, note = "sensitivity")
unlink(list.dirs(paths.sens$dir.scratch, full.names=T, recursive=F), recursive=T)
lapply(runlist$dir.out, function(x) if(!dir.exists(x)) dir.create(x))

#MAKE COMMAND FILES-------------------------------------------------------------
fn.make_cmd_files(runlist=runlist, nyrs = nyrs)

#RUN ECOSPACE CONSOLE-----------------------------------------------------------
##inspect the first (base) run----
base = fn.runEwE(cmdfile=runlist$cmd_file[1], do.obj=ph$settings$obj.fxn, timeout=1800,
                 stdout_target=file.path(dirname(runlist$cmd_file[1]),"runlog.txt"), fit.abs.catch=ph$settings$fit.abs.catch)
cbind(fit.gui, base)
plt.dirs <- c(dir.gui, runlist$dir.out[1])

graphics.off(); try(rm(.SavedPlots), silent=TRUE); try(windows(record=T), silent=TRUE)
fn.ecospace_plot_fits(dir.out     = plt.dirs,
                      obs.ts      = obs.ts,
                      vars        = c("biomass", "catch", "landings", "discards", "F"),
                      timestep    = "annual",
                      regions     = 0,
                      overlay     = "run",
                      scale2run   = 1,
                      groups      = "all",
                      group.names = group.names,
                      fleet.names = fleet.names,
                      plot2pdf    = FALSE,
                      scale.abs   = FALSE,
                      dir.plts    = runlist$dir.out[1],
                      sim.labels  = c(substr(basename(plt.dirs[1]),1,100),'run000000'),
                      run.colors  = c('black','cyan'))

fit1 <- fn.ecospace_objfxn(dir.pred=runlist$dir.out[1],
                           obs.ts=obs.ts,
                           group.names=group.names,
                           fleet.names=fleet.names,
                           fit.abs.catch=ph$settings$fit.abs.catch,
                           spatial.weight=ph$settings$spatial.weight,
                           return='vector')
cbind(fit.gui, fit1)

##run in parallel-----
runlist.LL <- fn.runEwE.parallel(runlist=runlist,
                                 obj.fxn=ph$settings$obj.fxn,
                                 cl.export=list("runlist","obs.ts"),
                                 fit.abs.catch=ph$settings$fit.abs.catch,
                                 n_cores = workers)

#SAVE OUTPUT--------------------------------------------------------------------
tmp <- read.table(file.path(runlist$dir.out[1],"Ecospace_Annual_Average_Biomass.csv"), sep=",", header=F, fill=T)
scenario <- tmp[which(tmp[,1]=='EcospaceScenario'),2]
saveRDS(runlist.LL, file.path(paths.sens$dir.results,'LL.rds'))
write.xlsx(runlist.LL, file.path(paths.sens$dir.results,'LL.xlsx'), overwrite = T)
write.csv(runlist[,c('run.num','tag.type','dir.out','cmd_file')], file.path(paths.sens$dir.results,'runlist.csv'), row.names=F)

#base replicate noise: run 0 + replicates
base.LL <- runlist.LL[runlist.LL$run.num <= 0, c('run.num','LL.total')]
noise <- data.frame(n = nrow(base.LL), mean = mean(base.LL$LL.total), sd = sd(base.LL$LL.total),
                    min = min(base.LL$LL.total), max = max(base.LL$LL.total))
noise$sd.rel <- noise$sd / abs(noise$mean)
print(base.LL); print(noise)
write.csv(base.LL, file.path(paths.sens$dir.results,'base_replicates.csv'), row.names=F)
write.csv(noise,   file.path(paths.sens$dir.results,'base_noise.csv'), row.names=F)
fn.calib_finish(paths.sens, scenario = scenario,
                base_LL = round(runlist.LL$LL.total[runlist.LL$run.num==0], 2))

#archive: move run dirs off scratch (manual). Set root.archive in config_paths.R.
#On the laptop with everything on C: you can skip this or set root.archive = root.scratch.
if(!identical(normalizePath(paths.sens$dir.scratch, mustWork=FALSE),
              normalizePath(paths.sens$dir.archive, mustWork=FALSE))){
  dir.create(dirname(paths.sens$dir.archive), recursive = TRUE, showWarnings = FALSE)
  shell(sprintf('robocopy "%s" "%s" /MOVE /E /MT:48 /R:1 /W:1', paths.sens$dir.scratch, paths.sens$dir.archive))
}
