# Upstream artifact request

Posted by `m0vse`: https://github.com/peterbjornx/comet-rtl/issues/1#issuecomment-7927121861

Subject: Comet-RTL microcode image and all-up self-test harness

Hi Peter,

We are investigating a faithful KA750 recreation on MiSTer/DE10-Nano, starting from comet-rtl commit 04d7e9fc0dac8563b4662657d8c2d049309cec57. Your issue-1 comment mentions running all-up tests with the microcode self-test and some work remaining uncommitted.

Could you share the ROM image or image-generation inputs/recipe used for those tests, together with the system testbench and command needed to reproduce them? A partial datapath-only harness would also be useful if that is the current baseline.

Details that would help us avoid a mismatched configuration:

- Microcode revision, image address/bit ordering and treatment of revision 98's PATCH bit.
- Whether the image represents base PROM, PCS contents, or an effective combined control store.
- The missing `cycseq.vh` and primitive models used in your simulation.
- Expected pass/failure addresses, initialization conditions and which test sections currently pass.
- Any redistribution terms for generated firmware and the testbench.

We found the original BE-T538D DEC patch tape and recovered its PCS750.BIN, but it is not the complete base PROM. We would prefer to reproduce your established setup rather than duplicate recovery work.

Thanks!
