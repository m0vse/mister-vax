// Small programs executed from POWERUP against the assembled control store.
// The unsupported opcode 00 is a sentinel, never an instruction under test.
`timescale 1ns/1ps
module cvax_instruction_tb;
    reg clk=0, reset=1, ready=0, mem_ready=1;
    reg [95:0] stream;
    wire [31:0] pc, psl, va, fetch_address;
    wire [10:0] upc;
    wire request, unsupported, mem_valid, mem_write, retired;
    wire [1:0] mem_size;
    wire [47:0] instruction = stream >> (pc[3:0]*8);
    reg [31:0] left_data, right_data;
    integer reads;
    reg fault_test=0, invalid_page, read_only;
    reg [31:0] readonly_pte;
    wire [31:0] fault_data = va == 'h1a00 ? 'ha4000010 :
                             va == 'h1a04 ? (invalid_page ? 'h20000011 : read_only ? readonly_pte : 'h80000011) :
                             va == 'h1010 || va == 'h1020 || va == 'h1024 || va == 'h1040 ? 'h80000008 : 0;
    cvax_powerup dut(.clk(clk),.reset(reset),.hold(1'b0),.ready(ready),
        .instruction(instruction),.mem_ready(mem_ready),.mem_rdata(fault_test ? fault_data : reads ? right_data : left_data),
        .irq_level(5'd0),.irq_vector(10'd0),.pc(pc),.psl(psl),.upc(upc),
        .mem_valid(mem_valid),.mem_write(mem_write),.mem_size(mem_size),.va(va),.fetch_address(fetch_address),
        .request(request),.unsupported(unsupported),.retired(retired));
    task tick;
        begin
            #2 clk=1;
            #2 clk=0;
        end
    endtask
    task run(input [31:0] code, input integer bytes, input [31:0] r0,r1);
        integer n;
        begin
            stream={64'd0,code};
            reset=1; ready=0; mem_ready=1; reads=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            if (!request || pc !== 'h20040000) $fatal(1,"POWERUP");
            dut.rf[0]=r0;
            dut.rf[1]=r1;
            dut.rf[2]='hface0000;
            ready=1;
            #1;
            for(n=0;n<200 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (mem_write || mem_size !== 2 || va !== (reads ? r1 : r0))
                        $fatal(1,"read %0d VA=%h",reads,va);
                    mem_ready=0;
                    tick();
                    if (retired || !mem_valid || va !== (reads ? r1 : r0))
                        $fatal(1,"lost read during wait");
                    mem_ready=1;
                    tick();
                    reads=reads+1;
                end else tick();
            end
            if (pc !== 'h20040000+bytes || upc !== 'h7fe || unsupported !== 1)
                $fatal(1,"code=%h PC=%h uPC=%h",code,pc,upc);
        end
    endtask
    task compare(input [31:0] x,y, input [3:0] cc);
        begin
            left_data=x; right_data=y;
            run('h006160d1,3,'h1000,'h1004);
            if (reads != 2 || psl[3:0] !== cc)
                $fatal(1,"CMPL %h %h reads=%d CC=%h",x,y,reads,psl[3:0]);
        end
    endtask
    task multiply(input signed [31:0] x,y);
        reg signed [63:0] product;
        begin
            product=x*y;
            run('h525150c5,4,x,y);
            if (dut.rf[2] !== product[31:0] || dut.rf[33] !== product[63:32] ||
                psl[1] !== (product[63:32] != {32{product[31]}}))
                $fatal(1,"MULL3 %h %h result=%h%h PSL=%h",x,y,dut.rf[33],dut.rf[2],psl);
        end
    endtask
    task translated_fetch(input process_space);
        integer n;
        reg [31:0] start_pc, expected;
        begin
            reset=1; ready=0; mem_ready=1; reads=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            start_pc=process_space ? 'h228 : 'h80000228;
            dut.rf[15]=start_pc;
            dut.rf[28]='h80001a00;
            dut.rf[30]='hff001a00;
            dut.slr='h7e00;
            dut.p0lr='h400;
            dut.mapen=1;
            stream=0;
            stream[71:64]=8'h01; // NOP
            left_data=process_space ? 'ha000000d : 'ha0000010;
            right_data='ha0000010;
            ready=1;
            #1;
            for(n=0;n<40 && pc==start_pc && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    expected=process_space && !reads ? 'h1a34 : 'h1a04;
                    if (va !== expected || mem_write || mem_size !== 2)
                        $fatal(1,"PTE address %h expected %h",va,expected);
                    mem_ready=0;
                    tick();
                    if (!mem_valid || retired || va !== expected) $fatal(1,"PTE wait");
                    mem_ready=1;
                    tick();
                    reads=reads+1;
                    #1;
                end else begin
                    if (request && dut.fetch_ready && fetch_address !== 'h2028)
                        $fatal(1,"translation %h",fetch_address);
                    tick();
                end
            end
            if (pc !== start_pc+1 || reads != 1+process_space || unsupported)
                $fatal(1,"fetch retry PC=%h uPC=%h reads=%d",pc,upc,reads);
        end
    endtask
    task first_write(input process_space);
        integer n, stores;
        reg read_spte;
        begin
            reset=1; ready=0; mem_ready=1; reads=0; stores=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]=process_space ? 'h200 : 'h80000000;
            dut.rf[28]='h80001a00;
            dut.p0lr='h400;
            dut.rf[30]='hff001a00;
            dut.slr='h7e00;
            dut.rf[0]='h12345678;
            dut.rf[1]=dut.rf[15]+'h124;
            dut.mapen=1;
            stream={72'd0,24'h6150d0}; // MOVL R0,(R1)
            left_data=process_space ? 'ha400000d : 'ha0000010;
            right_data='ha0000010;
            ready=1;
            #1;
            for(n=0;n<60 && !unsupported;n=n+1) begin
                read_spte = mem_valid && process_space && va == 'h1a34 && !mem_write;
                if (mem_valid) begin
                    if (mem_size !== 2) $fatal(1,"store width");
                    if (read_spte) begin
                        if (reads) $fatal(1,"duplicate SPTE read");
                    end else if (va == (process_space ? 'h1a04 : 'h1a00)) begin
                        if (mem_write) begin
                            if (dut.mem_wdata !== 'ha4000010 || stores != 0)
                                $fatal(1,"PTE update");
                            stores=stores+1;
                            if (process_space) right_data=dut.mem_wdata;
                            else left_data=dut.mem_wdata;
                        end
                    end else if (va == 'h2124 && mem_write && dut.mem_wdata == 'h12345678 && stores == 1)
                        stores=stores+1;
                    else $fatal(1,"unexpected access %h at %h",va,upc);
                end
                tick();
                if (read_spte) reads=1;
                #1;
            end
            if (stores != 2 || pc !== (process_space ? 'h203 : 'h80000003) || upc !== 'h7fe)
                $fatal(1,"first write PC=%h uPC=%h stores=%d",pc,upc,stores);
        end
    endtask
    // CMPL (R0),#5 needs the instruction page again after the data read.
    task separate_pages;
        integer n;
        begin
            reset=1; ready=0; mem_ready=1; reads=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[30]='hff001a00;
            dut.slr='h7e00;
            dut.rf[0]='h80000240;
            dut.mapen=1;
            stream={40'd0,56'h000000058f60d1};
            left_data='ha0000010;
            right_data='ha0000011;
            ready=1;
            #1;
            for(n=0;n<50 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (mem_write) $fatal(1,"unexpected write");
                    case (reads)
                        0: if (va !== 'h1a00) $fatal(1,"code PTE");
                        1: if (va !== 'h1a04) $fatal(1,"data PTE");
                        2: if (va !== 'h2240) $fatal(1,"operand %h",va);
                        default: $fatal(1,"unexpected refill");
                    endcase
                    tick();
                    reads=reads+1;
                    if (reads==2) right_data=5;
                    #1;
                end else tick();
            end
            if (reads != 3 || pc !== 'h80000007 || upc !== 'h7fe || psl[3:0] !== 4)
                $fatal(1,"separate pages PC=%h upc=%h reads=%d PSL=%h",pc,upc,reads,psl);
        end
    endtask
    // Write and read back a longword crossing non-contiguous physical frames.
    task split_operand(input integer first_bytes, input deny_second);
        integer n, beats, offset;
        reg [31:0] expected, value;
        begin
            reset=1; ready=0; mem_ready=1; reads=0; beats=0; left_data='ha4000010;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[30]='hff001a00;
            dut.slr='h7e00;
            dut.mapen=1;
            value='h98765432;
            dut.rf[0]=value;
            dut.rf[1]='h80000200-first_bytes;
            // MOVL R0,(R1) then MOVL (R1),R2
            stream={48'd0,48'h5261d06150d0};
            ready=1;
            #1;
            for(n=0;n<80 && !unsupported && upc != 'h124;n=n+1) begin
                if (mem_valid) begin
                    if (mem_size == 2 && !mem_write) begin
                        case (va)
                            'h1a00: left_data='ha4000010;
                            'h1a04: left_data=deny_second ? 'h98000019 : 'ha4000019;
                            default: $fatal(1,"bad split PTE %h",va);
                        endcase
                    end else begin
                        offset=beats%4;
                        expected=offset < first_bytes ? 'h2200+offset-first_bytes : 'h3200+offset-first_bytes;
                        if (deny_second || va !== expected || mem_size !== 0 || mem_write !== (beats<4))
                            $fatal(1,"split access %h beat %d",va,beats);
                        left_data=value >> (8*offset);
                        if (mem_write && dut.mem_wdata[7:0] !== left_data[7:0]) $fatal(1,"split data");
                        mem_ready=0;
                        tick();
                        if (retired || !mem_valid || va !== expected) $fatal(1,"split wait");
                        mem_ready=1;
                        beats=beats+1;
                    end
                end
                tick();
            end
            if (deny_second) begin
                if (upc !== 'h124 || dut.va_base !== 'h8000020c || beats != 0 || dut.checked_first)
                    $fatal(1,"partial store or wrong fault address %h",dut.va_base);
            end else if (beats != 8 || dut.rf[2] !== value || pc !== 'h80000006 || upc !== 'h7fe)
                $fatal(1,"split transfer PC=%h upc=%h beats=%d R2=%h",pc,upc,beats,dut.rf[2]);
        end
    endtask
    // The last byte of a split read shares a dispatch with the next
    // specifier. The two data pages have displaced the instruction page.
    task split_compare;
        integer n, bytes_read, fetches;
        begin
            reset=1; ready=0; mem_ready=1; reads=0;
            bytes_read=0; fetches=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[30]='hff001a00;
            dut.slr='h7e00;
            dut.mapen=1;
            dut.rf[0]='h800003fe;
            stream={40'd0,56'hfefefefe8f60d1};
            left_data='ha0000010;
            ready=1;
            #1;
            for(n=0;n<80 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (mem_write) $fatal(1,"compare wrote memory");
                    case (va)
                        'h1a00: begin
                            left_data='ha0000010;
                            fetches=fetches+1;
                        end
                        'h1a04: left_data='ha0000011;
                        'h1a08: left_data='ha0000018;
                        'h23fe,'h23ff,'h3000,'h3001: begin
                            bytes_read=bytes_read+1;
                            left_data='hfefefefe;
                        end
                        default: $fatal(1,"split compare address %h",va);
                    endcase
                end
                tick();
            end
            if (bytes_read != 4 || fetches != 2 || pc !== 'h80000007 || upc !== 'h7fe || psl[3:0] !== 4)
                $fatal(1,"split compare PC=%h uPC=%h bytes=%d fetches=%d",pc,upc,bytes_read,fetches);
        end
    endtask
    task memory_fault(input tnv, store, length_fault, input [7:0] spec);
        integer n, pushes;
        begin
            fault_test=1; invalid_page=tnv; read_only=store; pushes=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[14]='h80000180;
            dut.rf[26]='h1000;
            dut.rf[30]='hff001a00;
            dut.rf[43]='h001f0000;
            dut.slr=length_fault ? 'h200 : 'h7e00;
            dut.mapen=1;
            dut.rf[0]=spec == 8'h70 ? 'h80000238 : 'h80000234;
            // MOVL R1,(R0) or TSTL (R0)
            stream=store ? {72'd0,24'h6051d0} :
                          {80'd0,spec,8'hd5};
            ready=1;
            #1;
            for(n=0;n<120 && !unsupported;n=n+1) begin
                if (mem_valid && mem_write) begin
                    if (va !== 'h217c-4*pushes || mem_size !== 2) $fatal(1,"fault stack address");
                    case (pushes)
                        0: if (dut.mem_wdata !== 'h001f0000) $fatal(1,"saved PSL");
                        1: if (dut.mem_wdata !== 'h80000000) $fatal(1,"saved PC");
                        2: if (dut.mem_wdata !== 'h80000234) $fatal(1,"fault address");
                        3: if (dut.mem_wdata !== {29'b0,store,1'b0,length_fault}) $fatal(1,"fault type");
                    endcase
                    pushes=pushes+1;
                end else if (mem_valid && va != 'h1a00 && (length_fault || va != 'h1a04) && va !== (tnv ? 'h1024 : 'h1020))
                    $fatal(1,"unexpected read %h",va);
                tick();
            end
            if (dut.rf[0] !== (spec == 8'h70 ? 'h80000238 : 'h80000234)) $fatal(1,"RLOG %h",dut.rf[0]);
            if (pc !== 'h80000008 || upc !== 'h7fe || pushes != 4)
                $fatal(1,"memory fault PC=%h uPC=%h pushes=%d",pc,upc,pushes);
            fault_test=0;
        end
    endtask
    task page_probe(input writing, length_fault, expected_z);
        integer n;
        begin
            fault_test=1; read_only=1; readonly_pte='h98000011; invalid_page=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[30]='hff001a00;
            dut.slr=length_fault ? 'h200 : 'h400;
            dut.rf[43]='h001f0000;
            dut.mapen=1;
            dut.rf[0]='h80000234;
            stream={64'd0,24'h600400,writing ? 8'h0d : 8'h0c};
            ready=1;
            #1;
            for(n=0;n<60 && !unsupported;n=n+1) begin
                if (mem_valid && (mem_write || (va != 'h1a00 && (va != 'h1a04 || length_fault))))
                    $fatal(1,"unexpected probe bus access %h",va);
                tick();
            end
            if (pc !== 'h80000004 || upc !== 'h7fe || psl[2] !== expected_z)
                $fatal(1,"probe PC=%h uPC=%h PSL=%h expected Z=%b",pc,upc,psl,expected_z);
            fault_test=0;
        end
    endtask
    task exception_frame(input reserved);
        integer n, pushes;
        begin
            fault_test=1; pushes=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[14]='h80000180;
            dut.rf[26]='h1000;
            dut.rf[30]='hff001a00;
            dut.rf[43]='h001f0000;
            dut.slr='h7e00;
            dut.mapen=1;
            // Reserved instruction faults save the original PC. CHMK pushes
            // its argument and saves the address of the next instruction.
            stream=reserved ? 96'hffff : 96'hfffe8fbc;
            ready=1;
            #1;
            for(n=0;n<120 && !unsupported;n=n+1) begin
                if (mem_valid && mem_write) begin
                    if (va !== 'h217c-4*pushes) $fatal(1,"CHMK stack");
                    case (pushes)
                        0: if (dut.mem_wdata !== 'h001f0000) $fatal(1,"CHMK saved PSL");
                        1: if (dut.mem_wdata !== (reserved ? 'h80000000 : 'h80000004)) $fatal(1,"saved PC");
                        2: if (dut.mem_wdata !== 'hfffffffe) $fatal(1,"CHMK parameter %h",dut.mem_wdata);
                    endcase
                    pushes=pushes+1;
                end else if (mem_valid && va != 'h1a00 && va !== (reserved ? 'h1010 : 'h1040))
                    $fatal(1,"unexpected read %h",va);
                tick();
            end
            if (pc !== 'h80000008 || upc !== 'h7fe || pushes != (reserved ? 2 : 3))
                $fatal(1,"CHMK PC=%h uPC=%h pushes=%d",pc,upc,pushes);
            fault_test=0;
        end
    endtask
    // Each nibble uses bit 0 for kernel through bit 3 for user.
    task protection(input [3:0] prot, read_mask, write_mask);
        integer mode;
        begin
            for (mode=0;mode<4;mode=mode+1)
                if (dut.permitted(prot,mode[1:0],0) !== read_mask[mode] ||
                    dut.permitted(prot,mode[1:0],1) !== write_mask[mode])
                    $fatal(1,"PTE protection %h mode %d",prot,mode);
        end
    endtask

    initial begin
        protection(0,0,0);
        protection(1,0,0);
        protection(2,1,1);
        protection(3,1,0);
        protection(4,15,15);
        protection(5,3,3);
        protection(6,3,1);
        protection(7,3,0);
        protection(8,7,7);
        protection(9,7,3);
        protection(10,7,1);
        protection(11,7,0);
        protection(12,15,7);
        protection(13,15,3);
        protection(14,15,1);
        protection(15,15,0);
        page_probe(0,0,0);
        page_probe(1,0,1);
        page_probe(0,1,1);
        page_probe(1,1,1);
        memory_fault(0,0,1,8'h60);
        memory_fault(0,1,1,8'h60);
        exception_frame(0);
        exception_frame(1);
        memory_fault(0,0,0,8'h60);
        memory_fault(0,0,0,8'h70);
        memory_fault(0,0,0,8'h80);
        readonly_pte='h98000011;
        memory_fault(0,1,0,8'h60);
        readonly_pte='h18000011;
        memory_fault(0,1,0,8'h60);
        memory_fault(1,0,0,8'h60);
        split_compare();
        split_operand(1,0);
        split_operand(2,0);
        split_operand(3,0);
        split_operand(2,1);
        separate_pages();
        first_write(0);
        first_write(1);
        translated_fetch(0);
        translated_fetch(1);
        run('h05b90fb8,4,0,0); // BISPSW #15 then BICPSW #5
        if (psl !== 'h041f000a) $fatal(1,"PSW masking %h",psl);
        compare(5,5,4);
        compare(1,2,9);
        compare(-1,2,8);
        compare('h7fffffff,'h80000000,1);
        compare('h80000000,'h7fffffff,8);
        multiply(0,3);
        multiply(37,1234);
        multiply(-7,9);
        multiply(9,-7);
        multiply(-7,-9);
        multiply('h80000000,-1);
        multiply('h7fffffff,'h7fffffff);
        $display("PASS CVAX deferred compares, signed multiply, translation, split data, fault frames, RLOG and CHMK");
        $finish;
    end
endmodule
