// ECKAA MAIN32 and ECKAC 074: the maintenance latches drive and sample
// the shared CMI data lines independently of a memory transaction.
module rdm_cmi_maintenance(
    input clk, reset, write, b_clk_l, chi_capture,
    input [15:0] address,
    input [7:0] write_data, maintenance_control,
    input [31:0] cmi_data,
    input [1:0] cmi_status_l,
    output [31:0] cmi_drive,
    output cmi_busy_l,
    output reg [2:0] transfer_status,
    output [7:0] read_data,
    output read_valid, write_valid
);
    localparam IDLE=0, START=1, ADDRESS=2, WRITE_DATA=3, WAIT_REPLY=4;
    reg [2:0] state=IDLE;
    reg [31:0] ma, md, mh;
    reg previous_b=1,previous_chi_capture=0,write_cycle,capture_data;
    reg [3:0] timeout_count;
    wire b_edge=b_clk_l && !previous_b;
    wire ma_selected=address[15:2]==14'h3e04;
    wire md_selected=address[15:2]==14'h3e05;
    wire cmi_control_write=write && address==16'hf81c;
    assign read_valid=address[15:2]==14'h3e06;
    assign read_data=mh[8*address[1:0]+:8];
    assign write_valid=ma_selected || md_selected || address==16'hf81c;
    assign cmi_busy_l=state!=ADDRESS;
    assign cmi_drive=(maintenance_control[7] || state==ADDRESS ? ma : 32'hffffffff) &
                     (maintenance_control[6] || state==WRITE_DATA ? md : 32'hffffffff);

    always @(posedge clk) begin
        previous_b<=b_clk_l;
        previous_chi_capture<=chi_capture;
        if(reset) begin
            ma<=0;md<=0;mh<=0;
            state<=IDLE;transfer_status<=0;timeout_count<=0;
            write_cycle<=0;capture_data<=0;
        end else begin
            if(write && ma_selected) ma[8*address[1:0]+:8]<=write_data;
            if(write && md_selected) md[8*address[1:0]+:8]<=write_data;
            if((chi_capture && !previous_chi_capture) ||
               (write && address==16'hf81d && write_data[5] && !maintenance_control[5]))
                mh<=cmi_data;

            // ECKAA CMICTL and ECKAC 075: address, optional write data,
            // then sample the shared CMI reply. WRITE+READ loops the live
            // write data through MH while still issuing a memory write.
            if(cmi_control_write && write_data[0]) begin
                state<=IDLE;transfer_status<=0;
            end else case(state)
                IDLE: if(cmi_control_write && write_data[3] && (|write_data[6:5])) begin
                    state<=START;transfer_status<=0;timeout_count<=0;
                    write_cycle<=write_data[5];capture_data<=write_data[6];
                end
                // Allow a full address phase for the addressed controller's
                // B-clock latch even when the 8085 wrote GO during B low.
                START: if(b_edge) state<=ADDRESS;
                ADDRESS: if(b_edge) state<=write_cycle ? WRITE_DATA : WAIT_REPLY;
                WRITE_DATA: if(b_edge) begin
                    if(capture_data) mh<=cmi_data;
                    if(cmi_status_l!=2'b11) begin
                        transfer_status<={1'b1,~cmi_status_l};
                        state<=IDLE;
                    end else state<=WAIT_REPLY;
                end
                WAIT_REPLY: if(cmi_status_l!=2'b11) begin
                    transfer_status<={1'b1,~cmi_status_l};
                    if(capture_data && !write_cycle) mh<=cmi_data;
                    state<=IDLE;
                end else if(b_edge) begin
                    timeout_count<=timeout_count+1'b1;
                    if(&timeout_count) begin
                        transfer_status<=3'b100;
                        state<=IDLE;
                    end
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
