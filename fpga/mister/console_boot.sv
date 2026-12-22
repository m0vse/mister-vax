// RDM maintenance entry into the original console, not full power-up boot.
module mister_console_boot(
    input clk,reset,start,cancel,
    input [7:0] read_data,
    output reg busy=0,active=0,failed=0,cpu_reset=0,write=0,
    output reg [15:0] address=0,
    output reg [7:0] write_data=0
);
    (* ramstyle="M10K" *) reg [39:0] vectors [0:255];
    initial $readmemh("diagnostics/console-boot.hex",vectors);
    reg [39:0] instruction;
    reg [7:0] pc=0;
    reg [21:0] wait_count=0;
    reg previous_start=0;
    reg [2:0] state=0;
    always @(posedge clk) begin
        write<=0;previous_start<=start;
        if(reset || cancel) begin busy<=0;active<=0;failed<=0;cpu_reset<=0;state<=0;pc<=0;end
        else if(start && !previous_start && !busy) begin
            busy<=1;active<=1;failed<=0;pc<=0;state<=0;
        end else if(busy) case(state)
            0: begin instruction<=vectors[pc];state<=1;end
            1: state<=2;
            2: begin
                address<=instruction[31:16];write_data<=instruction[7:0];
                wait_count<=4095;state<=3;
                case(instruction[39:32])
                    1: write<=1;
                    2: begin end
                    3: cpu_reset<=1;
                    4: wait_count<=instruction[21:0];
                    255: begin busy<=0;state<=0;end
                    default: begin busy<=0;failed<=1;cpu_reset<=1;state<=0;end
                endcase
            end
            3: if(wait_count!=0) wait_count<=wait_count-1'b1;
               else if(instruction[39:32]==3) begin cpu_reset<=0;wait_count<=4095;state<=4;end
               else if(instruction[39:32]==2 && (read_data&instruction[15:8])!==instruction[7:0]) begin
                   busy<=0;failed<=1;cpu_reset<=1;state<=0;
               end else begin pc<=pc+1'b1;state<=0;end
            4: if(wait_count!=0) wait_count<=wait_count-1'b1;
               else begin pc<=pc+1'b1;state<=0;end
            default: begin busy<=0;failed<=1;cpu_reset<=1;state<=0;end
        endcase
    end
endmodule
