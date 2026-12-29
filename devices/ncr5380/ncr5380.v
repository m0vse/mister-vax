// NCR 5380 register file and KA42 DMA counters. Internal SCSI bus
// signals are positive logic (1 means asserted).
module ncr5380 (
    input wire clk, reset, select, write,
    input wire [4:0] index,
    input wire [1:0] size,
    input wire [16:0] wdata,
    output reg [16:0] rdata,
    output reg irq,
    input wire busy, req,
    input wire [2:0] phase,
    input wire [7:0] target_data,
    output wire [1:0] selected,
    output wire attention, ack, bus_reset,
    output wire [7:0] initiator_data,
    output wire dma_valid,
    output wire [16:0] dma_offset,
    input wire dma_ready,
    output wire dma_receive,
    input wire [7:0] dma_data
);
    reg [7:0] icr, mode, data_out, select_enable;
    reg [3:0] tcr;
    reg [16:0] dma_address, dma_count;
    reg direction, low_next, parity_error, busy_error;
    wire bus_busy = busy || icr[3];
    wire drive = icr[0] || icr[6];
    wire [7:0] bus_data = drive ? data_out : busy ? target_data : 0;
    wire parity_bit = (drive || busy) && ~^bus_data;
    reg active, dma_end;
    assign dma_receive = direction;
    assign bus_reset = reset || icr[7];
    // Select exactly one of IDs 0 and 1 plus one initiator ID.
    wire [5:0] initiator = data_out[7:2];
    // SEL and the IDs can be driven during arbitration. Wait for the
    // initiator to release BSY so the target samples the final ATN value.
    // Target BSY must not cancel selection until SEL drops.
    wire selecting = !icr[3] && icr[2] && icr[0] && ^data_out[1:0] && |initiator &&
                     !(|(initiator & (initiator - 1'b1)));
    assign selected = selecting ? data_out[1:0] : 2'b00;
    assign attention = icr[1];
    assign initiator_data = active && !direction ? dma_data : data_out;
    assign dma_valid = !(select && write) && active && mode[1] && req && phase[0]==direction && tcr[2:0]==phase;
    assign dma_offset = dma_address;
    assign ack = (select && write && index==1 && wdata[4] && !icr[4]) ||
                 (dma_valid && dma_ready);
    wire [7:0] current_bus = icr[7] ? 8'h80 :
        {1'b0,bus_busy,mode[6] ? tcr : {req && !icr[4],phase},icr[2],parity_bit};
    wire [7:0] bus_status = {dma_end,dma_valid,parity_error,irq,!icr[7] && tcr[2:0]==phase,
                             busy_error,icr[1],icr[4]};
    always @* begin
        rdata=0;
        case (index)
            0: rdata[7:0]=bus_data;
            1: rdata[7:0]=icr;
            2: rdata[7:0]=mode;
            3: rdata[3:0]=tcr;
            4: rdata[7:0]=current_bus;
            5: rdata[7:0]=bus_status;
            6: rdata[7:0]=target_data;
            8: rdata=dma_address;
            16: rdata=dma_count;
            17: rdata[0]=direction;
            default: ;
        endcase
        if (size==0) rdata[16:8]=0;
        if (size==1) rdata[16]=0;
    end
    always @(posedge clk) begin
        if (reset) begin
            icr<=0;
            mode<=0;
            tcr<=0;
            data_out<=0;
            select_enable<=0;
            dma_address<=0;
            dma_count<=0;
            direction<=0;
            low_next<=0;
            active<=0;
            dma_end<=0;
            parity_error<=0;
            busy_error<=0;
            irq<=0;
        end else if (dma_valid && dma_ready) begin
            dma_count<=dma_count+1'b1;
            dma_address<=dma_address+1'b1;
            if (&dma_count) begin
                dma_end<=1;
                active<=0;
                irq<=1;
            end
        end else if (select && write) begin
            case (index)
                0: data_out<=wdata[7:0];
                1: begin
                    icr<={wdata[7],icr[6:5],wdata[4:0]};
                    if (wdata[7] && !icr[7]) begin
                        icr<=8'h80;
                        tcr<=0;
                        mode<=0;
                        select_enable<=0;
                        active<=0;
                        dma_end<=0;
                        irq<=1;
                    end else if (wdata[2] && wdata[0] && |(data_out & select_enable))
                        irq<=1;
                end
                2: begin
                    // Initiator DMA requires BSY, including locally driven BSY.
                    mode<={wdata[7:2],wdata[1] && (bus_busy || wdata[6]),wdata[0]};
                    if (!wdata[1] || !(bus_busy || wdata[6])) begin active<=0; dma_end<=0; end
                    icr[6]<=wdata[0] && !bus_busy;
                    icr[5]<=wdata[0] && bus_busy;
                    if (wdata[2] && !bus_busy) begin
                        busy_error<=1;
                        irq<=1;
                    end
                end
                3: tcr<=wdata[3:0];
                4: select_enable<=wdata[7:0];
                5: active<=mode[1] && !direction;
                7: active<=mode[1] && direction;
                8: begin
                    if (size!=0) dma_address<=wdata;
                    else if (low_next) dma_address[7:0]<=wdata[7:0];
                    else dma_address<={3'b0,wdata[5:0],8'b0};
                    low_next<=size==0 && !low_next;
                end
                16: dma_count<=wdata;
                17: direction<=wdata[0];
                default: ;
            endcase
        end else if (active && req && tcr[2:0]!=phase) begin
            // During DATA OUT the DMA engine has already fetched the
            // next byte when the target changes to STATUS. Account for
            // it in the host registers only. No ACK reaches the disk.
            // Exact-length transfers stop at count zero above.
            if (!direction && tcr[2:0]==0 && phase==3) begin
                dma_count<=dma_count+1'b1;
                dma_address<=dma_address+1'b1;
                dma_end<=&dma_count;
            end
            active<=0;
            irq<=1;
        end else if (select) begin
            if (index==7) begin
                irq<=0;
                busy_error<=0;
                parity_error<=0;
            end else if (index==0 && !drive && !busy && mode[5]) begin
                parity_error<=1;
                if (mode[4]) irq<=1;
            end
        end
    end
endmodule
