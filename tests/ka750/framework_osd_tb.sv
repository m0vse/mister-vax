`timescale 1ns/1ps
module framework_osd_tb;
    reg clk_sys=0,clk_video=0,io_osd=0,io_strobe=0;
    reg [15:0] io_din=0;
    always #20 clk_sys=~clk_sys;
    always #7.692 clk_video=~clk_video;
    osd dut(.clk_sys(clk_sys),.clk_video(clk_video),.io_osd(io_osd),
        .io_strobe(io_strobe),.io_din(io_din),.din(24'h0),
        .de_in(1'b0),.vs_in(1'b0),.hs_in(1'b0));
    task send(input [15:0] data);
        begin
            @(negedge clk_sys);io_din=data;io_strobe=1;
            @(negedge clk_sys);io_strobe=0;
        end
    endtask
    initial begin
        repeat(4)@(negedge clk_sys);io_osd=1;
        send(16'h0045); // enable information region
        send(16'd19);send(16'd37);send(16'd12);send(16'd8);send(16'd1);
        @(negedge clk_sys);io_osd=0;
        repeat(4)@(negedge clk_sys);
        repeat(4)@(negedge clk_video);
        if(dut.info_pixel!==1 || dut.rot_pixel!==1 || dut.infox_pixel!==19 ||
           dut.infoy_pixel!==37 || dut.infow_pixel!==96 || dut.infoh_pixel!==64 ||
           dut.osd_h_pixel!==96 || dut.osd_w_pixel!==64 || dut.osd_enable_pixel!==1)
            $fatal(1,"OSD configuration crossing changed dimensions or enable");
        @(negedge clk_sys);io_osd=1;send(16'h0040);
        @(negedge clk_sys);io_osd=0;
        repeat(4)@(negedge clk_sys);repeat(4)@(negedge clk_video);
        if(dut.osd_enable_pixel!==0)$fatal(1,"OSD close failed");
        $display("PASS: framework OSD command geometry and enable cross into pixel clock");
        $finish;
    end
endmodule
