`timescale 1ns/1ps
module add_incrementer_reference_tb;
    reg clk=1;
    reg [31:0] wbus=0;
    reg [1:0] select=3,bsrc=0;
    reg [2:0] asrc=4;
    reg pc_enable=1,va_enable=1,save_enable=1;
    wire [31:0] ma;
    memaddr dut(.b_clk_l(clk),.wbus_h(wbus),.ma_h(ma),.ma_select_h(select),
        .bsrc_sel_h(bsrc),.asrc_sel_h(asrc),.ena_pc_l(pc_enable),
        .ena_pc_backup_l(1'b1),.ena_va_l(va_enable),.ena_va_save_l(save_enable),
        .latch_ma_l(1'b1),.force_ma_09_h(1'b0),.comp_mode_h(1'b0));
    reg [31:0] pc_address[0:30];
    reg [2047:0] addresses_file;
    reg [31:0] expected,left,right;
    integer value,bitnum,count=0;
    task cycle;begin #3;clk=0;#3;clk=1;#3;end endtask
    task check_increment;
        input [31:0] pc;
        begin
            select=3;asrc=4;bsrc=0;wbus=pc;save_enable=0;pc_enable=0;cycle;
            save_enable=1;pc_enable=1;select=0;cycle;
            expected=pc+32'd4;
            if(ma!==expected)$fatal(1,"ADD PC+4 PC=%h got=%h expected=%h",pc,ma,expected);
            count=count+1;
        end
    endtask
    task check_sum;
        input [31:0] a,b;
        begin
            select=3;asrc=4;bsrc=0;wbus=b;va_enable=0;cycle;
            wbus=a;bsrc=3;select=3;cycle;
            va_enable=1;cycle;
            expected=a+b;
            if(ma!==expected)$fatal(1,"ADD carry chain A=%h B=%h got=%h expected=%h",a,b,ma,expected);
            count=count+1;
        end
    endtask
    initial begin
        #1;asrc=0;#1;asrc=4;#1;
        // DC609 pp.19/21. Exercise low-byte wrap and each higher-byte carry.
        for(value=0;value<256;value=value+1)check_increment(32'h89abcd00+value);
        check_increment(32'h0000fffc);check_increment(32'h00fffffc);
        check_increment(32'hfffffffc);check_increment(32'hffffffff);
        for(bitnum=0;bitnum<32;bitnum=bitnum+1)begin
            left=(32'b1<<bitnum)-1;
            check_sum(left,1);check_sum(left,2);check_sum(~left,left);
            check_sum(left,left);check_increment(~(32'b1<<bitnum));
        end
        // Exact 31 PC addresses are read from the hash-verified original
        // diagnostic by the Python test; no cache result is substituted.
        if($value$plusargs("addresses=%s",addresses_file))begin
            $readmemh(addresses_file,pc_address);
            for(value=0;value<31;value=value+1)check_increment(pc_address[value]);
        end
        // A stuck-low PC+4 output must corrupt the direct chip transfer
        // even when the revised native prefetch timing avoids that path.
        select=3;asrc=4;bsrc=0;wbus=0;save_enable=0;pc_enable=0;cycle;
        save_enable=1;pc_enable=1;select=0;cycle;
        if(ma!==32'd4)$fatal(1,"ADD pre-fault increment mismatch");
        force dut.ADD0.inc_q_h[2]=1'b0;cycle;
        if(ma!==0)$fatal(1,"ADD incrementer stuck-low fault did not propagate");
        release dut.ADD0.inc_q_h[2];cycle;
        if(ma!==32'd4)$fatal(1,"ADD incrementer did not recover after fault removal");
        $display("PASS: ADD 32-bit arithmetic and original PC+4 path %0d cases",count);$finish;
    end
endmodule
