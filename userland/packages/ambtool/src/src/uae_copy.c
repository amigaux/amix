/*
 * Based on Host-Tools, https://github.com/BlitterStudio/host-tools
 * Copyright (C) 2020-2026 Dimitris Panokostas
 * Ported to Amiga UNIX in 2026 by SonnyJim, with the help of an LLM.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include <sys/types.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <stdio.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>

#include "uae.h"

/*
 * AMIX host-copy and host-clipboard support for Amiberry 8.6.0.
 *
 * All pointers passed to the UAE dispatcher refer to UAE Board RAM.  The
 * temporary guest stack, command string and transfer buffer are kept inside
 * the writable UAE Board pages discovered through AutoConfig.
 * The first page holds the 4 KiB transfer buffer; the second retains
 * the command string and temporary guest stack.
 *
 * This implementation targets a POSIX Amiberry host (Linux in the
 * supported AMIX setup) and uses explicit file paths. Transfers are limited
 * to signed 32-bit file sizes and use 4 KiB chunks.
 */
#define UAE_PAGE_SIZE          0x00001000UL
#define UAE_MAPPING_SIZE        (2UL * UAE_PAGE_SIZE)

#define UAE_COMMAND_OFFSET      0x0100UL
#define UAE_COMMAND_SIZE        0x0600UL
#define UAE_STACK_OFFSET        0x07C0UL
#define UAE_STACK_SIZE          64UL
#define UAE_BUFFER_OFFSET       0x0000UL
#define UAE_BUFFER_SIZE         4096UL

#define UAE_HOST_OPEN_PIPE      95UL
#define UAE_HOST_READ           91UL
#define UAE_HOST_WRITE          92UL
#define UAE_HOST_CLOSE          93UL
#define UAE_HOST_STATUS         94UL

#define HOST_STATUS_INVALID     0UL
#define HOST_STATUS_RUNNING     1UL
#define HOST_STATUS_EXITED      0x80000000UL

#define COPY_MAX_FILE_SIZE      0x7FFFFFFFUL
#define COPY_IDLE_LIMIT         120UL
#define COPY_PATH_SIZE          768UL
#define COPY_TEMP_SIZE          832UL
#define COPY_REPLY_SIZE         256UL

struct copy_context {
    int lock_fd;
    int native_code_checked;
    struct flock lock;
    uae_runtime runtime;
    volatile unsigned char *board;
    volatile unsigned char *buffer_board;
    unsigned char saved_command[UAE_COMMAND_SIZE];
    unsigned char saved_buffer[UAE_BUFFER_SIZE];
    unsigned char saved_stack[UAE_STACK_SIZE];
};

struct string_builder {
    char *text;
    unsigned long used;
    unsigned long capacity;
};

struct reply_state {
    char data[COPY_REPLY_SIZE];
    unsigned long used;
};

static struct copy_context copy_ctx;
static struct reply_state copy_replies;
static unsigned char copy_buffer[UAE_BUFFER_SIZE];
static char copy_command[UAE_COMMAND_SIZE];
static char copy_temp_path[COPY_TEMP_SIZE];
static char copy_path[COPY_PATH_SIZE];
static char copy_basename[COPY_PATH_SIZE];

static void copy_write_text(int fd, const char *text)
{
    unsigned long length;
    int written;

    length = 0;
    while (text[length] != '\0')
        length++;

    while (length != 0) {
        written = (int)write(fd, text, length);
        if (written < 0 && errno == EINTR)
            continue;
        if (written <= 0)
            return;
        text += written;
        length -= (unsigned long)written;
    }
}

static void copy_report(const char *text)
{
    copy_write_text(2, text);
}

static unsigned long copy_strlen(const char *text)
{
    unsigned long length;

    length = 0;
    if (text == 0)
        return 0;
    while (text[length] != '\0')
        length++;
    return length;
}

static int copy_path_valid(const char *path)
{
    unsigned long i;
    unsigned char ch;

    if (path == 0 || path[0] == '\0')
        return 0;

    for (i = 0; path[i] != '\0'; i++) {
        ch = (unsigned char)path[i];
        if (i >= COPY_PATH_SIZE - 1 || ch < 0x20 || ch == 0x7F)
            return 0;
    }
    return 1;
}

static void copy_release_lock(int fd, struct flock *lock)
{
    if (fd < 0)
        return;
    lock->l_type = F_UNLCK;
    (void)fcntl(fd, F_SETLK, lock);
    (void)close(fd);
}

static int copy_context_open(void)
{
    int fd;
    caddr_t mapping;
    unsigned long i;

    copy_ctx.lock_fd = -1;
    copy_ctx.board = 0;
    copy_ctx.buffer_board = 0;
    copy_ctx.native_code_checked = 0;

    if (uae_validate(0) != 0)
        return -1;
    if (uae_require_native_code() != 0)
        return -1;

    if (uae_runtime_get(&copy_ctx.runtime) != 0)
        return -1;

    copy_ctx.lock_fd = open("/tmp/ambtool.lock", O_CREAT | O_RDWR, 0600);
    if (copy_ctx.lock_fd < 0) {
        copy_report("ambtool: cannot open UAE Board lock file\n");
        return -1;
    }

    copy_ctx.lock.l_type = F_WRLCK;
    copy_ctx.lock.l_whence = SEEK_SET;
    copy_ctx.lock.l_start = 0;
    copy_ctx.lock.l_len = 0;
    copy_ctx.lock.l_pid = 0;

    if (fcntl(copy_ctx.lock_fd, F_SETLKW, &copy_ctx.lock) < 0) {
        copy_report("ambtool: cannot acquire UAE Board lock\n");
        (void)close(copy_ctx.lock_fd);
        copy_ctx.lock_fd = -1;
        return -1;
    }

    fd = open("/dev/mem", O_RDWR);
    if (fd < 0) {
        copy_report("ambtool: cannot open /dev/mem for UAE Board buffers\n");
        copy_release_lock(copy_ctx.lock_fd, &copy_ctx.lock);
        copy_ctx.lock_fd = -1;
        return -1;
    }

    mapping = mmap(
        (caddr_t)copy_ctx.runtime.buffer_page,
        UAE_MAPPING_SIZE,
        PROT_READ | PROT_WRITE,
        MAP_SHARED | MAP_FIXED,
        fd,
        (off_t)copy_ctx.runtime.buffer_page
    );
    (void)close(fd);

    if (mapping == (caddr_t)-1 || mapping != (caddr_t)copy_ctx.runtime.buffer_page) {
        copy_report("ambtool: cannot map UAE Board transfer and scratch pages\n");
        copy_release_lock(copy_ctx.lock_fd, &copy_ctx.lock);
        copy_ctx.lock_fd = -1;
        return -1;
    }

    copy_ctx.buffer_board = (volatile unsigned char *)mapping;
    copy_ctx.board = copy_ctx.buffer_board + UAE_PAGE_SIZE;

    for (i = 0; i < UAE_COMMAND_SIZE; i++)
        copy_ctx.saved_command[i] = copy_ctx.board[UAE_COMMAND_OFFSET + i];
    for (i = 0; i < UAE_BUFFER_SIZE; i++)
        copy_ctx.saved_buffer[i] = copy_ctx.buffer_board[UAE_BUFFER_OFFSET + i];
    for (i = 0; i < UAE_STACK_SIZE; i++)
        copy_ctx.saved_stack[i] = copy_ctx.board[UAE_STACK_OFFSET + i];

    copy_ctx.native_code_checked = 1;
    return 0;
}

