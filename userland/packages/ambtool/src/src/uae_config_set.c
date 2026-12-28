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

#define UAE_PAGE_SIZE        0x1000UL

#define UAE_COMMAND_OFFSET    0x0100UL
#define UAE_COMMAND_MAX       255UL

#define UAE_SCRATCH_OFFSET    0x0100UL
#define UAE_SCRATCH_SIZE      512UL
#define UAE_STACK_OFFSET      0x07C0UL
#define UAE_STACK_SIZE        64UL

static void report(const char *message)
{
    unsigned long length = 0;

    while (message[length] != '\0')
        length++;

    (void)write(2, message, length);
}

static void release_lock(int fd, struct flock *lock)
{
    lock->l_type = F_UNLCK;
    (void)fcntl(fd, F_SETLK, lock);
    close(fd);
}

static int valid_token(const char *text, unsigned long max_length, int allow_colon)
{
    unsigned long i;
    unsigned char ch;

    if (text == 0 || text[0] == '\0')
        return 0;

    for (i = 0; text[i] != '\0'; i++) {
        ch = (unsigned char)text[i];

        if (i >= max_length)
            return 0;

        if (!((ch >= 'a' && ch <= 'z') ||
              (ch >= 'A' && ch <= 'Z') ||
              (ch >= '0' && ch <= '9') ||
              ch == '_' || ch == '-' || ch == '.' ||
              (allow_colon && ch == ':')))
            return 0;
    }

    return 1;
}

/*
 * Set one simple configuration option.
 *
 * Amiberry's operation 82 expects the command as two tokens:
 *
 *     cpu_speed max
 *
 * The string, argument stack and all buffers are placed in UAE
 * Board RAM so that the ordinary dispatcher can access them.
 *
 * A return value of zero from operation 82 means the option was
 * accepted by execcmdline().
 */
int uae_config_set(const char *name, const char *value)
{
    int lock_fd;
    int fd;
    struct flock lock;
    caddr_t mapping;
    volatile unsigned char *board;
    uae_runtime runtime;

    unsigned char saved_scratch[UAE_SCRATCH_SIZE];
    unsigned char saved_stack[UAE_STACK_SIZE];

    char command[UAE_COMMAND_MAX + 1];

    unsigned long name_length;
    unsigned long value_length;
    unsigned long command_length;
    unsigned long i;

    unsigned long result;

    if (uae_validate(0) != 0)
        return -1;

    if (uae_runtime_get(&runtime) != 0)
        return -1;

    if (!valid_token(name, 63, 0) || !valid_token(value, 127, 1)) {
        report("ambtool: invalid configuration key or value token\n");
        return -1;
    }

    name_length = 0;
    while (name[name_length] != '\0')
        name_length++;

    value_length = 0;
    while (value[value_length] != '\0')
        value_length++;

    command_length = name_length + 1 + value_length;

    if (command_length > UAE_COMMAND_MAX) {
        report("ambtool: configuration command is too long\n");
        return -1;
    }

    /*
     * Build the two-token command line.
     */
    for (i = 0; i < name_length; i++)
        command[i] = name[i];

    command[name_length] = ' ';

    for (i = 0; i < value_length; i++)
        command[name_length + 1 + i] = value[i];

    command[command_length] = '\0';

    /*
     * Share the same lock as config get. Operation 82 has global
     * search state and the UAE Board scratch area is shared.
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
     * Version validation has already succeeded before this
     * writable /dev/mem mapping is attempted.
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

    if (mapping == (caddr_t)-1 ||
        mapping != (caddr_t)runtime.board_page) {
        report("ambtool: cannot map UAE Board scratch page\n");
        release_lock(lock_fd, &lock);
        return -1;
    }

    board = (volatile unsigned char *)mapping;

    /*
     * Save the scratch and stack areas.
     */
    for (i = 0; i < UAE_SCRATCH_SIZE; i++)
        saved_scratch[i] = board[UAE_SCRATCH_OFFSET + i];

    for (i = 0; i < UAE_STACK_SIZE; i++)
        saved_stack[i] = board[UAE_STACK_OFFSET + i];

    /*
     * Copy the command to guest-visible memory.
     */
    for (i = 0; i <= command_length; i++)
        board[UAE_COMMAND_OFFSET + i] = (unsigned char)command[i];

    /*
     * Operation 82, mode -1:
     *
     * With two command-line tokens, Amiberry runs execcmdline()
     * and applies the option to changed_prefs.
     */
    result = uae_calltrap6(
        runtime.board_stack_top,
        runtime.hosttools_entry,
        82,
        0xFFFFFFFFUL,
        runtime.board_page + UAE_COMMAND_OFFSET,
        0,
        0,
        0
    );

    /*
     * Restore shared guest memory regardless of the dispatcher
     * result.
     */
    for (i = 0; i < UAE_SCRATCH_SIZE; i++)
        board[UAE_SCRATCH_OFFSET + i] = saved_scratch[i];

    for (i = 0; i < UAE_STACK_SIZE; i++)
        board[UAE_STACK_OFFSET + i] = saved_stack[i];

    release_lock(lock_fd, &lock);

    if (result != 0) {
        report("ambtool: Amiberry rejected the configuration change; result=");
        return -1;
    }

    return 0;
}
