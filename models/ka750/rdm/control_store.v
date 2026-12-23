// Functional 64x(80+8) RDM diagnostic store. WRITE_DCS sends the CF byte first,
// followed by the ten physical data bytes to F800; F801 selects the address.
module rdm_control_store(
    input host_clk, reset, write,
    input [15:0] address,
    input [7:0] write_data,
    input [13:0] cs_address,
    input trace_enable,
    output write_valid,
    output [79:0] physical_word,
    output [7:0] control_file,
    output [5:0] read_pointer,
    output [7:0] host_control_file
);
    reg [87:0] store[0:63];
    reg [5:0] pointer;
    reg [3:0] lane;
    assign read_pointer=pointer;
    // F803 reads the CF byte at the manually selected DCS address. The
    // monitor SET_DCS_CF/CLEAR_DCS_CF routines deselect microcode, write
    // F801 twice, read F803, modify bits and write only the CF via F800.
    assign host_control_file=store[pointer][87:80];
    assign write_valid = address==16'hf800 || address==16'hf801;
    // Trace mode uses this RAM for history rather than driving micro-orders.
    wire selected = cs_address[13:6]==8'h60 && !trace_enable;
    assign physical_word = selected ? store[cs_address[5:0]][79:0] : 80'b0;
    assign control_file = selected ? store[cs_address[5:0]][87:80] : 8'hff;
    always @(posedge host_clk) begin
        if(reset) begin pointer<=0;lane<=0;end
        else if(write) begin
            if(address==16'hf801) begin pointer<=write_data[5:0];lane<=0;end
            if(address==16'hf800) begin
                if(lane==0) store[pointer][87:80]<=write_data;
                else store[pointer][8*(lane-1)+:8]<=write_data;
                if(lane==10) begin lane<=0;pointer<=pointer+1'b1;end
                else lane<=lane+1'b1;
            end
        end
    end
endmodule