static void copy_context_close(void)
{
    unsigned long i;
    copy_ctx.native_code_checked = 0;

    if (copy_ctx.board != 0) {
        for (i = 0; i < UAE_COMMAND_SIZE; i++)
            copy_ctx.board[UAE_COMMAND_OFFSET + i] = copy_ctx.saved_command[i];
        for (i = 0; i < UAE_BUFFER_SIZE; i++)
            copy_ctx.buffer_board[UAE_BUFFER_OFFSET + i] = copy_ctx.saved_buffer[i];
        for (i = 0; i < UAE_STACK_SIZE; i++)
            copy_ctx.board[UAE_STACK_OFFSET + i] = copy_ctx.saved_stack[i];
        /* Mapping is released automatically when this process exits. */
        copy_ctx.board = 0;
        copy_ctx.buffer_board = 0;
    }

    if (copy_ctx.lock_fd >= 0) {
        copy_release_lock(copy_ctx.lock_fd, &copy_ctx.lock);
        copy_ctx.lock_fd = -1;
    }
}

static void copy_board_write(unsigned long offset, const unsigned char *source,
                             unsigned long length)
{
    unsigned long i;

    for (i = 0; i < length; i++)
        copy_ctx.board[offset + i] = source[i];
}

static void copy_transfer_buffer_write(unsigned long offset,
                                       const unsigned char *source,
                                       unsigned long length)
{
    unsigned long i;

    for (i = 0; i < length; i++)
        copy_ctx.buffer_board[offset + i] = source[i];
}

static void copy_transfer_buffer_read(unsigned char *destination,
                                      unsigned long offset,
                                      unsigned long length)
{
    unsigned long i;

    for (i = 0; i < length; i++)
        destination[i] = copy_ctx.buffer_board[offset + i];
}

static unsigned long copy_dispatch(unsigned long operation,
                                   unsigned long arg1,
                                   unsigned long arg2,
                                   unsigned long arg3)
{
    if (((operation >= 88 && operation <= 95 && operation != 93) ||
         operation == 97) && !copy_ctx.native_code_checked) {
        copy_report(
            "ambtool: Native Code guard has not passed; refusing dispatcher operation\n");
        if (operation == 91 || operation == 92)
            return 0xFFFFFFFFUL;
        return 0;
    }
    return uae_calltrap6(
        copy_ctx.runtime.board_stack_top,
        copy_ctx.runtime.hosttools_entry,
        operation,
        arg1,
        arg2,
        arg3,
        0,
        0
    );
}

static long copy_pipe_read(unsigned long handle, unsigned long size)
{
    unsigned long result;

    result = copy_dispatch(
        UAE_HOST_READ,
        handle,
        copy_ctx.runtime.buffer_page + UAE_BUFFER_OFFSET,
        size
    );

    if ((long)result > 0) {
        if (result > size)
            return -1;
        copy_transfer_buffer_read(copy_buffer, UAE_BUFFER_OFFSET, result);
    }

    return (long)result;
}

static unsigned long copy_pipe_status(unsigned long handle)
{
    return copy_dispatch(UAE_HOST_STATUS, handle, 0, 0);
}

static int copy_wait_idle(unsigned long handle, unsigned long *idle)
{
    unsigned long status;

    status = copy_pipe_status(handle);
    if (status == HOST_STATUS_INVALID) {
        copy_report("ambtool: host pipe session became invalid; check Native Code execution\n");
        return -1;
    }

    if ((status & HOST_STATUS_EXITED) != 0)
        return 0;

    if (status != HOST_STATUS_RUNNING) {
        copy_report("ambtool: unexpected host pipe status\n");
        return -1;
    }

    (*idle)++;
    if (*idle > COPY_IDLE_LIMIT) {
        copy_report("ambtool: timed out waiting for the host pipe\n");
        return -1;
    }

    (void)sleep(1);
    return 0;
}

static int copy_pipe_open(const char *command, unsigned long *handle)
{
    unsigned long length;
    unsigned long result;

    length = copy_strlen(command);
    if (length == 0 || length >= UAE_COMMAND_SIZE) {
        copy_report("ambtool: generated host command is empty or too long\n");
        return -1;
    }

    copy_board_write(UAE_COMMAND_OFFSET, (const unsigned char *)command,
                     length + 1);

    result = copy_dispatch(
        UAE_HOST_OPEN_PIPE,
        copy_ctx.runtime.board_page + UAE_COMMAND_OFFSET,
        0,
        0
    );

    if (result == 0) {
        copy_report("ambtool: cannot open host pipe; enable Native Code execution in Amiberry\n");
        return -1;
    }

    *handle = result;
    return 0;
}

static void copy_pipe_close(unsigned long handle)
{
    if (handle != 0)
        (void)copy_dispatch(UAE_HOST_CLOSE, handle, 0, 0);
}

static int builder_append(struct string_builder *builder, const char *text)
{
    unsigned long length;
    unsigned long i;

    length = copy_strlen(text);
    if (builder->used + length >= builder->capacity)
        return 0;

    for (i = 0; i < length; i++)
        builder->text[builder->used++] = text[i];
    builder->text[builder->used] = '\0';
    return 1;
}

static int builder_append_char(struct string_builder *builder, char ch)
{
    if (builder->used + 1 >= builder->capacity)
        return 0;
    builder->text[builder->used++] = ch;
    builder->text[builder->used] = '\0';
    return 1;
}

static int builder_append_shell_quoted(struct string_builder *builder,
                                       const char *text)
{
    unsigned long i;
    unsigned char ch;

    if (!builder_append_char(builder, '\''))
        return 0;

    for (i = 0; text[i] != '\0'; i++) {
        ch = (unsigned char)text[i];
        if (ch < 0x20 || ch == 0x7F)
            return 0;
        if (ch == '\'') {
            if (!builder_append(builder, "'\\''"))
                return 0;
        } else {
            if (!builder_append_char(builder, text[i]))
                return 0;
        }
    }

    return builder_append_char(builder, '\'');
}

static int builder_append_host_path(struct string_builder *builder,
                                    const char *path)
{
    if (path[0] == '~' && (path[1] == '\0' || path[1] == '/')) {
        if (!builder_append(builder, "\"$HOME\""))
            return 0;
        if (path[1] != '\0') {
            if (!builder_append_shell_quoted(builder, path + 1))
                return 0;
        }
        return 1;
    }

    return builder_append_shell_quoted(builder, path);
}

