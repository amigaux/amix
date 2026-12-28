/*
 * Based on Host-Tools, https://github.com/BlitterStudio/host-tools
 * Copyright (C) 2020-2026 Dimitris Panokostas
 * Ported to Amiga UNIX in 2026 by SonnyJim, with the help of an LLM.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include <unistd.h>

#include "uae.h"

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

static void write_number(unsigned int number)
{
    char digits[3];
    int used;

    used = 0;

    do {
        digits[used++] = (char)('0' + (number % 10));
        number /= 10;
    } while (number != 0 && used < 3);

    while (used > 0) {
        used--;
        (void)write(1, &digits[used], 1);
    }
}

static int string_equals(const char *left, const char *right)
{
    unsigned int i;

    if (left == 0 || right == 0)
        return 0;

    i = 0;

    while (left[i] != '\0' && right[i] != '\0') {
        if (left[i] != right[i])
            return 0;

        i++;
    }

    return left[i] == right[i];
}

static int command_version(unsigned long version)
{
    unsigned int major;
    unsigned int minor;
    unsigned int revision;

    major = (unsigned int)((version >> 24) & 0xFFUL);
    minor = (unsigned int)((version >> 16) & 0xFFUL);
    revision = (unsigned int)((version >> 8) & 0xFFUL);

    write_text(1, "Amiberry Host Tools dispatcher: ");
    write_number(major);
    write_text(1, ".");
    write_number(minor);
    write_text(1, ".");
    write_number(revision);
    write_text(1, "\n");

    return 0;
}

static int command_config_get(const char *name)
{
    return uae_config_get_all(name) == 0 ? 0 : 1;
}

static int command_config_set(const char *name, const char *value)
{
    if (uae_config_set(name, value) != 0)
        return 1;

    write_text(1, name);
    write_text(1, " set to ");
    write_text(1, value);
    write_text(1, "\n");

    return 0;
}

static int command_copy_get(const char *host_path, const char *amix_path,
                            int force)
{
    if (uae_copy_get(host_path, amix_path, force) != 0)
        return 1;

    write_text(1, "GET completed\n");
    return 0;
}

static int command_copy_put(const char *amix_path, const char *host_path,
                            int force)
{
    if (uae_copy_put(amix_path, host_path, force) != 0)
        return 1;

    write_text(1, "PUT completed\n");
    return 0;
}

static void usage(void);

static int command_clip_copy_stdin(void)
{
    return uae_clip_copy_stdin() == 0 ? 0 : 1;
}

static int command_clip_copy_args(int argc, char **argv, int first_argument)
{
    return uae_clip_copy_args(argc, argv, first_argument) == 0 ? 0 : 1;
}

static int command_clip_paste(void)
{
    return uae_clip_paste() == 0 ? 0 : 1;
}

static int command_clip(int argc, char **argv)
{
    int first_argument;

    if (argc == 2)
        return command_clip_copy_stdin();

    if (string_equals(argv[2], "paste") || string_equals(argv[2], "-p")) {
        if (argc != 3) {
            usage();
            return 2;
        }
        return command_clip_paste();
    }

    first_argument = 2;
    if (string_equals(argv[2], "copy") || string_equals(argv[2], "-c")) {
        first_argument = 3;
        if (argc == 3)
            return command_clip_copy_stdin();
    }

    return command_clip_copy_args(argc, argv, first_argument);
}

static void usage(void)
{
    write_text(2,
        "Usage:\n"
        "  ambtool version\n"
        "  ambtool config get <name>\n"
        "  ambtool config set <name> <value>\n"
        "  ambtool config list\n"
        "  ambtool get <host-path> <amix-destination> [force]\n"
        "  ambtool put <amix-source> <host-path-or-directory> [force]\n"
        "  ambtool delete <host-file>\n"
        "  ambtool clip [copy|-c] [text...]\n"
        "  ambtool clip paste|-p\n"
	"  cat somefile.txt | ambtool clip\n"
        "  ambtool disk [list|insert <drive> <host-image-path>|eject <drive>]\n"
    );
}

int main(int argc, char **argv)
{
    unsigned long version;
    int force;

    /*
     * A bare invocation requests usage. Handle it before accessing
     * /dev/mem so help is available without Amiberry Host Tools.
     */
    if (argc == 1) {
        usage();
        return 0;
    }

    /*
     * Host Tools validation is the first operation for actual commands.
     */
    if (uae_validate(&version) != 0)
        return 1;

    if (argc == 2 && string_equals(argv[1], "version"))
        return command_version(version);

    if (argc == 4 &&
        string_equals(argv[1], "config") &&
        string_equals(argv[2], "get"))
        return command_config_get(argv[3]);

    if (argc == 5 &&
        string_equals(argv[1], "config") &&
        string_equals(argv[2], "set"))
        return command_config_set(argv[3], argv[4]);

    if (argc == 3 &&
        string_equals(argv[1], "config") &&
        string_equals(argv[2], "list"))
        return uae_config_list() == 0 ? 0 : 1;

    if (argc >= 2 && string_equals(argv[1], "clip"))
        return command_clip(argc, argv);

    if (argc >= 2 &&
        (string_equals(argv[1], "disk") || string_equals(argv[1], "host-disk")))
        return uae_disk_command(argc - 1, &argv[1]);

    if (argc == 3 && string_equals(argv[1], "delete"))
        return uae_host_delete(argv[2]) == 0 ? 0 : 1;

    if ((argc == 4 || argc == 5) && string_equals(argv[1], "get")) {
        force = argc == 5 && string_equals(argv[4], "force");
        if (argc == 5 && !force) {
            usage();
            return 2;
        }
        return command_copy_get(argv[2], argv[3], force);
    }

    if ((argc == 4 || argc == 5) && string_equals(argv[1], "put")) {
        force = argc == 5 && string_equals(argv[4], "force");
        if (argc == 5 && !force) {
            usage();
            return 2;
        }
        return command_copy_put(argv[2], argv[3], force);
    }

    usage();
    return 2;
}
