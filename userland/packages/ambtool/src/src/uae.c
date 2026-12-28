/*
 * Based on Host-Tools, https://github.com/BlitterStudio/host-tools
 * Copyright (C) 2020-2026 Dimitris Panokostas
 * Ported to Amiga UNIX in 2026 by SonnyJim, with the help of an LLM.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include <sys/types.h>
#include <sys/mman.h>
#include <fcntl.h>
#include <unistd.h>

#include "uae.h"

/*
 * Dynamic UAE Board and Host Tools discovery.
 *
 * The board is identified through its Zorro II AutoConfig ROM.
 * The Host Tools base is obtained from the board's +0x48 pointer.
 */
#define UAE_AUTOCONFIG_BASE         0x00E90000UL
#define UAE_AUTOCONFIG_END          0x00EFFFFFUL
#define UAE_AUTOCONFIG_STEP         0x00010000UL
#define UAE_AUTOCONFIG_MAP_SIZE     0x00000080UL

#define UAE_ZORRO_TYPE_MASK         0xC0UL
#define UAE_ZORRO_TYPE_II           0xC0UL
#define UAE_TARGET_MANUFACTURER     6502UL
#define UAE_TARGET_PRODUCT          1UL

#define UAE_BOARD_PAGE_OFFSET       0x0000F000UL
#define UAE_BUFFER_PAGE_OFFSET      0x0000E000UL
#define UAE_PAGE_SIZE               0x00001000UL
#define UAE_BOARD_STACK_OFFSET      0x00000800UL

#define UAE_HOSTTOOLS_ENTRY_OFFSET  0x0000FF60UL
#define UAE_HOSTTOOLS_BASE_MIN      0x00E00000UL
#define UAE_HOSTTOOLS_BASE_MAX      0x00FF0000UL





#define UAE_SUPPORTED_VERSION 0x08060000UL

#define UAE_KEY_OFFSET        0x0100UL
#define UAE_EMPTY_OFFSET      0x0180UL
#define UAE_OUTPUT_OFFSET     0x0200UL
#define UAE_OUTPUT_SIZE       256UL

/* The list buffer stays below the temporary UAE Board stack at 0x7C0. */
#define UAE_CONFIG_LIST_OUTPUT_SIZE 1408UL
#define UAE_CONFIG_LIST_TAIL_OFFSET 0x0300UL
#define UAE_CONFIG_LIST_TAIL_SIZE   1152UL
#define UAE_CONFIG_LIST_MAX_ENTRIES 4096UL

#define UAE_SCRATCH_OFFSET    0x0100UL
#define UAE_SCRATCH_SIZE      512UL

#define UAE_STACK_OFFSET      0x07C0UL
#define UAE_STACK_SIZE        64UL

#define UAE_KEY_MAX           127UL

typedef int (*uae_calltrap_fn)(int, ...);

static int uae_ready;
static unsigned long uae_detected_version;
static uae_runtime uae_runtime_info;

static void write_text(int fd, const char *text)
{
    unsigned long length;
    int written;

    length = 0;

    while (text[length] != '\0')
        length++;

    while (length != 0) {
        written = (int)write(fd, text, length);

        if (written <= 0)
            return;

        text += written;
        length -= (unsigned long)written;
    }
}

static void report(const char *message)
{
    write_text(2, message);
}

/*
 * Decode one logical AutoConfig byte.
 *
 * The two nibbles are taken from physical offsets n*4 and n*4+2.
 * Every logical byte except er_Type is stored complemented.
 */
static unsigned char uae_autoconfig_byte(
    const unsigned char *mem,
    unsigned int n)
{
    unsigned char high;
    unsigned char low;
    unsigned char raw;

    high = (unsigned char)((mem[n * 4] >> 4) & 0x0F);
    low = (unsigned char)((mem[n * 4 + 2] >> 4) & 0x0F);
    raw = (unsigned char)((high << 4) | low);

    if (n == 0)
        return raw;

    return (unsigned char)(~raw & 0xFF);
}


