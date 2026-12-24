# MiSTer hardware-test package

The `mister-vax-test-image` artifact from the **MiSTer test image package**
workflow contains a ready-to-copy ZIP, ZIP checksum and standalone test guide.
The image is copied unchanged from a successful verified fit; packaging
does not resynthesize the FPGA or change the ROM. The first package uses
[main run 51096096342](https://github.com/m0vse/mister-vax/actions/runs/51096096342),
revision `1297bf74b3481c5f1a2c7866259aa0da99ba7000`.
The readable-console replacement uses verified experimental build
[51117900729](https://github.com/m0vse/mister-vax/actions/runs/51117900729),
revision `13acd0f`, with explicit feature-build packaging.

Extract the ZIP, open its top-level folder and read **README-FIRST.md**.
Copy the included `_Computer` and `games` folders to the SD-card root,
preserving existing files. The guide covers all six CPU smoke programs,
reading all four WH bytes, stopped/trace checks, front-panel selector changes,
Local/Secure/Remote reset behavior and virtual power Off. `TEST-RESULTS.md`
is a fill-in checklist for the first physical hardware trial.

The package also includes the RTL-rendered front-panel preview, an annotated
bus-monitor reference, source/timing/diagnostic CI evidence, a file manifest
and checksums. The full ROM/06B tests and forty other FPGA passes are CI
evidence; the files loadable through the current OSD are the six short
long-literal CPU programs and eight readback selectors. SPA 024 remains a
known FPGA baseline failure. No on-board full-diagnostic interpreter or OS
boot path is included.

## Package validation

The packaging workflow requires a completed successful main fit run, matching
fit/simulation manifests and diagnostic source revisions, positive analyzed
timing, no unconstrained clocks or combinational loops, all 124 original 06B
comparisons and the forty established FPGA diagnostic passes. Unit tests reject
failed/mismatched CI evidence, a hidden small-loop warning and truncated files.
They also check reproducible archives, selector byte order and exact RBF copying.

`check_mister_package.py` verifies all archive checksums, regenerates the FPGA
project and compares its RTL/configuration/ROM hashes to the fitted image.
It then replays the distributed `.RDM` files through the real `emu` downloader,
backpressure, RDM, CPU and display observer. Only the external HPS and PLL are
stimulus stubs. All four WH bytes and stopped/pointer/trace readbacks are
checked, along with live CPU capture surviving Secure Panel Reset and clearing
on Local/service Reset and power Off. This is simulation of the distributed
files, rather than a claim of a physical hardware pass.

## Reproduce from downloaded CI artifacts

Use stable Icarus Verilog 13.0 for the replay. The workflow uses the existing
pinned simulator installer. Download both artifacts and save the source-run
metadata, then build and replay:

```sh
gh run download 51117900729 --name mister-quartus-fit --dir reports/package-inputs/fit
gh run download 51117900729 --name mister-fpga-diagnostics --dir reports/package-inputs/diagnostics
gh api repos/m0vse/mister-vax/actions/runs/51117900729 \
  --jq '{id,head_sha,head_branch,conclusion,status,html_url,created_at,path,repository:{full_name:.repository.full_name}}' \
  > reports/package-inputs/run.json
python3 scripts/package_mister.py --fit-report reports/package-inputs/fit \
  --diagnostic-report reports/package-inputs/diagnostics --run-info reports/package-inputs/run.json \
  --allow-feature-build
python3 scripts/inspect_rom.py --fetch
python3 scripts/check_mister_package.py --archive build/releases/mister-vax-test-13acd0f.zip \
  --fit-report reports/package-inputs/fit
```

The replay refuses a source tree whose generated hardware differs from the
selected image. Future successful main fits trigger packaging automatically
once this workflow is installed on the default branch; workflow dispatch also
accepts a successful source run ID. Artifacts are retained for 90 days.

## Readable-console revision

The v0.3 image keeps the existing panel at the top and displays a readable
hexadecimal diagnostic console below it. **F12 / Run CPU smoke tests** executes
the six original programs and all 54 register comparisons without loading
files or interpreting bit strips. A result is accepted only after every
comparison, CPU stop state and parity check succeeds. The full eight-digit WH
result is visible, as are the failing address/value/mask when a comparison
fails. OSD test/reset actions close the menu automatically.

The package selects the guide matching its fitted image: original images
retain their original instructions, while console images include the combined
RTL preview and one-action instructions. A verified experimental branch image
requires explicit `--allow-feature-build`, and its branch/revision are recorded
in the manifest. This does not relax any timing, diagnostic or source-hash gate.

## Original ROM console image

The `4d3d452` source build adds **Start VAX ROM console** to F12. The package
includes a console-specific guide and the real ROM-console CI transcript,
register-round-trip evidence and captured VGA preview. Packaging rejects a
console image without successful matching-revision console evidence.

[Console instructions](mister-rom-console-guide.md) cover `D/G` and `E/G`,
reset/lock checks and the existing CPU smoke tests. Entry bypasses cold-start
microverify and memory sizing; CMI RAM and OS boot remain unimplemented.

### Staging test images

By default, `scripts/stage_mister_rbf.py RUN HOST` requires the complete
successful fit workflow including provenance. For a hardware test while
the uninterrupted tape run is still executing, run the relevant UART
regressions on the same prepared revision and specify the spans explicitly.

```sh
python3 scripts/run_native_dpm.py 1f 20 --serial-console
python3 scripts/run_native_dpm.py 8f 9a --serial-console --reuse
python3 scripts/stage_mister_rbf.py "$RUN" "$HOST" --port "$PORT" --test-span 01f-020 --test-span 08f-09a
```

This mode checks the successful Quartus job, time analysis, source and
configuration hashes, firmware verification, monitor results and matching
serial output. It verifies the installed checksum and leaves the running
core alone. The test image does not establish a complete DI pass.