static int builder_append_number(struct string_builder *builder,
                                 unsigned long number)
{
    char digits[16];
    unsigned long used;
    unsigned long value;

    used = 0;
    value = number;
    do {
        digits[used++] = (char)('0' + (value % 10));
        value /= 10;
    } while (value != 0 && used < sizeof(digits));

    while (used != 0) {
        used--;
        if (!builder_append_char(builder, digits[used]))
            return 0;
    }
    return 1;
}

static int copy_build_get_command(const char *host_path)
{
    struct string_builder builder;

    builder.text = copy_command;
    builder.used = 0;
    builder.capacity = sizeof(copy_command);
    copy_command[0] = '\0';

    return builder_append(&builder, "f=") &&
           builder_append_host_path(&builder, host_path) &&
           builder_append(&builder,
               "; [ -f \"$f\" ] || exit 2; [ -r \"$f\" ] || exit 3;"
               " wc -c <\"$f\"; cat <\"$f\"");
}

static int copy_build_put_command(const char *host_path,
                                  const char *source_name,
                                  unsigned long file_size,
                                  int force)
{
    struct string_builder builder;

    builder.text = copy_command;
    builder.used = 0;
    builder.capacity = sizeof(copy_command);
    copy_command[0] = '\0';

    if (!builder_append(&builder, "umask 077; p=") ||
        !builder_append_host_path(&builder, host_path) ||
        !builder_append(&builder, "; n=") ||
        !builder_append_shell_quoted(&builder, source_name) ||
        !builder_append(&builder,
            "; if [ -d \"$p\" ]; then [ -n \"$n\" ] || { echo ERR NONAME; exit 3; };"
            " p=\"${p%/}/$n\"; else case \"$p\" in */) echo ERR NOTDIR; exit 3;; esac; fi;"
            " if [ -d \"$p\" ]; then echo ERR ISDIR; exit 3; fi;"))
        return 0;

    if (!force &&
        !builder_append(&builder,
            " if [ -e \"$p\" ] || [ -L \"$p\" ]; then echo ERR EXISTS; exit 3; fi;"))
        return 0;

    if (!builder_append(&builder,
            " case \"$p\" in */*) d=\"${p%/*}\"; [ -n \"$d\" ] || d=/;; *) d=.;; esac;"
            " t=\"$d/.ambtool-put.$$\";"
            " if ! (set -C; : >\"$t\") 2>/dev/null; then echo ERR OPEN; exit 3; fi;"
            " trap 'rm -f -- \"$t\"' 0; trap 'exit 1' 1 2 15;"
            " echo READY; head -c "))
        return 0;

    if (!builder_append_number(&builder, file_size) ||
        !builder_append(&builder,
            " >\"$t\" 2>/dev/null;"
            " s=$(wc -c <\"$t\" | tr -d ' ');"
            " if [ \"$s\" != "))
        return 0;

    if (!builder_append_number(&builder, file_size) ||
        !builder_append(&builder,
            " ]; then echo ERR SIZE; exit 3; fi;"
            " if [ -d \"$p\" ]; then echo ERR ISDIR; exit 3; fi;"))
        return 0;

    if (!force) {
        if (!builder_append(&builder,
                " if ln -- \"$t\" \"$p\" 2>/dev/null; then"
                " rm -f -- \"$t\"; echo \"OK $s\"; exit 0; fi;"
                " if [ -e \"$p\" ] || [ -L \"$p\" ]; then echo ERR EXISTS; exit 3; fi;"
                " echo ERR LINK; exit 3;"))
            return 0;
    } else {
        if (!builder_append(&builder,
                " if mv -f -- \"$t\" \"$p\" 2>/dev/null; then"
                " echo \"OK $s\"; exit 0; fi; echo ERR MOVE; exit 3;"))
            return 0;
    }

    return 1;
}

static int copy_write_all(int fd, const unsigned char *data,
                          unsigned long length)
{
    unsigned long offset;
    long written;

    offset = 0;
    while (offset < length) {
        written = (long)write(fd, data + offset, length - offset);
        if (written < 0 && errno == EINTR)
            continue;
        if (written <= 0)
            return -1;
        offset += (unsigned long)written;
    }
    return 0;
}

static int copy_make_temp_path(const char *destination)
{
    struct string_builder builder;
    unsigned long pid;

    builder.text = copy_temp_path;
    builder.used = 0;
    builder.capacity = sizeof(copy_temp_path);
    copy_temp_path[0] = '\0';
    pid = (unsigned long)getpid();

    return builder_append(&builder, destination) &&
           builder_append(&builder, ".ambtool-get-") &&
           builder_append_number(&builder, pid) &&
           builder_append(&builder, ".tmp");
}

static int copy_install_temp(const char *temporary, const char *destination,
                             int force)
{
    if (force) {
        if (rename(temporary, destination) == 0)
            return 0;
        copy_report("ambtool: cannot replace destination with completed copy\n");
        return -1;
    }

    if (link(temporary, destination) != 0) {
        if (errno == EEXIST)
            copy_report("ambtool: destination appeared during the transfer; not overwritten\n");
        else
            copy_report("ambtool: cannot install file without overwriting; hard links are required\n");
        return -1;
    }

    if (unlink(temporary) != 0)
        copy_report("ambtool: warning: completed file installed but temporary link remains\n");

    return 0;
}


static int copy_build_delete_command(const char *host_path)
{
    struct string_builder builder;

    builder.text = copy_command;
    builder.used = 0;
    builder.capacity = sizeof(copy_command);
    copy_command[0] = '\0';

    return builder_append(&builder, "f=") &&
           builder_append_host_path(&builder, host_path) &&
           builder_append(&builder,
               "; if [ -L \"$f\" ]; then echo ERR SYMLINK; exit 3; fi;"
               " if [ ! -e \"$f\" ]; then echo ERR ABSENT; exit 5; fi;"
               " if [ ! -f \"$f\" ]; then echo ERR NOTFILE; exit 2; fi;"
               " if rm -- \"$f\" 2>/dev/null &&"
               " [ ! -e \"$f\" ] && [ ! -L \"$f\" ]; then"
               " echo OK; exit 0; fi;"
               " echo ERR REMOVE; exit 4");
}

static int copy_status_exit_ok(unsigned long handle, unsigned long *exit_code)
{
    unsigned long status;

    status = copy_pipe_status(handle);
    if (status == HOST_STATUS_INVALID) {
        copy_report("ambtool: host pipe status is unavailable; check Native Code execution\n");
        return 0;
    }

    if ((status & HOST_STATUS_EXITED) == 0) {
        copy_report("ambtool: host pipe ended before the host process exited\n");
        return 0;
    }

    *exit_code = status & 0xFFUL;
    return *exit_code == 0;
}

