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
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <signal.h>

#include "uae.h"

#define UAE_PAGE_SIZE          0x00001000UL

#define DISK_DATA_OFFSET        0x0100UL
#define DISK_STACK_OFFSET       0x07C0UL
#define DISK_STACK_SIZE         64UL
#define DISK_DRIVE_COUNT        4
#define DISK_PATH_SIZE          256
#define DISK_STATE_SIZE         (8UL * 4UL + 4UL + 4UL * DISK_PATH_SIZE)
#define DISK_EJECT_TIMEOUT      3
#define DISK_INSERT_TIMEOUT     8
#define DISK_CHANGE_DELAY       2

typedef char disk_uint_size_check[(sizeof(unsigned int) == 4) ? 1 : -1];

typedef struct disk_uae_state {
    unsigned int version;
    unsigned int chipmemsize;
    unsigned int slowmemsize;
    unsigned int fastmemsize;
    unsigned int framerate;
    unsigned int do_output_sound;
    unsigned int do_fake_joystick;
    unsigned int keyboard;
    unsigned char disk_in[DISK_DRIVE_COUNT];
    char image[DISK_DRIVE_COUNT][DISK_PATH_SIZE];
} disk_uae_state;

typedef char disk_state_size_check[(sizeof(disk_uae_state) == DISK_STATE_SIZE) ? 1 : -1];

struct disk_context {
    int lock_fd;
    struct flock lock;
    uae_runtime runtime;
    volatile unsigned char *board;
    unsigned char saved_data[DISK_STATE_SIZE];
    unsigned char saved_stack[DISK_STACK_SIZE];
};

static struct disk_context disk_ctx;
static volatile sig_atomic_t disk_interrupted;

static void disk_report(const char *message);

static void disk_signal_handler(int signal_number)
{
    (void)signal_number;
    disk_interrupted = 1;
}

static int disk_wait(unsigned int seconds)
{
    while (seconds != 0 && !disk_interrupted)
        seconds = sleep(seconds);

    if (disk_interrupted) {
        disk_report("***Break\n");
        return -1;
    }

    return 0;
}

static void disk_report(const char *message)
{
    unsigned long length = 0;

    while (message[length] != '\0')
        length++;

    (void)write(2, message, length);
}

static void disk_write_text(const char *message)
{
    unsigned long length = 0;

    while (message[length] != '\0')
        length++;

    while (length != 0) {
        int written = (int)write(1, message, length);
        if (written <= 0)
            return;
        message += written;
        length -= (unsigned long)written;
    }
}

static int disk_append_text(char *buffer,
                            unsigned long capacity,
                            unsigned long *length,
                            const char *text)
{
    if (capacity == 0 || *length >= capacity)
        return -1;

    while (*text != '\0') {
        if (*length + 1 >= capacity)
            return -1;

        buffer[*length] = *text++;
        (*length)++;
    }

    buffer[*length] = '\0';
    return 0;
}

static int disk_append_drive(char *buffer,
                             unsigned long capacity,
                             unsigned long *length,
                             int drive)
{
    char digit[2];

    if (drive < 0 || drive >= DISK_DRIVE_COUNT)
        return -1;

    digit[0] = (char)('0' + drive);
    digit[1] = '\0';

    return disk_append_text(buffer, capacity, length, digit);
}

static int disk_format_drive_line(char *buffer,
                                  unsigned long capacity,
                                  int drive,
                                  const char *image,
                                  const char *suffix)
{
    unsigned long length = 0;

    if (capacity == 0)
        return -1;

    buffer[0] = '\0';

    if (disk_append_text(buffer, capacity, &length, "DF") != 0 ||
        disk_append_drive(buffer, capacity, &length, drive) != 0 ||
        disk_append_text(buffer, capacity, &length, ": ") != 0 ||
        disk_append_text(buffer, capacity, &length, image) != 0 ||
        disk_append_text(buffer, capacity, &length, suffix) != 0 ||
        disk_append_text(buffer, capacity, &length, "\n") != 0)
        return -1;

    return 0;
}

static int disk_format_insert_message(char *buffer,
                                      unsigned long capacity,
                                      int drive,
                                      const char *path)
{
    unsigned long length = 0;

    if (capacity == 0)
        return -1;

    buffer[0] = '\0';

    if (disk_append_text(buffer, capacity, &length, "Inserted ") != 0 ||
        disk_append_text(buffer, capacity, &length, path) != 0 ||
        disk_append_text(buffer, capacity, &length, " in DF") != 0 ||
        disk_append_drive(buffer, capacity, &length, drive) != 0 ||
        disk_append_text(buffer, capacity, &length, ":\n") != 0)
        return -1;

    return 0;
}

