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
