// EK-KA750-TD-002 2.7.5.2, Figs. 2-113/114. The TOY is in the
// battery domain. CPU reset and IOINIT do not erase the initial time.
module ka750_toy(
    input wire clk, usec, commit, seed,
    input wire [31:0] base,
    input wire [5:0] wctrl,
    input wire [31:0] wbus,
    output wire drive,
    output wire [31:0] data
);
    // Unset at FPGA configuration. The inverted RAM output reads all
    // ones until software writes a base time (MPRCHM.MIC p.882).
    reg [63:0] scratch = 0;
    reg [31:0] elapsed = 0;
    reg [13:0] phase = 0;
    reg [6:0] control = 7'h10;
    reg [3:0] address = 0;
    wire latch = commit && wctrl==6'h0d;
    wire [6:0] next_control = wbus[22:16];
    wire [5:0] index = {address,2'b0};
    // MP01024 L0004 UBI 1 E39 Q2/Q3: WBUS 16 drives SEL 1,
    // WBUS 17 drives SEL 0. UBI 2 E28/E51/E42/E41 select MSB first.
    wire [4:0] shift = {~control[0],~control[1],3'b0};
    assign drive = wctrl==6'h09;
    assign data = {4'b0,control[5] ? ~scratch[index+:4] : 4'b0,
                   elapsed[shift+:8],16'b0};
    // MPRCHM.MIC 0DDB and 0E5A..0E70 write the low nibble of
    // each halfword first, starting at addresses 7 and 3 respectively.
    // Never change the base mid-read or after the guest touches the TOY.
    reg owned=0;
    wire initialize = seed && !owned && !latch;
    always @(posedge clk) begin
        if(latch || initialize) owned <= 1;
        if(initialize)
            scratch[31:0] <= {base[19:16],base[23:20],base[27:24],base[31:28],
                              base[3:0],base[7:4],base[11:8],base[15:12]};
        if(latch) begin
            control <= next_control;
            // With outputs disabled the shared pins carry the address.
            // Hold it while the data nibble replaces the address.
            if(!next_control[5]) address <= next_control[3:0];
            else if(!next_control[4]) scratch[index+:4] <= next_control[3:0];
        end
        if(initialize) phase <= 0;
        else if(usec) phase <= phase==9999 ? 0 : phase+1'b1;
        if(initialize || (latch ? next_control[6] : control[6])) elapsed <= 0;
        else if(usec && phase==9999) elapsed <= elapsed+1'b1;
    end
endmodule
