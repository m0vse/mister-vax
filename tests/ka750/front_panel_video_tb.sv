`timescale 1ns/1ps
module front_panel_video_tb;
    reg clk=0;
    always #5 clk=~clk;
    reg [10:0] x=0;reg [9:0] y=0;
    reg power=1,parity=0,pressed=0,remote=0,known=0,running=0;
    reg [1:0] boot=0,action=0;
    reg [2:0] key=0;
    reg cartridge=1,loading=0,motion=0;reg [4:0] label=1;
    wire [23:0] rgb;
    vax750_panel_video dut(.clk(clk),.x(x),.y(y),.boot_position(boot),
        .action_position(action),.key_position(key),.power_on(power),
        .parity_error(parity),.reset_pressed(pressed),.remote_enabled(remote),
        .cartridge_present(cartridge),.cartridge_loading(loading),.tape_motion(motion),.cartridge_label(label),
        .run_known(known),.run_lamp(running),.rgb(rgb));
    task pixel;
        input integer xx,yy;
        input [23:0] expected;
        begin
            @(negedge clk);x=xx;y=yy;
            repeat(3)begin @(posedge clk);#1;end
            if(rgb !== expected) $fatal(1,"Panel pixel (%d,%d) got %h expected %h",xx,yy,rgb,expected);
        end
    endtask
    integer f,xx,yy;
    initial begin
        pixel(277,82,24'hd1c99e);
        pixel(310,78,24'h24251e); // B printed on the cartridge inside the slot.
        pixel(241,82,24'h482624);
        motion=1;pixel(241,82,24'hf45245);
        power=0;pixel(241,82,24'h482624);power=1;
        cartridge=0;pixel(241,82,24'h482624);cartridge=1;motion=0;
        cartridge=0;pixel(277,82,24'h080a0b);
        loading=1;pixel(277,82,24'hd1c99e);loading=0;cartridge=1;
        pixel(552,82,24'h3cdd82);
        power=0;pixel(552,82,24'h163a29);power=1;
        pixel(603,82,24'h555951);
        known=1;running=1;pixel(603,82,24'h3cdd82);
        running=0;pixel(603,82,24'h163a29);known=0;
        parity=1;pixel(654,82,24'hf45245);parity=0;
        pressed=1;pixel(706,82,24'hf8efba);pressed=0;
        pixel(751,60,24'he1dfc4);boot=1;pixel(751,60,24'h8b8d7e);boot=0;
        pixel(778,78,24'he1dfc4);boot=1;pixel(778,78,24'h30332e);boot=0;
        pixel(0,0,24'h080a0b);pixel(1023,767,24'h080a0b);
        f=$fopen("front-panel.ppm","w");
        $fwrite(f,"P3\n1024 208\n255\n");
        for(yy=0;yy<208;yy=yy+1) for(xx=0;xx<1024;xx=xx+1) begin
            @(negedge clk);x=xx;y=yy;
            repeat(3)begin @(posedge clk);#1;end
            $fwrite(f,"%0d %0d %0d\n",rgb[23:16],rgb[15:8],rgb[7:0]);
        end
        $fclose(f);
        $display("PASS: front panel video ROM, lamps, switch selection, pipeline and RTL preview");
        $finish;
    end
endmodule
