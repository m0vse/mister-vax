// DC610 section 2.5, pp.93–94: CTRL1 tests the stored architectural
// condition codes. This is distinct from the ALU STATE multiplexer.
reg branch_true_h;
wire branch_nv_h=cc_h[3]^cc_h[1];
always @* begin
    branch_true_h=1'bx;
    case(ir_h)
        8'h12:branch_true_h=!cc_h[2];
        8'h13:branch_true_h=cc_h[2];
        8'h14:branch_true_h=comp_h ? !branch_nv_h : !(cc_h[3]|cc_h[2]);
        8'h15:branch_true_h=comp_h ? branch_nv_h : cc_h[3]|cc_h[2];
        8'h16:if(comp_h) branch_true_h=!(cc_h[2]|branch_nv_h);
        8'h17:if(comp_h) branch_true_h=cc_h[2]|branch_nv_h;
        8'h18:branch_true_h=!cc_h[3];
        8'h19:branch_true_h=cc_h[3];
        8'h1a:branch_true_h=!(cc_h[0]|cc_h[2]);
        8'h1b:branch_true_h=cc_h[0]|cc_h[2];
        8'h1c:branch_true_h=!cc_h[1];
        8'h1d:branch_true_h=cc_h[1];
        8'h1e:branch_true_h=!cc_h[0];
        8'h1f:branch_true_h=cc_h[0];
    endcase
end
