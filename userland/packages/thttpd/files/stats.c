
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/types.h>
#include <sys/utsname.h>
#include <sys/systeminfo.h>
#include <sys/statvfs.h>
#include <sys/mnttab.h>
#include <utmp.h>

static void print_json_string(const char *s)
{
    const unsigned char *p;

    if (s == NULL) {
        printf("null");
        return;
    }

    putchar('"');

    p = (const unsigned char *)s;

    while (*p) {
        unsigned char c = *p++;

        if (c == '"' || c == '\\') {
            putchar('\\');
            putchar((int)c);
        } else if (c == '\n' || c == '\r' || c == '\t') {
            putchar(' ');
        } else if (c >= 0x20 && c != 0x7f) {
            putchar((int)c);
        }
    }

    putchar('"');
}

/*
 * Print a 64-bit unsigned integer without relying on printf's
 * long-long format support.
 */
static void print_u64(unsigned long long value)
{
    char digits[24];
    int count = 0;

    if (value == 0) {
        putchar('0');
        return;
    }

    while (value > 0 && count < (int)sizeof(digits)) {
        digits[count++] = (char)('0' + value % 10ULL);
        value /= 10ULL;
    }

    while (count > 0)
        putchar(digits[--count]);
}

static void copy_capped(char *dst, size_t cap, const char *src)
{
    if (cap == 0)
        return;

    if (src == NULL) {
        dst[0] = '\0';
        return;
    }

    strncpy(dst, src, cap - 1);
    dst[cap - 1] = '\0';
}

static void read_system_info(char *hostname, size_t hostname_size,
                             char *os_name, size_t os_name_size,
                             char *release, size_t release_size,
                             char *version, size_t version_size,
                             char *machine, size_t machine_size,
                             char *architecture, size_t architecture_size)
{
    char buffer[256];

    copy_capped(hostname, hostname_size, "unavailable");
    copy_capped(os_name, os_name_size, "unavailable");
    copy_capped(release, release_size, "unavailable");
    copy_capped(version, version_size, "unavailable");
    copy_capped(machine, machine_size, "unavailable");
    copy_capped(architecture, architecture_size, "unavailable");

#define READ_SYSINFO(command, destination, capacity) \
    do { \
        memset(buffer, 0, sizeof(buffer)); \
        if (sysinfo(command, buffer, sizeof(buffer)) > 0) \
            copy_capped(destination, capacity, buffer); \
    } while (0)

    READ_SYSINFO(SI_HOSTNAME, hostname, hostname_size);
    READ_SYSINFO(SI_SYSNAME, os_name, os_name_size);
    READ_SYSINFO(SI_RELEASE, release, release_size);
    READ_SYSINFO(SI_VERSION, version, version_size);
    READ_SYSINFO(SI_MACHINE, machine, machine_size);
    READ_SYSINFO(SI_ARCHITECTURE, architecture, architecture_size);

#undef READ_SYSINFO
}

/*
 * Read active users from utmp and boot time from wtmp.
 *
 * utmp contains current login sessions.
 * wtmp contains historical accounting records, including BOOT_TIME.
 */
static void read_login_stats(char *uptime, size_t uptime_size,
                             int *users, int *users_valid)
{
    FILE *fp;
    struct utmp *entry;
    struct utmp record;
    time_t boot_time = (time_t)0;
    time_t now;
    unsigned long elapsed;
    unsigned long days;
    unsigned long hours;
    unsigned long minutes;
    unsigned long seconds;
    int boot_found = 0;

    copy_capped(uptime, uptime_size, "unavailable");
    *users = 0;
    *users_valid = 0;

    /*
     * Read current login sessions using the original
     * AMIX utmp interface.
     */
    fp = fopen(UTMP_FILE, "r");

    if (fp == NULL)
        return;

    fclose(fp);

    setutent();

    while ((entry = getutent()) != NULL) {
        if (entry->ut_type == USER_PROCESS)
            (*users)++;
    }

    endutent();
    *users_valid = 1;

    /*
     * Read historical boot records directly from wtmp.
     */
    fp = fopen(WTMP_FILE, "r");

    if (fp == NULL)
        return;

    while (fread(&record, sizeof(record), 1, fp) == 1) {
        if (record.ut_type == BOOT_TIME) {
            boot_time = record.ut_time;
            boot_found = 1;
        }
    }

    fclose(fp);

    if (!boot_found || boot_time <= (time_t)0)
        return;

    now = time(NULL);

    if (now < boot_time)
        return;

    elapsed = (unsigned long)(now - boot_time);

    days = elapsed / 86400UL;
    hours = (elapsed % 86400UL) / 3600UL;
    minutes = (elapsed % 3600UL) / 60UL;
    seconds = elapsed % 60UL;

    if (days > 0) {
        sprintf(uptime, "%lu days, %02lu:%02lu:%02lu",
                days, hours, minutes, seconds);
    } else {
        sprintf(uptime, "%02lu:%02lu:%02lu",
                hours, minutes, seconds);
    }
}