static int copy_get_destination(const char *host_path, const char *requested,
                                int force)
{
    struct stat st;
    unsigned long length;
    unsigned long i;
    const char *base;
    int is_directory;

    if (!copy_path_valid(requested) || !copy_path_valid(host_path)) {
        copy_report("ambtool: invalid or overlong path (control characters are not supported)\n");
        return -1;
    }

    length = copy_strlen(requested);
    is_directory = 0;

    if (stat(requested, &st) == 0) {
        if ((st.st_mode & S_IFMT) == S_IFDIR)
            is_directory = 1;
        else if (!force) {
            copy_report("ambtool: destination already exists (use force to replace it)\n");
            return -1;
        }
    } else if (errno != ENOENT && errno != 0) {
        copy_report("ambtool: cannot inspect destination path\n");
        return -1;
    }

    if (!is_directory &&
        (requested[length - 1] == '/' || requested[length - 1] == ':')) {
        copy_report("ambtool: destination directory does not exist; specify a file path\n");
        return -1;
    }

    copy_path[0] = '\0';
    for (i = 0; i < length; i++)
        copy_path[i] = requested[i];
    copy_path[length] = '\0';

    if (is_directory) {
        base = host_path + copy_strlen(host_path);
        while (base > host_path && base[-1] != '/')
            base--;
        if (*base == '\0') {
            copy_report("ambtool: host path has no final file name\n");
            return -1;
        }
        if (length + copy_strlen(base) + 2 >= sizeof(copy_path)) {
            copy_report("ambtool: destination path is too long\n");
            return -1;
        }
        if (length != 0 && copy_path[length - 1] != '/' &&
            copy_path[length - 1] != ':')
            copy_path[length++] = '/';
        for (i = 0; base[i] != '\0'; i++)
            copy_path[length++] = base[i];
        copy_path[length] = '\0';

        if (stat(copy_path, &st) == 0) {
            if ((st.st_mode & S_IFMT) == S_IFDIR) {
                copy_report("ambtool: destination resolves to a directory\n");
                return -1;
            }
            if (!force) {
                copy_report("ambtool: destination already exists (use force to replace it)\n");
                return -1;
            }
        } else if (errno != ENOENT && errno != 0) {
            copy_report("ambtool: cannot inspect destination file\n");
            return -1;
        }
    }

    if (!copy_make_temp_path(copy_path)) {
        copy_report("ambtool: temporary destination path is too long\n");
        return -1;
    }

    return 0;
}

int uae_copy_get(const char *host_path, const char *destination, int force)
{
    unsigned long handle;
    unsigned long expected;
    unsigned long received;
    unsigned long idle;
    unsigned long exit_code;
    unsigned long i;
    unsigned long header_chars;
    int header_digits;
    int header_done;
    int ended;
    int temp_exists;
    int output_fd;
    int session_open;
    int result;
    long got;
    unsigned long payload_start;
    unsigned long payload_length;
    const char *failure;

    handle = 0;
    expected = 0;
    received = 0;
    idle = 0;
    exit_code = 0;
    header_chars = 0;
    header_digits = 0;
    header_done = 0;
    ended = 0;
    temp_exists = 0;
    output_fd = -1;
    session_open = 0;
    result = -1;
    failure = 0;

    if (uae_validate(0) != 0)
        return -1;
    if (!copy_build_get_command(host_path)) {
        copy_report("ambtool: host path makes the generated command too long\n");
        return -1;
    }
    if (copy_get_destination(host_path, destination, force) != 0)
        return -1;
    if (copy_context_open() != 0)
        return -1;

    if (copy_pipe_open(copy_command, &handle) != 0)
        goto done;
    session_open = 1;

    for (;;) {
        got = copy_pipe_read(handle, UAE_BUFFER_SIZE);
        if (got > 0) {
            idle = 0;
            payload_start = header_done ? 0 : (unsigned long)got;
            payload_length = 0;

            for (i = 0; i < (unsigned long)got && !header_done; i++) {
                unsigned char ch;
                ch = copy_buffer[i];
                header_chars++;
                if (header_chars > 32) {
                    failure = "host file-size header is too long";
                    break;
                }
                if (ch == '\n') {
                    if (!header_digits) {
                        failure = "host returned an invalid file-size header";
                        break;
                    }
                    header_done = 1;
                    payload_start = i + 1;
                    output_fd = open(copy_temp_path,
                                     O_WRONLY | O_CREAT | O_EXCL,
                                     0600);
                    if (output_fd < 0) {
                        failure = "cannot create temporary destination file";
                        break;
                    }
                    temp_exists = 1;
                    break;
                } else if (ch >= '0' && ch <= '9') {
                    unsigned long digit;
                    digit = (unsigned long)(ch - '0');
                    header_digits = 1;
                    if (expected > (COPY_MAX_FILE_SIZE - digit) / 10UL) {
                        failure = "host file is larger than the AMIX file-size limit";
                        break;
                    }
                    expected = expected * 10UL + digit;
                } else if (ch != ' ' && ch != '\t' && ch != '\r') {
                    failure = "host returned an invalid file-size header";
                    break;
                }
            }

            if (failure != 0)
                break;

            if (header_done && payload_start < (unsigned long)got) {
                payload_length = (unsigned long)got - payload_start;
                if (received > expected || payload_length > expected - received) {
                    failure = "host file changed or returned more data than advertised";
                    break;
                }
                if (copy_write_all(output_fd, copy_buffer + payload_start,
                                   payload_length) != 0) {
                    failure = "write to temporary AMIX file failed";
                    break;
                }
                received += payload_length;
            }
        } else if (got < 0) {
            ended = 1;
            break;
        } else {
            if (copy_wait_idle(handle, &idle) != 0) {
                failure = "timed out or lost the host pipe";
                break;
            }
        }
    }

    if (failure == 0 && ended) {
        if (!header_done) {
            unsigned long status;
            status = copy_pipe_status(handle);
            if ((status & HOST_STATUS_EXITED) != 0 &&
                (status & 0xFFUL) == 2)
                failure = "host file not found or not a regular file";
            else if ((status & HOST_STATUS_EXITED) != 0 &&
                     (status & 0xFFUL) == 3)
                failure = "host cannot read the file";
            else
                failure = "host ended before sending the file-size header";
        } else if (!copy_status_exit_ok(handle, &exit_code)) {
            failure = "host failed while reading the file";
        } else if (received != expected) {
            failure = "host transfer ended before the advertised file size";
        }
    }

    if (session_open) {
        copy_pipe_close(handle);
        session_open = 0;
    }

    if (output_fd >= 0) {
        if (close(output_fd) != 0 && failure == 0)
            failure = "cannot close completed temporary destination file";
        output_fd = -1;
    }

    if (failure == 0) {
        if (copy_install_temp(copy_temp_path, copy_path, force) == 0)
            temp_exists = 0;
        else
            failure = "cannot install completed file";
    }

    if (failure != 0) {
        copy_report("ambtool: ");
        copy_report(failure);
        copy_report("\n");
        if (temp_exists)
            (void)unlink(copy_temp_path);
    } else {
        result = 0;
    }

done:
    if (session_open)
        copy_pipe_close(handle);
    if (output_fd >= 0)
        (void)close(output_fd);
    if (temp_exists)
        (void)unlink(copy_temp_path);
    copy_context_close();

    return result;
}