static int disk_format_eject_message(char *buffer,
                                     unsigned long capacity,
                                     int drive)
{
    unsigned long length = 0;

    if (capacity == 0)
        return -1;

    buffer[0] = '\0';

    if (disk_append_text(buffer, capacity, &length, "Ejected DF") != 0 ||
        disk_append_drive(buffer, capacity, &length, drive) != 0 ||
        disk_append_text(buffer, capacity, &length, ":\n") != 0)
        return -1;

    return 0;
}

static void disk_release_lock(void)
{
    if (disk_ctx.lock_fd >= 0) {
        disk_ctx.lock.l_type = F_UNLCK;
        (void)fcntl(disk_ctx.lock_fd, F_SETLK, &disk_ctx.lock);
        (void)close(disk_ctx.lock_fd);
        disk_ctx.lock_fd = -1;
    }
}

static int disk_context_open(void)
{
    int fd;
    caddr_t mapping;
    unsigned long i;

    disk_ctx.lock_fd = -1;
    disk_ctx.board = 0;

    if (uae_validate(0) != 0)
        return -1;

    if (uae_runtime_get(&disk_ctx.runtime) != 0)
        return -1;

    disk_ctx.lock_fd = open("/tmp/ambtool.lock", O_CREAT | O_RDWR, 0600);
    if (disk_ctx.lock_fd < 0) {
        disk_report("ambtool: cannot open UAE Board lock file\n");
        return -1;
    }

    disk_ctx.lock.l_type = F_WRLCK;
    disk_ctx.lock.l_whence = SEEK_SET;
    disk_ctx.lock.l_start = 0;
    disk_ctx.lock.l_len = 0;
    disk_ctx.lock.l_pid = 0;

    if (fcntl(disk_ctx.lock_fd, F_SETLKW, &disk_ctx.lock) < 0) {
        disk_report("ambtool: cannot acquire UAE Board lock\n");
        disk_release_lock();
        return -1;
    }

    fd = open("/dev/mem", O_RDWR);
    if (fd < 0) {
        disk_report("ambtool: cannot open /dev/mem for UAE Board access\n");
        disk_release_lock();
        return -1;
    }

    mapping = mmap(
        (caddr_t)disk_ctx.runtime.board_page,
        UAE_PAGE_SIZE,
        PROT_READ | PROT_WRITE,
        MAP_SHARED | MAP_FIXED,
        fd,
        (off_t)disk_ctx.runtime.board_page
    );
    (void)close(fd);

    if (mapping == (caddr_t)-1 || mapping != (caddr_t)disk_ctx.runtime.board_page) {
        disk_report("ambtool: cannot map UAE Board disk-control page\n");
        disk_release_lock();
        return -1;
    }

    disk_ctx.board = (volatile unsigned char *)mapping;

    for (i = 0; i < DISK_STATE_SIZE; i++)
        disk_ctx.saved_data[i] = disk_ctx.board[DISK_DATA_OFFSET + i];

    for (i = 0; i < DISK_STACK_SIZE; i++)
        disk_ctx.saved_stack[i] = disk_ctx.board[DISK_STACK_OFFSET + i];

    return 0;
}

static void disk_context_close(void)
{
    unsigned long i;

    if (disk_ctx.board != 0) {
        for (i = 0; i < DISK_STATE_SIZE; i++)
            disk_ctx.board[DISK_DATA_OFFSET + i] = disk_ctx.saved_data[i];

        for (i = 0; i < DISK_STACK_SIZE; i++)
            disk_ctx.board[DISK_STACK_OFFSET + i] = disk_ctx.saved_stack[i];

        disk_ctx.board = 0;
    }

    disk_release_lock();
}

static unsigned long disk_dispatch(unsigned long operation,
                                   unsigned long arg1,
                                   unsigned long arg2)
{
    return uae_calltrap6(
        disk_ctx.runtime.board_stack_top,
        disk_ctx.runtime.hosttools_entry,
        operation,
        arg1,
        arg2,
        0,
        0,
        0
    );
}

static int disk_read_state(disk_uae_state *state)
{
    unsigned long result;
    unsigned long i;
    unsigned char *destination = (unsigned char *)state;

    result = disk_dispatch(1, disk_ctx.runtime.board_page + DISK_DATA_OFFSET, 0);
    if (result != 1) {
        disk_report("ambtool: Amiberry could not report floppy drive state\n");
        return -1;
    }

    for (i = 0; i < DISK_STATE_SIZE; i++)
        destination[i] = disk_ctx.board[DISK_DATA_OFFSET + i];

    state->image[0][DISK_PATH_SIZE - 1] = '\0';
    state->image[1][DISK_PATH_SIZE - 1] = '\0';
    state->image[2][DISK_PATH_SIZE - 1] = '\0';
    state->image[3][DISK_PATH_SIZE - 1] = '\0';
    return 0;
}

