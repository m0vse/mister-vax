module xb_tb;
    reg clk=0, reset=1, permit=0, load_pc=0, consume=0, ready=0;
    reg [31:0] new_pc, read_data;
    reg [2:0] bytes=4;
    wire [31:0] pc, stream, location, candidate;
    reg fault=0, nxm=0;
    wire request, available, bus_error, no_response;
    ka750_xb xb(.*);

    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task redirect(input [31:0] addr);
        begin
            load_pc=1; new_pc=addr; tick(); load_pc=0;
            if (pc !== addr || available !== 0) $fatal(1,"flush %h",addr);
        end
    endtask
    task respond(input [31:0] addr, value);
        begin
            tick();
            if (request !== 1 || location !== addr) $fatal(1,"fetch %h expected %h",location,addr);
            read_data=value; ready=1; tick(); ready=0;
        end
    endtask

    integer offset;
    reg [63:0] pattern=64'h76543210fedcba98;
    wire [63:0] swapped={pattern[31:0],pattern[63:32]};
    initial begin
        tick(); reset=0;
        redirect('h800); tick();
        if (request !== 0) $fatal(1,"ignored data bus holdoff");
        permit=1; tick();
        redirect('h103);
        repeat(4) begin
            if (request !== 1 || location !== 'h800) $fatal(1,"lost pending fetch");
            tick();
        end
        read_data='hbadbad; ready=1; tick(); ready=0;
        if (available !== 0) $fatal(1,"accepted stale data");
        respond('h100,'h44332211);
        consume=1; tick(); consume=0;
        if (pc !== 'h103 || available !== 0) $fatal(1,"used incomplete longword");
        respond('h104,'h88776655);
        if (available !== 1 || stream !== 'h77665544) $fatal(1,"alignment");
        consume=1; tick(); consume=0;
        respond('h108,'hccbbaa99);
        if (pc !== 'h107 || stream !== 'hbbaa9988) $fatal(1,"refill");
        // Both FIFO selections at all four byte offsets (table 2-32).
        for (offset=0;offset<4;offset=offset+1) begin
            redirect('h200+offset);
            respond('h200,pattern[31:0]); respond('h204,pattern[63:32]);
            if (stream !== pattern[8*offset+:32] || available !== 1) $fatal(1,"XB1");
            consume=1; tick(); consume=0;
            respond('h208,pattern[31:0]);
            if (stream !== swapped[8*offset+:32] || available !== 1)
                $fatal(1,"XB0");
        end
        redirect('hffff_ffff);
        respond('hffff_fffc,'h01000000);
        bytes=2; #1;
        if (available !== 0) $fatal(1,"crossing decode must wait");
        respond(0,'h00000002);
        if (stream[15:0] !== 'h0201 || available !== 1) $fatal(1,"crossing decode");
        consume=1; tick(); consume=0;
        if (pc !== 1) $fatal(1,"PC wrap");
        tick(); ready=1; read_data='h12345678; redirect(1); ready=0;
        respond(0,'haabbccdd);
        if (stream[15:0] !== 'hbbcc) $fatal(1,"reload on simultaneous response");
        // A speculative NXM beyond a ROM cannot trap a valid byte
        // or hold the port hostage after a console PC reload.
        redirect('hf207ff);
        respond('hf207fc,'h41000000);
        tick();
        if(!request || location!=='hf20800) $fatal(1,"speculative ROM boundary");
        fault=1;nxm=1;tick();fault=0;nxm=0;
        bytes=1;#1;
        if(request || !available || bus_error || no_response || stream[7:0]!==8'h41)
            $fatal(1,"speculative fault leaked into first buffer");
        bytes=2;#1;
        if(available || !bus_error || !no_response) $fatal(1,"lost crossing NXM");
        bytes=1;consume=1;tick();consume=0;
        if(available || !bus_error || !no_response) $fatal(1,"lost selected NXM");
        redirect('hf20400);
        respond('hf20400,'h4444);
        if(!available || bus_error || no_response) $fatal(1,"stale NXM");
        tick();fault=1;redirect('h300);fault=0;
        if(request || bus_error) $fatal(1,"redirect retained failed read");
        tick();fault=1;tick();fault=0;
        if(available || !bus_error || no_response) $fatal(1,"non-NXM error");
        $display("PASS XB speculative fault, crossing NXM and redirect recovery");
        $display("PASS XB rotations, delayed responses, redirects, boundary decode and PC wrap");
        $finish;
    end
endmodule
