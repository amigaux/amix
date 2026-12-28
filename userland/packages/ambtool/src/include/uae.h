/*
 * Based on Host-Tools, https://github.com/BlitterStudio/host-tools
 * Copyright (C) 2020-2026 Dimitris Panokostas
 * Ported to Amiga UNIX in 2026 by SonnyJim, with the help of an LLM.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef AMBTOOL_UAE_H
#define AMBTOOL_UAE_H

typedef struct uae_runtime {
    unsigned long board_base;
    unsigned long hosttools_base;
    unsigned long board_page;
    unsigned long buffer_page;
    unsigned long board_stack_top;
    unsigned long hosttools_entry;
    unsigned long rtarea_page;
    unsigned long hosttools_offset;
} uae_runtime;

int uae_runtime_get(uae_runtime *runtime);

int uae_validate(unsigned long *version);

int uae_require_native_code(void);

int uae_config_get(
    const char *name,
    char *value,
    unsigned int value_size
);

int uae_config_list(void);
int uae_config_get_all(const char *name);

int uae_config_set(
    const char *name,
    const char *value
);

int uae_copy_get(
    const char *host_path,
    const char *amix_destination,
    int force
);

int uae_copy_put(
    const char *amix_source,
    const char *host_path,
    int force
);

int uae_host_delete(const char *host_path);

int uae_clip_copy_stdin(void);

int uae_clip_copy_args(int argc, char **argv, int first_argument);

int uae_clip_paste(void);

int uae_disk_command(int argc, char **argv);

unsigned long uae_calltrap6(
    unsigned long stack_top,
    unsigned long entry,
    unsigned long arg0,
    unsigned long arg1,
    unsigned long arg2,
    unsigned long arg3,
    unsigned long arg4,
    unsigned long arg5
);

#endif
