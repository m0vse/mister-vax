// DEC CMT098 CHARTS.MIC p.38. Sweep kernel IRD1 with every possible
// first specifier. This checks decode availability only. A complete
// instruction test also needs execution, result and fault checks.
module opcode_tb;
    ka750_engine cpu(.clk(1'b0), .reset(1'b0), .advance(1'b0));
    integer op, spec, accepted, missing;
    reg found;
    reg [255:0] observed=0, sample;
    integer fd, matched, unseen=0;
    reg check_execution;
    reg [31:0] probe;
    initial begin
        check_execution=$test$plusargs("coverage");
        if(check_execution) begin
            fd=$fopen("build/native-coverage.hex","r");
            if(!fd) $fatal(1,"missing native coverage");
            while(!$feof(fd)) begin
                matched=$fscanf(fd,"%h",sample);
                if(matched==1) observed=observed | sample;
                else if(!$feof(fd)) $fatal(1,"bad native coverage");
            end
            $fclose(fd);
        end
        force cpu.stream=probe;
        force cpu.but_code=4;
        force cpu.current_mode=0;
        accepted=0;
        missing=0;
        for(op=0;op<'hfd;op=op+1) begin
            if(op!='h57 && (op<'h59 || op>'h5b) && op!='h77) begin
                found=0;
                for(spec=0;spec<256 && !found;spec=spec+1) begin
                    probe={16'b0,spec[7:0],op[7:0]};
                    #1;
                    found=cpu.recognized===1;
                end
                if(found) begin
                    accepted=accepted+1;
                    if(check_execution && observed[op]!==1) begin
                        $display("No subsequent IRD1 for %02h",op[7:0]);
                        unseen=unseen+1;
                    end
                end
                else begin
                    $display("Undecoded %02h",op[7:0]);
                    missing=missing+1;
                end
            end
        end
        if(accepted+missing!=248 || accepted!=248)
            $fatal(1,"single-byte opcode coverage %0d, missing %0d",accepted,missing);
        $display("PASS IRD1 decode %0d/248 single-byte opcodes, %0d remaining",accepted,missing);
        if(unseen) $fatal(1,"%0d decoded instructions lack a subsequent dispatch",unseen);
        if(check_execution) $display("PASS observed subsequent IRD1 for all %0d decoded instructions",accepted);
        $finish;
    end
endmodule
