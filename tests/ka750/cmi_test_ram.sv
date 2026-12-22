// Simulation backend, also used behind the actual DDRAM protocol model.
module cmi_test_ram #(parameter WORDS=3670016)(
    input clk,reset,request,write_enable,
    input [21:0] word_address,
    input [31:0] write_data,
    input [3:0] byte_enable,
    output reg ready=0,
    output reg [31:0] read_data,
    output [1:0] response_status
);
    reg [31:0] memory[0:WORDS-1];
    integer i;
    initial for(i=0;i<WORDS;i=i+1) memory[i]=0;
    reg armed=1;
    assign response_status=2'b11;
    always @(posedge clk) begin
        ready<=0;
        if(reset) armed<=1;
        else if(!request) armed<=1;
        else if(armed) begin
            if(word_address>=WORDS) $fatal(1,"CMI request outside backing memory");
            armed<=0;ready<=1;read_data<=memory[word_address];
            if(write_enable) for(i=0;i<4;i=i+1)
                if(byte_enable[i]) memory[word_address][i*8 +:8]<=write_data[i*8 +:8];
        end
    end
endmodule