static void print_space_value(int valid, unsigned long long value)
{
    if (valid)
        print_u64(value);
    else
        printf("null");
}

static void print_mounts(void)
{
    FILE *fp;
    struct mnttab mount;
    struct statvfs fs;
    unsigned long block_size;
    unsigned long long total_blocks;
    unsigned long long free_blocks;
    unsigned long long available_blocks;
    unsigned long long total_bytes;
    unsigned long long free_bytes;
    unsigned long long available_bytes;
    unsigned long long used_bytes;
    int first = 1;
    int stat_valid;

    fp = fopen(MNTTAB, "r");

    if (fp == NULL) {
        printf("null");
        return;
    }

    printf("[");

    while (getmntent(fp, &mount) == 0) {
        stat_valid = 0;
        total_bytes = 0;
        free_bytes = 0;
        available_bytes = 0;
        used_bytes = 0;

        if (mount.mnt_mountp != NULL &&
            statvfs(mount.mnt_mountp, &fs) == 0) {

            block_size = fs.f_frsize;

            if (block_size == 0)
                block_size = fs.f_bsize;

            if (block_size != 0) {
                total_blocks = (unsigned long long)fs.f_blocks;
                free_blocks = (unsigned long long)fs.f_bfree;
                available_blocks = (unsigned long long)fs.f_bavail;

                total_bytes = total_blocks * (unsigned long long)block_size;
                free_bytes = free_blocks * (unsigned long long)block_size;
                available_bytes =
                    available_blocks * (unsigned long long)block_size;

                if (free_blocks <= total_blocks) {
                    used_bytes = (total_blocks - free_blocks) *
                                 (unsigned long long)block_size;
                }

                stat_valid = 1;
            }
        }

        if (!first)
            putchar(',');

        first = 0;

        printf("{\"device\":");
        print_json_string(mount.mnt_special);

        printf(",\"mountpoint\":");
        print_json_string(mount.mnt_mountp);

        printf(",\"type\":");
        print_json_string(mount.mnt_fstype);

        printf(",\"total_bytes\":");
        print_space_value(stat_valid, total_bytes);

        printf(",\"used_bytes\":");
        print_space_value(stat_valid, used_bytes);

        printf(",\"free_bytes\":");
        print_space_value(stat_valid, free_bytes);

        printf(",\"available_bytes\":");
        print_space_value(stat_valid, available_bytes);

        printf("}");
    }

    printf("]");

    fclose(fp);
}

int main(void)
{
    char uptime[128];
    char hostname[128];
    char os_name[128];
    char release[128];
    char version[128];
    char machine[128];
    char architecture[128];
    char time_buf[64];
    int users;
    int users_valid;
    time_t now;
    struct tm *tm_info;

    read_login_stats(uptime, sizeof(uptime), &users, &users_valid);

    read_system_info(hostname, sizeof(hostname),
                     os_name, sizeof(os_name),
                     release, sizeof(release),
                     version, sizeof(version),
                     machine, sizeof(machine),
                     architecture, sizeof(architecture));

    now = time(NULL);
    tm_info = localtime(&now);

    if (tm_info == NULL ||
        strftime(time_buf, sizeof(time_buf),
                 "%Y-%m-%d %H:%M:%S", tm_info) == 0) {
        copy_capped(time_buf, sizeof(time_buf), "unavailable");
    }

    /* A CGI header block: thttpd writes the status line itself. */
    printf("Content-Type: application/json\r\n");
    printf("Cache-Control: no-store\r\n");
    printf("\r\n");

    printf("{\"hostname\":");
    print_json_string(hostname);

    printf(",\"os_name\":");
    print_json_string(os_name);

    printf(",\"release\":");
    print_json_string(release);

    printf(",\"version\":");
    print_json_string(version);

    printf(",\"machine\":");
    print_json_string(machine);

    printf(",\"architecture\":");
    print_json_string(architecture);

    printf(",\"uptime\":");
    print_json_string(uptime);

    printf(",\"users\":");
    if (users_valid)
        printf("%d", users);
    else
        printf("null");

    printf(",\"updated\":");
    print_json_string(time_buf);

    printf(",\"mounts\":");
    print_mounts();

    printf("}\n");

    return 0;
}
