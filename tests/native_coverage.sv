// Compile as a second Icarus root. CPU_PATH names the engine in the bench.
// Count a dispatch only after observing another committed IRD1. This also
// counts instructions that took an exception, so it is a reachability metric.
module native_coverage;
    reg [255:0] seen=0;
    reg tracking=0;
    reg [7:0] previous;
    integer fd;
    always @(posedge `CPU_PATH.clk) begin
        if(`CPU_PATH.reset || `CPU_PATH.external_enable) tracking<=0;
        // A split WRITE/IRD1 can retire the store before XB is valid.
        // Only the subsequent opcode dispatch consumes the stream.
        else if(`CPU_PATH.commit && `CPU_PATH.native && `CPU_PATH.decode) begin
            if(tracking) seen[previous]<=1;
            previous<=`CPU_PATH.stream[7:0];
            tracking<=1;
        end
    end
    final begin
        fd=$fopen("build/native-coverage.hex","a");
        if(!fd) $fatal(1,"cannot open coverage file");
        $fdisplay(fd,"%064h",seen);
        $fclose(fd);
    end
endmodule
