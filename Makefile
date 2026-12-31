.DEFAULT_GOAL := test
KA750_RTL := $(shell python3 -B tools/machine.py vax-11-750)
ifeq ($(strip $(KA750_RTL)),)
$(error Missing KA750 RTL sources)
endif
.PHONY: test lint
build/control.hex: tests/control_image.py
	mkdir -p build
	python3 -B $< > $@

.PHONY: control_banks
control_banks: build/control.hex
	python3 tools/split_store.py $<

INIT_ROWS ?= build/synthetic.rows
build/synthetic.rows: tests/control_image.py tests/console_image.py tests/power_image.py tests/xb_image.py tests/pushr_image.py tests/string_image.py tests/multiply_image.py tests/divide_image.py tests/decimal_image.py tests/insert_image.py tests/move_string_image.py tests/ipr_image.py tests/mapping_image.py
	mkdir -p build
	python3 -B $< --init > $@

# A separate simulation root observes IRD1 without adding probes to RTL.
coverage = -s native_coverage -DCPU_PATH=$(1) tests/native_coverage.sv

.PHONY: init
init: $(INIT_ROWS)
	mkdir -p build
	: > build/native-coverage.hex
	python3 tools/cmt098.py "$<" > build/init.hex
	python3 tools/split_store.py build/init.hex
	iverilog -g2012 -s init_tb -o build/init $(call coverage,init_tb.engine) $(KA750_RTL) tests/init_tb.sv
	vvp build/init
	iverilog -g2012 -s init_tb -Pinit_tb.CACHED=1 -o build/init_cached $(KA750_RTL) tests/init_tb.sv
	vvp build/init_cached
	iverilog -g2012 -s power_tb -o build/power $(KA750_RTL) tests/power_tb.sv
	vvp build/power
	iverilog -g2012 -s system_tb -o build/system $(call coverage,system_tb.dut.cpu) $(KA750_RTL) tests/system_tb.sv
	vvp build/system
	iverilog -g2012 -s arithmetic_tb -o build/arithmetic $(call coverage,arithmetic_tb.cpu) $(KA750_RTL) tests/arithmetic_tb.sv
	vvp build/arithmetic
	iverilog -g2012 -s mapping_tb -o build/mapping $(call coverage,mapping_tb.cpu) $(KA750_RTL) tests/mapping_tb.sv
	vvp build/mapping
	vvp build/mapping +moval_evict
	iverilog -g2012 -s tb_collision_tb -o build/tb_collision $(KA750_RTL) tests/tb_collision_tb.sv
	for delay in 0 1 2 3 4 5 6 7 8; do vvp build/tb_collision +lat=$$delay || exit 1; done
	for delay in 0 1 2 3 16 17 18 19 64 65 66 67 80 81 82 83; do \
	    for op in +movl +moval; do vvp build/tb_collision +mixed $$op +lat=$$delay || exit 1; done; done
	iverilog -g2012 -s instruction_fault_tb -o build/instruction_fault $(KA750_RTL) tests/instruction_fault_tb.sv
	vvp build/instruction_fault
	vvp build/mapping +modified_spte
	vvp build/mapping +invalid_pte
	vvp build/mapping +pt_invalid
	vvp build/mapping +pt_invalid +read_fault
	vvp build/mapping +pt_invalid +modify_fault
	vvp build/mapping +pt_denied
	vvp build/mapping +pt_denied +read_fault
	vvp build/mapping +pt_denied +modify_fault
	vvp build/mapping +pt_length
	vvp build/mapping +pt_length +read_fault
	vvp build/mapping +pt_length +modify_fault
	vvp build/mapping +xb_invalid
	vvp build/mapping +xb_length
	vvp build/mapping +fetch_invalid
	vvp build/mapping +fetch_jsb
	vvp build/mapping +fetch_cmp
	vvp build/mapping +fetch_bit
	vvp build/mapping +fetch_tst
	vvp build/mapping +fetch_movw
	vvp build/mapping +fetch_movreg
	vvp build/mapping +fetch_bsbw
	vvp build/mapping +ediv_probe
	vvp build/mapping +ediv_denied
	vvp build/mapping +push_flags
	vvp build/mapping +fetch_denied
	vvp build/mapping +read_fault
	vvp build/mapping +second_invalid
	vvp build/mapping +second_length
	vvp build/mapping +pop_invalid
	vvp build/mapping +pop_denied
	vvp build/mapping +modify_fault
	vvp build/mapping +read_fault +length_fault
	vvp build/mapping +modify_fault +length_fault
	vvp build/mapping +p1_length
	vvp build/mapping +read_fault +p1_length
	vvp build/mapping +modify_fault +p1_length
	vvp build/mapping +reserved_va
	vvp build/mapping +read_fault +reserved_va
	vvp build/mapping +modify_fault +reserved_va
	iverilog -g2012 -s queue_tb -o build/queue $(call coverage,queue_tb.cpu) $(KA750_RTL) tests/queue_tb.sv
	vvp build/queue
	iverilog -g2012 -s interlock_tb -o build/iq $(call coverage,interlock_tb.cpu) $(KA750_RTL) tests/interlock_tb.sv
	vvp build/iq
	iverilog -g2012 -s tok_tb -o build/tok models/ka750/ka750_tok.v tests/tok_tb.sv
	vvp build/tok
	iverilog -g2012 -s toy_tb -o build/toy models/ka750/ka750_toy.v tests/toy_tb.sv
	vvp build/toy
	iverilog -g2012 -s rtc_tb -o build/rtc_sim $(KA750_RTL) mister/rtc_seed.sv tests/rtc_tb.sv
	python3 tests/rtc_vectors.py build/rtc_sim
	iverilog -g2012 -s pushr_tb -o build/pushr $(call coverage,pushr_tb.cpu) $(KA750_RTL) tests/pushr_tb.sv
	vvp build/pushr
	iverilog -g2012 -s string_tb -o build/string $(call coverage,string_tb.cpu) $(KA750_RTL) tests/string_tb.sv
	vvp build/string
	iverilog -g2012 -s decimal_tb -o build/decimal $(call coverage,decimal_tb.cpu) $(KA750_RTL) tests/decimal_tb.sv
	vvp build/decimal
	iverilog -g2012 -s decimal_tb -Pdecimal_tb.FP_ARITH=1 -o build/fp_cpu $(KA750_RTL) tests/decimal_tb.sv
	vvp build/fp_cpu
	iverilog -g2012 -s txdb_tb -o build/txdb $(call coverage,txdb_tb.cpu) $(KA750_RTL) tests/txdb_tb.sv
	vvp build/txdb
	python3 -B tests/boot_readback.py
	python3 tools/split_store.py build/walk.hex
	iverilog -g2012 -s boot_device_tb -o build/boot_device $(KA750_RTL) tests/boot_device_tb.sv
	vvp build/boot_device

.PHONY: dd-rom dd-file
.PHONY: dd-init
dd-init: $(INIT_ROWS)
	test -n "$(BOOT_ROM)"
	mkdir -p build
	python3 tools/cmt098.py "$<" > build/init.hex
	python3 tools/split_store.py build/init.hex

