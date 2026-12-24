.DEFAULT_GOAL := test
.PHONY: test lint
build/control.hex: tests/control_image.py
	mkdir -p build
	python3 $< > $@

test: build/control.hex
	mkdir -p build
	iverilog -g2012 -s traps_tb -o build/traps rtl/ka750/ka750_traps.v tests/traps_tb.sv
	vvp build/traps
	iverilog -g2012 -s status_tb -o build/status rtl/ka750/ka750_status.v tests/status_tb.sv
	vvp build/status
	iverilog -g2012 -s tb_store_tb -o build/store rtl/ka750/*.v tests/tb_store_tb.sv
	vvp build/store
	iverilog -g2012 -s control_tb -o build/control rtl/ka750/ka750_control.v tests/control_tb.sv
	vvp build/control

lint:
	verilator --lint-only --top-module ka750_control rtl/ka750/ka750_control.v
	verilator --lint-only --top-module ka750_trap_requests rtl/ka750/ka750_traps.v
	verilator --lint-only --top-module ka750_trap_priority rtl/ka750/ka750_traps.v
	verilator --lint-only --top-module ka750_status rtl/ka750/ka750_status.v
	verilator --lint-only --top-module ka750_tb_store rtl/ka750/ka750_tb_store.v

.PHONY: synth
synth: build/control.hex
	@set -e; for top in ka750_trap_requests ka750_trap_priority ka750_status ka750_tb_store; do \
		echo "Checking $$top"; \
		yosys -Q -p "read_verilog -sv rtl/ka750/*.v; hierarchy -check -top $$top; synth -top $$top -run begin:fine; check -assert; stat"; \
	done
	yosys -Q -p 'read_verilog -sv rtl/ka750/ka750_control.v; hierarchy -check -top ka750_control -chparam IMAGE "build/control.hex"; synth -top ka750_control -run begin:fine; check -assert; stat'
