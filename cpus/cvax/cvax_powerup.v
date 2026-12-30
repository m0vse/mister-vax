// Bring-up subset of the CVAX execution and instruction boxes. One clock
// per microword. The instruction source supplies six bytes at PC, with
// the opcode in the low byte. Unsupported work stops before writeback.
module cvax_powerup #(
    parameter bit CFPA=1, PRIMARY=0,
    parameter IMAGE = "build/cvax/cvax2.hex",
    parameter bit CLOCK_CATCHUP=0
) (
    input wire clk, reset, hold,
    input wire [47:0] instruction,
    input wire mem_ready, mem_parity,
    input wire clock_tick,
    input wire [4:0] irq_level,
    input wire [9:0] irq_vector,
    output wire irq_ack,
    input wire [31:0] mem_rdata,
    output wire mem_valid, mem_write, mem_lock,
    output wire [31:0] va, fetch_address,
    output wire [31:0] mem_wdata,
    output wire [1:0] mem_size,
    input wire ready,
    output wire request, physical_request, flush_fetch, zap_tb,
    output reg [31:0] p1lr,
    output wire [31:0] pc, psl, sp, savepc, savepsl,
    output reg [31:0] viba,
    output wire [10:0] upc,
    output wire [40:0] mib,
    output wire unsupported, retired,
    output reg mapen, prefetch,
    output wire clear_buffers, clear_mmgt_td, clear_state54, map_jizj,
    output wire ipr_write,
    output wire [3:0] ipr,
    input wire primary_miss,
    input wire [1:0] primary_fault,
    output reg [7:0] cadr,
    output wire [31:0] ipr_data
);
    localparam [5:0] SP=14, PC=15, ISP=20, SAVEPSL=21, SAVEPC=22,
                     SC=39, PSL=43, Q=44;
    reg [31:0] rf [0:63];
    wire [31:0] mid;
    reg [2:0] alu_nzv;
    reg alu_carry;
    reg [3:0] state_bits;
    reg [1:0] micro_dl;
    reg dl_override;
    reg [31:0] p0lr, slr;
    reg clock_enable;
    localparam CLOCK_BITS = CLOCK_CATCHUP ? 12 : 1;
    reg [CLOCK_BITS-1:0] clock_pending;
    assign pc = rf[PC];
    assign sp = rf[SP];
    assign psl = rf[PSL];
    assign savepc = rf[SAVEPC];
    assign savepsl = rf[SAVEPSL];

    wire [10:0] fetch;
    wire [4:0] bcs;
    wire dispatch, illegal;
    wire [10:0] imab;
    wire [7:0] opcode;
    wire [3:0] rn;
    wire register_dest, previous_reg;
    wire [3:0] old_rn;
    reg [3:0] override_rn;
    reg rn_active, restore_pending;
    wire [7:0] specifier;
    wire [5:0] wsn;
    wire [1:0] access_type, operand_dl;
    wire [1:0] dl = dl_override ? micro_dl : operand_dl;
    wire [2:0] consumed;
    wire need_bytes, bad_decode, iid;
    wire load_id = mib[12] && bcs == 5'h1e;
    reg branch_condition;
    always @* begin
        case (opcode)
            8'h12: branch_condition = !psl[2];
            8'h13: branch_condition = psl[2];
            8'h14: branch_condition = !psl[3] && !psl[2];
            8'h15: branch_condition = psl[3] || psl[2];
            8'h18: branch_condition = !psl[3];
            8'h19: branch_condition = psl[3];
            8'h1a: branch_condition = !psl[0] && !psl[2];
            8'h1b: branch_condition = psl[0] || psl[2];
            8'h1c: branch_condition = !psl[1];
            8'h1d: branch_condition = psl[1];
            8'h1e: branch_condition = !psl[0];
            8'h1f: branch_condition = psl[0];
            8'he0,8'he2,8'he4,8'he6,8'he8: branch_condition = !alu_nzv[1];
            8'he1,8'he3,8'he5,8'he7,8'he9: branch_condition = alu_nzv[1];
            default: branch_condition = 0;
        endcase
    end
    // A small fully associative subset of the TB. Two system entries
    // let a memory operand and the next specifier occupy different pages.
    // Keep a separate process entry for the nested PPTE walk.
    // Keep the PTE protection field in the TB. REI can change access
    // rights on a hit without invalidating the translation.
    function automatic permitted(input [3:0] prot, input [1:0] mode, input writing);
        case (prot)
            2: permitted = mode == 0;
            3: permitted = mode == 0 && !writing;
            4: permitted = 1;
            5,6,7: permitted = mode <= 1 && (!writing || mode < ~prot[1:0]);
            8,9,10,11: permitted = mode <= 2 && (!writing || mode < ~prot[1:0]);
            12,13,14,15: permitted = !writing || mode < ~prot[1:0];
            default: permitted = 0;
        endcase
    endfunction
    reg [3:0] prev_prot, sys_prot, proc_prot;
    reg [1:0] probe_mode, fault_mode;
    reg prev_valid, prev_modified;
    reg [22:0] prev_tag;
    reg [20:0] prev_pfn;
    reg [31:0] backup_pc;
    reg fault_fetch, denied, fault_write, in_exception;
    reg [2:0] mm_status;
    reg [2:0] probe_status;
    // CVAX design section 3.10. IE.CLEANUP pops the modification log
    // and reverses specifier side effects in last-in, first-out order.
    reg [41:0] rlog;
    reg [2:0] rlog_depth;
    reg sys_valid, proc_valid, fetching, ppte_miss;
    wire ppte_hit;
    reg [22:0] sys_tag, proc_tag;
    reg [20:0] sys_pfn, proc_pfn;
    reg [31:0] fault_va, saved_vap;
    // Disabling prefetch stops refills but preserves queued bytes. Model
    // the visible six-byte window across either MAPEN transition.
    reg [47:0] queued;
    reg [2:0] queue_count;
    reg queued_mapen;
    wire queued_fetch = mapen != queued_mapen && queue_count != 0;
    // Only request a second page when the current opcode, specifier
    // or displacement needs it. Physical frames need not be adjacent.
    reg [2:0] prefix_count;
    reg [39:0] prefix_bytes;
    wire [31:0] fetch_va = prefix_count == 0 ? pc : {pc[31:9]+1'b1,9'd0};
    wire [47:0] window = queued_fetch ? queued :
                        (instruction << {prefix_count,3'b0}) | {8'b0,prefix_bytes};
    // A single DEC.NEXT microinstruction may require both user text
    // and stack translations. Retain the previous process translation.
    reg prior_valid, prior_modified;
    reg [22:0] prior_tag;
    reg [20:0] prior_pfn;
    reg [3:0] prior_prot;
    wire fetch_prior = prior_valid && prior_tag == fetch_va[31:9];
    wire fetch_prev = prev_valid && prev_tag == fetch_va[31:9];
    wire fetch_hit = queued_fetch || (fetch_va[31] ? fetch_prev || (sys_valid && sys_tag == fetch_va[31:9]) :
                              fetch_prior || (proc_valid && proc_tag == fetch_va[31:9]));
    assign fetch_address = !mapen || queued_fetch ? {2'b0,fetch_va[29:0]} :
                           {2'b0,fetch_prior ? prior_pfn : fetch_prev ? prev_pfn : fetch_va[31] ? sys_pfn : proc_pfn,fetch_va[8:0]};
    wire [3:0] fetch_prot = fetch_prior ? prior_prot : fetch_prev ? prev_prot : fetch_va[31] ? sys_prot : proc_prot;
    wire fetch_access = queued_fetch || !mapen || permitted(fetch_prot,psl[25:24],0);
    // A decode request also starts a translation walk. Until it hits,
    // fetch_address may contain the PFN of the previous data access.
    wire translated_fetch = !mapen || (fetch_hit && fetch_access);
    assign physical_request = request && translated_fetch;
    wire page_ready = ready && translated_fetch;
    wire [9:0] fetch_end = {1'b0,pc[8:0]} + {7'd0,consumed};
    wire gather = page_ready && mapen && !queued_fetch && prefix_count == 0 &&
                  (fetch_end > 512 || (iid && !load_id && pc[8:0] == 511 &&
                   (window[7:0] == 8'hfd || window[7:0] == 8'hff)));
    wire fetch_ready = page_ready && !gather;
    reg sys_modified, proc_modified;
    reg [31:0] va_base, vap;
    wire [2:0] format = mib[40:38];
    wire [4:0] fn = mib[37:33];
    wire [3:0] b = mib[31:28];
    // Preflight both pages before transferring a split operand. Save
    // the first PFN while the second page goes through MM.TBM / MM.M0.
    reg checked_first;
    reg [20:0] first_pfn;
    reg [1:0] byte_index;
    reg [23:0] read_prefix;
    wire [31:0] start_va = fn == 4 || fn == 12 ? vap : va_base;
    wire [1:0] size = mib[32] && dl != 3 ? dl : 2;
    wire [1:0] last_index = size == 2 ? 3 : size == 1 ? 1 : 0;
    wire [31:0] end_va = start_va + {30'b0,last_index};
    wire pte_update = upc == 11'h3ae || upc == 11'h150 || upc == 11'h47f;
    wire interlocked = format == 1 && fn == 2;
    // WCHECK and the read half of LOCK need write permission before
    // the bus is acquired. In particular MM.M0 cannot run mid-lock.
    wire write_intent = b[3] || b == 4;
    wire mapped = mapen && format == 1 && (fn == 0 || fn == 2 || fn == 4) && !pte_update;
    wire split = mapped && start_va[9] != end_va[9];
    wire [31:0] operand_va = split && checked_first ? end_va : start_va;
    wire [9:0] byte_va = start_va[9:0] + {8'b0,byte_index};
    wire preflight = split && !checked_first;
    wire more_bytes = split && byte_index != last_index;
    wire data_prior = prior_valid && prior_tag == operand_va[31:9];
    wire data_prev = prev_valid && prev_tag == operand_va[31:9];
    wire probe = format == 1 && fn == 16 && (b == 2 || b == 3 || b == 12 || b == 13);
    wire data_hit = operand_va[31] ? data_prev || (sys_valid && sys_tag == operand_va[31:9]) :
                                     data_prior || (proc_valid && proc_tag == operand_va[31:9]);
    wire [1:0] access_mode = probe && b[0] ? probe_mode : psl[25:24];
    wire [3:0] prot = data_prior ? prior_prot : data_prev ? prev_prot : operand_va[31] ? sys_prot : proc_prot;
    wire writable = permitted(prot,access_mode,1);
    wire readable = permitted(prot,access_mode,0);
    wire modified = data_prior ? prior_modified : data_prev ? prev_modified : operand_va[31] ? sys_modified : proc_modified;
    wire modify_trap = mapped && data_hit && write_intent && writable && !modified;
    wire data_miss = ((mapped || (probe && mapen && !denied)) && !data_hit) || modify_trap;
    // The failed reference is retried after the PTE read. A protection
    // fault must take priority over a new TB miss on that retry.
    wire protection_fault = mapped && data_hit && !(write_intent ? writable : readable);
    // A DEC.NEXT data read can be waiting for the next specifier.
    // A denied instruction fetch belongs to that page, even when
    // the retry also has a valid mapped data operand.
    wire fault = ((denied && !fault_fetch) || protection_fault) && mapped;
    // A fault stacking the original PC/PSL on the kernel stack
    // invokes IE.KSNV. Stop on a second failure or an invalid ISP.
    reg stack_abort;
    wire recoverable = !in_exception || (!psl[26] && !stack_abort);
    // MM.CPB probes the second page 16 bytes beyond the first address.
    // Write checks use aligned longwords on both pages.
    wire [31:0] checked_va = split && b[3] ? {start_va[31:2],2'b00} : start_va;
    wire [31:0] fault_address = checked_va + (split && checked_first ? 32'd16 : 0);
    wire fetch_fault = fetching && ((fault_fetch && denied) || (fetch_hit && !fetch_access));
    reg [7:0] mser, error_opcode;
    reg bus_error;
    wire fault_trap = (fault || fetch_fault) && recoverable && !hold && !reset;
    wire miss = ((fetching && !fetch_fault) || (data_miss && !fault)) && !hold && !reset;
    wire [31:0] physical = {2'b0,data_prior ? prior_pfn : data_prev ? prev_pfn : operand_va[31] ? sys_pfn : proc_pfn,operand_va[8:0]};
    function automatic outside_region(input [31:9] addr);
        // Region lengths have an extra bit. P1LR = 0x200000 pages
        // describes an empty stack region, even at VA 7FFFFFFF.
        case (addr[31:30])
            0: outside_region = {1'b0,addr[29:9]} >= p0lr[30:9];
            1: outside_region = {1'b0,addr[29:9]} < p1lr[30:9];
            2: outside_region = {1'b0,addr[29:9]} >= slr[30:9];
            default: outside_region = 1;
        endcase
    endfunction
    wire [31:9] status_va = ppte_miss ? rf[25][31:9] : fault_va[31:9];
    wire take_branch = mib[23:19] == 5'h18 && branch_condition;
    // At an initial decode the PC still addresses the unconsumed opcode.
    // Enter IE.VAX.INTERRUPT instead of advancing the specifier counter.
    // DEC microcode keeps HSIR synchronized with the SISR in RF[31].
    reg [3:0] hsir;
    wire [4:0] hardware_ipl = |clock_pending && irq_level < 22 ? 5'd22 : irq_level;
    wire [4:0] pending_ipl = hardware_ipl > {1'b0,hsir} ? hardware_ipl : {1'b0,hsir};
    always @(posedge clk) begin
        if (reset) hsir <= 0;
        else if (ipr_write && ipr == 6) hsir <= ipr_data[3:0];
    end
    // A requested arithmetic trap waits for result writeback, then
    // takes precedence over an interrupt at the next instruction boundary.
    reg trap_pending;
    wire take_trap = dispatch && iid && prefetch && trap_pending;
    wire take_irq = dispatch && iid && prefetch && !trap_pending && pending_ipl > psl[20:16];
    wire event_dispatch = take_trap || take_irq;
    always @(posedge clk) begin
        if (reset || fault_trap || bus_error) trap_pending <= 0;
        else if (retired) begin
            if (take_trap || (format==0 && fn==18)) trap_pending <= 0;
            else if (format==0 && fn==2) trap_pending <= 1;
        end
    end
    wire decode = (dispatch && !event_dispatch) || load_id;
    reg [4:0] accepted_ipl;
    wire extended_fp;
    cvax_ibox #(.CFPA(CFPA)) ibox(
        .clk(clk), .reset(reset || ((fault_trap || bus_error) && !state_bits[3])), .fpd(psl[27]), .advance(retired && decode && !bad_decode && (!load_id || fetch_ready)),
        .ready(page_ready), .load_id(load_id), .window(window), .need_bytes(need_bytes), .iid(iid),
        .bad(bad_decode), .imab(imab), .consumed(consumed), .opcode(opcode), .extended_fp(extended_fp), .rn(rn), .register_dest(register_dest),
        .previous_reg(previous_reg), .old_rn(old_rn),
        .specifier(specifier), .wsn(wsn), .access_type(access_type), .data_length(operand_dl), .mid(mid)
    );
    reg [5:0] prior_sc;
    reg [2:0] utest;
    reg bad_case;
    always @* begin
        utest = 0;
        bad_case = 0;
        case (bcs)
            5'h10: utest = alu_nzv;
            5'h11: utest = {alu_nzv[2:1],alu_carry};
            5'h12: utest = prior_sc[2:0];
            5'h13: utest = prior_sc[5:3];
            5'h15: utest = psl[26:24];
            5'h16: utest = state_bits[2:0];
            5'h17: utest = {stack_abort,in_exception,state_bits[3]};
            5'h18: utest = {fault_write,outside_region(status_va) ? 2'b11 : status_va[31:30]};
            5'h19: utest = (upc == 11'h137 || upc == 11'h13f ||
                            (upc >= 11'h118 && upc <= 11'h11e)) ? mm_status :
                            upc == 11'h395 ? probe_status :
                            // PROBE.NOACCHK.VAP checks the SPTE valid bit.
                            (upc == 11'h409 || upc == 11'h40b) && !ppte_hit ? 3'b100 :
                            ppte_miss && (upc == 11'h04c || upc == 11'h491) ? 3'b101 : 3'b111;
            5'h1a: utest = {2'b10,probe_status != 7};
            5'h1b: utest = {1'b0,dl};
            5'h1c: utest = {1'b0,previous_reg,register_dest};
            5'h1d: utest = opcode[2:0];
            5'h1e: utest = {access_type[1],1'b0,!fetch_ready};
            default: bad_case = mib[12] && bcs[4];
        endcase
    end
    wire wait_spec = !more_bytes && (need_bytes || load_id) &&
                     ((dispatch && !iid && !fetch_ready) || (decode && gather));
    wire invalid_op, bad_fetch;
    // The accelerator sees the W0/W1 and W2/W3 operand pairs after
    // specifier evaluation. Stall at the first FPA.DATA microinstruction.
    wire fp_data=CFPA && format==1 && fn==24;
    wire fp_acb=opcode==8'h4f || opcode==8'h6f;
    wire fp_poly=opcode==8'h55 || opcode==8'h75;
    wire fp_emod=opcode==8'h54 || opcode==8'h74;
    wire poly_entry=fp_poly && (upc==11'h4e8 || upc==11'h4ec);
    reg [63:0] poly_arg, coefficient;
    // Save W5:W4 before EMOD replaces W4 with the integer destination.
    reg [63:0] emod_operand;
    always @(posedge clk) if (retired && fp_emod && wsn==39)
        emod_operand <= {rf[37],rf[36]};
    // The CFPA holds the result across subsequent FPA.DATA reads.
    wire emod_fraction=fp_emod && (upc==11'h50c || upc==11'h50e);
    wire emod_last=fp_emod && upc==11'h502;
    wire fp_high=emod_fraction || (fp_poly && (upc==11'h393 || upc==11'h4e8 &&
                 (extended_fp || opcode[5]))) || upc==11'h3b2 || upc==11'h61a || upc==11'h61b;
    wire [31:0] emod_high;
    wire fp_done;
    wire [2:0] fp_error;
    wire [3:0] fp_cc;
    wire [63:0] fp_value;
    wire fp_first=fp_data && !fp_high && !emod_last;
    wire fp_trap=fp_first && fp_done && |fp_error && !hold;
    wire fp_wait=fp_first && (!fp_done || fp_trap);
    cvax_cfpa accelerator(.clk(clk),.reset(reset || fault_trap),
        .start(fp_first && !hold),.consume(fp_trap || (fp_first && retired)),
        .op({extended_fp,opcode}),.poly_init(poly_entry),.emod_high(emod_high),
        .limit(fp_poly && !poly_entry ? coefficient :
               fp_emod || poly_entry ? {48'b0,rf[34][15:0]} : {rf[33],rf[32]}),
        .a(fp_acb ? {rf[35],rf[34]} : {rf[33],rf[32]}),
        .b(fp_poly ? poly_arg : fp_emod ? emod_operand : fp_acb ? {rf[37],rf[36]} : {rf[35],rf[34]}),
        .fu(psl[6]),.carry(psl[0]),.done(fp_done),.value(fp_value),.cc(fp_cc),.error(fp_error));
    // Suppress writeback on the failing read. Dispatch the DEC bus
    // error microtrap on the following cycle without repeating the bus cycle.
    wire cache_error = PRIMARY && |primary_fault;
    wire parity_error = mem_valid && mem_ready && !mem_write && (mem_parity || cache_error);
    always @(posedge clk) begin
        if (reset || (parity_error && cache_error)) cadr <= 8'h0c;
        else if (ipr_write && ipr==9) cadr <= ipr_data[7:0] | 8'h0c;
    end
    always @(posedge clk) begin
        if (reset) begin
            bus_error <= 0;
            mser <= 0;
        end else if (!hold) begin
            bus_error <= parity_error;
            if (parity_error) begin
                mser <= cache_error ? {6'b000100,primary_fault} : 8'h60;
                error_opcode <= opcode;
            end
            else if (ipr_write && ipr==1) mser <= 0;
            else if (cache_error && mem_valid && mem_ready) mser[1:0]<=mser[1:0] | primary_fault;
        end
    end
    wire stall = parity_error || bus_error || fp_wait || fault_trap || preflight || more_bytes || miss || hold || unsupported || (mem_valid && !mem_ready) || wait_spec;
    cvax_store #(.IMAGE(IMAGE)) store(clk, fetch, mib);
    cvax_useq sequencer(
        .clk(clk), .reset(reset), .stall(stall), .seq(mib[12:0]),
        .access_type(access_type), .data_length(dl), .imab(take_trap ? 11'h280 : take_irq ? 11'h302 : bad_decode ? 11'h7fe : imab), .utest(utest),
        .trap((bus_error && !hold) || fp_trap || fault_trap || miss || (take_branch && !hold)), .trap_base(bus_error ? (format == 1 && (fn == 12 || fn == 13) ? 11'h132 : 11'h130) : fp_trap ? 11'h140 : fault_trap ? 11'h124 : modify_trap ? 11'h122 : miss ? 11'h120 : 11'h100), .trap_test(fp_trap ? fp_error : 3'b0),
        .upc(upc), .fetch(fetch), .dispatch(dispatch), .illegal(illegal), .bcs(bcs)
    );
    assign request = decode && (need_bytes || load_id) && prefetch && !hold;

    wire [5:0] a = mib[18:13];
    wire [4:0] misc = mib[23:19];
    wire [1:0] dst = mib[27:26];
    wire [5:0] a_reg = a == 6'h2a || a == 6'h3a ? {2'b0,rn_active ? override_rn : rn} : a == 6'h28 ? wsn : a;
    wire [31:0] aval = a == 6'h2e ? 32'd1 :
                       a == 6'h2f ? {32{alu_nzv[2]}} : rf[a_reg];
    wire [31:0] bval = b == 11 ? 32'd1 << dl : b == 12 ? ((upc == 11'h120 || upc == 11'h12c) ? fault_va : va_base) : b == 13 ? vap : b == 10 ? mid : b == 8 ? rf[wsn] : rf[{2'b10,b}];
    // One SMULS step. The last step's negative-multiplier correction
    // is a separate subtraction in DEC's INT.MULT.NEG routine.
    // UDIV.STEP uses the previous unshifted ALU sign to select
    // add/subtract. The next quotient bit is the inverse new sign.
    wire [31:0] partial = alu_nzv[2] ? aval + bval : aval - bval;
    wire divide_step = format==3 && fn==22;
    wire [32:0] product_sum = {aval[31],aval} +
                              (rf[Q][0] ? {bval[31],bval} : 33'b0);
    wire [31:0] literal = {24'b0, mib[34:27]} << {mib[39:38], 3'b000};
    // FIELD.1 rotates using the SC value before the previous write.

    wire [4:0] shift = misc == 5'h1b ? {3'b0,dl} : fn == 0 ? prior_sc[4:0] : fn;
    wire [31:0] upper = !mib[32] && dst == 1 ? 0 :
                        a == 6'h2f ? {32{bval[31]}} : aval;
    wire [31:0] lower = mib[32] && dst == 3 ? 0 : bval;
    wire [5:0] amount = mib[32] ? 6'd32 - {1'b0,shift} : {1'b0,shift};
    wire [63:0] pair = {upper,lower};
    // MM.TBM reads an SPTE physically. A PPTE read uses the system
    // translation, or feeds the double-miss path without issuing a bus read.
    wire spte = format == 1 && fn == 13;
    wire ppte = format == 1 && fn == 5;
    wire ppte_prev = prev_valid && prev_tag == vap[31:9];
    assign ppte_hit = ppte_prev || (sys_valid && sys_tag == vap[31:9]);
    wire physical_vap = format == 1 && fn == 12;
    wire memory = spte || physical_vap || ((ppte || pte_update) && ppte_hit) ||
                  (format == 1 && !pte_update && (fn == 0 || fn == 2 || fn == 4 || fn == 8));
    wire vector_cycle = retired && format == 1 && fn == 15;
    assign irq_ack = vector_cycle && accepted_ipl != 22;
    assign va = spte || physical_vap ? {2'b0,vap[29:0]} :
                ppte || pte_update ? {2'b0,ppte_prev ? prev_pfn : sys_pfn,vap[8:0]} :
                split ? {2'b0,byte_va[9] == start_va[9] ? first_pfn : physical[29:9],byte_va[8:0]} :
                mapped ? physical : {2'b0,start_va[29:0]};
    assign mem_write = b[3];
    assign mem_size = split ? 0 : size;
    assign mem_wdata = split ? aval >> {byte_index,3'b0} : aval;
    wire [31:0] operand_data = !split ? mem_rdata :
                               size == 1 ? {16'b0,mem_rdata[7:0],read_prefix[7:0]} :
                                           {mem_rdata[7:0],read_prefix};
    always @(posedge clk) begin
        if (retired && poly_entry) begin
            poly_arg <= {rf[33],rf[32]};
            coefficient <= 0;
        end
        if (retired && fp_poly && upc==11'h394) coefficient[31:0] <= operand_data;
        if (retired && fp_poly && upc==11'h392) coefficient[63:32] <= operand_data;
    end
    assign mem_valid = !bus_error && memory && !fault && !preflight && !miss && !reset && !hold && !invalid_op && !wait_spec;
    // Hold ownership across internal microcycles and bus wait states.
    // The final write remains locked until its acceptance edge.
    reg lock_held;
    reg [31:0] lock_address;
    assign mem_lock = !reset && (lock_held || (mem_valid && interlocked));
    always @(posedge clk) begin
        if (reset) lock_held <= 0;
        else if (mem_valid && mem_ready && interlocked) begin
            lock_held <= !mem_write;
            if (!mem_write) lock_address <= va;
        end
    end
    assign ipr = {fn[0], b[2:0]};
    assign ipr_data = aval;
    reg [31:0] result;
    reg [5:0] dest;
    reg write_reg, bad_data, bad_misc, write_ipr;
    always @* begin
        result = 0;
        dest = a == 6'h38 ? wsn : a == 6'h39 ? wsn + 1'b1 : a_reg;
        write_reg = 0;
        write_ipr = 0;
        bad_data = 0;
        case (format)
            0: case (mib[37:28])
                // HALT.KERNEL is a simulator marker. Hardware continues to CONSOLE.HALT.
                10'h200: bad_data = 0;
                10'h001,10'h002,10'h008,10'h010,10'h020,10'h040,10'h080,10'h100,10'h220,10'h244,10'h254,10'h258: bad_data = 0;
                default: bad_data = 1;
            endcase
            1: begin
                // MXPS0/MXPS1. Route writes to the owning hardware block.
                if (fp_data) begin
                    write_reg=dst!=0;
                    result=emod_last ? emod_high : fp_high ? fp_value[63:32] : fp_value[31:0];
                end else if (spte || ppte) begin
                    // A PPTE retry must find the SPTE installed by the double miss.
                    bad_data = (ppte && !ppte_hit && misc == 5'h15);
                end else if (fn == 20 && b == 0 && (upc == 11'h0e3 || upc == 11'h178)) begin
                    bad_data = !ppte_miss;
                end else if (fn == 16 && b == 0 && (upc == 11'h409 || upc == 11'h40b)) begin
                    bad_data = !ppte_miss;
                end else if (fn == 16 && b == 0 && (upc == 11'h386 || upc == 11'h5f2)) begin
                    bad_data = 0;
                end else if (physical_vap || pte_update) begin
                    write_reg = !mem_write && dst != 0;
                    result = mem_write ? aval : operand_data;
                    bad_data = pte_update && !ppte_hit && upc != 11'h3ae;
                end else if (memory) begin
                    write_reg = !mem_write && dst != 0;
                    result = mem_write ? aval : operand_data;
                    if ((mapped && fault && !recoverable) || (fn != 8 && b != 2 && b != 4 && b != 6 && b != 12 && !(fn == 4 && (b == 8 || b == 0)))) bad_data = 1;
                    if (interlocked && !miss && !fault &&
                        (mem_write != lock_held || (mem_write && va != lock_address))) bad_data = 1;
                    if (fn == 8 && !((b == 0 && dst == 1) || (b == 8 && dst == 0))) bad_data = 1;
                end else if (fn == 11 && (b == 0 || b == 8)) begin
                    // No external processor registers fitted. DEC OPSYS
                    // specifies zero on reads and ignored writes.
                    write_reg = !b[3];
                    result = b[3] ? aval : 32'b0;
                end else if (fn == 15 && b == 0 && dst == 1) begin
                    result = accepted_ipl == 22 ? 32'hc0 : {22'b0,irq_vector};
                    write_reg = 1;
                end else if (probe) begin
                    // Probes report failure via MREF.STATUS. CALL and
                    // PUSHR then retry with the actual frame length.
                    bad_data = 0;
                end else if (fn == 29 && (b[2:0] == 1 || b[2:0] == 2 || b[2:0] == 4)) begin
                    // Translation length registers are stored in E-box format.
                    write_reg = !b[3];
                    result = b[3] ? aval : b == 1 ? p0lr : b == 2 ? p1lr : slr;
                end else if (fn != 30 && fn != 31) bad_data = 1;
                else if (b[3]) begin
                    case (ipr)
                        4'he: bad_data = upc != 11'h0d9;
                        4'hf: write_ipr = 1; // PROBE.MODE
                        4'h4: write_ipr = 0; // delayed RN restore
                        4'h1, 4'h6, 4'h8, 4'h9, 4'hd: write_ipr = 1;
                        default: bad_data = 1;
                    endcase
                    if (dst != 0) bad_data = 1;
                end else if (ipr == 4'ha && dst == 1) begin
                    result = {26'b0,stack_abort,in_exception,state_bits};
                    write_reg = 1;
                end else if (ipr == 4'hc && dst == 1) begin
                    result = rlog_depth == 0 ? 32'h80 : {25'b0,rlog[6:0]};
                    write_reg = 1;
                end else if (ipr == 1 && dst == 1) begin
                    result = {24'b0,PRIMARY ? primary_miss : mser[7],mser[6:0]};
                    write_reg = 1;
                end else if (ipr == 4'hb && dst == 1) begin
                    result = {24'b0,1'b1,3'b0,alu_nzv,alu_carry};
                    write_reg = 1;
                end else if (ipr == 2 && dst == 1) begin
                    result = {27'b0,accepted_ipl};
                    write_reg = 1;
                end else if (ipr == 3 && dst == 1) begin
                    result = {24'b0,stack_abort ? error_opcode : opcode};
                    write_reg = 1;
                end else if (ipr == 4 && dst == 1) begin
                    if (CFPA && upc==11'h080 &&
                        (extended_fp || (opcode>=8'h40 && opcode<=8'h56) ||
                         (opcode>=8'h60 && opcode<=8'h76)) &&
                         !((fp_emod || fp_poly) && wsn==34) && !(opcode[4:0]>=12 && opcode[4:0]<=14))
                        result=32'h4000 | ({26'd0,specifier[5:0]} << (extended_fp && opcode!=8'h99 ? 1 : 4));
                    else result = rn_active ? {28'b0,override_rn} : {24'b0,specifier};
                    write_reg = 1;
                end else if (ipr == 6 && dst == 1) begin
                    result = {28'b0,hsir};
                    write_reg = 1;
                end else if (ipr == 9 && dst == 1) begin
                    result = {24'b0,cadr};
                    write_reg = 1;
                end else if (ipr == 8 && dst == 1) begin
                    result = {25'b0,clock_enable,6'b0};
                    write_reg = 1;
                end else if (ipr == 4'hd && dst == 1) begin
                    result = {31'b0,mapen};
                    write_reg = 1;
                end else bad_data = 1;
            end
            2,3: begin

                write_reg = dst != 0;
                if (dst == 2) dest = wsn;
                if (dst == 3) dest = b == 8 ? wsn : b == 9 ? wsn + 1'b1 : {2'b10,b};
                if (format == 2) result = pair[amount +: 32];
                else case (fn)
                    0: result = aval + bval;
                    1: result = aval | bval;
                    2: result = aval + bval + {31'b0,psl[0]};
                    5: result = aval - bval - {31'b0,psl[0]};
                    3: result = aval - 1;
                    4: result = bval;
                    6: result = aval & ~bval;
                    8: result = ~bval;
                    9: result = aval ^ bval;
                    17: result = aval + bval + 1;
                    12: result = aval & bval;
                    13: result = product_sum[32:1];
                    22: result = {partial[30:0],rf[Q][31]};
                    20: result = aval - bval;
                    24: result = bval - aval;
                    25: result = aval + 1;
                    26: result = -bval;
                    10: result = aval;
                    default: bad_data = 1;
                endcase
            end
            4,5,6,7: begin
                write_reg = mib[26];
                case (mib[37:35])
                    0: result = aval - literal;
                    1: result = literal - aval;
                    2: result = aval + literal;
                    3: result = aval & literal;
                    4: result = aval | literal;
                    6: result = aval & ~literal;
                    7: result = aval ^ literal;
                    5: result = literal;
                    default: bad_data = 1;
                endcase
            end
            default: bad_data = 1;
        endcase
        // POLY broadcasts zero and coefficients to the CFPA without
        // overwriting the table pointer held in W4. W0 accumulates.
        if (fp_poly && upc==11'h481) dest=32;
        if (fp_poly && upc==11'h483) dest=33;
        if (fp_poly && (upc==11'h394 || upc==11'h392)) write_reg=0;
        bad_misc = misc == 5'h14; // SET.REEXECUTE needs instruction recovery
    end
    // A final DEC.NEXT may share a cycle with a store or flag update.
    // Retire it once, then park at IE.IID.STALL for an unknown next opcode.
    assign invalid_op = !reset && (illegal || (decode && need_bytes && bad_fetch) || bad_case || bad_data || bad_misc ||
                          (decode && (!prefetch || (bad_decode && !gather && upc == 11'h7fe))));

    wire rejected_pte = (spte || ppte) && mem_valid && mem_ready &&
                        (!mem_rdata[31] || mem_rdata[30:27] < 2);
    wire bad_pte = rejected_pte && !recoverable;
    assign unsupported = invalid_op || bad_pte;
    assign retired = !reset && !stall;
    assign ipr_write = retired && write_ipr;
    // A hardware interrupt latch coalesces requests while IPL is raised.
    // On a wall-clocked board retain elapsed periods during long stalls.
    // Count a vector once, even if its handler also clears ICCS.INT.
    wire write_iccs = ipr_write && ipr==8;
    wire clock_vector = vector_cycle && accepted_ipl==22;
    always @(posedge clk) begin
        if (reset) clock_enable <= 0;
        else if (write_iccs) clock_enable <= aval[6];
        if (reset || (write_iccs && !aval[6])) clock_pending <= 0;
        else if (CLOCK_CATCHUP) begin
            case ({clock_tick && clock_enable,clock_vector})
                2'b10: if (!(&clock_pending)) clock_pending <= clock_pending+1'b1;
                2'b01: if (|clock_pending) clock_pending <= clock_pending-1'b1;
                default: ;
            endcase
        end else if (write_iccs && aval[7]) clock_pending <= 0;
        else if (clock_tick && clock_enable) clock_pending <= 1;
        else if (clock_vector) clock_pending <= 0;
    end
    assign clear_buffers = retired && misc == 4;
    assign clear_mmgt_td = retired && misc == 5'h15;
    assign clear_state54 = retired && format == 0 && b == 1;
    assign zap_tb = retired && format == 0 && fn == 1;
    assign map_jizj = retired && misc == 5'h1d;

    wire compare = format == 3 && fn == 24;
    wire byte_cc = mib[32] && (format == 1 || format == 3) && dl == 0;
    wire word_cc = mib[32] && (format == 1 || format == 3) && dl == 1;
    wire [31:0] mask = byte_cc ? 32'hff : word_cc ? 32'hffff : 32'hffffffff;
    wire [31:0] lhs = (compare ? bval : aval) & mask;
    wire [31:0] rhs = (compare ? aval : bval) & mask;
    wire [31:0] sign_offset = (mask >> 1) + 1;
    wire negative = |(result & sign_offset);
    wire overflow = format == 3 && (
        ((fn == 20 || fn == 24 || fn == 5) && |((lhs ^ rhs) & (lhs ^ result) & sign_offset)) ||
        ((fn == 0 || fn == 2) && |(~(lhs ^ rhs) & (lhs ^ result) & sign_offset)) ||
        (fn == 25 && lhs == sign_offset - 1) ||
        (fn == 3 && lhs == sign_offset) || (fn == 26 && rhs == sign_offset));
    wire zero = (result & mask) == 0 && (misc != 5'h1a || (mib[24] ? alu_nzv[1] : psl[2]));
    wire [2:0] nzv = {negative,zero,overflow};
    // Interlocked queues use JIZJ for Z and set C only on a busy
    // secondary interlock. Removal also sets V on the busy path.
    wire queue_op = opcode[7:2] == 6'h17;
    // Use the selected operand width for carry and borrow, including
    // a carry-in when the truncated result equals the first operand.
    wire carry = format != 3 ? psl[0] :
                 fn == 0 || fn == 2 ? (result & mask) < lhs ||
                    (fn == 2 && psl[0] && (result & mask) == lhs) :
                 fn == 20 || fn == 5 ? lhs < rhs || (fn == 5 && psl[0] && lhs == rhs) :
                 fn == 25 ? lhs == mask : fn == 3 ? lhs == 0 :
                 fn == 26 ? rhs != 0 : psl[0];
    // The shared pass-A operation preserves carry for MOV, but the
    // integer TST instructions clear both overflow and carry.
    wire integer_test=opcode==8'h95 || opcode==8'hb5 || opcode==8'hd5;
    wire [3:0] flags = (integer_test || opcode==8'h0a) && format==3 && fn==10 ? {negative,zero,2'b0} :
                       fp_poly && upc==11'h056 ? {negative,zero,2'b0} :
                       queue_op ? (misc == 5'h1d ? 4'b0001 :
                                   misc == 5'h1e ? 4'b0011 : {1'b0,zero,2'b0}) :
                       map_jizj ? {(lhs ^ sign_offset) < (rhs ^ sign_offset),
                                   lhs == rhs, 1'b0, lhs < rhs}
                                : {nzv,carry};

    wire loop_taken = (fp_acb && psl[1]) || (opcode == 8'hf2 && alu_nzv[2] != alu_nzv[0]) ||
                      (opcode >= 8'he2 && opcode <= 8'he5 && branch_condition) ||
                      (opcode == 8'hf4 && !psl[3]) ||
                      (opcode == 8'hf5 && !psl[2] && psl[3] == psl[1]) ||
                      ((opcode == 8'hf3 || opcode == 8'hf1 || opcode == 8'h9d || opcode == 8'h3d) && (alu_nzv[1] || alu_nzv[2] != alu_nzv[0]));
    // LOAD.V&PC and taken conditional branches discard queued bytes.
    // The external fetch window must follow the same retirement edge.
    wire redirect = misc==5'h16 || take_branch || (misc==5'h19 && loop_taken);
    assign flush_fetch = retired && redirect;

    assign bad_fetch = queued_fetch && consumed > queue_count;
    always @(posedge clk) begin
        if (reset || fault_trap || (retired && (event_dispatch || (decode && fetch_ready)))) begin
            prefix_count <= 0;
            prefix_bytes <= 0;
        end else if (request && gather && !preflight && !more_bytes && !miss) begin
            prefix_count <= -pc[2:0];
            prefix_bytes <= instruction[39:0] & (40'hffffffffff >> ((pc[2:0]-3'd3)*8));
        end
    end
    always @(posedge clk) begin
        if (reset || fault_trap) begin
            checked_first <= 0;
            byte_index <= 0;
        end else if (preflight && !miss && !hold && !unsupported) begin
            first_pfn <= physical[29:9];
            checked_first <= 1;
        end else if (split && mem_valid && mem_ready) begin
            if (more_bytes) begin
                read_prefix[byte_index*8 +: 8] <= mem_rdata[7:0];
                byte_index <= byte_index + 1'b1;
            end else begin
                checked_first <= 0;
                byte_index <= 0;
            end
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            in_exception <= 0;
            stack_abort <= 0;
            rlog_depth <= 0;
            denied <= 0;
            mm_status <= 0;
            fault_write <= 0;
            fault_fetch <= 0;
            probe_status <= 7;
            backup_pc <= 0;
        end else if (fault_trap) begin
            denied <= 0;
            fault_write <= !fetch_fault && write_intent;
            fault_fetch <= 0;
            // LOAD.ID can fetch a trailing displacement after the I-box
            // has returned to IID. Restart the whole instruction on a
            // page fault, retaining its PC and register undo log.
            if (fetch_fault && iid && !load_id) begin
                backup_pc <= pc;
                rlog_depth <= 0;
            end
            if (protection_fault || (fetch_fault && fetch_hit)) mm_status <= 0;
        end else if (miss) begin
            fault_fetch <= fetching;
            fault_write <= data_miss && write_intent;
            fault_mode <= access_mode;
        end else if (retired) begin
            if (upc == 11'h0d9) begin
                // MM.ERROR.EXIT arms the next retry with the DEC status.
                mm_status <= aval[2:0];
                denied <= 1;
            end
            // TBCHK uses PROBE.NOACCHK while MMGT.TD suppresses fills.
            if (upc == 11'h5f2) probe_status <= data_hit ? 7 : 5;
            if (probe) begin
                fault_write <= write_intent;
                if (!denied) mm_status <= 0;
                probe_status <= !mapen ? 7 : denied ? mm_status :
                                (b[3] ? writable : readable) ? 7 : 0;
                denied <= 0;
            end
            if (rejected_pte && !(spte && ppte_miss)) begin
                denied <= 1;
                // Access checks precede the valid-bit check. A write to
                // a read-only invalid page takes ACV, not TNV.
                mm_status <= permitted(mem_rdata[30:27],fault_mode,fault_write) ? 4 : 0;
            end
            // An interrupt can win IID dispatch between a rejected text
            // PTE and its retry. Discard that speculative denial before an
            // ISP translation can relabel it as a data fault. REI retries PC.
            if (event_dispatch && fault_fetch) begin
                denied <= 0;
                fault_fetch <= 0;
            end
            if (event_dispatch || (decode && iid && fetch_ready && !load_id && !bad_decode)) begin
                backup_pc <= pc;
                rlog_depth <= 0;
            end else if (misc == 5'h1c) begin
                rlog <= {rlog[34:0],format != 3 || fn == 0,format == 3 ? dl : 2'd2,rn};
                rlog_depth <= rlog_depth + 1'b1;
            end else if (format == 1 && fn == 31 && b == 4 && rlog_depth != 0) begin
                rlog <= {7'b0,rlog[41:7]};
                rlog_depth <= rlog_depth - 1'b1;
            end
            if (upc == 11'h3c8 || upc == 11'h34c || upc == 11'h5dc) in_exception <= 1;
            if (upc == 11'h106 || upc == 11'h24b) stack_abort <= 1;
            if (clear_state54) begin
                in_exception <= 0;
                stack_abort <= 0;
            end
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            prev_valid <= 0;
            sys_valid <= 0;
            prior_valid <= 0;
            proc_valid <= 0;
            fetching <= 0;
            ppte_miss <= 0;
        end else if (miss) begin
            fetching <= 0;
            fault_va <= data_miss ? operand_va : fetch_va;
            if (modify_trap) begin
                if (data_prior) prior_valid <= 0;
                else if (data_prev) prev_valid <= 0;
                else if (operand_va[31]) sys_valid <= 0;
                else proc_valid <= 0;
            end
            saved_vap <= vap;
            ppte_miss <= 0;
        end else begin
            if (fault_trap) fetching <= 0;
            if (!fp_wait && request && mapen && (!fetch_hit || !fetch_access) && !fetch_fault && !unsupported && !preflight && !more_bytes) fetching <= 1;
            if (retired && format == 0 && fn == 17 && upc != 11'h122) begin
                if (prev_tag == va_base[31:9]) prev_valid <= 0;
                if (sys_tag == va_base[31:9]) sys_valid <= 0;
                if (prior_tag == va_base[31:9]) prior_valid <= 0;
                if (proc_tag == va_base[31:9]) proc_valid <= 0;
            end
            if (zap_tb) begin
                prior_valid <= 0;
                prev_valid <= 0;
                sys_valid <= 0;
                proc_valid <= 0;
            end
            if (retired && spte && !rejected_pte) begin
                prev_valid <= sys_valid;
                prev_tag <= sys_tag;
                prev_pfn <= sys_pfn;
                prev_modified <= sys_modified;
                prev_prot <= sys_prot;
                sys_valid <= 1;
                sys_tag <= status_va[31:9];
                sys_pfn <= mem_rdata[20:0];
                sys_modified <= mem_rdata[26];
                sys_prot <= mem_rdata[30:27];
            end
            if (retired && upc == 11'h3ae) ppte_miss <= !ppte_hit;
            if (retired && ppte) begin
                ppte_miss <= !ppte_hit;
                if (ppte_hit && !rejected_pte) begin
                    prior_valid <= proc_valid;
                    prior_tag <= proc_tag;
                    prior_pfn <= proc_pfn;
                    prior_prot <= proc_prot;
                    prior_modified <= proc_modified;
                    proc_valid <= 1;
                    proc_tag <= fault_va[31:9];
                    proc_pfn <= mem_rdata[20:0];
                    proc_modified <= mem_rdata[26];
                    proc_prot <= mem_rdata[30:27];
                end
            end
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            queue_count <= 0;
            probe_mode <= 0;
            p0lr <= 0;
            slr <= 0;
            accepted_ipl <= 0;
            dl_override <= 0;
            state_bits <= 0;
            rn_active <= 0;
            restore_pending <= 0;
            rf[PC] <= 0;
            rf[PSL] <= 0;
            rf[SP] <= 0;
            rf[ISP] <= 0;
            mapen <= 0;
            prefetch <= 0;
            viba <= 0;
        end else if (parity_error) begin
            vap <= start_va + 4;
        end else if (fault_trap) begin
            va_base <= fetch_fault ? fetch_va : fault_address;
            // STRING.PACK needs the original opcode, move width and direction.
            if (!state_bits[3]) begin
                dl_override <= 0;
                state_bits <= 0;
            end
            rn_active <= 0;
        end else if (retired) begin
            if (upc == 11'h24b || upc == 11'h3c8 || upc == 11'h5dc || upc == 11'h7ed) rf[PC] <= backup_pc;
            // FIELD.RMODE temporarily reads the previous specifier's GPR
            // pair. MXPS0[RN] takes effect after the second register read.
            restore_pending <= format == 1 && fn == 30 && b == 12 && upc != 11'h293;
            if (restore_pending || decode) rn_active <= 0;
            if (upc == 11'h293) begin
                rn_active <= 1;
                override_rn <= aval[3:0];
            end else if (misc == 5'h17) begin
                rn_active <= 1;
                override_rn <= old_rn;
            end else if (misc == 8) begin
                rn_active <= 1;
                override_rn <= 0;
            end else if (misc == 9 && !decode) begin
                rn_active <= 1;
                override_rn <= (rn_active ? override_rn : rn) - 1'b1;
            end else if ((misc == 10 || (misc == 11 && dl == 3)) && !decode) begin
                rn_active <= 1;
                override_rn <= (rn_active ? override_rn : rn) + 1'b1;
            end
            if (take_irq) accepted_ipl <= pending_ipl;
            prior_sc <= rf[SC][5:0];
            if (write_reg) begin
                if (dest == 38 && format == 2 && fn == 7) rf[dest] <= result & 32'hfffffffc;
                else if (dest < 16 && (format == 3 || fp_data) && byte_cc)
                    rf[dest][7:0] <= result[7:0];
                else if (dest < 16 && (format == 3 || fp_data) && word_cc)
                    rf[dest][15:0] <= result[15:0];
                else if (dest >= 32 && dest <= SC && format == 3) rf[dest] <= result & mask;
                else rf[dest] <= result;
            end
            if (divide_step) rf[Q] <= {rf[Q][30:0],~partial[31]};
            if (format == 3 && fn == 13) rf[Q] <= {product_sum[0],rf[Q][31:1]};
            if (misc == 1 || (format == 3 && dst == 3 && b == 12)) va_base <= result;
            if (memory) vap <= start_va + 4;
            if (clear_mmgt_td && (spte || ppte || upc == 11'h07e || upc == 11'h0d9)) vap <= saved_vap;
            if (misc == 2 || (write_reg && dest == 45)) vap <= result;
            if (format == 0 && b == 2) state_bits[3] <= 1;
            if (misc == 17) state_bits[0] <= 1;
            if (misc == 3) rf[SC] <= result;
            if (decode) dl_override <= 0;
            else if (misc >= 12 && misc <= 15) begin
                dl_override <= 1;
                micro_dl <= misc[1:0];
            end
            if (misc == 16) state_bits <= 0;
            if (misc == 18) state_bits[1] <= 1;
            if (misc == 19) state_bits[2] <= 1;
            // Initial Instruction Decode clears E-box STATE<3:0>.
            if (decode && iid && !load_id) state_bits <= 0;
            if (mib[24]) begin
                alu_nzv <= divide_step ? {partial[31],partial==0,1'b0} : nzv;
                // FIELD.RMODE uses the no-borrow carry from subtracting
                // K[2F] to recognize auto-modifying specifiers 70..9E.
                alu_carry <= format[2] && mib[37:35]==0 ? aval >= literal :
                             format[2] && mib[37:35]==1 ? literal >= aval :
                             divide_step ? ~partial[31] : (fn == 20 && aval >= bval) || (fn == 24 && bval >= aval);
            end
            if (mib[25]) rf[PSL][3:0] <= fp_data ? fp_cc : flags;
            if (write_ipr && ipr == 15) probe_mode <= aval[1:0];
            if (write_ipr && ipr == 4'hd) mapen <= aval[0];
            if (misc == 6) begin
                prefetch <= 0;
                queued <= instruction;
                queued_mapen <= mapen;
                queue_count <= fetch_ready ? 6 : 0;
            end else if (decode && fetch_ready && !bad_decode && queue_count != 0) begin
                queued <= queued >> {consumed,3'b000};
                queue_count <= consumed < queue_count ? queue_count - consumed : 0;
            end
            if (format == 1 && fn == 29 && b[3]) begin
                if (b == 9) p0lr <= aval;
                if (b == 10) p1lr <= aval;
                if (b == 12) slr <= aval;
            end
            if (misc == 5 || misc == 7) prefetch <= 1;
            if (redirect) begin
                queue_count <= 0;
                viba <= result;
                rf[PC] <= result;
            end
            if (decode && fetch_ready && !bad_decode && consumed != 0)
                rf[PC] <= pc + {29'b0,consumed};
        end
    end
endmodule
