`timescale 1ns/1ps
module fpga_state_tb;
    reg fast=0;
    always #5 fast=~fast;
    reg event_clk=0,gate=0,data=0,j=0,k=0,preset=0,reset=0;
    wire [11:0] reference_q,sampled_q;
    state_reference reference(.fpga_clk(fast),.event_clk(event_clk),.gate(gate),
        .data(data),.j(j),.k(k),.preset(preset),.reset(reset),
        .positive(reference_q[0]),.negative(reference_q[1]),.enabled(reference_q[2]),
        .jkp(reference_q[3]),.jkn(reference_q[4]),.async_reset(reference_q[5]),
        .async_preset(reference_q[6]),.both(reference_q[7]),.rs(reference_q[8]),
        .transparent(reference_q[9]),.negative_gate(reference_q[10]),.reset_n_actual(reference_q[11]));
    state_sampled sampled(.fpga_clk(fast),.event_clk(event_clk),.gate(gate),
        .data(data),.j(j),.k(k),.preset(preset),.reset(reset),
        .positive(sampled_q[0]),.negative(sampled_q[1]),.enabled(sampled_q[2]),
        .jkp(sampled_q[3]),.jkn(sampled_q[4]),.async_reset(sampled_q[5]),
        .async_preset(sampled_q[6]),.both(sampled_q[7]),.rs(sampled_q[8]),
        .transparent(sampled_q[9]),.negative_gate(sampled_q[10]),.reset_n_actual(sampled_q[11]));
    integer i,c,checks=0;
    task compare;
        begin
            repeat(3) @(negedge fast);
            if(reference_q !== sampled_q)
                $fatal(1,"Sampled state mismatch step=%0d original=%b sampled=%b",checks,reference_q,sampled_q);
            checks=checks+1;
        end
    endtask
    initial begin
        // Inputs change away from sampling edges and span whole fast clocks.
        // This deliberately tests the stated sampled-state contract.
        compare;
        for(i=0;i<256;i=i+1) begin
            data=i[0];gate=i[1];j=i[2];k=i[3];preset=i[4];reset=i[5];compare;
            event_clk=1;compare;
            data=~data;compare; // A held FF must not follow its input.
            event_clk=0;compare;
        end
        if(checks!=1025) $fatal(1,"Missing state checks");
        $display("PASS: 1025 original-versus-sampled D/JK/RS/latch states, both edges, reset/preset priorities and hold");
        $finish;
    end
endmodule