static int disk_validate_image_path(const char *path, int allow_empty)
{
    unsigned long length = 0;

    if (path == 0 || (!allow_empty && path[0] == '\0')) {
        disk_report("ambtool: disk image path cannot be empty\n");
        return -1;
    }

    while (path[length] != '\0') {
        unsigned char c = (unsigned char)path[length];
        if (c < 0x20 || c == 0x7f) {
            disk_report("ambtool: disk image path contains a control character\n");
            return -1;
        }
        length++;
        if (length >= DISK_PATH_SIZE) {
            disk_report("ambtool: disk image path exceeds Amiberry's 255-byte limit\n");
            return -1;
        }
    }

    return 0;
}

static int disk_set_image(int drive, const char *path)
{
    unsigned long length = 0;
    unsigned long i;
    unsigned long result;

    if (disk_validate_image_path(path, 1) != 0)
        return -1;

    while (path[length] != '\0')
        length++;

    for (i = 0; i <= length; i++)
        disk_ctx.board[DISK_DATA_OFFSET + i] = (unsigned char)path[i];

    result = disk_dispatch(
        5,
        disk_ctx.runtime.board_page + DISK_DATA_OFFSET,
        (unsigned long)drive
    );

    if (result != 1) {
        disk_report("ambtool: Amiberry rejected the disk image request\n");
        return -1;
    }

    return 0;
}

static int disk_eject_and_wait(int drive)
{
    disk_uae_state state;
    int poll;

    if (disk_set_image(drive, "") != 0)
        return -1;

    for (poll = 0; poll < DISK_EJECT_TIMEOUT; poll++) {
        if (disk_read_state(&state) != 0)
            return -1;

        if (!state.disk_in[drive] && state.image[drive][0] == '\0')
            return 0;

        if (poll + 1 < DISK_EJECT_TIMEOUT && disk_wait(1) != 0)
            return -1;
    }

    disk_report("ambtool: floppy drive did not become empty\n");
    return -1;
}

static int disk_drive_type(int drive, long *type)
{
    char option[24];
    char value[32];
    char *end;

    if (drive < 0 || drive >= DISK_DRIVE_COUNT)
        return -1;

    (void)strcpy(option, "floppy");
    option[6] = (char)('0' + drive);
    (void)strcpy(option + 7, "type");

    if (uae_config_get(option, value, sizeof(value)) != 0) {
        disk_report("ambtool: cannot read floppy drive type from Amiberry\n");
        return -1;
    }

    *type = strtol(value, &end, 10);
    if (end == value || *end != '\0') {
        disk_report("ambtool: Amiberry returned an invalid floppy drive type\n");
        return -1;
    }

    return 0;
}

static int disk_parse_drive(const char *text)
{
    unsigned long length;
    int first;
    int second;
    int third;

    if (text == 0 || text[0] == '\0')
        return -1;

    length = (unsigned long)strlen(text);
    if (length == 1 && text[0] >= '0' && text[0] <= '3')
        return text[0] - '0';

    if (length != 3 && length != 4)
        return -1;

    first = text[0];
    second = text[1];
    third = text[2];

    if (first >= 'a' && first <= 'z')
        first -= 'a' - 'A';
    if (second >= 'a' && second <= 'z')
        second -= 'a' - 'A';

    if (first != 'D' || second != 'F' || third < '0' || third > '3')
        return -1;

    if (length == 3 || (length == 4 && text[3] == ':'))
        return third - '0';

    return -1;
}

static int disk_list(void)
{
    long types[DISK_DRIVE_COUNT];
    disk_uae_state state;
    char line[DISK_PATH_SIZE + 48];
    int drive;

    for (drive = 0; drive < DISK_DRIVE_COUNT; drive++) {
        if (disk_drive_type(drive, &types[drive]) != 0)
            return 1;
    }

    if (disk_context_open() != 0)
        return 1;

    if (disk_read_state(&state) != 0) {
        disk_context_close();
        return 1;
    }

    for (drive = 0; drive < DISK_DRIVE_COUNT; drive++) {
        const char *image;
        const char *suffix;

        if (types[drive] < 0) {
            image = "(no drive)";
            suffix = "";
        } else if (state.image[drive][0] == '\0') {
            image = "(empty)";
            suffix = "";
        } else {
            image = state.image[drive];
            suffix = state.disk_in[drive] ? "" : " (not loaded)";
        }

        if (disk_format_drive_line(line, sizeof(line), drive,
                                   image, suffix) != 0) {
            disk_report("ambtool: cannot format floppy drive status\n");
            disk_context_close();
            return 1;
        }

        disk_write_text(line);
    }

    disk_context_close();
    return 0;
}

