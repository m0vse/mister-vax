# DEUNA receive checks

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
FTP returned a 220 greeting and 425 on pre-login QUIT. These checks do
not establish successful guest file transfer. Repeat the original FTP
tests on both systems before closing the issue. The isolated tests used
Linux TCP and did not exercise guest DMA, descriptor turnover or interrupts.

## Regression

Linux `make test` builds [deuna_gro.c](../tests/deuna_gro.c). It covers
the reported 29,696-byte payload at 1,024 MSS, sub-MTU aggregates,
maximum-size frames, odd tails, TCP options, sequence wrap and invalid
metadata. `make tap-test` exercises the actual Linux macvlan socket and
the isolated TAP in separate namespaces.