static int reply_take_line(char *line, unsigned long line_size)
{
    unsigned long i;
    unsigned long length;

    for (i = 0; i < copy_replies.used; i++) {
        if (copy_replies.data[i] == '\n') {
            length = i;
            if (length >= line_size)
                length = line_size - 1;
            while (length > 0 && copy_replies.data[length - 1] == '\r')
                length--;
            for (i = 0; i < length; i++)
                line[i] = copy_replies.data[i];
            line[length] = '\0';

            i = 0;
            while (i < copy_replies.used && copy_replies.data[i] != '\n')
                i++;
            if (i < copy_replies.used)
                i++;
            length = copy_replies.used - i;
            {
                unsigned long j;
                for (j = 0; j < length; j++)
                    copy_replies.data[j] = copy_replies.data[i + j];
            }
            copy_replies.used = length;
            return 1;
        }
    }

    if (copy_replies.used >= COPY_REPLY_SIZE - 1)
        return -1;
    return 0;
}

static int reply_get_line(unsigned long handle, char *line,
                          unsigned long line_size, unsigned long *idle)
{
    long got;

    for (;;) {
        int line_result;

        line_result = reply_take_line(line, line_size);
        if (line_result != 0)
            return line_result;

        got = copy_pipe_read(handle, COPY_REPLY_SIZE - copy_replies.used - 1);
        if (got > 0) {
            unsigned long i;
            idle[0] = 0;
            for (i = 0; i < (unsigned long)got; i++)
                copy_replies.data[copy_replies.used + i] = (char)copy_buffer[i];
            copy_replies.used += (unsigned long)got;
            copy_replies.data[copy_replies.used] = '\0';
        } else if (got < 0) {
            return -1;
        } else {
            if (copy_wait_idle(handle, idle) != 0)
                return -1;
        }
    }
}

static int parse_decimal_line(const char *text, unsigned long *value)
{
    unsigned long i;
    unsigned long number;

    if (text[0] == '\0')
        return 0;

    i = 0;
    number = 0;
    while (text[i] >= '0' && text[i] <= '9') {
        unsigned long digit;
        digit = (unsigned long)(text[i] - '0');
        if (number > (COPY_MAX_FILE_SIZE - digit) / 10UL)
            return 0;
        number = number * 10UL + digit;
        i++;
    }
    if (i == 0 || text[i] != '\0')
        return 0;
    *value = number;
    return 1;
}

static int copy_text_equal(const char *left, const char *right)
{
    unsigned long i;

    i = 0;
    while (left[i] != '\0' && right[i] != '\0') {
        if (left[i] != right[i])
            return 0;
        i++;
    }
    return left[i] == right[i];
}

static int parse_put_reply(const char *line, unsigned long *confirmed)
{
    if (copy_text_equal(line, "READY"))
        return 1;

    if (line[0] == 'E' && line[1] == 'R' && line[2] == 'R' &&
        line[3] == ' ' && line[4] != '\0')
        return -1;

    if (line[0] == 'O' && line[1] == 'K' && line[2] == ' ')
        return parse_decimal_line(line + 3, confirmed) ? 2 : 0;

    return 0;
}

static const char *put_error_text(const char *line)
{
    const char *code;

    if (line[0] != 'E' || line[1] != 'R' || line[2] != 'R' || line[3] != ' ')
        return "host rejected the transfer";

    code = line + 4;
    if (copy_text_equal(code, "EXISTS"))
        return "host destination already exists (use force to replace it)";
    if (copy_text_equal(code, "ISDIR"))
        return "host destination is a directory; specify a file path";
    if (copy_text_equal(code, "NOTDIR"))
        return "host destination ends in a slash but is not a directory";
    if (copy_text_equal(code, "NONAME"))
        return "cannot determine a host file name from the AMIX source";
    if (copy_text_equal(code, "OPEN"))
        return "host could not create a temporary destination file";
    if (copy_text_equal(code, "SIZE"))
        return "host did not receive the expected number of bytes";
    if (copy_text_equal(code, "MOVE"))
        return "host could not install the completed file";
    if (copy_text_equal(code, "LINK"))
        return "host could not install file without overwriting";

    return "host rejected the transfer";
}

static int copy_source_basename(const char *source)
{
    const char *base;
    unsigned long length;
    unsigned long i;

    base = source + copy_strlen(source);
    while (base > source && base[-1] != '/' && base[-1] != ':')
        base--;

    if (*base == '\0' ||
        (base[0] == '.' && base[1] == '\0') ||
        (base[0] == '.' && base[1] == '.' && base[2] == '\0'))
        return 0;

    length = copy_strlen(base);
    if (length >= sizeof(copy_basename))
        return 0;

    for (i = 0; i < length; i++)
        copy_basename[i] = base[i];
    copy_basename[length] = '\0';
    return 1;
}

