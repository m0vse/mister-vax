// EK-DEUNA-UG-001 sections 2.4, 4.3, 4.4 and 4.9.
// UNIBUS 774510 (octal). CPU addresses are longword aligned.
// Station address octets are in wire order, first octet in bits 7:0.
// Control port only. Unsupported functions report PCEI.
module ka750_deuna #(parameter [47:0] STATION=48'h015007005602) (
    input wire clk, reset, request, writing,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    output wire selected, ready, irq,
    output wire [31:0] read_data,
    output wire dma, dma_write,
    output wire [17:0] dma_address,
    output wire [15:0] dma_payload,
    input wire dma_done, dma_fault,
    input wire [15:0] dma_read
);
    localparam IDLE=0, FETCH=1, LOAD=2, STORE=3, POINTER=4, FORMAT=5;
    reg [2:0] state, offset;
    reg [17:0] udbb;
    reg write_format;
    reg [95:0] rings, candidate;
    // Tables 4-18/19. Validate both ring descriptions before publishing
    // either one, including the reserved bits and illegal RX length of 1.
    wire invalid_format=candidate[0] || |candidate[23:18] || candidate[48] ||
                        |candidate[71:66] || dma_read==1;
    reg [17:0] pcbb, active;
    reg [47:0] mac, buffer;
    reg [15:0] mode;
    reg [3:0] command;
    reg enable, timeout, error, done, single_word;
    wire pending=error || done;
    wire [15:0] pcsr0={1'b0,error,2'b0,done,3'b0,pending,enable,2'b0,command};
    wire [15:0] pcsr1={8'b0,timeout,7'd2}; // READY
    assign selected=address[31:3]==29'h1fff29 &&
                    (lanes==1 || lanes==2 || lanes==3 || lanes==4 || lanes==8 || lanes==12);
    assign ready=selected && request && !reset;
    assign read_data=address[2] ? {14'b0,pcbb} : {pcsr1,pcsr0};
    assign irq=enable && pending;
    assign dma=state!=IDLE;
    assign dma_write=state==STORE || (state==FORMAT && !write_format);
    assign dma_address=(state==FORMAT ? udbb : active)+{14'b0,offset,1'b0};
    assign dma_payload=state==FORMAT ? candidate[15:0] : buffer[15:0];
    wire port_write=ready && writing && !address[2];
    wire low=port_write && lanes[0];
    wire issue=low && enable==write_data[6] && state==IDLE;
    wire self_test=issue && write_data[3:0]==3;
    always @(posedge clk) begin
        if(reset || (low && write_data[5]) || self_test) begin
            enable<=0; command<=0; pcbb<=0; active<=0;
            error<=0; timeout<=0; done<=1;
            mac<=STATION; mode<=0; rings<=0; candidate<=0; udbb<=0; write_format<=0;
            state<=IDLE; offset<=0; single_word<=0; buffer<=0;
        end else begin
            if(ready && writing && address[2]) begin
                if(lanes[0]) pcbb[7:0]<=write_data[7:0];
                if(lanes[1]) pcbb[15:8]<=write_data[15:8];
                if(lanes[2]) pcbb[17:16]<=write_data[17:16];
            end
            // Table 4-9. The register retains bit 0, GETPCBB ignores it.
            if(port_write && lanes[1]) begin
                if(write_data[14]) error<=0;
                if(write_data[11]) done<=0;
            end
            if(low) enable<=write_data[6];
            // Section 4.3.1 example 4-1. Changing INTE inhibits command issue.
            if(issue) begin
                command<=write_data[3:0];
                case(write_data[3:0])
                    0: ; // NO-OP does not set DNI
                    1: begin active<={pcbb[17:1],1'b0}; done<=1; end
                    2: begin offset<=0; state<=FETCH; end
                    15: done<=1; // already stopped
                    default: begin error<=1; timeout<=0; end
                endcase
            end
            if(dma && dma_fault) begin
                error<=1; timeout<=1; state<=IDLE;
            end else if(dma && dma_done) begin
                offset<=offset+1'b1;
                case(state)
                    FETCH: begin
                        // Table 4-12 lists function codes in octal.
                        single_word<=dma_read==16'o14 || dma_read==16'o15;
                        case(dma_read)
                            0,3: begin state<=IDLE; done<=1; end
                            2,4: begin state<=STORE; buffer<=dma_read==2 ? STATION : mac; end
                            5,16'o15: state<=LOAD;
                            16'o10,16'o11: begin state<=POINTER; write_format<=dma_read[0]; end
                            16'o14: begin state<=STORE; buffer<={32'b0,mode}; end
                            default: begin state<=IDLE; error<=1; timeout<=0; end
                        endcase
                    end
                    POINTER: begin
                        if(offset==1) udbb[15:0]<=dma_read;
                        else if(udbb[0] || |dma_read[15:2]) begin
                            error<=1; timeout<=0; state<=IDLE;
                        end else begin
                            udbb[17:16]<=dma_read[1:0]; candidate<=rings;
                            state<=FORMAT; offset<=0;
                        end
                    end
                    FORMAT: begin
                        if(write_format) candidate[{offset,4'b0}+:16]<=dma_read;
                        else candidate<=candidate>>16;
                        if(offset==5) begin
                            state<=IDLE;
                            if(write_format && invalid_format) begin error<=1; timeout<=0; end
                            else begin
                                if(write_format) rings<={dma_read,candidate[79:0]};
                                done<=1;
                            end
                        end
                    end
                    STORE: begin
                        buffer<=buffer>>16;
                        if(single_word || offset==3) begin state<=IDLE; done<=1; end
                    end
                    LOAD: begin
                        buffer<={dma_read,buffer[47:16]};
                        if(single_word || offset==3) begin
                            state<=IDLE;
                            // Tables 4-16 and 4-22, group bit and reserved mode bits.
                            if(single_word ? |(dma_read & 16'h05f2) : buffer[16]) begin
                                error<=1; timeout<=0;
                            end else begin
                                if(single_word) mode<=dma_read;
                                else mac<={dma_read,buffer[47:16]};
                                done<=1;
                            end
                        end
                    end
                    default: state<=IDLE;
                endcase
            end
        end
    end
endmodule
