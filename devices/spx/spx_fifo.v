// SPX transfer buffer. Direct RAM accesses share storage with the four
// queues but do not change the pointers or free byte counts.
module spx_fifo(
    input wire clk,reset,access,write,direct,diagnostic,
    input wire [13:0] addr,
    input wire [31:0] data,
    output reg [31:0] q
);
    reg [31:0] ram[0:16383];
    reg [13:0] put[0:3],get[0:3];
    reg [14:0] free_bytes[0:3],threshold[0:3];
    reg [31:0] sem_value[0:3];
    wire [1:0] bank={~addr[6],addr[5]};
    wire [2:0] port_id=addr[4:2];
    wire [13:0] index=direct ? {addr[13:12],2'b0,addr[11:2]} : {bank,get[bank][13:2]};
    always @* begin
        if (direct) q=ram[index];
        else case (port_id)
            0: q=free_bytes[bank]<16384 ? ram[index] : 0;
            1: q={18'd0,put[bank]};
            2: q={18'd0,get[bank]};
            3: q={17'd0,free_bytes[bank]};
            4: q={17'd0,threshold[bank]};
            5: q=sem_value[bank];
            default: q=0;
        endcase
    end
    integer i;
    always @(posedge clk) begin
        for(i=0;i<4;i=i+1) begin
            if(reset || (diagnostic && (data[4] || data[i]))) begin
                put[i]<=0; get[i]<=0; free_bytes[i]<=16384;
                threshold[i]<=0; sem_value[i]<=0;
            end else if(access && !direct && bank==i[1:0]) begin
                if(write) case(port_id)
                    0: if(free_bytes[i]>=4) begin
                        ram[{bank,put[i][13:2]}]<=data;
                        put[i]<=put[i]+14'd4;
                        free_bytes[i]<=free_bytes[i]-15'd4;
                    end
                    1: put[i]<={data[13:2],2'b0};
                    2: get[i]<={data[13:2],2'b0};
                    3: free_bytes[i]<={data[14:2],2'b0};
                    4: threshold[i]<={data[14:2],2'b0};
                    5: sem_value[i]<=data;
                    default: ;
                endcase
                else if(port_id==0 && free_bytes[i]<16384) begin
                    get[i]<=get[i]+14'd4;
                    free_bytes[i]<=free_bytes[i]+15'd4;
                end
            end
        end
        if (!reset && access && direct && write) ram[index]<=data;
    end
    wire _unused=&{1'b0,addr[1:0]};
endmodule
