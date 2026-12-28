// MP01024 (1980), UET01-05. The UNIBUS adapter performs mapping,
// arbitration and the memory cycle. The exerciser does not auto-increment.
module ka750_m9313(
    input wire clk, reset, access, writing,
    input wire [31:0] address, data,
    input wire [3:0] lanes,
    output wire selected,
    output wire [31:0] read_data,
    output wire [17:0] bus_address,
    output wire bus_write, byte_write,
    output reg [15:0] payload,
    output reg request,
    input wire done, fault,
    input wire [15:0] data_in,
    output reg [3:0] br,
    input wire [3:0] grant
);
    // UET03 E30. Word registers at 772140, 772142 and 772144 octal.
    assign selected=address[31:3]==29'h1ffe8c && (!address[2] || |lanes[1:0]);
    wire store=access && selected && writing;
    reg [15:0] base;
    reg [4:1] control;
    reg timeout_flag, parity_enable;
    assign bus_address={control[4:3],base};
    assign bus_write=control[2];
    assign byte_write=control[2:1]==3;
    assign read_data=address[2] ?
        {20'd0,br,1'b0,timeout_flag,parity_enable,control,request} : {payload,base};

    // UET01/02 hold the address and data separately from BUS INIT.
    always @(posedge clk) begin
        if(store && !address[2]) begin
            if(|lanes[1:0]) base<=data[15:0];
            if(lanes[2]) payload[7:0]<=data[23:16];
            if(lanes[3]) payload[15:8]<=data[31:24];
        end else if(done && !bus_write) payload<=data_in;
    end
    // UET04 E6 NPR and UET05 E7 BR7..4. A grant returns the data
    // register as the vector. Control bit 15 initializes the exerciser.
    always @(posedge clk) begin
        if(reset || (store && address[2] && lanes[1] && data[15])) begin
            request<=0;
            br<=0;
            timeout_flag<=0;
            parity_enable<=0;
        end else begin
            br<=br & ~grant;
            if(done || fault) begin
                request<=0;
                timeout_flag<=fault;
            end
            if(store && address[2]) begin
                if(lanes[0]) begin
                    control<=data[4:1];
                    request<=data[0];
                    parity_enable<=data[5];
                end
                if(lanes[1]) br<=data[11:8];
            end
        end
    end
endmodule
