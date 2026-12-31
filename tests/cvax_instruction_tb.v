// Small programs executed from POWERUP against the assembled control store.
// End synthetic programs with unassigned opcode 57.
`timescale 1ns/1ps
module cvax_instruction_tb;
    reg clk=0, reset=1, ready=0, mem_ready=1;
    reg [95:0] stream;
    wire [31:0] pc, psl, va, fetch_address;
    wire [10:0] upc;
    wire mem_lock, request, physical_request, unsupported, mem_valid, mem_write, retired;
    wire [1:0] mem_size;
    reg fetch_test=0;
    reg [31:0] fetch_start;
    wire [47:0] instruction = fetch_test ?
        (fetch_address >= 'h6000 ? stream >> ((fetch_address-'h6000+'h2200-fetch_start)*8) :
         fetch_address < 'h2200 ? (stream >> ((fetch_address-fetch_start)*8)) |
             (48'hffffffffffff << (('h2200-fetch_address)*8)) : 48'b0) :
        stream >> (pc[3:0]*8);
    reg [31:0] left_data, right_data;
    integer reads;
    reg call_test=0, parity_test=0;
    reg [31:0] stack [0:31];
    reg [15:0] mask;
    wire [31:0] call_data = va == 'h1004 ? 'h20040009 : va == 'h10c8 ? 'h20040008 :
                            va == 'h1a00 ? 'ha4000010 :
                            va == 'h1a04 ? 'h98000011 :
                            va == 'h1a08 ? 'ha4000020 :
                            va == 'h3000 || va == 'h2100 ? {16'b0,mask} : stack[va[6:2]];
    reg restart_test=0;
    reg fault_test=0, invalid_page, read_only;
    reg [31:0] readonly_pte;
    wire [31:0] fault_data = restart_test && va == 'h217c ? stack[31] :
                             restart_test && va == 'h2178 ? stack[30] :
                             restart_test && va == 'h2234 ? 'h76543210 :
                             va == 'h1a00 ? 'ha4000010 :
                             va == 'h1a04 ? (invalid_page ? 'h20000011 : read_only ? readonly_pte : 'h80000011) :
                             va == 'h10c0 ? 'h80000009 :
                             va == 'h1014 || va == 'h102c || va == 'h1008 || va == 'h1010 || va == 'h1018 || va == 'h1034 || va == 'h1020 || va == 'h1024 || va[31:4] == 'h104 ? 'h80000008 : 0;
    cvax_powerup dut(.clk(clk),.reset(reset),.hold(1'b0),.ready(ready),
        .instruction(instruction),.mem_ready(mem_ready),.mem_parity(parity_test && va=='h2345),.mem_rdata(call_test ? call_data : fault_test ? fault_data : reads ? right_data : left_data),
        .clock_tick(1'b0),.irq_level(5'd0),.irq_vector(10'd0),.pc(pc),.psl(psl),.upc(upc),
        .mem_lock(mem_lock),.mem_valid(mem_valid),.mem_write(mem_write),.mem_size(mem_size),.va(va),.fetch_address(fetch_address),
        .request(request),.physical_request(physical_request),.unsupported(unsupported),.retired(retired));
    task tick;
        begin
            #2 clk=1;
            #2 clk=0;
        end
    endtask
    // GPX console setup reads the watch chip with MOVL (R2)+,R3.
    // A stack access has pushed the code page into the older system
    // translation slot. Reading the watch PTE evicts it mid-instruction.
    task automatic watch_fetch;
        integer n;
        reg saw_miss, saw_refill;
        begin
            reset=1; ready=0; mem_ready=1; reads=0;
            tick(); reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000200;
            dut.rf[2]='h80000448;
            dut.rf[30]='hff001a00;
            dut.slr='h7e00;
            dut.mapen=1;
            dut.queue_count=0;
            dut.prev_valid=1; dut.prev_tag='h400001;
            dut.prev_pfn=16; dut.prev_prot=6;
            dut.sys_valid=1; dut.sys_tag='h400003;
            dut.sys_pfn=17; dut.sys_prot=6;
            stream='h575382d0;
            ready=1; saw_miss=0; saw_refill=0;
            for(n=0;n<45 && !unsupported;n=n+1) begin
                #1;
                left_data=va=='h1a08 ? 'h90100580 : va=='h1a04 ? 'hb0000010 : 'h48;
                #1;
                if (physical_request && fetch_address[31:9]!=16)
                    $fatal(1,"untranslated instruction fetch %h",fetch_address);
                if (request && !dut.fetch_hit) saw_miss=1;
                if (saw_miss && physical_request && fetch_address=='h2002)
                    saw_refill=1;
                tick();
            end
            if (!saw_refill || pc!='h80000203 || dut.rf[2]!='h8000044c || dut.rf[3]!=='h48)
                $fatal(1,"watch refill PC=%h R2=%h R3=%h",pc,dut.rf[2],dut.rf[3]);
            $display("PASS GPX console watch read with instruction translation eviction");
        end
    endtask
    task automatic check_index(input signed [31:0] sub, low, high, scale, base,
                               input bit mem, input integer sources=0);
        integer n, pushes, stores, loads;
        reg [31:0] result;
        reg [3:0] cc;
        reg outside_range;
        begin
            result=(sub+base)*scale;
            cc={result[31],~|result,2'b0};
            outside_range=sub<low || sub>high;
            reset=1; ready=0; mem_ready=1; pushes=0; stores=0; loads=0;
            call_test=1;
            tick(); reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[0]=sub; dut.rf[1]=low; dut.rf[2]=high; dut.rf[3]=scale;
            dut.rf[4]=base; dut.rf[5]=~result; dut.rf[6]=16; dut.rf[7]=64;
            dut.rf[14]=384; dut.rf[26]=0; dut.rf[43]=15;
            stack[13]='h20040008; stack[4]=~result;
            stack[16]=sub; stack[17]=low; stack[18]=high; stack[19]=scale; stack[20]=base;
            stream={24'h005757,mem ? 8'h66 : 8'h55,48'h54535251500a};
            if (sources==1) stream[47:8]={5{8'h87}};
            if (sources==2) stream[47:8]={base[7:0],scale[7:0],high[7:0],low[7:0],sub[7:0]};
            ready=1; #1;
            for(n=0;n<200 && !unsupported;n=n+1) begin
                if (mem_valid && mem_write) begin
                    if (va==16 && mem && !pushes) begin
                        stack[4]=dut.mem_wdata;
                        stores++;
                    end else begin
                        if (va!==380-4*pushes || pushes>2 ||
                            dut.mem_wdata!==(pushes==0 ? {28'b0,cc} : pushes==1 ? 32'h20040007 : 32'd7))
                            $fatal(1,"INDEX trap frame %d VA %h value %h cc %h",pushes,va,dut.mem_wdata,cc);
                        pushes++;
                    end
                end else if (mem_valid && va!==52) begin
                    if (sources!=1 || va!==64+4*loads) $fatal(1,"INDEX read %h",va);
                    loads++;
                end
                tick();
            end
            if (upc!=='h7fe || pc!==(outside_range ? 'h20040008 : 'h20040007) ||
                pushes!=(outside_range ? 3 : 0) || stores!=mem || loads!=(sources==1 ? 5 : 0) ||
                (sources==1 && dut.rf[7]!==84) || (!outside_range && psl[3:0]!==cc) ||
                stack[4]!==(mem ? result : ~result) || dut.rf[5]!==(mem ? ~result : result))
                $fatal(1,"INDEX sub %h PC %h uPC %h R5 %h mem %h expected %h cc %h pushes %d",sub,pc,upc,dut.rf[5],stack[4],result,psl[3:0],pushes);
            call_test=0;
        end
    endtask
    task add_interlocked(input integer dest, input [15:0] lhs, rhs, input [3:0] expected);
        integer n,accesses;
        reg [15:0] sum;
        begin
            stream={48'b0,8'h57,dest==0 ? 8'h52 : 8'h62,rhs,16'h8f58};
            reset=1; ready=0; mem_ready=1; accesses=0; reads=0;
            tick(); reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[2]=dest==0 ? {16'hdead,lhs} : 63+dest;
            left_data={16'hdead,lhs};
            sum=lhs+rhs;
            ready=1; #1;
            for(n=0;n<150 && !unsupported && upc!=11'h2f8;n=n+1) begin
                if (accesses==1 && !mem_lock) $fatal(1,"ADAWI dropped lock");
                if (mem_valid) begin
                    if (dest==0 || dest==2 || accesses>1 || va!==63+dest ||
                        mem_size!==1 || mem_write!==accesses[0] || mem_lock!==1 ||
                        (mem_write && dut.mem_wdata[15:0]!==sum))
                        $fatal(1,"ADAWI access %d VA %h size %h lock %b data %h uPC %h",accesses,va,mem_size,mem_lock,dut.mem_wdata,upc);
                    mem_ready=0; tick();
                    if (retired || !mem_valid || !mem_lock) $fatal(1,"ADAWI stalled transfer");
                    mem_ready=1;
                    accesses++;
                end
                tick();
            end
            if (mem_lock!==0 || (dest==2 ? upc!==11'h2f8 :
                (upc!==11'h7fe || pc!=='h20040005 || psl[3:0]!==expected ||
                 accesses!=(dest==0 ? 0 : 2) || dut.rf[2]!==(dest==0 ? {16'hdead,sum} : 63+dest))))
                $fatal(1,"ADAWI dest %d PC %h uPC %h R2 %h flags %h",dest,pc,upc,dut.rf[2],psl[3:0]);
        end
    endtask
    // Run the wide opcodes through the real DEC operand flows. Use R6:R7
    // as the argument, R8:R9 as multiplier and R10 as coefficient pointer.
    task wide_fp(input bit g,poly,mem_int,mem_frac, input [63:0] a,b,c,
                 input [95:0] expected, input [3:0] flags);
        integer n,loads,stores;
        reg [63:0] fraction;
        reg [7:0] op;
        begin
            reset=1; ready=0; mem_ready=1; call_test=1; tick(); reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            op=(g ? 8'h54 : 8'h74)+poly;
            stream=poly ? {8'h57,8'h6a,8'h01,8'h56,op} :
                {8'h57,mem_frac ? 8'h6c : 8'h53,mem_int ? 8'h6b : 8'h52,8'h58,8'h55,8'h56,op};
            if (g) stream={stream[87:0],8'hfd};
            for(n=0;n<6;n=n+1) dut.rf[n]='hfeed0000+n;
            dut.rf[5]=c[31:0];
            {dut.rf[7],dut.rf[6]}=poly ? b : a;
            {dut.rf[9],dut.rf[8]}=b;
            dut.rf[10]=64; dut.rf[11]=80; dut.rf[12]=84;
            {stack[17],stack[16]}=a;
            {stack[19],stack[18]}=c;
            stack[20]=0; stack[21]=0; stack[22]=-1;
            dut.rf[43][3:0]=15; ready=1; loads=0; stores=0; #1;
            for(n=0;n<500 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    mem_ready=0; tick();
                    if (retired || !mem_valid) $fatal(1,"wide FP stalled transfer");
                    mem_ready=1; #1;
                    if (mem_write) begin
                        stack[va[6:2]]=dut.mem_wdata;
                        stores++;
                    end else loads++;
                end
                tick();
            end
            if (n==500 || upc!=='h7fe || pc!=='h20040000+(poly ? 4 : 6)+g)
                $fatal(1,"wide FP op=%h pc=%h uPC=%h",op,pc,upc);
            if (poly) begin
                if ({dut.rf[1],dut.rf[0]}!==expected[63:0] ||
                    {dut.rf[5],dut.rf[4],dut.rf[3],dut.rf[2]}!==128'h00000050_00000000 ||
                    psl[3:0]!==flags || loads!=4 || stores)
                    $fatal(1,"POLY op=%h R0..5 %h %h %h %h %h %h cc=%h loads=%d",op,dut.rf[0],dut.rf[1],dut.rf[2],dut.rf[3],dut.rf[4],dut.rf[5],psl[3:0],loads);
            end else begin
                fraction=mem_frac ? {stack[22],stack[21]} : {dut.rf[4],dut.rf[3]};
                if (fraction!==expected[95:32] ||
                    (mem_int ? stack[20] : dut.rf[2])!==expected[31:0] || psl[3:0]!==flags ||
                    stores!=mem_int+2*mem_frac)
                    $fatal(1,"EMOD op=%h int=%h fraction=%h cc=%h stores=%d",op,mem_int ? stack[20] : dut.rf[2],fraction,psl[3:0],stores);
            end
            call_test=0;
        end
    endtask
    task simh_cases;
        integer fd,fields,count;
        reg g,poly;
        reg [63:0] a,b,c;
        reg [95:0] expected;
        reg [3:0] flags;
        begin
            fd=$fopen("build/cvax/simh.vec","r");
            if (!fd) $fatal(1,"missing SIMH vectors");
            count=0;
            while (!$feof(fd)) begin
                fields=$fscanf(fd,"%h %h %h %h %h %h %h\n",g,poly,a,b,c,expected,flags);
                if (fields!=7 || ^{g,poly,a,b,c,expected,flags}===1'bx) $fatal(1,"bad SIMH vector %0d",count);
                wide_fp(g,poly,count[0],count[1],a,b,c,expected,flags);
                count=count+1;
            end
            $fclose(fd);
            if (count!=640) $fatal(1,"missing SIMH coverage %0d",count);
            $display("PASS CVAX/SIMH EMODD/G and POLYD/G %0d instructions",count);
        end
    endtask
    task run(input [47:0] code, input integer bytes, input [31:0] r0,r1);
        integer n;
        begin
            stream={48'd0,code};
            stream[bytes*8+:8]=8'h57;
            reset=1; ready=0; mem_ready=1; reads=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            if (!request || pc !== 'h20040000) $fatal(1,"POWERUP");
            dut.rf[0]=r0;
            dut.rf[1]=r1;
            dut.rf[2]='hface0000;
            if (code[7:0]==8'h55) dut.rf[43][3:0]=4'hf;
            ready=1;
            #1;
            for(n=0;n<200 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (mem_write || mem_size !== 2 || va !== (code[7:0]==8'h55 ? r1+4*reads : reads ? r1 : r0))
                        $fatal(1,"read %0d VA=%h",reads,va);
                    mem_ready=0;
                    tick();
                    if (retired || !mem_valid || va !== (code[7:0]==8'h55 ? r1+4*reads : reads ? r1 : r0))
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
    // The VMS 7.3 startup probe converts a literal and stores it on
    // the stack. A one-operand decode leaves 6E as a new instruction.
    task cvtgf_stack;
        integer n, writes;
        begin
            stream=96'h576e0033fd;
            reset=1; ready=0; mem_ready=1; writes=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[14]='h4000;
            ready=1;
            #1;
            for(n=0;n<200 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (!mem_write || va!=='h4000 || mem_size!==2 || dut.mem_wdata!=='h4000)
                        $fatal(1,"CVTGF (SP) VA=%h data=%h",va,dut.mem_wdata);
                    writes=writes+1;
                end
                tick();
            end
            if (pc!=='h20040004 || writes!=1 || dut.rf[14]!=='h4000)
                $fatal(1,"CVTGF (SP) PC=%h writes=%d",pc,writes);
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
    task compare_string(input [47:0] code, input [7:0] x,y, input [3:0] cc);
        integer n, bytes;
        begin
            bytes=code[7:0]==8'h29 ? 4 : 6;
            stream={48'd0,code};
            stream[bytes*8+:8]=8'h57;
            reset=1; ready=0; mem_ready=1; reads=0;
            tick(); reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[4]='h1000; dut.rf[5]='h2000;
            ready=1;
            #1;
            for(n=0;n<200 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (mem_write || mem_size!==0) $fatal(1,"CMPC byte read %h",va);
                    case (va)
                        'h1000: left_data=x;
                        'h2000: left_data=y;
                        default: $fatal(1,"CMPC address %h",va);
                    endcase
                    mem_ready=0; tick(); mem_ready=1;
                end
                tick();
            end
            if (cc==4 && (dut.rf[0]!==0 || dut.rf[2]!==0 ||
                dut.rf[1]!=='h1000+code[15:8] ||
                dut.rf[3]!=='h2000+(bytes==4 ? code[15:8] : code[39:32])))
                $fatal(1,"CMPC equal string pointers");
            if (cc!=4 && (dut.rf[0]!==code[15:8] || dut.rf[1]!=='h1000 ||
                dut.rf[2]!==(bytes==4 ? code[15:8] : code[39:32]) || dut.rf[3]!=='h2000))
                $fatal(1,"CMPC mismatch pointers");
            if (pc!=='h20040000+bytes || upc!=='h7fe || !unsupported || psl[3:0]!==cc)
                $fatal(1,"CMPC %h PC %h uPC %h CC %h R0-R3 %h %h %h %h",code,pc,upc,psl[3:0],dut.rf[0],dut.rf[1],dut.rf[2],dut.rf[3]);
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
            stream={72'h57,24'h6150d0}; // MOVL R0,(R1)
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
            stream={40'h57,56'h000000058f60d1};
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
            stream={48'h57,48'h5261d06150d0};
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
            stream={40'h57,56'hfefefefe8f60d1};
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
    // MOVAL displacement(PC),R0 spans two noncontiguous frames.
    // Poison the bytes beyond the first frame in the instruction window.
    // MOVB (R6),R2 with the destination specifier on an invalid page.
    // The data read shares a microword with the specifier fetch.
    // BBCC #14,2(R4),target puts the branch displacement on the
    // invalid page while LOAD.ID is active and IID is already high.
    task specifier_fault(input bit displacement);
        integer n;
        begin
            fetch_test=1; fault_test=1; invalid_page=1; read_only=0;
            fetch_start=displacement ? 'h21fc : 'h21fe;
            stream=displacement ? 40'h0002a40ee5 : 40'h526690;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]=displacement ? 'h800001fc : 'h800001fe;
            dut.rf[4]='h80000168;
            dut.rf[6]='h8000016b;
            dut.rf[30]='hff001a00;
            dut.rf[43]='h001f0000;
            dut.slr='h7e00;
            dut.mapen=1;
            ready=1;
            #1;
            for(n=0;n<80 && !unsupported && upc!='h124;n=n+1) tick();
            if (upc!=='h124 || dut.va_base!=='h80000200 || dut.backup_pc!==(displacement ? 'h800001fc : 'h800001fe) || dut.fault_write)
                $fatal(1,"specifier fault VA=%h backup=%h uPC=%h",dut.va_base,dut.backup_pc,upc);
            fetch_test=0; fault_test=0;
        end
    endtask
    task split_fetch(input integer bytes, input immediate);
        integer n;
        begin
            fetch_test=1; fault_test=1; invalid_page=0; read_only=1;
            readonly_pte='ha4000030;
            fetch_start='h2200-bytes;
            stream={40'h57,8'h50,32'h12345678,immediate ? 16'h8fd0 : 16'hefde};
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000200-bytes;
            dut.rf[30]='hff001a00;
            dut.rf[43]='h001f0000;
            dut.slr='h7e00;
            dut.mapen=1;
            ready=1;
            #1;
            for(n=0;n<80 && !unsupported;n=n+1) tick();
            if (dut.rf[0] !== (immediate ? 'h12345678 : 'h9234587e-bytes) || pc !== 'h80000207-bytes || upc !== 'h7fe)
                $fatal(1,"split fetch %d PC=%h R0=%h uPC=%h",bytes,pc,dut.rf[0],upc);
            fetch_test=0; fault_test=0;
        end
    endtask
    // Force TNV in MOVC3, make the page valid and execute the handler's
    // ADDL2 #8,SP / REI. The CPU must re-enter through FPD.
    task restart_movc;
        integer n, pushes, copies;
        reg resumed;
        begin
            restart_test=1; fault_test=1; invalid_page=1; read_only=1;
            readonly_pte='ha4000011;
            pushes=0; copies=0; resumed=0;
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
            dut.rf[1]='h80000234;
            dut.rf[3]='h80000080;
            stream={32'h025e08c0,32'h57,32'h63610428};
            ready=1;
            #1;
            for(n=0;n<300 && !unsupported;n=n+1) begin
                if (upc=='h380) resumed=1;
                if (mem_valid && mem_write) begin
                    if (va=='h2080) begin
                        if (!resumed || dut.mem_wdata !== 'h76543210 || mem_size !== 2)
                            $fatal(1,"MOVC3 write %h size %d",dut.mem_wdata,mem_size);
                        copies=copies+1;
                    end else begin
                        if (va !== 'h217c-pushes*4) $fatal(1,"MOVC3 stack %h",va);
                        stack[va[6:2]]=dut.mem_wdata;
                        pushes=pushes+1;
                    end
                end
                if (mem_valid && va=='h1024) invalid_page=0;
                tick();
            end
            if (!stack[31][27] || stack[30] !== 'h80000000 || pushes!=4 ||
                copies!=1 || psl[27] || dut.rf[1] !== 'h80000238 ||
                dut.rf[3] !== 'h80000084 || pc !== 'h80000004 || upc !== 'h7fe)
                $fatal(1,"MOVC3 restart %h %h %h %h %d %d",pc,upc,stack[31],stack[30],pushes,copies);
            fault_test=0; restart_test=0;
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
            // A zero specifier faults on the opcode fetch itself.
            dut.rf[15]=spec == 0 ? 'h80000234 : 'h80000000;
            dut.rf[14]='h80000180;
            dut.rf[26]='h1000;
            dut.rf[30]='hff001a00;
            dut.rf[43]='h001f0000;
            dut.slr=length_fault ? 'h200 : 'h7e00;
            dut.mapen=1;
            dut.rf[0]=spec == 8'h70 ? 'h80000238 : 'h80000234;
            // NetBSD copyout at the top of an empty P1 must fault
            // before the walker dereferences an unallocated PTE.
            dut.p1lr='h40000000;
            dut.rf[1]='h7ffffffd;
            dut.rf[5]='h80000234;
            // MOVL R1,(R0) or TSTL (R0)
            stream=store ? {72'd0,24'h6051d0} :
                          {80'd0,spec,spec == 8'h61 ? 8'h95 : 8'hd5};
            stream[71:64]=8'h57;
            ready=1;
            #1;
            for(n=0;n<120 && !unsupported;n=n+1) begin
                if (mem_valid && mem_write) begin
                    if (va !== 'h217c-4*pushes || mem_size !== 2) $fatal(1,"fault stack address");
                    case (pushes)
                        0: if (dut.mem_wdata !== 'h001f0000) $fatal(1,"saved PSL");
                        1: if (dut.mem_wdata !== (spec == 0 ? 'h80000234 : 'h80000000)) $fatal(1,"saved PC");
                        2: if (dut.mem_wdata !== (spec == 8'h61 ? 'h7ffffffd : 'h80000234)) $fatal(1,"fault address");
                        3: if (dut.mem_wdata !== {29'b0,store,1'b0,length_fault}) $fatal(1,"fault type");
                    endcase
                    pushes=pushes+1;
                end else if (mem_valid && va != 'h1a00 && (length_fault || va != 'h1a04) && va !== (tnv ? 'h1024 : 'h1020))
                    $fatal(1,"unexpected read %h",va);
                tick();
            end
            if (dut.rf[0] !== (spec == 8'h70 ? 'h80000238 : 'h80000234)) $fatal(1,"RLOG %h",dut.rf[0]);
            if (dut.rf[5] !== 'h80000234) $fatal(1,"RLOG R5 %h",dut.rf[5]);
            if (pc !== 'h80000008 || upc !== 'h7fe || pushes != 4)
                $fatal(1,"memory fault PC=%h uPC=%h pushes=%d",pc,upc,pushes);
            fault_test=0;
        end
    endtask
    task page_probe(input writing, length_fault, expected_z, input [7:0] mode, input [31:0] page);
        integer n;
        begin
            fault_test=1; read_only=1; readonly_pte=page; invalid_page=0;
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
            stream={64'h57,16'h6004,mode,writing ? 8'h0d : 8'h0c};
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
    // MTPR #0,MAPEN followed by a queued JMP (R0). Remove the
    // translated instruction source immediately when mapping goes off.
    task leave_mapping;
        integer n;
        begin
            fault_test=1;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[0]='h20041230;
            dut.rf[30]='hff001a00;
            dut.slr='h200;
            dut.mapen=1;
            stream=96'h60173800da;
            ready=1;
            #1;
            for(n=0;n<80 && !unsupported;n=n+1) begin
                tick();
                if (!dut.mapen) stream='h57;
                #1;
            end
            if (pc !== 'h20041230 || dut.mapen || dut.queue_count != 0 || upc !== 'h7fe)
                $fatal(1,"MAPEN clear PC=%h uPC=%h",pc,upc);
            fault_test=0;
        end
    endtask
    task procedure_call(input calls, input [15:0] entry_mask);
        integer n, entries;
        begin
            call_test=1; mask=entry_mask; entries=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[14]='h4000;
            dut.rf[13]='h11111110;
            dut.rf[12]='h22222220;
            dut.rf[1]='h5000;
            dut.rf[0]='h3000;
            stream=calls ? 96'h6000fb : 96'h6061fa;
            ready=1;
            #1;
            for(n=0;n<300 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (va == 'h3000) begin
                        if (mem_write || mem_size != 1) $fatal(1,"entry mask");
                    end else if (va >= 'h3f80 && va < 'h4000 && va[1:0] == 0) begin
                        if (mem_write) stack[va[6:2]]=dut.mem_wdata;
                    end else $fatal(1,"call bus %h uPC=%h",va,upc);
                end
                if (upc == 'h188 && (dut.rf[13] !== dut.rf[14] || dut.rf[14] !== 'h3fe8))
                    $fatal(1,"frame pointer %h SP %h",dut.rf[13],dut.rf[14]);
                if (request && dut.iid && pc == 'h3002) begin
                    if (dut.rf[12] !== (calls ? 'h3ffc : 'h5000))
                        $fatal(1,"AP/FP %h %h %h",dut.rf[12],dut.rf[13],dut.rf[14]);
                    entries=entries+1;
                    if (mask[0]) dut.rf[0]='hdeadbeef;
                    stream=96'h57040000; // RET at 3002
                    #1;
                end
                tick();
            end
            if (pc !== 'h20040003 || upc !== 'h7fe || entries != 1 || dut.rf[14] !== 'h4000 ||
                dut.rf[13] !== 'h11111110 || dut.rf[12] !== 'h22222220 || dut.rf[0] !== 'h3000)
                $fatal(1,"CALL PC=%h uPC=%h entries=%d SP=%h",pc,upc,entries,dut.rf[14]);
            call_test=0;
        end
    endtask
    // The worst-case frame reaches a read-only page. With a zero entry
    // mask the actual 24-byte CALLS frame fits on the writable page.
    task stack_probe_retry;
        integer n, writes;
        reg retried;
        begin
            call_test=1; mask=0; writes=0; retried=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[14]='h80000440;
            dut.rf[30]='hff001a00;
            dut.slr='h600;
            dut.mapen=1;
            dut.rf[0]='h80000100;
            stream=96'h6000fb;
            ready=1;
            #1;
            for(n=0;n<150 && !unsupported && !(request && pc == 'h80000102);n=n+1) begin
                if (upc == 'h24e) retried=1;
                if (mem_valid && mem_write) begin
                    if (!retried || va !== 'h403c-4*writes) $fatal(1,"probe write %h",va);
                    writes=writes+1;
                end
                tick();
            end
            if (pc !== 'h80000102 || writes != 6 || !retried)
                $fatal(1,"stack probe PC=%h uPC=%h writes=%d retry=%b",pc,upc,writes,retried);
            call_test=0;
        end
    endtask
    task machine_check;
        integer n, writes;
        begin
            parity_test=1; call_test=1; writes=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[0]='h2345;
            dut.rf[1]='h5678;
            dut.rf[14]='h4000;
            dut.rf[26]='h1000;
            stream=96'h606091; // CMPB (R0),(R0)
            stream[71:64]=8'h57;
            ready=1;
            #1;
            for(n=0;n<120 && !unsupported;n=n+1) begin
                if (mem_valid && mem_write) begin
                    if (va < 'h3fd0 || va >= 'h4000 || mem_size != 2) $fatal(1,"machine check stack");
                    stack[va[6:2]]=dut.mem_wdata;
                    writes=writes+1;
                end else if (mem_valid && va != 'h1004 && va != 'h2345) $fatal(1,"machine check SCB %h",va);
                tick();
            end
            if (pc !== 'h20040008 || writes!=7 || dut.rf[14]!=='h3fe4 ||
                stack[25]!==16 || stack[26]!=='h80 || stack[27]!=='h2349 ||
                stack[28]!=='h91000c60 || stack[30]!=='h20040000 ||
                stack[31]!=='h041f0000 || dut.mser!==8'h60)
                $fatal(1,"read parity machine check PC=%h uPC=%h",pc,upc);
            parity_test=0; call_test=0;
        end
    endtask
    task emulate_string(input [7:0] op, input integer operands);
        integer n, writes;
        reg [31:0] expected;
        begin
            call_test=1; writes=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[0]='h1234;
            dut.rf[1]='h5678;
            dut.rf[14]='h4000;
            dut.rf[26]='h1000;
            dut.rf[2]='h9876;
            // Use distinct literals and deferred registers. Decode their
            // expected values independently of the microcode register map.
            case (op)
                'h0b: stream=96'h6105036000;
                'h38: stream=96'h6261600200;
                'hf9: stream=96'h61030200;
                'h36: stream=96'h52600200;
                'h24,'h26: stream=96'h620761600200;
                'hf8: stream=96'h62070560030200;
                default: case (operands)
                    3: stream=96'h61600200;
                    4: stream=96'h6105600200;
                    6: stream=96'h62076105600200;
                    default: $fatal(1,"invalid operand count");
                endcase
            endcase
            stream[7:0]=op;
            stream[71:64]=8'h57;
            ready=1;
            #1;
            for(n=0;n<80 && !unsupported;n=n+1) begin
                if (mem_valid && mem_write) begin
                    if (va < 'h3fd0 || va >= 'h4000 || mem_size != 2) $fatal(1,"emulation stack");
                    stack[va[6:2]]=dut.mem_wdata;
                    writes=writes+1;
                end else if (mem_valid && va != 'h10c8) $fatal(1,"emulation SCB %h",va);
                tick();
            end
            if (pc !== 'h20040008 || writes != 10 || dut.rf[14] !== 'h3fd0 ||
                stack[20] !== {24'b0,op} || stack[21] !== 'h20040000 ||
                stack[30] !== 'h20040001+operands || stack[31] !== 'h041f0000)
                $fatal(1,"emulation opcode=%h PC=%h uPC=%h writes=%d",op,pc,upc,writes);
            for (n=0;n<operands;n=n+1) begin
                case (stream[8+8*n+:8])
                    'h60: expected='h1234;
                    'h61: expected='h5678;
                    'h62: expected='h9876;
                    'h52: expected=~32'd2;
                    default: expected=stream[8+8*n+:8];
                endcase
                if (stack[22+n]!==expected)
                    $fatal(1,"emulation %h operand %d got %h expected %h",op,n,stack[22+n],expected);
            end
            call_test=0;
        end
    endtask
    task tbchk(input hit);
        integer n, fills;
        begin
            fault_test=1; fills=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[0]=hit ? 'h80000100 : 'h80000200;
            dut.rf[30]='hff001a00;
            dut.slr='h400;
            dut.mapen=1;
            stream=96'h573f50da; // MTPR R0,TBCHK
            ready=1;
            #1;
            for(n=0;n<80 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (mem_write || va !== 'h1a00) $fatal(1,"TBCHK bus %h",va);
                    fills=fills+1;
                end
                tick();
            end
            if (pc !== 'h80000003 || upc !== 'h7fe || fills != 1 || psl[1] !== hit)
                $fatal(1,"TBCHK PC=%h uPC=%h PSL=%h fills=%d",pc,upc,psl,fills);
            fault_test=0;
        end
    endtask
    // An inaccessible kernel stack while taking a reserved instruction
    // fault must switch to the interrupt stack through SCB+8.
    task invalid_kernel_stack;
        integer n, pushes;
        reg saw_abort;
        begin
            fault_test=1; invalid_page=0; read_only=0; pushes=0; saw_abort=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000000;
            dut.rf[14]='h80000280;
            dut.rf[20]='h80000180;
            dut.rf[26]='h1000;
            dut.rf[30]='hff001a00;
            dut.rf[43]='h001f0000;
            dut.slr='h400;
            dut.mapen=1;
            stream=96'hffff;
            stream[71:64]=8'h57;
            ready=1;
            #1;
            for(n=0;n<150 && !unsupported;n=n+1) begin
                if (mem_valid && !mem_write && va == 'h1008) saw_abort=1;
                if (mem_valid && mem_write) begin
                    if (!saw_abort || va !== 'h217c-4*pushes ||
                        dut.mem_wdata !== (pushes == 0 ? 'h001f0000 : 'h80000000))
                        $fatal(1,"abort frame %h %h",va,dut.mem_wdata);
                    pushes=pushes+1;
                end
                tick();
            end
            if (pc !== 'h80000008 || upc !== 'h7fe || pushes != 2 || !psl[26])
                $fatal(1,"KSNV PC=%h uPC=%h pushes=%d PSL=%h",pc,upc,pushes,psl);
            fault_test=0;
        end
    endtask
    task exception_frame(input reserved, input [1:0] mode);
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
            if (reserved) begin
                case (mode)
                    1: stream=96'h9f7dfd;       // MOVO
                    2: stream=96'h0474feff;     // VMS shutdown BUGW
                    3: stream=96'h12345678fdff; // BUGL
                    default: stream=96'hffff;
                endcase
            end else stream={88'hfffe8f,6'h2f,mode};
            stream[71:64]=8'h57;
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
                end else if (mem_valid && va != 'h1a00 && va !== (reserved ? 'h1010 : 'h1040+4*mode))
                    $fatal(1,"unexpected read %h",va);
                tick();
            end
            if (pc !== 'h80000008 || upc !== 'h7fe || pushes != (reserved ? 2 : 3))
                $fatal(1,"exception frame PC=%h uPC=%h pushes=%d",pc,upc,pushes);
            fault_test=0;
        end
    endtask
    // An interval interrupt arrives as the translation for the next
    // instruction fails. The ISP is on a different, valid page.
    task interrupted_fetch;
        integer n,pushes;
        begin
            fault_test=1; invalid_page=1; pushes=0;
            reset=1; ready=0; mem_ready=1;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[15]='h80000200;
            dut.rf[14]='h80000100;
            dut.rf[20]='h80000180;
            dut.rf[26]='h1000;
            dut.rf[30]='hff001a00;
            dut.rf[43]=0;
            dut.slr='h7e00;
            dut.mapen=1;
            stream=0; ready=1;
            stream[71:64]=8'h57;
            #1;
            for(n=0;n<60 && !(dut.denied && dut.dispatch);n=n+1) tick();
            if (!dut.fault_fetch || !dut.denied) $fatal(1,"expected a rejected text PTE");
            dut.clock_pending=1;
            #1;
            for(n=0;n<100 && !unsupported;n=n+1) begin
                if (mem_valid && mem_write) begin
                    if (va !== 'h217c-4*pushes ||
                        dut.mem_wdata !== (pushes==0 ? 32'd0 : 32'h80000200))
                        $fatal(1,"interrupt frame %h %h",va,dut.mem_wdata);
                    pushes=pushes+1;
                end
                tick();
            end
            if (pc!=='h80000008 || pushes!=2 || upc!=='h7fe || dut.denied)
                $fatal(1,"interrupted fetch PC=%h uPC=%h pushes=%d",pc,upc,pushes);
            invalid_page=0; fault_test=0;
        end
    endtask

    task instruction_fault(input [31:0] dividend, divisor, input [3:0] reason,
                           input [7:0] op=8'h47);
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
            dut.rf[43]='h001f0040;
            dut.rf[0]=divisor;
            dut.rf[1]=dividend;
            dut.rf[2]='hdeadbeef;
            dut.slr='h7e00;
            dut.mapen=1;
            // DIVx2 R0,R1 or DIVF3 R0,R1,R2. BPT and XFC have no operands.
            stream=reason==2 ? {16'h5150,op} : {24'h525150,op};
            // Reserved EMOD source or POLY degree 32, before any writeback.
            if (op=='h74 || op=='h54) stream={40'h5352040050,op};
            if (op=='h75 || op=='h55) stream={24'h662050,op};
            if (op=='h54 || op=='h55) stream={stream[87:0],8'hfd};
            stream[71:64]=8'h57;
            ready=1;
            #1;
            for(n=0;n<220 && !unsupported;n=n+1) begin
                if (mem_valid && mem_write) begin
                    if (va !== 'h217c-4*pushes) $fatal(1,"instruction fault stack");
                    case (pushes)
                        0: if (dut.mem_wdata !== (reason==2 ? 'h001f0042 : 'h001f0040))
                            $fatal(1,"instruction fault saved PSL %h",dut.mem_wdata);
                        1: if (dut.mem_wdata !== (reason==2 ? 'h80000003 : 'h80000000)) $fatal(1,"saved PC");
                        2: if (dut.mem_wdata !== {28'b0,reason}) $fatal(1,"instruction fault parameter %h",dut.mem_wdata);
                    endcase
                    pushes=pushes+1;
                end else if (mem_valid && va != 'h1a00 && va !== (op==3 ? 'h102c : op=='hfc ? 'h1014 : reason==0 ? 'h1018 : 'h1034))
                    $fatal(1,"unexpected read %h",va);
                tick();
            end
            if (pc !== 'h80000008 || upc !== 'h7fe || pushes != (reason==0 ? 2 : 3) ||
                (reason==2 && dut.rf[1]!==dividend) || dut.rf[2] !== 'hdeadbeef)
                $fatal(1,"instruction fault PC=%h uPC=%h pushes=%d",pc,upc,pushes);
            fault_test=0;
        end
    endtask
    task halt(input mapped, input [2:0] mode);
        integer n, pushes;
        reg [31:0] old_psl, old_pc;
        begin
            reset=1; ready=0; reads=0; stream=0;
            tick(); reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            old_psl={5'b0,mode,24'h000009};
            old_pc=mapped ? 'h80000000 : 'h20040000;
            dut.rf[15]=old_pc;
            dut.rf[43]=old_psl;
            dut.rf[14]='h12345678;
            dut.rf[20]='habcdef00;
            dut.rf[16]='h80000180;
            dut.rf[26]='h1000;
            stream[71:64]=8'h57;
            fault_test=mode[1:0]!=0;
            dut.rf[30]='hff001a00;
            dut.slr='h7e00;
            dut.mapen=mapped;
            left_data='ha4000010;
            ready=1; #1;
            for(n=0;n<80 && upc!='h180 && !unsupported;n=n+1) tick();
            if (upc!=='h180 || pc!==old_pc+1) $fatal(1,"HALT entry %h %h",upc,pc);
            if (mode[1:0]!=0) begin
                // Reserved instruction faults switch to KSP and back up PC.
                pushes=0;
                for(n=0;n<120 && !unsupported;n=n+1) begin
                    if (mem_valid && mem_write) begin
                        if (va!=='h217c-4*pushes || dut.mem_wdata!==(pushes==0 ? old_psl : old_pc))
                            $fatal(1,"HALT fault frame %h %h",va,dut.mem_wdata);
                        pushes=pushes+1;
                    end else if (mem_valid && va!=='h1a00 && va!=='h1010)
                        $fatal(1,"HALT fault vector %h",va);
                    tick();
                end
                if (pc!=='h80000008 || upc!=='h7fe || pushes!=2 || !dut.mapen)
                    $fatal(1,"privileged HALT PC=%h uPC=%h pushes=%d",pc,upc,pushes);
                fault_test=0;
            end else begin
                ready=0;
                for(n=0;n<60 && !request && !unsupported;n=n+1) tick();
                if (!request || pc!=='h20040000 || psl!=='h041f0000 || dut.mapen ||
                    dut.savepc!==old_pc+1 || dut.savepsl!==(old_psl | (mapped ? 'h8600 : 'h600)) ||
                    dut.rf[mode[2] ? 20 : 16]!=='h12345678 ||
                    dut.sp!==(mode[2] ? 'h12345678 : 'habcdef00))
                    $fatal(1,"HALT restart uPC=%h PC=%h PSL=%h SAVPC=%h SAVPSL=%h SP=%h",upc,pc,psl,dut.savepc,dut.savepsl,dut.sp);
            end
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

    // GPX console checks the column against its limit, then tests the
    // row. TST must clear the borrow from CMP before a BLSSU.
    task automatic check_tst(input [7:0] op, input [31:0] value, input [3:0] cc);
        integer n;
        begin
            reset=1; ready=0; mem_ready=1; reads=0;
            tick(); reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            dut.rf[0]=value;
            stream={48'd0,16'h5750,op,24'h0100d1};
            ready=1; #1;
            for(n=0;n<100 && !unsupported;n=n+1) tick();
            if(!unsupported || psl[3:0]!==cc)
                $fatal(1,"CMP then %h on %h: NZVC %b expected %b",op,value,psl[3:0],cc);
        end
    endtask

    initial begin
        check_tst(8'hd5,1,0);
        check_tst(8'hb5,32'h12340000,4);
        check_tst(8'h95,32'h00000080,8);
        $display("PASS CVAX TSTB, TSTW and TSTL clear carry after CMPL");
        for(integer i=0;i<3;i++) instruction_fault('h12345678,0,2,8'h86+(i<<5));
        instruction_fault(0,0,0,8'h03);
        instruction_fault(0,0,0,8'hfc);
        `include "tests/vax_adawi.svh"
        `include "tests/vax_index.svh"
        $display("PASS CVAX BPT, XFC, ADAWI, INDEX and range trap frames");
        halt(0,0); halt(0,4); halt(1,0); halt(1,4);
        halt(1,1); halt(1,2); halt(1,3);
        $display("PASS HALT console restart, mapped and unmapped stacks, privileged instruction faults");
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
        page_probe(0,0,0,0,32'h98000011);
        page_probe(1,0,1,0,32'h98000011);
        page_probe(0,1,1,0,32'h98000011);
        page_probe(1,1,1,0,32'h98000011);
        // Invalid KW pages give TNV (accessible to kernel) or ACV
        // (inaccessible to executive) depending on the requested mode.
        page_probe(0,0,0,0,32'h10000011);
        page_probe(0,0,1,1,32'h10000011);
        // LOAD.ID for MOVL immediate can span a page in EXEC phase.
        split_fetch(4,1);
        split_fetch(1,0); split_fetch(2,0); split_fetch(3,0); split_fetch(4,0); split_fetch(5,0);
        restart_movc();
        specifier_fault(0);
        specifier_fault(1);
        memory_fault(1,0,0,8'h00);
        memory_fault(0,0,1,8'h60);
        memory_fault(0,0,1,8'h61);
        memory_fault(0,1,1,8'h60);
        stack_probe_retry();
        procedure_call(1,0);
        procedure_call(0,1);
        machine_check();
        emulate_string('h08,4);
        emulate_string('h09,4);
        emulate_string('h0b,4);
        emulate_string('h20,4);
        emulate_string('h22,4);
        emulate_string('h24,5);
        emulate_string('h26,5);
        emulate_string('h2e,6);
        emulate_string('h2f,6);
        emulate_string('h36,3);
        emulate_string('h38,4);
        emulate_string('hf8,6);
        emulate_string('hf9,3);
        emulate_string('h34,3);
        emulate_string('h35,3);
        emulate_string('h39,4);
        emulate_string('h37,4);
        emulate_string('h21,6);
        emulate_string('h23,6);
        emulate_string('h25,6);
        emulate_string('h27,6);
        tbchk(1);
        tbchk(0);
        leave_mapping();
        invalid_kernel_stack();
        exception_frame(0,0);
        exception_frame(0,1);
        exception_frame(0,2);
        exception_frame(0,3);
        exception_frame(1,0);
        exception_frame(1,1);
        exception_frame(1,2);
        exception_frame(1,3);
        interrupted_fetch();
        instruction_fault(0,'h8000,0,'h74);
        instruction_fault(0,'h8000,0,'h54);
        instruction_fault(0,'h4080,0,'h75);
        instruction_fault(0,'h4010,0,'h55);
        instruction_fault('h4080,0,9);
        instruction_fault('h4080,'h8000,0);
        instruction_fault('h7f80,'h4000,8);
        instruction_fault('h0080,'h4100,10);
        memory_fault(0,0,0,8'h60);
        memory_fault(0,0,0,8'h70);
        memory_fault(0,0,0,8'h80);
        memory_fault(0,0,0,8'h85);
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
        run('h5261407e,4,3,'h1000); // MOVAQ (R1)[R0],R2
        if (dut.rf[2] !== 'h1018 || reads != 0) $fatal(1,"MOVAQ %h",dut.rf[2]);
        run('h05b90fb8,4,0,0); // BISPSW #15 then BICPSW #5
        if (psl !== 'h041f000a) $fatal(1,"PSW masking %h",psl);
        run('h525098,3,'h80,0);
        if (dut.rf[2] !== 'hffffff80 || psl[3:0] !== 8) $fatal(1,"CVTBL %h %h",dut.rf[2],psl);
        run('h525032,3,'h8001,0);
        if (dut.rf[2] !== 'hffff8001 || psl[3:0] !== 8) $fatal(1,"CVTWL %h %h",dut.rf[2],psl);
        run('h5250f7,3,'h7758,0);
        if (dut.rf[2] !== 'hface7758 || psl[3:0] !== 0) $fatal(1,"CVTLW %h %h",dut.rf[2],psl);
        run('h5250f6,3,'h80,0);
        if (dut.rf[2] !== 'hface0080 || psl[3:0] !== 10) $fatal(1,"CVTLB overflow %h %h",dut.rf[2],psl);
        run('h525150c7,4,10000,123456);
        if (dut.rf[2] !== 12) $fatal(1,"DIVL3 %h",dut.rf[2]);
        run('h5150c6,3,-7,32);
        if (dut.rf[1] !== -4) $fatal(1,"DIVL2 %h",dut.rf[1]);
        run(48'h5125db2550da,6,'hffffff70,0); // MTPR R0,CADR then MFPR CADR,R1
        if (dut.rf[1] !== 'h7c) $fatal(1,"CADR mask %h",dut.rf[1]);
        run('h5125db,3,0,0);
        if (dut.rf[1] !== 'h0c) $fatal(1,"CADR reset %h",dut.rf[1]);
        run('h1550da,3,'h0104,0); // MTPR R0,SISR with two requests pending
        if (dut.rf[31] !== 'h104 || dut.hsir !== 8)
            $fatal(1,"SISR %h HSIR %h",dut.rf[31],dut.hsir);
        run('h140dda,3,0,0); // MTPR #13,SIRR
        if (dut.rf[31] !== 'h2000 || dut.hsir !== 13)
            $fatal(1,"SIRR %h HSIR %h",dut.rf[31],dut.hsir);
        run('h5100d801b8,5,0,-1); // BISPSW #1, ADWC #0,R1
        if (dut.rf[1] !== 0 || psl[3:0] !== 5) $fatal(1,"ADWC %h %h",dut.rf[1],psl);
        run('h5100d901b8,5,0,0);
        if (dut.rf[1] !== -1 || psl[3:0] !== 9) $fatal(1,"SBWC %h %h",dut.rf[1],psl);
        run('h520351507a,5,-7,9);
        if ({dut.rf[3],dut.rf[2]} !== -64'd60) $fatal(1,"EMUL %h %h",dut.rf[3],dut.rf[2]);
        run('h535250037b,5,1,1);
        if (dut.rf[2] !== 'h55555555 || dut.rf[3] !== 2) $fatal(1,"EDIV %h %h",dut.rf[2],dut.rf[3]);
        run('h5050f78f79,5,'h10000,0);
        if (dut.rf[0] !== 128 || dut.rf[1] !== 0) $fatal(1,"ASHQ %h %h",dut.rf[0],dut.rf[1]);
        run('h52500179,4,'h80000000,0);
        if (dut.rf[2] !== 0 || dut.rf[3] !== 1 || psl[3:0] !== 0) $fatal(1,"ASHQ left %h %h %h",dut.rf[2],dut.rf[3],psl);
        // CMPZV #4,#4,R0,#0. The literal must not undo an
        // imaginary autoincrement of R0 before extracting bits 7:4.
        run(48'h0000500404ed,5,'h7f6fe911,0);
        if (psl[3:0] !== 0 || dut.rf[0] !== 'h7f6fe911) $fatal(1,"CMPZV literal");
        run(48'h0000500404ed,5,'h7f6fe901,0);
        if (psl[3:0] !== 4 || dut.rf[0] !== 'h7f6fe901) $fatal(1,"CMPZV zero");
        // Exercise both halves of each coefficient and result. G ignores
        // the low five extension bits. Both extensions supply half an ULP.
        wide_fp(0,1,0,0,64'h0002000000004080,'h4100,'h4140,64'h00010000000041a0,0);
        wide_fp(1,1,0,0,64'h0002000000004010,'h4020,'h4028,64'h0001000000004034,0);
        for (integer pair=0;pair<4;pair=pair+1) begin
            wide_fp(0,0,pair[1],pair[0],'h40c0,64'h000100000000c0c0,'h80,96'h000900000000bf80_fffffffe,8);
            wide_fp(1,0,pair[1],pair[0],'h4018,64'h000100000000c018,'h801f,96'h000900000000bff0_fffffffe,8);
        end
        if ($test$plusargs("simh_vectors")) simh_cases();
        // POLYF R0,#1,(R1) with coefficients 1, 3 and x=2.
        left_data='h4080; right_data='h4140;
        run(48'h61015055,4,'h4100,'h3000);
        if (psl[3:0]!==0 || dut.rf[0]!=='h41a0 || dut.rf[1]!==0 || dut.rf[2]!==0 || dut.rf[3]!=='h3008)
            $fatal(1,"POLYF %h %h %h %h",dut.rf[0],dut.rf[1],dut.rf[2],dut.rf[3]);
        // EMODF R0,#0,R1,R2,R3. 1.5 * -1.5 = -2 and -0.25.
        run(48'h535251005054,6,'h40c0,'hc0c0);
        if (dut.rf[2]!==-2 || dut.rf[3]!=='hbf80 || psl[3:0]!==8)
            $fatal(1,"EMODF %h %h CC %h",dut.rf[2],dut.rf[3],psl[3:0]);
        // CFPA operands pass through the DEC specifier flows and FPA.DATA.
        run(48'h0050506e,3,1,0);
        if ({dut.rf[1],dut.rf[0]} !== 64'h4080 || psl[3:0]!==0) $fatal(1,"CVTLD %h %h",dut.rf[1],dut.rf[0]);
        run(48'h0052506e,3,-3,0);
        if ({dut.rf[3],dut.rf[2]} !== 64'hc140 || psl[3:0]!==8) $fatal(1,"CVTLD negative");
        run(48'h0052506a,3,'h4140,0);
        if (dut.rf[2]!==3) $fatal(1,"CVTDL");
        run(48'h00525068,3,'h4140,0);
        if (dut.rf[2]!=='hface0003) $fatal(1,"CVTDB");
        run(48'h00500860,3,'h4080,0);
        if ({dut.rf[1],dut.rf[0]}!==64'h4100) $fatal(1,"ADDD2 %h %h",dut.rf[1],dut.rf[0]);
        run(48'h0052100861,4,0,0);
        if ({dut.rf[3],dut.rf[2]}!==64'h4140) $fatal(1,"ADDD3");
        run(48'h0052100867,4,0,0);
        if ({dut.rf[3],dut.rf[2]}!==64'h4100) $fatal(1,"DIVD3");
        run(48'h0052100845,4,0,0);
        if (dut.rf[2]!=='h4100) $fatal(1,"MULF3");
        cvtgf_stack();
        run(48'h525033fd,4,'h4010,0);
        if (dut.rf[2]!=='h4080 || psl[3:0]!==0) $fatal(1,"CVTGF %h",dut.rf[2]);
        run(48'h525099fd,4,'h4080,0);
        if ({dut.rf[3],dut.rf[2]}!==64'h4010) $fatal(1,"CVTFG %h",dut.rf[2]);
        run(48'h0052504efd,4,1,0);
        if ({dut.rf[3],dut.rf[2]}!==64'h4010) $fatal(1,"CVTLG %h",dut.rf[2]);
        run(48'h0052100841fd,5,0,0);
        if ({dut.rf[3],dut.rf[2]}!==64'h4028) $fatal(1,"ADDG3");
        run(48'h00500871,3,'h4100,0);
        if (psl[3:0]!==8) $fatal(1,"CMPD");
        run(48'h005073,2,'hc100,0);
        if (psl[3:0]!==8) $fatal(1,"TSTD");
        run(48'h00025008084f,6,32'h4080,0);
        if (dut.rf[0]!==32'h4100 || psl[2:1]!==0) $fatal(1,"ACBF fallthrough %h",dut.rf[0]);
        run(48'h00025008184f,8,32'h4080,0);
        if (dut.rf[0]!==32'h4100 || psl[2:1]!==0) $fatal(1,"ACBF branch %h",dut.rf[0]);
        $display("PASS F/D/G conversion, compare and arithmetic via FPA.DATA");
        compare_string(48'h65640129,1,1,4);
        compare_string(48'h65640129,1,2,9);
        compare_string(48'h65010364012d,2,2,4);
        compare_string(48'h65010364002d,0,3,4);
        compare_string(48'h65000364012d,1,0,9);
        compare_string(48'h65010364012d,'hff,1,8);
        compare_string(48'h65000364002d,0,0,4);
        $display("PASS CVAX CMPC3 and CMPC5 data, fill, flags and pointers");
        compare(5,5,4);
        watch_fetch();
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
        $display("PASS CVAX deferred compares, signed multiply, translation, split fetch/data, MOVC3 restart, fault frames, RLOG, CHMK, probes, TBCHK and procedure calls");
        $finish;
    end
endmodule
