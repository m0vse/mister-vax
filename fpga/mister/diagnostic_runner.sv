// Executes the original register-write/read-compare vectors against the real
// CPU. Expected data is used only by the comparator, never supplied to WH.
module mister_diagnostic_runner(
    input clk,reset,start,download,cpu_stopped,parity_error,
    input [7:0] read_data,
    output reg busy=0,passed=0,failed=0,cpu_reset=0,write=0,
    output reg [15:0] address=0,
    output reg [7:0] write_data=0,expected=0,received=0,mask=0,
    output reg [6:0] checks=0,
    output reg [8:0] pc=0
);
    (* ramstyle="M10K" *) reg [39:0] vectors [0:511];
    initial $readmemh("diagnostics/cpu-tests.hex",vectors);
    reg [39:0] instruction;
    reg previous_start=0;
    reg [11:0] wait_count=0;
    reg [2:0] state=0;
    localparam FETCH=0,READ_ROM=1,DECODE=2,WAIT=3,RELEASE=4;
    always @(posedge clk) begin
        previous_start<=start;
        write<=0;
        if(reset || download) begin
            busy<=0;passed<=0;failed<=0;cpu_reset<=0;checks<=0;pc<=0;state<=FETCH;
        end else if(start && !previous_start && !busy) begin
            busy<=1;passed<=0;failed<=0;checks<=0;pc<=0;state<=FETCH;
        end else if(busy) begin
            case(state)
                FETCH: begin instruction<=vectors[pc];state<=READ_ROM;end
                READ_ROM: state<=DECODE;
                DECODE: begin
                    address<=instruction[31:16];write_data<=instruction[7:0];
                    wait_count<=12'hfff;state<=WAIT;
                    case(instruction[39:32])
                        1: write<=1;
                        2: begin expected<=instruction[7:0];mask<=instruction[15:8];end
                        3: cpu_reset<=1;
                        255: begin
                            busy<=0;passed<=checks==54 && cpu_stopped && !parity_error;
                            failed<=checks!=54 || !cpu_stopped || parity_error;state<=FETCH;
                        end
                        default: begin busy<=0;failed<=1;state<=FETCH;end
                    endcase
                end
                WAIT: if(wait_count!=0) wait_count<=wait_count-1'b1;
                    else if(instruction[39:32]==3) begin
                        cpu_reset<=0;wait_count<=12'hfff;state<=RELEASE;
                    end else if(instruction[39:32]==2 && (read_data&mask)!==expected) begin
                        received<=read_data;failed<=1;busy<=0;state<=FETCH;
                    end else begin
                        if(instruction[39:32]==2) begin checks<=checks+1'b1;received<=read_data;end
                        pc<=pc+1'b1;state<=FETCH;
                    end
                RELEASE: if(wait_count!=0) wait_count<=wait_count-1'b1;
                    else begin pc<=pc+1'b1;state<=FETCH;end
                default: begin busy<=0;failed<=1;cpu_reset<=0;state<=FETCH;end
            endcase
        end
    end
endmodule
