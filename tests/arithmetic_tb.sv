// Enter BO.CHECK_ROM with the DD header at offset 2. End each isolated
// instruction with HALT and inspect architectural state before console entry.
module arithmetic_tb #(parameter IMAGE="build/init.hex");
    reg rx_valid=0;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address, wbus;
    wire [3:0] lanes;
    wire [31:0] payload;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] ram[0:7];
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE(IMAGE)) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(rx_valid), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(ram[memory_address[4:2]]),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_lanes(lanes), .memory_write_data(payload),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error),
        .unsupported(unsupported), .wbus(wbus));
    integer stores,lane,loads,read_traps,write_traps;
    bit monitor_emul, sysgen_case, ediv_inline;
    always @(posedge clk) if(!reset) begin
        if(cpu.trap && cpu.vector_bits==1) read_traps<=read_traps+1;
        if(cpu.trap && cpu.vector_bits==5) write_traps<=write_traps+1;
        if(memory_ready && !memory_write && !cpu.prefetch) begin
            if(monitor_emul) begin
                if(memory_address!==(loads==0 ? 24 : loads==1 ? 16 : 28))
                    $fatal(1,"MONITOR EMUL read %h",memory_address);
            end else if(ediv_inline) begin
                if(memory_address!==28) $fatal(1,"EDIV divisor address %h",memory_address);
            end else if(sysgen_case) begin
                if(memory_address!==(loads==0 ? 24 : 16)) $fatal(1,"SETPARAMS read %h",memory_address);
            end else if(memory_address!==((cpu.bit_branch && cpu.osr==8'h8f) ? 4 : 16+loads*4)) $fatal(1,"read address %h",memory_address);
            loads<=loads+1;
        end
    end
    always @(posedge clk) begin
        if(memory_ready && memory_write) begin
            if(cpu.narrow && (lanes!==(cpu.ir=='hf7 ? 4'b0011 : 4'b0001) ||
               payload[7:0]!==ram[4][7:0] || (cpu.ir=='hf7 && payload[15:8]!==ram[4][15:8])))
                $fatal(1,"narrow write lanes %b payload %h",lanes,payload);
            // ASHQ with zero count writes low, then enters MOVQ (p.243).
            if(memory_address!==(cpu.bit_branch && cpu.osr==8'h8f ? 4 : cpu.ir==8'h7d ? 24 :
                (cpu.ediv && cpu.osr[7] && cpu.osr[4] && cpu.osr!=8'h9f) ||
                (cpu.sob && cpu.osr[7] && cpu.osr[4] && cpu.osr!=8'h9f) ||
                (cpu.insert_field && cpu.osr[7] && cpu.osr[4]) ||
                ((cpu.arithmetic || cpu.clear_op) && (cpu.osr==8'h9e || cpu.osr==8'hbf)) ||
                (cpu.ashl && cpu.osr[7] && cpu.osr[4] && cpu.osr!=8'h9f) || (cpu.acb && (cpu.osr==8'hdf || cpu.osr==8'hcf)) || (cpu.ir==8'hc0 && cpu.osr==8'hbc) || (cpu.ir[7:1]==7'h79 && cpu.osr!=8'h9f) ||
                (cpu.unary && cpu.osr[7] && cpu.osr[4] && (cpu.osr==8'h9e || cpu.osr[6:5]!=0)) || (cpu.ir==8'hdd && cpu.osr==8'h65) ? 20 : 16)+
               ((cpu.ashq && $signed(cpu.scratch[24][7:0]) < -63 && stores==2) ? 0 :
                (cpu.ashq && cpu.scratch[24][7:0]==0 && stores>0) ? stores-1 : stores)*4) $fatal(1,"unexpected store %h",memory_address);
            for(lane=0;lane<4;lane=lane+1)
                if(lanes[lane]) ram[memory_address[4:2]][8*lane+:8]<=payload[8*lane+:8];
            stores<=stores+1;
        end
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) begin
            if(memory_address>=32) $fatal(1,"access %h",memory_address);
            delay_count<=delay_count+1'b1;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    task check_op(input [7:0] op, input [31:0] lhs, rhs);
        integer n;
        reg [32:0] result;
        reg signed [32:0] wide;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={rhs[15:0],8'h8f,op};
            ram[2]={op[0]?8'h57:8'h00,8'h5e,rhs[31:16]};
            ram[3]=0; ram[4]=0;
            cpu.scratch[38]=lhs;
            cpu.scratch[31]='hdeadcafe;
            enter('h81e); tick(); enter('h817);
            n=0;
            while(address!=='h310 && n<80) begin
                if ($test$plusargs("trace") && commit)
                    $display("uPC %h PC %h wb %h mdr %h q %h",address,pc,wbus,cpu.mdr,cpu.q);
                if (parity_error!==0 || unsupported===1) $fatal(1,"uPC %h PC %h",address,pc);
                tick(); n=n+1;
            end
            result=op[1] ? {1'b0,lhs}-{1'b0,rhs} : {1'b0,lhs}+{1'b0,rhs};
            wide=op[1] ? $signed(lhs)-$signed(rhs) : $signed(lhs)+$signed(rhs);
            flags={result[31],result[31:0]==0,wide[32]!=wide[31],result[32]};
            if (address!=='h310 || pc!==(op[0]?14:13) || cpu.nzvc!==flags ||
                cpu.scratch[38]!==(op[0]?lhs:result[31:0]) ||
                cpu.scratch[31]!==(op[0]?result[31:0]:32'hdeadcafe))
                $fatal(1,"op %h %h %h expected %h NZVC %h got SP %h R7 %h NZVC %h PC %h at %h",
                    op,lhs,rhs,result,flags,cpu.scratch[38],cpu.scratch[31],cpu.nzvc,pc,address);
        end
    endtask
    // R2 is the source. Use both R3 and a PC-relative destination,
    // with unrelated high bytes to expose accidental longword updates.
    task deferred_add;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]='h0cbc08c0; // ADDL2 #8,@12(AP)
            ram[2]=0; ram[3]=0; ram[4]=20; ram[5]='hfffffff8;
            cpu.scratch[36]=4;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=0;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error || unsupported || !cpu.present) $fatal(1,"deferred ADDL2 at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==10 || loads!=2 || stores!=1 || ram[4]!==20 ||
               ram[5]!==0 || cpu.scratch[36]!==4 || cpu.nzvc!==5)
                $fatal(1,"deferred ADDL2 result %h NZVC %h",ram[5],cpu.nzvc);
        end
    endtask
    task sized(input [7:0] op, input bit memory_dest, input integer offset,
               input [31:0] lhs,rhs, input bit carry=1);
        integer n,bits;
        reg [63:0] mask,expected,original;
        reg signed [63:0] product;
        reg [32:0] wide;
        reg [3:0] flags;
        reg [7:0] spec;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0; read_traps=0; write_traps=0;
            bits=8<<op[6:5];
            mask=32'hffffffff>>(32-bits);
            original=(64'hf198736ba55ac33c & ~(mask<<(8*offset))) | ((lhs & mask)<<(8*offset));
            spec=memory_dest ? 8'haf : 8'h53;
            ram[0]='h44440000;
            ram[1]={memory_dest ? 8'd8+offset[7:0] : 8'b0,spec,8'h52,op};
            if(op[4:1]==11)
                ram[1]={8'd0,memory_dest ? 8'd9+offset[7:0] : 8'b0,spec,op};
            ram[2]=0; ram[3]=0; {ram[5],ram[4]}=original;
            cpu.scratch[26]=rhs; cpu.scratch[27]=original[31:0];
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=op[7:1]==7'h6c ? {3'b0,carry} : 0;
            n=0;
            while(address!=='h310 && n<100) begin
                if($test$plusargs("trace") && commit)
                    $display("%h pc %h mdr %h q %h wb %h",address,pc,cpu.mdr,cpu.q,wbus);
                if(parity_error!==0 || unsupported===1) $fatal(1,"op %h at %h",op,address);
                tick(); n=n+1;
            end
            wide=op[1] ? {1'b0,lhs&mask[31:0]}-{1'b0,rhs&mask[31:0]} : {1'b0,lhs&mask[31:0]}+{1'b0,rhs&mask[31:0]};
            product=$signed(lhs)*$signed(rhs);
            if(op[4:0]==6) wide=$signed(lhs)/$signed(rhs);
            if(op[4:0]==4) wide=product[32:0];
            if(op[4:0]==12) wide=(lhs^rhs)&mask[31:0];
            if(op[4:0]==10) wide=(lhs & ~rhs)&mask[31:0];
            if(op[4:0]==8) wide=(lhs|rhs)&mask[31:0];
            if(op[4:1]==11) wide=op[0] ? {1'b0,lhs&mask[31:0]}-1 : {1'b0,lhs&mask[31:0]}+1;
            if(op==8'hd8 && carry) wide=wide+1'b1;
            if(op==8'hd9) wide={1'b0,lhs}-{1'b0,rhs}-{32'b0,carry};
            expected=(original & ~(mask<<(8*offset))) | ((wide[31:0]&mask)<<(8*offset));
            flags={wide[bits-1],(wide[31:0]&mask)==0,
                   (lhs[bits-1]^wide[bits-1]) && (lhs[bits-1]^rhs[bits-1]^!op[1]),wide[bits]};
            if(op==8'hd9) flags[1]=(lhs[31]^rhs[31]) && (lhs[31]^wide[31]);
            if(op[4:0]==4)
                flags[1:0]={product < -(64'sd1<<(bits-1)) || product >= (64'sd1<<(bits-1)),1'b0};
            if(op[4:0]==6)
                flags[1:0]={lhs==(-32'd1<<(bits-1)) && rhs==32'hffffffff,1'b0};
            if(op[4:1]==4 || op[4:1]==5 || op[4:1]==6) flags[1:0]=0;
            if(op[4:1]==11) flags[1:0]={
                (lhs&mask)==((32'd1<<(bits-1))-(op[0] ? 0 : 1)),wide[bits]};
            if(address!=='h310 || pc!==((memory_dest ? 10 : 9)-(op[4:1]==11)) || stores!=(memory_dest ? 1+(offset+bits/8>4) : 0) || loads!=stores ||
               read_traps!=(offset+bits/8>4) || write_traps!=read_traps ||
               {ram[5],ram[4]}!==(memory_dest ? expected : original) ||
               cpu.scratch[27]!==(memory_dest ? original[31:0] : expected[31:0]) || cpu.nzvc!==flags)
                $fatal(1,"op %h memory %b offset %d got %h %h flags %h expected %h %h PC %h",
                       op,memory_dest,offset,ram[4],cpu.scratch[27],cpu.nzvc,expected,flags,pc);
            // Export only after the independent arithmetic checks have passed.
            // PC points past the following HALT on the KA750.
            if ($test$plusargs("vax_vectors"))
                $display("VAXVECTOR %h %h %h %h %h %h %h %h %h",
                    ram[1],rhs,original,op[7:1]==7'h6c ? carry : 1'b0,
                    cpu.scratch[26],cpu.scratch[27],{ram[5],ram[4]},cpu.nzvc,pc-2);
        end
    endtask
    task extended_product(input [1:0] dest, input signed [31:0] x,y,z);
        integer n;
        reg signed [63:0] product;
        reg [63:0] result;
        reg memory_dest;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]='h5251507a;
            memory_dest=dest!=0;
            ram[2]=dest==3 ? 'h8e : dest==2 ? 'h7e : memory_dest ? 'h63 : 'h54;
            ram[3]=0;
            cpu.scratch[38]=dest==2 ? 24 : 16;
            product=$signed(x)*$signed(y);
            product=product+$signed(z);
            {ram[5],ram[4]}=~product;
            cpu.scratch[24]=x; cpu.scratch[25]=y; cpu.scratch[26]=z; cpu.scratch[27]=16;
            {cpu.scratch[29],cpu.scratch[28]}=~product;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<110 && address!=='h310;n=n+1) begin
                if($test$plusargs("em") && commit)
                    $display("%h mdr %h d %h q %h wb %h carry %h",address,cpu.mdr,cpu.d,cpu.q,wbus,cpu.flow.alkc);
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"EMUL uPC %h PC %h",address,pc);
                tick();
            end
            result=memory_dest ? {ram[5],ram[4]} : {cpu.scratch[29],cpu.scratch[28]};
            if(address!=='h310 || pc!==11 || cpu.scratch[38]!==(dest==3 ? 24 : 16) || result!==product || loads!=0 ||
               stores!==(memory_dest ? 2 : 0) || cpu.nzvc!=={product[63],~|product,2'b0})
                $fatal(1,"EMUL %h * %h + %h PC %h got %h want %h NZVC %h",x,y,z,pc,result,product,cpu.nzvc);
        end
    endtask
    // DIVL2 #4096,R0. At 048E the previous XB word still looks
    // like a literal. The register specifier is in the next fetch.
    task divide_aligned(input [31:0] code, dividend, expected, input bit longword);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]=code; ram[2]=longword ? 4096 : 'h50; ram[3]='h50;
            cpu.scratch[24]=dividend;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error) $fatal(1,"DIV2 immediate at %h PC %h",address,pc);
                tick();
            end
            if(address!=='h310 || pc!==(longword ? 15 : 11) || cpu.scratch[24]!==expected || cpu.nzvc!==0 || stores!=0)
                $fatal(1,"DIV2 aligned uPC %h PC %h R0 %h CC %h",address,pc,cpu.scratch[24],cpu.nzvc);
        end
    endtask
    task divide_zero(input [7:0] opcode);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={16'h0053,8'h52,opcode}; ram[2]=0;
            cpu.scratch[26]=0; cpu.scratch[27]='h12345678;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<50 && address!=='hfb8;n=n+1) begin
                if(unsupported || parity_error) $fatal(1,"DIV zero at %h",address);
                tick();
            end
            // Stop at IE.INT.DBZ. The exception code is a separate path.
            if(address!=='hfb8 || cpu.scratch[27]!=='h12345678 || stores!=0)
                $fatal(1,"DIV zero op %h uPC %h R3 %h",opcode,address,cpu.scratch[27]);
        end
    endtask
    task divide_three(input [7:0] opcode, input signed [31:0] dividend, divisor,
                      input bit to_memory, immediate);
        integer n, bits;
        reg [31:0] mask, quotient, expected;
        reg [3:0] flags;
        reg overflow;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            bits=8<<opcode[6:5];
            mask=32'hffffffff>>(32-bits);
            overflow=divisor==-1 && dividend==(-32'sd1<<(bits-1));
            quotient=divisor==0 || overflow ? dividend : dividend/divisor;
            expected=('ha55ac33c & ~mask) | (quotient & mask);
            flags={quotient[bits-1],(quotient&mask)==0,overflow,1'b0};
            ram[0]='h44440000;
            ram[1]={to_memory ? 8'h64 : 8'h53,8'h52,8'h55,opcode};
            ram[2]=0; ram[4]='ha55ac33c;
            if(immediate) begin
                // DIV3 R5,#dividend,R3 or (R4). Keep the register source
                // different so an incorrect IRDX load cannot go unnoticed.
                ram[1][23:16]='h8f;
                ram[1][31:24]=dividend[7:0];
                ram[3]=0;
                case(bits)
                    8: ram[2][7:0]=to_memory ? 8'h64 : 8'h53;
                    16: ram[2][15:0]={to_memory ? 8'h64 : 8'h53,dividend[15:8]};
                    32: ram[2]={to_memory ? 8'h64 : 8'h53,dividend[31:8]};
                endcase
            end
            cpu.scratch[26]=immediate ? ~dividend : dividend; cpu.scratch[27]='ha55ac33c;
            cpu.scratch[28]=16; cpu.scratch[29]=divisor;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<120 && address!=='h310 && address!=='hfb8;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"DIV3 at %h",address);
                tick();
            end
            if(address!==(divisor==0 ? 'hfb8 : 'h310) || pc!==((divisor==0 ? 8 : 10)+(immediate ? bits/8 : 0)) ||
               cpu.scratch[26]!==(immediate ? ~dividend : dividend) || cpu.scratch[29]!==divisor ||
               cpu.scratch[27]!==(to_memory ? 'ha55ac33c : expected) ||
               ram[4]!==(to_memory ? expected : 'ha55ac33c) ||
               (divisor!=0 && cpu.nzvc!==flags))
                $fatal(1,"DIV3 %h %h / %h PC %h R3 %h RAM %h expected %h CC %h",
                       opcode,dividend,divisor,pc,cpu.scratch[27],ram[4],expected,cpu.nzvc);
        end
    endtask
    task divide_cases;
        reg [7:0] opcode;
        reg signed [31:0] minimum;
        integer i;
        begin
            for(i=0;i<3;i=i+1) begin
                opcode=8'h86+(i<<5);
                minimum=-(1<<((8<<i)-1));
                divide_zero(opcode);
                divide_three(opcode+1,37,3,0,0);
                divide_three(opcode+1,37,3,0,1);
                divide_three(opcode+1,-37,3,1,1);
                divide_three(opcode+1,-37,3,1,0);
                divide_three(opcode+1,37,-3,0,0);
                divide_three(opcode+1,-37,-3,1,0);
                divide_three(opcode+1,0,1,0,0);
                divide_three(opcode+1,minimum,-1,0,0);
                divide_three(opcode+1,minimum,1,1,0);
                divide_three(opcode+1,47,0,0,0);
                sized(opcode,0,0,13,3);
                sized(opcode,0,0,minimum+1,-1);
                sized(opcode,0,0,-minimum-1,7);
                sized(opcode,0,0,-minimum-1,minimum);
                sized(opcode,0,0,minimum,-minimum-1);
                sized(opcode,0,0,-13,3);
                sized(opcode,0,0,13,-3);
                sized(opcode,0,0,-13,-3);
                sized(opcode,0,0,minimum,1);
                sized(opcode,0,0,minimum,-1);
                sized(opcode,0,0,minimum,minimum);
                sized(opcode,0,0,minimum+1,minimum);
                sized(opcode,0,0,minimum,-3);
                sized(opcode,0,0,0,minimum);
                sized(opcode,1,0,-13,3);
                sized(opcode,1,3,minimum,-1);
            end
            $display("PASS DIV2 and DIV3 byte, word and longword signed quotients, overflow, memory and NZVC");
        end
    endtask
    task multiply_three(input [7:0] op, input bit memory_dest, input signed [31:0] x,y);
        integer n,bits;
        reg [31:0] mask,expected;
        reg signed [63:0] product;
        reg overflow;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={memory_dest ? 8'h64 : 8'h53,8'h52,8'h51,op};
            ram[2]=0; ram[3]=0; ram[4]='hdeadbeef;
            cpu.scratch[25]=x; cpu.scratch[26]=y;
            cpu.scratch[27]=ram[4]; cpu.scratch[28]=16;
            bits=8<<op[6:5]; mask=32'hffffffff>>(32-bits);
            product=x*y;
            expected=(ram[4]&~mask)|(product[31:0]&mask);
            overflow=product < -(64'sd1<<(bits-1)) || product >= (64'sd1<<(bits-1));
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<110 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"MUL3 op %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==10 || loads!=0 || stores!=memory_dest ||
               cpu.scratch[25]!==x || cpu.scratch[26]!==y || cpu.scratch[28]!==16 ||
               cpu.scratch[27]!==(memory_dest ? 32'hdeadbeef : expected) ||
               ram[4]!==(memory_dest ? expected : 32'hdeadbeef) ||
               cpu.nzvc!=={expected[bits-1],(expected&mask)==0,overflow,1'b0})
                $fatal(1,"MUL3 %h PC %h mem %h R3 %h want %h flags %h",op,pc,ram[4],cpu.scratch[27],expected,cpu.nzvc);
        end
    endtask
    task indexed_product_quotient(input [7:0] op);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // MUL3/DIV3 R1,R2,(R3)[R4]. The base follows in a fresh XB.
            ram[0]='h44440000; ram[1]={24'h445251,op}; ram[2]='h63;
            ram[4]='hdeadbeef;
            cpu.scratch[25]=3; cpu.scratch[26]=12;
            cpu.scratch[27]=16-(2<<op[6:5]); cpu.scratch[28]=2;
            expected=(ram[4] & (32'hffffffff << (8<<op[6:5]))) | (op[1] ? 4 : 36);
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported!==0 || !cpu.present)
                    $fatal(1,"indexed op %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==11 || loads!=0 || stores!=1 || ram[4]!==expected ||
               cpu.nzvc!==0 || cpu.scratch[27]!==16-(2<<op[6:5]) || cpu.scratch[28]!==2)
                $fatal(1,"indexed op %h PC %h mem %h want %h CC %h",op,pc,ram[4],expected,cpu.nzvc);
        end
    endtask
    task multiply_cases;
        reg [7:0] opcode;
        reg signed [31:0] minimum;
        integer i;
        begin
            for(i=0;i<3;i=i+1) begin
                opcode=8'h84+(i<<5);
                indexed_product_quotient(opcode+1);
                indexed_product_quotient(opcode+3);
                minimum=-(1<<((8<<i)-1));
                multiply_three(opcode+1,0,-4,3);
                multiply_three(opcode+1,1,minimum,-1);
                multiply_three(opcode+1,0,minimum,2);
                multiply_three(opcode+1,1,0,3);
                sized(opcode,0,0,4,3);
                sized(opcode,0,0,-4,3);
                sized(opcode,0,0,4,-3);
                sized(opcode,0,0,-4,-3);
                sized(opcode,0,0,minimum,1);
                sized(opcode,0,0,1,minimum);
                sized(opcode,0,0,minimum,-1);
                sized(opcode,0,0,minimum,2);
                sized(opcode,0,0,minimum,0);
                sized(opcode,0,0,minimum,minimum);
                sized(opcode,0,0,minimum+1,3);
                sized(opcode,0,0,minimum+1,-3);
                sized(opcode,1,0,-4,3);
                sized(opcode,1,3,minimum,-1);
            end
            $display("PASS MULB2/3 MULW2/3 MULL2/3 signs, truncation, overflow, memory and NZVC");
        end
    endtask
    task compare_op(input [7:0] op, input bit memory_rhs, input [31:0] a,b);
        integer n,shift;
        reg signed [31:0] x,y;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={memory_rhs ? 16'h08af : 16'h0053,8'h52,op};
            ram[2]=0; ram[3]=0; ram[4]=b;
            cpu.scratch[26]=a; cpu.scratch[27]=b;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"CMP %h at %h",op,address);
                tick(); n=n+1;
            end
            shift=32-(8<<op[6:5]);
            x=a<<shift; y=b<<shift;
            flags=op[1] ? {x[31]&y[31],~|(x&y),2'b01} :
                          {x<y,x==y,1'b0,$unsigned(x)<$unsigned(y)};
            if(address!=='h310 || pc!==(memory_rhs ? 10 : 9) || stores!=0 || loads!=memory_rhs ||
               cpu.scratch[26]!==a || cpu.scratch[27]!==b || ram[4]!==b || cpu.nzvc!==flags)
                $fatal(1,"CMP %h mem %b %h %h NZVC %h expected %h PC %h",
                       op,memory_rhs,a,b,cpu.nzvc,flags,pc);
            if ($test$plusargs("vax_vectors"))
                $display("VAXVECTOR %h %h %h %h %h %h %h %h %h",ram[1],a,{32'd0,b},4'hf,
                         cpu.scratch[26],cpu.scratch[27],{32'd0,ram[4]},cpu.nzvc,pc-2);
        end
    endtask
    // Exercise both branch paths through the control store as well
    // as the exhaustive combinational truth table in branch_tb.
    task condition_branch(input [7:0] op, input [3:0] flags, input bit taken);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]={24'h000002,op}; ram[2]=0;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=flags;
            for(n=0;n<50 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"branch %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==(taken ? 10 : 8) || cpu.nzvc!==flags)
                $fatal(1,"branch %h PC %h flags %h",op,pc,cpu.nzvc);
            if ($test$plusargs("vax_vectors"))
                $display("VAXVECTOR %h %h %h %h %h %h %h %h %h",ram[1],32'b0,64'b0,flags,
                         32'b0,32'b0,64'b0,cpu.nzvc,pc-2);
        end
    endtask
    task clear_test(input [15:0] value);
        integer n;
        begin
            reset=1; tick(); reset=0;
            // CLRB R0 followed by TSTW R1. IRD1 also commits CLRB.
            ram[0]='h44440000; ram[1]='h51b55094; ram[2]=0;
            cpu.scratch[24]='h12345678; cpu.scratch[25]={16'hffff,value};
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<75 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"CLRB/TSTW at %h",address);
                if(cpu.ir=='hb5 && cpu.nzvc!==5)
                    $fatal(1,"CLRB flags %h",cpu.nzvc);
                tick();
            end
            if(address!=='h310 || pc!==10 || cpu.nzvc!=={value[15],value==0,2'b00} ||
               cpu.scratch[24]!=='h12345600 || cpu.scratch[25]!=={16'hffff,value})
                $fatal(1,"CLRB/TSTW PC %h flags %h R0 %h",pc,cpu.nzvc,cpu.scratch[24]);
        end
    endtask
    task acb_memory(input bit autoinc, input [31:0] initial_value);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            // ACBL #2,R2,(R1) or (R1)+,+2. A negative step reverses the test.
            ram[1]={autoinc ? 8'h81 : 8'h61,24'h5202f1};
            ram[2]=2; ram[3]=0; ram[4]=initial_value;
            cpu.scratch[25]=16; cpu.scratch[26]=-3;
            enter('h81e); tick(); enter('h817); cpu.nzvc=0;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"ACBL memory at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(initial_value>=5 ? 14 : 12) ||
               ram[4]!==initial_value-3 || loads!=1 || stores!=1 ||
               cpu.nzvc!==(initial_value==3 ? 4 : 0) || cpu.scratch[25]!==(autoinc ? 20 : 16))
                $fatal(1,"ACBL memory PC %h data %h flags %h pointer %h",pc,ram[4],cpu.nzvc,cpu.scratch[25]);
        end
    endtask
    task acb_displacement(input [7:0] opcode, input bit taken);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // ACB #2,#1,12(R4),+2. The modify cycle preserves adjacent bytes.
            ram[0]='h44440000;
            ram[1]={24'ha40102,opcode}; ram[2]='h0000020c; ram[3]=0;
            ram[4]=(opcode=='h9d ? 'h55aacc00 : opcode=='h3d ? 'h55aa0000 : 0)
                   | (taken ? 1 : 2);
            cpu.scratch[28]=4;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"ACB displacement at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(taken ? 15 : 13) || loads!=1 || stores!=1 ||
               ram[4]!==((opcode=='h9d ? 'h55aacc00 : opcode=='h3d ? 'h55aa0000 : 0) | (taken ? 2 : 3)) ||
               cpu.nzvc!==1 || cpu.scratch[28]!==4)
                $fatal(1,"ACB %h displacement PC %h data %h flags %h",opcode,pc,ram[4],cpu.nzvc);
        end
    endtask
    // EVKAA reaches OS.RED 0494 with a PC-relative modify operand.
    task acb_relative;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // ACBL #2,(R1),10(PC),+2. PC after the displacement is 10.
            ram[0]='h44440000; ram[1]='hcf6102f1; ram[2]='h0002000a; ram[3]=0;
            ram[4]=1; ram[5]=1; cpu.scratch[25]=16;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"relative ACBL at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==16 || ram[4]!==1 || ram[5]!==2 ||
               loads!=2 || stores!=1 || cpu.nzvc!==1)
                $fatal(1,"relative ACBL PC %h value %h flags %h",pc,ram[5],cpu.nzvc);
        end
    endtask
    task acb_indexed(input [15:0] old_index);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            // ACBW #1,#1,@5(PC)[R1],+1. Pointer at 16, word at 20.
            ram[1]='h4101013d; ram[2]='h010005df; ram[3]=0;
            ram[4]=18; ram[5]={16'h55aa,old_index};
            cpu.scratch[25]=1;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"indexed ACBW at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(old_index==1 ? 15 : 16) ||
               ram[5]!=={16'h55aa,old_index+16'd1} || loads!=2 || stores!=1 ||
               cpu.nzvc!==(old_index=='h7fff ? 4'hb : 4'h1) || cpu.scratch[25]!==1)
                $fatal(1,"indexed ACBW PC %h data %h flags %h",pc,ram[5],cpu.nzvc);
        end
    endtask
    task acb_register(input [7:0] opcode, input [31:0] index,step,limit);
        integer n,bits;
        reg [31:0] mask,result;
        reg taken,overflow;
        reg signed [31:0] signed_result,signed_limit;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={24'h535251,opcode}; // ACBx R1,R2,R3,+2
            ram[2]=2; ram[3]=0;
            cpu.scratch[25]=limit; cpu.scratch[26]=step; cpu.scratch[27]=index;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            bits=opcode=='h9d ? 8 : opcode=='h3d ? 16 : 32;
            mask='1; mask=mask>>(32-bits);
            result=(index&~mask)|((index+step)&mask);
            signed_result=result<<(32-bits);
            signed_limit=limit<<(32-bits);
            taken=step[bits-1] ? signed_result>=signed_limit : signed_result<=signed_limit;
            overflow=index[bits-1]==step[bits-1] && index[bits-1]!=result[bits-1];
            for(n=0;n<80 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error) $fatal(1,"ACB at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(taken ? 14 : 12) || cpu.scratch[27]!==result ||
               cpu.nzvc!=={signed_result[31],signed_result==0,overflow,1'b1})
                $fatal(1,"ACB %h %h + %h limit %h PC %h R3 %h flags %h",
                       opcode,index,step,limit,pc,cpu.scratch[27],cpu.nzvc);
        end
    endtask
    task absolute_counter(input [7:0] op);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // EVKAC uses AOBLSS R0,@#index,disp. End at equality.
            ram[0]='h44440000; ram[1]={24'h109f50,op};
            ram[2]='h01000000; ram[3]=0; ram[4]=3; cpu.scratch[24]=4;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"absolute AOB %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(op[0] ? 15 : 14) || ram[4]!==4 ||
               cpu.scratch[24]!==4 || loads!=1 || stores!=1 || cpu.nzvc!==1)
                $fatal(1,"absolute AOB PC %h count %h flags %h",pc,ram[4],cpu.nzvc);
        end
    endtask
    task memory_counter(input [7:0] op, input [31:0] limit, old_count,input bit disp=0);
        integer n;
        reg [31:0] result;
        reg taken;
        begin
            // Both PC-relative operands use R2. A stale Q or index
            // changes either the store address or the branch outcome.
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={24'h03cf42,op};
            ram[2]='h03cf4200; ram[3]='h100;
            if(disp) begin
                // Limit at 15(R2) and index at 19(R2), branch displacement +1.
                ram[1]={24'ha20fa2,op}; ram[2]='h0113; ram[3]=0;
            end
            ram[4]=limit; ram[5]=old_count; cpu.scratch[26]=1;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"memory AOB at %h",address);
                tick();
            end
            result=old_count+1;
            taken=$signed(result)<$signed(limit) || (op[0] && result==limit);
            if(address!=='h310 || pc!==((disp ? 12 : 16)+taken) || loads!==2 || stores!==1 ||
               ram[4]!==limit || ram[5]!==result || cpu.scratch[26]!==1 ||
               cpu.nzvc!=={result[31],result==0,old_count==32'h7fffffff,1'b1})
                $fatal(1,"memory AOB PC %h index %h Q %h flags %h",pc,ram[5],cpu.q,cpu.nzvc);
        end
    endtask
    // OS.MOD 119/11A. Exercise @4(AP) from BACKUP and the equivalent
    // PC-relative form. The pointer is always longword sized.
    task deferred_unary(input [7:0] op, input bit relative);
        integer n;
        reg [31:0] mask, expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={8'b0,relative ? 8'd9 : 8'd4,relative ? 8'hbf : 8'hbc,op};
            ram[2]=0; ram[3]=0; ram[4]=20; ram[5]='h1234ffff;
            cpu.scratch[36]=12;
            mask=op[6:5]==0 ? 'hff : op[6:5]==1 ? 'hffff : 'hffffffff;
            expected=(ram[5]&~mask) | ((ram[5]+(op[0] ? -1 : 1))&mask);
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"deferred INC/DEC at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || loads!==2 || stores!==1 ||
               ram[4]!==20 || ram[5]!==expected || cpu.scratch[36]!==12 ||
               cpu.nzvc!==(op[6:5]==2 ? 0 : op[0] ? 8 : 5))
                $fatal(1,"deferred %h PC %h data %h flags %h",op,pc,ram[5],cpu.nzvc);
        end
    endtask
    task indexed_unary(input [7:0] op);
        integer n;
        begin
            // INCW/DECW @5(PC)[R0]. Read a pointer at 16, then
            // modify the low half at 20 and preserve the high half.
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={24'h05ff40,op};
            ram[2]=0; ram[3]=0; ram[4]=16; ram[5]='hdead0001;
            cpu.scratch[24]=2;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"indexed INC/DEC at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==13 || loads!==2 || stores!==1 ||
               ram[4]!==16 || ram[5]!==(op[0] ? 'hdead0000 : 'hdead0002) ||
               cpu.scratch[24]!==2 || cpu.nzvc!==(op[0] ? 4 : 0))
                $fatal(1,"indexed %h PC %h data %h flags %h",op,pc,ram[5],cpu.nzvc);
        end
    endtask
    task indexed_limit(input [7:0] op, input [31:0] limit, input taken);
        integer n;
        begin
            // AOBxxx 3(PC)[R2],R1,+2. PC after displacement is 9.
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={24'h03cf42,op};
            ram[2]='h025100; ram[3]=0; ram[4]=limit;
            cpu.scratch[25]=3; cpu.scratch[26]=1;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"indexed AOB at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(taken ? 15 : 13) || loads!==1 || stores!==0 ||
               cpu.scratch[25]!==4 || cpu.scratch[26]!==1 || cpu.nzvc!==1)
                $fatal(1,"indexed AOB %h PC %h index %h",op,pc,cpu.scratch[25]);
        end
    endtask
    task add_branch(input [7:0] op, input [31:0] index,limit);
        integer n;
        reg [31:0] result;
        reg taken;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={8'h02,8'h52,8'h51,op};
            ram[2]=0; ram[3]=0;
            cpu.scratch[25]=limit; cpu.scratch[26]=index;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"AOB at %h",address);
                tick(); n=n+1;
            end
            result=index+1;
            taken=$signed(result)<$signed(limit) || (op[0] && result==limit);
            if(address!=='h310 || pc!==(taken ? 12 : 10) || cpu.scratch[26]!==result ||
               cpu.nzvc!=={result[31],result==0,index==32'h7fffffff,1'b1})
                $fatal(1,"AOB %h index %h limit %h PC %h flags %h",op,index,limit,pc,cpu.nzvc);
        end
    endtask
    task indexed_case(input [7:0] op, input integer scale, input bit hit);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // CASE 7-2*scale(PC)[R3],#5,#5. Selector at 16, table at 11.
            // Index 5 reads the displacement at 21, a miss skips to 23.
            ram[0]='h44440000;
            ram[1]={8'(7-2*scale),8'hcf,8'h43,op};
            ram[2]=scale==4 ? 'h000505ff : 'h00050500; ram[3]=0;
            ram[4]=hit ? 10 : 11; ram[5]='h00000d00; ram[6]=0;
            cpu.scratch[27]=2;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(parity_error || unsupported || !cpu.present)
                    $fatal(1,"indexed CASE %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==(hit ? 26 : 25) || cpu.nzvc!==(hit ? 4 : 0) ||
               stores!=0 || loads!=(hit ? 2 : 1) || cpu.scratch[27]!==2)
                $fatal(1,"indexed CASE %h hit %b PC %h flags %h loads %d",op,hit,pc,cpu.nzvc,loads);
        end
    endtask
    task case_branch(input [7:0] op, input bit reg_limit, input [31:0] selector, limit,
                     input [3:0] flags, input bit taken);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // CASE R2,#5,limit. An index of four selects the word at
            // 16. A miss skips all five entries without a data read.
            ram[0]='h44440000; ram[1]={reg_limit ? 8'h53 : limit[7:0],8'd5,8'h52,op};
            ram[2]=0; ram[3]=0; ram[4]=4; ram[5]=0;
            cpu.scratch[26]=selector; cpu.scratch[27]=limit;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"CASE at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(taken ? 14 : 20) || cpu.nzvc!==flags ||
               stores!=0 || loads!=taken)
                $fatal(1,"CASE %h reg %b selector %h limit %h PC %h flags %h expected %h",
                       op,reg_limit,selector,limit,pc,cpu.nzvc,flags);
        end
    endtask
    // BIS3 R0,R1,base[R2]. The index must survive a deferred base fetch.
    // Point all modes at byte 16 so the bus monitor checks every access.
    task deferred_widen;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // MOVZWL #60,@(SP)+ fetches a longword pointer from the stack.
            ram[0]='h44440000; ram[1]='h009e3c3c; ram[2]=0;
            ram[4]=16; ram[5]='hcafebabe;
            cpu.scratch[38]=16;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"deferred MOVZWL at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || stores!==1 || loads!==1 ||
               ram[4]!==60 || ram[5]!=='hcafebabe || cpu.scratch[38]!==20)
                $fatal(1,"deferred MOVZWL PC %h data %h SP %h",pc,ram[4],cpu.scratch[38]);
        end
    endtask
    task indexed_increment_source(input [7:0] op, input integer width, input [31:0] expected);
        integer n,indirect;
        begin
            for(indirect=0;indirect<2;indirect=indirect+1) begin
                reset=1; tick(); reset=0; stores=0; loads=0;
                // MOVx (R6)+[R1],R0 or MOVx @(SP)+[R1],R0.
                ram[0]='h44440000; ram[1]={8'h50,indirect==1 ? 8'h9e : 8'h86,8'h41,op};
                ram[2]=0; ram[3]=0;
                ram[4]=indirect==1 ? 20-width : 32'h89abcdef; ram[5]='h89abcdef;
                cpu.scratch[24]='h12345678; cpu.scratch[25]=1;
                cpu.scratch[30]=16-width; cpu.scratch[38]=16;
                enter('h81e); tick(); enter('h817); cpu.nzvc=7;
                for(n=0;n<100 && address!=='h310;n=n+1) begin
                    if(unsupported || parity_error || !cpu.present)
                        $fatal(1,"indexed increment %h at %h",op,address);
                    tick();
                end
                if(address!=='h310 || pc!==10 || stores!==0 || loads!==1+indirect ||
                   cpu.scratch[24]!==expected || cpu.scratch[25]!==1 || cpu.nzvc!==9 ||
                   cpu.scratch[30]!==(indirect==1 ? 16-width : 16) ||
                   cpu.scratch[38]!==(indirect==1 ? 20 : 16))
                    $fatal(1,"indexed increment %h indirect %d PC %h result %h R6 %h SP %h CC %h",
                           op,indirect,pc,cpu.scratch[24],cpu.scratch[30],cpu.scratch[38],cpu.nzvc);
            end
        end
    endtask
    task indexed_widen(input [7:0] opcode, input [31:0] expected);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // Convert R1 into @#8[R0]. The destination is a longword.
            ram[0]='h44440000; ram[1]={24'h9f4051,opcode}; ram[2]=8;
            ram[3]=0; ram[4]='hdeadbeef; ram[5]='hcafebabe;
            cpu.scratch[24]=2; cpu.scratch[25]='h12348081;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"indexed widen %h at %h",opcode,address);
                tick();
            end
            if(address!=='h310 || pc!==14 || stores!==1 || loads!==0 ||
               ram[4]!==expected || ram[5]!=='hcafebabe || cpu.scratch[24]!==2 ||
               cpu.nzvc!=={expected[31],2'b0,opcode==8'h3c || opcode==8'h9a})
                $fatal(1,"widen %h PC %h word %h CC %h",opcode,pc,ram[4],cpu.nzvc);
        end
    endtask
    task indexed_write(input [7:0] opcode, spec);
        integer n, width, base, final_base, bytes;
        reg [31:0] mask;
        reg deferred;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            width=1<<opcode[6:5];
            mask=32'hffffffff>>(32-width*8);
            ram[0]='h44440000;
            ram[1]={8'h42,8'h51,8'h50,opcode};
            ram[2]=spec; ram[3]=0;
            ram[4]=16-2*width;
            ram[5]='hdeadbeef;
            bytes=1; deferred=0;
            base=16-2*width;
            case(spec)
                8'h83: final_base=base+width;
                8'h73: begin final_base=base; base=base+width; end
                8'h63: final_base=base;
                8'ha3: begin base=base+3; final_base=base; ram[2][15:8]=-3; bytes=2; end
                8'haf: begin final_base=base; ram[2][15:8]=base-10; bytes=2; end
                8'h9f: begin final_base=base; {ram[3][7:0],ram[2][31:8]}=base; bytes=5; end
                8'h93: begin deferred=1; base=16; final_base=20; end
                8'hb3: begin deferred=1; base=20; final_base=20; ram[2][15:8]=-4; bytes=2; end
                8'hff: begin deferred=1; final_base=base; ram[2][31:8]=3; bytes=5; end
                default: $fatal(1,"invalid indexed test");
            endcase
            cpu.scratch[24]='hf0000080; cpu.scratch[25]='h08010401;
            cpu.scratch[26]=2; cpu.scratch[27]=base;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"indexed %h %h at %h",opcode,spec,address);
                tick();
            end
            if(address!=='h310 || pc!==10+bytes || stores!==1 || loads!==deferred ||
               ram[4]!==('hf8010481&mask) || ram[5]!=='hdeadbeef ||
               cpu.scratch[26]!==2 || cpu.scratch[27]!==final_base ||
               cpu.nzvc!==((width==2) ? 1 : 9))
                $fatal(1,"indexed %h %h PC %h R3 %h word %h CC %h",opcode,spec,pc,cpu.scratch[27],ram[4],cpu.nzvc);
        end
    endtask
    // BISL3 R0,R1,@disp(PC) or @disp(R3). Fetch the pointer at
    // address 16 before overwriting it. Check the adjacent word too.
    task deferred_bis(input [7:0] spec);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={spec,8'h51,8'h50,8'hc9};
            ram[2]=spec==8'hff ? 4 : 32'hfffffff8;
            ram[3]=0; ram[4]=16; ram[5]='hdeadbeef;
            cpu.scratch[24]='hf0000080; cpu.scratch[25]='h08010401;
            cpu.scratch[27]=24;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"deferred BISL3 %h at %h",spec,address);
                tick();
            end
            if(address!=='h310 || pc!==14 || stores!==1 || loads!==1 ||
               ram[4]!=='hf8010481 || ram[5]!=='hdeadbeef ||
               cpu.scratch[27]!==24 || cpu.nzvc!==9)
                $fatal(1,"deferred BISL3 %h PC %h data %h CC %h",spec,pc,ram[4],cpu.nzvc);
        end
    endtask
    // CLRW @7(PC)[R0]. The negative scaled index brings the
    // destination back to the pointer. Preserve its upper halfword.
    task indexed_clear(input indexed_mode);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]=indexed_mode ? 32'h07df40b4 : 32'h0006ffd4; ram[2]=0; ram[3]=0;
            ram[4]=indexed_mode ? 'h10010 : 16; ram[5]='hdeadbeef;
            cpu.scratch[24]='hffff8000;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=9;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"indexed CLRW at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(indexed_mode ? 11 : 12) || stores!==1 || loads!==1 ||
               ram[4]!==(indexed_mode ? 'h10000 : 0) || ram[5]!=='hdeadbeef ||
               cpu.scratch[24]!=='hffff8000 || cpu.nzvc!==5)
                $fatal(1,"indexed CLRW PC %h data %h CC %h",pc,ram[4],cpu.nzvc);
            $display("PASS deferred CLR indexed=%b",indexed_mode);
        end
    endtask
    task narrow_case(input [7:0] op, input [31:0] value, input mem);
        integer n;
        reg [31:0] mask, expected, source, extended;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={8'b0,mem ? 8'h81 : 8'h51,mem ? 8'h80 : 8'h50,op};
            ram[2]=0; ram[3]=0; ram[4]='habcdef10;
            cpu.scratch[24]=mem ? 16 : value;
            cpu.scratch[25]=mem ? 16 : ram[4];
            // Memory form uses the same address for source and destination.
            if(mem) ram[4]=value;
            mask=op=='hf7 ? 'hffff : 'hff;
            expected=((mem ? value : 'habcdef10)&~mask)|(value&mask);
            source=op=='h33 ? {{16{value[15]}},value[15:0]} : value;
            extended=op=='hf7 ? {{16{value[15]}},value[15:0]} : {{24{value[7]}},value[7:0]};
            flags={extended[31],extended==0,extended!=source,1'b0};
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<130 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"CVT %h at %h PC %h",op,address,pc);
                tick();
            end
            if(address!=='h310 || pc!==9 || loads!==mem || stores!==mem ||
               (mem ? ram[4] : cpu.scratch[25])!==expected || cpu.nzvc!==flags ||
               (mem && (cpu.scratch[24]!== (op=='h33 ? 18 : 20) || cpu.scratch[25]!== (op=='hf7 ? 18 : 17))))
                $fatal(1,"CVT %h mem %b src %h PC %h R0 %h R1 %h data %h flags %h want %h",
                       op,mem,value,pc,cpu.scratch[24],cpu.scratch[25],ram[4],cpu.nzvc,flags);
        end
    endtask
    task narrow_cases;
        integer i;
        reg [7:0] op;
        reg [31:0] sign;
        begin
            for(i=0;i<6;i=i+1) begin
                op=i<2 ? 8'h33 : i<4 ? 8'hf6 : 8'hf7;
                sign=op=='hf7 ? 'h8000 : 'h80;
                narrow_case(op,0,i[0]);
                narrow_case(op,sign-1,i[0]);
                narrow_case(op,sign,i[0]);
                narrow_case(op,-sign,i[0]);
                narrow_case(op,-sign-1,i[0]);
                narrow_case(op,'h1234ffff,i[0]);
                narrow_case(op,sign<<1,i[0]);
            end
            $display("PASS CVTWB/CVTLB/CVTLW signed boundaries, registers, autoincrement and NZVC");
        end
    endtask
    task indexed_bic_source;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // BICL3 #00FF00FF,@3(PC)[R1],R2. PC=13 after displacement.
            ram[0]='h44440000; ram[1]='h00ff8fcb; ram[2]='hbf4100ff;
            ram[3]='h00005203; ram[4]=16; ram[5]='h89abcdef;
            cpu.scratch[25]=1; cpu.scratch[26]=0;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=7;
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"indexed BICL3 at %h PC %h",address,pc);
                tick();
            end
            if(address!=='h310 || pc!==16 || loads!==2 || stores!==0 ||
               cpu.scratch[25]!==1 || cpu.scratch[26]!=='h8900cd00 || cpu.nzvc!==9)
                $fatal(1,"indexed BICL3 PC %h data %h flags %h",pc,cpu.scratch[26],cpu.nzvc);
            $display("PASS BICL3 immediate mask and indexed deferred second operand");
        end
    endtask
    task indexed_cases;
        integer i;
        reg [7:0] opcode;
        begin
            for(i=0;i<3;i=i+1) begin
                opcode=8'h89+(i<<5);
                indexed_write(opcode,8'hff);
                indexed_write(opcode,8'h63);
                indexed_write(opcode,8'h83);
                indexed_write(opcode,8'h73);
                indexed_write(opcode,8'ha3);
                indexed_write(opcode,8'haf);
                indexed_write(opcode,8'h9f);
                indexed_write(opcode,8'h93);
                indexed_write(opcode,8'hb3);
            end
            indexed_clear(1);
            indexed_clear(0);
            deferred_bis(8'hff);
            deferred_bis(8'hf3);
            $display("PASS deferred BISL3 with PC and general register displacements");
            $display("PASS indexed BIS3 byte, word, longword with nine base modes");
        end
    endtask
    task packet_writes;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // MOVZBL #255,(R5)+ then CLRQ (R5)+.
            ram[0]='h44440000; ram[1]='h85ff8f9a; ram[2]='h857c; ram[3]=0;
            ram[4]=-1; ram[5]=-1; ram[6]=-1; ram[7]=-1;
            cpu.scratch[29]=16;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"packet at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==12 || cpu.nzvc!==5 || stores!=3 || loads!=0 ||
               ram[4]!==255 || ram[5]!==0 || ram[6]!==0 || ram[7]!==32'hffffffff ||
               cpu.scratch[29]!==28)
                $fatal(1,"packet writes PC %h R5 %h data %h %h %h",pc,cpu.scratch[29],ram[4],ram[5],ram[6]);
        end
    endtask
    task indexed_quad_move(input bit store,input [7:0] base);
        integer n;
        reg [63:0] value;
        reg [31:0] before_base,after_base;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            // MOVQ 8(R10)[R4],R2 and reverse. Also exercise -(R10),
            // (R10)+ and (R10) as the base with the same scaled index.
            ram[1]=store ? {base,24'h44527d} : {base=='haa ? 8'd8 : 8'h52,base,16'h447d};
            ram[2]=base=='haa ? (store ? 8 : 'h52) : 0; ram[3]=0;
            value=64'h80000001_12345678;
            {ram[5],ram[4]}=value; ram[6]=0; ram[7]=0;
            {cpu.scratch[27],cpu.scratch[26]}=store ? value : 0;
            before_base=(store ? 24 : 16)-8+(base=='h7a ? 8 : base=='haa ? -8 : 0);
            after_base=before_base+(base=='h7a ? -8 : base=='h8a ? 8 : 0);
            cpu.scratch[34]=before_base; cpu.scratch[28]=1;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<140 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"indexed MOVQ store %b base %h at %h",store,base,address);
                tick();
            end
            if(address!=='h310 || pc!==(base=='haa ? 11 : 10) || cpu.nzvc!==9 ||
               stores!==(store ? 2 : 0) || loads!==(store ? 0 : 2) ||
               {cpu.scratch[27],cpu.scratch[26]}!==value || cpu.scratch[34]!==after_base ||
               cpu.scratch[28]!==1 || {ram[7],ram[6]}!==(store ? value : 0))
                $fatal(1,"indexed MOVQ store %b base %h PC %h R10 %h flags %h",store,base,pc,cpu.scratch[34],cpu.nzvc);
        end
    endtask
    task quad_immediate(input [63:0] value, input bit mem);
        integer n;
        begin
            reset=1; tick(); reset=0; loads=0; stores=0;
            // OS.QRED-IMMEDIATE takes the low longword first.
            ram[0]='h44440000; ram[1]={value[15:0],16'h8f7d};
            ram[2]=value[47:16]; ram[3]={8'b0,mem ? 8'h64 : 8'h52,value[63:48]};
            ram[4]=0;
            {ram[7],ram[6]}=~value;
            {cpu.scratch[27],cpu.scratch[26]}=~value;
            cpu.scratch[28]=24;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"MOVQ immediate at %h PC %h",address,pc);
                tick();
            end
            if(address!=='h310 || pc!==17 || loads!==0 || stores!==(mem ? 2 : 0) ||
               cpu.nzvc!=={value[63],~|value,2'b01} ||
               {ram[7],ram[6]}!==(mem ? value : ~value) ||
               {cpu.scratch[27],cpu.scratch[26]}!==(mem ? ~value : value))
                $fatal(1,"MOVQ immediate %h PC %h CC %h R3:R2 %h %h data %h %h",
                       value,pc,cpu.nzvc,cpu.scratch[27],cpu.scratch[26],ram[7],ram[6]);
        end
    endtask
    task quad_extra(input bit clear, input bit stack_dest);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            // CLRQ R2 / CLRQ -(SP) / MOVQ @4(AP),R2
            ram[1]=clear ? (stack_dest ? 'h7e7c : 'h527c) : 'h5204bc7d;
            ram[2]=0; ram[3]=0; ram[4]=20; ram[5]='hdeadbeef; ram[6]=1;
            cpu.scratch[36]=12; cpu.scratch[38]=24;
            {cpu.scratch[27],cpu.scratch[26]}=64'hffffffffffffffff;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hf;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"quad at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(clear ? 8 : 10) || cpu.nzvc!==(clear ? 5 : 1) ||
               loads!==(clear ? 0 : 3) || stores!==(stack_dest ? 2 : 0) ||
               cpu.scratch[38]!==(stack_dest ? 16 : 24) ||
               (stack_dest && {ram[5],ram[4]}!==0) ||
               (!stack_dest && {cpu.scratch[27],cpu.scratch[26]}!==(clear ? 64'b0 : 64'h1deadbeef)))
                $fatal(1,"quad clear %b stack %b PC %h flags %h",clear,stack_dest,pc,cpu.nzvc);
        end
    endtask
    task quad_source(input [7:0] spec);
        integer n;
        bit indirect;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            indirect=spec!='h7b;
            ram[0]='h44440000; ram[1]={8'b0,8'h51,spec,8'h7d};
            ram[2]=0; ram[3]=0;
            if(spec=='hbf) ram[1]='h5109bf7d;
            ram[4]=20;
            if(indirect) {ram[6],ram[5]}=64'h87654321ffff1234;
            else {ram[5],ram[4]}=64'h87654321ffff1234;
            cpu.scratch[35]=spec=='h7b ? 24 : 16;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"MOVQ %h at %h",spec,address);
                tick();
            end
            if(address!=='h310 || pc!==(spec=='hbf ? 10 : 9) || stores!=0 ||
               loads!=2+indirect || {cpu.scratch[26],cpu.scratch[25]}!==64'h87654321ffff1234 ||
               cpu.scratch[35]!==(spec=='h9b ? 20 : 16) || cpu.nzvc!==9)
                $fatal(1,"MOVQ %h PC %h R11 %h loads %d result %h %h",spec,pc,cpu.scratch[35],loads,cpu.scratch[26],cpu.scratch[25]);
        end
    endtask
    task quad_pointer(input bit indirect);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // EVKAA 6CE9 writes MOVQ #1,@W^disp(PC). Pointer at 16.
            ram[0]='h44440000;
            ram[1]=indirect ? 'h0091017d : 'h07df017d;
            ram[2]=0; ram[3]=0; ram[4]=24; ram[6]=-1; ram[7]=-1;
            cpu.scratch[25]=16;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error || unsupported || !cpu.present)
                    $fatal(1,"MOVQ pointer %b at %h",indirect,address);
                tick();
            end
            if(address!=='h310 || pc!==(indirect ? 9 : 11) || loads!=1 || stores!=2 ||
               ram[4]!==24 || {ram[7],ram[6]}!==64'd1 || cpu.nzvc!==1 ||
               cpu.scratch[25]!==(indirect ? 20 : 16))
                $fatal(1,"MOVQ pointer %b PC %h R1 %h data %h %h",indirect,pc,cpu.scratch[25],ram[7],ram[6]);
        end
    endtask
    task move_quad(input bit memory_dest, input [3:0] source_mode, input [63:0] data);
        integer n;
        reg [63:0] result;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // MOVQ 9(PC),R2 or MOVQ 9(PC),15(PC).
            ram[0]='h44440000;
            ram[1]={memory_dest ? 8'haf : 8'h52,8'd9,8'haf,8'h7d};
            ram[2]=memory_dest ? 15 : 0; ram[3]=0;
            if(source_mode==4) begin
                ram[1]='h08bc547d; ram[2]=0;
                cpu.scratch[36]=8;
                {cpu.scratch[29],cpu.scratch[28]}=data;
            end
            if(source_mode==10) begin
                ram[1]={8'b0,memory_dest ? 8'h7e : 8'h52,2'b0,data[5:0],8'h7d};
                ram[2]=0; cpu.scratch[38]=32;
            end
            if(source_mode==9) begin
                // MOVQ @#16,R2 or MOVQ @#16,@#24
                ram[1]='h00109f7d;
                ram[2]=memory_dest ? 32'h189f0000 : 32'h00520000;
            end
            if(source_mode==8) begin
                // MOVQ R4,(R7)+
                ram[1]='h0087547d; ram[2]=0;
                {cpu.scratch[29],cpu.scratch[28]}=data; cpu.scratch[31]=24;
            end
            if(source_mode==6) begin
                // MOVQ -8(R11),(R5)
                ram[1]='h65f8ab7d; ram[2]=0;
                cpu.scratch[35]=24; cpu.scratch[29]=24;
            end
            if(source_mode==7) begin
                // MOVQ 9(PC),-(SP)
                ram[1][31:24]='h7e;
                ram[2]=0; cpu.scratch[38]=32;
            end
            if(source_mode==5) begin
                ram[1]=memory_dest ? 32'h10af607d : 32'h0052607d;
                ram[2]=0;
                cpu.scratch[24]=16;
            end
            if(source_mode==3) begin
                // MOVQ (R0)+,R2 or (R0)+,16(PC)
                ram[1]=memory_dest ? 32'h10af807d : 32'h0052807d;
                ram[2]=0;
                cpu.scratch[24]=16;
            end
            if(source_mode==2) begin
                // MOVQ -8(R11),R2 or -8(R11),15(PC)
                ram[1][23:8]=16'hf8ab;
                cpu.scratch[35]=24;
            end
            if(source_mode==1) begin
                // MOVQ R4,-8(R6) or MOVQ R4,R2
                ram[1]=memory_dest ? 32'hf8a6547d : 32'h0052547d;
                ram[2]=0;
                cpu.scratch[30]=32;
                {cpu.scratch[29],cpu.scratch[28]}=data;
            end
            {ram[5],ram[4]}=data; {ram[7],ram[6]}=~data;
            if(source_mode==4) ram[4]=24;
            {cpu.scratch[27],cpu.scratch[26]}=~data;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hf;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if($test$plusargs("quad") && commit)
                    $display("%h pc %h mdr %h q %h wb %h va %h",address,pc,cpu.mdr,cpu.q,wbus,cpu.va);
                if(parity_error!==0 || unsupported===1) $fatal(1,"MOVQ at %h",address);
                tick();
            end
            result=memory_dest ? {ram[7],ram[6]} : {cpu.scratch[27],cpu.scratch[26]};
            if(address!=='h310 || pc!==(source_mode==10 ? 9 : source_mode==9 ? (memory_dest ? 17 : 13) : source_mode==8 ? 9 : 10+memory_dest-source_mode[0]-(source_mode==4 || source_mode==6)) ||
               cpu.nzvc!=={data[63],~|data,2'b01} || result!==data ||
               stores!=(memory_dest ? 2 : 0) || loads!=((source_mode==1 || source_mode==8 || source_mode==10) ? 0 : source_mode==4 ? 1 : 2) ||
               {ram[5],ram[4]}!==(source_mode==4 ? {data[63:32],32'd24} : data) ||
               (source_mode==8 && cpu.scratch[31]!==32) ||
               ((source_mode==7 || (source_mode==10 && memory_dest)) && cpu.scratch[38]!==24) ||
               (source_mode==5 && cpu.scratch[24]!==16) ||
               (source_mode==3 && cpu.scratch[24]!==24) ||
               (source_mode==1 && {cpu.scratch[29],cpu.scratch[28]}!==data))
                $fatal(1,"MOVQ mem %b PC %h got %h expected %h flags %h",memory_dest,pc,result,data,cpu.nzvc);
        end
    endtask
    // OS.VADD pp.1108–1109. A direct base advances one byte, a
    // deferred pointer advances four. Each field occupies bits 8–15.
    task field_base(input [7:0] op,spec);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={spec,8'd8,8'd8,op};
            ram[2]=spec=='h9f ? 16 : 32'h54;
            ram[3]=spec=='h9f ? 'h54 : 0;
            ram[4]='hffff80ff; ram[5]='hffff80ff;
            if(spec=='h98) ram[4]=20;
            cpu.scratch[32]=spec=='h78 ? 17 : 16;
            case(op)
                'hea: expected=15;
                'heb: expected=8;
                'hec,'hee: expected='hffffff80;
                default: expected='h80;
            endcase
            cpu.scratch[28]=(op=='hec || op=='hed) ? expected : 'hdeadbeef;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"field base %h %h at %h",op,spec,address);
                tick();
            end
            if(address!=='h310 || pc!==(spec=='h9f ? 15 : 11) ||
               cpu.scratch[32]!==(spec=='h98 ? 20 : spec=='h88 ? 17 : 16) ||
               loads!==(spec=='h98 ? 2 : 1) || stores!=0 || cpu.scratch[28]!==expected ||
               cpu.nzvc!==(op=='hee ? 9 : op=='hef ? 1 : op=='hec || op=='hed ? 4 : 0))
                $fatal(1,"field base %h %h PC %h R8 %h R4 %h flags %h loads %d",
                       op,spec,pc,cpu.scratch[32],cpu.scratch[28],cpu.nzvc,loads);
        end
    endtask
    task field_store(input [7:0] op, spec);
        integer n, end_pc;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={24'h520800,op};
            ram[2]=spec; ram[3]=0; ram[4]='hfeedface;
            cpu.scratch[26]='h80; cpu.scratch[38]=16;
            end_pc=11;
            case(spec)
                'h7e: cpu.scratch[38]=20;
                'haf: begin ram[2]='h06af; end_pc=12; end
                'hae: begin ram[2]='h04ae; cpu.scratch[38]=12; end_pc=12; end
                'h9f: begin ram[2]='h109f; end_pc=15; end
            endcase
            case(op)
                'hea: expected=7;
                'heb: expected=0;
                'hee: expected='hffffff80;
                default: expected='h80;
            endcase
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"field store %h at %h",spec,address);
                tick();
            end
            if(address!=='h310 || pc!==end_pc || loads!=0 || stores!=1 ||
               cpu.scratch[38]!==(spec=='h8e ? 20 : spec=='hae ? 12 : 16) ||
               cpu.nzvc!==(op=='hee ? 9 : op=='hef ? 1 : 0) || ram[4]!==expected)
                $fatal(1,"field store %h %h PC %h data %h SP %h NZVC %h",op,spec,pc,ram[4],cpu.scratch[38],cpu.nzvc);
        end
    endtask
    task find_first(input bit memory_base, input [7:0] pos,size, input [63:0] data, input bit clear_bit=0);
        integer n,expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={memory_base ? 8'h62 : 8'h52,size,pos,clear_bit ? 8'heb : 8'hea};
            ram[2]='h54; ram[3]=0;
            {ram[5],ram[4]}=data;
            cpu.scratch[26]=memory_base ? 16 : ram[4];
            cpu.scratch[27]=ram[5]; cpu.scratch[28]='hfeedface;
            expected=pos;
            while(expected<pos+size && data[expected]==clear_bit) expected=expected+1;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hf;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"find bit %b at %h",clear_bit,address);
                tick();
            end
            if(address!=='h310 || pc!==11 || cpu.nzvc!==(expected==pos+size ? 4 : 0) ||
               stores!=0 || loads!=(memory_base && size!=0 ? (pos+size>32 ? 2 : 1) : 0) ||
               cpu.scratch[28]!==expected)
                $fatal(1,"find bit %b mem %b pos %d size %d PC %h got %h expected %h flags %h",
                       clear_bit,memory_base,pos,size,pc,cpu.scratch[28],expected,cpu.nzvc);
        end
    endtask
    task oversized_field(input [7:0] op, input bit bad_position=0);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]=bad_position ? {8'h52,8'd1,8'd32,op} : {8'h62,8'd33,8'd0,op};
            ram[2]='h54; ram[3]=0;
            cpu.scratch[26]=16; cpu.scratch[28]='hfeedface;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='hff8;n=n+1) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"oversized field %h at %h",op,address);
                tick();
            end
            if(address!=='hff8 || stores!=0 || loads!=0 || cpu.scratch[28]!=='hfeedface)
                $fatal(1,"field %h failed to fault before data access",op);
        end
    endtask
    task compare_field(input [7:0] width,input bit sign_extend, input bit memory_base, input [7:0] pos, input [31:0] rhs);
        integer n;
        reg [31:0] field;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={memory_base ? 8'h62 : 8'h52,width,pos,sign_extend ? 8'hec : 8'hed};
            ram[2]='h54; ram[3]=0;
            ram[4]='hfedcba98; ram[5]='h76543210;
            cpu.scratch[26]=memory_base ? 16 : ram[4];
            cpu.scratch[27]=ram[5]; cpu.scratch[28]=rhs;
            field=({ram[5],ram[4]}>>pos);
            field=field<<(32-width);
            if(sign_extend) field=$signed(field)>>>(32-width);
            else field=field>>(32-width);
            flags={$signed(field)<$signed(rhs),field==rhs,1'b0,field<rhs};
            enter('h81e); tick(); enter('h817);
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"field compare at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==11 || cpu.nzvc!==flags || stores!=0 ||
               loads!=(memory_base && width!=0 ? (pos+width>32 ? 2 : 1) : 0) || cpu.scratch[2]!==field)
                $fatal(1,"field compare mem %b pos %d PC %h value %h expected %h flags %h expected %h",
                       memory_base,pos,pc,cpu.scratch[2],field,cpu.nzvc,flags);
        end
    endtask
    // OS.VADD 139/13A -> 4D6. Fetch a longword pointer, then a
    // field straddling two longwords. Include a negative displacement.
    task deferred_field(input bit relative, signed_field, input integer bytes);
        integer n;
        reg [7:0] spec;
        reg [31:0] displacement;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            spec=(bytes==1 ? 8'hb0 : bytes==2 ? 8'hd0 : 8'hf0) |
                 (relative ? 8'h0f : 8'h02);
            ram[0]='h44440000;
            ram[1]={spec,8'd8,8'd28,signed_field ? 8'hec : 8'hed};
            displacement=relative ? 16-(8+bytes) : -4;
            ram[2]=bytes==1 ? {16'b0,8'h54,displacement[7:0]} :
                   bytes==2 ? {8'b0,8'h54,displacement[15:0]} : displacement;
            ram[3]=bytes==4 ? 'h54 : 0;
            ram[4]=20; ram[5]='hf0000000; ram[6]='h8;
            cpu.scratch[26]=20; cpu.scratch[28]='h8f;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"OS.VADD %h at %h",spec,address);
                tick();
            end
            if(address!=='h310 || pc!==11+bytes || stores!=0 || loads!=3 ||
               cpu.scratch[26]!==20 || cpu.scratch[2]!==(signed_field ? 'hffffff8f : 'h8f) ||
               cpu.nzvc!==(signed_field ? 8 : 4))
                $fatal(1,"deferred field %h PC %h loads %d field %h NZVC %h",
                       spec,pc,loads,cpu.scratch[2],cpu.nzvc);
        end
    endtask
    task deferred_clear;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]='h000cbcd4; ram[2]=0; ram[3]=0; ram[4]=16;
            cpu.scratch[36]=4;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<80 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error) $fatal(1,"CLRL deferred at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || loads!=1 || stores!=1 || ram[4]!==0 || cpu.scratch[36]!==4)
                $fatal(1,"CLRL @12(AP) PC %h data %h",pc,ram[4]);
        end
    endtask
    task signed_extract(input bit mem, input integer pos,width,input [63:0] bits, input bit indexed=0, input bit unsigned_field=0);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={mem ? 8'h62 : 8'h52,width[7:0],pos[7:0],unsigned_field ? 8'hef : 8'hee};
            ram[2]='h54; ram[3]=0;
            {ram[5],ram[4]}=bits;
            cpu.scratch[26]=mem ? 16 : bits[31:0]; cpu.scratch[27]=bits[63:32];
            if(indexed) begin
                // EXTV pos,width,4(R2)[R0],R4. A bit-field base indexes bytes.
                ram[1][31:24]='h40; ram[2]='h005404a2;
                cpu.scratch[24]=4; cpu.scratch[26]=8;
            end
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported!==0 || cpu.present!==1)
                    $fatal(1,"EXTV at %h",address);
                tick();
            end
            expected=bits>>pos;
            if(unsigned_field) expected=(expected << (32-width)) >> (32-width);
            else expected=$signed(expected << (32-width)) >>> (32-width);
            if(address!=='h310 || pc!==(indexed ? 13 : 11) || cpu.scratch[28]!==expected ||
               cpu.nzvc!=={expected[31],expected==0,2'b01} || stores!=0 ||
               loads!==(mem && width!=0 ? (pos+width>32 ? 2 : 1) : 0))
                $fatal(1,"EXTV mem=%b pos=%d width=%d result %h expected %h flags %h",
                       mem,pos,width,cpu.scratch[28],expected,cpu.nzvc);
        end
    endtask
    task crossing_field(input bit decrement, displacement);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            // EXTZV #28,#20,(R2),(R3)+. Both reads precede the overlapping write.
            ram[1]='h62141cef; ram[2]=displacement ? 'h14a3 : decrement ? 'h73 : 'h83; ram[3]=0;
            ram[4]='hfedcba98; ram[5]='h76543210;
            cpu.scratch[26]=16; cpu.scratch[27]=displacement ? -4 : decrement ? 20 : 16;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=7;
            n=0;
            while(address!=='h310 && n<160) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"crossing EXTZV at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==(displacement ? 12 : 11) || cpu.scratch[27]!==(displacement ? -4 : decrement ? 16 : 20) || cpu.nzvc!==1 ||
               loads!=2 || stores!=1 || ram[4]!=='h3210f || ram[5]!=='h76543210)
                $fatal(1,"EXTZV PC %h R3 %h data %h flags %h",pc,cpu.scratch[27],ram[4],cpu.nzvc);
        end
    endtask
    task subtract_branch(input [7:0] op, input [31:0] index, input integer mode);
        reg memory_dest;
        integer n, extra;
        reg indirect;
        reg [31:0] result;
        reg taken;
        begin
            memory_dest=mode!=0;
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={16'h0002,memory_dest ? 8'h62 : 8'h52,op};
            ram[2]=0; ram[3]=0; ram[4]=index;
            indirect=mode>=5;
            extra=0;
            if(indirect) begin ram[4]=20; ram[5]=index; end
            if(mode==2) begin
                extra=3;
                // SOBxxx 3(PC)[R2],+2
                ram[1]={24'h03cf42,op};
                ram[2]='h200;
            end else if(mode==3) begin
                extra=4;
                // SOBxxx 6(PC),+2 with a longword displacement.
                ram[1]={24'h0006ef,op};
                ram[2]='h20000;
            end else if(mode>=4) begin
                // (R2)+, @(R2)+, @9(PC), @0(R2), @8(PC) with word
                // displacement, and @0(R2) with long displacement.
                case(mode)
                    4: ram[1][15:8]='h82;
                    5: ram[1][15:8]='h92;
                    6: begin extra=1; ram[1]={24'h0209bf,op}; end
                    7: begin extra=1; ram[1]={24'h0200b2,op}; end
                    8: begin extra=2; ram[1]={24'h0008df,op}; ram[2]=2; end
                    9: begin extra=4; ram[1]={24'h0000f2,op}; ram[2]='h20000; end
                endcase
            end
            stores=0; loads=0;
            cpu.scratch[26]=mode==2 ? 1 : memory_dest ? 16 : index;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            n=0;
            while(address!=='h310 && n<80) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"SOB at %h",address);
                tick(); n=n+1;
            end
            result=index-1;
            taken=op[0] ? $signed(result)>0 : $signed(result)>=0;
            if(address!=='h310 || pc!==((taken ? 11 : 9)+extra) ||
               cpu.scratch[26]!==(mode==2 ? 1 : mode==4 || mode==5 ? 20 : memory_dest ? 16 : result) ||
               ram[4]!==(indirect ? 20 : memory_dest ? result : index) ||
               (indirect && ram[5]!==result) || stores!=memory_dest || loads!=(indirect ? 2 : memory_dest) ||
               cpu.nzvc!=={result[31],result==0,index==32'h80000000,1'b1})
                $fatal(1,"SOB %h index %h PC %h flags %h",op,index,pc,cpu.nzvc);
        end
    endtask
    task arithmetic_three(input [7:0] op, input [31:0] lhs,rhs, input [3:0] flags);
        integer n,bytes;
        reg [31:0] mask,expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={8'h84,8'h50,8'h51,op};
            ram[2]=0; ram[3]=0; ram[4]='ha55ac33c;
            cpu.scratch[24]=lhs; cpu.scratch[25]=rhs; cpu.scratch[28]=16;
            bytes=1<<op[6:5];
            mask=32'hffffffff>>(32-bytes*8);
            expected=(ram[4]&~mask) | ((op[1] ? lhs-rhs : lhs+rhs)&mask);
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=~flags;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"arithmetic3 at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==10 || cpu.nzvc!==flags || ram[4]!==expected ||
               cpu.scratch[28]!==16+bytes || loads!=0 || stores!=1)
                $fatal(1,"op %h PC %h data %h expected %h R4 %h flags %h",op,pc,ram[4],expected,cpu.scratch[28],cpu.nzvc);
        end
    endtask
    task sysgen_insert(input bit index_position);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            sysgen_case=1;
            // SETPARAMS, PC 12049. INSV R3,R5,20(R1)[R0],(R4)[R2].
            // The size is a byte in lane 1. The base uses a different index.
            ram[0]='h44440000; ram[1]='h405553f0; ram[2]='h644214a1;
            ram[3]=0; ram[4]='h12345678; ram[6]='hffff05ff;
            if(index_position) begin
                // INSV R3,(R1)[R0],#5,(R4)[R2]. Position scales by four.
                ram[1]='h614053f0; ram[2]='h644205; ram[6]=3;
            end
            cpu.scratch[24]=1; cpu.scratch[25]=index_position ? 20 : 4; cpu.scratch[26]=2;
            cpu.scratch[27]='h37; cpu.scratch[28]=14; cpu.scratch[29]=3;
            enter('h81e); tick(); enter('h817); cpu.nzvc=11;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"SETPARAMS INSV PC %h at %h",pc,address);
                tick();
            end
            sysgen_case=0;
            if(address!=='h310 || pc!==(index_position ? 13 : 14) || stores!=1 || loads!=2 || cpu.nzvc!==11 ||
               ram[4]!=='h123456b8 || ram[6] !== (index_position ? 3 : 'hffff05ff))
                $fatal(1,"SETPARAMS INSV PC %h dest %h size %h flags %h",pc,ram[4],ram[6],cpu.nzvc);
        end
    endtask
    task indexed_insert;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // INSV (R3)[R1],#9,#22,R0. OS.RED scales the index by four.
            ram[0]='h44440000; ram[1]='h096341f0; ram[2]='h5016;
            ram[3]=0; ram[4]='h00234567;
            cpu.scratch[24]='h80000155; cpu.scratch[25]=2; cpu.scratch[27]=8;
            enter('h81e); tick(); enter('h817); cpu.nzvc=11;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"indexed INSV at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==12 || loads!=1 || stores!=0 || cpu.nzvc!==11 ||
               cpu.scratch[24]!=='hc68acf55)
                $fatal(1,"indexed INSV PC %h R0 %h flags %h",pc,cpu.scratch[24],cpu.nzvc);
        end
    endtask
    task insert_deferred(input [7:0] spec, input [31:0] disp, endpc);
        integer n;
        reg [63:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // INSV R0,#29,#7,base. A single pointer read precedes
            // two reads and two writes across the longword boundary.
            ram[0]='h44440000; ram[1]='h071d50f0;
            {ram[3],ram[2]}={24'b0,disp,spec}; ram[4]=20;
            {ram[6],ram[5]}=64'h76543210_fedcba98;
            expected={ram[6],ram[5]}; expected[29+:7]=7'h25;
            cpu.scratch[24]='h6c3f87a5; cpu.scratch[27]=16;
            enter('h81e); tick(); enter('h817); cpu.nzvc=4'hb;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"INSV %h at %h",spec,address);
                tick();
            end
            if(address!=='h310 || pc!==endpc || loads!=3 || stores!=2 || cpu.nzvc!==4'hb ||
               ram[4]!==20 || {ram[6],ram[5]}!==expected || cpu.scratch[27]!==(spec==8'h93 ? 20 : 16))
                $fatal(1,"INSV %h PC %h data %h R3 %h",spec,pc,{ram[6],ram[5]},cpu.scratch[27]);
        end
    endtask
    // EVKAA V7.2 at 5BD0. OS.VADD flags an out-of-range register
    // position after rotating the destination. Undo it before the fault.
    task invalid_register_field(input [31:0] pos, input [7:0] width);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]='h555453f0; ram[2]='h51dc56;
            cpu.scratch[27]='haaaaaaaa; cpu.scratch[28]=pos; cpu.scratch[29]=width;
            cpu.scratch[30]='hfe123456; cpu.scratch[31]='h01234567;
            enter('h81e); tick(); enter('h817); cpu.nzvc=4'hb;
            for(n=0;n<100 && address!=='hff8;n=n+1) begin
                if(parity_error || unsupported || !cpu.present)
                    $fatal(1,"missing register INSV step %h",address);
                tick();
            end
            if(address!=='hff8 || loads || stores || cpu.nzvc!==4'hb ||
               {cpu.scratch[31],cpu.scratch[30]}!==64'h01234567_fe123456)
                $fatal(1,"INSV failed to restore register pos=%h width=%d at %h",pos,width,address);
        end
    endtask
    // MONITOR SYSTEM, VMS V5.5-2 PC 175FB. SUBB3 R0,#16,R1 leaves
    // R1<31:8> intact before INSV #0,R0,R1,(R2).
    task monitor_field(input integer pos);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]='h51105083;
            ram[2]='h515000f0; ram[3]='h62;
            ram[4]='h1234ffff;
            cpu.scratch[24]=pos; cpu.scratch[25]='hdeadbeef; cpu.scratch[26]=16;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='hff8 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"MONITOR field at %h",address);
                tick();
            end
            if(cpu.scratch[25]!==('hdeadbe00 | ((16-pos)&255)))
                $fatal(1,"SUBB3 R1 %h",cpu.scratch[25]);
            if(pos>16) begin
                if(address!=='hff8 || loads || stores || ram[4]!=='h1234ffff)
                    $fatal(1,"MONITOR invalid byte width");
            end else if(address!=='h310 || pc!==15 || ram[4]!==('h12340000 | ((1<<pos)-1)) ||
                        loads!=(pos==16 ? 0 : 1) || stores!=loads)
                $fatal(1,"MONITOR INSV pos %d at %h data %h",pos,address,ram[4]);
        end
    endtask

    // MONITOR PROCESSES PC 17F6F. EMUL #-10000000,@4(AP),#0,@8(AP).
    task monitor_product;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0; monitor_emul=1;
            ram[0]='h44440000; ram[1]='h69808f7a;
            ram[2]='h04bcff67; ram[3]='h0008bc00;
            cpu.scratch[36]=20;
            ram[4]=3; ram[5]=0; ram[6]=16; ram[7]=16;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"MONITOR EMUL at %h PC %h",address,pc);
                tick();
            end
            if(address!=='h310 || pc!==17 || loads!=3 || stores!=2 ||
               {ram[5],ram[4]}!==-64'sd30000000 || ram[6]!==16 || ram[7]!==16 || cpu.nzvc!==8)
                $fatal(1,"MONITOR EMUL PC %h result %h flags %h",pc,{ram[5],ram[4]},cpu.nzvc);
            monitor_emul=0;
        end
    endtask

    task insert_bits(input [7:0] pos,size, input bit reg_dest=0);
        integer n,refs;
        reg [63:0] mask,expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={size,pos,8'h50,8'hf0};
            ram[2]=reg_dest ? 'h52 : 'h62; ram[3]=0;
            {ram[5],ram[4]}=64'h76543210_fedcba98;
            cpu.scratch[24]='h6c3f87a5; cpu.scratch[26]=16;
            if(reg_dest) {cpu.scratch[27],cpu.scratch[26]}={ram[5],ram[4]};
            mask=((64'd1<<size)-1)<<pos;
            expected=({ram[5],ram[4]}&~mask) | ((64'h6c3f87a5<<pos)&mask);
            refs=size==0 ? 0 : pos+size>32 ? 2 : 1;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hb;
            for(n=0;n<100 && address!=='h310 && address!=='hff8;n=n+1) begin
                if($test$plusargs("ins") && commit)
                    $display("%h pc %h mdr %h q %h wb %h va %h",address,pc,cpu.mdr,cpu.q,wbus,cpu.va);
                if(parity_error!==0 || unsupported===1) $fatal(1,"INSV at %h",address);
                tick();
            end
            if(size>32) begin
                if(address!=='hff8 || loads!=0 || stores!=0 ||
                   (reg_dest ? {cpu.scratch[27],cpu.scratch[26]} : {ram[5],ram[4]})!==64'h76543210_fedcba98)
                    $fatal(1,"oversized INSV failed to fault before base access at %h",address);
            end else if(address!=='h310 || pc!==11 || cpu.nzvc!==4'hb || loads!=(reg_dest ? 0 : refs) || stores!=loads ||
               (reg_dest ? {cpu.scratch[27],cpu.scratch[26]} : {ram[5],ram[4]})!==expected)
                $fatal(1,"INSV pos %d size %d PC %h got %h expected %h flags %h",pos,size,pc,reg_dest ? {cpu.scratch[27],cpu.scratch[26]} : {ram[5],ram[4]},expected,cpu.nzvc);
        end
    endtask
    task quad_clear_base(input bit deferred);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // CLRQ 8[R5] with absolute address 8 and quadword stride.
            ram[0]='h44440000; ram[1]='h089f457c; ram[2]=0; ram[3]=0;
            ram[4]='h12345678; ram[5]='hffffffff; ram[6]='hfeedface;
            // CLRQ @8(PC) gets the pointer at 16 before clearing it.
            if(deferred) begin ram[1]='h0008df7c; ram[4]=16; end
            cpu.scratch[29]=1;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"indexed CLRQ at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(deferred ? 10 : 13) || loads!=deferred || stores!=2 || cpu.nzvc!==5 ||
               cpu.scratch[29]!==1 || ram[4]!==0 || ram[5]!==0 || ram[6]!=='hfeedface)
                $fatal(1,"indexed CLRQ PC %h flags %h stores %d",pc,cpu.nzvc,stores);
        end
    endtask
    // Exercise the two OS.BOA write tables. CVTWL uses WRT1 and
    // MNEGL uses WRT2. The pointer read for @(SP)+ precedes the store.
    task indexed_stack_store(input bit widen,input [7:0] base);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={base,16'h4155,widen ? 8'h32 : 8'hce};
            ram[2]=0; ram[3]=0; ram[4]=20;
            cpu.scratch[38]=base=='h7e ? 24 : base=='h8e ? 20 : 16;
            cpu.scratch[25]=-1; cpu.scratch[29]='hffff;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"indexed stack store %h at %h",base,address);
                tick();
            end
            if(address!=='h310 || pc!==10 || ram[4]!==(widen ? 32'hffffffff : 32'hffff0001) ||
               cpu.nzvc!==(widen ? 8 : 9) || cpu.scratch[38]!==(base=='h8e ? 24 : 20) ||
               cpu.scratch[25]!==32'hffffffff || cpu.scratch[29]!=='hffff ||
               stores!=1 || loads!=(base=='h9e))
                $fatal(1,"indexed stack %h widen %b PC %h data %h flags %h SP %h",base,widen,pc,ram[4],cpu.nzvc,cpu.scratch[38]);
        end
    endtask
    task negate_deferred(input [7:0] op,input integer scale);
        integer n;
        reg [31:0] mask,expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // MNEG R5,@(SP)+[R1]. Read a pointer, advance SP by four
            // and index by the operand width before overwriting the pointer.
            ram[0]='h44440000; ram[1]={24'h9e4155,op}; ram[2]=0; ram[3]=0;
            ram[4]=16+scale; cpu.scratch[38]=16;
            cpu.scratch[25]=-1; cpu.scratch[29]=8;
            mask=32'hffffffff>>(32-8*scale);
            expected=(ram[4]&~mask) | (-8 & mask);
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"deferred MNEG %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==10 || ram[4]!==expected || cpu.nzvc!==9 ||
               cpu.scratch[38]!==20 || cpu.scratch[25]!==32'hffffffff ||
               cpu.scratch[29]!==8 || stores!=1 || loads!=1)
                $fatal(1,"MNEG %h PC %h data %h flags %h SP %h",op,pc,ram[4],cpu.nzvc,cpu.scratch[38]);
        end
    endtask
    task indexed_deferred(input bit store);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // MOVL R4,@6(PC)[R0] or TSTL @7(PC)[R0].
            // The store replaces its own pointer, after reading it.
            ram[0]='h44440000;
            ram[1]=store ? 'hdf4054d0 : 'h07df40d5;
            ram[2]=store ? 6 : 0; ram[3]=0;
            ram[4]=store ? 12 : 16; ram[5]='h80000000;
            cpu.scratch[24]=1; cpu.scratch[28]='h81234567;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || cpu.present!==1)
                    $fatal(1,"indexed deferred at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==11+store || cpu.nzvc!==(store ? 9 : 8) ||
               ram[4]!==(store ? 32'h81234567 : 16) || cpu.scratch[24]!==1 ||
               stores!=store || loads!=2-store)
                $fatal(1,"indexed store %b PC %h cc %h pointer %h",store,pc,cpu.nzvc,ram[4]);
        end
    endtask
    // OS.RED 010D (CMT098 p.1092) saves the count before loading
    // the indexed longword. R2 + 8 + 4*R1 addresses the data.
    task rotate_indexed(input [5:0] amount);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={16'ha241,2'b0,amount,8'h9c};
            ram[2]='h00005308;
            ram[4]='h81234567;
            cpu.scratch[25]=1; cpu.scratch[26]=4;
            expected=(ram[4]<<amount[4:0]) | (ram[4]>>(32-amount[4:0]));
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"indexed ROTL at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==12 || stores!=0 || loads!=1 ||
               cpu.scratch[25]!==1 || cpu.scratch[26]!==4 || cpu.scratch[27]!==expected ||
               cpu.nzvc!=={expected[31],3'b001})
                $fatal(1,"indexed ROTL count %h PC %h got %h expected %h NZVC %h",amount,pc,cpu.scratch[27],expected,cpu.nzvc);
        end
    endtask
    task rotate_memory_count(input [7:0] amount);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // ROTL 4(AP),#1,R1. Only the low byte of the count is read.
            ram[0]='h44440000; ram[1]='h0104ac9c; ram[2]='h51;
            ram[4]={24'habcdef,amount};
            cpu.scratch[36]=12; cpu.scratch[25]=0;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"ROTL count at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==11 || stores!=0 || loads!=1 ||
               cpu.scratch[25]!==(32'd1 << amount[4:0]) ||
               cpu.nzvc!=={&amount[4:0],3'b001})
                $fatal(1,"ROTL count %h PC %h data %h NZVC %h",amount,pc,cpu.scratch[25],cpu.nzvc);
        end
    endtask
    task unary_or_rotate(input [7:0] op, input bit mem, input [31:0] value, input bit post=0);
        integer n, width;
        reg [31:0] mask, result, expected;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            if(op==8'h9c) begin
                ram[1]={post ? 8'h83 : mem ? 8'ha3 : 8'h54,8'h52,8'd21,op};
                ram[2]=(mem && !post) ? 4 : 0;
                result={value[10:0],value[31:11]};
                flags={result[31],~|result,2'b01};
                expected=result;
            end else begin
                ram[1]={mem ? 8'd4 : 8'd0,mem ? 8'ha3 : 8'h54,8'h52,op};
                ram[2]=0;
                width=8<<op[6:5];
                mask=32'hffffffff>>(32-width);
                result=(op[4] ? ~value : -value) & mask;
                expected=(32'h76543210 & ~mask) | result;
                flags=op[4] ? {result[width-1],~|result,2'b01} : {result[width-1],~|result,result==(32'd1<<(width-1)),|result};
            end
            ram[3]=0; ram[4]='h76543210;
            cpu.scratch[26]=value; cpu.scratch[27]=post ? 16 : 12; cpu.scratch[28]=ram[4];
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || cpu.present!==1)
                    $fatal(1,"MCOM/MNEG/ROTL at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(9+(mem && !post)+(op==8'h9c)) || (post && cpu.scratch[27]!==20) || cpu.nzvc!==flags ||
               (mem ? ram[4] : cpu.scratch[28])!==expected || loads!=0 || stores!=mem)
                $fatal(1,"op %h mem %b src %h got %h cc %h want %h cc %h",
                       op,mem,value,mem ? ram[4] : cpu.scratch[28],cpu.nzvc,expected,flags);
        end
    endtask
    task bit_three(input [7:0] op, input bit memory_dest);
        integer n;
        reg [31:0] mask, expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={memory_dest ? 8'ha3 : 8'h54,8'h52,8'h01,op};
            ram[2]=memory_dest ? 4 : 0; ram[3]=0; ram[4]='h12345678;
            cpu.scratch[26]='h80808080; cpu.scratch[27]=12; cpu.scratch[28]=ram[4];
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=7;
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"BIS/BIC/XOR3 at %h",address);
                tick(); n=n+1;
            end
            mask=32'hffffffff>>(32-(8<<op[6:5]));
            expected=(32'h12345678 & ~mask) | ((op[1] ? 32'h80808080 : 32'h80808081) & mask);
            if(address!=='h310 || pc!==(memory_dest ? 11 : 10) || cpu.nzvc!==9 ||
               (memory_dest ? ram[4] : cpu.scratch[28])!==expected ||
               loads!=0 || stores!=memory_dest)
                $fatal(1,"BIS/BIC/XOR3 %h PC %h data %h reg %h flags %h",op,pc,ram[4],cpu.scratch[28],cpu.nzvc);
        end
    endtask
    task jmp_stack;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]='hffff9e17; ram[2]=0; ram[3]=0; ram[4]=8;
            cpu.scratch[38]=16;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=11;
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"JMP at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==10 || cpu.nzvc!==11 || cpu.scratch[38]!==20 ||
               loads!=1 || stores!=0)
                $fatal(1,"JMP PC %h SP %h flags %h",pc,cpu.scratch[38],cpu.nzvc);
        end
    endtask
    task jsb_return;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]='h00006216; ram[2]=5; ram[3]=0; ram[4]=0;
            cpu.scratch[26]=8; cpu.scratch[38]=20;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=11;
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"JSB at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==8 || cpu.nzvc!==11 || cpu.scratch[38]!==20 ||
               ram[4]!==6 || loads!=1 || stores!=1)
                $fatal(1,"JSB PC %h SP %h stack %h flags %h",pc,cpu.scratch[38],ram[4],cpu.nzvc);
        end
    endtask
    task widen(input [7:0] op, input [31:0] source);
        integer n;
        reg [31:0] result;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={16'h0051,8'h62,op}; ram[2]=0; ram[3]=0;
            ram[4]=source;
            cpu.scratch[25]='hfeedface; cpu.scratch[26]=16;
            result=op==8'h32 ? {{16{source[15]}},source[15:0]} : {{24{source[7]}},source[7:0]};
            flags={result[31],~|result,2'b00};
            if(op==8'h99) result[31:16]='hfeed;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"CVT at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || cpu.nzvc!==flags || cpu.scratch[25]!==result ||
               stores!=0 || loads!=1)
                $fatal(1,"CVT %h data %h expected %h got %h flags %h",op,source,result,cpu.scratch[25],cpu.nzvc);
        end
    endtask
    task indexed_push_long;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // PUSHL (R5)[R1] reads 8 + 2*4, then pushes at SP-4.
            ram[0]='h44440000; ram[1]='h006541dd; ram[2]=0;
            ram[4]='h81234567; ram[5]='hbad;
            cpu.scratch[25]=2; cpu.scratch[29]=8; cpu.scratch[38]=24;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"indexed PUSHL at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || cpu.scratch[38]!==20 ||
               ram[5]!=='h81234567 || loads!=1 || stores!=1 || cpu.nzvc!==9)
                $fatal(1,"indexed PUSHL PC %h data %h flags %h",pc,ram[5],cpu.nzvc);
        end
    endtask
    task indexed_push;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // PUSHAB 2(R1)[R8]. The two registers have distinct values.
            ram[0]='h44440000; ram[1]='h02a1489f; ram[2]=0; ram[3]=0; ram[4]=0;
            cpu.scratch[25]='h1234; cpu.scratch[32]=5; cpu.scratch[38]=20;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"indexed PUSHAB at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==10 || cpu.scratch[38]!==16 ||
               ram[4]!=='h123b || loads!=0 || stores!=1)
                $fatal(1,"indexed PUSHAB PC %h data %h",pc,ram[4]);
        end
    endtask
    task absolute_bit(input bit value);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // BBC #16,@#16,+1. Both possible successors are HALTs.
            ram[0]='h44440000; ram[1]='h109f10e1; ram[2]='h01000000; ram[3]=0;
            ram[4]=value ? 'h10000 : 0;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || !cpu.present) $fatal(1,"absolute BBC at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(value ? 14 : 15) || loads!=1 || stores!=0)
                $fatal(1,"absolute BBC PC %h",pc);
        end
    endtask
    task auto_bit_branch(input [7:0] spec,input bit value);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // BBC #2,(R3)+ or -(R3) or @(R3)+. The deferred pointer
            // consumes a longword while the direct base consumes a byte.
            ram[0]='h44440000; ram[1]={8'h02,spec,16'h02e1}; ram[2]=0; ram[3]=0;
            ram[4]=spec=='h93 ? 20 : value<<2; ram[5]=value<<2;
            cpu.scratch[27]=spec=='h73 ? 17 : 16;
            enter('h81e); tick(); enter('h817); cpu.nzvc=9;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"BBC spec %h at %h",spec,address);
                tick();
            end
            if(address!=='h310 || pc!==(value ? 10 : 12) || loads!==(spec=='h93 ? 2 : 1) ||
               stores!=0 || cpu.nzvc!==9 || cpu.scratch[27]!==(spec=='h93 ? 20 : spec=='h73 ? 16 : 17))
                $fatal(1,"BBC %h PC %h R3 %h loads %d",spec,pc,cpu.scratch[27],loads);
        end
    endtask
    task indexed_width(input [7:0] op);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // #4,5(PC)[R1],R2,R4. PC=10 and the byte width is at 17.
            // A nonzero position checks Q across the indexed read.
            ram[0]='h44440000; ram[1]={24'hcf4104,op};
            ram[2]='h54520005; ram[3]=0; ram[4]='hff7f05aa;
            cpu.scratch[25]=2; cpu.scratch[26]='h1b0;
            expected=op=='hea ? 4 : op=='heb ? 6 : op[0] ? 27 : -5;
            cpu.scratch[28]=op[2:1]==2 ? expected : 'hbad;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"indexed width %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==14 || loads!=1 || stores!=0 ||
               cpu.scratch[28]!==expected || cpu.scratch[25]!==2 || cpu.scratch[26]!=='h1b0 ||
               cpu.nzvc!==(op[2:1]==2 ? 4 : op[2:1]==3 ? (op[0] ? 1 : 9) : 0))
                $fatal(1,"indexed width %h PC %h result %h expected %h flags %h",op,pc,cpu.scratch[28],expected,cpu.nzvc);
        end
    endtask
    task indexed_position(input [7:0] op,input bit value);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // The bit position is a longword at (R2)[R1]. In contrast,
            // the indexed bit base below scales in bytes.
            ram[0]='h44440000; ram[1]={24'h546241,op}; ram[2]=2; ram[3]=0;
            ram[4]=9; cpu.scratch[25]=1; cpu.scratch[26]=12;
            cpu.scratch[28]='h55aa0055 | (value<<9);
            expected=cpu.scratch[28];
            if(op[2:1]!=0) expected[9]=op[2:1]==1 || op==8'he6;
            enter('h81e); tick(); enter('h817); cpu.nzvc=9;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"indexed position %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==(op[0]!=value ? 13 : 11) || loads!=1 || stores!=0 ||
               cpu.scratch[28]!==expected || cpu.nzvc!==9 || cpu.scratch[25]!==1 || cpu.scratch[26]!==12)
                $fatal(1,"indexed position %h PC %h data %h expected %h",op,pc,cpu.scratch[28],expected);
        end
    endtask
    task inline_bit_branch(input [7:0] op,input bit value);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // OS.VADD records PC=7 before consuming the inline byte.
            ram[0]='h44440000; ram[1]={value ? 8'hac : 8'ha8,16'h8f02,op};
            ram[2]=2; ram[3]=0;
            expected=ram[1];
            if(op[2:1]!=0) expected[26]=op[2:1]==1 || op==8'he6;
            enter('h81e); tick(); enter('h817); cpu.nzvc='h9;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"inline bit %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==(op[0]!=value ? 13 : 11) || loads!=1 ||
               stores!=(op[2:1]!=0) || ram[1]!==expected || cpu.nzvc!==9)
                $fatal(1,"inline %h value %b PC %h data %h expected %h CC %h",op,value,pc,ram[1],expected,cpu.nzvc);
        end
    endtask
    task indexed_bit_branch(input [7:0] op,input bit value);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // BBxxx #9,3(PC)[R3],+2. PC=10, R3=3 gives byte base 16.
            ram[0]='h44440000; ram[1]={24'hcf4309,op};
            ram[2]='h020003; ram[3]=0; ram[4]='h55aa0055 | (value<<9);
            cpu.scratch[27]=3;
            expected=ram[4];
            if(op[2:1]!=0) expected[9]=op[2:1]==1 || op==8'he6;
            enter('h81e); tick(); enter('h817); cpu.nzvc='h9;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"indexed bit %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==(op[0]!=value ? 15 : 13) || loads!=1 ||
               stores!=(op[2:1]!=0) || ram[4]!==expected || cpu.nzvc!==9 || cpu.scratch[27]!==3)
                $fatal(1,"indexed %h value %b PC %h data %h expected %h CC %h",op,value,pc,ram[4],expected,cpu.nzvc);
        end
    endtask
    task deferred_bit;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // BBS #16,@0(SP),+2
            ram[0]='h44440000; ram[1]='h00be10e0; ram[2]=2; ram[3]=0;
            ram[4]=20; ram[5]='h10000; cpu.scratch[38]=16;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"deferred BBS at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==13 || loads!=2 || stores!=0) $fatal(1,"deferred BBS PC %h",pc);
        end
    endtask
    task auto_address(input [7:0] op, input integer step);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={step<0 ? 24'h005572 : 24'h005582,op}; ram[2]=0; ram[3]=0;
            cpu.scratch[26]='h50000; cpu.scratch[29]=0;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<80 && address!=='h310;n=n+1) begin
                if(parity_error || unsupported) $fatal(1,"auto MOVA at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || loads || stores ||
               cpu.scratch[26]!=='h50000+step || cpu.scratch[29]!==('h50000+(step<0 ? step : 0)))
                $fatal(1,"auto MOVA %h source %h dst %h",op,cpu.scratch[26],cpu.scratch[29]);
        end
    endtask
    // An untaken BGEQ leaves the previous IR at the 0722 dispatch.
    // Put MOVA at byte offset 3 so the PC specifier crosses a longword.
    task inline_move(input [7:0] op, input integer width);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={op,8'(width+3),8'h18,8'h01}; // NOP, BGEQ, MOVA
            ram[2]=8'h8f; ram[3]=0; ram[4]=0;
            ram[(9+width)/4][8*((9+width)%4)+:8]=8'h53;
            cpu.scratch[27]='hffffffff;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=9;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error || unsupported)
                    $fatal(1,"inline MOVA PC %h IR %h uPC %h stream %h",pc,cpu.ir,address,cpu.stream);
                tick();
            end
            if(address!=='h310 || pc!==(12+width) || loads || stores ||
               cpu.scratch[27]!==9 || cpu.nzvc!==1)
                $fatal(1,"inline MOVA %h PC %h R3 %h flags %h",op,pc,cpu.scratch[27],cpu.nzvc);
        end
    endtask
    // AACRT060 IVP stops at 0140 with MOVD S^#1.0,(R0).
    // The destination begins in a new XB word. Check both halves
    // of D independently, including a nonzero low fraction from R3.
    task float_store(input [7:0] op, input [7:0] dest, input bit pair);
        integer n;
        reg [31:0] lo,hi;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={pair ? 8'h52 : 8'h08,op,16'h0101};
            ram[2]={16'b0,dest==8'ha0 ? 8'h04 : dest==8'h41 ? 8'h60 : 8'h00,dest};
            ram[3]=0; ram[4]=-1; ram[5]=-1;
            cpu.scratch[24]=dest==8'ha0 ? 12 : dest==8'h41 ? (op[5] ? 8 : 12) : 16;
            cpu.scratch[25]=1;
            cpu.scratch[26]=32'h12344080;
            cpu.scratch[27]=32'h56789abc;
            lo=(pair ? 32'h12344080 : 32'h4080) ^ (op[1] ? 32'h8000 : 0);
            hi=op[5] ? (pair ? 32'h56789abc : 0) : 32'hffffffff;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=7;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error || unsupported)
                    $fatal(1,"float store PC %h IR %h uPC %h",pc,cpu.ir,address);
                tick();
            end
            if(address!=='h310 || pc!==((dest==8'ha0 || dest==8'h41) ? 12 : 11) ||
               ram[4]!==lo || ram[5]!==hi || stores!==(op[5] ? 2 : 1) || loads ||
               cpu.nzvc!==(op[1] ? 8 : 1) ||
               (dest==8'h80 && cpu.scratch[24]!==(op[5] ? 24 : 20)))
                $fatal(1,"float store %h %h PC %h data %h %h stores %d flags %h",op,dest,pc,ram[4],ram[5],stores,cpu.nzvc);
        end
    endtask
    task inline_address(input [7:0] op, input integer width);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            // BI55-2 uses PUSHAB #FF followed by another instruction.
            ram[1]={16'h00ff,8'h8f,op};
            ram[2]=0; ram[3]=0; ram[4]=0;
            cpu.scratch[38]=20;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=7;
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"PUSHA at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==(8+width) || cpu.nzvc!==1 || cpu.scratch[38]!==16 ||
               ram[4]!==6 || loads!=0 || stores!=1)
                $fatal(1,"PUSHA %h PC %h SP %h data %h flags %h",op,pc,cpu.scratch[38],ram[4],cpu.nzvc);
        end
    endtask
    task push_address(input [7:0] op, input bit deferred=0);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]=deferred ? {16'h0004,8'hbc,op} : {16'hfff4,8'hcf,op};
            ram[2]=0; ram[3]=0; ram[4]='hfffffffc;
            cpu.scratch[36]=12;
            cpu.scratch[38]=20;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=7;
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"PUSHA at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==(deferred ? 9 : 10) || cpu.nzvc!==9 || cpu.scratch[38]!==16 ||
               ram[4]!==32'hfffffffc || loads!=deferred || stores!=1)
                $fatal(1,"PUSHA %h PC %h SP %h data %h flags %h",op,pc,cpu.scratch[38],ram[4],cpu.nzvc);
        end
    endtask
    task shift_quad(input [2:0] mode, input signed [7:0] amount, input signed [63:0] value);
        integer n;
        reg signed [127:0] wide;
        reg [3:0] flags;
        reg [63:0] got;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            // OS.WRT1 uses the quadword destination width for -(SP) and (SP)+.
            cpu.scratch[38]=mode==3 ? 24 : 16;
            ram[1]=mode==3 ? 'h7e525079 : mode==4 ? 'h8e525079 :
                   mode==2 ? 'h56655079 : mode==1 ? 'h65525079 : 'h56525079; ram[2]=0; ram[3]=0;
            if(mode==5) begin
                // The installer uses byte displacement 8(SP) as destination.
                cpu.scratch[38]=8;
                ram[1]='hae525079;
                ram[2]=8;
            end
            cpu.scratch[24]={24'hfc0000,amount}; cpu.scratch[29]=16;
            {cpu.scratch[27],cpu.scratch[26]}=value;
            {cpu.scratch[31],cpu.scratch[30]}=~value;
            {ram[5],ram[4]}=mode==2 ? value : ~value;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            wide=value;
            if(amount<0) wide=wide >>> (8'd0-amount);
            else wide=wide <<< amount;
            flags={wide[63],~|wide[63:0],amount>=64 ? value!=0 : wide[127:64]!={64{wide[63]}},1'b0};
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if($test$plusargs("ashq") && commit)
                    $display("%h q %h mdr %h w %h P %h T1 %h T2 %h",address,cpu.q,cpu.mdr,wbus,cpu.flow.position,cpu.scratch[1],cpu.scratch[2]);
                if(!cpu.present || parity_error || unsupported) $fatal(1,"ASHQ %d at %h",amount,address);
                tick();
            end
            got=(mode==1 || mode>=3) ? {ram[5],ram[4]} : {cpu.scratch[31],cpu.scratch[30]};
            if(address!=='h310 || pc!==(mode==5 ? 11 : 10) || cpu.nzvc!==flags || got!==wide[63:0] ||
               cpu.scratch[38]!==(mode==5 ? 8 : mode==4 ? 24 : 16) || cpu.scratch[29]!==16 ||
               loads!=(mode==2 ? 2 : 0) || stores!=((mode==1 || mode>=3) ? (amount==0 || amount< -63 ? 3 : 2) : 0))
                $fatal(1,"ASHQ %d mem %b %h got %h NZVC %h expected %h %h",amount,mode,value,got,cpu.nzvc,wide[63:0],flags);
        end
    endtask
    task stack_deferred_clear(input [7:0] op, input [31:0] expected);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // CLR @(SP)+. The pointer is always a longword.
            ram[0]='h44440000; ram[1]={24'h00009e,op}; ram[2]=0; ram[3]=0;
            ram[4]=20; ram[5]='ha5a5a5a5; ram[6]='hffffffff;
            cpu.scratch[38]=16;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"deferred result %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==8 || ram[4]!==20 || ram[5]!==expected ||
               ram[6]!==(op==8'h7c ? 0 : 32'hffffffff) || cpu.nzvc!==5 || cpu.scratch[38]!==20 || stores!=(op==8'h7c ? 2 : 1) || loads!=1)
                $fatal(1,"deferred %h PC %h result %h flags %h SP %h",op,pc,ram[5],cpu.nzvc,cpu.scratch[38]);
        end
    endtask

    task deferred_modify(input [7:0] op, input [7:0] result, input bit stack);
        reg [31:0] expected;
        reg [7:0] spec;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // INC/DEC or OP R1 with @(SP)+ or deferred PC-relative destination.
            spec=stack ? 8'h9e : 8'hbf;
            ram[0]='h44440000;
            ram[1]=op[4] ? {8'b0,stack ? 8'd0 : 8'd9,spec,op} :
                           {stack ? 8'd0 : 8'd8,spec,8'h51,op};
            ram[2]=0; ram[3]=0; ram[4]=20;
            ram[5]=op[6:5]==0 ? 'ha5a5a50a : op[6:5]==1 ? 'ha5a5000a : 10;
            expected={ram[5][31:8],result};
            cpu.scratch[38]=16; cpu.scratch[25]=3; cpu.scratch[26]=10;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"deferred result %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==(10-stack-op[4]) || ram[4]!==20 || ram[5]!==expected ||
               cpu.nzvc!==(op[3] ? 1 : 0) || cpu.scratch[38]!==(stack ? 20 : 16) || stores!=1 || loads!=2)
                $fatal(1,"deferred %h PC %h result %h flags %h SP %h",op,pc,ram[5],cpu.nzvc,cpu.scratch[38]);
        end
    endtask
    task deferred_three(input [7:0] op, input [31:0] expected);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // OP R1,R2,@(SP)+. The pointer is always a longword.
            ram[0]='h44440000; ram[1]={24'h9e5251,op}; ram[2]=0; ram[3]=0;
            ram[4]=20; ram[5]='ha5a5a5a5;
            cpu.scratch[38]=16; cpu.scratch[25]=3; cpu.scratch[26]=10;
            enter('h81e); tick(); enter('h817); cpu.nzvc=1;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"deferred result %h at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==10 || ram[4]!==20 || ram[5]!==expected ||
               cpu.nzvc!==(op[3] ? 1 : 0) || cpu.scratch[38]!==20 || stores!=1 || loads!=1)
                $fatal(1,"deferred %h PC %h result %h flags %h SP %h",op,pc,ram[5],cpu.nzvc,cpu.scratch[38]);
        end
    endtask
    task shift_destination(input [7:0] spec, input [31:0] displacement, endpc, base, after_base, input bit indirect);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={spec,24'h525178};
            ram[2]=displacement; ram[3]=0; ram[4]=indirect ? 20 : 'hdeadbeef; ram[5]=0;
            cpu.scratch[25]=1; cpu.scratch[26]='h40000001;
            cpu.scratch[36]=base;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported!==0 || !cpu.present)
                    $fatal(1,"ASHL %h at %h",spec,address);
                tick();
            end
            if(address!=='h310 || pc!==endpc || cpu.nzvc!==10 || cpu.scratch[36]!==after_base ||
               ram[indirect ? 5 : 4]!=='h80000002 || (indirect && ram[4]!==20) ||
               loads!=indirect || stores!=1)
                $fatal(1,"ASHL %h PC %h AP %h flags %h pointer %h data %h",spec,pc,cpu.scratch[36],cpu.nzvc,ram[4],ram[5]);
        end
    endtask
    task shift_long(input bit memory_dest, input signed [7:0] amount, input signed [31:0] value);
        integer n;
        reg signed [63:0] wide;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]=memory_dest ? 'hab525178 : 'h53525178; ram[2]=memory_dest ? 4 : 0; ram[3]=0;
            cpu.scratch[35]=12; ram[4]='hdeadbeef;
            cpu.scratch[25]={24'had1234,amount}; cpu.scratch[26]=value;
            cpu.scratch[27]='hdeadbeef;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hf;
            wide=value;
            if(amount<0) wide=wide >>> (8'd0-amount);
            else wide=wide <<< amount;
            flags={wide[31],~|wide[31:0],amount>=32 ? value!=0 : wide[63:32]!={32{wide[31]}},1'b0};
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"ASHL at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==(memory_dest ? 11 : 10) || cpu.nzvc!==flags || cpu.scratch[35]!==12 ||
               (memory_dest ? ram[4] : cpu.scratch[27])!==wide[31:0] || loads!=0 || stores!=memory_dest)
                $fatal(1,"ASHL %d %h PC %h R3 %h expected %h NZVC %b expected %b at %h",
                       amount,value,pc,cpu.scratch[27],wide[31:0],cpu.nzvc,flags,address);
        end
    endtask
    task directory_op(input [31:0] insn, input [31:0] halt_pc, result, input [3:0] flags);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]=insn;
            ram[2]=insn[7:0]==8'hef ? (insn[31:24]==8'ha2 ? 32'h5301 : 32'h53) : 0; ram[3]=0; ram[4]=insn[7:0]==8'h17 ? 0 : 'hffcd80fe;
            cpu.scratch[26]=16; cpu.scratch[27]='hdeadbeef;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hb;
            n=0;
            while(address!=='h310 && n<100) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"directory op %h at %h",insn,address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==halt_pc || cpu.nzvc!==flags ||
               cpu.scratch[27]!==result || stores!=0 || loads!=(insn[7:0]!=8'h31 && insn[7:0]!=8'h17))
                $fatal(1,"directory op %h PC %h flags %h R3 %h loads %d",insn,pc,cpu.nzvc,cpu.scratch[27],loads);
        end
    endtask
    task indexed_bit(input [7:0] op, input bit deferred);
        integer n;
        begin
            reset=1; tick(); reset=0; loads=0; stores=0;
            // BIT R2,(R3)[R1] or BIT R2,@7(PC)[R1].
            ram[0]='h44440000;
            ram[1]={deferred ? 8'hbf : 8'h63,8'h41,8'h52,op};
            ram[2]=deferred ? 7 : 0; ram[3]=0;
            ram[4]=deferred ? 16 : 32'h80;
            ram[5]=32'h80;
            cpu.scratch[25]=4>>op[6:5]; cpu.scratch[26]='h80; cpu.scratch[27]=12;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=1;
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"indexed BIT at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(deferred ? 11 : 10) || stores!=0 ||
               loads!=(deferred ? 2 : 1) || cpu.nzvc!==(op==8'h93 ? 9 : 1))
                $fatal(1,"indexed BIT %h PC %h NZVC %h loads %d",op,pc,cpu.nzvc,loads);
        end
    endtask
    task register_bit(input [7:0] op, input integer pos, input bit value);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; loads=0; stores=0;
            ram[0]='h44440000; ram[1]={8'h02,8'h54,8'h51,op};
            ram[2]=0; ram[3]=0;
            cpu.scratch[25]=pos;
            expected={32{~value}}; expected[pos]=value;
            cpu.scratch[28]=expected;
            if(op[2:1]!=0) expected[pos]=op[2:1]==3 ? !op[0] : op[1];
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'ha;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"register BB at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(op[0]!=value ? 12 : 10) ||
               cpu.nzvc!==4'ha || stores!=0 || loads!=0 || cpu.scratch[28]!==expected)
                $fatal(1,"BB %h pos %d value %b PC %h R4 %h",op,pos,value,pc,cpu.scratch[28]);
        end
    endtask
    task memory_bit(input [7:0] op, input integer pos, input bit value);
        integer n;
        reg [7:0] displacement;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0; loads=0; stores=0;
            // BBS/BBC R1,disp(PC),+2. Choose the base so the bit
            // lies in the longword at 16, even for negative positions.
            displacement=8-(pos>>>5)*4;
            ram[0]='h44440000; ram[1]={displacement,8'haf,8'h51,op};
            ram[2]=2; ram[3]=0;
            ram[4]={32{~value}}; ram[4][pos&31]=value;
            expected=ram[4];
            if(op[2:1]!=0) expected[pos&31]=op[2:1]==3 ? !op[0] : op[1];
            cpu.scratch[25]=pos;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'ha;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"BB at %h",address);
                if(cpu.memory_read_lock!==(op[2:1]==3 && memory_request && !cpu.prefetch && !memory_write) ||
                   cpu.memory_write_unlock!==(op[2:1]==3 && memory_request && !cpu.prefetch && memory_write))
                    $fatal(1,"BB %h CMI function at %h",op,address);
                tick();
            end
            if(address!=='h310 || pc!==(op[0]!=value ? 13 : 11) ||
               cpu.nzvc!==4'ha || stores!=(op[2:1]!=0) || loads!=1 || ram[4]!==expected)
                $fatal(1,"BB %h pos %d value %b PC %h flags %h loads %d",op,pos,value,pc,cpu.nzvc,loads);
        end
    endtask
    task branch_low(input [7:0] op, input bit low, indexed_base);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            // CONTRL.MIC p.466 and OS.RED pp.1092,1094. Indexed
            // longword 4(R2) must come from address 16 before testing bit 0.
            stores=0; loads=0;
            ram[1]=indexed_base ? {24'h026241,op} : {16'h0002,8'h52,op};
            ram[2]=0; ram[3]=0;
            cpu.scratch[25]=1;
            cpu.scratch[26]=indexed_base ? 12 : {31'h7fffffff,low};
            ram[4]={31'h7fffffff,low};
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'ha;
            n=0;
            while(address!=='h310 && n<80) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"BLB at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==((op[0]!=low ? 11 : 9)+(indexed_base ? 1 : 0)) ||
               stores!=0 || loads!=(indexed_base ? 1 : 0) || cpu.nzvc!==4'ha)
                $fatal(1,"BLB %h low %b PC %h flags %h",op,low,pc,cpu.nzvc);
        end
    endtask
    task physical_vector;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            cpu.flow.va=19;
            cpu.mme=1;
            ram[4]='h800054c1;
            enter('heea);
            for(n=0;n<30 && address!=='heec;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || cpu.present!==1)
                    $fatal(1,"READ.PHY at %h",address);
                tick();
            end
            if(address!=='heec || cpu.mdr!==ram[4] || loads!=1 || stores!=0 || cpu.va!==19)
                $fatal(1,"READ.PHY at %h MDR %h VA %h",address,cpu.mdr,cpu.va);
            $display("PASS physical SCB vector read with mapping enabled");
        end
    endtask
    task push_fault;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // PUSHAL -63(PC) leaves a PC specifier in RNUM, but the
            // stack decrement at 206 must back up R14 (PCALL caller).
            ram[0]='h44440000; ram[1]='h00c1afdf; ram[2]=0;
            ram[4]='h12345678;
            cpu.scratch[38]=20; cpu.scratch[39]='hbeef;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<80 && address!=='h42f;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"PUSHAL at %h",address);
                tick();
            end
            if(address!=='h42f || cpu.scratch[38]!==16 || cpu.va!==16)
                $fatal(1,"PUSHAL VA %h SP %h",cpu.va,cpu.scratch[38]);
            // Abort the write and run the ordinary fault rollback.
            enter('hed0);
            for(n=0;n<12 && address!=='hf75;n=n+1) begin
                if(!commit || parity_error || unsupported) $fatal(1,"stack rollback at %h",address);
                tick();
            end
            if(address!=='hf75 || cpu.scratch[38]!==20 || cpu.rnum!==14 ||
               cpu.scratch[39]!=='hbeef || ram[4]!=='h12345678 || stores!=0)
                $fatal(1,"PUSHAL rollback SP %h register %d stores %d",cpu.scratch[38],cpu.rnum,stores);
            $display("PASS PUSHAL write fault restores implicit SP and leaves PC slot untouched");
        end
    endtask
    task rollback;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            // Stop between OS microinstructions as a fault would. Save
            // R2+4 then R3-1, and run IE.RBS.RBACK to its return.
            cpu.scratch[26]=100; cpu.scratch[27]=77;
            cpu.rnum=2; cpu.operands.count=2; cpu.operands.size=2; cpu.operands.size_known=1;
            enter('h4d3); tick();
            cpu.rnum=3; cpu.operands.size=0;
            enter('h144); tick();
            if(cpu.scratch[26]!==104 || cpu.scratch[27]!==76)
                $fatal(1,"backup setup %h %h",cpu.scratch[26],cpu.scratch[27]);
            enter('hed0);
            for(n=0;n<12 && address!=='hf75;n=n+1) begin
                if(!commit || parity_error!==0 || unsupported===1)
                    $fatal(1,"RBS at %h",address);
                tick();
            end
            if(address!=='hf75 || cpu.scratch[26]!==100 || cpu.scratch[27]!==77 ||
               cpu.rnum!==3 || cpu.step_count!==0)
                $fatal(1,"rollback %h R2 %h R3 %h RNUM %h count %h",address,
                       cpu.scratch[26],cpu.scratch[27],cpu.rnum,cpu.step_count);
            $display("PASS RBS replay of longword increment and byte decrement");
        end
    endtask
    task interval_transfer(input [31:0] count, input step);
        integer n, vectors;
        reg [31:0] expected;
        reg overflow, carry;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0; vectors=0;
            // Transfer with the timer stopped. INCL must execute once
            // across the service vector. Read ICR and ICCS via MFPR.
            ram[0]='h44440000; ram[1]='hda1952da;
            ram[2]='h54d61853; ram[3]='hdb551adb; ram[4]='h5618; ram[5]=0;
            // Optional MTPR R7,ICCS requests a single tick after INCL.
            if(step) begin
                ram[3]='hdb1857da; ram[4]='h18db551a; ram[5]='h56;
            end
            overflow=step && (&count);
            carry=step && (&count[15:0]) && !overflow;
            expected=count+(step && !overflow);
            cpu.scratch[31]='h60;
            cpu.scratch[26]=count; cpu.scratch[27]='h50; cpu.scratch[28]=7;
            cpu.scratch[29]='hdeadbeef; cpu.scratch[30]='hdeadbeef;
            cpu.scratch[54]='hfedc9876;
            enter('h81e); tick(); enter('h817);
            // Keep overflow pending for ICCS readback. The interrupt
            // and handler return are exercised separately in decimal_tb.
            cpu.status.ipl='h18;
            for(n=0;n<300 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || cpu.present!==1)
                    $fatal(1,"timer at %h PC %h",address,pc);
                if(cpu.timer_vector) begin
                    if(commit || (vectors==0 ? pc!==12 || cpu.scratch[28]!==7 : pc!==17 || cpu.scratch[28]!==8)) $fatal(1,"service inhibit");
                    vectors=vectors+1;
                end
                if($test$plusargs("timer") && (commit || cpu.timer_vector))
                    $display("TOK %h pc %h wb %h drive %b hi %h tok %h q %h",address,pc,wbus,cpu.driven,cpu.scratch[54],cpu.timer.data,cpu.q);
                tick();
            end
            if(address!=='h310 || pc!==(step ? 23 : 20) || cpu.scratch[29]!==expected ||
               cpu.scratch[30]!== (overflow ? 'hc0 : 'h40) || vectors!=(carry ? 2 : 1) ||
               cpu.scratch[28]!==8 || cpu.scratch[54]!=={count[31:16],expected[31:16]+16'd1} ||
               cpu.timer.iicr!==expected[15:0] || cpu.timer_service || cpu.timer_irq!==overflow ||
               cpu.timer.vp!==(&expected[31:16]))
                $fatal(1,"transfer %h at %h PC %h vec %d R4 %h high %h timer %h ICR %h ICCS %h",
                       count,address,pc,vectors,cpu.scratch[28],cpu.scratch[54],cpu.timer.data,cpu.scratch[29],cpu.scratch[30]);
        end
    endtask
    task cache_ipr(input [7:0] ipr,input [31:0] value);
        integer n,clears,resets;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0; clears=0; resets=0;
            ram[0]='h44440000;
            ram[1]={8'b0,ipr,8'h52,8'hda}; // MTPR R2,IPR
            ram[2]=0; ram[3]=0;
            cpu.scratch[26]=value;
            if(ipr=='h19) cpu.scratch[54]='h11225aa5;
            enter('h81e); tick(); enter('h817);
            // CHK.CON leaves two in STEPC before the next IRD1.
            if(ipr=='h39) cpu.flow.step_count=2;
            cpu.cache_disabled=1;
            cpu.tb_error=1; cpu.bus_error=1; cpu.nxm=1;
            for(n=0;n<3000 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || cpu.present!==1)
                    $fatal(1,"MTPR %h at %h",ipr,address);
                // SELECT.IPR (p.856) returns with PL loaded directly
                // from the literal. That cycle does not drive WBUS.
                if(ipr=='h19 && commit) begin
                    if(address=='h393 && cpu.flow.position!==24)
                        $fatal(1,"timer dispatch PL %h",cpu.flow.position);
                    if(!cpu.driven && address!='hfbf && address!='hdeb)
                        $fatal(1,"timer undriven %h",address);
                end
                if(ipr=='h3f && address=='h17fc && cpu.va!==value) $fatal(1,"TBCK VA %h",cpu.va);
                if(cpu.io_init) resets=resets+1;
                if(cpu.clear_cache) begin
                    if(cpu.va!==clears*4) $fatal(1,"cache address %h",cpu.va);
                    clears=clears+1;
                end
                tick();
            end
            if(address!=='h310 || pc!==9 || stores!=0 || loads!=0 ||
               (ipr=='h19 && (cpu.scratch[54]!=={value[31:16],16'h5aa5} ||
                   cpu.timer.inir!==value[15:0] || cpu.timer.tvp!==(&value[31:16]) || cpu.timer.iicr!==0)) ||
               (ipr=='h28 && cpu.fp_enabled!==value[15]) ||
               (ipr=='h3f && cpu.nzvc[3:1]!=={value[31],~|value,1'b1}) ||
               cpu.nxm!==(ipr=='h26 ? ~value[3] : 1'b1) ||
               resets!=(ipr=='h37 ? 800 : 0) ||
               clears!=((ipr=='h25 && !value[0]) ? 1024 : 0) ||
               cpu.cache_disabled!==(ipr=='h25 ? value[0] : 1'b1) ||
               {cpu.bus_error,cpu.tb_error}!==(ipr=='h26 ? ~value[3:2] : 2'b11))
                $fatal(1,"MTPR %h value %h address %h clears %d disable %b errors %b",ipr,value,
                       address,clears,cpu.cache_disabled,{cpu.bus_error,cpu.tb_error});
        end
    endtask
    task invalidate_single;
        integer row;
        reg [39:0] line0,line1;
        begin
            line0={1'b0,16'h801d,23'h700000};
            line1={1'b1,16'h801c,23'h700000};
            for(row=0;row<256;row=row+1) begin
                cpu.translations.bank[0].ram[row]=line0;
                cpu.translations.bank[1].ram[row]=line1;
            end
            // The first target is in group 1. Its process-space alias
            // and the other group at the same index must survive.
            cache_ipr('h3a,'h801c8aff);
            cache_ipr('h3a,'h001d8a00);
            for(row=0;row<256;row=row+1) begin
                if((row=='h45 ? cpu.translations.bank[0].ram[row][38]!==0 :
                                cpu.translations.bank[0].ram[row]!==line0) ||
                   (row=='hc5 ? cpu.translations.bank[1].ram[row][38]!==0 :
                                cpu.translations.bank[1].ram[row]!==line1))
                    $fatal(1,"TBIS wrong entry in row %h",row);
            end
            $display("PASS TBIS in both groups with matching process and system indices");
        end
    endtask
    task invalidate_all;
        integer row;
        begin
            for(row=0;row<256;row=row+1) begin
                cpu.translations.bank[0].ram[row]='1;
                cpu.translations.bank[1].ram[row]='1;
            end
            cache_ipr('h39,0);
            for(row=0;row<256;row=row+1) begin
                if(cpu.translations.bank[0].ram[row][38]!==0 ||
                   cpu.translations.bank[1].ram[row][38]!==0)
                    $fatal(1,"TBIA left valid entry in row %d",row);
            end
            $display("PASS MTPR TBIA invalidated both groups in both address spaces");
        end
    endtask
    task write_page(input [7:0] number, input [31:0] value, expected);
        begin
            cpu.scratch[40+number]=~expected;
            cache_ipr(number,value);
            if(cpu.scratch[40+number]!==expected)
                $fatal(1,"MTPR %h source %h result %h expected %h",
                       number,value,cpu.scratch[40+number],expected);
        end
    endtask
    task read_base(input [7:0] number);
        integer n;
        reg [31:0] value;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]={16'h0051,number,8'hdb}; ram[2]=0; ram[3]=0;
            value=32'h13240+number*512;
            cpu.scratch[40+number]=value;
            cpu.scratch[25]='1;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<80 && address!=='h310;n=n+1) begin
                if($test$plusargs("ipr") && commit)
                    $display("IPR %h RNUM %h MDR %h WB %h",address,cpu.rnum,cpu.mdr,wbus);
                if(parity_error || unsupported || !cpu.present) $fatal(1,"IPR %h at %h",number,address);
                tick();
            end
            if(address!=='h310 || pc!==9 || cpu.scratch[25]!==value)
                $fatal(1,"MFPR %h PC %h R1 %h expected %h",number,pc,cpu.scratch[25],value);
            cpu.scratch[40+number]=0;
        end
    endtask
    task console_status(input [31:0] value);
        integer n;
        begin
            reset=1; tick(); reset=0;
            // Mask delivery, write both sources and read back their CSRs.
            ram[0]='h44440000; ram[1]='hda1214da; ram[2]='h52da2052;
            ram[3]='h5320db22; ram[4]='h005422db; ram[5]=0;
            cpu.scratch[26]=value; cpu.scratch[27]='1; cpu.scratch[28]='1;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<250 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"console status at %h",address);
                tick();
            end
            if(address!=='h310 || cpu.scratch[27]!==(value & 'h40) ||
               cpu.scratch[28]!==('h80 | (value & 'h40)) || cpu.console_irq!==value[6])
                $fatal(1,"RXCS %h TXCS %h",cpu.scratch[27],cpu.scratch[28]);
        end
    endtask
    task console_service(input bit receive_char);
        integer n,services;
        begin
            reset=1; tick(); reset=0; services=0;
            // MTPR #20,IPL / MTPR R2,RXCS / MTPR R2,TXCS /
            // MTPR #0,IPL / INCL R1. Both sources use IPL 20.
            ram[0]='h44440000; ram[1]='hda1214da; ram[2]='h52da2052;
            ram[3]='h1200da22; ram[4]='h51d6; ram[5]=0;
            cpu.scratch[14]='h200; cpu.scratch[26]='h40; cpu.scratch[25]=9;
            rx_valid=receive_char;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<250 && address!=='heee;n=n+1) begin
                if(cpu.console_vector) begin
                    services=services+1;
                    if(cpu.ipl!==0 || cpu.ir!=='hd6 || commit)
                        $fatal(1,"console interrupt priority or retirement");
                end
                if(unsupported || parity_error || !cpu.present) $fatal(1,"console interrupt at %h",address);
                tick();
            end
            if(address!=='heee || services!=1 || cpu.va!==(receive_char ? 'h2f8 : 'h2fc) ||
               cpu.scratch[8]!=='h140000 || cpu.scratch[25]!==9 ||
               cpu.console_irq!==receive_char || cpu.rx_take || !cpu.tx_ready)
                $fatal(1,"console vector %h VA %h IPL %h pending %b",address,
                       cpu.va,cpu.scratch[8],cpu.console_irq);
            cpu.scratch[14]=0; rx_valid=0;
        end
    endtask
    task stack_register(input [7:0] ipr, input bit on_isp);
        integer n,slot;
        reg active;
        begin
            reset=1; tick(); reset=0;
            // MFPR #ipr,R2 / MTPR R1,#ipr / MFPR #ipr,R3 / HALT
            ram[0]='h44440000; ram[1]={16'hda52,ipr,8'hdb};
            ram[2]={ipr,8'hdb,ipr,8'h51}; ram[3]='h53;
            cpu.scratch[25]='h7ffb0200;
            cpu.scratch[38]='h800;
            for(slot=0;slot<=4;slot=slot+1) cpu.scratch[40+slot]=256+32*slot;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=on_isp;
            active=ipr==(on_isp ? 4 : 0);
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"stack IPR %h at %h",ipr,address);
                tick();
            end
            if(address!=='h310 || pc!==15 || cpu.scratch[26]!==(active ? 2048 : 256+32*ipr) ||
               cpu.scratch[27]!=='h7ffb0200 || cpu.scratch[38]!==(active ? 'h7ffb0200 : 2048))
                $fatal(1,"stack IPR %h IS %b PC %h old %h new %h SP %h",
                       ipr,on_isp,pc,cpu.scratch[26],cpu.scratch[27],cpu.scratch[38]);
            for(slot=0;slot<=4;slot=slot+1)
                if(cpu.scratch[40+slot]!==(!active && slot==ipr ? 'h7ffb0200 : 256+32*slot))
                    $fatal(1,"stack IPR %h IS %b saved slot %d = %h",ipr,on_isp,slot,cpu.scratch[40+slot]);
        end
    endtask
    task time_of_year(input [31:0] base,delta,input bit cold,input integer changes);
        integer n,reads;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]='hdb1b52da;
            ram[2]='h0000531b; ram[3]=0;
            if(cold) ram[1]='h00531bdb;
            cpu.scratch[26]=base; cpu.scratch[27]='hbad;
            reads=0;
            expected=cold || changes>=6 ? 0 : base+delta+changes;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<1000 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"TODR at %h",address);
                if(address=='h398 && commit) cpu.toy.elapsed=delta;
                if(address=='hea6 && commit) begin
                    // Tick between the two samples of the counter.
                    if(reads%8==4 && reads/8<changes) cpu.toy.elapsed=cpu.toy.elapsed+1;
                    reads=reads+1;
                end
                tick();
            end
            if(reads!=(changes>=6 ? 48 : 8*(1+changes)) || address!=='h310 || pc!==(cold ? 9 : 12) || cpu.scratch[27]!==expected ||
               cpu.nzvc!=={expected[31],~|expected,2'b00})
                $fatal(1,"TODR reads %d %h + %h got %h expected %h PC %h flags %h",reads,base,delta,cpu.scratch[27],expected,pc,cpu.nzvc);
        end
    endtask
    task ast_register(input [31:0] value);
        integer n;
        begin
            reset=1; tick(); reset=0;
            // MTPR R1,#ASTLVL / MFPR #ASTLVL,R2 / HALT
            ram[0]='h44440000; ram[1]='hdb1351da;
            ram[2]='h00005213; ram[3]=0;
            cpu.scratch[25]=value; cpu.scratch[26]='hbad;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"ASTLVL value %h at %h",value,address);
                tick();
            end
            if(address!=='h310 || pc!==12 || cpu.ast_level!==value[2:0] ||
               cpu.scratch[26]!=={29'b0,value[2:0]} || cpu.scratch[25]!==value ||
               cpu.nzvc!=={1'b0,~|value[2:0],2'b0})
                $fatal(1,"ASTLVL %h got %h MFPR %h PC %h NZVC %h",value,cpu.ast_level,cpu.scratch[26],pc,cpu.nzvc);
        end
    endtask
    task software_service;
        integer n,services;
        begin
            reset=1; tick(); reset=0; services=0;
            // MTPR #8,IPL / MTPR R2,SISR / MTPR #7,IPL / INCL R1
            ram[0]='h44440000; ram[1]='hda1208da;
            ram[2]='h07da1552; ram[3]='h0051d612; ram[4]=0;
            cpu.scratch[14]='h200; cpu.scratch[26]='h108; cpu.scratch[25]=9;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<250 && address!=='heee;n=n+1) begin
                if(cpu.software_vector) begin
                    services=services+1;
                    if(cpu.ipl!==7 || cpu.software_level!==8 || cpu.ir!=='hd6 || commit)
                        $fatal(1,"software interrupt priority or retirement");
                end
                if(unsupported || parity_error || !cpu.present) $fatal(1,"software interrupt at %h",address);
                tick();
            end
            if(address!=='heee || services!=1 || cpu.va!=='h2a0 || cpu.scratch[8]!=='h80000 ||
               cpu.scratch[15]!==8 || cpu.software_level!==3 || cpu.scratch[25]!==9)
                $fatal(1,"software vector %h VA %h IPL %h pending %h priority %h",address,
                       cpu.va,cpu.scratch[8],cpu.scratch[15],cpu.software_level);
            cpu.scratch[14]=0; cpu.scratch[15]=0;
        end
    endtask
    task software_request(input [15:0] pending, input [31:0] request, input [4:0] priority_level);
        integer n;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0;
            // Mask interrupts, replace SISR, submit SIRR, then MFPR SISR,R1.
            ram[0]='h44440000; ram[1]='hda121fda;
            ram[2]='h52da1553; ram[3]='h5115db14; ram[4]=0;
            cpu.scratch[27]=pending; cpu.scratch[26]=request; cpu.scratch[25]='1;
            expected=pending | (request[3:0]==0 ? 0 : 32'b1<<request[3:0]);
            enter('h81e); tick(); enter('h817);
            for(n=0;n<250 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"software IPR at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==18 || cpu.ipl!==31 || cpu.software_level!==priority_level ||
               cpu.scratch[25]!==expected || cpu.scratch[15]!==expected)
                $fatal(1,"SISR %h SIRR %h got %h priority %h R1 %h PC %h",pending,request,
                       cpu.scratch[15],cpu.software_level,cpu.scratch[25],pc);
        end
    endtask
    // MPRCHM.MIC p.858. Source in Q, processor register number in MDR.
    task memory_mtpr(input [31:0] instruction, input [7:0] extension, input integer endpc);
        integer n;
        begin
            reset=1; tick(); reset=0; loads=0; stores=0;
            ram[0]='h44440000; ram[1]=instruction; ram[2]={24'b0,extension}; ram[3]=0;
            ram[4]=11; ram[5]='h12;
            cpu.scratch[26]=16; cpu.scratch[27]=1; cpu.scratch[28]=12;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"memory MTPR %h at %h",instruction,address);
                tick();
            end
            if(address!=='h310 || pc!==endpc || cpu.ipl!==11 || cpu.nzvc!==1 || loads!=2 || stores!=0)
                $fatal(1,"memory MTPR %h PC %h IPL %h flags %h reads %d",instruction,pc,cpu.ipl,cpu.nzvc,loads);
        end
    endtask
    task round_trip_ipl(input [4:0] level);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={8'hdb,8'h12,3'b0,level,8'hda}; // MTPR #level,#IPL
            ram[2]='h5112; ram[3]=0;              // MFPR #IPL,R1
            cpu.scratch[25]='1;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"IPL at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==12 || cpu.ipl!==level || cpu.scratch[25]!=={27'b0,level})
                $fatal(1,"IPL expected %d got %d R1 %h PC %h",level,cpu.ipl,cpu.scratch[25],pc);
        end
    endtask
    task round_trip_cadr(input bit disabled);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={8'hdb,8'h25,7'b0,disabled,8'hda};
            ram[2]='h5125; ram[3]=0;
            cpu.scratch[25]='1;
            enter('h81e); tick(); enter('h817);
            cpu.cache_disabled=!disabled;
            for(n=0;n<3000 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"CADR at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==12 || cpu.cache_disabled!==disabled ||
               cpu.scratch[25]!=={31'b0,disabled})
                $fatal(1,"CADR expected %b R1 %h PC %h",disabled,cpu.scratch[25],pc);
        end
    endtask
    task read_mapen;
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]='h005038db; ram[2]=0; ram[3]=0;
            cpu.scratch[24]='1;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<80 && address!=='h310;n=n+1) begin
                if(parity_error || unsupported) $fatal(1,"MAPEN at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || cpu.scratch[24]!==0)
                $fatal(1,"MFPR MAPEN PC %h R0 %h",pc,cpu.scratch[24]);
        end
    endtask
    task store_processor_register(input [7:0] ipr, input [31:0] expected);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={16'h0080,ipr,8'hdb}; // MFPR #ipr,(R0)+
            ram[2]=0; ram[3]=0; ram[4]='hdeadbeef;
            cpu.scratch[24]=16;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            cpu.tbgdr=3; cpu.cache_disabled=1; cpu.tb_error=1; cpu.bus_error=1;
            if(ipr=='h17) begin
                cpu.tbgpr=10; cpu.vector_written=1; cpu.nxm=1; cpu.saved_mode=4;
            end
            for(n=0;n<80 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported!==0 || !cpu.present)
                    $fatal(1,"MFPR store at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || stores!=1 || loads!=0 ||
               ram[4]!==expected || cpu.scratch[24]!==20 || cpu.nzvc!==(expected==0 ? 5 : 1))
                $fatal(1,"MFPR memory PC %h R0 %h RAM %h CC %h",pc,cpu.scratch[24],ram[4],cpu.nzvc);
        end
    endtask
    task read_sid;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]='h00583edb; // MFPR #62,R8 followed by HALT
            ram[2]=0; ram[3]=0;
            cpu.scratch[32]=0;
            enter('h81e); tick(); enter('h817);
            n=0;
            while(address!=='h310 && n<80) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"MFPR SID at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==9 || stores!=0 || loads!=0 || cpu.scratch[32]!==32'h02005eff)
                $fatal(1,"MFPR SID PC %h R8 %h",pc,cpu.scratch[32]);
            $display("PASS unpatched MFPR SID");
        end
    endtask
    task address_op(input [7:0] op, spec, input [31:0] expected);
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={spec==8'h62 ? 16'h0053 : 16'h53fc,spec,op};
            ram[2]=0; ram[3]=0;
            cpu.scratch[26]='h80000008;
            cpu.scratch[27]=0;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=7;
            n=0;
            while(address!=='h310 && n<80) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"MOVA at %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==(spec==8'h62 ? 9 : 10) || stores!=0 || loads!=0 ||
               cpu.scratch[27]!==expected || cpu.nzvc!=={expected[31],3'b001})
                $fatal(1,"MOVA %h spec %h PC %h R3 %h flags %h",op,spec,pc,cpu.scratch[27],cpu.nzvc);
        end
    endtask
    integer i,j,k;
    reg [31:0] values[0:5];
    task change_status(input bit clear_bits, input [15:0] mask, input [7:0] initial_psw);
        integer n;
        reg [7:0] expected;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000;
            ram[1]={16'b0,8'h52,clear_bits ? 8'hb9 : 8'hb8};
            ram[2]=0;
            cpu.scratch[26]={16'hffff,mask};
            enter('h81e); tick(); enter('h817);
            {cpu.psw_controls,cpu.nzvc}=initial_psw;
            expected=|mask[15:8] ? initial_psw :
                     clear_bits ? initial_psw & ~mask[7:0] : initial_psw | mask[7:0];
            for(n=0;n<60 && address!=='h310 && address!=='hff8;n=n+1) begin
                if(unsupported===1 || parity_error!==0 || !cpu.present)
                    $fatal(1,"PSW mask %h at %h",mask,address);
                tick();
            end
            if(address!==((|mask[15:8]) ? 'hff8 : 'h310) ||
               {cpu.psw_controls,cpu.nzvc}!==expected || loads!=0 || stores!=0 ||
               cpu.scratch[26]!=={16'hffff,mask} || (!(|mask[15:8]) && pc!==8))
                $fatal(1,"PSW clear %b mask %h at %h PC %h got %h expected %h",
                       clear_bits,mask,address,pc,{cpu.psw_controls,cpu.nzvc},expected);
        end
    endtask
    // OS.RED-READ.EXIT (010E) dispatches the dividend through OS.QRED.
    // EDIV (R2),src,R4,R5. Use a nonzero high word except for short literals.
    task automatic ediv_source(input [7:0] spec, input [63:0] extension,
                               input integer extra, base, final_base);
        integer n;
        bit indirect;
        reg [127:0] code;
        reg [63:0] dividend;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ediv_inline=spec==8'h8f;
            indirect=spec=='h9b || spec=='hbf || spec=='hdf || spec=='hff || spec=='hbb || spec=='hdb || spec=='hfb;
            dividend=spec<64 ? spec : 64'h10000002a;
            code={40'b0,extension,spec,16'h627b} | (128'h5554 << (24+8*extra));
            ram[0]='h44440000;
            {ram[4],ram[3],ram[2],ram[1]}=code;
            if(!ediv_inline) ram[4]=3;
            if(indirect) begin ram[5]=24; {ram[7],ram[6]}=dividend; end
            else {ram[6],ram[5]}=dividend;
            if(ediv_inline) ram[7]=3;
            cpu.scratch[26]=ediv_inline ? 28 : 16;
            cpu.scratch[27]=1; cpu.scratch[35]=base;
            cpu.scratch[28]='hbad; cpu.scratch[29]='hbad;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"EDIV source %h uPC %h PC %h",spec,address,pc);
                tick();
            end
            if(address!=='h310 || pc!==11+extra || stores!=0 || cpu.scratch[35]!==final_base ||
               loads!==(ediv_inline || spec<64 ? 1 : 3+indirect) || cpu.nzvc!==0 ||
               cpu.scratch[28]!==dividend/3 || cpu.scratch[29]!==dividend%3)
                $fatal(1,"EDIV %h uPC %h PC %h R11 %h loads %d Q %h R %h flags %h",
                       spec,address,pc,cpu.scratch[35],loads,cpu.scratch[28],cpu.scratch[29],cpu.nzvc);
            ediv_inline=0;
        end
    endtask
    // INTLOG.MIC pp.233–236. The quotient GPR is selected by saved RNUM
    // while the remainder uses the final OS.WRT1 operand.
    task automatic ediv_memory_remainder(input [7:0] spec, input [31:0] displacement,
                                         input [31:0] base, final_base,
                                         input signed [31:0] dividend);
        integer n;
        reg indirect;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]='h5450527b; // EDIV R2,R0,R4,dst
            ram[2]={displacement[23:0],spec}; ram[3]={24'b0,displacement[31:24]};
            indirect=spec=='h9e || spec=='hbe || spec=='hde || spec=='hfe;
            ram[4]=indirect ? 20 : 'hdeadbeef; ram[5]='h12345678;
            cpu.scratch[24]=dividend; cpu.scratch[25]={32{dividend[31]}};
            cpu.scratch[27]=1; cpu.scratch[26]=3; cpu.scratch[28]='hbad; cpu.scratch[38]=base;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<140 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"EDIV remainder %h uPC %h PC %h",spec,address,pc);
                tick();
            end
            if(address!=='h310 || $signed(cpu.scratch[28])!==dividend/3 ||
               $signed(ram[indirect ? 5 : 4])!==dividend%3 || cpu.scratch[38]!==final_base ||
               cpu.scratch[24]!==dividend || (indirect ? ram[4]!==20 : ram[5]!=='h12345678) ||
               loads!=indirect || stores!=1 || cpu.nzvc!=={dividend[31],3'b0})
                $fatal(1,"EDIV %h quotient %h remainder %h SP %h flags %h",spec,
                       cpu.scratch[28],ram[indirect ? 5 : 4],cpu.scratch[38],cpu.nzvc);
        end
    endtask
    task extended_divide(input signed [63:0] dividend, input signed [31:0] divisor,
                         input bit registers=0, input bit stack=0);
        reg signed [63:0] quotient;
        reg [31:0] expected, remainder, actual;
        reg overflow;
        integer n;
        begin
            reset=1; tick(); reset=0; stores=0; loads=0;
            ram[0]='h44440000; ram[1]={registers ? 16'h5450 : 16'h6767,divisor==10 ? 8'h0a : 8'h52,8'h7b};
            ram[2]='h53; ram[3]=0;
            if(stack) begin
                // EDIV R2,(SP)+,R1,R0
                ram[1]='h518e527b; ram[2]='h50;
                cpu.scratch[38]=16;
            end
            {ram[5],ram[4]}=dividend;
            cpu.scratch[31]=16; cpu.scratch[27]=32'hbad;
            cpu.scratch[26]=divisor; {cpu.scratch[25],cpu.scratch[24]}=dividend;
            cpu.scratch[28]='hbad;
            quotient=divisor==0 ? 0 : dividend/divisor;
            overflow=quotient!=$signed(quotient[31:0]);
            expected=divisor==0 || overflow ? dividend[31:0] : quotient[31:0];
            remainder=divisor==0 || overflow ? 0 : dividend%divisor;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<140 && address!=='h310 && address!=='hfb8;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"EDIV uPC %h PC %h",address,pc);
                tick();
            end
            actual=stack ? cpu.scratch[25] : registers ? cpu.scratch[28] : ram[4];
            if(address!==(divisor==0 ? 'hfb8 : 'h310) || actual!==expected ||
               (stack ? cpu.scratch[24] : cpu.scratch[27])!==remainder ||
               (stack && (cpu.scratch[38]!==24 || ram[4]!==dividend[31:0])) ||
               stores!=((registers || stack) ? 0 : 1) || loads!=(registers ? 0 : 2) ||
               ram[5]!==dividend[63:32] ||
               (divisor!=0 && cpu.nzvc!=={expected[31],~|expected,overflow,1'b0}))
                $fatal(1,"EDIV %d / %d got %h rem %h nzvc %h want %h rem %h",dividend,divisor,actual,stack ? cpu.scratch[24] : cpu.scratch[27],cpu.nzvc,expected,remainder);
        end
    endtask
    initial begin
        for(i=0;i<=17;i=i+1) monitor_field(i);
        monitor_product();
        $display("PASS MONITOR SYSTEM byte widths and PROCESSES deferred EMUL");
        quad_pointer(0); quad_pointer(1);
        if($test$plusargs("pointeronly")) $finish;
        for(i=0;i<4;i=i+1) begin
            float_store(8'h70-(i[1]*32)+(i[0]*2),'h60,0);
            float_store(8'h70-(i[1]*32)+(i[0]*2),'h80,1);
            float_store(8'h70-(i[1]*32)+(i[0]*2),'ha0,1);
            float_store(8'h70-(i[1]*32)+(i[0]*2),'h41,1);
        end
        $display("PASS MOVF/D and MNEGF/D memory destinations including AACRT060 IVP");
        if($test$plusargs("floatonly")) $finish;
        inline_move('hde,4); inline_move('h9e,1); inline_move('h3e,2);
        $display("PASS MOVAL/B/W address of inline data after BGEQ");
        if($test$plusargs("inlineonly")) $finish;
        ediv_source('h7b,0,0,28,20);
        ediv_source('h9b,0,0,20,24);
        ediv_source('h9f,20,4,0,0);
        ediv_source('hbb,4,1,16,16);
        ediv_source('hdb,4,2,16,16);
        ediv_source('hfb,4,4,16,16);
        ediv_source('hbf,12,1,0,0);
        ediv_source('hdf,11,2,0,0);
        ediv_source('hff,9,4,0,0);
        ediv_source('h43,'h6b,1,12,12);
        ediv_source('h8f,64'h10000002a,8,0,0);
        ediv_source('h29,0,0,0,0);
        $display("PASS EDIV memory divisor and quadword source modes");
        if($test$plusargs("edonly")) $finish;
        stack_deferred_clear('h94,'ha5a5a500);
        stack_deferred_clear('hb4,'ha5a50000);
        stack_deferred_clear('hd4,0);
        stack_deferred_clear('h7c,0);
        $display("PASS CLR deferred stack destination at all four widths");
        quad_source('h9b); quad_source('h7b); quad_source('hbf);
        $display("PASS MOVQ deferred autoincrement, autodecrement and relative deferred");
        for(integer f='hea;f<='hef;f=f+1) begin
            field_base(f,'h88); field_base(f,'h78);
            field_base(f,'h98); field_base(f,'h9f);
        end
        $display("PASS FFS/FFC, CMPV/CMPZV, EXTV/EXTZV auto-update and absolute bases");
        for(i=0;i<2;i=i+1) begin
            change_status(i,0,'h5a);
            change_status(i,'ha5,'h3c);
            change_status(i,'hff,'h81);
            change_status(i,'h101,'ha0);
            change_status(i,'h800f,'h5a);
        end
        $display("PASS BISPSW and BICPSW masks, controls, NZVC and reserved operand entry");
        signed_extract(1,0,3,5,1);
        signed_extract(1,28,9,64'h0b_40000000,1);
        time_of_year(0,32'h12345678,1,0);
        time_of_year(32'h12345678,0,0,0);
        time_of_year(32'h76543210,32'h12345678,0,0);
        time_of_year(32'hfffffffe,2,0,0);
        time_of_year(32'h12345678,32'hffff,0,1);
        time_of_year(32'h12345678,32'hffff,0,6);
        $display("PASS MFPR/MTPR TODR unset, base time, elapsed bytes and wrap");
        indexed_push_long();
        rotate_indexed(0); rotate_indexed(1); rotate_indexed(31); rotate_indexed(33);
        for(i=0;i<=4;i=i+1) begin
            stack_register(i,0); stack_register(i,1);
            ast_register(i);
        end
        $display("PASS MFPR and MTPR KSP, ESP, SSP, USP and ISP on kernel and interrupt stacks");
        ast_register(32'hfffffff9);
        $display("PASS MTPR and MFPR ASTLVL levels 0 through 4 and source masking");
        software_request(0,5,5);
        software_request('h804,2,11);
        software_request('h804,7,11);
        software_request('h804,11,11);
        software_request('h804,'hffff000f,15);
        software_request(0,0,0);
        software_service();
        console_service(0);
        console_service(1);
        console_status('h40);
        console_status('h10000); // S199T MTPR at PC 21AEF
        console_status('h10040);
        // Kernel counterparts of the txdb_tb user-mode interlocks.
        console_status('h41);
        console_status('h80);
        for(i=0;i<2;i=i+1) begin
            auto_bit_branch('h73,i[0]);
            auto_bit_branch('h83,i[0]);
            auto_bit_branch('h93,i[0]);
        end
        for(i='hea;i<='hef;i=i+1) indexed_width(i[7:0]);
        for(i='he0;i<='he7;i=i+1) begin
            indexed_position(i[7:0],0);
            indexed_position(i[7:0],1);
            indexed_bit_branch(i[7:0],0);
            indexed_bit_branch(i[7:0],1);
        end
        absolute_bit(0); absolute_bit(1);
        $display("PASS SISR/SIRR priority, software and console IPL masking, SCB vector addresses and CSR readback");
        extended_divide(64'h100000002,255,0,1);
        extended_divide(-123,17,0,1);
        extended_divide(123,10);
        extended_divide(0,10);
        extended_divide(-123,10);
        extended_divide(123,-10);
        extended_divide(-123,-10,1);
        extended_divide(64'h123456789,10,1);
        extended_divide(-64'h100000000,2);
        extended_divide(64'h100000000,2);
        extended_divide(64'h100000000,1);
        extended_divide(123,0);
        extended_divide(1,-2);
        extended_divide(64'hffffffff,-1);
        extended_divide(-64'h123456789,32'h80000000);
        extended_divide(64'h3fffffffffffffff,32'h7fffffff);
        extended_divide(64'h8000000000000000,-1);
        extended_divide(64'h7fffffff,1);
        extended_divide(-64'h80000001,1);
        extended_divide(64'h100000002,3);
        ediv_memory_remainder('h7e,0,20,16,41);
        ediv_memory_remainder('h7e,0,20,16,-41);
        ediv_memory_remainder('h6e,0,16,16,41);
        ediv_memory_remainder('h8e,0,16,20,41);
        ediv_memory_remainder('hae,'hfc,20,20,41);
        ediv_memory_remainder('hce,'hfffc,20,20,41);
        ediv_memory_remainder('hee,'hfffffffc,20,20,41);
        ediv_memory_remainder('h9f,16,20,20,41);
        ediv_memory_remainder('h43,'h6e,12,12,41);
        ediv_memory_remainder('h9e,0,16,20,41);
        ediv_memory_remainder('hbe,'hfc,20,20,41);
        ediv_memory_remainder('hde,'hfffc,20,20,41);
        ediv_memory_remainder('hfe,'hfffffffc,20,20,41);
        $display("PASS EDIV 13 memory remainders with independent quotient register");
        $display("PASS EDIV signed quadwords, in-place quotient, register pair, overflow and DBZ entry");
        for(i=0;i<3;i=i+1) for(j=0;j<2;j=j+1) begin
            unary_or_rotate(8'h92+(i<<5),j,32'h12345678);
            unary_or_rotate(8'h92+(i<<5),j,32'hffffffff);
            unary_or_rotate(8'h8e+(i<<5),j,0);
            unary_or_rotate(8'h8e+(i<<5),j,1);
            unary_or_rotate(8'h8e+(i<<5),j,32'hffffffff);
            unary_or_rotate(8'h8e+(i<<5),j,32'd1<<((8<<i)-1));
            if(i==0) begin
                unary_or_rotate(8'h9c,j,0);
                unary_or_rotate(8'h9c,j,32'h87654321);
                unary_or_rotate(8'h9c,j,32'h400);
            end
            sized(8'h96+(i<<5),j,0,-1,0);
            sized(8'h97+(i<<5),j,0,0,0);
            sized(8'h96+(i<<5),j,0,(32'd1<<((8<<i)-1))-1,0);
            sized(8'h97+(i<<5),j,0,32'd1<<((8<<i)-1),0);
            bit_three(8'h8d+(i<<5),j);
            sized(8'h8c+(i<<5),j,0,'h80808081,1);
            sized(8'h8c+(i<<5),j,0,'h80808081,'h80808081);
            bit_three(8'h8b+(i<<5),j);
            sized(8'h8a+(i<<5),j,0,'h80808081,1);
            sized(8'h8a+(i<<5),j,0,1,1);
            bit_three(8'h89+(i<<5),j);
            sized(8'h88+(i<<5),j,0,'h1,'h80808080);
            sized(8'h88+(i<<5),j,0,0,0);
        end
        $display("PASS BIS/BIC/XOR2/3 byte, word and longword register and memory destinations");
        for(i=0;i<3;i=i+1) for(j=0;j<2;j=j+1) begin
            compare_op('h93+(i<<5),j,'h80808080,'hffffffff);
            compare_op('h93+(i<<5),j,'hffff0000,'hffff0000);
            compare_op('h93+(i<<5),j,'hff,'h0f);
        end
        $display("PASS BITB/W/L register and memory, carry preserved");
        for(i=0;i<2;i=i+1) begin
            move_quad(i[0],5,64'h899abcde_12345678);
            move_quad(i[0],3,64'h12345678_87654321);
            move_quad(i[0],2,64'h87654321_fedcba98);
            move_quad(i[0],1,0);
            move_quad(i[0],1,64'h80000000_11223344);
            move_quad(i[0],1,64'h00000000_00000001);
            move_quad(i[0],0,0);
            move_quad(i[0],0,1);
            move_quad(i[0],0,64'hf7654321_12345678);
            find_first(i[0],0,6,'h7,1);
            find_first(i[0],0,6,'h3f,1);
            find_first(i[0],0,32,'h7fffffff,1);
            find_first(i[0],0,32,'hffffffff,1);
            find_first(i[0],12,7,0,1);
            find_first(i[0],28,9,64'h1e_ffffffff,1);
            find_first(i[0],28,9,64'h1f_ffffffff,1);
            find_first(i[0],0,6,'h38);
            find_first(i[0],0,6,'h40);
            find_first(i[0],0,32,'h80000000);
            find_first(i[0],12,7,'h7000f);
            find_first(i[0],28,9,64'h12_00000001);
            find_first(i[0],28,9,64'h20_00000001);
            for(j=0;j<=32;j=j+1) begin
                compare_field(j,0,i[0],13,0);
                compare_field(j,1,i[0],13,'hffffffff);
                signed_extract(i[0],13,j,64'h0123456789abcdef);
                signed_extract(i[0],13,j,64'h0123456789abcdef,0,1);
                find_first(i[0],13,j,64'h0123456789abcdef);
                find_first(i[0],13,j,64'h0123456789abcdef,1);
            end
            compare_field(0,0,i[0],0,0);
            compare_field(0,1,i[0],12,1);
            compare_field(32,0,i[0],0,'hfedcba98);
            compare_field(32,1,i[0],0,0);
            compare_field(32,0,i[0],12,0);
            compare_field(32,1,i[0],12,'h210fedcb);
            compare_field(9,0,i[0],0,'h98);
            compare_field(9,0,i[0],12,'hffffffff);
            compare_field(9,0,i[0],28,'h101);
            compare_field(9,1,i[0],0,'h98);
            compare_field(9,1,i[0],12,0);
            compare_field(9,1,i[0],28,'hffffff0f);
            compare_field(9,1,i[0],29,'h7fffffff);
        end
        for(i='hea;i<='hef;i=i+1) begin
            oversized_field(i[7:0]);
            oversized_field(i[7:0],1);
        end
        $display("PASS six field operations at widths 0 through 32 and reserved operand at 33");
        $display("PASS CLRQ, MOVQ, FFS, FFC, CMPV and CMPZV register and memory, crossing fields and signed/unsigned flags");
        for(i=0;i<6;i=i+1) begin
            indexed_case(8'h8f+(i/2)*32,1<<(i/2),i[0]);
            case_branch(8'h8f+(i/2)*32,i[0],9,4,4,1);
            case_branch(8'h8f+(i/2)*32,i[0],9,5,9,1);
            case_branch(8'h8f+(i/2)*32,i[0],4,4,8,0);
            case_branch(8'h8f+(i/2)*32,i[0],10,4,0,0);
        end
        $display("PASS CASEB/W/L register and literal limits, selected and default paths");
        widen('h98,0); widen('h98,'h80); widen('h98,'h7f);
        widen('h99,0); widen('h99,'h80); widen('h99,'h7f);
        widen('h32,0); widen('h32,'h8000); widen('h32,'h7fff);
        for(i=0;i<4;i=i+1) begin
            condition_branch('h14+i[1],{i[0],3'b011},i[1]==i[0]);
            condition_branch('h1a+i[1],{1'b1,i[0],2'b10},i[1]==i[0]);
            condition_branch('h1c+i[1],{2'b00,i[0],1'b1},i[1]==i[0]);
            condition_branch('h1e+i[1],{3'b111,i[0]},i[1]==i[0]);
        end
        clear_test(0); clear_test(1); clear_test('h8000);
        $display("PASS signed and unsigned branches, CLRB and TSTW");
        acb_memory(0,5);
        acb_memory(1,3);
        for(i=0;i<2;i=i+1) begin
            acb_displacement('h9d,i[0]);
            acb_displacement('h3d,i[0]);
            acb_displacement('hf1,i[0]);
        end
        acb_relative();
        acb_indexed(0);
        acb_indexed(1);
        acb_indexed('h7fff);
        acb_register('hf1,2,3,5);
        acb_register('hf1,2,4,5);
        acb_register('hf1,2,-4,-3);
        acb_register('hf1,2,-4,-1);
        acb_register('hf1,'h7fffffff,1,0);
        acb_register('hf1,'h80000000,-1,0);
        acb_register('h9d,'h123400ff,1,0);
        acb_register('h9d,127,1,0);
        acb_register('h3d,'h12348000,-1,0);
        acb_register('h3d,0,'hffff,1);
        $display("PASS ACBB/W/L signed limit, step direction, overflow and carry");
        narrow_cases();
        indexed_bic_source();
        indexed_cases();
        divide_aligned('h038f8601,'h12340035,'h12340011,0);
        divide_aligned('h00038fa6,'h12340035,'h12340011,0);
        divide_aligned('h8fc60101,'h1a535,'h1a,1);
        divide_cases();
        multiply_cases();
        for(i=0;i<4;i=i+1) begin
            extended_product(i[1:0],16,1,1);
            extended_product(i[1:0],1,-1,1);
            extended_product(i[1:0],-1,1,0);
            extended_product(i[1:0],1,1,-2);
            extended_product(i[1:0],-1,-1,-1);
            extended_product(i[1:0],'h7fffffff,2,3);
            extended_product(i[1:0],'h80000000,'h80000000,-1);
            extended_product(i[1:0],'h80000000,'h7fffffff,'h80000000);
            extended_product(i[1:0],'h12345678,'h76543210,'hffffffff);
        end
        $display("PASS EMUL register and memory, both signs, carry and borrow");
        for(i=0;i<3;i=i+1) begin
            arithmetic_three(8'h81+(i<<5),-1,1,5);
            arithmetic_three(8'h81+(i<<5),(1<<((8<<i)-1))-1,1,10);
            arithmetic_three(8'h83+(i<<5),0,1,9);
            arithmetic_three(8'h83+(i<<5),1<<((8<<i)-1),1,2);
        end
        $display("PASS ADD3/SUB3 byte, word and longword autoincrement destinations and NZVC");
        for(i=0;i<32;i=i+1) begin
            insert_bits(i,0,1); insert_bits(i,0);
            insert_bits(i,33,1); insert_bits(i,63);
            insert_bits(i,1,1); insert_bits(i,7,1); insert_bits(i,32-i,1); insert_bits(i,32,1);
            insert_bits(i,1); insert_bits(i,7); insert_bits(i,32-i); insert_bits(i,32);
        end
        invalid_register_field(32,32); invalid_register_field(33,32);
        invalid_register_field(63,1); invalid_register_field(-1,2);
        sysgen_insert(0); sysgen_insert(1); indexed_insert();
        $display("PASS INSV indexed source, register and memory fields, including crossing writes and preserved flags");
        move_quad(1,8,64'h45678901_abcdef00);
        move_quad(0,9,64'h80000000_ffffffff);
        move_quad(1,9,64'h01234567_89abcdef);
        move_quad(1,6,64'h80808080_12345678);
        move_quad(1,4,64'h33331111_abcd1234);
        move_quad(1,10,1);
        move_quad(0,10,63);
        move_quad(1,10,0);
        move_quad(1,7,64'h11335577_aabbccdd);

        shift_quad(0,32,-1); shift_quad(1,-32,0);
        shift_quad(0,16,64'h12345678);
        for(i=-128;i<=127;i=i+1) begin
            shift_quad(0,i,64'h71234567_76543210);
            shift_quad(1,i,64'h81111111_abcdef98);
            shift_quad(2,i,64'h12345678_9abcdeff);
            shift_quad(3,i,64'hf0123456_789abcde);
            shift_quad(4,i,64'h7fffffff_ffffffff);
            shift_quad(5,i,64'hffff_ffff_8000_0000);
            shift_quad(0,i,-1);
            shift_quad(1,i,0);
        end
        $display("PASS ASHQ all 256 counts, register pairs, memory, stack and NZVC");
        packet_writes();
        quad_extra(1,0); quad_extra(1,1); quad_extra(0,0);
        indexed_push(); deferred_bit();
        $display("PASS CVTBL/BW/WL signs, indexed PUSHAB and deferred BBS");
        for(i=0;i<2;i=i+1) begin
            signed_extract(i[0],9,22,64'h40000200);
            signed_extract(i[0],9,22,64'h3ffffe00);
            signed_extract(i[0],9,22,0);
            signed_extract(i[0],0,0,64'h12345678);
            signed_extract(i[0],0,32,64'hfedcba98);
            signed_extract(i[0],15,32,64'h12345678fedcba98);
            signed_extract(i[0],31,1,64'h80000000);
            signed_extract(i[0],28,20,64'h1234fedcba987654);
            signed_extract(i[0],28,20,64'hfedc123456789abc);
        end
        $display("PASS EXTV signed single and double longword fields in registers and memory");
        for(i=0;i<4;i=i+1) begin
            deferred_unary('h96+i[1],i[0]);
            deferred_unary('hb6+i[1],i[0]);
            deferred_unary('hd6+i[1],i[0]);
            deferred_field(i[0],i[1],1);
            deferred_field(i[0],i[1],2);
            deferred_field(i[0],i[1],4);
        end
        $display("PASS CMPV/CMPZV PC and GPR displacement deferred, byte through longword");
        for(i='hea;i<='hef;i=i+1) if(i!='hec && i!='hed) begin
            field_store(i,'h6e); field_store(i,'h7e); field_store(i,'h8e);
            field_store(i,'hae); field_store(i,'haf); field_store(i,'h9f);
        end
        $display("PASS EXTV, EXTZV, FFS and FFC memory destinations and SP updates");
        deferred_add(); deferred_clear(); crossing_field(0,0); crossing_field(1,0); crossing_field(0,1);
        for(i=0;i<2;i=i+1) begin
            add_branch(8'hf2+i,1,2);
            add_branch(8'hf2+i,-1,4);
            add_branch(8'hf2+i,0,-1);
            add_branch(8'hf2+i,'h7fffffff,0);
        end
        absolute_counter('hf2); absolute_counter('hf3);
        memory_counter(8'hf2,4,3,1);
        memory_counter(8'hf3,4,3,1);
        memory_counter(8'hf2,4,3);
        memory_counter(8'hf3,4,3);
        memory_counter(8'hf2,0,32'h7fffffff);
        memory_counter(8'hf3,0,32'hffffffff);
        indexed_unary(8'hb6);
        indexed_unary(8'hb7);
        indexed_limit(8'hf2,4,0);
        indexed_limit(8'hf2,5,1);
        indexed_limit(8'hf3,4,1);
        $display("PASS AOBLSS/LEQ with PC-relative indexed limits");
        $display("PASS AOBLSS/LEQ and crossing EXTZV to autoincrement memory");
        jmp_stack(); jsb_return();
        $display("PASS JSB (R2) and RSB through the stack");
        auto_address('h7e,-8); auto_address('h7e,8);
        auto_address('hde,-4); auto_address('h9e,1); auto_address('h3e,2); auto_address('hde,4);
        rotate_memory_count(5); rotate_memory_count('hff);
        unary_or_rotate('h9c,1,'h81234567,1);
        $display("PASS ROTL through autoincrement destination");
        push_fault();
        inline_address('h9f,1); inline_address('h3f,2); inline_address('hdf,4);
        push_address('h9f); push_address('h3f); push_address('hdf);
        push_address('h7f); push_address('h3f,1); push_address('h7f,1);
        $display("PASS PUSHAB/W/L/Q relative and deferred stack writes");
        for(i=-128;i<=127;i=i+1) begin
            shift_long(1,i,'h81234567);
            shift_long(0,i,0); shift_long(0,i,1); shift_long(0,i,-1);
            shift_long(0,i,'h81234567); shift_long(0,i,'h40000000);
        end
        for(i=0;i<3;i=i+1) for(j=0;j<2;j=j+1) begin
            deferred_modify('h96+(i<<5),11,j);
            deferred_modify('h97+(i<<5),9,j);
            deferred_modify('h80+(i<<5),13,j);
            deferred_modify('h82+(i<<5),7,j);
            deferred_modify('h88+(i<<5),11,j);
            deferred_modify('h8a+(i<<5),8,j);
            deferred_modify('h8c+(i<<5),9,j);
        end
        $display("PASS INC DEC ADD SUB BIS BIC XOR deferred modify all widths");
        deferred_three('h81,'ha5a5a50d);
        deferred_three('h83,'ha5a5a507);
        deferred_three('h89,'ha5a5a50b);
        deferred_three('h8b,'ha5a5a508);
        deferred_three('h8d,'ha5a5a509);
        deferred_three('ha1,'ha5a5000d);
        deferred_three('ha3,'ha5a50007);
        deferred_three('ha9,'ha5a5000b);
        deferred_three('hab,'ha5a50008);
        deferred_three('had,'ha5a50009);
        deferred_three('hc1,'h0000000d);
        deferred_three('hc3,'h00000007);
        deferred_three('hc9,'h0000000b);
        deferred_three('hcb,'h00000008);
        deferred_three('hcd,'h00000009);
        $display("PASS ADD SUB BIS BIC XOR deferred stack results at all three widths");
        shift_destination('hbc,20,11,-4,-4,1);
        shift_destination('hdc,'hfffc,12,20,20,1);
        shift_destination('hfc,4,14,12,12,1);
        shift_destination('hbf,7,11,0,0,1);
        shift_destination('hdf,6,12,0,0,1);
        shift_destination('hff,4,14,0,0,1);
        shift_destination('h8c,0,10,16,20,0);
        shift_destination('h9c,0,10,16,20,1);
        $display("PASS ASHL indirect displacements and autoincrement destinations");
        $display("PASS ASHL all 256 signed byte counts with NZVC");
        directory_op('h00000331,12,'hdeadbeef,4'hb);
        directory_op('h00fffa31,3,'hdeadbeef,4'hb);
        directory_op('h0053629b,9,'hdead00fe,1);
        directory_op('h0053629a,9,'hfe,1);
        directory_op('h5302a23c,10,'hffcd,1);
        directory_op('h00006217,18,'hdeadbeef,4'hb);
        directory_op('h620411ef,11,6,1);
        directory_op('ha20400ef,12,0,5);
        directory_op('h620409ef,11,0,5);
        directory_op('h620418ef,11,15,1);
        $display("PASS EXTZV memory fields at byte and bit offsets");
        indexed_increment_source('h90,1,'h123456ef);
        indexed_increment_source('hb0,2,'h1234cdef);
        indexed_increment_source('hd0,4,'h89abcdef);
        $display("PASS MOVB/W/L indexed autoincrement and deferred autoincrement sources");
        // (R2) and a PC-relative IPR number at address 20.
        memory_mtpr('h0caf62da,0,10);
        memory_mtpr('h0bcf62da,0,11);
        memory_mtpr('h09ef62da,0,13);
        // (R4)[R3],(R2)[R3]
        memory_mtpr('h436443da,'h62,11);
        $display("PASS MTPR memory value and PC-relative or indexed IPR number");
        for(i='he0;i<='he7;i=i+1) begin
            inline_bit_branch(i[7:0],0);
            inline_bit_branch(i[7:0],1);
        end
        $display("PASS inline bit branch with byte base in instruction stream");
        for(i=0;i<2;i=i+1) begin
            quad_immediate(0,i);
            quad_immediate(1,i);
            quad_immediate(64'h8000000000000000,i);
            quad_immediate(64'h0123456789abcdef,i);
        end
        $display("PASS MOVQ immediate to register pair and memory");
        insert_deferred('hb3,0,12);
        insert_deferred('hd3,0,13);
        insert_deferred('hf3,0,15);
        insert_deferred('hbf,6,12);
        insert_deferred('hdf,5,13);
        insert_deferred('hff,3,15);
        insert_deferred('h93,0,11);
        $display("PASS deferred INSV writes a crossing field without overwriting the pointer");
        deferred_widen();
        $display("PASS MOVZWL through autoincrement deferred SP");
        indexed_widen('h3c,'h8081); indexed_widen('h9a,'h81);
        indexed_widen('h98,'hffffff81); indexed_widen('h32,'hffff8081);
        $display("PASS indexed MOVZWL MOVZBL CVTBL CVTWL with absolute base");
        $display("PASS BRW both directions, MOVZBL deferred and MOVZWL displacement");
        for(i=0;i<6;i=i+1) indexed_bit(8'h93+(i/2)*32,i[0]);
        $display("PASS indexed BIT byte, word and longword scaling and PC deferred pointer");
        for(i=0;i<16;i=i+1) begin
            register_bit(8'he0+i/2,0,i[0]);
            register_bit(8'he0+i/2,11,i[0]);
            register_bit(8'he0+i/2,31,i[0]);
            memory_bit(8'he0+i/2,7,i[0]);
            memory_bit(8'he0+i/2,31,i[0]);
            memory_bit(8'he0+i/2,32,i[0]);
            memory_bit(8'he0+i/2,-1,i[0]);
        end
        $display("PASS register and memory bit branches, set/clear, signed bit positions, both outcomes and preserved flags");
        for(i=0;i<8;i=i+1) branch_low(8'he8+i[1],i[0],i[2]);
        address_op('h9e,'haf,3);
        indexed_deferred(0);
        indexed_deferred(1);
        for(i=0;i<2;i=i+1) begin
            indexed_stack_store(i[0],'h7e);
            indexed_stack_store(i[0],'h8e);
            indexed_stack_store(i[0],'h9e);
        end
        for(i=0;i<2;i=i+1) begin
            indexed_quad_move(i[0],'haa);
            indexed_quad_move(i[0],'h6a);
            indexed_quad_move(i[0],'h7a);
            indexed_quad_move(i[0],'h8a);
        end
        quad_clear_base(0); quad_clear_base(1);
        negate_deferred('h8e,1);
        negate_deferred('hae,2);
        negate_deferred('hce,4);
        $display("PASS MNEG, ROTL and indexed deferred TSTL/MOVL");
        physical_vector();
        rollback();
        invalidate_single();
        invalidate_all();
        write_page(8,'h80002000,'h80002000);
        write_page(9,'h043fffff,'h003fffff);
        write_page(10,'h7f000000,'h7f000000);
        write_page(11,'h80234567,'h00234567);
        write_page(12,'h00fffffc,'h00fffffc);
        write_page(13,'h003fffff,'h003fffff);
        $display("PASS MTPR page bases and lengths, AST and PME bit removal");
        for(i=0;i<32;i=i+1) round_trip_ipl(i[4:0]);
        $display("PASS MTPR and MFPR IPL at all 32 priority levels");
        for(i=8;i<=13;i=i+1) read_base(i);
        round_trip_cadr(1); round_trip_cadr(0);
        interval_transfer(0,0);
        interval_transfer('h12345678,0);
        interval_transfer('hffff1234,0);
        interval_transfer('h1234ffff,1);
        interval_transfer('hfffeffff,1);
        interval_transfer('hffffffff,1);
        $display("PASS ICCS transfer, carry, overflow, timer reads, BUT service and INCL restart");
        cache_ipr('h28,0);
        cache_ipr('h28,'hffff7fff);
        cache_ipr('h28,'h8000);
        $display("PASS MTPR ACCS samples source bit 15");
        cache_ipr('h19,0);
        cache_ipr('h19,'hffff1234);
        cache_ipr('h19,'h1234ffff);
        $display("PASS MTPR NICR split count, preserve SPICR and set TVP");
        $display("PASS cache disable and enable read back through MFPR CADR");
        read_mapen();
        read_sid();
        store_processor_register('h3e,'h02005eff);
        store_processor_register('h28,0);
        store_processor_register('h24,3);
        store_processor_register('h25,1);
        store_processor_register('h26,12);
        store_processor_register('h27,0);
        store_processor_register('h17,'h41a08);
        cache_ipr('h3f,0);
        cache_ipr('h3f,32'h80000000);
        cache_ipr('h37,0);
        $display("PASS MTPR IORESET 400 iterations, 800 IOINIT cycles");
        cache_ipr('h25,'1);
        cache_ipr('h25,0);
        cache_ipr('h26,4);
        cache_ipr('h26,8);
        cache_ipr('h26,'1);
        $display("PASS CADR disable, invalidate and MCESR selective error clears");
        address_op('h3e,'h62,'h80000008);
        address_op('hde,'ha2,'h80000004);
        $display("PASS BLBS/BLBC both outcomes and MOVA effective addresses without operand reads");
        check_op('hc3,'hfa00,512);
        check_op('hc0,'hfa00,256);
        values[0]=0; values[1]=1; values[2]='h7fffffff;
        values[3]='h80000000; values[4]='hffffffff; values[5]='ha5a55a5a;
        for(i=0;i<2;i=i+1)
            for(j=0;j<6;j=j+1) begin
                for(integer mode=0;mode<10;mode++)
                    subtract_branch(8'hf4+i,values[j],mode);
            end
        $display("PASS SOBGEQ and SOBGTR signed branch, wrap and preserved carry");
        for(i=0;i<4;i=i+1)
            for(j=0;j<6;j=j+1)
                for(k=0;k<6;k=k+1) check_op('hc0+i,values[j],values[k]);
        $display("PASS DD boot arithmetic and 144 ADDL2/3 SUBL2/3 NZVC cases");
        for(i=0;i<3;i=i+1) for(j=0;j<2;j=j+1)
            for(k=0;k<36;k=k+1) compare_op('h91+i*32,j,values[k/6],values[k%6]);
        $display("PASS 216 CMPB/W/L register and PC-relative signed and unsigned comparisons");
        for(i=0;i<3;i=i+1) for(j=0;j<2;j=j+1) begin
            sized(8'h80+i*32+j*2,0,0,32'hffffffff,1);
            for(k=0;k<4;k=k+1) begin
                sized(8'h80+i*32+j*2,1,k,32'hffffffff,1);
                sized(8'h80+i*32+j*2,1,k,0,1);
                sized(8'h80+i*32+j*2,1,k,(32'h80<<((8<<i)-8))-1,1);
                sized(8'h80+i*32+j*2,1,k,32'h80<<((8<<i)-8),1);
            end
        end
        for(i=0;i<2;i=i+1) begin
            for(j=0;j<2;j=j+1) begin
                sized('hd9,i,0,0,0,j);
                sized('hd9,i,0,32'h80000000,0,j);
                sized('hd9,i,0,32'h7fffffff,32'hffffffff,j);
                sized('hd9,i,0,32'hffffffff,32'hffffffff,j);
            end
            sized('hd8,i,0,32'hffffffff,0);
            sized('hd8,i,0,32'h7fffffff,0);
            sized('hd8,i,0,32'hffff0000,32'hffff);
        end
        sized('hd9,1,2,3,5);
        sized('hd8,1,2,32'hffffffff,0);
        $display("PASS unaligned read and write microtraps, split lane masks and single retry");
        $display("PASS ADWC and SBWC with register, aligned and split memory destinations");
        $display("PASS ADD/SUB byte, word and longword register and PC-relative modify with NZVC");
        $finish;
    end
endmodule