dd-file: dd-init
	test -n "$(TAPE)"
	@test -z "$(filter 1,$(VMS_READ) $(VMS_DATE) $(VMS_INPUT) $(VMS_BACKUP) $(VMS_COPY))" || test -n "$(DISK)"
	@set -e; work=$$(mktemp -d /tmp/ka750-dd.XXXXXXXX); \
	trap 'rm -rf "$$work"' EXIT; \
	verilator --binary --timing -j 4 --top-module system_tb --Mdir "$$work" \
	    -Wno-WIDTH -GFULL_ROM=1 -GLOAD_PCS=1 $(KA750_RTL) tests/system_tb.sv; \
	if test "$(VMS_COPY)" = 1; then python3 -c 'import sys; open(sys.argv[1],"xb").truncate(311200*512)' "$$work/du1.img"; fi; \
	"$$work/Vsystem_tb" "+rom=$(BOOT_ROM)" "+tape=$(TAPE)" $(if $(DISK),"+disk=$(DISK)" $(if $(filter 1,$(DIVISOR) $(VMS_READ) $(VMS_DATE) $(VMS_INPUT) $(VMS_BACKUP) $(VMS_COPY)),+divisor) $(if $(filter 1,$(VMS_READ)),+vms_read) $(if $(filter 1,$(VMS_DATE)),+vms_date) $(if $(filter 1,$(VMS_INPUT)),+vms_input) $(if $(filter 1,$(VMS_BACKUP)),+vms_backup) $(if $(filter 1,$(VMS_COPY)),"+scratch=$$work/du1.img"))

dd-rom: dd-init
	iverilog -g2012 -s system_tb -Psystem_tb.FULL_ROM=1 -o build/dd_rom $(KA750_RTL) tests/system_tb.sv
	vvp build/dd_rom "+rom=$(BOOT_ROM)" $(if $(TAPE),"+tape=$(TAPE)")

.PHONY: transport
transport:
	mkdir -p build
	@set -e; for clocks in 3 160; do \
		iverilog -g2012 -s serial_byte_tb -Pserial_byte_tb.FRAME=$$clocks -o build/serial_byte models/ka750/ka750_serial_byte.v tests/serial_byte_tb.sv; \
		vvp build/serial_byte; \
	done
	iverilog -g2012 -s cartridge_tb -o build/cartridge $(KA750_RTL) tests/cartridge_tb.sv
	vvp build/cartridge
	python3 -B tests/transport_vectors.py $(if $(TAPE),"$(TAPE)")
	iverilog -g2012 -s transport_tb -o build/transport $(KA750_RTL) tests/transport_tb.sv
	vvp build/transport

test: control_banks init transport fp-test
	PYTHONPATH=. python3 tools/check_disk_mount.py selftest
	PYTHONPATH=. python3 tests/prom.py
	PYTHONPATH=. python3 tests/di_transcript.py
	iverilog -g2012 -s tx_holding_tb -o build/tx_hold tests/tx_holding_tb.sv models/ka750/ka750_console.v models/ka750/ka750_receiver.v
	vvp build/tx_hold
	iverilog -g2012 -s opcode_tb -o build/opcode $(KA750_RTL) tests/opcode_tb.sv
	vvp build/opcode +coverage
	iverilog -g2012 -s bcd_tb -o build/bcd cpus/ka750/ka750_bcd.v tests/bcd_tb.sv
	vvp build/bcd
	iverilog -g2012 -s rh750_tb -o build/rh750 devices/rh750/ka750_rh750.v models/ka750/ka750_disk.v tests/rh750_tb.sv
	vvp build/rh750
	iverilog -g2012 -s uda_tb -o build/uda $(KA750_RTL) tests/uda_tb.sv
	vvp build/uda
	iverilog -g2012 -s deuna_tb -o build/deuna $(KA750_RTL) tests/deuna_tb.sv
	vvp build/deuna
	iverilog -g2012 -s deuna_loop_tb -o build/deuna_loop $(KA750_RTL) tests/deuna_loop_tb.sv
	vvp build/deuna_loop
	iverilog -g2012 -s deuna_ddr_tb -o build/deuna_ddr mister/deuna*.sv tests/deuna_ddr_tb.sv
	vvp build/deuna_ddr
ifeq ($(shell uname -s),Linux)
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror mister/ka750-tap.c -o build/ka750-tap-test
	build/ka750-tap-test --selftest
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -DKA42_TAP mister/ka750-tap.c -o build/ka42-tap-test
	build/ka42-tap-test --selftest
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror tests/deuna_gro.c -o build/deuna-gro
	build/deuna-gro
endif
	iverilog -g2012 -s deuna_system_tb -o build/deuna_system $(KA750_RTL) tests/deuna_system_tb.sv
	vvp build/deuna_system
	iverilog -g2012 -s media_tb -o build/media $(KA750_RTL) tests/media_tb.sv
	vvp build/media
	iverilog -g2012 -s mscp_tb -o build/mscp $(KA750_RTL) tests/mscp_tb.sv
	vvp build/mscp
	iverilog -g2012 -s ubi_ddram_tb -o build/ubi_ddram $(KA750_RTL) tests/ubi_ddram_tb.sv
	vvp build/ubi_ddram
	iverilog -g2012 -s ubi_map_tb -o build/ubi_map devices/ubi/ka750_ubi_map.v tests/ubi_map_tb.sv
	vvp build/ubi_map
	iverilog -g2012 -s ms750_tb -o build/ms750 devices/ms750/ka750_ms750.v tests/ms750_tb.sv
	vvp build/ms750
	iverilog -g2012 -s ms750_ecc_tb -o build/ms750_ecc devices/ms750/ka750_ms750.v tests/ms750_ecc_tb.sv
	vvp build/ms750_ecc
	iverilog -g2012 -s ms750_array_tb -o build/ms750_array $(KA750_RTL) tests/ms750_array_tb.sv
	vvp build/ms750_array
	iverilog -g2012 -s pcs_tb -o build/pcs cpus/ka750/ka750_pcs.v cpus/ka750/ka750_control.v tests/pcs_tb.sv
	vvp build/pcs
	iverilog -g2012 -s cc_mux_tb -o build/cc_mux cpus/ka750/ka750_cc_mux.v tests/cc_mux_tb.sv
	vvp build/cc_mux
	iverilog -g2012 -s rbs_tb -o build/rbs cpus/ka750/ka750_rbs.v tests/rbs_tb.sv
	vvp build/rbs
	iverilog -g2012 -s maintenance_tb -o build/maintenance models/ka750/ka750_maintenance.v tests/maintenance_tb.sv
	vvp build/maintenance
	iverilog -g2012 -DKA750_RDM -s dcs_path_tb -o build/dcs_path $(KA750_RTL) tests/dcs_path_tb.sv
	vvp build/dcs_path
	iverilog -g2012 -s rdm_cmi_tb -o build/rdm_cmi $(KA750_RTL) tests/rdm_cmi_tb.sv
	vvp build/rdm_cmi
	iverilog -g2012 -s rdm_read_tb -o build/rdm_read devices/rdm/ka750_rdm.v tests/rdm_read_tb.sv
	vvp build/rdm_read
	iverilog -g2012 -s rdm_uart_tb -o build/rdm_uart devices/i8251/ka750_rdm_uart8251.v tests/rdm_uart_tb.sv
	vvp build/rdm_uart
	python3 tools/cmt098.py --board tests/cache_check.rows > build/cache_check.hex
	iverilog -g2012 -s cache_check_tb -o build/cache_check $(KA750_RTL) tests/cache_check_tb.sv
	vvp build/cache_check +branch=$$(awk '/^@0F59 / {print $$2}' build/cache_check.hex)
	iverilog -g2012 -s alk_tb -o build/alk $(KA750_RTL) tests/alk_tb.sv
	vvp build/alk
	iverilog -g2012 -s flags_tb -o build/flags $(KA750_RTL) tests/flags_tb.sv
	vvp build/flags
	iverilog -g2012 -s tu58_tb -o build/tu58 devices/tu58/ka750_tu58.v tests/tu58_tb.sv
	vvp build/tu58
	iverilog -g2012 -s branch_tb -o build/branch cpus/ka750/ka750_branch.v tests/branch_tb.sv
	vvp build/branch
	python3 -B -m unittest discover -s tests
	mkdir -p build
	iverilog -g2012 -s traps_tb -o build/traps cpus/ka750/ka750_traps.v tests/traps_tb.sv
	vvp build/traps
	iverilog -g2012 -s status_tb -o build/status cpus/ka750/ka750_status.v tests/status_tb.sv
	vvp build/status
	iverilog -g2012 -s tb_store_tb -o build/store $(KA750_RTL) tests/tb_store_tb.sv
	vvp build/store
	iverilog -g2012 -s cache_tb -o build/cache cpus/ka750/ka750_cache.v tests/cache_tb.sv
	vvp build/cache
	iverilog -g2012 -s cached_port_tb -o build/cached_port $(KA750_RTL) tests/cached_port_tb.sv
	vvp build/cached_port
	iverilog -g2012 -s m9313_tb -o build/m9313 devices/m9313/ka750_m9313.v tests/m9313_tb.sv
	vvp build/m9313
	iverilog -g2012 -s xb_tb -o build/xb cpus/ka750/ka750_xb.v tests/xb_tb.sv
	vvp build/xb
	iverilog -g2012 -s operand_tb -o build/operand $(KA750_RTL) tests/operand_tb.sv
	vvp build/operand
	iverilog -g2012 -s ddram_tb -o build/ddram $(KA750_RTL) tests/ddram_tb.sv
	vvp build/ddram
	iverilog -g2012 -s ddram_tb -Pddram_tb.CACHED=1 -o build/ddram_cached $(KA750_RTL) tests/ddram_tb.sv
	vvp build/ddram_cached
	iverilog -g2012 -s memory_port_tb -o build/memory models/ka750/ka750_memory_port.v tests/memory_port_tb.sv
	vvp build/memory
	iverilog -g2012 -DKA750_RDM -s control_tb -o build/control cpus/ka750/ka750_control.v tests/control_tb.sv
	vvp build/control

