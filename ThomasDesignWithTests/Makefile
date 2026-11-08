QUESTA_BIN ?= /home/asheryoung/altera_lite/25.1std/questa_fse/linux_x86_64
VLIB = $(QUESTA_BIN)/vlib
VMAP = $(QUESTA_BIN)/vmap
VLOG = $(QUESTA_BIN)/vlog
VSIM = $(QUESTA_BIN)/vsim
PYTHON ?= python3
RANDOM_CASES ?= 50
RANDOM_SEED ?= 20261107

RTL = rtl/processing_element.v rtl/shift_register.v rtl/skew_network.v \
	  rtl/serial_in_parallel_out.v rtl/parallel_in_serial_out.v rtl/post_processor.v \
	  rtl/mac_pe_array_4x4.v rtl/main_control_fsm.v rtl/systolic_tensor_core_top.v
TESTBENCHES = tb_processing_element tb_shift_register tb_skew_network \
		      tb_serial_in_parallel_out tb_parallel_in_serial_out tb_post_processor \
		      tb_mac_pe_array_4x4 tb_main_control_fsm tb_systolic_tensor_core_top \
		      tb_systolic_tensor_core_trace
TB = tb/tb_processing_element.v tb/tb_shift_register.v tb/tb_skew_network.v \
	 tb/tb_serial_in_parallel_out.v tb/tb_parallel_in_serial_out.v \
		tb/tb_post_processor.v tb/tb_mac_pe_array_4x4.v \
		tb/tb_main_control_fsm.v tb/tb_systolic_tensor_core_top.v \
		tb/tb_systolic_tensor_core_trace.v

.PHONY: all compile generate-random-vectors test trace clean $(TESTBENCHES)

all: test

generate-random-vectors:
	$(PYTHON) tools/generate_test_vectors.py --count $(RANDOM_CASES) --seed $(RANDOM_SEED)

compile: generate-random-vectors
	$(VLIB) sim/work
	$(VMAP) work sim/work
	# All source files use Verilog-2001 syntax and .v extensions; Questa selects
	# its standard Verilog parser for this invocation.
	$(VLOG) -work work $(RTL) $(TB)

test: clean compile $(TESTBENCHES)

trace: clean compile
	$(VSIM) -c work.tb_systolic_tensor_core_trace -l sim/tb_systolic_tensor_core_trace.log -do "run -all; quit -f"
	grep -F "PASS tb_systolic_tensor_core_trace" sim/tb_systolic_tensor_core_trace.log

$(TESTBENCHES):
	$(VSIM) -c work.$@ -l sim/$@.log -do "run -all; quit -f"
	grep -F "PASS $@" sim/$@.log

clean:
	rm -rf sim/work modelsim.ini transcript vsim.wlf
