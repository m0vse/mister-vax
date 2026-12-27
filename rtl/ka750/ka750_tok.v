// EK-GA750-RM-001 pp.343–346 (TOK), EK-KA750-TD-002 fig.2-111.
// The high halves belong to R[SPNICR.SPICR] in the DPM scratchpad.
// usec is a synchronous pulse from the CCS timebase. A committed
// WCTRL write corresponds to a D-clock load. T and SC take effect
// on the following clock, independently of microinstruction stalls.
module ka750_tok(
    input wire clk, reset, usec, commit, b_edge,
    input wire [5:0] wctrl,
    input wire [31:0] wbus,
    output wire [31:0] data,
    output wire drive,
    output reg service, interrupt_req
);
    reg [15:0] inir, iicr;
    reg error, tvp, ir, ie, step, transfer, sr, tr, vp, run;
    // DC timer T is clocked by D and cleared on B after INC CLK
    // (GA750 scan 349). Keep the status pin separate from the
    // one-shot load, so a stopped B clock cannot reload IICR.
    reg transfer_status;
    wire write_status = commit && wctrl==6'h0b;
    wire increment = step || (run && usec);
    wire carry = !transfer && increment && (&iicr);
    wire overflow = carry && vp;
    wire [15:0] status = {error,6'b0,tvp,ir,ie,step,transfer_status,sr,tr,vp,run};
    assign drive = wctrl==6'h0e || wctrl==6'h0f;
    assign data = wctrl==6'h0e ? {16'b0,inir} : {status,iicr};

    always @(posedge clk) begin
        if(reset) begin
            // The two data latches are initialized for simulation. DEC
            // specifies PROC INIT for the control bits and IRQ output.
            inir <= 0;
            iicr <= 0;
            {error,tvp,ir,ie,step,transfer,sr,tr,vp,run} <= 0;
            transfer_status <= 0;
            service <= 0;
            interrupt_req <= 0;
        end else begin
            if(commit && wctrl==6'h0a) inir <= wbus[15:0];
            if(transfer || overflow) iicr <= inir;
            else if(increment) iicr <= iicr + 1'b1;

            step <= write_status && wbus[21];
            if(write_status) transfer_status <= wbus[20];
            else if(b_edge) transfer_status <= 0;
            transfer <= write_status && wbus[20];
            if(write_status) begin
                tvp <= wbus[24];
                ie <= wbus[22];
                run <= wbus[16];
                if(wbus[31]) error <= 0;
                if(wbus[23]) ir <= 0;
                if(wbus[19]) sr <= 0;
                if(wbus[18]) tr <= 0;
                if(wbus[17]) vp <= 1;
                if(wbus[20]) begin
                    vp <= wbus[24];
                    tr <= 1;
                end
            end
            // A concurrent new event takes priority over acknowledgement.
            if(carry && (sr || (vp && ir))) error <= 1;
            if(carry && !vp) sr <= 1;
            if(overflow) begin
                ir <= 1;
                if(!tvp) begin
                    tr <= 1;
                    vp <= 0;
                end
            end
            service <= sr || tr;
            interrupt_req <= ir && ie;
        end
    end
endmodule