int uae_copy_put(const char *source, const char *host_path, int force)
{
    int input_fd;
    int session_open;
    int result;
    struct stat st;
    unsigned long file_size;
    unsigned long handle;
    unsigned long sent;
    unsigned long idle;
    unsigned long confirmed;
    unsigned long exit_code;
    long got;
    long written;
    unsigned long chunk;
    unsigned long offset;
    char line[128];
    int reply_kind;
    const char *failure;

    input_fd = -1;
    session_open = 0;
    result = -1;
    file_size = 0;
    handle = 0;
    sent = 0;
    idle = 0;
    confirmed = 0;
    exit_code = 0;
    failure = 0;
    copy_replies.used = 0;

    if (uae_validate(0) != 0)
        return -1;
    if (!copy_path_valid(source) || !copy_path_valid(host_path)) {
        copy_report("ambtool: invalid or overlong path (control characters are not supported)\n");
        return -1;
    }

    input_fd = open(source, O_RDONLY);
    if (input_fd < 0) {
        copy_report("ambtool: cannot open AMIX source file\n");
        return -1;
    }

    if (fstat(input_fd, &st) != 0 ||
        (st.st_mode & S_IFMT) != S_IFREG || st.st_size < 0) {
        copy_report("ambtool: source must be a regular file\n");
        (void)close(input_fd);
        return -1;
    }

    if ((unsigned long)st.st_size > COPY_MAX_FILE_SIZE) {
        copy_report("ambtool: source exceeds the 2 GB transfer limit\n");
        (void)close(input_fd);
        return -1;
    }
    file_size = (unsigned long)st.st_size;

    if (!copy_source_basename(source)) {
        copy_report("ambtool: cannot determine a valid source file name\n");
        (void)close(input_fd);
        return -1;
    }

    if (!copy_build_put_command(host_path, copy_basename, file_size, force)) {
        copy_report("ambtool: host path makes the generated command too long\n");
        (void)close(input_fd);
        return -1;
    }

    if (copy_context_open() != 0) {
        (void)close(input_fd);
        return -1;
    }

    if (copy_pipe_open(copy_command, &handle) != 0) {
        (void)close(input_fd);
        input_fd = -1;
        goto done;
    }
    session_open = 1;

    /* Wait for the host-side script to create its temporary file. */
    reply_kind = reply_get_line(handle, line, sizeof(line), &idle);
    if (reply_kind <= 0) {
        failure = "host did not answer with READY";
        goto transfer_done;
    }
    reply_kind = parse_put_reply(line, &confirmed);
    if (reply_kind == -1) {
        failure = put_error_text(line);
        goto transfer_done;
    }
    if (reply_kind != 1) {
        failure = "unexpected host response before upload";
        goto transfer_done;
    }

    /* Send exactly the size measured from the opened AMIX source file. */
    while (sent < file_size) {
        unsigned long wanted;
        long read_count;

        wanted = file_size - sent;
        if (wanted > UAE_BUFFER_SIZE)
            wanted = UAE_BUFFER_SIZE;

        do {
            read_count = (long)read(input_fd, copy_buffer, wanted);
        } while (read_count < 0 && errno == EINTR);

        if (read_count <= 0) {
            failure = "cannot read the complete AMIX source file";
            goto transfer_done;
        }

        chunk = (unsigned long)read_count;
        if (chunk > file_size - sent)
            chunk = file_size - sent;

        copy_transfer_buffer_write(UAE_BUFFER_OFFSET, copy_buffer, chunk);
        offset = 0;

        while (offset < chunk) {
            written = (long)copy_dispatch(
                UAE_HOST_WRITE,
                handle,
                copy_ctx.runtime.buffer_page + UAE_BUFFER_OFFSET + offset,
                chunk - offset
            );

            if (written < 0) {
                failure = "host stopped accepting file data";
                goto transfer_done;
            }
            if (written == 0) {
                if (copy_wait_idle(handle, &idle) != 0) {
                    failure = "host stopped accepting file data";
                    goto transfer_done;
                }
                continue;
            }
            if ((unsigned long)written > chunk - offset) {
                failure = "host returned an invalid write count";
                goto transfer_done;
            }

            offset += (unsigned long)written;
            sent += (unsigned long)written;
            idle = 0;
        }
    }

    if (close(input_fd) != 0) {
        input_fd = -1;
        failure = "cannot close AMIX source file";
        goto transfer_done;
    }
    input_fd = -1;

    /* The host confirms both installation and the final byte count. */
    reply_kind = reply_get_line(handle, line, sizeof(line), &idle);
    if (reply_kind <= 0) {
        failure = "host ended without confirming the uploaded file";
        goto transfer_done;
    }

    reply_kind = parse_put_reply(line, &confirmed);
    if (reply_kind == -1) {
        failure = put_error_text(line);
        goto transfer_done;
    }
    if (reply_kind != 2 || confirmed != file_size) {
        failure = "host confirmation did not match the uploaded file size";
        goto transfer_done;
    }

    /* Drain stdout to EOF and require a successful host exit status. */
    for (;;) {
        got = copy_pipe_read(handle, UAE_BUFFER_SIZE);
        if (got > 0) {
            failure = "unexpected extra output from host after OK";
            goto transfer_done;
        }
        if (got < 0)
            break;
        if (copy_wait_idle(handle, &idle) != 0) {
            failure = "host did not finish after confirming the upload";
            goto transfer_done;
        }
    }

    if (!copy_status_exit_ok(handle, &exit_code)) {
        failure = "host reported failure after receiving the file";
        goto transfer_done;
    }

    result = 0;

transfer_done:
    if (session_open) {
        copy_pipe_close(handle);
        session_open = 0;
    }
    if (input_fd >= 0) {
        (void)close(input_fd);
        input_fd = -1;
    }
    if (failure != 0) {
        copy_report("ambtool: ");
        copy_report(failure);
        copy_report("\n");
    }

done:
    if (session_open)
        copy_pipe_close(handle);
    if (input_fd >= 0)
        (void)close(input_fd);
    copy_context_close();
    return result;
}

/*
 * Clipboard support.
 *
 * Clipboard input is first spooled to an unlinked AMIX temporary file. This
 * gives the host-side command an exact byte count, so it can consume the
 * complete payload without relying on HostShell_Close() to deliver EOF.
 * The payload itself is transferred through the same 4 KiB UAE Board buffer
 * used by get/put.
 */
#define CLIP_TEMP_TEMPLATE       "/tmp/ambtool-clip-XXXXXX"

static int clip_create_spool(void)
{
    struct string_builder builder;
    unsigned long attempt;
    int fd;

    fd = -1;
    for (attempt = 0; attempt < 100; attempt++) {
        builder.text = copy_temp_path;
        builder.used = 0;
        builder.capacity = sizeof(copy_temp_path);
        copy_temp_path[0] = '\0';

        if (!builder_append(&builder, "/tmp/ambtool-clip-") ||
            !builder_append_number(&builder, (unsigned long)getpid()) ||
            !builder_append_char(&builder, '-') ||
            !builder_append_number(&builder, attempt)) {
            copy_report("ambtool: clipboard spool path is too long\n");
            return -1;
        }

        fd = open(copy_temp_path, O_RDWR | O_CREAT | O_EXCL, 0600);
        if (fd >= 0)
            break;
        if (errno != EEXIST)
            break;
    }

    if (fd < 0) {
        copy_report("ambtool: cannot create clipboard input spool\n");
        return -1;
    }

    if (unlink(copy_temp_path) != 0) {
        copy_report("ambtool: cannot unlink clipboard input spool\n");
        (void)close(fd);
        (void)unlink(copy_temp_path);
        return -1;
    }

    return fd;
}

static int clip_spool_stdin(unsigned long *length)
{
    int fd;
    long got;
    unsigned long total;
    unsigned long i;

    fd = clip_create_spool();
    if (fd < 0)
        return -1;

    total = 0;
    for (;;) {
        do {
            got = (long)read(0, copy_buffer, sizeof(copy_buffer));
        } while (got < 0 && errno == EINTR);

        if (got < 0) {
            copy_report("ambtool: cannot read clipboard text from standard input\n");
            (void)close(fd);
            return -1;
        }
        if (got == 0)
            break;

        for (i = 0; i < (unsigned long)got; i++) {
            if (copy_buffer[i] == 0) {
                copy_report("ambtool: clipboard input contains a NUL byte\n");
                (void)close(fd);
                return -1;
            }
        }

        if (total > COPY_MAX_FILE_SIZE - (unsigned long)got) {
            copy_report("ambtool: clipboard input exceeds the 2 GB limit\n");
            (void)close(fd);
            return -1;
        }

        if (copy_write_all(fd, copy_buffer, (unsigned long)got) != 0) {
            copy_report("ambtool: cannot spool clipboard input\n");
            (void)close(fd);
            return -1;
        }

        total += (unsigned long)got;
    }

    if (lseek(fd, (off_t)0, SEEK_SET) != (off_t)0) {
        copy_report("ambtool: cannot rewind clipboard input spool\n");
        (void)close(fd);
        return -1;
    }

    *length = total;
    return fd;
}

