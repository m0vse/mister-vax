// Adapt the independent protocol regression to the synthesizable controller.
module tu58_drive #(parameter CHARACTER_CYCLES=2048,TURNAROUND_CYCLES=32768)(
 input clk,reset,send_break,host_valid,input [7:0] host_data,
 input receive_enabled,output device_valid,output [7:0] device_data);
reg [7:0] cartridge[0:262143];reg [7:0] data;
reg [4095:0] image_path;wire [17:0] address;wire error,valid;
assign device_valid=valid && receive_enabled;
initial begin
 if(!$value$plusargs("TAPE=%s",image_path))$fatal(1,"Missing image");
 $readmemh(image_path,cartridge);
end
always @(posedge clk)data<=cartridge[address];
mister_tu58 #(.CHARACTER_CYCLES(CHARACTER_CYCLES),.TURNAROUND_CYCLES(TURNAROUND_CYCLES)) controller(
 .clk(clk),.reset(reset),.send_break(send_break),.host_valid(host_valid),.host_data(host_data),
 .device_valid(valid),.device_data(device_data),.device_ready(receive_enabled),
 .present(1'b1),.media_address(address),.media_data(data),.media_ready(1'b1),.media_request(),.protocol_error(error),.read_commands());
always @(posedge clk)if(error)$fatal(1,"Bad host TU58 checksum or protocol");
endmodule
