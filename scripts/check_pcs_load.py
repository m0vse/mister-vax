"""Run DEC CMT098 through guest EXTZV and CMI writes on the prepared FPGA RTL."""
import subprocess
import sys

from check_rom_console import ROOT, PROJECT, build_verilator
sys.path.insert(0, str(ROOT))
from tools.microcode.media import pcs_image, sha256, rt11_files
from pcs_console import loader


def expand_payload(data):
    """4.3BSD loadpcs expands 8192 bits, then 4096 little-endian 20-bit slices."""
    words, _ = pcs_image(data)
    bitmap = int.from_bytes(data[:1024], 'little')
    yield from ((bitmap >> bit) & 1 for bit in range(8192))
    yield from ((word >> shift) & 0xfffff for word in words for shift in range(0, 80, 20))


def prepare_pcs(path, tape):
    """Verify the boot cartridge and produce independent CMI expectations."""
    files = [b for b,meta in rt11_files(tape) if meta['name']=='PCS750.BIN']
    if len(files) != 1:
        raise ValueError('Expected exactly one PCS750.BIN on CON05')
    data = files[0]
    if sha256(data) != '25aa985e6c7c68dddbe03a1179c9f3033cd6fcd298ea9c34e24f76c7e1be0542':
        raise ValueError('Expected the verified DEC CMT098 payload')
    expanded = list(expand_payload(data))
    writes = [1, *expanded[:8192], 0, *expanded[8192:], 0xfff00000 | expanded[8192]]
    path.with_suffix('.writes').write_text(''.join(f'{x:08x}\n' for x in writes))
    return data


def main():
    report = ROOT/'reports/mister'
    path = report/'pcs-packed'
    data = prepare_pcs(path, (ROOT/'downloads/cartridges/CON05.TAP').read_bytes())
    if data != (ROOT/'reports/firmware/BE-T538D-DE/PCS750.BIN').read_bytes():
        raise ValueError('Patch file on CON05 differs from DEC kit')
    fixture = loader().ljust(0x2000, bytes(1)) + data
    path.with_suffix('.ram').write_text(''.join(
        f'{int.from_bytes(fixture[i:i+4],"little"):016x}\n' for i in range(0,len(fixture),4)))
    exe = build_verilator(report)
    result = subprocess.run([exe, '+PCS_LOAD='+str(path)], cwd=PROJECT, timeout=2400,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    (report/'pcs-packed.log').write_text(result.stdout)
    print(result.stdout)
    result.check_returncode()
    if not all(marker in result.stdout for marker in (
            '02005FFF', 'PCS revision fetch 1862db24033104700ff1', '020062FF',
            'PASS PCS load through CPU and CMI')):
        raise RuntimeError('Missing console SID evidence')


if __name__ == '__main__':
    main()
