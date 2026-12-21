# Host test harness for src/z3660.c -- compiles the REAL driver on host gcc
# against a mock piscsi mailbox and byte-checks its CD-ROM/disk CDB synthesis.
#
#   make -C test/host check     # build + run (exit 0 == gating assertions pass)
#   make -C test/host clean
#
# The driver is K&R C: -std=gnu89 -fno-builtin.  z3660.c is compiled in a
# "kernel-only" include world (-Istubs shadows sys/types.h, sys/immu.h,
# sys/errno.h, rico.h, sd.h) with the WRLONG/RDLONG seam force-included
# (mock_regs.h) and HOST_TEST defined.  The harness .c files are ordinary host
# code and do NOT get -Istubs (so they see the real system headers).

CC       := gcc
CSTD     := -std=gnu89 -fno-builtin
CWARN    := -Wall -Wno-unused-parameter -Wno-unused-variable
CFLAGS   := $(CSTD) $(CWARN) -O0 -g
BUILD    := build
DRV      := ../../src/z3660.c
# DIAG=1 also compiles the DI-1 diagnostics (-DZ3660_DIAG) and their tests;
# `check` runs the default build, then the DIAG build in build-diag.
DIAG     :=
CFLAGS   += $(if $(DIAG),-DZ3660_DIAG)
# PROBE=1 compiles the measurement build (-DZ3660_PROBE) and its lean test
PROBE    :=
CFLAGS   += $(if $(PROBE),-DZ3660_PROBE)

HOST_OBJS := $(BUILD)/mock_piscsi.o $(BUILD)/z3660gate_model.o $(BUILD)/kstubs.o $(BUILD)/z3660_test.o
OBJS      := $(BUILD)/z3660.o $(HOST_OBJS)
BIN       := $(BUILD)/z3660_test
# the root-class module form (-DZ3660SCSI_MODULE): its own driver object
MOD_OBJS  := $(BUILD)/z3660_mod.o $(BUILD)/mock_piscsi.o $(BUILD)/z3660gate_model.o $(BUILD)/kstubs.o $(BUILD)/z3660_modtest.o
MOD_BIN   := $(BUILD)/z3660_modtest
# the fixed-window gate (src/z3660gate.c) alone, on its model machine; the
# gate and its three test files are the same bytes in z3660eth,
# pinned in z3660gate.sha256 (the same file there)
GATE      := ../../src/z3660gate.c
GATE_BIN  := $(BUILD)/z3660gate_test

.PHONY: all check check-default check-diag check-m68k check-probe clean
all: $(BIN) $(MOD_BIN) $(GATE_BIN)

# The driver: kernel include world + register seam + HOST_TEST.
$(BUILD)/z3660.o: $(DRV) mock_regs.h stubs/rico.h stubs/sd.h \
                  stubs/sys/types.h stubs/sys/immu.h stubs/sys/errno.h \
                  stubs/sys/inline.h
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -DHOST_TEST -Istubs -include mock_regs.h -c $(DRV) -o $@

$(BUILD)/z3660_mod.o: $(DRV) $(GATE) mock_regs.h z3660gate_model.h stubs/rico.h stubs/sd.h \
                  stubs/sys/types.h stubs/sys/immu.h stubs/sys/errno.h \
                  stubs/sys/inline.h
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -DHOST_TEST -DZ3660SCSI_MODULE -Istubs -include mock_regs.h -c $(DRV) -o $@

# Harness translation units: plain host code (real system headers).
$(BUILD)/%.o: %.c mock_piscsi.h z3660gate_model.h
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@

$(GATE_BIN): z3660gate_test.c z3660gate_model.c z3660gate_model.h $(GATE)
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -I../../src z3660gate_test.c z3660gate_model.c -o $@

$(BIN): $(OBJS)
	$(CC) $(CFLAGS) $(OBJS) -o $@

$(MOD_BIN): $(MOD_OBJS)
	$(CC) $(CFLAGS) $(MOD_OBJS) -o $@

check: check-default
	$(MAKE) --no-print-directory BUILD=build-diag DIAG=1 check-default

check-diag:
	$(MAKE) --no-print-directory BUILD=build-diag DIAG=1 check-default

check-probe:
	$(MAKE) --no-print-directory BUILD=build-probe PROBE=1 check-default

check-default: $(BIN) $(MOD_BIN) $(GATE_BIN)
	./$(BIN)
	./$(MOD_BIN)
	./$(GATE_BIN)
	sh ./z3660gate-pin.sh ../../src/z3660gate.c z3660gate_model.h z3660gate_model.c z3660gate_test.c z3660gate-pin.sh

# The same harness built for m68k (32-bit long, big-endian, as on the target)
# and run under qemu-m68k user mode: the wrap of 32-bit block arithmetic is
# only real there.  Needs m68k-linux-gnu-gcc and qemu-m68k.
M68K_CC   := m68k-linux-gnu-gcc
M68K_QEMU := qemu-m68k
M68K_ROOT := /usr/m68k-linux-gnu
check-m68k:
	$(MAKE) --no-print-directory BUILD=build-m68k CC=$(M68K_CC) all
	QEMU_LD_PREFIX=$(M68K_ROOT) $(M68K_QEMU) build-m68k/z3660_test
	QEMU_LD_PREFIX=$(M68K_ROOT) $(M68K_QEMU) build-m68k/z3660_modtest
	QEMU_LD_PREFIX=$(M68K_ROOT) $(M68K_QEMU) build-m68k/z3660gate_test

clean:
	rm -rf build build-diag build-m68k build-probe
