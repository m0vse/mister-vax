// UI750 standard adapter. EK-UI750-TD-001 §§2.5.1–2.5.3,
// figs. 2-4 through 2-8. Longword CMI port and UNIBUS byte lookup.
// Reset cancels outstanding responses. Software initializes the MAP.
module ka750_ubi_map(
    input wire clk, reset, request, writing,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    output wire selected, ready, fault,
    output wire [31:0] read_data,
    input wire lookup,
    input wire [17:0] ub_address,
    output wire lookup_ready, response,
    output wire valid,
    output wire [1:0] path,
    output wire [23:0] physical
);
    reg [18:0] entries [0:511];
    reg [18:0] entry;
    reg [8:0] displacement;
    reg pending, result, second;
    reg [8:0] next_page;
    reg [3:0] first_control;
    // UI750 §3.3.2 and p.2-13. An offset at byte 511 needs
    // the next MAP entry, which can name a nonadjacent frame.
    wire wrap = result && !second && entry[18] && entry[17] && &displacement;

    assign response = result && !reset && !wrap;
    assign selected = address[31:11]==21'h01e61; // F30800–F30FFF
    wire access = selected && request && !reset && !wrap;
    assign lookup_ready = !reset && !access && !wrap;
    // CPU and DMA cannot issue a read together. Select the address
    // before the synchronous read so Quartus can use one 512x19 M10K.
    // A crossing lookup reserves this port for the following cycle.
    wire [8:0] read_page = wrap ? next_page : access ? address[10:2] : ub_address[17:9];
    assign ready = access && (writing || pending);
    // A partial MAP update is unsupported. Never replace the other fields.
    assign fault = access && writing && lanes!=4'hf;
    assign read_data = {entry[18],5'b0,entry[17],2'b0,entry[16:15],
                        6'b0,entry[14:0]};
    assign valid = response && entry[18] && (!second || entry[18:15]==first_control);
    assign path = entry[16:15];
    assign physical = {entry[14:0],second ? 9'b0 : displacement + {8'b0,entry[17]}};
    always @(posedge clk) begin
        pending <= access && !writing && !pending;
        if(access && writing && !fault)
            entries[address[10:2]] <= {write_data[31],write_data[25],write_data[22:21],write_data[14:0]};
        entry <= entries[read_page];
        result <= !reset && (wrap || (lookup && lookup_ready));
        second <= !reset && wrap;
        if(wrap) begin
            first_control <= entry[18:15];
        end else if(lookup && lookup_ready) begin
            displacement <= ub_address[8:0];
            next_page <= ub_address[17:9]+1'b1;
        end
    end
endmodule