static int clip_spool_arguments(int argc, char **argv, int first,
                                unsigned long *length)
{
    int fd;
    int i;
    unsigned long total;
    unsigned long arg_length;
    unsigned char space;

    fd = clip_create_spool();
    if (fd < 0)
        return -1;

    total = 0;
    space = ' ';

    for (i = first; i < argc; i++) {
        if (i != first) {
            if (total >= COPY_MAX_FILE_SIZE ||
                copy_write_all(fd, &space, 1) != 0) {
                copy_report("ambtool: cannot spool clipboard text arguments\n");
                (void)close(fd);
                return -1;
            }
            total++;
        }

        arg_length = copy_strlen(argv[i]);
        if (arg_length > COPY_MAX_FILE_SIZE - total) {
            copy_report("ambtool: clipboard text exceeds the 2 GB limit\n");
            (void)close(fd);
            return -1;
        }

        if (arg_length != 0 &&
            copy_write_all(fd, (const unsigned char *)argv[i], arg_length) != 0) {
            copy_report("ambtool: cannot spool clipboard text arguments\n");
            (void)close(fd);
            return -1;
        }
        total += arg_length;
    }

    if (lseek(fd, (off_t)0, SEEK_SET) != (off_t)0) {
        copy_report("ambtool: cannot rewind clipboard text spool\n");
        (void)close(fd);
        return -1;
    }

    *length = total;
    return fd;
}

static int copy_build_clip_copy_command(unsigned long length)
{
    struct string_builder builder;

    builder.text = copy_command;
    builder.used = 0;
    builder.capacity = sizeof(copy_command);
    copy_command[0] = '\0';

    return builder_append(&builder,
            "t=$(mktemp) || exit 1; u=${t}.utf8; "
            "trap 'rm -f \"$t\" \"$u\"' 0 1 2 15; "
            "head -c ") &&
           builder_append_number(&builder, length) &&
           builder_append(&builder,
            " >\"$t\" || exit 1; d=\"$t\"; "
            "if command -v iconv >/dev/null 2>&1; then "
            "if iconv -f ISO-8859-1 -t UTF-8 <\"$t\" >\"$u\" 2>/dev/null; "
            "then d=\"$u\"; fi; fi; "
            "if command -v wl-copy >/dev/null 2>&1; then wl-copy <\"$d\"; "
            "elif command -v xclip >/dev/null 2>&1; then "
            "xclip -selection clipboard <\"$d\"; "
            "elif command -v xsel >/dev/null 2>&1; then "
            "xsel --clipboard --input <\"$d\"; "
            "elif command -v pbcopy >/dev/null 2>&1; then pbcopy <\"$d\"; "
            "else exit 127; fi");
}

static int copy_build_clip_paste_command(void)
{
    struct string_builder builder;

    builder.text = copy_command;
    builder.used = 0;
    builder.capacity = sizeof(copy_command);
    copy_command[0] = '\0';

    return builder_append(&builder,
            "t=$(mktemp) || exit 1; u=${t}.latin1; "
            "trap 'rm -f \"$t\" \"$u\"' 0 1 2 15; "
            "if command -v wl-paste >/dev/null 2>&1; then wl-paste -n >\"$t\"; "
            "elif command -v xclip >/dev/null 2>&1; then "
            "xclip -selection clipboard -o >\"$t\"; "
            "elif command -v xsel >/dev/null 2>&1; then "
            "xsel --clipboard --output >\"$t\"; "
            "elif command -v pbpaste >/dev/null 2>&1; then pbpaste >\"$t\"; "
            "else exit 127; fi || exit $?; "
            "if command -v iconv >/dev/null 2>&1; then "
            "if iconv -c -f UTF-8 -t ISO-8859-1//TRANSLIT "
            "<\"$t\" >\"$u\" 2>/dev/null; "
            "then cat \"$u\"; else cat \"$t\"; fi; "
            "else cat \"$t\"; fi");
}

static int copy_clip_wait_exit(unsigned long handle, unsigned long *exit_code)
{
    unsigned long status;
    unsigned long idle;

    idle = 0;
    for (;;) {
        status = copy_pipe_status(handle);

        if (status == HOST_STATUS_INVALID) {
            copy_report("ambtool: host clipboard pipe became invalid\n");
            return -1;
        }

        if ((status & HOST_STATUS_EXITED) != 0) {
            *exit_code = status & 0xFFUL;
            if (*exit_code != 0) {
                copy_report("ambtool: host clipboard command failed; check wl-copy/xclip/xsel availability\n");
                return -1;
            }
            return 0;
        }

        if (status != HOST_STATUS_RUNNING) {
            copy_report("ambtool: unexpected host clipboard pipe status\n");
            return -1;
        }

        idle++;
        if (idle > COPY_IDLE_LIMIT) {
            copy_report("ambtool: timed out waiting for host clipboard command\n");
            return -1;
        }
        (void)sleep(1);
    }
}

