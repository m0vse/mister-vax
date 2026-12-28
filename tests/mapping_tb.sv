module mapping_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address, wbus;
    wire [3:0] lanes;
    wire [31:0] payload;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] data;
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE("build/init.hex")) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(data),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_lanes(lanes), .memory_write_data(payload),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error),
        .unsupported(unsupported), .wbus(wbus));
    // The physical instruction stream contains no JMP at PC 7.
    // After MAPEN the byte there must come from a different frame.
    integer stores, n, walks, fills, fetches, misses;
    reg [31:0] held;
    bit fetch_movw, fetch_movreg, fetch_move, fetch_cmp, fetch_bit, fetch_tst, fetch_cc;
    bit push_flags, fetch_bsbw, fetch_jsb, fetch_call, xb_invalid, xb_length, fetch_fault, fetch_denied;
    bit ediv_probe, ediv_denied, last_byte, saved_acv;
    bit moval_evict, evicted;
    bit second_fault, second_length, pop_fault, pop_invalid, rewound;
    bit read_fault, modify_fault, invalid_page, length_fault;
    integer fault_walks;
    reg [31:0] fault_va;
    reg [31:0] fault_vector, fault_code;
    bit pt_length, pt_denied, pt_fault;
    wire dirty_system_page=$test$plusargs("modified_spte");
    always @* case(memory_address)
        0: data='h44440000;
        4: data='hff3801da;
        8: data='hffffffff;
        'h102c: data=pt_denied ? 0 : 'h18000020;
        'h1008: data=dirty_system_page ? 'h9c000020 : 'h98000020; // SPTE for P0BR = 80000400
        'h4000: data='h90000030; // P0 page zero
        // JMP @#80000A01, then MOVL (R0),R1 in a system frame.
        'h6004: data='h17ffffff;
        'h6008: data='h000a019f;
        'h600c: data='hffffff80;
        'h1014: data='h98000040;
        'h8000: data='h5160d0ff;
        'h8004: data='hf06251d0; // MOVL R1,(R2)
        // INSV R1,#3,#5,@0(R3)[R4] then MOVL. Base + index points
        // to byte 1 of the longword, even though the CMI beat is aligned.
        'h8008: data='h44050351;
        'h800c: data='h65d000b3; // MOVL (R5),(R6), then HALT
        // MOVL #1,R2 then PUSHL R1 at the very end of the XB word.
        // EDIV #10,R10,AP,(R9) probes the remainder before writing AP.
        'h8010: data=ediv_probe ? 'h5a0a7b66 : pop_fault ? 'h1706ba66 : push_flags ? 'hd002ba66 : fetch_bsbw ? 'h3002ba66 : fetch_jsb ? 'h1602ba66 : 'h1702ba66;
        'h8014: data=ediv_probe ? 'h0000695c : (fetch_cmp || fetch_bit) ? 'h0011fc9f : push_flags ? 'h51dd5201 : fetch_bsbw ? 'h000007e7 : 'h0011fd9f;
        'h8018: data=push_flags ? 0 : 'hffffff80;
        // MOVL #12345678,R2 with the immediate split at 80001200.
        'h1020: data=fetch_denied ? 'h80000090 : fetch_fault ? 'h10000090 : 'h90000090;
        'h1024: data=xb_invalid ? 'h100000a0 : 'h900000a0;
        // End MOVW R1,(R2) or MOVW R1,R8 exactly at the page boundary.
        // CMPB #59,R8 then a two-byte branch straddling the page.
        // The branch must restart at 11FF with the compare's Z set.
        // BITB #1,R8 uses CCOP2. TSTB R8 uses the last two bytes
        // before the branch and must preserve the signed byte result.
        'h121fc: data=fetch_cmp ? 'h12583b91 : fetch_bit ? 'h12580193 :
                      fetch_tst ? 'h12589500 : fetch_movw ? 'h6251b000 : fetch_movreg ? 'h5851b000 : 'h788fd000;
        'h14000: data='h52123456;
        // MOVL (R7),R8 at 80001204. Only its first byte belongs to
        // the instruction page. A nested miss must not lose that byte.
        // MOVL R8,(R9) stores the assembled value through P0.
        // Fault the final MOVL R8,(R9), MOVL (R9),R8 or ADDL2 R8,(R9).
        // MOVAL @0(R7),R8 reads the pointer across the P0 page boundary.
        'h61fc: data='h78aaaaaa;
        'h1a000: data='hbb123456;
        'h14004: data=moval_evict ? 'h5800b7de : modify_fault ? 'hc05867d0 : 'hd05867d0;
        'h14008: data=moval_evict ? 0 : read_fault ? 'h00005869 : 'h00006958;
        'h4004: data=invalid_page ? 'h68000000 : 'h900000d0;
        'h1a008: data=0;
        'h141fc: data='h78aaaaaa;
        'h1028: data=second_fault ? 'h100000c0 : 'h900000c0;
        'h16000: data=0;
        'h18000: data='hbb123456;
        'h101c: data=ediv_denied ? 'h800000b0 : ediv_probe ? 'h940000b0 : pop_invalid ? 'h10000000 : 0;
        'h220,'h224: data='h80000a00;
        'he1ec,'he1f0,'he1f4,'he1f8: data=0;
        'he1fc: data='hdeadcafe;
        'ha030: data='h66554433;
        'ha034: data='haa998877;
        'hc008: data=0;
        'ha028: data='h80000c07;
        'h1018: data='hb0000070;
        'he008: data='haabbccdd;
        'h1010: data='h90000060;
        'hc004: data=0;
        'h100c: data='h90000050;
        'ha024: data='h12345678;
        default: data='hx;
    endcase
    reg [31:0] expected_read[0:21], expected_fetch[0:22];
    reg [67:0] expected_write[0:10];
    reg [3:0] expected_trap[0:12];
    initial begin
        moval_evict=$test$plusargs("moval_evict");
        ediv_denied=$test$plusargs("ediv_denied");
        ediv_probe=ediv_denied || $test$plusargs("ediv_probe");
        pop_invalid=$test$plusargs("pop_invalid");
        pop_fault=pop_invalid || $test$plusargs("pop_denied");
        push_flags=$test$plusargs("push_flags");
        fetch_cmp=$test$plusargs("fetch_cmp");
        fetch_tst=$test$plusargs("fetch_tst");
        fetch_bit=$test$plusargs("fetch_bit");
        fetch_cc=fetch_cmp || fetch_tst || fetch_bit;
        fetch_movw=$test$plusargs("fetch_movw");
        fetch_movreg=$test$plusargs("fetch_movreg");
        fetch_move=fetch_movw || fetch_movreg;
        fetch_jsb=$test$plusargs("fetch_jsb");
        fetch_bsbw=$test$plusargs("fetch_bsbw");
        fetch_call=fetch_jsb || fetch_bsbw;
        fetch_denied=$test$plusargs("fetch_denied");
        fetch_fault=fetch_call || fetch_denied || $test$plusargs("fetch_invalid");
        xb_length=$test$plusargs("xb_length");
        xb_invalid=fetch_cc || fetch_move || xb_length || $test$plusargs("xb_invalid");
        second_length=$test$plusargs("second_length");
        second_fault=second_length || $test$plusargs("second_invalid");
        read_fault=second_fault || $test$plusargs("read_fault");
        modify_fault=$test$plusargs("modify_fault");
        pt_length=$test$plusargs("pt_length");
        pt_denied=$test$plusargs("pt_denied");
        pt_fault=pt_length || pt_denied || $test$plusargs("pt_invalid");
        fault_va=$test$plusargs("reserved_va") ? 32'hfffffff0 : 32'h208;
        // The process stack grows down. Reject the page just below P1LR.
        if($test$plusargs("p1_length")) fault_va='h7ffefe10;
        length_fault=$test$plusargs("length_fault") || $test$plusargs("reserved_va") || $test$plusargs("p1_length");
        // P0BR + 4*(90008 >> 9) = 80001600. System VPN 11
        // is outside SLR 11 and inside SLR 12.
        if(pt_fault) fault_va='h90008;
        invalid_page=pt_fault || length_fault || $test$plusargs("invalid_pte") || read_fault || modify_fault;
        fault_code={29'd0,!read_fault,pt_fault,length_fault || pt_length};
        fault_vector=(length_fault || pt_denied || pt_length) ? 'h220 : 'h224;
        fault_walks=(length_fault || pt_length) ? 19 : modify_fault && !pt_denied ? 21 : 20;
        {expected_trap[0],expected_trap[1],expected_trap[2],expected_trap[3],
         expected_trap[4],expected_trap[5],expected_trap[6],expected_trap[7]}=32'h99abab15;
        expected_trap[8]=9; expected_trap[9]=2;
        expected_trap[12]=11;
        expected_read[19]=pt_fault ? 'h102c : 'h4004; expected_read[20]='h1008;
        expected_write[6]={4'hf,32'h4004,32'h940000d0};
        expected_write[7]={4'hf,32'h1a008,32'h12345678};
        if(read_fault || modify_fault) expected_trap[12]=10;
        if(invalid_page) begin
            // IE.READ.TNV sends modify reads back through MM.WRITE.TBMISS.
            if(modify_fault && fault_walks==21) expected_read[20]=expected_read[19];
            expected_read[fault_walks]=fault_vector;
            expected_write[6]={4'hf,32'he1fc,32'h0};
            expected_write[7]={4'hf,32'he1f8,32'h80001207};
            expected_write[8]={4'hf,32'he1f4,fault_va};
            expected_write[9]={4'hf,32'he1f0,fault_code};
        end
        expected_fetch[22]='h14008;
        expected_trap[10]=1; expected_trap[11]=10;
        expected_read[16]='h141fc; expected_read[17]='h1028; expected_read[18]='h18000;
        expected_fetch[20]='h14004; expected_fetch[21]='h14008;
        expected_read[14]='h1020; expected_read[15]='h1024;
        expected_fetch[15]='h8018; expected_fetch[16]='h121fc;
        expected_fetch[17]='h121fc; expected_fetch[18]='h14000; expected_fetch[19]='h14004;
        expected_read[0]='h1008; expected_read[1]='h4000;
        expected_read[2]='h1014; expected_read[3]='h100c;
        expected_read[4]='ha024; expected_read[5]='h1010;
        expected_read[6]='ha028; expected_read[7]='h1018;
        expected_read[8]='he008; expected_read[9]='h1018;
        expected_read[10]='ha030; expected_read[11]='ha034;
        expected_read[12]='h101c; expected_read[13]='he1fc;
        if(moval_evict) begin
            expected_read[16]='h61fc; expected_read[17]='h4004; expected_read[18]='h1a000;
        end
        expected_fetch[14]='h8014;
        expected_write[0]={4'hf,32'h1010,32'h94000060};
        expected_write[1]={4'hf,32'hc004,32'h12345678};
        expected_write[2]={4'hf,32'h1018,32'hb4000070};
        expected_write[3]={4'hf,32'he008,32'haabbc4dd};
        expected_write[4]={4'he,32'hc004,32'h66554400};
        expected_write[5]={4'h1,32'hc008,32'h00000077};
        if(fetch_fault || xb_invalid) begin
            // MM.MIC pp.981–982,994. The trailing probe is PC+4.
            // Both cases save the start of the instruction for REI.
            fault_walks=(fetch_fault || xb_length) ? 15 : 16;
            fault_code=xb_length ? 1 : 0;
            fault_vector=(fetch_denied || xb_length) ? 'h220 : 'h224;
            fault_va=fetch_fault ? 'h800011fd : 'h80001203;
            expected_read[fault_walks]=fault_vector;
            expected_write[6]={4'hf,32'he1fc,32'h0};
            expected_write[7]={4'hf,32'he1f8,32'h800011fd};
            expected_write[8]={4'hf,32'he1f4,fault_va};
            expected_write[9]={4'hf,32'he1f0,fault_code};
        end
        if(fetch_cc) begin
            expected_trap[9]=9;
            expected_write[6]={4'hf,32'he1fc,fetch_tst ? 32'h8 : 32'h4};
            expected_write[7]={4'hf,32'he1f8,32'h800011ff};
        end
        if(fetch_move) begin
            // INTLOG.MIC p.210. The following opcode is missing. Save
            // its PC and the completed MOVW flags in the fault frame.
            fault_va='h80001200;
            expected_trap[9]=9;
            if(fetch_movw) expected_write[6]={4'h3,32'hc004,32'hdeadcafe};
            expected_write[6+fetch_movw]={4'hf,32'he1fc,32'h8};
            expected_write[7+fetch_movw]={4'hf,32'he1f8,fault_va};
            expected_write[8+fetch_movw]={4'hf,32'he1f4,fault_va};
            expected_write[9+fetch_movw]={4'hf,32'he1f0,fault_code};
        end
        if(second_fault) begin
            // MOVL (R7),R8 reads one byte from page 9, then faults on
            // page 10. MM.MIC p.983 restores the original unaligned VA.
            fault_walks=second_length ? 17 : 18;
            fault_code=second_length ? 1 : 0;
            fault_vector=second_length ? 'h220 : 'h224;
            // IE.PACK.DONE uses MM.TEMP3 (p.962), which retains
            // the failing second address even after VA is rewound.
            fault_va='h80001403;
            expected_read[fault_walks]=fault_vector;
            expected_write[7]={4'hf,32'he1f8,32'h80001204};
            expected_write[8]={4'hf,32'he1f4,fault_va};
            expected_write[9]={4'hf,32'he1f0,fault_code};
        end
        if(pop_fault) begin
            // POPR #6 requires two longwords. The exact probe is now
            // on the guard page. Reject it before restoring R1 or R2.
            fault_vector=pop_invalid ? 'h224 : 'h220;
            fault_va='h80000e02;
            expected_read[13]='h101c; expected_read[14]=fault_vector;
            expected_write[6]={4'hf,32'he1f8,32'h0};
            expected_write[7]={4'hf,32'he1f4,32'h80000a11};
            expected_write[8]={4'hf,32'he1f0,fault_va};
            expected_write[9]={4'hf,32'he1ec,32'h0};
        end
        if(fetch_call) begin
            // CMT098 pp.476,479. BSBW or JSB at 80000A13
            // pushes the return PC before the target fetch faults.
            expected_write[6]={4'hf,32'he1fc,fetch_bsbw ? 32'h80000a16 : 32'h80000a19};
            expected_write[7]={4'hf,32'he1f8,32'h0};
            expected_write[8]={4'hf,32'he1f4,32'h800011fd};
            expected_write[9]={4'hf,32'he1f0,fault_va};
            expected_write[10]={4'hf,32'he1ec,fault_code};
        end
        if(ediv_denied) begin
            expected_read[13]='h220;
            expected_write[6]={4'hf,32'he1f8,32'h0};
            expected_write[7]={4'hf,32'he1f4,32'h80000a11};
            expected_write[8]={4'hf,32'he1f0,32'h80000e01};
            expected_write[9]={4'hf,32'he1ec,32'h4};
        end else if(ediv_probe) begin
            expected_write[6]={4'hf,32'h16000,32'h3};
            expected_fetch[15]='h8014;
        end
        if(push_flags) expected_write[6]={4'hf,32'he1fc,32'hdeadcafe};
        expected_fetch[0]='h6004; expected_fetch[1]='h6008; expected_fetch[2]='h600c;
        expected_fetch[3]='h8000; expected_fetch[4]='h8000;
        // With WRITE.NOTREG retired before the XB miss, the data
        // translation for MOVL R1,(R2) precedes the fetch at 8008.
        expected_fetch[5]='h8004;
        expected_fetch[6]='h8004; expected_fetch[7]='h8008;
        expected_fetch[8]='h800c; expected_fetch[9]='h800c; expected_fetch[10]='h800c;
        expected_fetch[11]='h8010; expected_fetch[12]='h8010; expected_fetch[13]='h8010;
    end
    always @(posedge clk) if(!reset) begin
        if(commit && address=='hcb2 && cpu.va!==(pop_fault ? fault_va : 'h80000dfe))
            $fatal(1,"incorrect exact stack probe %h STEPC %h",cpu.va,cpu.step_count);
        // Model eviction after READ.SECOND. MM.UA.READ has both beats
        // and the suppressed IRDX retry must not ask for the first tag.
        if(moval_evict && commit && address=='h1520 && pc=='h80001207) begin
            if(evicted || cpu.va!=='h203) $fatal(1,"unexpected split retry");
            cpu.translations.bank[0].ram[0]<=40'h8000700000;
            cpu.translations.bank[1].ram[0]<=40'h8000700000;
            evicted<=1;
        end
        if(cpu.trap) begin
            if(cpu.vector_bits!==expected_trap[misses]) $fatal(1,"unexpected microtrap %h",cpu.vector_bits);
            misses<=misses+1;
        end
        if(cpu.tb_write) begin
            // Only the first PTE load may choose a replacement group.
            // When updating M the prior clean translation must be hit.
            if(fills==6 && (cpu.hits===0 || cpu.update!==cpu.hits || &cpu.hits))
                $fatal(1,"modified PTE hit %b write %b",cpu.hits,cpu.update);
            fills<=fills+1;
        end
        if(memory_request) begin
            if((^data)===1'bx || (delay_count!=0 && held!==memory_address))
                $fatal(1,"bad transfer %h at %h",memory_address,address);
            held<=memory_address;
            delay_count<=memory_ready ? 0 : delay_count+1'b1;
            if(memory_ready && memory_write) begin
                if({lanes,memory_address,payload}!==expected_write[stores])
                    $fatal(1,"store %d address %h data %h",stores,memory_address,payload);
                stores<=stores+1;
            end else if(memory_ready && !cpu.prefetch) begin
                if(memory_address!==expected_read[walks])
                    $fatal(1,"wrong page walk address %h",memory_address);
                walks<=walks+1;
            end
            if(memory_ready && cpu.translated_fetch && cpu.prefetch) begin
                // The data miss handler flushes XB at PC 80000A03.
                // The retried instruction must refetch the same longword.
                if(memory_address!==expected_fetch[fetches])
                    $fatal(1,"mapped fetch %h index %d",memory_address,fetches);
                fetches<=fetches+1;
            end
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    initial begin
        stores=0; walks=0; fills=0; fetches=0; misses=0;
        tick(); reset=0;
        for(n=0;n<256;n=n+1) begin
            cpu.translations.bank[0].ram[n]=40'h8000700000;
            cpu.translations.bank[1].ram[n]=40'h8000700000;
        end
        if(fetch_cc) cpu.scratch[32]=fetch_cmp ? 'h3b : 'h80;
        if(fetch_movreg) cpu.scratch[32]='hface1234;
        cpu.scratch[29]='h80000631; cpu.scratch[30]='h80000805;
        cpu.scratch[27]='h80000628; cpu.scratch[28]=2;
        cpu.scratch[26]='h80000804;
        cpu.scratch[24]='h80000624;
        cpu.scratch[48]='h80000400; cpu.scratch[49]=pt_fault ? 'h481 : length_fault ? 1 : 2; cpu.scratch[33]=fault_va;
        cpu.scratch[51]='h1fff80;
        cpu.scratch[52]='h1000; cpu.scratch[53]=(pt_fault && !pt_length) ? 12 : xb_length ? 9 : second_length ? 10 : 11; cpu.scratch[31]=moval_evict ? 'h1ff : 'h800013ff; cpu.scratch[38]='h80000dfc;
        cpu.scratch[14]='h200; cpu.scratch[12]=0;
        last_byte=0; saved_acv=0;
        if(ediv_probe) begin
            cpu.scratch[33]=ediv_denied ? 'h80000dfe : 'h80000e00;
            cpu.scratch[34]=123;
            cpu.scratch[35]=0;
            cpu.scratch[36]='hfeedface;
        end
        enter('h81e); tick(); enter('h817);
        for(n=0;n<850 && address!=='h310;n=n+1) begin
            if($test$plusargs("trace")) $display("%h pc %h va %h wb %h tb %b hit %b m %b",address,pc,cpu.va,wbus,cpu.tb_ready,cpu.hits,cpu.mme);
            if(ediv_probe && commit && address=='h179a) begin
                if(cpu.va!==(ediv_denied ? 'h80000e01 : 'h80000e03) || cpu.scratch[36]!=='hfeedface || stores!=6)
                    $fatal(1,"EDIV trailing probe VA %h AP %h stores %d",cpu.va,cpu.scratch[36],stores);
                last_byte=1;
            end
            if(ediv_denied && address=='hf5d) begin
                if(!last_byte || cpu.scratch[47]!=='h80000e01 || stores!=6 ||
                   cpu.scratch[36]!=='hfeedface || walks!=13)
                    $fatal(1,"EDIV ACV address %h AP %h stores %d walks %d",cpu.scratch[47],cpu.scratch[36],stores,walks);
                saved_acv=1;
            end
            if(ediv_denied && address=='hef4) begin
                if(!saved_acv || cpu.scratch[36]!=='hfeedface || cpu.scratch[38]!=='h80000dec ||
                   stores!=10 || walks!=14) $fatal(1,"incorrect EDIV ACV frame");
                $display("PASS EDIV denied second page saves trailing VA and suppresses both results");
                $finish;
            end
            if(commit && (address=='hfa5 || address=='hfa4) && wbus[3]!==read_fault)
                $fatal(1,"saved intent %h read %b",wbus,read_fault);
            if((fetch_fault || xb_invalid) && address=='hecd) begin
                if(cpu.va!==fault_vector || cpu.scratch[6]!==fault_va || cpu.scratch[11]!==fault_code ||
                   cpu.pcback!==(fetch_cc ? 'h80001201 : fetch_move ? 'h80001202 : 'h800011ff) ||
                   (!fetch_fault && cpu.mdr!==(fetch_move || fetch_cc ? 'h100000a0 : 'h800011fd)) ||
                   fills!=(fetch_fault ? 7 : 8) || stores!=((fetch_call || fetch_movw) ? 7 : 6) || walks!=fault_walks || misses!=(fetch_fault ? 9 : 10))
                    $fatal(1,"XB %h VA %h code %h PCBACK %h MDR %h fills %d writes %d walks %d misses %d",cpu.va,cpu.scratch[6],cpu.scratch[11],cpu.pcback,cpu.mdr,fills,stores,walks,misses);
            end
            if((fetch_fault || xb_invalid) && address=='hef4) begin
                if(stores!=((fetch_call || fetch_movw) ? 11 : 10) || walks!=fault_walks+1 ||
                   cpu.scratch[38]!==(fetch_call ? 'h80000dec : 'h80000df0) ||
                   cpu.scratch[5]!=='h80000a00 || fills!=(fetch_fault ? 7 : 8) || misses!=(fetch_fault ? 9 : 10))
                    $fatal(1,"XB fault frame SP %h vector %h writes %d",cpu.scratch[38],cpu.scratch[5],stores);
                if(fetch_movreg && cpu.scratch[32]!=='hfacecafe)
                    $fatal(1,"MOVW lost register destination %h",cpu.scratch[32]);
                if(fetch_cc) begin
                    if(cpu.scratch[32]!==(fetch_cmp ? 'h3b : 'h80))
                        $fatal(1,"split fetch changed R8");
                    $display("PASS %s flags saved before split BNEQ fetch fault",
                             fetch_cmp ? "CMPB" : fetch_bit ? "BITB" : "TSTB");
                end
                else if(fetch_move) $display("PASS MOVW memory=%b before next-page opcode fault",fetch_movw);
                else if(fetch_call) $display("PASS subroutine return PC preserved across the target fetch fault frame");
                else $display("PASS XB fault at %h, MOVL restart PC and frame for vector %h",fault_va,fault_vector);
                $finish;
            end
            if(pop_fault && address=='hef4) begin
                if(stores!=10 || walks!=15 || cpu.scratch[38]!=='h80000dec ||
                   cpu.scratch[25]!=='h12345678 || cpu.scratch[26]!=='h80000804)
                    $fatal(1,"POPR fault SP %h R1 %h R2 %h stores %d walks %d",cpu.scratch[38],cpu.scratch[25],cpu.scratch[26],stores,walks);
                $display("PASS POPR exact probe fault vector %h before register restore",fault_vector);
                $finish;
            end
            if(second_fault && commit && (address=='h3fc || address=='h3fe)) begin
                rewound=1;
                if(cpu.va!=='h800013ff || cpu.flow.stack_flag!==0 ||
                   address!==(second_length ? 'h3fe : 'h3fc))
                    $fatal(1,"READ.SECOND rollback at %h VA %h",address,cpu.va);
            end
            if(second_fault && address=='hecd) begin
                if(cpu.va!==fault_vector || cpu.scratch[6]!==fault_va || cpu.scratch[11]!==fault_code ||
                   !rewound || cpu.pcback!=='h80001206 || cpu.flow.stack_flag!==0 ||
                   fills!=9 || stores!=6 || walks!=fault_walks || misses!=12)
                    $fatal(1,"second read vector %h VA %h code %h PCBACK %h fills %d writes %d walks %d misses %d",cpu.va,cpu.scratch[6],cpu.scratch[11],cpu.pcback,fills,stores,walks,misses);
            end
            if(!second_fault && invalid_page && address=='hecd) begin
                if(cpu.va!==fault_vector || cpu.scratch[6]!==fault_va || cpu.scratch[11]!==fault_code ||
                   cpu.pcback!=='h80001209 || cpu.mdr!=='h12345678 ||
                   fills!=10 || stores!=6 || walks!=fault_walks || misses!=13)
                    $fatal(1,"fault vector %h VA %h code %h PCBACK %h MDR %h fills %d writes %d walks %d misses %d",cpu.va,cpu.scratch[6],cpu.scratch[11],cpu.pcback,cpu.mdr,fills,stores,walks,misses);
            end
            if(invalid_page && address=='hef4) begin
                if(stores!=10 || walks!=fault_walks+1 || cpu.scratch[38]!=='h80000df0 ||
                   cpu.scratch[5]!=='h80000a00 || fills!=(second_fault ? 9 : 10) || misses!=(second_fault ? 12 : 13))
                    $fatal(1,"fault frame %h vector %h writes %d",cpu.scratch[38],cpu.scratch[5],stores);
                $display("PASS mapped fault frame and suppressed writes, vector %h code %h",fault_vector,fault_code);
                $finish;
            end
            if(parity_error!==0 || unsupported!==0 || cpu.present!==1)
                $fatal(1,"mapping stopped at %h PC %h",address,pc);
            tick();
        end
        if(push_flags) begin
            if(address!=='h310 || pc!=='h80000a1a || stores!=7 || cpu.scratch[38]!=='h80000dfc || cpu.nzvc[3:1]!==3'b100)
                $fatal(1,"PUSHL deferred PC %h SP %h flags %h",pc,cpu.scratch[38],cpu.nzvc);
            $display("PASS mapped PUSHL flags survive deferred IRD1");
            $finish;
        end
        if(ediv_probe) begin
            if(ediv_denied || !last_byte || address!=='h310 || pc!=='h80000a18 || cpu.scratch[36]!==12 || stores!=7)
                $fatal(1,"EDIV probe handoff PC %h AP %h writes %d",pc,cpu.scratch[36],stores);
            $display("PASS mapped EDIV remainder probe and quotient writeback");
            $finish;
        end
        if(moval_evict) begin
            if(!evicted || address!=='h310 || pc!=='h8000120a || misses!=12 || fills!=10 ||
               stores!=6 || walks!=19 || fetches!=22 || cpu.scratch[32]!=='h12345678 || cpu.depth!==0)
                $fatal(1,"MOVAL retry PC %h R8 %h reads %d stores %d fetches %d",pc,cpu.scratch[32],walks,stores,fetches);
            $display("PASS MOVAL deferred split read survives first-page TB eviction");
            $finish;
        end
        if(pop_fault || fetch_fault || xb_invalid || invalid_page || address!=='h310 || pc!=='h8000120c || cpu.mme!==1 || misses!=13 || fills!=11 ||
           stores!=8 || walks!=(dirty_system_page ? 20 : 21) || fetches!=23 || cpu.scratch[32]!=='h12345678 || cpu.scratch[26]!=='h12345678 || cpu.depth!==0 || cpu.scratch[25]!=='hdeadcafe || cpu.scratch[38]!=='h80000e00)
            $fatal(1,"map %h PC %h miss %d fills %d walk %d fetch %d depth %d MDR %h",
                   address,pc,misses,fills,walks,fetches,cpu.depth,cpu.mdr);
        $display("PASS P0 M-bit writeback through read-only system page, M=%b",dirty_system_page);
        $display("PASS MOVL across discontiguous pages with a READ.SECOND TB miss");
        $display("PASS MAPEN, BUT XB miss, system and process PTE reads, translated JMP and MOVL read/write retries with M update");
        $display("PASS indexed deferred INSV into a translated, nonzero byte lane");
        $display("PASS mapped unaligned MOVL between nonidentity frames with split byte lanes");
        $display("PASS POPR exact probe below inaccessible page and restoration of R1 and SP");
        $display("PASS MSRC XB operand miss across noncontiguous pages with MOVL immediate retry");
        $finish;
    end
endmodule
