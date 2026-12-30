// LK201 command replies on the DZ line 0 byte interface. Host scan codes
// are already encoded, so only the keyboard-to-host protocol is needed.
module lk201 (
    input wire clk, reset, command_valid,
    input wire [7:0] command,
    input wire key_valid,
    input wire [7:0] key,
    output wire key_accept,
    output wire rx_valid,
    output wire [7:0] rx_data,
    input wire rx_accept
);
    // The DZ line probe writes a NUL before the keyboard reset. It is
    // neither a key division nor the start of a parameter sequence.
    reg parameter_byte;
    wire start_command=command_valid && !parameter_byte && command!=0;
    reg [7:0] replies [0:31];
    reg [4:0] head, tail;
    reg [2:0] count;
    reg [7:0] first;
    wire pending = head != tail;
    assign rx_valid = pending || key_valid;
    assign rx_data = pending ? replies[head] : key;
    assign key_accept = !pending && rx_accept;
    always @* begin
        count = 0;
        first = 8'hba; // mode acknowledgement
        if (start_command) begin
            case (command)
                8'hfd: begin count = 4; first = 1; end // self-test
                8'hab: begin count = 2; first = 1; end // ID
                8'he9: begin count = 1; first = 8'hb6; end // no LK401 mode
                8'hd3: count = 1;
                default: if (!command[0] && command[6:3] != 15) count = 1;
            endcase
        end
    end
    always @(posedge clk) begin
        if (reset) begin
            parameter_byte <= 0;
            head <= 0;
            tail <= 0;
        end else begin
            if (pending && rx_accept) head <= head + 1'b1;
            if (start_command || (parameter_byte && command_valid)) parameter_byte <= !command[7];
            if (count != 0 && {2'b0,count} <= (head-tail-5'd1)) begin
                replies[tail] <= first;
                if (count >= 2) replies[tail+5'd1] <= 0;
                if (count == 4) begin
                    replies[tail+5'd2] <= 0;
                    replies[tail+5'd3] <= 0;
                end
                tail <= tail + {2'b0,count};
            end
        end
    end
endmodule