static int disk_insert(int drive, const char *path)
{
    long type;
    disk_uae_state state;
    int had_disk;
    int poll;

    if (disk_drive_type(drive, &type) != 0)
        return 1;
    if (type < 0) {
        disk_report("ambtool: selected floppy drive does not exist in this configuration\n");
        return 1;
    }
    /* Validate before ejecting anything currently in the selected drive. */
    if (disk_validate_image_path(path, 0) != 0)
        return 1;
    if (disk_context_open() != 0)
        return 1;

    if (disk_read_state(&state) != 0) {
        disk_context_close();
        return 1;
    }

    if (state.disk_in[drive] && strcmp(state.image[drive], path) == 0) {
        disk_write_text("Disk image is already inserted.\n");
        disk_context_close();
        return 0;
    }

    had_disk = state.disk_in[drive] != 0;
    if (had_disk || state.image[drive][0] != '\0') {
        if (disk_eject_and_wait(drive) != 0) {
            disk_context_close();
            return 1;
        }
        if (had_disk && disk_wait(DISK_CHANGE_DELAY) != 0) {
            disk_context_close();
            return 1;
        }
    }

    if (disk_set_image(drive, path) != 0) {
        disk_context_close();
        return 1;
    }

    for (poll = 0; poll < DISK_INSERT_TIMEOUT; poll++) {
        if (disk_read_state(&state) != 0) {
            disk_context_close();
            return 1;
        }

        if (state.disk_in[drive] && strcmp(state.image[drive], path) == 0) {
            char message[DISK_PATH_SIZE + 48];

            if (disk_format_insert_message(message, sizeof(message),
                                           drive, path) != 0) {
                disk_report("ambtool: cannot format disk insertion status\n");
                disk_context_close();
                return 1;
            }

            disk_write_text(message);
            disk_context_close();
            return 0;
        }

        if (poll + 1 < DISK_INSERT_TIMEOUT && disk_wait(1) != 0) {
            (void)disk_set_image(drive, "");
            disk_context_close();
            return 1;
        }
    }

    (void)disk_set_image(drive, "");
    disk_report("ambtool: Amiberry could not load the disk image; check the host path and image format\n");
    disk_context_close();
    return 1;
}

static int disk_eject(int drive)
{
    long type;

    if (disk_drive_type(drive, &type) != 0)
        return 1;
    if (type < 0) {
        disk_report("ambtool: selected floppy drive does not exist in this configuration\n");
        return 1;
    }

    if (disk_context_open() != 0)
        return 1;

    if (disk_eject_and_wait(drive) != 0) {
        disk_context_close();
        return 1;
    }

    {
        char message[48];

        if (disk_format_eject_message(message, sizeof(message), drive) != 0) {
            disk_report("ambtool: cannot format disk ejection status\n");
            disk_context_close();
            return 1;
        }

        disk_write_text(message);
    }

    disk_context_close();
    return 0;
}

static void disk_usage(void)
{
    disk_write_text(
        "Usage:\n"
        "  ambtool disk\n"
        "  ambtool disk insert <drive> <host-image-path>\n"
        "  ambtool disk eject <drive>\n"
        "Drive: 0-3 or DF0:-DF3:. Image path is on the Amiberry host.\n"
        "The disk command uses UAE resource access and does not require native_code.\n"
    );
}

int uae_disk_command(int argc, char **argv)
{
    int drive;

    disk_interrupted = 0;
    (void)signal(SIGINT, disk_signal_handler);

    if (argc == 1 || (argc == 2 && strcmp(argv[1], "list") == 0))
        return disk_list();

    if (strcmp(argv[1], "?") == 0 || strcmp(argv[1], "help") == 0) {
        if (argc != 2) {
            disk_usage();
            return 2;
        }
        disk_usage();
        return 0;
    }

    if (strcmp(argv[1], "insert") == 0) {
        if (argc != 4) {
            disk_usage();
            return 2;
        }
        drive = disk_parse_drive(argv[2]);
        if (drive < 0) {
            disk_report("ambtool: invalid drive (use 0-3 or DF0:-DF3:)\n");
            return 2;
        }
        return disk_insert(drive, argv[3]);
    }

    if (strcmp(argv[1], "eject") == 0) {
        if (argc != 3) {
            disk_usage();
            return 2;
        }
        drive = disk_parse_drive(argv[2]);
        if (drive < 0) {
            disk_report("ambtool: invalid drive (use 0-3 or DF0:-DF3:)\n");
            return 2;
        }
        return disk_eject(drive);
    }

    disk_report("ambtool: unknown disk command\n");
    disk_usage();
    return 2;
}
