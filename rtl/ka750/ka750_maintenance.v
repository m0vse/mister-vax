// KC750 manual WBUS path. ECKAA equates, scans 39-41.
// F81D selects the WD driver and strobes the shared WH register.
// Capture the resolved processor bus, even when WD is not driving it.
module ka750_maintenance(
    input wire clk, reset, write,
    input wire [15:0] address,
    input wire [7:0] data,
    input wire [31:0] wbus,
    input wire [13:0] micro_address,
    output wire [13:0] cs_bus,
    output reg [13:0] trap_address,
    output reg [31:0] wd,
    output wire drive,
    output wire [7:0] clock_address, control_byte, status,
    output wire [7:0] read_byte
);
    reg [7:0] maintenance;
    reg [31:0] wh;
    wire [4:0] shift = {address[1:0],3'b0};
    // ECKAA equates pp. 13-15. F800 writes the active-low control
    // byte first, followed by ten bytes of diagnostic microinstruction.
    reg [7:0] controls[0:63];
    reg [5:0] pointer;
    reg [3:0] byte_index;
    reg [1:0] mode;
    reg phase, inhibit, dc_low;
    reg [13:0] match;
    reg [39:0] vbus;
    reg vclock;
    wire enabled=maintenance[2];
    wire running=mode!=2'b11;
    wire m_clock=enabled && running && phase;
    // KA750 TD 2.3, Fig. 2-30. MICRO ADDR INH releases both
    // address drivers so the RDM can drive the match register.
    wire disable_hi_next=inhibit || dc_low;
    assign cs_bus=inhibit ? match : micro_address;
    // ECKAB frames L5 and N5. Only the MSQ and initialisation
    // probes are wired so far. Serial input to VBUS is active low.
    wire [39:0] probes={!dc_low,10'b0,disable_hi_next,28'b0};
    always @(posedge clk) begin
        if(reset) begin
            inhibit<=0;
            dc_low<=0;
            match<=0;
            vbus<=0;
            vclock<=0;
            trap_address<=0;
        end else begin
            if(m_clock) trap_address<=cs_bus;
            if(write) case(address)
                16'hf802: inhibit<=data[7];
                16'hf804: match[7:0]<=data;
                16'hf805: begin
                    match[13:8]<=data[5:0];
                    vclock<=data[7];
                    if(data[7] && !vclock) vbus<={!data[6],vbus[39:1]};
                end
                16'hf81e: begin
                    dc_low<=data[6];
                    if(data[4]) vbus<=probes;
                end
                default: ;
            endcase
        end
    end
    assign clock_address={mode,pointer};
    assign control_byte=controls[pointer];
    assign status={!running && !dc_low,5'b0,maintenance[0],vbus[0]};
    assign drive = maintenance[4] || (enabled && running && !control_byte[5]);

    // KA750 Technical Description 2.1.2.3. Two B clocks per unstalled
    // M clock. Clock enables keep both phases in the board clock domain.
    always @(posedge clk) begin
        if(reset) begin
            pointer<=0;
            byte_index<=0;
            mode<=2'b11;
            phase<=0;
        end else if(dc_low) begin
            phase<=0;
            mode<=2'b11;
        end else if(write && address==16'hf801) begin
            pointer<=data[5:0];
            byte_index<=0;
        end else if(write && address==16'hf800) begin
            if(byte_index==0) controls[pointer]<=data;
            if(byte_index==10) begin
                byte_index<=0;
                pointer<=pointer+1'b1;
            end else byte_index<=byte_index+1'b1;
        end else if(write && address==16'hf802) begin
            mode<=data[6:5];
        end else if(enabled && running) begin
            phase<=!phase;
            if(mode==2'b10) mode<=2'b11;
            if(phase) begin
                pointer<=control_byte[1] ? pointer+1'b1 : 6'b0;
                if(mode==2'b01 || !control_byte[2]) mode<=2'b11;
            end
        end
    end
    assign read_byte = wh[shift +: 8];
    always @(posedge clk) begin
        if(reset) begin
            maintenance <= 0;
            wd <= 0;
            wh <= 0;
        end else if(m_clock && !maintenance[1] && !control_byte[4]) begin
            wh<=wbus;
        end else if(write) begin
            if(address[15:2]==14'h3e0b) wd[shift +: 8] <= data;
            if(address==16'hf81d) begin
                maintenance <= data;
                if(data[3] && !maintenance[3]) wh <= wbus;
            end
        end
    end
endmodule
