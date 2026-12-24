"""Equivalent RGB maximum and sweep comparisons for MiSTer's HDMI scaler."""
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

SWEEP_LIMIT="""FUNCTION sweep_limit(total : natural) RETURN natural IS
    BEGIN
        IF total = 0 THEN RETURN 0; END IF;
        RETURN total - 1;
    END FUNCTION;"""


def function(text):
    match=re.search(r'FUNCTION poly_lum\(p : type_pix\) RETURN unsigned IS.*?END FUNCTION;',text,re.S)
    if not match:raise ValueError('MiSTer poly_lum function changed')
    return match.group()


def adapt(path):
    text=path.read_text();original=function(text)
    if original.count(OLD_MAX)!=1:raise ValueError('MiSTer serial RGB maximum anchor changed')
    text=text.replace(original,NEW_FUNCTION+'\n\n    '+SWEEP_LIMIT,1)
    replacements={
        'SIGNAL o_hcpt,o_vcpt,':'SIGNAL o_hlimit,o_vlimit : uint12;\n\tSIGNAL o_hcpt,o_vcpt,',
        'o_htotal <=htotal;':'o_htotal <=htotal;\n\t\t\to_hlimit <=sweep_limit(htotal);',
        'o_vtotal <=vtotal;':'o_vtotal <=vtotal;\n\t\t\to_vlimit <=sweep_limit(vtotal);',
        'o_hcpt+1<o_htotal':'o_hcpt<o_hlimit',
        'o_vcpt_pre3+1>=o_vtotal':'o_vcpt_pre3>=o_vlimit',
    }
    for old,new in replacements.items():
        if text.count(old)!=1:raise ValueError('MiSTer sweep anchor changed: '+old)
        text=text.replace(old,new,1)
    path.write_text(text)
    return {'file':'sys/ascal.vhd','operation':'Parallel bit-identical RGB maximum and registered sweep limits; unchanged pipeline latency',
        'original_function_sha256':hashlib.sha256(original.encode()).hexdigest(),
        'prepared_function_sha256':hashlib.sha256(NEW_FUNCTION.encode()).hexdigest(),
        'sweep_limit_sha256':hashlib.sha256(SWEEP_LIMIT.encode()).hexdigest()}
