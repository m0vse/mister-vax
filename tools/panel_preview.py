"""Package simulated RGB frames as PNGs and a self-contained panel viewer."""
from base64 import b64encode
from pathlib import Path
from struct import pack
from zlib import compress, crc32

out = Path("build/preview")


def chunk(tag, data):
    return pack(">I", len(data)) + tag + data + pack(">I", crc32(tag + data))


def frame(name, height=768):
    header, rgb = (out / (name + ".ppm")).read_bytes().split(b"255\n", 1)
    assert header == f"P6\n1024 {height}\n".encode() and len(rgb) == 3072 * height
    rows = b"".join(b"\0" + rgb[i:i+3072] for i in range(0, len(rgb), 3072))
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", pack(">IIBBBBB", 1024, height, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", compress(rows, 9)) + chunk(b"IEND", b""))
    (out / (name + ".png")).write_bytes(png)
    return f'<img hidden id="{name}" src="data:image/png;base64,{b64encode(png).decode()}">'


images = frame("console80") + frame("console132") + frame("selectors", 6*107)
html = """<!doctype html>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>VAX 11/750 · Panel preview</title>
<style>
body{background:#161916;color:#f4f0dc;font:16px system-ui;margin:1em auto;max-width:1024px}
form{display:flex;flex-wrap:wrap;align-items:end;gap:1em;margin:1em}
select{display:block;color:inherit;background:#30332f;border:1px solid #919482;
font:inherit;padding:.3em;border-radius:4px;margin-top:.3em}
canvas{width:100%;display:block} p{margin:1em;color:#c6c6b7}
</style>
<form>
<label>Boot device<select name="device"><option>A<option>B<option>C<option>D</select></label>
<label>Power-on action<select name="action"><option>Halt<option>Boot<option>Restart then Halt<option>Restart then Boot</select></label>
<label>Key<select name="key"><option>Local<option>Secure<option>Off<option>Remote<option>Remote Secure</select></label>
<label>Console columns<select name="pitch"><option>80<option>132</select></label>
<label>TU58<select name="tape"><option>Reading<option>Loaded<option>Empty</select></label>
</form>
<canvas width="1024" height="768" aria-label="Simulated panel and paper console"></canvas>
<p>Display preview only. Switches change the panel artwork. The console shows sample text.</p>
IMAGES
<script>
const form = document.forms[0], ctx = document.querySelector('canvas').getContext('2d');
function draw() {
    const {device, action, key, pitch, tape} = form.elements;
    const k = key.selectedIndex;
    ctx.drawImage(document.getElementById('console' + pitch.value), 0, 0);
    function strip(x, end, index) {
        ctx.drawImage(document.getElementById('selectors'), x, index*107, end-x, 107,
                      x, 0, end-x, 107);
    }
    // Each strip includes its printed legends and the complete pointer.
    strip(0, 256, k===2 || tape.selectedIndex ? 5 : 0);
    strip(256, 432, tape.selectedIndex===2 ? 5 : 0);
    strip(432, 704, k===2 ? 2 : 0);
    strip(704, 783, device.selectedIndex);
    strip(783, 880, action.selectedIndex);
    strip(880, 1024, k);
}
window.addEventListener('load', draw);
form.addEventListener('change', draw);
</script>
"""
(out / "panel.html").write_text(html.replace("IMAGES", images), encoding="utf-8")
