QUESTA_BIN ?= /home/asheryoung/altera_lite/25.1std/questa_fse/linux_x86_64
VLIB = $(QUESTA_BIN)/vlib
VMAP = $(QUESTA_BIN)/vmap
VLOG = $(QUESTA_BIN)/vlog
VSIM = $(QUESTA_BIN)/vsim
PYTHON ?= python3
RANDOM_CASES ?= 50
RANDOM_SEED ?= 20261105

RTL = rtl/input_shift_buffer.v rtl/output_shift_buffer.v rtl/processing_element.v rtl/post_processor.v \
	  rtl/systolic_controller.v rtl/systolic_array_4x4.v rtl/matrix_multiplier_4x4.v \
	  rtl/matrix_multiplier.v
TESTBENCHES = tb_processing_element tb_input_shift_buffer tb_output_shift_buffer tb_post_processor \
		      tb_systolic_controller tb_systolic_array_4x4 tb_matrix_multiplier_4x4 \
		      tb_matrix_multiplier

.PHONY: all compile generate-random-tests test clean $(TESTBENCHES)

all: test

compile: generate-random-tests
	$(VLIB) sim/work
	$(VMAP) work sim/work
	$(VLOG) -work work $(RTL) tb/tb_processing_element.v tb/tb_input_shift_buffer.v tb/tb_post_processor.v \
		tb/tb_output_shift_buffer.v tb/tb_systolic_controller.v tb/tb_systolic_array_4x4.v \
		tb/tb_matrix_multiplier_4x4.v tb/tb_matrix_multiplier.v

generate-random-tests:
	$(PYTHON) tools/generate_random_cases.py --count $(RANDOM_CASES) --seed $(RANDOM_SEED)

test: clean compile $(TESTBENCHES)

$(TESTBENCHES):
	$(VSIM) -c work.$@ -l sim/$@.log -do "run -all; quit -f"
	grep -F "PASS $@" sim/$@.log

clean:
	rm -rf sim/work modelsim.ini transcript vsim.wlf
