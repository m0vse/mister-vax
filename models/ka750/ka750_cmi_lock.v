// EK-KA750-TD-002 scans 195-196, 215. Only other READ LOCKs
// are excluded. A peer asserts request until granted, then releases
// on its completed WRITE UNLOCK. CPU wins simultaneous acquisition.
module ka750_cmi_lock #(parameter integer CLOCKS_PER_US=20)(
    input wire clk, reset,
    input wire read_lock, write_unlock, completed, failed,
    input wire peer_request, peer_release,
    output reg peer_granted,
    output wire blocked, timeout
);
    localparam integer LIMIT = 64*CLOCKS_PER_US;
    localparam integer WIDTH = $clog2(LIMIT);
    reg [WIDTH-1:0] elapsed;
    reg cpu_owned;
    assign blocked = read_lock && peer_granted;
    assign timeout = blocked && elapsed == WIDTH'(LIMIT-1);
    always @(posedge clk) begin
        if (reset || !blocked || timeout) elapsed <= 0;
        else elapsed <= elapsed + 1'b1;
        if (reset) begin
            cpu_owned <= 0;
            peer_granted <= 0;
        end else begin
            if (peer_granted) begin
                if (peer_release) peer_granted <= 0;
            end else if (peer_request && !cpu_owned && !read_lock)
                peer_granted <= 1;
            if (completed && !blocked) begin
                if (read_lock && !failed) cpu_owned <= 1;
                if (write_unlock || failed) cpu_owned <= 0;
            end
        end
    end
endmodule