static unsigned short uae_autoconfig_word(
    const unsigned char *mem,
    unsigned int n)
{
    return (unsigned short)(
        ((unsigned short)uae_autoconfig_byte(mem, n) << 8) |
        (unsigned short)uae_autoconfig_byte(mem, n + 1)
    );
}


static unsigned long uae_read_be32(const unsigned char *bytes)
{
    return ((unsigned long)bytes[0] << 24) |
           ((unsigned long)bytes[1] << 16) |
           ((unsigned long)bytes[2] << 8) |
           (unsigned long)bytes[3];
}


/*
 * Validate a candidate AutoConfig ROM and identify the UAE Board.
 * This follows the same basic empty-slot, type and reserved-byte
 * checks used by lszorro.
 */
static int uae_is_target_board(const unsigned char *mem)
{
    unsigned int i;
    int all_ff;
    int all_zero;
    unsigned char type;
    unsigned char product;
    unsigned short manufacturer;

    all_ff = 1;
    all_zero = 1;

    for (i = 0; i < 16; i++) {
        if (mem[i] != 0xFF)
            all_ff = 0;

        if (mem[i] != 0x00)
            all_zero = 0;
    }

    if (all_ff || all_zero)
        return 0;

    type = uae_autoconfig_byte(mem, 0);

    if ((type & UAE_ZORRO_TYPE_MASK) != UAE_ZORRO_TYPE_II)
        return 0;

    if (uae_autoconfig_byte(mem, 3) != 0x00)
        return 0;

    product = uae_autoconfig_byte(mem, 1);
    manufacturer = uae_autoconfig_word(mem, 4);

    return manufacturer == UAE_TARGET_MANUFACTURER &&
           product == UAE_TARGET_PRODUCT;
}


/*
 * Scan Zorro II I/O AutoConfig slots.
 *
 * The Host Tools pointer at board offset +0x48 is a normal
 * big-endian 32-bit address, not an AutoConfig nibble field.
 */
static int uae_discover_runtime(int fd, uae_runtime *runtime)
{
    unsigned long base;
    unsigned long board_base;
    unsigned long hosttools_base;
    unsigned int matches;
    caddr_t mapping;
    unsigned char *mem;

    board_base = 0;
    hosttools_base = 0;
    matches = 0;

    for (base = UAE_AUTOCONFIG_BASE;
         base <= UAE_AUTOCONFIG_END;
         base += UAE_AUTOCONFIG_STEP) {

        mapping = mmap(
            (caddr_t)0,
            UAE_AUTOCONFIG_MAP_SIZE,
            PROT_READ,
            MAP_SHARED,
            fd,
            (off_t)base
        );

        if (mapping == (caddr_t)-1)
            continue;

        mem = (unsigned char *)mapping;

        if (uae_is_target_board(mem)) {
            matches++;
            board_base = base;
            hosttools_base = uae_read_be32(mem + 0x48);
        }

        (void)munmap(mapping, UAE_AUTOCONFIG_MAP_SIZE);
    }

    if (matches == 0) {
        report("ambtool: UAE Board not found in Zorro II AutoConfig slots\n");
        return -1;
    }

    if (matches != 1) {
        report("ambtool: multiple UAE Boards found; refusing ambiguous discovery\n");
        return -1;
    }

    /*
     * Require an aligned pointer in the Amiga expansion/RTAREA
     * region. The signature and version checks remain authoritative.
     */
    if ((hosttools_base & 0xFFFFUL) != 0 ||
        hosttools_base < UAE_HOSTTOOLS_BASE_MIN ||
        hosttools_base > UAE_HOSTTOOLS_BASE_MAX) {
        report("ambtool: UAE Board returned an invalid Host Tools base pointer\n");
        return -1;
    }

    runtime->board_base = board_base;
    runtime->hosttools_base = hosttools_base;

    runtime->board_page =
        board_base + UAE_BOARD_PAGE_OFFSET;

    runtime->buffer_page =
        board_base + UAE_BUFFER_PAGE_OFFSET;

    runtime->board_stack_top =
        runtime->board_page + UAE_BOARD_STACK_OFFSET;

    runtime->hosttools_entry =
        hosttools_base + UAE_HOSTTOOLS_ENTRY_OFFSET;

    runtime->rtarea_page =
        runtime->hosttools_entry & ~0x0FFFUL;

    runtime->hosttools_offset =
        runtime->hosttools_entry - runtime->rtarea_page;

    return 0;
}



