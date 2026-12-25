// Temporary equivalent of the RAM pre-load in system_tb. The CPU and
// its DDR bridge stay reset until all 128 beats have been accepted.
module boot_copy #(parameter FILE_NAME="dd.hex") (
    input wire clk, reset, busy,
    output reg done,
    output wire write,
    output wire [20:0] offset,
    output reg [63:0] data
);
    reg [63:0] rom[0:127];
    initial $readmemh(FILE_NAME,rom);
    reg [6:0] index;
    reg loaded;
    assign offset = 21'h01f40 + {14'b0,index}; // FA00 in 64-bit beats
    assign write = loaded && !reset && !done;
    always @(posedge clk) begin
        data <= rom[index];
        if(reset) begin
            index <= 0;
            loaded <= 0;
            done <= 0;
        end else if(!done) begin
            if(!loaded) loaded <= 1;
            else if(!busy) begin
                done <= &index;
                index <= index+1'b1;
                loaded <= 0;
            end
        end
    end
endmodule