static int copy_clip_from_fd(int input_fd, unsigned long file_size)
{
    unsigned long handle;
    unsigned long sent;
    unsigned long chunk;
    unsigned long offset;
    unsigned long idle;
    unsigned long exit_code;
    long read_count;
    long written;
    int session_open;
    int result;
    const char *failure;

    handle = 0;
    sent = 0;
    idle = 0;
    exit_code = 0;
    session_open = 0;
    result = -1;
    failure = 0;

    if (uae_validate(0) != 0)
        return -1;
    if (file_size > COPY_MAX_FILE_SIZE) {
        copy_report("ambtool: clipboard input exceeds the 2 GB limit\n");
        return -1;
    }
    if (!copy_build_clip_copy_command(file_size)) {
        copy_report("ambtool: cannot build host clipboard command\n");
        return -1;
    }
    if (copy_context_open() != 0)
        return -1;

    if (copy_pipe_open(copy_command, &handle) != 0)
        goto done;
    session_open = 1;

    while (sent < file_size) {
        unsigned long wanted;

        wanted = file_size - sent;
        if (wanted > UAE_BUFFER_SIZE)
            wanted = UAE_BUFFER_SIZE;

        do {
            read_count = (long)read(input_fd, copy_buffer, wanted);
        } while (read_count < 0 && errno == EINTR);

        if (read_count <= 0) {
            failure = "cannot read complete clipboard input spool";
            goto transfer_done;
        }

        chunk = (unsigned long)read_count;
        copy_transfer_buffer_write(UAE_BUFFER_OFFSET, copy_buffer, chunk);
        offset = 0;

        while (offset < chunk) {
            written = (long)copy_dispatch(
                UAE_HOST_WRITE,
                handle,
                copy_ctx.runtime.buffer_page + UAE_BUFFER_OFFSET + offset,
                chunk - offset
            );

            if (written < 0) {
                failure = "host stopped accepting clipboard data";
                goto transfer_done;
            }
            if (written == 0) {
                unsigned long status;
                status = copy_pipe_status(handle);
                if (status == HOST_STATUS_INVALID ||
                    (status & HOST_STATUS_EXITED) != 0) {
                    failure = "host clipboard command stopped before receiving all data";
                    goto transfer_done;
                }
                if (status != HOST_STATUS_RUNNING ||
                    copy_wait_idle(handle, &idle) != 0) {
                    failure = "host stopped accepting clipboard data";
                    goto transfer_done;
                }
                continue;
            }
            if ((unsigned long)written > chunk - offset) {
                failure = "host returned an invalid clipboard write count";
                goto transfer_done;
            }

            offset += (unsigned long)written;
            sent += (unsigned long)written;
            idle = 0;
        }
    }

    if (copy_clip_wait_exit(handle, &exit_code) != 0) {
        failure = "host clipboard backend did not complete successfully";
        goto transfer_done;
    }

    result = 0;

transfer_done:
    if (session_open) {
        copy_pipe_close(handle);
        session_open = 0;
    }
    if (failure != 0) {
        copy_report("ambtool: ");
        copy_report(failure);
        copy_report("\n");
    }

done:
    if (session_open)
        copy_pipe_close(handle);
    copy_context_close();
    return result;
}

int uae_clip_copy_stdin(void)
{
    int fd;
    int result;
    unsigned long length;

    length = 0;
    fd = clip_spool_stdin(&length);
    if (fd < 0)
        return -1;

    result = copy_clip_from_fd(fd, length);
    (void)close(fd);
    return result;
}

int uae_clip_copy_args(int argc, char **argv, int first_argument)
{
    int fd;
    int result;
    unsigned long length;

    length = 0;
    fd = clip_spool_arguments(argc, argv, first_argument, &length);
    if (fd < 0)
        return -1;

    result = copy_clip_from_fd(fd, length);
    (void)close(fd);
    return result;
}

int uae_clip_paste(void)
{
    unsigned long handle;
    unsigned long idle;
    unsigned long exit_code;
    long got;
    int session_open;
    int result;

    handle = 0;
    idle = 0;
    exit_code = 0;
    session_open = 0;
    result = -1;

    if (uae_validate(0) != 0)
        return -1;
    if (!copy_build_clip_paste_command()) {
        copy_report("ambtool: cannot build host clipboard paste command\n");
        return -1;
    }
    if (copy_context_open() != 0)
        return -1;

    if (copy_pipe_open(copy_command, &handle) != 0)
        goto done;
    session_open = 1;

    for (;;) {
        got = copy_pipe_read(handle, UAE_BUFFER_SIZE);
        if (got > 0) {
            idle = 0;
            if (copy_write_all(1, copy_buffer, (unsigned long)got) != 0) {
                copy_report("ambtool: cannot write clipboard text to standard output\n");
                goto transfer_done;
            }
        } else if (got < 0) {
            if (copy_status_exit_ok(handle, &exit_code)) {
                result = 0;
            } else if (exit_code != 0) {
                copy_report("ambtool: host clipboard paste command failed; check wl-paste/xclip/xsel availability\n");
            }
            goto transfer_done;
        } else {
            if (copy_wait_idle(handle, &idle) != 0)
                goto transfer_done;
        }
    }

transfer_done:
    if (session_open) {
        copy_pipe_close(handle);
        session_open = 0;
    }

done:
    if (session_open)
        copy_pipe_close(handle);
    copy_context_close();
    return result;
}

int uae_host_delete(const char *host_path)
{
    unsigned long handle;
    unsigned long idle;
    unsigned long exit_code;
    long got;
    char line[128];
    int session_open;
    int ended;
    int result;
    int reply_kind;
    const char *failure;

    handle = 0;
    idle = 0;
    exit_code = 0;
    session_open = 0;
    ended = 0;
    result = -1;
    failure = 0;
    copy_replies.used = 0;

    if (!copy_path_valid(host_path)) {
        copy_report("ambtool: invalid or overlong host path (control characters are not supported)\n");
        return -1;
    }

    /*
     * A relative path would start in the Amiberry process's working
     * directory on the host, which cannot be seen from AMIX.
     */
    if (host_path[0] != '/' &&
        !(host_path[0] == '~' && (host_path[1] == '\0' || host_path[1] == '/'))) {
        copy_report("ambtool: delete needs an absolute host path (/... or ~/...)\n");
        return -1;
    }

    if (!copy_build_delete_command(host_path)) {
        copy_report("ambtool: host path makes the generated command too long\n");
        return -1;
    }

    if (copy_context_open() != 0)
        return -1;

    if (copy_pipe_open(copy_command, &handle) != 0)
        goto done;

    session_open = 1;

    reply_kind = reply_get_line(handle, line, sizeof(line), &idle);

    if (reply_kind <= 0) {
        failure = "host did not return a deletion result";
    } else if (!copy_text_equal(line, "OK")) {
        if (copy_text_equal(line, "ERR SYMLINK"))
            failure = "host path is a symbolic link; refusing to delete it";
        else if (copy_text_equal(line, "ERR NOTFILE"))
            failure = "host path is not a regular file";
        else if (copy_text_equal(line, "ERR ABSENT"))
            failure = "host file does not exist";
        else if (copy_text_equal(line, "ERR REMOVE"))
            failure = "host file could not be removed or its absence could not be verified";
        else
            failure = "host rejected the deletion request";
    }

    /*
     * Drain the pipe to EOF. Success requires both the explicit OK
     * response and a successful host process exit status.
     */
    for (;;) {
        got = copy_pipe_read(handle, UAE_BUFFER_SIZE);

        if (got > 0) {
            if (failure == 0)
                failure = "unexpected extra output from host after deletion result";

            idle = 0;
            continue;
        }

        if (got < 0) {
            ended = 1;
            break;
        }

        if (copy_wait_idle(handle, &idle) != 0) {
            if (failure == 0)
                failure = "host did not finish the deletion operation";
            break;
        }
    }

    if (failure == 0) {
        if (!ended) {
            failure = "host pipe did not reach EOF";
        } else if (!copy_status_exit_ok(handle, &exit_code)) {
            failure = "host did not confirm successful deletion";
        } else {
            result = 0;
        }
    }

    if (session_open) {
        copy_pipe_close(handle);
        session_open = 0;
    }

    if (failure != 0) {
        copy_report("ambtool: ");
        copy_report(failure);
        copy_report("\n");
    }

done:
    if (session_open)
        copy_pipe_close(handle);

    copy_context_close();
    return result;
}
