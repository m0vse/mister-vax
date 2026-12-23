"""Equivalent parallel RGB maximum for MiSTer's adaptive HDMI scaler."""
import hashlib
import re

OLD_MAX="""\t\tIF p.r > p.g THEN
\t\t\tv := p.r;
\t\tELSE
\t\t\tv := p.g;
\t\tEND IF;

\t\tIF p.b > v THEN
\t\t\tv := p.b;
\t\tEND IF;"""

NEW_FUNCTION="""FUNCTION poly_lum(p : type_pix) RETURN unsigned IS
        VARIABLE v : unsigned(7 DOWNTO 0);
        VARIABLE rg, rb, gb : boolean;
    BEGIN
        -- Parallel comparisons avoid comparing B with an already muxed R/G.
        -- Ties select R before G before B; the resulting byte is unchanged.
        rg := p.r >= p.g;
        rb := p.r >= p.b;
        gb := p.g >= p.b;
        v := (OTHERS => '0');
        IF rg AND rb THEN v := v OR p.r; END IF;
        IF NOT rg AND gb THEN v := v OR p.g; END IF;
        IF NOT rb AND NOT gb THEN v := v OR p.b; END IF;
        RETURN v;
    END FUNCTION;"""


def function(text):
    match=re.search(r'FUNCTION poly_lum\(p : type_pix\) RETURN unsigned IS.*?END FUNCTION;',text,re.S)
    if not match:raise ValueError('MiSTer poly_lum function changed')
    return match.group()


def adapt(path):
    text=path.read_text();original=function(text)
    if original.count(OLD_MAX)!=1:raise ValueError('MiSTer serial RGB maximum anchor changed')
    path.write_text(text.replace(original,NEW_FUNCTION,1))
    return {'file':'sys/ascal.vhd','operation':'Parallel bit-identical RGB maximum; unchanged pipeline latency',
        'original_function_sha256':hashlib.sha256(original.encode()).hexdigest(),
        'prepared_function_sha256':hashlib.sha256(NEW_FUNCTION.encode()).hexdigest()}
