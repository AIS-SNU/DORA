VIVADO ?= vivado
VIVADO_JOBS ?= 32
BITSTREAM_MODE ?= tight
export XILINX_LOCAL_USER_DATA ?= no

tcl_dir := $(abspath hw/fpga/tcl)
action := $(firstword $(MAKECMDGOALS))
selection := $(word 2,$(MAKECMDGOALS))
cpu_rocket := rocket-1core-linux
cpu_boom := boom-4core-linux

.DEFAULT_GOAL := project_rocket_1core_linux_u55c
.PHONY: project project_rocket_1core_linux_u55c project_boom_4core_linux_u55c bitstream clean

# Make treats the positional argument as a second goal
ifeq ($(MAKECMDGOALS),clean)
override clean_dir := build
else ifneq ($(filter project bitstream bitstream-early clean,$(MAKECMDGOALS)),)
ifneq ($(words $(MAKECMDGOALS)),2)
$(error Use make project <rocket|boom>, make {bitstream|bitstream-early} <project-name>, or make clean [project-name])
endif
ifeq ($(action),project)
ifeq ($(filter rocket boom,$(selection)),)
$(error Use make project rocket or make project boom)
endif
else ifneq ($(filter bitstream bitstream-early clean,$(action)),)
project_names := $(sort $(shell find build -maxdepth 1 -regextype posix-extended -type d -regex 'build/($(cpu_rocket)|$(cpu_boom))-u55c(_[0-9]+)?' -printf '%f\n' 2>/dev/null))
ifeq ($(filter $(project_names),$(selection)),)
$(error Unknown project '$(selection)'. Available projects: $(project_names))
endif
override clean_dir := build/$(selection)
else
$(error Put the action before the project name)
endif
.PHONY: $(selection)
$(selection): ; @:
endif

project: cpu_instance := $(cpu_$(selection))
project_rocket_1core_linux_u55c: cpu_instance := $(cpu_rocket)
project_boom_4core_linux_u55c: cpu_instance := $(cpu_boom)

project project_rocket_1core_linux_u55c project_boom_4core_linux_u55c:
	@set -eu; mkdir -p build; index=0; \
	while :; do \
	    name="$(cpu_instance)-u55c_$$index"; \
	    if mkdir "build/$$name" 2>/dev/null; then break; fi; \
	    if [ ! -e "build/$$name" ] && [ ! -L "build/$$name" ]; then echo "Cannot create build/$$name" >&2; exit 1; fi; \
	    index=$$((index + 1)); \
	done; \
	echo "Creating $$name"; \
	cd "build/$$name"; \
	exec "$(VIVADO)" -mode batch -source "$(tcl_dir)/create_project.tcl" -log project.log -journal project.jou -tclargs "$$name"

include ../common/u55c/bitstream-early.mk

bitstream:
	cd "build/$(selection)" && "$(VIVADO)" -mode batch -source "$(tcl_dir)/generate_bitstream.tcl" -log bitstream.log -journal bitstream.jou -tclargs . "$(VIVADO_JOBS)" "$(BITSTREAM_MODE)"

clean:
	@echo "Removing generated Vivado projects, caches, runs, logs, reports, checkpoints, and bitstreams in $(clean_dir)/"
	@rm -rf -- "$(clean_dir)"
