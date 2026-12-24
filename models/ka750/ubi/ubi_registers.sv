// L0004 UBI, EK-UI750-TD-001 Figures 2-4/2-5/2-8/2-9 and Appendix A.
// CMI-facing MAP, BDP CSR and M9313 UET register state. The NPR/BR
// outputs are device requests; the UBI arbitration/DMA path consumes them.
module ka750_ubi_registers #(parameter DMA_ENABLED=0)(
    input clk,reset,io_init,
    input request,write_enable,
    input [21:0] word_address,
    input [31:0] write_data,
    input [3:0] byte_enable,
    output reg ready=0,
    output [31:0] read_data,
    output reg [1:0] response_status=0,
    output [3:0] br_request_h,
    output npr_request_h,
    output [17:0] unibus_address,
    output [15:0] unibus_data,
    output [1:0] unibus_command,
    output dma_request,dma_write,
    output [21:0] dma_word_address,
    output [31:0] dma_write_data,
    output [3:0] dma_byte_enable,
    input dma_ready,
    input [31:0] dma_read_data,
    input [1:0] dma_response_status
);
    wire [23:0] physical_address={word_address,2'b00};
    wire map_selected=physical_address>=24'hf30800 && physical_address<=24'hf30ffc;
    wire [8:0] map_index=word_address[8:0];
    wire csr_selected=physical_address>=24'hf30004 && physical_address<=24'hf3000c;
    wire [1:0] csr_index=word_address[1:0];
    wire uet_ar_dr=physical_address==24'hfff460;
    wire uet_cr_prom=physical_address==24'hfff464;
    (* ramstyle="M10K" *) reg [18:0] address_map [0:511];
    integer entry;
    initial for(entry=0;entry<512;entry=entry+1) address_map[entry]=0;

    reg seen_request=0;
    reg map_read_selected=0,map_write_pending=0;
    reg [18:0] map_read_data=0,map_write_data=0,map_write_mask=0;
    reg [8:0] map_write_index=0;
    reg [31:0] register_read_data=0;
    wire map_access=request && !seen_request && map_selected && !reset && !io_init;
    wire dma_map_request,dma_done,dma_timeout;
    wire [8:0] dma_map_index;
    wire [15:0] dma_received_data;
    reg dma_map_pending=0;
    wire dma_map_access=dma_map_request && !request && !map_write_pending &&
                        !dma_map_pending && !ready && !reset && !io_init;
    assign read_data=map_read_selected ? {map_read_data[18],5'b0,map_read_data[17],
        2'b0,map_read_data[16:15],6'b0,map_read_data[14:0]} : register_read_data;

    // M10K single-word storage. All four byte lanes share a synchronous
    // read port; a partial write merges the old bits on the next host cycle.
    // Writing array slices in the bus handler prevents Quartus RAM inference.
    always @(posedge clk) begin
        if(map_access || dma_map_access)
            map_read_data<=address_map[map_access ? map_index : dma_map_index];
        if(map_write_pending && !reset && !io_init)
            address_map[map_write_index]<= (map_read_data & ~map_write_mask) |
                                          (map_write_data & map_write_mask);
        if(reset || io_init) dma_map_pending<=0;
        else dma_map_pending<=dma_map_access;
    end
    reg [2:0] bdp_nxm=0,bdp_uce=0;
    reg [15:0] uet_address=0,uet_data=0;
    reg [11:0] uet_control=0;
    assign br_request_h=uet_control[11:8];
    assign npr_request_h=uet_control[0];
    assign unibus_address={uet_control[4:3],uet_address};
    assign unibus_data=uet_data;
    assign unibus_command=uet_control[2:1];
    wire uet_control_write=request && !seen_request && uet_cr_prom && write_enable && |byte_enable[1:0];
    wire uet_init=uet_control_write && byte_enable[1] && write_data[15];
    generate if(DMA_ENABLED) begin: direct_data_path
        ka750_ubi_dma dma(.clk(clk),.reset(reset || io_init || uet_init),
            .start(npr_request_h && !uet_control_write),.ub_address(unibus_address),
            .ub_data(unibus_data),.ub_command(unibus_command),
            .map_request(dma_map_request),.map_index(dma_map_index),
            .map_ready(dma_map_pending),.map_data(map_read_data),
            .ram_request(dma_request),.ram_write(dma_write),.ram_word_address(dma_word_address),
            .ram_write_data(dma_write_data),.ram_byte_enable(dma_byte_enable),
            .ram_ready(dma_ready),.ram_read_data(dma_read_data),.ram_response_status(dma_response_status),
            .done(dma_done),.timeout(dma_timeout),.received_data(dma_received_data));
    end else begin: no_dma
        assign dma_map_request=0;assign dma_map_index=0;
        assign dma_request=0;assign dma_write=0;assign dma_word_address=0;
        assign dma_write_data=0;assign dma_byte_enable=0;
        assign dma_done=0;assign dma_timeout=0;assign dma_received_data=0;
    end endgenerate

    always @(posedge clk) begin
        ready<=0;
        if(reset || io_init) begin
            seen_request<=0;
            map_read_selected<=0;map_write_pending<=0;
            bdp_nxm<=0;bdp_uce<=0;
            uet_address<=0;uet_data<=0;uet_control<=0;
        end else begin
            if(dma_done) begin
                uet_control[6]<=dma_timeout;
                if(!dma_timeout && !dma_write) begin
                    uet_data<=dma_received_data;
                    uet_control[7]<=0; // parity generation/checking pending
                end
            end
            if(map_write_pending) begin
                map_write_pending<=0;ready<=1;
            end
            if(!request) seen_request<=0;
            else if(!seen_request) begin
                seen_request<=1;ready<=1;response_status<=2'b11;
                register_read_data<=0;map_read_selected<=0;
                if(map_selected) begin
                    if(write_enable) begin
                        ready<=0;map_write_pending<=1;map_write_index<=map_index;
                        map_write_data<={write_data[31],write_data[25],write_data[22:21],write_data[14:0]};
                        map_write_mask<={{2{byte_enable[3]}},{2{byte_enable[2]}},
                                         {7{byte_enable[1]}},{8{byte_enable[0]}}};
                    end else map_read_selected<=1;
                end else if(csr_selected) begin
                    if(write_enable && byte_enable[3]) begin
                        if(write_data[30]) bdp_nxm[csr_index-1'b1]<=0;
                        if(write_data[29]) bdp_uce[csr_index-1'b1]<=0;
                    end else if(!write_enable) begin
                        register_read_data[31]<=bdp_nxm[csr_index-1'b1] | bdp_uce[csr_index-1'b1];
                        register_read_data[30]<=bdp_nxm[csr_index-1'b1];
                        register_read_data[29]<=bdp_uce[csr_index-1'b1];
                    end
                    // Empty BDPs complete PUR immediately. Outstanding buffer
                    // transfers will assert PUR until the DMA controller drains them.
                end else if(uet_ar_dr) begin
                    if(write_enable) begin
                        if(byte_enable[1:0]==2'b11) uet_address<=write_data[15:0];
                        else if(|byte_enable[1:0]) response_status<=0;
                        if(byte_enable[2]) uet_data[7:0]<=write_data[23:16];
                        if(byte_enable[3]) uet_data[15:8]<=write_data[31:24];
                    end else register_read_data<={uet_data,uet_address};
                end else if(uet_cr_prom) begin
                    if(|byte_enable[3:2]) response_status<=0; // no optional PROM fitted
                    if(write_enable) begin
                        if(byte_enable[1] && write_data[15]) begin
                            uet_address<=0;uet_data<=0;
                            uet_control<={7'b0,uet_control[4:3],3'b0};
                        end else begin
                            if(byte_enable[1]) uet_control[11:8]<=write_data[11:8];
                            if(byte_enable[0]) uet_control[5:0]<=write_data[5:0];
                        end
                    end else register_read_data[15:0]<={4'b0,uet_control};
                end else response_status<=0;
            end
        end
    end
endmodule
