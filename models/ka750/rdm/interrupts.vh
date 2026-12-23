// Included in the pinned 8085 FSM by tools/microcode/rdm_cpu.py.
// Intel 8085A: interrupt priority, EI delay, edge-latched 7.5 and TRAP.
reg ei_pending, rst75_previous, trap_previous, trap_pending;
reg trap_rim_pending, trap_saved_inte;
wire trap_line = int_req && int_is_trap;
wire irq_trap = trap_pending && trap_line;
wire irq75 = r_inte && !r_mask_75 && r_rst75_pending;
wire irq65 = r_inte && !r_mask_65 && rst65_level;
wire irq55 = r_inte && !r_mask_55 && rst55_level;
wire irq_intr = r_inte && int_req && !int_is_trap;
wire irq_take = (fsm_state == S_FETCH_OP || fsm_state == S_HALTED) &&
                (irq_trap || irq75 || irq65 || irq55 || irq_intr);
wire [15:0] irq_vector = irq_trap ? 16'h0024 : irq75 ? 16'h003c :
                         irq65 ? 16'h0034 : irq55 ? 16'h002c : int_vector;
