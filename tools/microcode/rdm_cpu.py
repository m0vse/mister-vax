"""Pinned 8085 sources with reviewable downstream interrupt corrections."""
import hashlib
import json
from pathlib import Path
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[2]


def replace_once(source, old, new):
    if source.count(old) != 1:
        raise ValueError('8085 patch context changed: ' + old[:60])
    return source.replace(old, new, 1)


def prepare(fetch=False):
    spec = json.loads((ROOT / 'firmware/rdm-cpu.json').read_text())
    cache = ROOT / 'downloads/rdm-cpu' / spec['commit']
    output = ROOT / 'build/rdm-cpu'
    output.mkdir(parents=True, exist_ok=True)
    sources = []
    verification = spec.get('verification_files', {})
    for name, expected in {**spec['files'], **verification}.items():
        path = cache / name
        if not path.exists():
            if not fetch:
                raise ValueError('Missing 8085 source; rerun with --fetch')
            url = f"https://raw.githubusercontent.com/apullin/xls_8085/{spec['commit']}/{name}"
            with urlopen(Request(url, headers={'User-Agent': 'mister-vax CPU evaluation'}), timeout=45) as response:
                data = response.read(100001)
            if hashlib.sha256(data).hexdigest() != expected:
                raise ValueError('8085 download hash mismatch: ' + name)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            raise ValueError('8085 cached source hash mismatch: ' + name)
        if not name.endswith('.v') or name in verification:
            continue
        source = path.read_text()
        if name.endswith('i8085_core_parity_opt.v'):
            source = replace_once(source,
                'wire alu_cout = alu_is_sub ? ~alu_sum[8] : alu_sum[8];',
                "wire alu_cout = (alu_op == 3'b100 || alu_op == 3'b101 || alu_op == 3'b110) ? 1'b0 : (alu_is_sub ? ~alu_sum[8] : alu_sum[8]);")
            source = replace_once(source, 'wire alu_aux = alu_lo[4];',
                "wire alu_aux = (alu_op == 3'b100) ? 1'b1 : (alu_op == 3'b101 || alu_op == 3'b110) ? 1'b0 : alu_lo[4];")
            # INR/DCR M update S/Z/P from the memory result, just like the
            # register forms. The upstream exclusions incorrectly select A.
            source = replace_once(source, '(is_inr & ~nnn_is_m) ? inr_result :',
                                  '(is_inr) ? inr_result :')
            source = replace_once(source, '(is_dcr & ~nnn_is_m) ? dcr_result :',
                                  '(is_dcr) ? dcr_result :')
            source = replace_once(source,
                '(is_push | is_call | is_ccc | is_rst | is_xthl | (is_rstv & f_v)) ? sp_m2 :',
                '(is_push | is_call | (is_ccc & cond_met) | is_rst | (is_rstv & f_v)) ? sp_m2 :')
            source = replace_once(source, '(is_pop | is_ret | is_rcc) ? sp_p2 :',
                                  '(is_pop | is_ret | (is_rcc & cond_met)) ? sp_p2 :')
            source = replace_once(source, 'wire [15:0] stack_addr_out = sp_m2;',
                                  'wire [15:0] stack_addr_out = is_xthl ? state_sp : sp_m2;')
            # SIM consumes A, not an immediate operand. Intel 9800301C, SIM.
            for bit in range(8):
                source = source.replace(f'is_sim & byte2[{bit}]', f'is_sim & a[{bit}]')
            source = source.replace('{byte2[0], byte2[1], byte2[2]}',
                                    '{a[0], a[1], a[2]}')
            source = source.replace('? byte2[7] : state_sod_latch',
                                    '? a[7] : state_sod_latch')
        elif name.endswith('i8085_cpu.v'):
            source = patch_interrupts(source)
        destination = output / path.name
        if not destination.exists() or destination.read_text() != source:
            destination.write_text(source)
        sources.append(str(destination))
    spec['downstream_corrections'] = ['interrupt-boundary-and-stack', 'EI-delay', 'RST75-and-TRAP-latches', 'SIM-accumulator', 'conditional-stack-effects', 'XTHL-address-and-SP', 'INR-DCR-memory-flags', 'logical-carry-and-auxiliary-flags', 'two-byte-load-bus-accesses']
    spec['prepared_sha256'] = {Path(p).name: hashlib.sha256(Path(p).read_bytes()).hexdigest() for p in sources}
    return spec, sources


