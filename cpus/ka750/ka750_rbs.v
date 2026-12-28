// DC616 register backup stack, EK-KA750-TD-002 §2.6.4.5 and
// EK-GA750-RM-001 SPA §§2.4.2, 2.5. MSRC encodings from DEFIN.MIC.
// The name is historical. Resetting the pointer permits FIFO replay.
module ka750_rbs(
    input wire clk, reset, commit, fetch, clear_pointer,
    input wire [4:0] ms,
    input wire [3:0] rnum,
    input wire [1:0] size,
    output wire [3:0] value, restored_register,
    output wire [1:0] status
);
    reg [6:0] entries [0:5];
    reg [2:0] pointer;
    wire push = ms==5'h14 || ms==5'h15;
    wire pop = ms==5'h1c;
    // DC616 p.306 specifies six words and a three-bit counter.
    // Pair reuse for 6/7 is inferred from ECKAB 1F -> 20. Keep the
    // full count visible on WB_RBSP, alias only the word select.
    wire [2:0] slot = &pointer[2:1] ? {2'b00,pointer[0]} : pointer;
    wire [6:0] entry = entries[slot];
    always @(posedge clk) begin
        if(reset || (commit && (fetch || clear_pointer))) pointer <= 0;
        else if(commit && (push || pop)) begin
            if(push) entries[slot] <= {ms[0],size,rnum};
            pointer <= pointer+1'b1;
        end
    end
    assign restored_register = entry[3:0];
    assign value = pop ? 4'd1 << entry[5:4] : {1'b0,pointer};
    assign status = pop ? {entry[6],1'b0} : {1'b0,pointer==0};
endmodule
