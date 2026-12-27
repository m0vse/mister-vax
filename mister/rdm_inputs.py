"""Check local, corrected XLS 8085 sources and the unmodified KC750 ROM."""
import hashlib
from pathlib import Path
import shutil
import sys

# apullin/xls_8085 c8f100d with the project's 8085 interrupt/stack corrections.
# The byte UARTs are the project's independent Intel 8251 models.
SOURCES = {
    "i8085_core_parity_opt.v": "9e329848df1482b781bb61e39bb392fb202ba1c2386f6eb0f6ad58ff2ae54a23",
    "i8085_cpu.v": "0a05e126eb92fc36fbb35768541041be7e1822921f5ba649339f5c9aa1310875",
    "i8085_decode.v": "43f1d1fd371b49367b54644ab850edf2f7360fd7b3d1aec4fa135fa564f95961",
    "uart8251.v": "347fbc362d3034eecf7f5e96a29314f62236c82f7cbed8178929a2edf9540b1b",
    "uart_bank.v": "8dbf690ec3a1ca1826408024c71ac3ae0d7e922f9ee95a2dce006b00e0783d31",
}
ROM = "44de6ae6f8cdaef0ea14d2df139f2e2cf47fb8a8eebef85c1ad1d7636860d95d"


def prepare(src, out):
    image = bytes.fromhex((src / "RDM.mem").read_text())
    if hashlib.sha256(image).hexdigest() != ROM:
        raise SystemExit("Expected the 8192-byte KC750 V26 firmware")
    for name, digest in SOURCES.items():
        if hashlib.sha256((src / name).read_bytes()).hexdigest() != digest:
            raise SystemExit("Unexpected RDM source: " + name)
    for name in SOURCES:
        shutil.copyfile(src / name, out / "rtl/ka750" / name)
    (out / "RDM.mem").write_text("".join(f"{b:02x}\n" for b in image))
    with (out / "VAX750.qsf").open("a") as f:
        print('\nset_global_assignment -name VERILOG_MACRO "KA750_RDM=1"', file=f)


if __name__ == "__main__":
    prepare(Path(sys.argv[1]), Path(sys.argv[2]))
