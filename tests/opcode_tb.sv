// DEC CMT098 CHARTS.MIC p.38. Sweep kernel IRD1 with every possible
// first specifier. This checks decode availability only. A complete
// instruction test also needs execution, result and fault checks.
module opcode_tb;
    ka750_engine cpu(.clk(1'b0), .reset(1'b0), .advance(1'b0));
    integer op, spec, accepted, missing, memory_checks=0, indexed_gaps=0;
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
        force cpu.defer_fetch=0;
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
                // Omit implicit operands and branch displacements. Try
                // (R2), -(R2), (R2)+, @(R2)+ and direct/deferred
                // byte, word and long displacements, plus (R1)[R2].
                if(op>=8 && !(op>='h10 && op<='h15) &&
                   !(op>='h18 && op<='h1f) && op!='h30 && op!='h31 && op!='hfc) begin
                    for(integer mode=4;mode<=15;mode++) if(mode!=5) begin
                        probe={16'h0061,mode[3:0],4'h2,op[7:0]};
                        #1;
                        if(mode==4 && cpu.recognized!==1) indexed_gaps++;
                        else if(cpu.recognized!==1)
                            $fatal(1,"memory specifier %h rejected for %h",probe[15:8],op[7:0]);
                        else memory_checks++;
                    end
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
        $display("IRD1 first memory operand checks %0d accepted, %0d indexed gaps",memory_checks,indexed_gaps);
        if(indexed_gaps>52) $fatal(1,"indexed operand coverage regressed");
        if(unseen) $fatal(1,"%0d decoded instructions lack a subsequent dispatch",unseen);
        if(check_execution) $display("PASS observed subsequent IRD1 for all %0d decoded instructions",accepted);
        $finish;
    end
endmodule
