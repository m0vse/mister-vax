// Dedicated MiSTer SD slot 1. A valid sector contains KA42NVR1, six
// reserved bytes, 242 watch bytes and a complemented copy of that half.
// Never write an arbitrary mounted disk or expose a partial restore.
module ka42_nvram #(parameter integer QUIET=20000000)(
    input wire clk,mount,readonly,startup,
    input wire [63:0] size,
    output reg rd,wr,
    input wire ack,buff_wr,
    input wire [8:0] addr,
    input wire [7:0] dout,
    output reg [7:0] din,
    output wire loading,restore,
    output wire [7:0] index,data,
    input wire changed,
    input wire [7:0] slot,value,
    output wire saving
);
    localparam OFF=0, READ=1, LOAD=2, IDLE=3, COPY=4, WRITE=5;
    localparam [63:0] MAGIC="KA42NVR1";
    reg [2:0] state;
    initial begin state=OFF; rd=0; wr=0; end
    reg [7:0] live[0:255],snapshot[0:255];
    reg [9:0] count;
    reg bad,protect,accepted,dirty;
    reg [$clog2(QUIET+1)-1:0] delay_count;
    wire [7:0] pos=addr[7:0];
    wire [7:0] header=MAGIC[{~pos[2:0],3'b000}+:8];
    assign loading=state==READ || state==LOAD;
    assign restore=state==LOAD;
    assign index=count[7:0];
    assign data=live[index];
    assign saving=state==COPY || state==WRITE || (state==IDLE && dirty);
    always @(posedge clk) begin
        din<=snapshot[pos] ^ {8{addr[8]}};
        if (mount) begin
            // Mount before loading firmware. Hot replacement disarms writes.
            state<=startup && size==512 ? READ : OFF;
            rd<=startup && size==512;
            wr<=0; count<=0; bad<=0; protect<=readonly;
            dirty<=0; accepted<=0;
        end else case(state)
            READ: if (ack) begin
                rd<=0; accepted<=1;
                if (buff_wr) begin
                    if (count!={1'b0,addr}) bad<=1;
                    count<=count+1'b1;
                    if (!addr[8]) begin
                        if (pos<8 && dout!=header) bad<=1;
                        live[pos]<=dout;
                    end else if (dout!=~live[pos]) bad<=1;
                end
            end else if (accepted) begin
                state<=bad || count!=512 ? OFF : LOAD;
                count<=14;
            end
            LOAD: if (index==255) state<=protect ? OFF : IDLE;
                  else count<=count+1'b1;
            IDLE: if (dirty) begin
                if (delay_count!=0) delay_count<=delay_count-1'b1;
                else begin state<=COPY; count<=0; end
            end
            COPY: begin
                snapshot[index]<=live[index];
                count<=count+1'b1;
                if (index==255) begin
                    state<=WRITE; wr<=1; dirty<=0; accepted<=0;
                end
            end
            WRITE: if (ack) begin wr<=0; accepted<=1; end
                   else if (accepted) state<=IDLE;
            default: ;
        endcase
        // Guest writes during an HPS transfer schedule another snapshot.
        if (!mount && changed && slot>=14 && (state==IDLE || state==COPY || state==WRITE)) begin
            live[slot]<=value;
            dirty<=1; delay_count<=$clog2(QUIET+1)'(QUIET);
            if (state==COPY) begin state<=IDLE; wr<=0; end
        end
    end
endmodule
