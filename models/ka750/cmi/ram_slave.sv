// Functional MS750 CMI slave: EK-MS750-TD-001 sections2.1/2.4/2.5,
// Figs3-14/3-20 and MP01404 CMC address/data/status interface.
// FPGA fast-clock sampling preserves the address-before-data B-clock boundary.
// This is the bus/register boundary, not the CMC's DRAM/ECC ROM sequencer.
module ka750_cmi_ram #(parameter PCS_REGISTERS=0,UBI_REGISTERS=0,MEMORY_CONTROL=0,MBA_REGISTERS=0)(
    input clk,reset,b_clk_l,
    input [23:0] ram_bytes,
    input [31:0] cmi_data_h,
    input master_dbbz_l,
    output reg [31:0] data_out_h=32'hffffffff,
    output reg dbbz_out_l=1,
    output reg [1:0] status_out_l=2'b11,
    output reg request=0,write_enable=0,
    output reg [21:0] word_address=0,
    output reg [31:0] write_data=0,
    output reg [3:0] byte_enable=0,
    input ready,
    input [31:0] read_data,
    input [1:0] response_status,
    output reg [31:0] transactions=0
);
    localparam IDLE=0,WRITE_DATA=1,WAIT_DATA=2,REPLY=3,IGNORE=4;
    reg [2:0] state=IDLE;
    reg previous_b=1;
    reg [31:0] previous_data;
    reg previous_busy=1;
    reg result_pending=0;
    reg [31:0] result_data;
    reg [1:0] result_status;
    wire edge_b=b_clk_l && !previous_b;
    wire [23:0] physical_address={previous_data[23:2],2'b00};
    wire supported=!previous_data[27] || !previous_data[26];
    // UI750 TD Figure 2-8 and Appendix A: standard UBI MAP/CSR block
    // and the M9313 exerciser registers are separate CMI targets.
    wire ubi_address=(physical_address>=24'hf30800 && physical_address<=24'hf30ffc) ||
                     (physical_address>=24'hf30004 && physical_address<=24'hf3000c) ||
                     physical_address==24'hfff460 || physical_address==24'hfff464;
    wire control_address=(physical_address>=24'hf20000 && physical_address<=24'hf20008) ||
                         (physical_address>=24'hf20400 && physical_address<24'hf20800);
    // MBA0 occupies CMI nexus 4. Keep the other adapter slots absent.
    wire mba_address=physical_address[23:12]==12'hf28;
    wire pcs_address=physical_address>=24'hf00000 && physical_address<=24'hf0c000;
    // ECKAB1 lines 268-288 use WRITE.PHY and READ.PHY on F08000.
    wire pcs_selected=previous_data[27] ? pcs_address : physical_address[23:14]==10'h3c2;
    wire selected=PCS_REGISTERS ? pcs_selected : MBA_REGISTERS ? mba_address : MEMORY_CONTROL ? control_address : UBI_REGISTERS ? ubi_address : physical_address<ram_bytes;
    always @(posedge clk) begin
        previous_b<=b_clk_l;
        previous_data<=cmi_data_h;
        previous_busy<=master_dbbz_l;
        if(reset) begin
            state<=IDLE;request<=0;result_pending<=0;
            data_out_h<=32'hffffffff;status_out_l<=2'b11;dbbz_out_l<=1;
            transactions<=0;
        end else begin
            if(request && ready) begin
                request<=0;result_pending<=1;result_data<=read_data;
                result_status<=response_status;
            end
            if(edge_b) case(state)
                IDLE: if(!previous_busy) begin
                    if(supported && selected) begin
                        transactions<=transactions+1'b1;
                        word_address<=previous_data[23:2];byte_enable<=previous_data[31:28];
                        write_enable<=previous_data[27];dbbz_out_l<=0;
                        result_pending<=0;
                        if(previous_data[27]) state<=WRITE_DATA;
                        else begin request<=1;state<=WAIT_DATA;end
                    end else state<=IGNORE;
                end
                WRITE_DATA: begin write_data<=previous_data;request<=1;state<=WAIT_DATA;end
                WAIT_DATA: if(result_pending) begin
                    data_out_h<=write_enable ? 32'hffffffff : result_data;
                    status_out_l<=~result_status;dbbz_out_l<=1;
                    result_pending<=0;state<=REPLY;
                end
                REPLY: begin
                    data_out_h<=32'hffffffff;status_out_l<=2'b11;state<=IDLE;
                end
                IGNORE: state<=IDLE;
                default: begin state<=IDLE;request<=0;dbbz_out_l<=1;end
            endcase
        end
    end
endmodule
