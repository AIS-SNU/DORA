.PHONY: bitstream-early
bitstream-early:
	cd "build/$(word 2,$(MAKECMDGOALS))" && flock .bitstream-early.lock "$(VIVADO)" -mode batch -source "$(abspath ../common/u55c/tcl/bitstream_early.tcl)" -log bitstream-early.log -journal bitstream-early.jou -tclargs .