/* Write bytes directly from the volatile UAE Board mapping. */
static int write_board_bytes(const volatile unsigned char *data,
                             unsigned long length)
{
    unsigned long offset;
    int written;

    offset = 0;

    while (offset < length) {
        written = (int)write(1, (const void *)(data + offset), length - offset);

        if (written <= 0)
            return -1;

        offset += (unsigned long)written;
    }

    return 0;
}

/*
 * Mandatory first-stage validation.
 *
 * This function performs only read-only /dev/mem operations.
 * It verifies the trap signature and obtains the dispatcher version.
 *
 * No UAE Board writable mapping or other dispatcher operation is
 * performed before the version has been accepted.
 */
int uae_validate(unsigned long *version)
{
    int fd;
    caddr_t mapping;
    unsigned char *hosttools;
    unsigned long result;
    uae_calltrap_fn calltrap;
    uae_runtime runtime;

    if (uae_ready) {
        if (version != 0)
            *version = uae_detected_version;

        return 0;
    }

    if (geteuid() != 0) {
        report("ambtool: root privileges are required for /dev/mem\n");
        return -1;
    }

    fd = open("/dev/mem", O_RDONLY);

    if (fd < 0) {
        report("ambtool: cannot open /dev/mem read-only\n");
        return -1;
    }

    /*
     * Find the UAE Board and Host Tools location using read-only
     * AutoConfig mappings. No writable board mapping occurs here.
     */
    if (uae_discover_runtime(fd, &runtime) != 0) {
        (void)close(fd);
        return -1;
    }

    /*
     * Map the page containing the dynamically discovered dispatcher.
     */
    mapping = mmap(
        (caddr_t)runtime.rtarea_page,
        UAE_PAGE_SIZE,
        PROT_READ | PROT_EXEC,
        MAP_SHARED | MAP_FIXED,
        fd,
        (off_t)runtime.rtarea_page
    );

    (void)close(fd);

    if (mapping == (caddr_t)-1) {
        report("ambtool: cannot map discovered UAE Host Tools page\n");
        return -1;
    }

    if (mapping != (caddr_t)runtime.rtarea_page) {
        report("ambtool: Host Tools mapping returned an unexpected address\n");
        return -1;
    }

    hosttools =
        (unsigned char *)mapping + runtime.hosttools_offset;

    if (hosttools[0] != 0xA0 ||
        hosttools[1] != 0x0E ||
        hosttools[2] != 0x4E ||
        hosttools[3] != 0x75) {
        report("ambtool: UAE Host Tools trap signature not found at discovered address\n");
        return -1;
    }

    /*
     * Operation zero is the only dispatcher operation permitted
     * before the supported version has been accepted.
     */
    calltrap = (uae_calltrap_fn)runtime.hosttools_entry;
    result = (unsigned long)(*calltrap)(0);

    if (result < UAE_SUPPORTED_VERSION) {
        report("ambtool: unsupported Amiberry version; ");
        report("this build requires Amiberry 8.6.0 or later\n");
        return -1;
    }

    /*
     * Publish the descriptor only after the trap signature and
     * supported version have both been confirmed.
     */
    uae_runtime_info = runtime;
    uae_detected_version = result;
    uae_ready = 1;

    if (version != 0)
        *version = result;

    return 0;
}

int uae_runtime_get(uae_runtime *runtime)
{
    if (runtime == 0) {
        report("ambtool: invalid UAE runtime descriptor destination\n");
        return -1;
    }

    if (!uae_ready && uae_validate(0) != 0)
        return -1;

    *runtime = uae_runtime_info;
    return 0;
}




/*
 * Release the inter-process lock protecting:
 *
 *   - the UAE Board scratch buffers;
 *   - the temporary guest stack;
 *   - Amiberry's shared configuration search state.
 */
