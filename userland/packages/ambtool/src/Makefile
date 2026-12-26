# Makefile for ambtool: m68k AMIX / SVR4 executable.
#
# Supports both layouts:
#   Developer checkout: src/*.c, include/uae.h, Makefile
#   AMIX recipe source: *.c, include/uae.h, Makefile (copied from recipe/src)
#
# The AMIX package build calls this with CC and CFLAGS supplied by the
# pinned GCC 14 build system.  No host startup objects or host libc are used.

PROGRAM       ?= ambtool
BUILD_DIR     ?= build
PREFIX        ?= /opt/amix
SYSTEM_ROOT   ?= /system
DYNAMIC_LINKER ?= /usr/lib/libc.so.1

# GNU make predefines CC=cc.  Use the AMIX cross compiler unless the caller
# explicitly supplied CC (the package framework always supplies it).
ifeq ($(origin CC),default)
CC := m68k-elf-gcc
endif

# In the developer checkout sources live in src/.  In an AMIX package's
# copied source tree, the contents of recipe/src/ are at the tree root.
ifneq ($(wildcard src/main.c),)
SOURCE_DIR  := src
INCLUDE_DIR := include
else
SOURCE_DIR  := .
INCLUDE_DIR := include
endif

# The AMIX build system supplies CFLAGS on the make command line.  Keep a
# useful default for direct invocations from inside the pinned toolchain image.
ifeq ($(origin CFLAGS),undefined)
CFLAGS := -m68020-60 -mno-strict-align -O2 -Wall
endif

CPPFLAGS += -Dunix -D__unix -D__unix__ -D__svr4__ -DAMIX
CPPFLAGS += -isystem $(SYSTEM_ROOT)/usr/include -I$(INCLUDE_DIR)

SYSROOT ?= $(if $(AMIX_SYSROOT),$(AMIX_SYSROOT),$(shell $(CC) -print-sysroot 2>/dev/null))
CRT0    ?= $(SYSROOT)/usr/ccs/lib/crt0.o
LIBC    ?= $(SYSROOT)/usr/lib/libc.so.1
LIBGCC  ?= $(shell $(CC) -print-file-name=libgcc.a 2>/dev/null)

C_SOURCES := \
	$(SOURCE_DIR)/main.c \
	$(SOURCE_DIR)/uae.c \
	$(SOURCE_DIR)/uae_config_set.c \
	$(SOURCE_DIR)/uae_copy.c

# Disk support is an optional source extension during development.  When
# main.c and uae.h declare uae_disk_command(), uae_disk.c must be present.
ifneq ($(wildcard $(SOURCE_DIR)/uae_disk.c),)
C_SOURCES += $(SOURCE_DIR)/uae_disk.c
endif

ASM_SOURCES := $(SOURCE_DIR)/uae_call.S
OBJECTS := $(patsubst $(SOURCE_DIR)/%.c,$(BUILD_DIR)/obj/%.o,$(C_SOURCES))
OBJECTS += $(patsubst $(SOURCE_DIR)/%.S,$(BUILD_DIR)/obj/%.o,$(ASM_SOURCES))

TARGET := $(BUILD_DIR)/$(PROGRAM)

.PHONY: all clean install check-toolchain print-config

all: $(TARGET)

$(BUILD_DIR)/obj:
	mkdir -p "$@"

$(BUILD_DIR)/obj/%.o: $(SOURCE_DIR)/%.c $(INCLUDE_DIR)/uae.h | $(BUILD_DIR)/obj
	$(CC) $(CPPFLAGS) $(CFLAGS) -c "$<" -o "$@"

# Pure m68k assembly: exclude the GCC14 C declaration shim.
ASFLAGS ?= -m68020-60 -mno-strict-align

$(BUILD_DIR)/obj/%.o: $(SOURCE_DIR)/%.S | $(BUILD_DIR)/obj
	$(CC) $(ASFLAGS) -x assembler -c "$<" -o "$@"

# Verify the AMIX toolchain and runtime inputs before linking.
check-toolchain:
	@test -n "$(SYSROOT)" || { echo "ERROR: empty compiler sysroot" >&2; exit 1; }
	@test -f "$(CRT0)" || { echo "ERROR: missing AMIX crt0.o: $(CRT0)" >&2; exit 1; }
	@test -f "$(LIBC)" || { echo "ERROR: missing AMIX libc: $(LIBC)" >&2; exit 1; }
	@test -f "$(LIBGCC)" || { echo "ERROR: missing GCC libgcc.a: $(LIBGCC)" >&2; exit 1; }
	@test -f "$(SYSTEM_ROOT)/usr/include/sys/types.h" || { echo "ERROR: missing AMIX system headers under $(SYSTEM_ROOT)" >&2; exit 1; }

$(TARGET): $(OBJECTS) | check-toolchain
	mkdir -p "$(BUILD_DIR)"
	$(CC) -nostdlib $(LDFLAGS) \
		-Wl,--dynamic-linker,$(DYNAMIC_LINKER) -Wl,-e,_start \
		"$(CRT0)" $(OBJECTS) "$(LIBGCC)" "$(LIBC)" "$(LIBGCC)" \
		-o "$@"

install: $(TARGET)
	mkdir -p "$(DESTDIR)$(PREFIX)/bin"
	cp "$(TARGET)" "$(DESTDIR)$(PREFIX)/bin/$(PROGRAM)"
	chmod 0755 "$(DESTDIR)$(PREFIX)/bin/$(PROGRAM)"

print-config:
	@printf 'CC=%s\n' '$(CC)'
	@printf 'CFLAGS=%s\n' '$(CFLAGS)'
	@printf 'SYSTEM_ROOT=%s\n' '$(SYSTEM_ROOT)'
	@printf 'SYSROOT=%s\n' '$(SYSROOT)'
	@printf 'CRT0=%s\n' '$(CRT0)'
	@printf 'LIBC=%s\n' '$(LIBC)'
	@printf 'LIBGCC=%s\n' '$(LIBGCC)'
	@printf 'SOURCE_DIR=%s\n' '$(SOURCE_DIR)'
	@printf 'OBJECTS=%s\n' '$(OBJECTS)'

clean:
	rm -rf "$(BUILD_DIR)"
