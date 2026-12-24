// Functional 64x(80+8) RDM diagnostic store. WRITE_DCS sends the CF byte first,
// followed by the ten physical data bytes to F800; F801 selects the address.
module rdm_control_store(
    input host_clk, reset, write,
    input [15:0] address,
    input [7:0] write_data,
    input [13:0] cs_address,
    input m_clk_l, sequential_execution,
    input trace_enable, strobe_inhibit,
    input [13:0] trace_write_address,
    output write_valid,
    output [79:0] physical_word,
    output [7:0] control_file,
    output [5:0] read_pointer,
    output reg [7:0] host_control_file
);
    reg [87:0] store[0:63];
    reg [5:0] pointer;
    reg [3:0] lane;
    reg previous_m;
    assign read_pointer=pointer;
    // F803 reads the CF latch. ECKAF 005 clears it with DCSCR bit 1
    // after selecting an address. A later F801 write reloads it from RAM.
    assign write_valid = address==16'hf800 || address==16'hf801;
    // Trace mode uses this RAM for history rather than driving micro-orders.
    // ECKAB 065 explicitly branches within the 1800–1FFF CCS hole
    // while the RDM continues its independent 64-word sequence.
    wire selected = cs_address[13:11]==3'b011 && !trace_enable;
    // KA750 TD section 2.3: the RDM sequences DCS independently of the
    // CPU address generator. The CPU address still selects the DCS region.
    wire [5:0] execution_address=sequential_execution ? pointer : cs_address[5:0];
    assign physical_word = selected ? store[execution_address][79:0] : 80'b0;
    assign control_file = selected ? store[execution_address][87:80] : 8'hff;
    always @(posedge host_clk) begin
        if(reset || (write && address==16'hf802 && write_data[1]))
            host_control_file<=8'hff;
        else if(!strobe_inhibit) begin
            if(write && address==16'hf801)
                host_control_file<=store[write_data[5:0]][87:80];
            else if(sequential_execution && selected && m_clk_l && !previous_m)
                host_control_file<=control_file;
        end
    end
    always @(posedge host_clk) begin
        previous_m<=m_clk_l;
        if(reset) begin pointer<=0;lane<=0;previous_m<=m_clk_l;end
        else if(write && write_valid) begin
            if(address==16'hf801) begin pointer<=write_data[5:0];lane<=0;end
            if(address==16'hf800) begin
                if(lane==0) store[pointer][87:80]<=write_data;
                else store[pointer][8*(lane-1)+:8]<=write_data;
                if(lane==10) begin lane<=0;pointer<=pointer+1'b1;end
                else lane<=lane+1'b1;
            end
        end else if(sequential_execution && m_clk_l && !previous_m) begin
            if(trace_enable) begin
                // ECKAF 022 writes the preceding CSTRP to CF and BADD1.
                store[pointer][87:80]<=trace_write_address[7:0];
                store[pointer][7:0]<={2'b0,trace_write_address[13:8]};
                pointer<=pointer+1'b1;
            end else if(selected)
                pointer<=!control_file[1] ? 6'b0 : pointer+1'b1;
        end
    end
endmodule