static void release_lock(int lock_fd, struct flock *lock)
{
    lock->l_type = F_UNLCK;
    (void)fcntl(lock_fd, F_SETLK, lock);
    close(lock_fd);
}

/*
 * Retrieve a configuration value using EmuConfigModify (operation 82).
 *
 * All guest pointers and the temporary stack are in UAE Board RAM.
 */
int uae_config_get(
    const char *name,
    char *value,
    unsigned int value_size)
{
    int lock_fd;
    int fd;
    struct flock lock;
    caddr_t mapping;
    volatile unsigned char *board;
    uae_runtime runtime;

    unsigned char saved_scratch[UAE_SCRATCH_SIZE];
    unsigned char saved_stack[UAE_STACK_SIZE];

    unsigned long name_length;
    unsigned long i;
    unsigned long value_length;

    unsigned long search_result;
    unsigned long query_result;

    if (!uae_ready) {
        report("ambtool: UAE interface has not been validated\n");
        return -1;
    }

    if (uae_runtime_get(&runtime) != 0)
        return -1;

    if (name == 0 || value == 0 || value_size < 2) {
        report("ambtool: invalid configuration query arguments\n");
        return -1;
    }

    if (value_size > UAE_OUTPUT_SIZE) {
        report("ambtool: configuration output buffer is too large\n");
        return -1;
    }

    name_length = 0;

    while (name[name_length] != '\0') {
        name_length++;

        if (name_length > UAE_KEY_MAX) {
            report("ambtool: configuration key is too long\n");
            return -1;
        }
    }

    if (name_length == 0) {
        report("ambtool: configuration key cannot be empty\n");
        return -1;
    }

    /*
     * Serialise the two-stage operation 82 search. The search cursor
     * is shared inside Amiberry, not private to this process.
     */
    lock_fd = open("/tmp/ambtool.lock", O_CREAT | O_RDWR, 0600);

    if (lock_fd < 0) {
        report("ambtool: cannot open configuration lock file\n");
        return -1;
    }

    lock.l_type = F_WRLCK;
    lock.l_whence = SEEK_SET;
    lock.l_start = 0;
    lock.l_len = 0;
    lock.l_pid = 0;

    if (fcntl(lock_fd, F_SETLKW, &lock) < 0) {
        report("ambtool: cannot acquire configuration lock\n");
        close(lock_fd);
        return -1;
    }

    /*
     * This is the first writable /dev/mem operation. It occurs only
     * after uae_validate() has accepted Amiberry 8.6.0 or later.
     */
    fd = open("/dev/mem", O_RDWR);

    if (fd < 0) {
        report("ambtool: cannot open /dev/mem for UAE Board buffers\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    mapping = mmap(
        (caddr_t)runtime.board_page,
        UAE_PAGE_SIZE,
        PROT_READ | PROT_WRITE,
        MAP_SHARED | MAP_FIXED,
        fd,
        (off_t)runtime.board_page
    );

    close(fd);

    if (mapping == (caddr_t)-1) {
        report("ambtool: cannot map UAE Board scratch page\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    if (mapping != (caddr_t)runtime.board_page) {
        report("ambtool: UAE Board mapping returned unexpected address\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    board = (volatile unsigned char *)mapping;

    /*
     * Save the exact scratch and stack areas we will use.
     * The rest of the UAE Board is left untouched.
     */
    for (i = 0; i < UAE_SCRATCH_SIZE; i++)
        saved_scratch[i] = board[UAE_SCRATCH_OFFSET + i];

    for (i = 0; i < UAE_STACK_SIZE; i++)
        saved_stack[i] = board[UAE_STACK_OFFSET + i];

    /*
     * Copy the key and empty second-stage parameter into guest memory.
     */
    for (i = 0; i <= name_length; i++)
        board[UAE_KEY_OFFSET + i] = (unsigned char)name[i];

    board[UAE_EMPTY_OFFSET] = 0;

    for (i = 0; i < value_size; i++)
        board[UAE_OUTPUT_OFFSET + i] = 0;

    /*
     * Stage 1:
     *   calltrap(82, -1, "cpu_model", 0, 0, 0)
     *
     * A return of -1 indicates the requested key was found.
     */
    search_result = uae_calltrap6(
        runtime.board_stack_top,
        runtime.hosttools_entry,
        82,
        0xFFFFFFFFUL,
        runtime.board_page + UAE_KEY_OFFSET,
        0,
        0,
        0
    );

    if (search_result != 0xFFFFFFFFUL) {
        report("ambtool: configuration key not found\n");

        for (i = 0; i < UAE_SCRATCH_SIZE; i++)
            board[UAE_SCRATCH_OFFSET + i] = saved_scratch[i];

        for (i = 0; i < UAE_STACK_SIZE; i++)
            board[UAE_STACK_OFFSET + i] = saved_stack[i];

        release_lock(lock_fd, &lock);
        return -1;
    }

    /*
     * Stage 2:
     *   calltrap(82, 0, "", 0, output, value_size)
     *
     * The return value is not used as the success indicator here:
     * our tested Amiberry 8.6.0 returns -1 while writing the value.
     * The output buffer itself is checked below.
     */
    query_result = uae_calltrap6(
        runtime.board_stack_top,
        runtime.hosttools_entry,
        82,
        0,
        runtime.board_page + UAE_EMPTY_OFFSET,
        0,
        runtime.board_page + UAE_OUTPUT_OFFSET,
        value_size
    );

    (void)query_result;

    /*
     * Copy output to ordinary AMIX process memory before restoring
     * the shared UAE Board scratch region.
     */
    value_length = 0;

    while (value_length < value_size) {
        value[value_length] = (char)board[
            UAE_OUTPUT_OFFSET + value_length
        ];

        if (value[value_length] == '\0')
            break;

        value_length++;
    }

    if (value_length < value_size)
        value[value_length] = '\0';

    for (i = 0; i < UAE_SCRATCH_SIZE; i++)
        board[UAE_SCRATCH_OFFSET + i] = saved_scratch[i];

    for (i = 0; i < UAE_STACK_SIZE; i++)
        board[UAE_STACK_OFFSET + i] = saved_stack[i];

    release_lock(lock_fd, &lock);

    if (value_length == 0) {
        report("ambtool: configuration query returned an empty value\n");
        return -1;
    }

    if (value_length >= value_size) {
        value[value_size - 1] = '\0';
        report("ambtool: configuration value was truncated\n");
        return -1;
    }

    return 0;
}

/*
 * List the configuration keys and their current values.
 *
 * Operation 82 accepts "*" as a wildcard configuration search. Amiberry
 * builds the search store from the active preferences and returns one
 * complete key=value line for each matching index. The cursor and UAE Board
 * buffers are shared, so this uses the same inter-process lock as config get.
 *
 * The 1408-byte output range occupies Board offsets 0x0200..0x077F. Preserve
 * both the normal 512-byte scratch range (0x0100..0x02FF) and the additional
 * tail (0x0300..0x077F), as well as the temporary dispatcher stack.
 */

/*
 * Print every matching value for one configuration key.
 *
 * Operation 82 maintains a shared indexed-search cursor. Stage 1
 * selects the exact key; stage 2 retrieves successive matching values.
 */
int uae_config_get_all(const char *name)
{
    int lock_fd;
    int fd;
    struct flock lock;
    caddr_t mapping;
    volatile unsigned char *board;
    uae_runtime runtime;

    unsigned char saved_scratch[UAE_SCRATCH_SIZE];
    unsigned char saved_stack[UAE_STACK_SIZE];

    unsigned long name_length;
    unsigned long i;
    unsigned long index;
    unsigned long length;
    unsigned long entries;
    unsigned long result;

    int status = -1;

    if (!uae_ready) {
        report("ambtool: UAE interface has not been validated\n");
        return -1;
    }

    if (uae_runtime_get(&runtime) != 0)
        return -1;

    if (name == 0) {
        report("ambtool: invalid configuration key\n");
        return -1;
    }

    name_length = 0;

    while (name[name_length] != '\0') {
        if (name[name_length] == '*') {
            report("ambtool: wildcard is not allowed for config get\n");
            return -1;
        }

        name_length++;

        if (name_length > UAE_KEY_MAX) {
            report("ambtool: configuration key is too long\n");
            return -1;
        }
    }

    if (name_length == 0) {
        report("ambtool: configuration key cannot be empty\n");
        return -1;
    }

    /*
     * Operation 82's search cursor and UAE Board memory are shared.
     * Use the same lock as config get and config list.
     */
    lock_fd = open("/tmp/ambtool.lock", O_CREAT | O_RDWR, 0600);

    if (lock_fd < 0) {
        report("ambtool: cannot open configuration lock file\n");
        return -1;
    }

    lock.l_type = F_WRLCK;
    lock.l_whence = SEEK_SET;
    lock.l_start = 0;
    lock.l_len = 0;
    lock.l_pid = 0;

    if (fcntl(lock_fd, F_SETLKW, &lock) < 0) {
        report("ambtool: cannot acquire configuration lock\n");
        close(lock_fd);
        return -1;
    }

    fd = open("/dev/mem", O_RDWR);

    if (fd < 0) {
        report("ambtool: cannot open /dev/mem for UAE Board buffers\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    mapping = mmap(
        (caddr_t)runtime.board_page,
        UAE_PAGE_SIZE,
        PROT_READ | PROT_WRITE,
        MAP_SHARED | MAP_FIXED,
        fd,
        (off_t)runtime.board_page
    );

    close(fd);

    if (mapping == (caddr_t)-1) {
        report("ambtool: cannot map UAE Board scratch page\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    if (mapping != (caddr_t)runtime.board_page) {
        report("ambtool: UAE Board mapping returned unexpected address\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    board = (volatile unsigned char *)mapping;

    /* Preserve the shared scratch and temporary dispatcher stack. */
    for (i = 0; i < UAE_SCRATCH_SIZE; i++)
        saved_scratch[i] = board[UAE_SCRATCH_OFFSET + i];

    for (i = 0; i < UAE_STACK_SIZE; i++)
        saved_stack[i] = board[UAE_STACK_OFFSET + i];

    /* Stage 1: initialise an exact-key indexed search. */
    for (i = 0; i <= name_length; i++)
        board[UAE_KEY_OFFSET + i] = (unsigned char)name[i];

    board[UAE_EMPTY_OFFSET] = 0;

    result = uae_calltrap6(
        runtime.board_stack_top,
        runtime.hosttools_entry,
        82,
        0xFFFFFFFFUL,
        runtime.board_page + UAE_KEY_OFFSET,
        0,
        0,
        0
    );

    if (result != 0xFFFFFFFFUL) {
        report("ambtool: cannot initialise configuration search\n");
        goto restore;
    }

    entries = 0;

    /*
     * Stage 2: retrieve every matching value by index.
     * One extra index detects normal end-of-results.
     */
    for (index = 0; index <= UAE_CONFIG_LIST_MAX_ENTRIES; index++) {
        for (i = 0; i < UAE_OUTPUT_SIZE; i++)
            board[UAE_OUTPUT_OFFSET + i] = 0;

        result = uae_calltrap6(
            runtime.board_stack_top,
            runtime.hosttools_entry,
            82,
            index,
            runtime.board_page + UAE_EMPTY_OFFSET,
            0,
            runtime.board_page + UAE_OUTPUT_OFFSET,
            UAE_OUTPUT_SIZE
        );

        if (result == 0xFFFFFFFFUL) {
            if (index >= UAE_CONFIG_LIST_MAX_ENTRIES) {
                report("ambtool: configuration key has too many values\n");
                goto restore;
            }

            length = 0;

            while (length < UAE_OUTPUT_SIZE &&
                   board[UAE_OUTPUT_OFFSET + length] != 0)
                length++;

            if (length >= UAE_OUTPUT_SIZE) {
                report("ambtool: configuration value is too long\n");
                goto restore;
            }

            /* Emit key=value, preserving one line per occurrence. */
            if (write_board_bytes(
                    board + UAE_KEY_OFFSET, name_length) != 0 ||
                write(1, "=", 1) != 1) {
                report("ambtool: cannot write configuration key\n");
                goto restore;
            }

            if (length > 0 &&
                write_board_bytes(
                    board + UAE_OUTPUT_OFFSET, length) != 0) {
                report("ambtool: cannot write configuration value\n");
                goto restore;
            }

            if (write(1, "\n", 1) != 1) {
                report("ambtool: cannot write configuration newline\n");
                goto restore;
            }

            entries++;
            continue;
        }

        /*
         * Amiberry returns zero when an indexed search reaches the end,
         * provided at least one index has been requested.
         */
        if (result == 0 && index > 0) {
            if (entries > 0) {
                status = 0;
            } else {
                report("ambtool: configuration key has no values\n");
            }
            break;
        }

        if (index == 0)
            report("ambtool: configuration key not found\n");
        else
            report("ambtool: configuration search failed\n");

        break;
    }

restore:
    for (i = 0; i < UAE_SCRATCH_SIZE; i++)
        board[UAE_SCRATCH_OFFSET + i] = saved_scratch[i];

    for (i = 0; i < UAE_STACK_SIZE; i++)
        board[UAE_STACK_OFFSET + i] = saved_stack[i];

    release_lock(lock_fd, &lock);
    return status;
}

int uae_config_list(void)
{
    int lock_fd;
    int fd;
    struct flock lock;
    caddr_t mapping;
    volatile unsigned char *board;
    uae_runtime runtime;

    unsigned char saved_scratch[UAE_SCRATCH_SIZE];
    unsigned char saved_tail[UAE_CONFIG_LIST_TAIL_SIZE];
    unsigned char saved_stack[UAE_STACK_SIZE];

    unsigned long index;
    unsigned long i;
    unsigned long length;
    unsigned long entries;
    unsigned long result;
    int has_equals;
    int status;

    if (!uae_ready) {
        report("ambtool: UAE interface has not been validated\n");
        return -1;
    }

    if (uae_runtime_get(&runtime) != 0)
        return -1;

    lock_fd = open("/tmp/ambtool.lock", O_CREAT | O_RDWR, 0600);

    if (lock_fd < 0) {
        report("ambtool: cannot open configuration lock file\n");
        return -1;
    }

    lock.l_type = F_WRLCK;
    lock.l_whence = SEEK_SET;
    lock.l_start = 0;
    lock.l_len = 0;
    lock.l_pid = 0;

    if (fcntl(lock_fd, F_SETLKW, &lock) < 0) {
        report("ambtool: cannot acquire configuration lock\n");
        close(lock_fd);
        return -1;
    }

    fd = open("/dev/mem", O_RDWR);

    if (fd < 0) {
        report("ambtool: cannot open /dev/mem for configuration listing\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    mapping = mmap(
        (caddr_t)runtime.board_page,
        UAE_PAGE_SIZE,
        PROT_READ | PROT_WRITE,
        MAP_SHARED | MAP_FIXED,
        fd,
        (off_t)runtime.board_page
    );

    close(fd);

    if (mapping == (caddr_t)-1) {
        report("ambtool: cannot map UAE Board for configuration listing\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    if (mapping != (caddr_t)runtime.board_page) {
        report("ambtool: UAE Board mapping returned unexpected address\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    board = (volatile unsigned char *)mapping;

    for (i = 0; i < UAE_SCRATCH_SIZE; i++)
        saved_scratch[i] = board[UAE_SCRATCH_OFFSET + i];

    for (i = 0; i < UAE_CONFIG_LIST_TAIL_SIZE; i++)
        saved_tail[i] = board[UAE_CONFIG_LIST_TAIL_OFFSET + i];

    for (i = 0; i < UAE_STACK_SIZE; i++)
        saved_stack[i] = board[UAE_STACK_OFFSET + i];

    /* Initialise the operation-82 search cursor with the wildcard "*". */
    board[UAE_KEY_OFFSET] = '*';
    board[UAE_KEY_OFFSET + 1] = 0;
    board[UAE_EMPTY_OFFSET] = 0;

    for (i = 0; i < UAE_CONFIG_LIST_OUTPUT_SIZE; i++)
        board[UAE_OUTPUT_OFFSET + i] = 0;

    result = uae_calltrap6(
        runtime.board_stack_top,
        runtime.hosttools_entry,
        82,
        0xFFFFFFFFUL,
        runtime.board_page + UAE_KEY_OFFSET,
        0,
        0,
        0
    );

    status = -1;
    entries = 0;

    if (result != 0xFFFFFFFFUL) {
        report("ambtool: cannot initialise Amiberry configuration listing\n");
        goto restore;
    }

    /* One extra index is requested so an exactly-full list ends cleanly. */
    for (index = 0; index <= UAE_CONFIG_LIST_MAX_ENTRIES; index++) {
        for (i = 0; i < UAE_CONFIG_LIST_OUTPUT_SIZE; i++)
            board[UAE_OUTPUT_OFFSET + i] = 0;

        result = uae_calltrap6(
            runtime.board_stack_top,
            runtime.hosttools_entry,
            82,
            index,
            runtime.board_page + UAE_EMPTY_OFFSET,
            0,
            runtime.board_page + UAE_OUTPUT_OFFSET,
            UAE_CONFIG_LIST_OUTPUT_SIZE
        );

        if (result == 0xFFFFFFFFUL) {
            if (index >= UAE_CONFIG_LIST_MAX_ENTRIES) {
                report("ambtool: configuration list exceeds the safety limit\n");
                goto restore;
            }

            length = 0;
            while (length < UAE_CONFIG_LIST_OUTPUT_SIZE &&
                   board[UAE_OUTPUT_OFFSET + length] != 0)
                length++;

            if (length >= UAE_CONFIG_LIST_OUTPUT_SIZE - 1) {
                report("ambtool: configuration entry is too long for the UAE Board buffer\n");
                goto restore;
            }

            /* cfgfile_save_options also emits section comments; omit them. */
            has_equals = 0;
            for (i = 0; i < length; i++) {
                if (board[UAE_OUTPUT_OFFSET + i] == '=') {
                    has_equals = 1;
                    break;
                }
            }

            if (length == 0 || !has_equals)
                continue;

            if (write_board_bytes(board + UAE_OUTPUT_OFFSET, length) != 0 ||
                write(1, "\n", 1) != 1) {
                report("ambtool: cannot write configuration listing to standard output\n");
                goto restore;
            }

            entries++;
            continue;
        }

        if (result == 0 && index > 0) {
            if (entries > 0)
                status = 0;
            else
                report("ambtool: Amiberry configuration listing is empty\n");
            break;
        }

        report("ambtool: Amiberry configuration listing query failed\n");
        break;
    }

restore:
    for (i = 0; i < UAE_CONFIG_LIST_TAIL_SIZE; i++)
        board[UAE_CONFIG_LIST_TAIL_OFFSET + i] = saved_tail[i];

    for (i = 0; i < UAE_SCRATCH_SIZE; i++)
        board[UAE_SCRATCH_OFFSET + i] = saved_scratch[i];

    for (i = 0; i < UAE_STACK_SIZE; i++)
        board[UAE_STACK_OFFSET + i] = saved_stack[i];

    release_lock(lock_fd, &lock);
    return status;
}

/*
 * Guard Amiberry Host Tools operations gated by currprefs.native_code.
 * Operation 82 is available without Native Code execution, so query the
 * live preference and fail closed before invoking any gated operation.
 */
int uae_require_native_code(void)
{
    char value[16];

    if (uae_validate(0) != 0)
        return -1;

    if (uae_config_get("native_code", value, sizeof(value)) != 0) {
        report("ambtool: cannot verify Native Code execution; refusing host operation\n");
        return -1;
    }

    if (value[0] == 't' && value[1] == 'r' && value[2] == 'u' &&
        value[3] == 'e' && value[4] == '\0')
        return 0;

    if (value[0] == 'f' && value[1] == 'a' && value[2] == 'l' &&
        value[3] == 's' && value[4] == 'e' && value[5] == '\0')
        report("ambtool: Native Code execution is disabled (native_code=false); refusing host operation\n");
    else
        report("ambtool: Native Code execution preference is unknown; refusing host operation\n");

    return -1;
}
