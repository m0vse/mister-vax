// Functional UBI12 CON (CHCR) parallel register boundary.
// EK-GA750-RM-001 CON tables 2/3 and MP01024 UBI12/UBI15.
// Byte transport replaces the serial shifters, not the CPU console microcode.
// rx_valid/data and tx_ready must remain stable over the CPU D-clock edge.
// The transport consumes RX on rx_toggle and consumes TX on tx_toggle.
module ka750_console(
    input reset, m_clk_l, b_clk_l, d_clk_enable_h, instr_fetch_h,
    input panel_lock_h,tape_select,
    input [5:0] cs_wctrl_h,
    input [31:0] wbus_h,
    output [31:0] wbus_out_h,
    input [7:0] rx_data,
    input rx_valid, tx_ready,
    output reg rx_toggle, tx_toggle,
    output reg [7:0] tx_data,
    output con_halt_l,
    output serial_int_l,
    output [1:0] debug_crar
);
    reg [5:0] wctrl;
    reg [1:0] crar;
    reg rx_ie, tx_ie, halt, halt_pending;
    reg saved_fetch;
    reg tx_pending,rx_pending,tx_seen,rx_seen;
    wire d_clk_l=b_clk_l | ~d_clk_enable_h;
    // UBI12 and UBI15 use the same DC611 array with opposite CHIP SEL.
    wire [5:0] load_address=tape_select ? 6'h13 : 6'h12;
    wire [5:0] read_address=tape_select ? 6'h1b : 6'h1a;
    wire [5:0] read_register=tape_select ? 6'h1f : 6'h1e;
    wire [5:0] write_register=tape_select ? 6'h17 : 6'h16;
    wire read_reg=wctrl==read_register;
    wire write_reg=wctrl==write_register;
    reg [7:0] read_byte;
    // CRAR 0 aliases receive-data (read) / transmit-data (write).
    // CRAR 1 is TX status; 2 RX status; 3 halt / pending controls.
    always @* begin
        case(crar)
            0: read_byte=rx_data;
            1: read_byte={tx_ready,tx_ie,6'b0};
            2: read_byte={rx_valid,rx_ie,6'b0};
            3: read_byte={halt_pending,halt,tx_pending,5'b0};
        endcase
    end
    assign wbus_out_h=read_reg ? {8'hff,read_byte,16'hffff} :
        wctrl==read_address ? {6'h3f,crar,24'hffffff} : 32'hffffffff;
    assign con_halt_l=~halt;
    // DC611, EK-GA750-RM-001 pp.136,139. T INT and R INT capture
    // rising edges of IE AND READY/DONE while running. CSR bit 5
    // acknowledges T INT independently of the transmitter status.
    assign serial_int_l=~(rx_pending | tx_pending);
    wire tx_event=tx_ready && ((write_reg && crar==1) ? wbus_h[22] : tx_ie);
    wire rx_event=rx_valid && ((write_reg && crar==2) ? wbus_h[22] : rx_ie);
    wire tx_load=write_reg && crar==0 && tx_ready;
    wire rx_read=read_reg && crar==0;
    always @(posedge d_clk_l or posedge reset) begin
        if(reset) begin
            tx_pending<=0;rx_pending<=0;tx_seen<=0;rx_seen<=0;
        end else begin
            // A buffer transfer deasserts READY or DONE even if the
            // byte transport is ready again by the next D clock.
            tx_seen<=tx_event && !tx_load;
            rx_seen<=rx_event && !rx_read;
            if(write_reg && crar==3 && wbus_h[21]) tx_pending<=0;
            else if(!halt && tx_event && !tx_seen) tx_pending<=1;
            if(rx_read) rx_pending<=0;
            else if(!halt && rx_event && !rx_seen) rx_pending<=1;
        end
    end
    assign debug_crar=crar;
    always @(posedge m_clk_l or posedge reset) begin
        if(reset) wctrl<=0;
        else wctrl<=cs_wctrl_h;
    end
    always @(posedge d_clk_l or posedge reset) begin
        if(reset) begin
            crar<=0;rx_ie<=0;tx_ie<=0;halt_pending<=0;
            rx_toggle<=0;tx_toggle<=0;tx_data<=0;
        end else begin
            if(wctrl==load_address) crar<=wbus_h[23:22];
            if(read_reg && crar==0 && rx_valid) rx_toggle<=~rx_toggle;
            if(write_reg) begin
                case(crar)
                    0: if(tx_ready) begin tx_data<=wbus_h[23:16];tx_toggle<=~tx_toggle;end
                    1: tx_ie<=wbus_h[22];
                    2: rx_ie<=wbus_h[22];
                    3: halt_pending<=wbus_h[23];
                endcase
            end
            // In program mode an unlocked Ctrl/P requests a halt instead
            // of delivering a normal received character (CON p.138).
            if(!tape_select && rx_valid && rx_data[6:0]==7'h10 && !halt && !panel_lock_h) begin
                halt_pending<=1;rx_toggle<=~rx_toggle;
            end
        end
    end
    // CON HALT changes at M-clock boundaries, including explicit CSR writes.
    always @(posedge m_clk_l or posedge reset) begin
        if(reset) begin halt<=0;saved_fetch<=1;end
        else begin
            saved_fetch<=instr_fetch_h;
            if(write_reg && crar==3) halt<=wbus_h[20] | (halt && !wbus_h[22]);
            else if(saved_fetch && halt_pending) halt<=1;
        end
    end
endmodule