.PHONY: fp-test
fp-test:
	mkdir -p build
	iverilog -g2012 -s fp_carry_tb -o build/fp_carry devices/fp750/ka750_fp_carry.v tests/fp_carry_tb.sv
	vvp build/fp_carry
	iverilog -g2012 -s fp_fraction_tb -o build/fp_fraction devices/fp750/ka750_fp_fraction.v devices/fp750/ka750_fp_carry.v tests/fp_fraction_tb.sv
	vvp build/fp_fraction
	iverilog -g2012 -s fp_coarse_tb -o build/fp_coarse devices/fp750/ka750_fp_coarse.v tests/fp_coarse_tb.sv
	vvp build/fp_coarse
	iverilog -g2012 -s fp_add_tb -o build/fp_add devices/fp750/ka750_fp*.v tests/fp_add_tb.sv
	vvp build/fp_add
	iverilog -g2012 -s fp_muldiv_tb -o build/fp_muldiv devices/fp750/ka750_fp*.v tests/fp_muldiv_tb.sv
	vvp build/fp_muldiv
	iverilog -g2012 -s fp_integer_tb -o build/fp_integer devices/fp750/ka750_fp*.v tests/fp_integer_tb.sv
	vvp build/fp_integer
	iverilog -g2012 -s fp_bus_tb -o build/fp_bus devices/fp750/ka750_fp_bus.v tests/fp_bus_tb.sv
	vvp build/fp_bus
	iverilog -g2012 -s fp_product_tb -o build/fp_product devices/fp750/ka750_fp_product.v tests/fp_product_tb.sv
	vvp build/fp_product
	iverilog -g2012 -s fp_align_tb -o build/fp_align devices/fp750/ka750_fp_align.v tests/fp_align_tb.sv
	vvp build/fp_align
	iverilog -g2012 -s fp_interface_tb -o build/fp_interface devices/fp750/ka750_fp_interface.v tests/fp_interface_tb.sv
	vvp build/fp_interface
	iverilog -g2012 -s fp_clock_tb -o build/fp_clock devices/fp750/ka750_fp_clock.v tests/fp_clock_tb.sv
	vvp build/fp_clock
	iverilog -g2012 -s fp_sequencer_tb -o build/fp_seq devices/fp750/ka750_fp*.v tests/fp_sequencer_tb.sv
	vvp build/fp_seq
	iverilog -g2012 -s fp_control_tb -o build/fp_control devices/fp750/ka750_fp*.v tests/fp_control_tb.sv
	vvp build/fp_control
	python3 tests/fp_prom_image.py build/fp-test/chips
	python3 tools/fp750_proms.py --board build/fp-test/chips build/fp-test
	cd build/fp-test && vvp ../fp_control +prom

lint:
	verilator --lint-only --top-module ka750_fp_control devices/fp750/ka750_fp*.v
	verilator --lint-only --top-module ka750_fp_interface devices/fp750/ka750_fp_interface.v
	verilator --lint-only --top-module ka750_ubi_map devices/ubi/ka750_ubi_map.v
	verilator --lint-only --top-module ka750_system $(KA750_RTL)
	verilator --lint-only --top-module ka750_system "-GWITH_DEUNA=1'b1" $(KA750_RTL)
	verilator --lint-only --top-module ka750_main_memory $(KA750_RTL)
	verilator --lint-only --top-module ka750_ddram models/ka750/ka750_ddram.v
	verilator --lint-only --top-module ka750_cached_port $(KA750_RTL)
	verilator --lint-only --top-module ka750_receiver models/ka750/ka750_receiver.v
	verilator --lint-only --top-module ka750_engine $(KA750_RTL)
	verilator --lint-only --top-module ka750_engine "-GWITH_FP_MULF=1'b1" "-GWITH_FP_ADD=1'b1" "-GWITH_FP_DIV=1'b1" "-GWITH_FP_CVT=1'b1" $(KA750_RTL)
	verilator --lint-only --top-module ka750_flow $(KA750_RTL)
	verilator --lint-only --top-module ka750_cache cpus/ka750/ka750_cache.v
	verilator --lint-only --top-module ka750_literal cpus/ka750/ka750_literal.v
	verilator --lint-only --top-module ka750_control cpus/ka750/ka750_control.v
	verilator --lint-only --top-module ka750_trap_requests cpus/ka750/ka750_traps.v
	verilator --lint-only --top-module ka750_trap_priority cpus/ka750/ka750_traps.v
	verilator --lint-only --top-module ka750_status cpus/ka750/ka750_status.v
	verilator --lint-only --top-module ka750_tb_store cpus/ka750/ka750_tb_store.v

.PHONY: synth
synth:
	mkdir -p build
	python3 -B tools/dense_store.py build/dense.hex
	@set -e; for top in ka750_m9313 ka750_rh750 ka750_fp_control ka750_fp_interface ka750_tok ka750_toy ka750_disk ka750_mscp ka750_uda_port ka750_deuna ka750_media ka750_ubi_dma ka750_ubi_map ka750_ms750 ka750_pcs ka750_trap_requests ka750_trap_priority ka750_status ka750_tb_store ka750_literal ka750_flow ka750_cache ka750_cached_port ka750_xb ka750_operand ka750_ddram ka750_main_memory ka750_tu58 ka750_transport ka750_cartridge ka750_receiver; do \
		echo "Checking $$top"; \
		yosys -Q -p "read_verilog -sv $(KA750_RTL); hierarchy -check -top $$top; synth -top $$top -run begin:fine; check -assert; stat"; \
	done
	yosys -Q -p 'read_verilog -sv -DKA750_IMAGE="build/dense.hex" $(KA750_RTL); hierarchy -check -top ka750_engine; synth -top ka750_engine -run begin:fine; check -assert; stat'
	yosys -Q -p 'read_verilog -sv -DKA750_IMAGE="build/dense.hex" $(KA750_RTL); hierarchy -check -top ka750_engine -chparam WITH_FP_MULF 1 -chparam WITH_FP_ADD 1 -chparam WITH_FP_DIV 1 -chparam WITH_FP_CVT 1; synth -top ka750_engine -run begin:fine; check -assert; stat'
	yosys -Q -p 'read_verilog -sv -DKA750_IMAGE="build/dense.hex" $(KA750_RTL); hierarchy -check -top ka750_system; synth -top ka750_system -run begin:fine; check -assert; stat'