def patch_interrupts(source):
    source = replace_once(source, '    output reg         int_ack,',
                          '    output reg         int_ack,\n    output reg int_ack_trap,')
    source = replace_once(source, '    input  wire        rst65_level,',
                          '    input  wire        rst65_level,\n    input wire rst75_level,')
    source = replace_once(source, '        r_inte,\n        r_mask_55',
                          '        ((fetched_op == 8\'h20 && trap_rim_pending) ? trap_saved_inte : r_inte),\n        r_mask_55')
    source = replace_once(source, '    assign stack_wr_addr = core_stack_addr;',
                          "    assign stack_wr_addr = irq_take ? r_sp - 16'd2 : core_stack_addr;")
    source = replace_once(source, '    assign stack_wr_data_lo = core_stack_lo;',
                          '    assign stack_wr_data_lo = irq_take ? r_pc[7:0] : core_stack_lo;')
    source = replace_once(source, '    assign stack_wr_data_hi = core_stack_hi;',
                          '    assign stack_wr_data_hi = irq_take ? r_pc[15:8] : core_stack_hi;')
    source = replace_once(source, '    assign stack_wr = (fsm_state == S_EXECUTE) && core_stack_wr;',
                          '    assign stack_wr = irq_take || ((fsm_state == S_EXECUTE) && core_stack_wr);')
    marker = '    // Derived register pairs'
    logic = (ROOT / 'models/ka750/rdm/interrupts.vh').read_text()
    source = replace_once(source, marker, logic + '\n' + marker)
    source = replace_once(source, '            // FSM state', '''            ei_pending <= 0;
            int_ack_trap <= 0;
            rst75_previous <= 0;
            trap_previous <= 0;
            trap_pending <= 0;
            trap_rim_pending <= 0;
            trap_saved_inte <= 0;
            // FSM state''')
    source = replace_once(source, '            case (fsm_state)', '''            rst75_previous <= rst75_level;
            trap_previous <= trap_line;
            if (rst75_level && !rst75_previous) r_rst75_pending <= 1;
            if (!trap_line) trap_pending <= 0;
            else if (!trap_previous) trap_pending <= 1;
            if (irq_take) begin
                int_ack <= 1;
                int_ack_trap <= irq_trap;
                r_sp <= r_sp - 16'd2;
                r_pc <= irq_vector;
                r_halted <= 0;
                r_inte <= 0;
                ei_pending <= 0;
                fsm_state <= S_FETCH_OP;
                if (irq_trap) begin
                    trap_pending <= 0;
                    trap_saved_inte <= r_inte;
                    trap_rim_pending <= 1;
                end
                if (irq75 && !irq_trap) r_rst75_pending <= 0;
            end else case (fsm_state)''')
    start = source.index('                        // Check for interrupt to wake from halt')
    # Replace the complete old halted-only interrupt branch.
    end = source.index('                        // Pre-compute PC+1/2', start)
    source = source[:start] + '''                        fsm_state <= S_HALTED;
                    end else begin
''' + source[end:]
    source = replace_once(source, '                    r_inte <= next_inte;', '''                    // EI takes effect only after the following instruction.
                    if (fetched_op == 8'hf3) r_inte <= 0;
                    else if (fetched_op == 8'hfb) r_inte <= r_inte | ei_pending;
                    else if (ei_pending) r_inte <= 1;
                    ei_pending <= (fetched_op == 8'hfb);
                    if (fetched_op == 8'h20) trap_rim_pending <= 0;''')
    source = replace_once(source, '                    r_rst75_pending <= next_rst75_pending;', '''                    if (fetched_op == 8'h30 && r_a[4]) r_rst75_pending <= 0;''')
    source = replace_once(source, '''                        stk_lo_buf <= bus_data_in;
                        r_bus_addr <= r_bus_addr + 16'd1;
                        bus_rd <= 1'b1;
                        fsm_state <= S_READ_STK_HI;''', '''                        stk_lo_buf <= bus_data_in;
                        // LHLD/LHLX already read the low byte in S_WAIT_MEM;
                        // this is their high byte. Do not read a third byte.
                        if (fetched_op == 8'h2a || fetched_op == 8'hed)
                            fsm_state <= S_EXECUTE;
                        else begin
                            r_bus_addr <= r_bus_addr + 16'd1;
                            bus_rd <= 1'b1;
                            fsm_state <= S_READ_STK_HI;
                        end''')
    start = source.index('                S_HALTED: begin')
    end = source.index('\n                default:', start)
    source = source[:start] + '                S_HALTED: begin end\n' + source[end:]
    source = replace_once(source, "            int_ack <= 1'b0;\n\n            rst75_previous",
                          "            int_ack <= 1'b0;\n            int_ack_trap <= 0;\n\n            rst75_previous")
    return source
