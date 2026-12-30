$! VUPS+ fixed-work VAX DCL benchmark. Run with @VUPS_PLUS on an idle system.
$! CPUTIM counts hundredths of a CPU second. Use the VAX calibration
$! of 525 ticks per 205 iterations at 1 VUP, without rounding to 0.2.
$ saved_verify = f$verify(0)
$ loop_maximum = 1500
$ samples = 3
$ total = 0
$ sample = 0
$ numerator = 525 * 100 * loop_maximum
$ write sys$output "DCL benchmark, ",loop_maximum," iterations per sample"
$ measure:
$ sample = sample + 1
$ start = f$getjpi("","CPUTIM")
$ loop_index = 0
$ count:
$ loop_index = loop_index + 1
$ if loop_index .ne. loop_maximum then goto count
$ ticks = f$getjpi("","CPUTIM") - start
$ if ticks .le. 0 then goto timing_error
$ total = total + ticks
$ label = "Sample " + f$string(sample)
$ work = numerator
$ gosub report
$ if sample .lt. samples then goto measure
$ ticks = total
$ work = numerator * samples
$ label = "Combined"
$ gosub report
$ restore = f$verify(saved_verify)
$ exit
$ report:
$ divisor = 205 * ticks
$ score = (work + divisor / 2) / divisor
$ time_text = f$fao("!UL.!2ZL",ticks / 100,ticks - 100 * (ticks / 100))
$ rate_text = f$fao("!UL.!2ZL",score / 100,score - 100 * (score / 100))
$ write sys$output label,"  ",time_text," CPU seconds  ",rate_text," VUPS"
$ return
$ timing_error:
$ write sys$output "Insufficient CPU time to measure the loop"
$ restore = f$verify(saved_verify)
$ exit 2
