VIVADO ?= vivado
VIVADO_JOBS ?= 32
BITSTREAM_MODE ?= tight
export XILINX_LOCAL_USER_DATA ?= no

.DEFAULT_GOAL := project
.PHONY: project bitstream table4 verilator qdma clean
tcl := $(CURDIR)/hw/fpga/tcl
project_name := $(word 2,$(MAKECMDGOALS))

ifneq ($(filter bitstream bitstream-early table4,$(firstword $(MAKECMDGOALS))),)
ifneq ($(words $(MAKECMDGOALS)),2)
$(error Usage: make $(firstword $(MAKECMDGOALS)) <project-name>)
endif
projects := $(notdir $(patsubst %/,%,$(wildcard build/linux-boot-time-u55c_*/)))
ifeq ($(filter $(projects),$(project_name)),)
$(error Unknown project. Available projects: $(projects))
endif
.PHONY: $(project_name)
$(project_name): ; @:
endif

project:
	@set -eu; mkdir -p build; index=0; \
	while :; do \
	    name="linux-boot-time-u55c_$$index"; \
	    if mkdir "build/$$name" 2>/dev/null; then break; fi; \
	    test -e "build/$$name" || { echo "Cannot create build/$$name" >&2; exit 1; }; \
	    index=$$((index + 1)); \
	done; \
	echo "Creating $$name"; cd "build/$$name"; \
	exec "$(VIVADO)" -mode batch -source "$(tcl)/create_project.tcl" -log project.log -journal project.jou -tclargs "$$name"

include ../common/u55c/bitstream-early.mk

bitstream:
	cd "build/$(project_name)" && "$(VIVADO)" -mode batch -source "$(tcl)/generate_bitstream.tcl" -log bitstream.log -journal bitstream.jou -tclargs . "$(VIVADO_JOBS)" "$(BITSTREAM_MODE)"

table4:
	cd "build/$(project_name)" && "$(VIVADO)" -mode batch -nolog -nojournal -source "$(tcl)/report_table4.tcl" -tclargs "$(project_name).runs/impl_1" "$(CURDIR)/results/$(project_name)"

verilator:
	./sim/verilator/build.sh

qdma:
	mkdir -p build/tmp
	TMPDIR="$(CURDIR)/build/tmp" ../common/scripts/dora_qdma.sh "$(CURDIR)" build

clean:
	@echo "Removing build/ (projects, bitstreams, simulators and the Linux image) and results/ (run logs and measurements)"
	rm -rf -- build results