define build_board
	set -e; obj=$$(mktemp -d /tmp/ka750-board.XXXXXXXX); \
	verilator --binary $(1) --timing -j 4 --top-module mister_tb --Mdir "$$obj" -Wno-PINMISSING -Wno-WIDTH -Ibuild/template tests/mister_tb.sv $(KA750_RTL) mister/*.sv; \
	bin=$$(mktemp build/board-test/run.XXXXXXXX); \
	cp "$$obj/Vmister_tb" "$$bin"; chmod +x "$$bin"; mv "$$bin" build/board-test/$(2)
endef

# Use the same emu ports as the board project. No DEC media in CI.
.PHONY: dual-disk-test mister-test
dual-disk-test:
	python3 tests/dual_disk.py

mister-test: build/synthetic.rows dual-disk-test
	sh tests/launcher.sh
	python3 -I tests/autonet.py
	python3 -I tests/paste.py
	mkdir -p build/board-test
	python3 -B tests/boot_gap.py > build/board-test/gap.rows
	python3 -B tests/restart_image.py > build/board-test/restart.rows
	cat $< build/board-test/gap.rows build/board-test/restart.rows | python3 tools/cmt098.py - > build/board-test/store.hex
	python3 tools/split_store.py build/board-test/store.hex
	python3 mister/font.py build/board-test/glyph.hex
	python3 mister/panel.py build/board-test/panel.hex
	iverilog -g2012 -s tape_label_tb -o build/board-test/label mister/tape_label.sv tests/tape_label_tb.sv
	vvp build/board-test/label
	iverilog -g2012 -s fault_report_tb -o build/board-test/report tests/fault_report_tb.sv models/ka750/ka750_console.v models/ka750/ka750_receiver.v mister/fault_report.sv
	cd build/board-test && vvp report
	iverilog -g2012 -s keyboard_tb -o build/board-test/keyboard mister/keyboard.sv tests/keyboard_tb.sv
	cd build/board-test && vvp keyboard
	iverilog -g2012 -s panel_tb -o build/board-test/panel mister/front_panel.sv tests/panel_tb.sv
	cd build/board-test && vvp panel
	iverilog -g2012 -s paper_tb -o build/board-test/paper mister/paper_console.sv mister/front_panel.sv models/ka750/ka750_receiver.v tests/paper_tb.sv
	cd build/board-test && vvp paper
	python3 -c 'for i in range(128): print("%016x" % (i*0x102030405060708 if i%32 else 0x005507d00000+(0x4444,0x4442,0x4455,0x4353)[i//32]))' > build/board-test/dd.hex
	$(call build_board,,run-board)
	cd build/board-test && ./run-board && ./run-board +empty && ./run-board +ram14 +rtc && ./run-board +accs && ./run-board +flags && ./run-board +auto && ./run-board +reboot
	cd build/board-test && ./run-board +stress
	cd build/board-test && ./run-board +keyboard && ./run-board +keyboard +reboot && ./run-board +mba && ./run-board +warm && ./run-board +rh && ./run-board +rb
	python3 tools/check_fp_store.py build/board-test/store.hex
	$(call build_board,-DKA750_FP_ARITH=1 -DKA750_DEUNA=1,run-fp)
	cd build/board-test && for slot in 0 1 2 3; do ./run-fp +named=$$slot || exit 1; done
	cd build/board-test && python3 -c 'open("synthetic.iso","wb").write(bytes(2048))' && ./run-fp +direct +iso +disk=synthetic.iso
	cd build/board-test && ./run-fp +direct && ./run-fp +direct +dbboot && ./run-fp +cold +auto +direct && ./run-fp +auto +direct +dbboot
	cd build/board-test && ./run-fp +xevector && ./run-fp +nettest && ./run-fp +accs && ./run-fp +accs +nofp && ./run-fp +fp && ./run-fp +flags && ./run-fp +mba
	cd build/board-test && ./run-fp +stress && ./run-fp +stress +nofp && ./run-fp +slow +direct && ./run-fp +slow +nettest

.PHONY: panel-preview
panel-preview:
	mkdir -p build/preview
	python3 mister/font.py build/preview/glyph.hex
	python3 mister/panel.py build/preview/panel.hex
	iverilog -g2012 -s panel_preview -o build/preview/panel_preview tests/panel_preview.sv mister/paper_console.sv mister/front_panel.sv models/ka750/ka750_receiver.v
	cd build/preview && vvp panel_preview && vvp panel_preview +wide
	python3 tools/panel_preview.py

# Run only on Linux. Keep the board process outside the isolated TAP namespace.
.PHONY: tap-test
tap-test:
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -DKA750_TAP_TEST mister/ka750-tap.c -o build/board-test/testtap
	sudo -n unshare --net python3 -I tests/deuna_tap.py build/board-test/testtap --macvlan
	cd build/board-test && python3 -I ../../tests/deuna_exchange.py ./run-fp sudo -n unshare --net python3 -I ../../tests/deuna_tap.py ./testtap --stdio

# Private KC750 regression, using only the inputs from a prepared board.
.PHONY: rdm-test
rdm-test:
	test -f "$(RDM_BOARD)/RDM.mem"
	@set -e; obj=$$(mktemp -d /tmp/ka750-rdm.XXXXXXXX); \
	case "$(ECKAA_TAPE)" in /*) tape="$(ECKAA_TAPE)" ;; *) tape="$$PWD/$(ECKAA_TAPE)" ;; esac; \
	for top in rdm_console_tb mister_tb; do \
	    verilator --binary --timing -j 4 --top-module $$top --Mdir "$$obj" \
	        -Wno-PINMISSING -Wno-WIDTH -DKA750_RDM -DKA750_FP_ARITH=1 -DKA750_DEUNA=1 -Ibuild/template \
	        tests/$$top.sv $(KA750_RTL) mister/*.sv \
	        "$(RDM_BOARD)"/rtl/ka750/i8085*.v; \
	    (cd "$(RDM_BOARD)" && "$$obj/V$$top" +rdm); \
	    if [ "$$top" = mister_tb ]; then \
	        (cd "$(RDM_BOARD)" && "$$obj/V$$top" +dd +named=0); \
	    fi; \
	    if [ "$$top" = mister_tb ] && [ -n "$(ECKAL_TAPE)" ]; then \
	        (cd "$(RDM_BOARD)" && "$$obj/V$$top" +rdm +eckal $(if $(filter 8,$(RDM_RAM_MB)),+ram8) "+tape=$(abspath $(ECKAL_TAPE))"); \
	    fi; \
	    if [ "$$top" = mister_tb ] && [ -n "$(ECKAA_TAPE)" ]; then \
	        (cd "$(RDM_BOARD)" && "$$obj/V$$top" +rdm +eckaa $(if $(filter 8,$(RDM_RAM_MB)),+ram8) $(if $(filter 1,$(FULL_DI)),+full_di) $(if $(filter 1,$(DPM_SURVEY)),+dpm_survey) "+tape=$$tape"); \
	    fi; \
	done

.PHONY: ka42a ka42a-verify ka42a-allocate ka42a-test
.PHONY: vax-11-750 vaxstation-3100-m30 vaxstation-3100-m30-powerup
vax-11-750: test
vaxstation-3100-m30: ka42a
vaxstation-3100-m30-powerup: ka42a-powerup

.PHONY: cvax-cpu-test vaxstation-3100-m30-mmu-test vaxstation-3100-m30-lan-test
.PHONY: vaxstation-3100-m30-fp-test
vaxstation-3100-m30-fp-test: CVAX_LAN_TEST = 1
vaxstation-3100-m30-fp-test: CVAX_LOG = build/cvax/fp.log
vaxstation-3100-m30-fp-test: ka42a-powerup
vaxstation-3100-m30-lan-test: CVAX_NO_CFPA = 1
vaxstation-3100-m30-lan-test: CVAX_LAN_TEST = 1
vaxstation-3100-m30-lan-test: ka42a-powerup
cvax-cpu-test: cvax-seq-test ka42a-test cvax-reference-test

SIMH_VAX ?= vax
.PHONY: cvax-simh-test
cvax-simh-test: ka42a-verify
	mkdir -p build/cvax
	python3 tools/cvax_fp_vectors.py "$(SIMH_VAX)" >build/cvax/simh.vec
	iverilog -g2012 -s cvax_instruction_tb -o build/cvax/simh_tb $(KA42A_RTL) tests/cvax_instruction_tb.v
	vvp build/cvax/simh_tb +simh_vectors

.PHONY: cvax-reference-test
cvax-reference-test: ka42a-verify build/synthetic.rows
	mkdir -p build/cvax
	python3 tools/cmt098.py build/synthetic.rows >build/cvax/reference.hex
	python3 tools/split_store.py build/cvax/reference.hex
	iverilog -g2012 -s arithmetic_tb -Parithmetic_tb.IMAGE='"build/cvax/reference.hex"' -o build/cvax/reference $(KA750_RTL) tests/arithmetic_tb.sv
	vvp build/cvax/reference +vax_vectors >build/cvax/reference.log || { tail build/cvax/reference.log; exit 1; }
	grep '^VAXVECTOR ' build/cvax/reference.log >build/cvax/reference.vec
	iverilog -g2012 -s cvax_reference_tb -o build/cvax/reference_tb $(KA42A_RTL) tests/cvax_reference_tb.sv
	vvp build/cvax/reference_tb
	iverilog -g2012 -s fp_add_tb -o build/cvax/ref_add devices/fp750/ka750_fp*.v tests/fp_add_tb.sv
	iverilog -g2012 -s fp_muldiv_tb -o build/cvax/ref_muldiv devices/fp750/ka750_fp*.v tests/fp_muldiv_tb.sv
	vvp build/cvax/ref_add +vax_vectors >build/cvax/pairs.log
	vvp build/cvax/ref_muldiv +vax_vectors >>build/cvax/pairs.log
	grep '^FPPAIR ' build/cvax/pairs.log >build/cvax/pairs.vec
	iverilog -g2012 -s cvax_cfpa_tb -o build/cvax/ref_cfpa cpus/cvax/cvax_cfpa.v tests/cvax_cfpa_tb.v
	vvp build/cvax/ref_cfpa +fp_pairs
	iverilog -g2012 -s decimal_tb -Pdecimal_tb.IMAGE='"build/cvax/reference.hex"' -o build/cvax/ref_decimal $(KA750_RTL) tests/decimal_tb.sv
	vvp build/cvax/ref_decimal +vax_vectors >build/cvax/decimal.log || { tail build/cvax/decimal.log; exit 1; }
	grep '^FPVECTOR ' build/cvax/decimal.log >build/cvax/decimal.vec
	iverilog -g2012 -s cvax_fp_reference_tb -o build/cvax/ref_fp $(KA42A_RTL) tests/cvax_fp_reference_tb.sv
	vvp build/cvax/ref_fp

vaxstation-3100-m30-mmu-test: CVAX_MMU_TEST = 1
vaxstation-3100-m30-mmu-test: ka42a-powerup

ka42a:
	python3 -B tools/microcode.py --model vaxstation-3100-m30

ka42a-verify:
	python3 -B tools/microcode.py --model vaxstation-3100-m30 --verify-only

ka42a-allocate:
	python3 -B tools/microcode.py --model vaxstation-3100-m30 --allocate-only

ka42a-test: ka42a-verify
	iverilog -g2012 -s cvax_clock_tb -o build/cvax/clock_tb $(KA42A_RTL) tests/cvax_clock_tb.v
	vvp build/cvax/clock_tb
	iverilog -g2012 -s cvax_store_tb -o build/cvax/store_tb cpus/cvax/cvax_store.v tests/cvax_store_tb.v
	vvp build/cvax/store_tb
	iverilog -g2012 -s cvax_instruction_tb -o build/cvax/instruction_tb $(KA42A_RTL) tests/cvax_instruction_tb.v
	vvp build/cvax/instruction_tb
	iverilog -g2012 -s cvax_queue_tb -o build/cvax/queue_tb $(KA42A_RTL) tests/cvax_queue_tb.v
	vvp build/cvax/queue_tb

.PHONY: ka42a-synth
ka42a-synth: ka42a-verify
	yosys -Q -p 'read_verilog cpus/cvax/cvax_store.v; synth_intel_alm -family cyclonev -top cvax_store -run begin:map_luts; check -assert; stat'

KA42A_RTL = $(shell python3 -B tools/machine.py vaxstation-3100-m30)
.PHONY: cvax-seq-test ka42a-powerup
.PHONY: ka42a-mister-test
ka42a-mister-test:
	@set -e; stage=$$(KA42_SPX="$(KA42_SPX)" KA42_GPX="$(KA42_GPX)" sh mister/ka42/prepare.sh "$(MISTER_TEMPLATE)"); \
	obj=$$(mktemp -d /tmp/ka42-test.XXXXXXXX); \
	trap 'rm -rf "$$obj"' EXIT; \
	cp tests/ka42_media.cpp "$$obj/"; cd "$$stage"; \
	build_board_tb() { \
	    verilator --Mdir "$$obj" --binary --timing -j 4 -Wno-fatal -Wno-PINMISSING "$$@" \
	        --top-module ka42_machine_tb rtl/*.v ka42_*.sv deuna_*.sv ../../tests/ka42_machine_tb.sv "$$obj/ka42_media.cpp"; \
	}; \
	if [ "$(KA42_SPX)" = 1 ]; then \
	    build_board_tb "-GSCREEN=1'b1" -DKA42_SPX_VIDEO -DKA42_SPX_DDR; \
	    "$$obj/Vka42_machine_tb" +spx_smoke; \
	    exit 0; \
	fi; \
	if [ "$(KA42_SCREEN_TEST)" = 1 ] || [ "$(KA42_GPX)" = 1 ]; then \
	    build_board_tb "-GSCREEN=1'b1" $(if $(filter 1,$(KA42_GPX)),-DKA42_GPX); \
	    if [ "$(KA42_GPX)" = 1 ]; then "$$obj/Vka42_machine_tb" +gpx_smoke; fi; \
	    if [ "$(KA42_SCREEN_TEST)" = 1 ]; then "$$obj/Vka42_machine_tb"; fi; \
	    echo "Screen captures in $$stage"; \
	    exit 0; \
	fi; \
	build_board_tb; \
	if [ "$(KA42_MEMORY_TEST)" = 1 ]; then \
	    for mb in 4 8 12 16 20 24 32; do "$$obj/Vka42_machine_tb" +ram_mb=$$mb; done; \
	    exit 0; \
	fi; \
	if [ "$(KA42_DZ_TEST)" = 1 ]; then \
	    "$$obj/Vka42_machine_tb" +dz_test; \
	    build_board_tb "-GLOCAL_CONSOLE=1'b1"; \
	    "$$obj/Vka42_machine_tb" +dz_test; \
	    exit 0; \
	fi; \
	"$$obj/Vka42_machine_tb" +primary_test; \
	"$$obj/Vka42_machine_tb" +primary_test +secondary_test; \
	"$$obj/Vka42_machine_tb" $(if $(KA42_MONO_TEST),+mono_test) $(if $(KA42_SCSI_B_TEST),+scb_test) $(if $(KA42_INTERVAL_TEST),+interval_test) $(if $(KA42_NVR),"+nvr=$(abspath $(KA42_NVR))") $(if $(CVAX_HDD),"+hdd=$(if $(filter /%,$(CVAX_HDD)),,../../)$(CVAX_HDD)")

cvax-seq-test:
	mkdir -p build/cvax
	iverilog -g2012 -s ka42_spx_tb -o build/cvax/spx_tb devices/spx/*.v tests/ka42_spx_tb.sv
	vvp build/cvax/spx_tb
	iverilog -g2012 -DKA42_SPX_VIDEO -s ka42_spx_board_tb -o build/cvax/spx_board_tb $(KA42A_RTL) tests/ka42_spx_board_tb.sv
	vvp build/cvax/spx_board_tb
	iverilog -g2012 -s spx_timing_tb -o build/cvax/spx_timing_tb devices/spx/spx_timing.v tests/spx_timing_tb.sv
	vvp build/cvax/spx_timing_tb
	iverilog -g2012 -DKA42_GPX -s deuna_ddr_tb -o build/cvax/gpx_mailbox mister/deuna*.sv tests/deuna_ddr_tb.sv
	vvp build/cvax/gpx_mailbox
	verilator --lint-only -Wall --top-module ka42_spx_board devices/spx/*.v
	iverilog -g2012 -s ka42_gpx_tb -o build/cvax/gpx_tb devices/gpx/*.v devices/ka42_cursor/ka42_cursor.v tests/ka42_gpx_tb.sv
	vvp build/cvax/gpx_tb
	iverilog -g2012 -DKA42_GPX -s ka42_gpx_tb -o build/cvax/gpx_ddr_tb devices/gpx/*.v devices/ka42_cursor/ka42_cursor.v tests/ka42_gpx_tb.sv
	vvp build/cvax/gpx_ddr_tb
	iverilog -g2012 -s ka42_gpx_video_tb -o build/cvax/gpx_video_tb mister/ka42/ka42_gpx_*.sv tests/ka42_gpx_video_tb.sv
	vvp build/cvax/gpx_video_tb
	iverilog -g2012 -s ka42_gpx_video_tb -Pka42_gpx_video_tb.LATENCY=22 -o build/cvax/gpx_slow_tb mister/ka42/ka42_gpx_*.sv tests/ka42_gpx_video_tb.sv
	vvp build/cvax/gpx_slow_tb
	iverilog -g2012 -s ka42_gpx_video_tb -Pka42_gpx_video_tb.PERIODIC=1 -o build/cvax/gpx_cpu_tb mister/ka42/ka42_gpx_*.sv tests/ka42_gpx_video_tb.sv
	vvp build/cvax/gpx_cpu_tb
	iverilog -g2012 -s gpx_pack_tb -o build/cvax/pack_tb devices/gpx/gpx_*.v tests/gpx_pack_tb.sv
	vvp build/cvax/pack_tb
	iverilog -g2012 -s ka42_gpx_fetch_tb -o build/cvax/gpx_fetch_tb mister/ka42/ka42_gpx_fetch.sv tests/ka42_gpx_fetch_tb.sv
	vvp build/cvax/gpx_fetch_tb
	verilator --lint-only -Wall --top-module ka42_gpx devices/gpx/*.v devices/ka42_cursor/ka42_cursor.v
	verilator --lint-only -Wall --top-module ka42_gpx_fetch mister/ka42/ka42_gpx_fetch.sv
	iverilog -g2012 -s cvax_useq_tb -o build/cvax/useq_tb cpus/cvax/cvax_useq.v tests/cvax_useq_tb.v
	vvp build/cvax/useq_tb
	iverilog -g2012 -s cvax_ibox_tb -o build/cvax/ibox_tb cpus/cvax/cvax_ibox.v tests/cvax_ibox_tb.v
	vvp build/cvax/ibox_tb
	iverilog -g2012 -s cvax_opcode_tb -o build/cvax/opcode_tb cpus/cvax/cvax_ibox.v tests/cvax_opcode_tb.sv
	vvp build/cvax/opcode_tb
	iverilog -g2012 -s cvax_cfpa_tb -o build/cvax/cfpa_tb cpus/cvax/cvax_cfpa.v tests/cvax_cfpa_tb.v
	vvp build/cvax/cfpa_tb
	iverilog -g2012 -s ka42_dz_tb -o build/cvax/dz_tb devices/dz/ka42_dz.v tests/ka42_dz_tb.v
	vvp build/cvax/dz_tb
	iverilog -g2012 -s ka42_watch_tb -o build/cvax/watch_tb devices/watch/ka42_watch.v tests/ka42_watch_tb.v
	vvp build/cvax/watch_tb
	iverilog -g2012 -s ka42_rtc_tb -o build/cvax/rtc_tb mister/ka42/ka42_rtc.sv tests/ka42_rtc_tb.sv
	vvp build/cvax/rtc_tb
	iverilog -g2012 -s ka42_nvram_tb -o build/cvax/nvram_tb mister/ka42/ka42_nvram.sv tests/ka42_nvram_tb.sv
	vvp build/cvax/nvram_tb
	iverilog -g2012 -s ka42_autoboot_tb -o build/cvax/autoboot_tb mister/ka42/ka42_autoboot.sv tests/ka42_autoboot_tb.sv
	vvp build/cvax/autoboot_tb
	iverilog -g2012 -s lk201_tb -o build/cvax/lk201_tb devices/lk201/lk201.v tests/lk201_tb.v
	vvp build/cvax/lk201_tb
	iverilog -g2012 -s ka42_nar_tb -o build/cvax/nar_tb devices/nar/ka42_nar.v tests/ka42_nar_tb.v
	vvp build/cvax/nar_tb
	iverilog -g2012 -s ka42_lance_tb -o build/cvax/lance_tb devices/lance/ka42_lance.v tests/ka42_lance_tb.v
	vvp build/cvax/lance_tb
	iverilog -g2012 -s ka42_mono_tb -o build/cvax/mono_tb $(KA42A_RTL) tests/ka42_mono_tb.sv
	vvp build/cvax/mono_tb
	iverilog -g2012 -s ka42_inputs_tb -o build/cvax/inputs_tb $(KA42A_RTL) mister/ka42/ka42_keys.sv tests/ka42_inputs_tb.sv
	vvp build/cvax/inputs_tb
	iverilog -g2012 -s ka42_scanout_tb -o build/cvax/scanout_tb mister/ka42/ka42_mono.sv tests/ka42_scanout_tb.sv
	vvp build/cvax/scanout_tb
	iverilog -g2012 -s ka42_scsi_tb -o build/cvax/scsi_tb $(KA42A_RTL) tests/ka42_scsi_tb.v
	vvp build/cvax/scsi_tb
	iverilog -g2012 -s ka42_media_tb -o build/cvax/media_tb mister/ka42/ka42_media.sv tests/ka42_media_tb.sv
	vvp build/cvax/media_tb
	iverilog -g2012 -s cvax_cache_tb -o build/cvax/primary_tb cpus/cvax/cvax_cache.v tests/cvax_cache_tb.sv
	vvp build/cvax/primary_tb
	iverilog -g2012 -s ka42_cache_tb -o build/cvax/cache_diag_tb devices/ka42_cache/ka42_cache.v tests/ka42_cache_tb.v
	vvp build/cvax/cache_diag_tb
	iverilog -g2012 -s ka42_ram_cache_tb -o build/cvax/ram_cache_tb mister/ka42/ka42_ram_cache.sv mister/ka42/ka42_ddr.sv tests/ka42_ram_cache_tb.sv
	vvp build/cvax/ram_cache_tb
	iverilog -g2012 -s ka42_uart_rx_tb -o build/cvax/uart_rx_tb models/ka750/ka750_receiver.v mister/ka42/ka42_uart_rx.sv tests/ka42_uart_rx_tb.sv
	vvp build/cvax/uart_rx_tb
	iverilog -g2012 -s ka42_timebase_tb -o build/cvax/timebase_tb mister/ka42/ka42_timebase.sv tests/ka42_timebase_tb.sv
	vvp build/cvax/timebase_tb
	python3 -B mister/font.py build/cvax/glyph.hex
	iverilog -g2012 -s ka42_terminal_tb -o build/cvax/terminal_tb models/ka750/ka750_receiver.v mister/ka42/ka42_terminal.sv tests/ka42_terminal_tb.sv
	cd build/cvax && vvp terminal_tb
	@set -e; obj=$$(mktemp -d /tmp/ka42-file.XXXXXXXX); \
	trap 'rm -rf "$$obj"' EXIT; \
	$(CXX) tests/ka42_media.cpp tests/ka42_file_test.cpp -o "$$obj/test"; \
	dd if=/dev/zero of="$$obj/disk" bs=512 count=2 2>/dev/null; \
	"$$obj/test" "$$obj/disk" write; "$$obj/test" "$$obj/disk" read; \
	"$$obj/test" "$$obj/disk" alias "$$obj/disk"; \
	dd if=/dev/zero of="$$obj/second" bs=512 count=2 2>/dev/null; \
	"$$obj/test" "$$obj/disk" dual "$$obj/second"; "$$obj/test" "$$obj/disk" read; \
	echo "PASS DKA0 and DKA100 isolation, sector persistence and partial sector abort"
	verilator --lint-only -Wall --top-module cvax_powerup $(KA42A_RTL)
	verilator --lint-only -Wall --top-module ka42a_io $(KA42A_RTL)

.PHONY: vaxstation-3100-m30-login-test
vaxstation-3100-m30-login-test: CVAX_STEPS = 12000000000
vaxstation-3100-m30-login-test: CVAX_LOGIN = 1
vaxstation-3100-m30-login-test: CVAX_SERIAL = 1
vaxstation-3100-m30-login-test: CVAX_LOG = build/cvax/login.log
vaxstation-3100-m30-login-test: CVAX_SERIAL_PATH = build/cvax/login.txt
vaxstation-3100-m30-login-test: ka42a-powerup

.PHONY: vaxstation-3100-m30-persistence-test
vaxstation-3100-m30-persistence-test:
	@set -e; dir=$$(mktemp -d /tmp/ka42-disk.XXXXXXXX); \
	trap 'rm -rf "$$dir"' EXIT; \
	test -f "$(CVAX_HDD)" && cp "$(CVAX_HDD)" "$$dir/test.img" || exit 1; \
	for phase in write_test readback_test; do \
	    "$(MAKE)" vaxstation-3100-m30-single-test CVAX_HDD="$$dir/test.img" \
	        CVAX_PHASE="$$phase" CVAX_LOG="build/cvax/$$phase.log" \
	        CVAX_SERIAL_PATH="build/cvax/$$phase.txt"; \
	done

# Run shutdown commands on independent writable copies. The optional
# autoboot case requires a guest that requests boot rather than halt.
KA42_RESTART_TESTS = vaxstation-3100-m30-halt-test vaxstation-3100-m30-reboot-test vaxstation-3100-m30-autoboot-test
.PHONY: $(KA42_RESTART_TESTS)
$(KA42_RESTART_TESTS):
	@set -e; test -f "$(CVAX_HDD)" || { echo "Set CVAX_HDD to the installed disk"; exit 1; }; \
	dir=$$(mktemp -d /tmp/ka42-restart.XXXXXXXX); \
	trap 'rm -rf "$$dir"' EXIT; \
	cp "$(CVAX_HDD)" "$$dir/test.img"; \
	phase="$(patsubst %-test,%,$(patsubst vaxstation-3100-m30-%,%,$@))"; \
	"$(MAKE)" vaxstation-3100-m30-single-test CVAX_HDD="$$dir/test.img" \
	    CVAX_PHASE="$${phase}_test" CVAX_STEPS=2500000000 \
	    CVAX_LOG="build/cvax/$$phase.log" CVAX_SERIAL_PATH="build/cvax/$$phase.txt"

.PHONY: vaxstation-3100-m30-single-test
vaxstation-3100-m30-single-test: CVAX_STEPS = 1430000000
vaxstation-3100-m30-single-test: CVAX_SINGLE = 1
vaxstation-3100-m30-single-test: CVAX_SERIAL = 1
vaxstation-3100-m30-single-test: CVAX_LOG = build/cvax/single.log
vaxstation-3100-m30-single-test: CVAX_SERIAL_PATH = build/cvax/single.txt
vaxstation-3100-m30-single-test: ka42a-powerup

.PHONY: vaxstation-3100-m30-installer-test
vaxstation-3100-m30-installer-test: CVAX_STEPS = 1130000000
vaxstation-3100-m30-installer-test: CVAX_INSTALLER = 1
vaxstation-3100-m30-installer-test: CVAX_LOG = build/cvax/installer.log
vaxstation-3100-m30-installer-test: CVAX_SERIAL_PATH = build/cvax/installer-console.txt
vaxstation-3100-m30-installer-test: CVAX_SERIAL = 1
vaxstation-3100-m30-installer-test: CVAX_SERIAL_TEST = 1
vaxstation-3100-m30-installer-test: CVAX_DISK = build/ka42a/ka42.fs
vaxstation-3100-m30-installer-test: ka42a-powerup

# Private VAX/VMS 5.5-2 installation image. No disk or console writes
# beyond the initial B DKA0 command. The prompt follows native SCSI I/O.
.PHONY: vaxstation-3100-m30-vms-test
vaxstation-3100-m30-vms-test: CVAX_STEPS = 760000000
vaxstation-3100-m30-vms-test: CVAX_LOG = build/cvax/vms.log
vaxstation-3100-m30-vms-test: CVAX_SERIAL_PATH = build/cvax/vms.txt
vaxstation-3100-m30-vms-test: CVAX_SERIAL = 1
vaxstation-3100-m30-vms-test: $(if $(CVAX_RO_DISK),ka42a-powerup)
	@test -n "$(CVAX_RO_DISK)" || { echo "Set CVAX_RO_DISK to the VAX/VMS 5.5-2 image"; exit 1; }
	grep -aqF 'VAX/VMS Version V5.5-2' "$(CVAX_SERIAL_PATH)"
	grep -aqF 'PLEASE ENTER DATE AND TIME' "$(CVAX_SERIAL_PATH)"
	grep -aqF 'unsupported=0 bus_wait=0' "$(CVAX_LOG)"
	@echo "PASS VAX/VMS 5.5-2 reached the date and time prompt on DKA0"

.PHONY: vaxstation-3100-m30-serial-test
vaxstation-3100-m30-serial-test: CVAX_STEPS = 760000000
vaxstation-3100-m30-serial-test: CVAX_SERIAL = 1
vaxstation-3100-m30-serial-test: CVAX_SERIAL_TEST = 1
vaxstation-3100-m30-serial-test: CVAX_DISK = build/ka42a/ka42.fs
vaxstation-3100-m30-serial-test: CVAX_LOG = build/cvax/serial.log
vaxstation-3100-m30-serial-test: ka42a-powerup

.PHONY: vaxstation-3100-m30-kernel-test
vaxstation-3100-m30-kernel-test: CVAX_STEPS = 680000000
vaxstation-3100-m30-kernel-test: CVAX_FRAME = 1
vaxstation-3100-m30-kernel-test: CVAX_KERNEL = 1
vaxstation-3100-m30-kernel-test: CVAX_DISK = build/ka42a/ka42.fs
vaxstation-3100-m30-kernel-test: CVAX_LOG = build/cvax/kernel.log
vaxstation-3100-m30-kernel-test: ka42a-powerup

.PHONY: vaxstation-3100-m30-loader-test
vaxstation-3100-m30-loader-test: CVAX_STEPS = 520000000
vaxstation-3100-m30-loader-test: CVAX_FRAME = 1
vaxstation-3100-m30-loader-test: CVAX_LOADER = 1
vaxstation-3100-m30-loader-test: CVAX_DISK = build/ka42a/ka42.fs
vaxstation-3100-m30-loader-test: CVAX_LOG = build/cvax/loader.log
vaxstation-3100-m30-loader-test: ka42a-powerup

.PHONY: vaxstation-3100-m30-console-test
vaxstation-3100-m30-console-test: CVAX_STEPS = 490000000
vaxstation-3100-m30-console-test: CVAX_FRAME = 1
vaxstation-3100-m30-console-test: CVAX_MENU = 1
vaxstation-3100-m30-console-test: CVAX_KEYS = 1
vaxstation-3100-m30-console-test: CVAX_LOG = build/cvax/console.log
vaxstation-3100-m30-console-test: ka42a-powerup

.PHONY: vaxstation-3100-m30-menu-test
vaxstation-3100-m30-menu-test: CVAX_STEPS = 480000000
vaxstation-3100-m30-menu-test: CVAX_FRAME = 1
vaxstation-3100-m30-menu-test: CVAX_MENU = 1
vaxstation-3100-m30-menu-test: CVAX_LOG = build/cvax/menu.log
vaxstation-3100-m30-menu-test: ka42a-powerup

CVAX_LOG = build/cvax/$(if $(CVAX_LAN_TEST),lan,$(if $(CVAX_MMU_TEST),mmu,powerup)).log
.PHONY: vaxstation-3100-m30-gpx-test
vaxstation-3100-m30-gpx-test: CVAX_GPX = 1
vaxstation-3100-m30-gpx-test: CVAX_RZRZ = 1
vaxstation-3100-m30-gpx-test: CVAX_SERIAL = 1
vaxstation-3100-m30-gpx-test: CVAX_SERIAL_PATH = build/cvax/gpx.txt
vaxstation-3100-m30-gpx-test: CVAX_LOG = build/cvax/gpx.log
vaxstation-3100-m30-gpx-test: CVAX_STEPS = 2000000000
vaxstation-3100-m30-gpx-test: ka42a-powerup

.PHONY: vaxstation-3100-m30-spx-test
vaxstation-3100-m30-spx-test: CVAX_SPX = 1
vaxstation-3100-m30-spx-test: CVAX_RZRZ = 1
vaxstation-3100-m30-spx-test: CVAX_SERIAL = 1
vaxstation-3100-m30-spx-test: CVAX_SERIAL_PATH = build/cvax/spx.txt
vaxstation-3100-m30-spx-test: CVAX_LOG = build/cvax/spx.log
vaxstation-3100-m30-spx-test: CVAX_STEPS = 2000000000
vaxstation-3100-m30-spx-test: ka42a-powerup

ka42a-powerup: ka42a-test cvax-seq-test
	$(if $(CVAX_SPX),python3 -B tools/check_ka42a.py --spx)
	$(if $(CVAX_GPX),python3 -B tools/check_ka42a.py --gpx)
	python3 -B tools/check_ka42a.py
	$(if $(or $(CVAX_RZRZ),$(CVAX_DISK),$(CVAX_HDD),$(CVAX_RO_DISK)),python3 -B tools/check_ka42a.py --rzrz)
	$(if $(or $(CVAX_LOADER),$(CVAX_KERNEL),$(CVAX_SERIAL_TEST)),python3 -B tools/check_ka42a.py --bootfs)
	@set -e; obj=$$(mktemp -d /tmp/cvax-powerup.XXXXXXXX); \
	trap 'rm -rf "$$obj"' EXIT; \
	cp tests/ka42_media.cpp "$$obj/ka42_media.cpp"; \
	verilator --binary --timing -j 4 --top-module cvax_powerup_tb $(if $(CVAX_GPX),-GGPX=1) $(if $(CVAX_SPX),-GSPX=1) $(if $(CVAX_RAM_MB),-GRAM_MB=$(CVAX_RAM_MB)) $(if $(CVAX_NO_CFPA),-GCFPA=0) $(if $(CVAX_SERIAL),-GSERIAL_CONSOLE=1) $(if $(CVAX_KEYBOARD),-GKEYBOARD=1) --Mdir "$$obj" \
	    tests/cvax_powerup_tb.v "$$obj/ka42_media.cpp" $(KA42A_RTL); \
	"$$obj/Vcvax_powerup_tb" $(if $(or $(CVAX_RZRZ),$(CVAX_DISK),$(CVAX_HDD),$(CVAX_RO_DISK)),+rzrz) $(if $(or $(CVAX_HDD),$(CVAX_DISK),$(CVAX_RO_DISK)),+boot_disk) $(if $(CVAX_RO_DISK),"+ro_disk=$(CVAX_RO_DISK)") $(if $(CVAX_DKA100),"+dka100=$(CVAX_DKA100)") $(if $(CVAX_BOOT_DKA100),+boot_dka100) $(if $(CVAX_HDD),"+hdd=$(CVAX_HDD)") $(if $(CVAX_DISK),"+disk=$(CVAX_DISK)") $(if $(CVAX_SERIAL_PATH),"+serial_path=$(CVAX_SERIAL_PATH)") $(if $(CVAX_SERIAL_TEST),+serial_test) $(if $(CVAX_INSTALLER),+installer_test) $(if $(CVAX_LOGIN),+login_test) $(if $(CVAX_SINGLE),+single_test $(if $(CVAX_PHASE),+$(CVAX_PHASE))) $(if $(CVAX_KERNEL),+kernel_test) $(if $(CVAX_LOADER),+loader_test) $(if $(CVAX_FRAME),+frame) $(if $(CVAX_KEYS),+keys) $(if $(CVAX_MENU),+menu) \
	    $(if $(CVAX_LAN_TEST),+lan_test,$(if $(CVAX_MMU_TEST),+mmu_test,$(if $(CVAX_STEPS),+steps=$(CVAX_STEPS)))) \
	    > $(CVAX_LOG) || { tail -30 $(CVAX_LOG); exit 1; }
	tail -n 30 $(CVAX_LOG)
