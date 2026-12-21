`timescale 1ns/1ps
// Simulation transport only. The interpreter supplies byte bus transactions;
// expectations and diagnostic branch decisions stay outside the RTL.
module rdm_bridge_tb;
    reg clk=0, reset=0, write=0;
    reg [15:0] address=0;
    reg [7:0] write_data=0;
    wire [7:0] read_data, maintenance_control;
    wire read_valid, write_valid, enable;
    wire [31:0] drive_data;
    tri1 [31:0] wbus;
    reg [31:0] stuck_low=0, stuck_high=0;
    reg [31:0] external_data=0;
    reg external_enable=0;
    // Actual resolved bus: disabling WD releases it; another driver may
    // produce contention/X. Faults act on the bus, not the read result.
    wire [31:0] driven = (drive_data & ~stuck_low) | stuck_high;
    assign wbus = enable ? driven : 32'bz;
    assign wbus = external_enable ? external_data : 32'bz;
    rdm_wbus_registers dut(clk,reset,write,address,write_data,
        read_data,read_valid,write_valid,wbus,drive_data,enable,maintenance_control);
    integer rc, operation, arg_address, arg_data;
    task tick; begin #5;clk=1;#5;clk=0;#5;end endtask
    initial begin
        $display("READY");$fflush();
        forever begin
            rc=$fscanf(32'h80000000,"%d %h %h",operation,arg_address,arg_data);
            if(rc != 3) $fatal(1,"Invalid bridge input or unexpected EOF");
            address=arg_address;write_data=arg_data;#5;
            case(operation)
                0: begin $display("BYE");$fflush();$finish;end
                1: begin
                    if(write_valid !== 1) $fatal(1,"Unsupported write %h",address);
                    write=1;tick;write=0;
                    $display("OK");
                end
                2: begin
                    if(read_valid !== 1) $fatal(1,"Unsupported read %h",address);
                    $display("DATA %02h",read_data);
                end
                3: begin reset=1;tick;reset=0;$display("OK");end
                4: begin stuck_low=arg_address;stuck_high=arg_data;$display("OK");end
                // Independent unit checks may drive the bus from another board.
                5: begin external_enable=arg_address!=0;external_data=arg_data;$display("OK");end
                6: begin $display("BUS %08h %b",wbus,enable);end
                default: $fatal(1,"Unknown bridge operation");
            endcase
            $fflush();
        end
    end
endmodule
