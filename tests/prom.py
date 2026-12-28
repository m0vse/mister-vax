"""Exercise the PROM import with synthetic data only."""
from io import StringIO
from contextlib import redirect_stdout
from tools.cmt098 import read_prom, recover

words = [1 << 79] * 6144
words[0x17fd] = 1 << 78
image = [f"{w:020X}" for w in words]


def load(values):
    return read_prom(StringIO("\n".join(values)))


def reject(values, expected):
    try:
        load(values)
    except ValueError as exc:
        assert expected in str(exc), exc
    else:
        raise AssertionError(f"accepted invalid PROM, expected {expected}")


assert load(image) == words
reject(image[:-1], "6144")
reject(image + image[:1], "6144")
for bad, address, message in [
    ("0" * 19, 0, "invalid PROM word at 0000"),
    ("X" * 20, 1, "invalid PROM word at 0001"),
    ("0" * 20, 2, "parity at 0002"),
    ("80000000000400000000", 3, "parity at 0003"),
    (image[0], 0x17fd, "forced parity at 17FD"),
]:
    damaged = image.copy()
    damaged[address] = bad
    reject(damaged, message)
print("PASS complete PROM length, encoding, both parity groups and forced fault")

# The listing takes priority, including at address zero. The fill source
# must still pass both parity checks, even at an overridden location.
listing = ["1 U 0000,0000,0000,0000,0000,0000,1"]
out = StringIO()
with redirect_stdout(out):
    recover(listing, False, fill=StringIO("\n".join(image)))
lines = out.getvalue().splitlines()
assert len(lines) == 6144
assert lines[0] == "@0000 00000000000000000001"
assert lines[1:] == [f"@{i:04X} {words[i]:020X}" for i in range(1,6144)]
try:
    recover(listing, False, fill=StringIO("\n".join(["0"*20]+image[1:])))
except ValueError as exc:
    assert "parity at 0000" in str(exc)
else:
    raise AssertionError("ignored corrupt fill word")
print("PASS listing precedence and validation of the full fill PROM")
