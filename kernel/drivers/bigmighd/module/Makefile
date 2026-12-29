# module/Makefile -- the bigmighd root-class loadable module, k46 line only,
# built with the dlm ABI kit.
#
#   make -C module            build/k46/mod.d/bigmighd, checked by the kit's
#                             modfix and modcheck.py
#   make -C module clean
#
# DLM is the dlm kit directory, amix's kernel/dlm (`make kit` there gives
# build/kit/k46); KIT_k46 names a kit directly.  The pinned cross tools
# (m68k-cbm-sysv4-*) and python3 must be on PATH.
#
# k46 only: the driver maps its doorbell with dev_kvmap, a k46 DDI name, and
# the BigMig core it drives has no 68030 for a k30 kernel.
#
# Copyright (c) 2026 Ruben Aparicio (@raparici), the BigMig project.
# SPDX-License-Identifier: MPL-2.0 OR MIT (see LICENSE).

TOP := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))..)
DLM ?= $(abspath $(TOP)/../../dlm)
LINES = k46
kit = $(or $(KIT_$(1)),$(DLM)/build/kit/$(1))

ifeq ($(KIT),)

all: $(LINES)

$(LINES):
	$(MAKE) KIT=$(call kit,$@)

clean: $(LINES:%=clean-%)

$(LINES:%=clean-%): clean-%:
	$(MAKE) KIT=$(call kit,$*) clean

.PHONY: all clean $(LINES) $(LINES:%=clean-%)

else	# one line, the kit's

MODULE  = bigmighd
OBJS    = bigmighd.o bmhd_core.o
MODOUT  = $(TOP)/build/$(LINE)
SRC     = $(TOP)/src
ALIEN   = -I$(KIT)/stock/usr/sys/amiga/alien
CFLAGS  = -fno-common $(ALIEN) -I$(SRC)
# bigmighd_load prints each disk's size in MB (sectors / 2048): a shift by 11
# that is not page arithmetic, so the kit's checker is told so for that function.
PAGESHIFT_OK = bigmighd_load
vpath %.c $(SRC)
include $(KIT)/mk/module.mk

endif
