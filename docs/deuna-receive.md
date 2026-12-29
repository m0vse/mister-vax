# DEUNA receive checks

## FTP uploads on VAX/VMS

On VAX/VMS 5.5-2 with UCX V3.3, use a **16 KiB TCP receive quota**
for FTP uploads. This guest setting is independent of the Linux helper.
It affects new TCP sockets across UCX. Check existing quotas first with
the two SHOW commands below. Keep any larger receive quota.

As SYSTEM, set the live quota and save it for subsequent UCX startups.

```text
UCX SET PROTOCOL TCP /QUOTA=RECEIVE:16384
UCX SET CONFIGURATION PROTOCOL TCP /QUOTA=RECEIVE:16384
UCX SHOW PROTOCOL TCP /PARAMETERS
UCX SHOW CONFIGURATION PROTOCOL TCP
```

Both reports should show `16384` under Receive on the Quota row.
The live send quota stayed at 4,096 bytes. **Reconnect FTP** before
retrying. An existing data socket kept its original 4,096-byte quota.
No UCX restart or FPGA reload was needed.

### Evidence from 29 December 2026

With the corrected helper running, an unrestricted upload stalled.
RetroNAS had sent 4,096 bytes, all acknowledged, with 17,744 still
unsent. VMS replied to a TCP probe with a zero receive window.
`UCX SHOW DEVICE_SOCKET` identified the data socket by its port pair.
`UCX SHOW DEVICE_SOCKET BG13 /FULL` showed 4,096 of 4,096 bytes
occupied, zero completed reads and zero reported drops. Substitute the
current data socket name when diagnosing another transfer.

After the live quota increase and reconnect, the unrestricted retry
completed. We verified the saved quota and a subsequent `ULTRIX.TST`
upload occupied 14,518 VMS blocks (about 7.4 MB). Both uploads ran on
VMS. We did not compare file hashes or verify the setting after a reboot.
The cause of the stalled UCX read remains open.

## Linux receive offload

[Version 0.1.1](../release/) includes the [helper correction](https://github.com/m0vse/mister-vax/commit/31b921f).
See the [helper build instructions](../mister/README.md) for the updated source.

A 1,024-byte TCP MSS yields a 1,078-byte Ethernet frame without TCP
options or FCS. It fits the 1,514-byte input limit. Two such segments
combined by Linux GRO yield 2,102 bytes with a single set of headers.
The previous helper read only 2,048 bytes and discarded any read over
1,514. Two combined 512-byte segments fit, but may carry an incomplete
TCP checksum. Larger batches can exceed the limit at either MSS.

## Reproduction on MiSTer

A temporary macvlan in a separate namespace on each of RetroNAS and
MiSTer carried a known 65,536-byte pattern over TCP with timestamps off
and TCP_NODELAY enabled. An AF_PACKET observer on MiSTer saw the following
maximum sizes during one unpaced run. These are kernel buffers, not jumbo
frames on the LAN. Batching varies from run to run.

| MSS in bytes | Largest observed buffer | Buffers over 1,514 bytes |
| ---: | ---: | ---: |
| 512 | 16,374 | 7 |
| 1,024 | 13,110 | 9 |
| 1,460 | 16,374 | 9 |

The ARM test build used the same macvlan path with a memory-backed test
mailbox. With segmentation enabled but the default socket buffer, only
21,504 bytes of a 65,536-byte burst reached the mailbox in a 512-byte MSS
run. Increasing the socket buffer request to 1 MiB allowed all 12 runs
to complete with the test harness waiting between connections. Each MSS
was exercised with unpaced sends, 1 ms or 9 ms between sends, and 9 ms
after each pair. The receiver checked segment sizes, sequence continuity,
IPv4 and TCP checksums, Ethernet FCS and the reconstructed data.

The production helper was then restarted with VMS still running. Four
1,472-byte ICMP payloads and ten 1,024-byte payloads received replies.
The guest FTP results above came from a separate test. The isolated tests used
Linux TCP and did not exercise guest DMA, descriptor turnover or interrupts.

## Regression

Linux `make test` builds [deuna_gro.c](../tests/deuna_gro.c). It covers
the reported 29,696-byte payload at 1,024 MSS, sub-MTU aggregates,
maximum-size frames, odd tails, TCP options, sequence wrap and invalid
metadata. `make tap-test` exercises the actual Linux macvlan socket and
the isolated TAP in separate namespaces.
