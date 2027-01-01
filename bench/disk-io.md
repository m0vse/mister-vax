# OpenVMS VAX disk benchmark

[DISK_IO.C](DISK_IO.C) runs synchronous requests, one at a time.
It was compiled with Compaq C 6.4 on OpenVMS VAX 7.3. Use an account
with logical read access to DKA100 and a writable default directory
on that disk. Allow at least 4,104 free blocks for each run.

```text
$ CC/OPTIMIZE DISK_IO.C
$ LINK DISK_IO
$ RUN DISK_IO
```

The device tests use read-only QIO on DKA100. Sequential passes
read 2 MiB starting at LBN 4096. Random reads sample the first 64 MiB.
The RMS tests create a new 2 MiB scratch file in the current directory.
All writes target that file. After each write pass the program flushes,
closes and reopens the file and verifies every byte. It leaves the file
for independent verification. Delete only the exact DIO_*.TMP version
printed for your run when done. The program prints the name at startup
without the version number. Check the version with DIRECTORY.

## GPX 23 on MiSTer

OpenVMS 7.3 with DECwindows running, 32 MiB, DKA100 on a network
share. Median of three runs. Rates are decimal kB/s. The 16 KiB
disk read figure uses the second pass. Times include guest software
overhead. Writes include data generation and RMS flush, with allocation,
close and verification outside the timed interval.

| Operation | Request | kB/s | ms/request |
| --- | ---: | ---: | ---: |
| Disk sequential read | 16 KiB | 1049 | 15.63 |
| Disk sequential read | 4 KiB | 813 | 5.04 |
| Disk random read | 512 B | 141 | 3.63 |
| File initial write | 16 KiB | 273 | 60.08 |
| File overwrite | 16 KiB | 265 | 61.88 |
| File read after verification | 16 KiB | 2655 | 6.17 |
| File random read | 512 B | 354 | 1.45 |
| File random write | 512 B | 139 | 3.67 |

RMS reads can hit VMS caches. Host caches also affect device reads.
The random file test spans only 2 MiB. The final scratch data also
matched an independent check in the disk image. This checks visibility
of the writes, without testing resilience to sudden power loss.

DEC lists the [RZ22 and RZ23 as internal drives](https://bitsavers.org/pdf/dec/vax/vms/5.1/AA-MK77A-TE_VMS_5.1-B_Installation_and_Operations_VAXstation_3100_198902.pdf#page=28).
The [VMS I/O reference](https://bitsavers.org/pdf/dec/vax/vms/5.4/AA-LA84B-TE_VMS_5.4_IO_Users_Reference_Manual_Part_1_199006.pdf#page=85)
gives 1.25 MB/s for both. The [RZ23 specifications](https://www.manualslib.com/manual/1427108/Dec-Vaxstation-3100.html?page=178)
list average seek below 25 ms and average rotational latency of 8.4 ms.
These figures describe drive performance. A comparison of complete VMS
systems requires the same program and workload on physical hardware.

MiSTer opened the image with O_SYNC. Its sector interface requested
one 512-byte block per operation. On the same share a separate 1 MiB
host file with synchronous writes measured 766 kB/s at 512 bytes,
4,886 kB/s at 4 KiB and 13,080 kB/s at 16 KiB (three-run medians).
This isolates request size on the host. The FPGA, VMS and emulated
controller contribute additional costs. Any batching experiment should
preserve completion ordering and verify the data after a fresh boot.

## MiSTer to NAS during Office Server 6.1 installation

GPX 23, same SMB share and directory as DKA100. Three-run medians
in decimal MB/s using a separate temporary file. Each pass truncated
the file, wrote random data sequentially, included a final fsync, then
closed and reopened with O_DIRECT for sequential reads. All data
compared equal. CIFS counters confirmed network reads. The bulk pass
used buffered writes. Smaller passes also used O_SYNC on every write.

| Request | File size | Read MB/s | Write MB/s | Median write ms | p95 write ms |
| --- | --- | ---: | ---: | ---: | ---: |
| 128 KiB | 16 MiB | 25.84 | 32.31 | 3.94 | 4.86 |
| 16 KiB | 2 MiB | 11.47 | 12.71 | 1.24 | 1.44 |
| 4 KiB | 1 MiB | 4.21 | 4.64 | 0.83 | 1.09 |
| 512 B | 512 KiB | 0.74 | 0.74 | 0.65 | 0.82 |

During a separate 60 s sample of VMSINSTAL MOVEFILES, MiSTer Main
issued 403 writes totalling 206,336 bytes and 731 reads totalling
4,209,324 bytes. CIFS recorded 403 writes and 645 reads. The Main
thread used 59.49 CPU seconds. It polls continuously, so CPU time
alone cannot locate the bottleneck. At the measured median write
latency, the writes would account for about 0.26 s. This estimate
excludes outliers and does not measure guest CPU or FPGA wait time.
Bulk NAS bandwidth looks adequate for this phase.

The GPX 23 wrapper sets sd_blk_cnt to zero (one sector). Main reads
ahead but writes the requested length. A 16 KiB guest write split
into 32 synchronous writes would take about 21 ms at 0.65 ms each,
versus the measured 62 ms end to end. To separate host latency from
guest and controller costs, measure request-to-ack time and the gaps
between requests for the same SCSI command. Compare with a guest
file rename workload to isolate directory operations.

## DKA100 grouped I/O on MiSTer

OpenVMS VAX 7.3, 32 MiB, same SMB system image, SPX scanout active,
DECwindows server and login processes waiting. SPX109 requested one
512-byte sector per host handshake. SPX110 requested up to eight
sectors within each SCSI command. A 32-sector write now needs four
handshakes. Each group completes before advancing to the next.
MiSTer Main can release the handshake before its file write returns.

| Median | SPX109 | SPX110 |
| --- | ---: | ---: |
| Device read 16 KiB, second pass | 896 kB/s | 892 kB/s |
| Device read 4 KiB | 666 kB/s | 672 kB/s |
| File overwrite 16 KiB | 226 kB/s | 345 kB/s |
| File random write 512 B | 4.73 ms | 4.77 ms |
| VUPS+ combined | 2.56 | 2.54 |

Disk medians use three complete transcripts per build. One additional
SPX110 run passed but the captured output omitted its overwrite line,
so it is excluded. All seven runs verified 2 MiB after every write pass.
Independent host reads of the disk image matched the expected pattern
in all seven files. The increase in sequential write throughput was 53%.
These tests do not measure VMS page fault latency. DKA100 reported zero
errors throughout. PKA0 and PKB0 had errors during device discovery,
with no increase during the SPX110 benchmark.
