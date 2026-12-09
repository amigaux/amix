/*
 * compose.c - the compose check before a kernel-space transaction, and
 * the pending note after a refusal that came too late for it (0.3.19).
 *
 * Copyright (c) 2026 Jussi Alanärä.
 * MIT license - see LICENSE in this directory.
 *
 * The compose check.  Before the first pkgadd of a transaction that will
 * run the kbootset trigger (C2-4 §3), apkg asks kbootset whether the set
 * would compose, on the files as they would be after the transaction:
 *
 *   1. a shadow root S = <target>/var/apkg/shadow.<pid> holds the line
 *      directories /stand/k<NN>/ and /etc/conf/mod.d/ (hard links where
 *      the filesystem allows; kbootset build only reads them), and
 *      copies of /etc/conf/modreg.d/, /etc/conf/modreg.local.d/, the
 *      install records /var/apkg/kpkg/, /etc/default/bootset and
 *      /etc/vfstab (the names C2-4 v38 §23's card numbers check reads);
 *   2. the files a package of the transaction replaces or removes (its
 *      record's `file` lines) leave S, and every kernel-space package's
 *      payload (its datastream's root/ archive) is laid in their place,
 *      with the record apkg would write for it (C2-2 §2);
 *   3. the kbootset that will compose runs on S: the transaction's own
 *      (its /sbin/kbootset, from its datastream) when kbootset is in the
 *      set, else the installed one.  `kbootset --has build-check` asks it
 *      whether it has `build --check` (C2-4 v33: build's gates and
 *      commit's planning, nothing written); without it, a plain
 *      `kbootset -R S --journal S/var/kbootset/journal build`, which
 *      writes only S/stand/gen and S/etc/default/bootset.
 *
 * Status 3 or 4: the transaction is refused before anything is installed
 * (exit 7, kbootset's line passed on).  Any other outcome -- the check
 * could not be laid or run, status 1 or 2 -- is said in one line, and the
 * transaction goes on as before the check existed.  S is removed on every
 * path, on SIGINT, SIGTERM, SIGHUP and SIGQUIT too (with the kbootset
 * child stopped first); a shadow whose apkg is gone (SIGKILL, a power
 * cut) is removed by the next check.
 *
 * A plain build sees every gate kbootset checks at build.  Commit alone
 * checks the store (read-only, a full control block, store space: gate
 * 5), the arena (gate 4) and the manifest; only `build --check` sees
 * those before the install.
 *
 * The pending note.  When the trigger is refused after the packages are
 * installed (status 3 or 4 at build or commit), <target>/var/apkg/
 * kspace.pending records the kbootset line and the set; every apkg
 * command shows it until a commit succeeds.  `apkg recover` with no
 * journal runs the build and commit again.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <signal.h>
#include <time.h>
#include <fcntl.h>
#include <dirent.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#include "apkg.h"

#define SHADOW_PFX  "shadow."
#define PENDING     "/var/apkg/kspace.pending"
#define KB_PATH     "/sbin/kbootset"

/* ---------------- the shadow's lifetime ---------------- */

static char *sh_dir = NULL;     /* the shadow being laid, for the handler */
static int sh_child = 0;        /* the kbootset running on it             */
static char *kc_shown = NULL;   /* the lines the last check showed (0.3.23) */

static int sh_rm(const char *path)
{
    struct stat st;
    DIR *d;
    struct dirent *de;
    char *sub;
    int rc;

    if (lstat(path, &st) != 0)
        return errno == ENOENT ? 0 : -1;
    if (!S_ISDIR(st.st_mode))
        return unlink(path);
    rc = 0;
    d = opendir(path);
    if (d != NULL) {
        while ((de = readdir(d)) != NULL) {
            if (strcmp(de->d_name, ".") == 0 || strcmp(de->d_name, "..") == 0)
                continue;
            sub = cat3(path, "/", de->d_name);
            if (sh_rm(sub) != 0)
                rc = -1;
            free(sub);
        }
        closedir(d);
    }
    if (rmdir(path) != 0)
        rc = -1;
    return rc;
}

static void sh_signal(int sig)
{
    int st;

    if (sh_child > 0) {
        (void)kill(sh_child, SIGTERM);
        (void)waitpid(sh_child, &st, 0);
        sh_child = 0;
    }
    if (sh_dir != NULL)
        (void)sh_rm(sh_dir);
    (void)signal(sig, SIG_DFL);
    (void)kill(getpid(), sig);
    _exit(128 + sig);
}

static void (*old_int)(int);
static void (*old_term)(int);
static void (*old_hup)(int);
static void (*old_quit)(int);

static void sh_guard(const char *dir)
{
    sh_dir = (char *)dir;
    old_int = signal(SIGINT, sh_signal);
    old_term = signal(SIGTERM, sh_signal);
    old_hup = signal(SIGHUP, sh_signal);
    old_quit = signal(SIGQUIT, sh_signal);
}

static void sh_unguard(void)
{
    (void)signal(SIGINT, old_int);
    (void)signal(SIGTERM, old_term);
    (void)signal(SIGHUP, old_hup);
    (void)signal(SIGQUIT, old_quit);
    sh_dir = NULL;
}

/* shadows left by an apkg that is gone (SIGKILL, a power cut) */
static void sweep_stale(const char *apkgdir)
{
    DIR *d;
    struct dirent *de;
    char *sub;
    long pid;

    d = opendir(apkgdir);
    if (d == NULL)
        return;
    while ((de = readdir(d)) != NULL) {
        if (strncmp(de->d_name, SHADOW_PFX, sizeof(SHADOW_PFX) - 1) != 0)
            continue;
        pid = atol(de->d_name + sizeof(SHADOW_PFX) - 1);
        if (pid <= 0 || pid == (long)getpid())
            continue;
        if (kill((pid_t)pid, 0) == 0 || errno != ESRCH)
            continue;
        sub = cat3(apkgdir, "/", de->d_name);
        if (sh_rm(sub) == 0)
            note("removed the compose check's shadow %s (apkg %ld is gone)",
                 sub, pid);
        free(sub);
    }
    closedir(d);
}

/* ---------------- laying the shadow ---------------- */

/* dst := src: a hard link when link_ok and the filesystem allows, else a
 * copy (dst unlinked first, so a linked file is never written through) */
static int put_file(const char *src, const char *dst, int link_ok)
{
    struct stat st;
    char buf[8192];
    int in;
    int out;
    int n;
    int rc;

    if (stat(src, &st) != 0)
        return -1;
    (void)unlink(dst);
    if (link_ok && link(src, dst) == 0)
        return 0;
    in = open(src, O_RDONLY);
    if (in < 0)
        return -1;
    out = open(dst, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (out < 0) {
        close(in);
        return -1;
    }
    rc = 0;
    while ((n = (int)read(in, buf, sizeof(buf))) > 0)
        if (write(out, buf, (unsigned)n) != n) {
            rc = -1;
            break;
        }
    if (n < 0)
        rc = -1;
    close(in);
    if (close(out) != 0)
        rc = -1;
    if (rc == 0)
        (void)chmod(dst, st.st_mode & 07777);
    return rc;
}

/* the regular files and directories of src under dst; a src that is not
 * there is nothing to mirror */
static int mirror(const char *src, const char *dst, int link_ok)
{
    struct stat st;
    DIR *d;
    struct dirent *de;
    char *s;
    char *t;
    int rc;

    if (lstat(src, &st) != 0)
        return errno == ENOENT ? 0 : -1;
    if (S_ISREG(st.st_mode)) {
        t = dirname_of(dst);
        rc = mkpath(t);
        free(t);
        return rc != 0 ? -1 : put_file(src, dst, link_ok);
    }
    if (!S_ISDIR(st.st_mode))
        return 0;
    if (mkpath(dst) != 0)
        return -1;
    d = opendir(src);
    if (d == NULL)
        return -1;
    rc = 0;
    while (rc == 0 && (de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, ".") == 0 || strcmp(de->d_name, "..") == 0)
            continue;
        s = cat3(src, "/", de->d_name);
        t = cat3(dst, "/", de->d_name);
        rc = mirror(s, t, link_ok);
        free(s);
        free(t);
    }
    closedir(d);
    return rc;
}

static unsigned long hexn(const char *p, int n)
{
    unsigned long v;
    int i;
    int c;

    v = 0;
    for (i = 0; i < n; i++) {
        c = (unsigned char)p[i];
        if (c >= '0' && c <= '9')
            c -= '0';
        else if (c >= 'a' && c <= 'f')
            c = c - 'a' + 10;
        else if (c >= 'A' && c <= 'F')
            c = c - 'A' + 10;
        else
            return (unsigned long)-1;
        v = v * 16 + (unsigned long)c;
    }
    return v;
}

static unsigned long octn(const char *p, int n)
{
    unsigned long v;
    int i;

    v = 0;
    for (i = 0; i < n; i++) {
        if (p[i] < '0' || p[i] > '7')
            return (unsigned long)-1;
        v = v * 8 + (unsigned long)(p[i] - '0');
    }
    return v;
}

static void why_set(char *why, unsigned cap, const char *a, const char *b)
{
    unsigned n;

    n = 0;
    while (a != NULL && *a != '\0' && n + 1 < cap)
        why[n++] = *a++;
    while (b != NULL && *b != '\0' && n + 1 < cap)
        why[n++] = *b++;
    why[n] = '\0';
}

/* a payload name is laid only when it stays below its base */
static int safe_rel(const char *rel)
{
    const char *p;

    if (*rel == '\0' || *rel == '/')
        return 0;
    for (p = rel; *p != '\0'; ) {
        if (p[0] == '.' && p[1] == '.' && (p[2] == '/' || p[2] == '\0'))
            return 0;
        while (*p != '\0' && *p != '/')
            p++;
        while (*p == '/')
            p++;
    }
    return 1;
}

static void list_add(char ***list, int *n, const char *s)
{
    *list = (char **)xrealloc((char *)*list,
                              (unsigned)((*n + 1) * sizeof(char *)));
    (*list)[(*n)++] = xstrdup(s);
}

static void list_free(char **list, int n)
{
    int i;

    for (i = 0; i < n; i++)
        free(list[i]);
    if (list != NULL)
        free((char *)list);
}

/* Lay the payload of a datastream -- the root/<path> (and reloc/<path>,
 * below basedir) entries of the archives after the first -- under base.
 * The installed path of every regular file goes into *list.  0 = laid,
 * -1 = not (why). */
static int ds_extract(const char *ds, const char *base, const char *basedir,
                      char ***list, int *nlist, char *why, unsigned cap)
{
    FILE *fp;
    FILE *out;
    char hdr[8193];
    char name[512];
    char buf[8192];
    char *inst;
    char *dst;
    char *dir;
    const char *rel;
    unsigned long off;
    unsigned long mode;
    unsigned long fsz;
    unsigned long nsz;
    unsigned long dataoff;
    unsigned long left;
    unsigned n;
    unsigned i;
    int arch;
    int odc;
    int rc;

    fp = fopen(ds, "rb");
    if (fp == NULL) {
        why_set(why, cap, "cannot read ", ds);
        return -1;
    }
    n = (unsigned)fread(hdr, 1, sizeof(hdr) - 1, fp);
    hdr[n] = '\0';
    off = 0;
    for (i = 0; i + 16 <= n; i++)
        if (memcmp(hdr + i, "# end of header\n", 16) == 0) {
            off = (i + 16 + 511UL) & ~511UL;
            break;
        }
    if (n < 21 || strncmp(hdr, "# PaCkAgE DaTaStReAm\n", 21) != 0 ||
        off == 0) {
        fclose(fp);
        why_set(why, cap, "not a datastream: ", ds);
        return -1;
    }
    arch = 0;
    rc = 0;
    for (;;) {
        if (fseek(fp, (long)off, SEEK_SET) != 0 ||
            fread(hdr, 1, 110, fp) < 76)
            break;
        if (strncmp(hdr, "070701", 6) == 0 || strncmp(hdr, "070702", 6) == 0) {
            odc = 0;
            mode = hexn(hdr + 14, 8);
            fsz = hexn(hdr + 54, 8);
            nsz = hexn(hdr + 94, 8);
        } else if (strncmp(hdr, "070707", 6) == 0) {
            odc = 1;
            mode = octn(hdr + 18, 6);
            nsz = octn(hdr + 59, 6);
            fsz = octn(hdr + 65, 11);
        } else {
            if (arch == 0) {
                why_set(why, cap, "not a cpio archive in ", ds);
                rc = -1;
            }
            break;          /* past the last archive */
        }
        if (mode == (unsigned long)-1 || fsz == (unsigned long)-1 ||
            nsz == (unsigned long)-1 || nsz == 0 || nsz > sizeof(name)) {
            why_set(why, cap, "a bad cpio header in ", ds);
            rc = -1;
            break;
        }
        if (fseek(fp, (long)(off + (odc ? 76 : 110)), SEEK_SET) != 0 ||
            fread(name, 1, (unsigned)nsz, fp) != (unsigned)nsz) {
            why_set(why, cap, "a truncated cpio name in ", ds);
            rc = -1;
            break;
        }
        name[nsz - 1] = '\0';
        dataoff = off + (odc ? 76 : 110) + nsz;
        if (!odc)
            dataoff = (dataoff + 3) & ~3UL;
        off = dataoff + fsz;
        if (!odc)
            off = (off + 3) & ~3UL;
        if (strcmp(name, "TRAILER!!!") == 0) {
            arch++;
            off = (off + 511UL) & ~511UL;
            continue;
        }
        if (arch == 0)
            continue;
        if (strncmp(name, "root/", 5) == 0) {
            rel = name + 5;
            inst = cat2("/", rel);
        } else if (strncmp(name, "reloc/", 6) == 0) {
            rel = name + 6;
            inst = strcmp(basedir, "/") == 0 ? cat2("/", rel) :
                   cat3(basedir, "/", rel);
        } else {
            continue;       /* pkginfo, pkgmap, install/, root, reloc */
        }
        if (!safe_rel(rel) || inst[0] != '/') {
            why_set(why, cap, "a payload path outside the root: ", name);
            free(inst);
            rc = -1;
            break;
        }
        dst = cat2(base, inst);
        if ((mode & 0170000UL) == 0040000UL) {
            if (mkpath(dst) != 0) {
                why_set(why, cap, "cannot create ", dst);
                rc = -1;
            }
        } else if ((mode & 0170000UL) == 0100000UL) {
            dir = dirname_of(dst);
            if (mkpath(dir) != 0) {
                why_set(why, cap, "cannot create ", dir);
                rc = -1;
            }
            free(dir);
            (void)unlink(dst);          /* never through a link */
            out = rc == 0 ? fopen(dst, "wb") : NULL;
            if (rc == 0 && out == NULL) {
                why_set(why, cap, "cannot write ", dst);
                rc = -1;
            }
            if (rc == 0 && fseek(fp, (long)dataoff, SEEK_SET) != 0)
                rc = -1;
            for (left = fsz; rc == 0 && left > 0; left -= n) {
                n = left > sizeof(buf) ? (unsigned)sizeof(buf) :
                    (unsigned)left;
                if (fread(buf, 1, n, fp) != n) {
                    why_set(why, cap, "a truncated payload in ", ds);
                    rc = -1;
                } else if (fwrite(buf, 1, n, out) != n) {
                    why_set(why, cap, "cannot write ", dst);
                    rc = -1;
                }
                if (rc != 0)
                    break;
            }
            if (out != NULL && fclose(out) != 0 && rc == 0) {
                why_set(why, cap, "cannot write ", dst);
                rc = -1;
            }
            if (rc == 0) {
                (void)chmod(dst, (int)(mode & 07777));
                list_add(list, nlist, inst);
            }
        }
        free(dst);
        free(inst);
        if (rc != 0)
            break;
    }
    fclose(fp);
    if (rc == 0 && arch < 2) {
        why_set(why, cap, "no payload archive in ", ds);
        rc = -1;
    }
    return rc;
}

static int cmp_str(const void *a, const void *b)
{
    return strcmp(*(char * const *)a, *(char * const *)b);
}

/* the record apkg writes after the pkgadd (C2-2 §2, kpkg_write_record_
 * fields), written for the shadow from the laid payload */
static int shadow_record(const char *S, const struct txnpkg *p,
                         char **paths, int n)
{
    char *dir;
    char *path;
    char *tmp;
    char *full;
    char hex[65];
    FILE *fp;
    long sz;
    int i;
    int rc;

    dir = cat2(S, "/var/apkg/kpkg");
    if (mkpath(dir) != 0) {
        free(dir);
        return -1;
    }
    path = cat3(dir, "/", p->reckey);
    free(dir);
    tmp = cat2(path, ".new");
    fp = fopen(tmp, "w");
    if (fp == NULL) {
        free(tmp);
        free(path);
        return -1;
    }
    qsort((char *)paths, (unsigned)n, sizeof(char *), cmp_str);
    fprintf(fp, "name %s\n", p->name);
    fprintf(fp, "version %s\n", p->version);
    fprintf(fp, "role %s\n", p->role);
    fprintf(fp, "line %s\n", p->kline);
    if (strcmp(p->role, "loader") == 0) {
        fprintf(fp, "loader %s\n", p->loaderv);
    } else {
        fprintf(fp, "kabi %s\n", p->kabi);
        fprintf(fp, "pin %s\n", p->pin);
    }
    fprintf(fp, "sha256 %s\n", p->sha256);
    fprintf(fp, "source %s\n", p->source);
    fprintf(fp, "installed %ld\n", (long)time((time_t *)0));
    fprintf(fp, "verified no\n");
    rc = 0;
    for (i = 0; i < n && rc == 0; i++) {
        full = cat2(S, paths[i]);
        sz = file_size(full);
        if (sz < 0 || sha256_file(full, hex) != 0)
            rc = -1;
        else
            fprintf(fp, "file %s %ld %s\n", paths[i], sz, hex);
        free(full);
    }
    if (fclose(fp) != 0)
        rc = -1;
    if (rc == 0 && rename(tmp, path) != 0)
        rc = -1;
    if (rc != 0)
        (void)unlink(tmp);
    free(tmp);
    free(path);
    return rc;
}

/* a package the transaction replaces or removes: its recorded files and
 * its record leave the shadow (an upgrade's new payload comes after) */
static void shadow_drop(const struct conf *cf, const char *S,
                        const char *reckey)
{
    char line[1024];
    char *live;
    char *p;
    char *e;
    char *full;
    FILE *fp;

    live = cat3(cf->kpkgdir, "/", reckey);
    fp = fopen(live, "r");
    free(live);
    if (fp != NULL) {
        while (fgets(line, (int)sizeof(line), fp) != NULL) {
            if (strncmp(line, "file /", 6) != 0)
                continue;
            p = line + 5;
            for (e = p; *e != '\0' && *e != ' ' && *e != '\n'; e++)
                ;
            *e = '\0';
            full = cat2(S, p);
            (void)unlink(full);
            free(full);
        }
        fclose(fp);
    }
    full = cat3(S, "/var/apkg/kpkg/", reckey);
    (void)unlink(full);
    free(full);
}

/* bytes of the shadow's own files (not linked from the live tree), and
 * how many are links: the check's disk cost, said with -v */
static void shadow_size(const char *path, long *own, long *linked)
{
    struct stat st;
    DIR *d;
    struct dirent *de;
    char *sub;

    if (lstat(path, &st) != 0)
        return;
    if (S_ISREG(st.st_mode)) {
        if (st.st_nlink > 1)
            (*linked)++;
        else
            *own += (long)st.st_size;
        return;
    }
    if (!S_ISDIR(st.st_mode))
        return;
    d = opendir(path);
    if (d == NULL)
        return;
    while ((de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, ".") == 0 || strcmp(de->d_name, "..") == 0)
            continue;
        sub = cat3(path, "/", de->d_name);
        shadow_size(sub, own, linked);
        free(sub);
    }
    closedir(d);
}

/* ---------------- running kbootset quietly ---------------- */

/* a build's outcome line (C2-4 §21): "check: generation N would commit
 * ...", "... nothing to commit ...", or a plain build's "generation N
 * built ..."; any other "kbootset: " line at status 0 is something the
 * user must read (§22's root-record warning, later ones) */
static int outcome_line(const char *line)
{
    const char *m;

    m = line + 10;                      /* after "kbootset: " */
    if (strncmp(m, "check: generation ", 18) == 0 ||
        strstr(m, "nothing to commit") != NULL)
        return 1;
    if (strncmp(m, "generation ", 11) == 0 && strstr(m, " built") != NULL)
        return 1;
    return 0;
}

/* append the n bytes at s to the malloced string *buf */
static void buf_add(char **buf, const char *s, unsigned n)
{
    unsigned have;

    have = *buf != NULL ? (unsigned)strlen(*buf) : 0;
    *buf = (char *)xrealloc(*buf, have + n + 1);
    memcpy(*buf + have, s, n);
    (*buf)[have + n] = '\0';
}

/* one kbootset call, stdout and stderr read back: every line passed
 * through with -v (unless all); the "kbootset: " lines (all: every line)
 * kept in lines[] (cut at cap), the last "kbootset: " one in last[].
 * pass (may be NULL): every "kbootset: " line but an outcome line,
 * whole however long, into a malloced string (0.3.20).
 * Returns the exit status, -1 when it could not run or died on a signal. */
static int quiet_run(char **argv, int all, char *lines, unsigned linescap,
                     char *last, unsigned lastcap, char **pass)
{
    int pfd[2];
    int pid;
    int st;
    int fd;
    char buf[512];
    char line[1024];
    unsigned used;
    unsigned n;
    unsigned k;
    int r;
    int j;
    int cont;           /* the line read is the rest of a long one   */
    int keep;           /* ... and that long line is passed on        */

    lines[0] = '\0';
    last[0] = '\0';
    cont = 0;
    keep = 0;
    fflush(stdout);
    fflush(stderr);
    if (pipe(pfd) != 0)
        return -1;
    pid = fork();
    if (pid < 0) {
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        fd = open("/dev/null", O_RDONLY);
        if (fd >= 0) {
            (void)dup2(fd, 0);
            if (fd > 0)
                (void)close(fd);
        }
        (void)dup2(pfd[1], 1);
        (void)dup2(pfd[1], 2);
        if (pfd[1] > 2)
            (void)close(pfd[1]);
        execv(argv[0], argv);
        _exit(127);
    }
    sh_child = pid;
    close(pfd[1]);
    used = 0;
    for (;;) {
        r = (int)read(pfd[0], buf, sizeof(buf));
        if (r <= 0)
            break;
        for (j = 0; j < r; j++) {
            if (used < sizeof(line) - 1)
                line[used++] = buf[j];
            if (buf[j] != '\n' && used < sizeof(line) - 1)
                continue;
            line[used] = '\0';
            used = 0;
            if (opt_verbose && !all) {
                fputs(line, stdout);
                fflush(stdout);
            }
            if (pass != NULL) {
                if (!cont)
                    keep = strncmp(line, "kbootset: ", 10) == 0 &&
                           !outcome_line(line);
                if (keep)
                    buf_add(pass, line, (unsigned)strlen(line));
            }
            /* a line longer than line[] comes in pieces: the next piece
             * is its rest, not a new line */
            cont = line[strlen(line) - 1] != '\n';
            if (!all && strncmp(line, "kbootset: ", 10) != 0)
                continue;
            n = (unsigned)strlen(lines);
            for (k = 0; line[k] != '\0' && n + 2 < linescap; k++)
                lines[n++] = line[k];
            if (n > 0 && lines[n - 1] != '\n' && n + 1 < linescap)
                lines[n++] = '\n';
            lines[n] = '\0';
            if (strncmp(line, "kbootset: ", 10) != 0)
                continue;
            n = (unsigned)strlen(line + 10);
            while (n > 0 && (line[10 + n - 1] == '\n' ||
                             line[10 + n - 1] == '\r'))
                n--;
            if (n >= lastcap)
                n = lastcap - 1;
            memcpy(last, line + 10, n);
            last[n] = '\0';
        }
    }
    if (used > 0 && pass != NULL) {     /* a last line with no newline */
        line[used] = '\0';
        if (!cont)
            keep = strncmp(line, "kbootset: ", 10) == 0 &&
                   !outcome_line(line);
        if (keep)
            buf_add(pass, line, used);
    }
    close(pfd[0]);
    r = waitpid(pid, &st, 0);
    sh_child = 0;
    if (r < 0 || !WIFEXITED(st) || WEXITSTATUS(st) == 127)
        return -1;
    return WEXITSTATUS(st);
}

/* ---------------- the check ---------------- */

/* the length of line without its line end */
static unsigned line_len(const char *line, unsigned n)
{
    while (n > 0 && (line[n - 1] == '\n' || line[n - 1] == '\r'))
        n--;
    return n;
}

int compose_shown(const char *line)
{
    const char *p;
    const char *e;
    unsigned n;

    if (kc_shown == NULL || strncmp(line, "kbootset: card numbers change: ",
                                    31) != 0)
        return 0;
    n = line_len(line, (unsigned)strlen(line));
    for (p = kc_shown; *p != '\0'; p = *e != '\0' ? e + 1 : e) {
        e = strchr(p, '\n');
        if (e == NULL)
            e = p + strlen(p);
        if (line_len(p, (unsigned)(e - p)) == n && memcmp(p, line, n) == 0)
            return 1;
    }
    return 0;
}

/* will this transaction run the kbootset trigger?  kp: the kbootset
 * package it installs, if any */
static int will_trigger(const struct conf *cf, const struct txn *t,
                        const struct txnpkg **kp)
{
    int i;
    int ks;

    *kp = NULL;
    ks = 0;
    for (i = 0; i < t->n; i++) {
        if (t->p[i].kspace)
            ks = 1;
        else if (strcmp(t->p[i].name, KBOOTSET_PKG) == 0 &&
                 strcmp(t->p[i].staged, "-") != 0)
            *kp = &t->p[i];
    }
    if (!ks && *kp != NULL && kspace_has_records(cf))
        ks = 1;
    return ks;
}

/* lay S: the live line directories, modules, parameters, records and
 * bootset, then the transaction over them.  0, or -1 (why) */
static int shadow_lay(const struct conf *cf, const char *live, const char *S,
                      const struct txn *t, char *why, unsigned cap)
{
    static const char *const linked[] = { "/etc/conf/mod.d", NULL };
    static const char *const copied[] = {
        "/etc/conf/modreg.d", "/etc/conf/modreg.local.d", "/var/apkg/kpkg",
        "/etc/default/bootset", "/etc/vfstab", NULL };
    DIR *d;
    struct dirent *de;
    char *s;
    char *dd;
    char *text;
    char *bd;
    char **paths;
    char why2[256];
    int npaths;
    int i;
    int rc;

    rc = 0;
    /* /stand/k<NN>/: the lines' kernels and sidecars */
    s = cat2(live, "/stand");
    d = opendir(s);
    free(s);
    if (d != NULL) {
        while (rc == 0 && (de = readdir(d)) != NULL) {
            if (de->d_name[0] != 'k' || de->d_name[1] < '0' ||
                de->d_name[1] > '9')
                continue;
            s = cat3(live, "/stand/", de->d_name);
            dd = cat3(S, "/stand/", de->d_name);
            rc = mirror(s, dd, 1);
            if (rc != 0)
                why_set(why, cap, "cannot lay ", dd);
            free(s);
            free(dd);
        }
        closedir(d);
    }
    for (i = 0; rc == 0 && linked[i] != NULL; i++) {
        s = cat2(live, linked[i]);
        dd = cat2(S, linked[i]);
        if ((rc = mirror(s, dd, 1)) != 0)
            why_set(why, cap, "cannot lay ", dd);
        free(s);
        free(dd);
    }
    for (i = 0; rc == 0 && copied[i] != NULL; i++) {
        s = cat2(live, copied[i]);
        dd = cat2(S, copied[i]);
        if ((rc = mirror(s, dd, 0)) != 0)
            why_set(why, cap, "cannot lay ", dd);
        free(s);
        free(dd);
    }
    /* what the transaction replaces or removes leaves first */
    for (i = 0; rc == 0 && i < t->n; i++)
        if (t->p[i].kspace)
            shadow_drop(cf, S, t->p[i].reckey);
    /* then each kernel-space package's payload and record */
    for (i = 0; rc == 0 && i < t->n; i++) {
        if (!t->p[i].kspace || strcmp(t->p[i].staged, "-") == 0)
            continue;
        bd = NULL;
        if (ds_member(t->p[i].staged, "pkginfo", &text, why2,
                      sizeof(why2)) == 0) {
            bd = pkginfo_get(text, "BASEDIR");
            free(text);
        }
        paths = NULL;
        npaths = 0;
        rc = ds_extract(t->p[i].staged, S, bd != NULL && bd[0] == '/' ?
                        bd : "/", &paths, &npaths, why, cap);
        if (bd != NULL)
            free(bd);
        if (rc == 0 && shadow_record(S, &t->p[i], paths, npaths) != 0) {
            why_set(why, cap, "cannot write the record of ", t->p[i].name);
            rc = -1;
        }
        list_free(paths, npaths);
    }
    return rc;
}

/* ---------------- the loader on the boot store (0.3.25) ----------------
 *
 * A kernel row may say which loader version the boot store must have
 * (!loader-min=, C2-2) and which one it makes more of the machine with
 * (loader-gain=).  When the store's loader is older, the transaction
 * writes the loader package's boot2 to the store with `kbootset
 * loader-install` before its build: the new loader goes on trial, and the
 * one power-cycle that boots the new generation boots it too (C2-4:
 * mark-good accepts the loader before the generation becomes the default).
 * A needed loader that cannot be written stops the transaction before the
 * build, as a refused build does; a gained one only warns.
 *
 * The plan is made by the pre-flight (kspace_loader, kspace.c), kept in
 * <target>/var/apkg/loader.plan from the compose check on, so that `apkg
 * recover` finds it, and removed when the trigger has committed. */

#define LDRPLAN   "/var/apkg/loader.plan"
#define LDRINFO   "/stand/loader/ldrinfo"
#define LDRBOOT2  "/stand/loader/boot2"

static struct ldrplan {
    int want;           /* the loader version the store should have      */
    int need;           /* 1: !loader-min= (the build needs it); 0: gain */
    int ver;            /* the loader package's version (ldrinfo)        */
    char who[256];      /* the kernel package that asks for it           */
} ldr;

static char *ldr_path(const struct conf *cf, const char *file)
{
    return cat3(cf->root, cf->target, file);
}

/* the version= of the installed loader package's ldrinfo; 0 when none */
int loader_installed(const struct conf *cf)
{
    char line[256];
    char *path;
    FILE *fp;
    int v;

    v = 0;
    path = ldr_path(cf, LDRINFO);
    fp = fopen(path, "r");
    free(path);
    if (fp == NULL)
        return 0;
    while (fgets(line, (int)sizeof(line), fp) != NULL)
        if (strncmp(line, "version=", 8) == 0 && line[8] >= '0' &&
            line[8] <= '9') {
            v = atoi(line + 8);
            break;
        }
    fclose(fp);
    return v;
}

/* what `kbootset status` says of the store's loaders (C2-4:
 * "loader primary: version N, L bytes", "loader secondary: …",
 * "loader trial: version N, <state>…", "loader file: …").  0 read, -1 no
 * store (no primary line, or kbootset could not run) */
int loader_store(const struct conf *cf, struct ldrstore *s)
{
    char *argv[8];
    char *journal;
    char out[4096];
    char last[256];
    char *p;
    int st;

    memset((char *)s, 0, sizeof(*s));
    s->file = LDRFILE_UNKNOWN;
    if (access(cf->kbootset, X_OK) != 0)
        return -1;
    (void)kb_argv(cf, "status", argv, &journal);
    st = quiet_run(argv, 1, out, sizeof(out), last, sizeof(last),
                   (char **)0);
    free(journal);
    if (st != 0)
        return -1;
    for (p = out; *p != '\0'; ) {
        char ln[256];
        unsigned n;

        n = 0;
        while (p[n] != '\0' && p[n] != '\n' && n < sizeof(ln) - 1) {
            ln[n] = p[n];
            n++;
        }
        ln[n] = '\0';
        if (strncmp(ln, "loader primary: version ", 24) == 0) {
            s->found = 1;
            s->primary = atoi(ln + 24);
        } else if (strncmp(ln, "loader secondary: version ", 26) == 0) {
            s->secondary = atoi(ln + 26);
        } else if (strncmp(ln, "loader trial: version ", 22) == 0) {
            s->trial = 1;
            s->failed = strstr(ln, ", did not complete a boot") != NULL;
        } else if (strncmp(ln, "loader file: the same", 21) == 0) {
            s->file = LDRFILE_SAME;
        } else if (strncmp(ln, "loader file: differs", 20) == 0) {
            s->file = LDRFILE_DIFFERS;
        } else if (strncmp(ln, "loader file: none", 17) == 0) {
            s->file = LDRFILE_NONE;
        }
        p = strchr(p, '\n');
        if (p == NULL)
            break;
        p++;
    }
    if (!s->found)
        return -1;
    /* the loader the next boots run: after a trial loader that did not
     * complete a boot, boot1 takes the secondary on every boot */
    s->runs = s->failed ? s->secondary : s->primary;
    return 0;
}

void loader_set_plan(int want, int need, int ver, const char *who)
{
    ldr.want = want;
    ldr.need = need;
    ldr.ver = ver;
    strncpy(ldr.who, who, sizeof(ldr.who) - 1);
    ldr.who[sizeof(ldr.who) - 1] = '\0';
}

int loader_planned(void)
{
    return ldr.want;
}

/* keep the plan in <target>/var/apkg/loader.plan, or remove it; recover
 * reads it after a cut, so it is on the disk before its rename */
static void ldr_save(const struct conf *cf)
{
    char *path;
    char *tmp;
    FILE *fp;
    int bad;

    path = ldr_path(cf, LDRPLAN);
    if (ldr.want == 0) {
        (void)unlink(path);
        free(path);
        return;
    }
    tmp = cat2(path, ".n");
    fp = fopen(tmp, "w");
    bad = fp == NULL;
    if (!bad) {
        fprintf(fp, "apkg-loader 1\nwant %d\nneed %d\nver %d\nkernel %s\n",
                ldr.want, ldr.need, ldr.ver, ldr.who);
        bad = sync_stream(fp, tmp) != 0;
        bad = fclose(fp) != 0 || bad;
    }
    if (bad || rename_synced(tmp, path) != 0) {
        warnx2("cannot write %s", path);
        (void)unlink(tmp);
    }
    free(tmp);
    free(path);
}

/* the plan of this process, else the one kept on the target; 1 = one */
static int ldr_load(const struct conf *cf)
{
    char line[512];
    char *path;
    char *e;
    FILE *fp;

    if (ldr.want != 0)
        return 1;
    path = ldr_path(cf, LDRPLAN);
    fp = fopen(path, "r");
    free(path);
    if (fp == NULL)
        return 0;
    while (fgets(line, (int)sizeof(line), fp) != NULL) {
        e = strchr(line, '\n');
        if (e != NULL)
            *e = '\0';
        if (strncmp(line, "want ", 5) == 0)
            ldr.want = atoi(line + 5);
        else if (strncmp(line, "need ", 5) == 0)
            ldr.need = atoi(line + 5);
        else if (strncmp(line, "ver ", 4) == 0)
            ldr.ver = atoi(line + 4);
        else if (strncmp(line, "kernel ", 7) == 0) {
            strncpy(ldr.who, line + 7, sizeof(ldr.who) - 1);
            ldr.who[sizeof(ldr.who) - 1] = '\0';
        }
    }
    fclose(fp);
    return ldr.want > 0;
}

void loader_done(const struct conf *cf)
{
    ldr.want = 0;
    ldr_save(cf);
}

/* `apkg recover` with no journal and no pending note: a loader this
 * apkg wrote that did not complete a boot is written again, and the set
 * composed again for it.  1 when there is that to do (plan set) */
int loader_retry(const struct conf *cf)
{
    struct ldrstore s;
    int v;

    if (ldr_load(cf))
        return 1;
    if (loader_store(cf, &s) != 0 || !s.failed)
        return 0;
    v = loader_installed(cf);
    if (v <= s.runs)
        return 0;
    loader_set_plan(v, 0, v, "the installed kernel");
    return 1;
}

/* the argv of `kbootset [-R T] --journal J loader-install <T>/stand/
 * loader/boot2 --version V`; *journal and *file and *vbuf to free */
static void ldr_argv(const struct conf *cf, char **argv, char **journal,
                     char **file, char *vbuf)
{
    int ci;

    ci = kb_argv(cf, "loader-install", argv, journal);
    *file = cat3(cf->root, cf->target, LDRBOOT2);
    sprintf(vbuf, "%d", ldr.ver);
    argv[ci + 1] = *file;
    argv[ci + 2] = (char *)"--version";
    argv[ci + 3] = vbuf;
    argv[ci + 4] = NULL;
}

/* print the loader step as a command (bootset=manual, -n); EX_OK */
void loader_print(const struct conf *cf, const char *pfx)
{
    char *argv[12];
    char *journal;
    char *file;
    char vbuf[16];
    int i;

    if (!ldr_load(cf))
        return;
    ldr_argv(cf, argv, &journal, &file, vbuf);
    printf("%s", pfx);
    for (i = 0; argv[i] != NULL; i++)
        printf(" %s", argv[i]);
    printf("\n");
    free(journal);
    free(file);
}

/* the trigger's first step: write the loader when the plan asks for it
 * and the store's loader is older.  EX_OK (written, not needed, or a gain
 * that could not be: warned), EX_BOOTSET (a needed loader not written) */
int loader_step(const struct conf *cf, char *last, unsigned lastcap)
{
    struct ldrstore s;
    char *argv[12];
    char *journal;
    char *file;
    char vbuf[16];
    char why[256];
    int st;
    int v;

    last[0] = '\0';
    if (!ldr_load(cf))
        return EX_OK;
    why[0] = '\0';
    v = loader_installed(cf);
    if (v > 0)
        ldr.ver = v;            /* the file on the target counts */
    if (loader_store(cf, &s) != 0) {
        strcpy(why, "kbootset status shows no boot store");
    } else if (s.runs >= ldr.want) {
        if (opt_verbose)
            note("loader: the boot store runs loader version %d; "
                 "nothing to write", s.runs);
        return EX_OK;
    } else if (ldr.ver < ldr.want) {
        sprintf(why, "the installed loader package is version %d, "
                "below %d", ldr.ver, ldr.want);
    } else if (s.file == LDRFILE_NONE) {
        strcpy(why, "there is no " LDRBOOT2);
    } else if (s.file == LDRFILE_SAME && !s.failed) {
        /* loader-install would only arm the trial again (C2-4) */
        sprintf(why, "the boot store's loader is already " LDRBOOT2
                ", recorded as version %d", s.primary);
    }
    if (why[0] == '\0') {
        ldr_argv(cf, argv, &journal, &file, vbuf);
        if (opt_verbose) {
            int i;

            printf("apkg: running:");
            for (i = 0; argv[i] != NULL; i++)
                printf(" %s", argv[i]);
            printf("\n");
        }
        st = kb_line_run(argv, last, lastcap);
        free(journal);
        free(file);
        if (st == 0)
            return EX_OK;
        if (st < 0)
            sprintf(why, "kbootset loader-install could not run");
        else
            sprintf(why, "kbootset loader-install, status %d%s%.160s", st,
                    last[0] != '\0' ? ": " : "", last);
    }
    if (ldr.need) {
        warnx2("the loader version %d %s needs was not written to the "
               "boot store (%s)", ldr.want, ldr.who, why);
        warnx2("the committed generation is unchanged; 'apkg recover' "
               "tries again");
        return EX_BOOTSET;
    }
    warnx2("the loader was not written to the boot store (%s); %s is set "
           "up with the loader there, version %d", why, ldr.who, s.runs);
    ldr.want = 0;
    ldr_save(cf);
    return EX_OK;
}


static int compose_run(const struct conf *cf, const struct txn *t);

/* the check, then the loader plan kept for 'apkg recover' once the
 * transaction goes ahead */
int compose_check(const struct conf *cf, const struct txn *t)
{
    int rc;

    rc = compose_run(cf, t);
    if (rc == EX_OK && !opt_dryrun && ldr.want != 0)
        ldr_save(cf);
    return rc;
}

static int compose_run(const struct conf *cf, const struct txn *t)
{
    const struct txnpkg *kp;
    char *live;
    char *apkgdir;
    char *S;
    char *kb;
    char *kbroot;
    char *journal;
    char *argv[12];
    char **paths;
    char pidbuf[24];
    char vbuf[16];
    int assume;
    char why[512];
    char lines[2048];
    char last[1024];
    int npaths;
    int check;
    int st;
    int rc;
    long own;
    long linked;
    time_t t0;
    char *pass;         /* kbootset's lines the user must read       */
    const char *done;

    if (opt_dryrun || !will_trigger(cf, t, &kp) || !bootset_auto(cf))
        return EX_OK;
    t0 = time((time_t *)0);
    pass = NULL;
    if (kc_shown != NULL) {
        free(kc_shown);
        kc_shown = NULL;
    }
    done = strcmp(t->verb, "remove") == 0 ? "removed" : "installed";
    live = cat2(cf->root, cf->target);
    apkgdir = cat2(live, "/var/apkg");
    sweep_stale(apkgdir);
    sprintf(pidbuf, "%ld", (long)getpid());
    S = cat3(apkgdir, "/" SHADOW_PFX, pidbuf);
    (void)sh_rm(S);
    sh_guard(S);
    why[0] = '\0';
    kb = NULL;
    rc = mkpath(S);
    if (rc != 0)
        why_set(why, sizeof(why), "cannot create ", S);
    else
        rc = shadow_lay(cf, live, S, t, why, sizeof(why));
    /* the kbootset that will compose: the transaction's own, else the
     * installed one */
    if (rc == 0 && kp != NULL) {
        kbroot = cat2(S, "/.kb");
        paths = NULL;
        npaths = 0;
        rc = ds_extract(kp->staged, kbroot, "/", &paths, &npaths, why,
                        sizeof(why));
        list_free(paths, npaths);
        kb = cat2(kbroot, KB_PATH);
        free(kbroot);
        if (rc == 0)
            (void)chmod(kb, 0755);
    } else if (rc == 0) {
        kb = xstrdup(cf->kbootset);
    }
    if (rc == 0 && access(kb, X_OK) != 0) {
        why_set(why, sizeof(why), "no kbootset at ", kb);
        rc = -1;
    }
    st = -1;
    check = 0;
    if (rc == 0) {
        argv[0] = kb;
        argv[1] = (char *)"--has";
        argv[2] = (char *)"build-check";
        argv[3] = NULL;
        /* the probe (C2-4 v33): exit 0 and a build-check line; an older
         * kbootset's usage text is not shown, -v or not */
        check = quiet_run(argv, 1, lines, sizeof(lines), last,
                          sizeof(last), (char **)0) == 0 &&
                strstr(lines, "build-check") != NULL;
        /* a loader the trigger writes first: the check composes as if it
         * were there (C2-4; an older kbootset has no such option) */
        assume = 0;
        if (check && ldr.want != 0) {
            argv[2] = (char *)"assume-loader";
            assume = quiet_run(argv, 1, lines, sizeof(lines), last,
                               sizeof(last), (char **)0) == 0 &&
                     strstr(lines, "assume-loader") != NULL;
        }
        if (ldr.want != 0 && ldr.need && !assume) {
            warnx2("%s needs loader version %d on the boot store, and the "
                   "kbootset of this set cannot compose for a loader it has "
                   "not written yet", ldr.who, ldr.want);
            warnx2("nothing was %s; in two steps: upgrade the loader and "
                   "kbootset packages, run 'kbootset loader-install "
                   LDRBOOT2 " --version %d', power-cycle, then run this "
                   "again", done, ldr.ver);
            (void)sh_rm(S);
            sh_unguard();
            free(kb);
            free(S);
            free(apkgdir);
            free(live);
            return EX_BOOTGATE;
        }
        journal = cat2(S, "/var/kbootset/journal");
        argv[1] = (char *)"-R";
        argv[2] = S;
        argv[3] = (char *)"--journal";
        argv[4] = journal;
        argv[5] = (char *)"build";
        argv[6] = check ? (char *)"--check" : NULL;
        argv[7] = NULL;
        vbuf[0] = '\0';
        if (assume) {
            sprintf(vbuf, "%d", ldr.ver);
            argv[7] = (char *)"--assume-loader";
            argv[8] = vbuf;
            argv[9] = NULL;
        }
        note("compose check: %s -R %s --journal %s build%s%s%s", kb, S,
             journal, check ? " --check" : "",
             assume ? " --assume-loader " : "", vbuf);
        st = quiet_run(argv, 0, lines, sizeof(lines), last, sizeof(last),
                       &pass);
        free(journal);
        own = 0;
        linked = 0;
        shadow_size(S, &own, &linked);
        note("compose check: status %d in %ld s; the shadow held %ld bytes "
             "of its own and %ld files linked from the live tree", st,
             (long)(time((time_t *)0) - t0), own, linked);
    }
    (void)sh_rm(S);
    sh_unguard();
    rc = EX_OK;
    if (st == 3 || st == 4) {
        if (!opt_verbose) {         /* -v passed them through already */
            fputs(lines, stdout);
            fflush(stdout);
        }
        warnx2("the compose check refused this set (kbootset build%s, "
               "status %d): nothing was %s", check ? " --check" : "",
               st, done);
        warnx2("the generation committed before is unchanged");
        rc = EX_BOOTGATE;
    } else if (st == 0 && pass != NULL) {
        /* the set composes, and kbootset says more than that: shown
         * whole before anything is changed (-v passed them through) */
        if (!opt_verbose) {
            fputs(pass, stdout);
            if (pass[strlen(pass) - 1] != '\n')
                fputc('\n', stdout);
            fflush(stdout);
            kc_shown = pass;    /* the trigger holds these back */
            pass = NULL;
        }
    } else if (st != 0) {
        if (why[0] == '\0') {
            if (st < 0)
                why_set(why, sizeof(why), kb, " could not run");
            else {
                sprintf(pidbuf, "%d", st);
                why_set(why, sizeof(why), "kbootset status ", pidbuf);
                if (last[0] != '\0') {
                    why_set(why + strlen(why), sizeof(why) - strlen(why),
                            ": ", last);
                }
            }
        }
        warnx2("the compose check could not run (%s); the transaction "
               "goes on without it", why);
    }
    if (kb != NULL)
        free(kb);
    if (pass != NULL)
        free(pass);
    free(S);
    free(apkgdir);
    free(live);
    return rc;
}

/* ---------------- the pending note ---------------- */

static char *pending_path(const struct conf *cf)
{
    return cat3(cf->root, cf->target, PENDING);
}

int kspace_pending_exists(const struct conf *cf)
{
    char *p;
    int r;

    p = pending_path(cf);
    r = file_exists(p);
    free(p);
    return r;
}

void kspace_pending_clear(const struct conf *cf)
{
    char *p;

    p = pending_path(cf);
    if (file_exists(p) && unlink(p) == 0)
        printf("apkg: the pending kernel-space note is cleared: the "
               "installed set is composed\n");
    free(p);
}

/* "control seq S: default D, trial T, ..." of `kbootset status` on the
 * live store (C2-4 v33 makes the line contract text): D and T, or -1 when
 * it cannot be read */
static void default_generation(const struct conf *cf, long *def, long *trial)
{
    char *argv[8];
    char *journal;
    char out[4096];
    char last[256];
    char *p;

    *def = -1;
    *trial = -1;
    if (access(cf->kbootset, X_OK) != 0)
        return;
    (void)kb_argv(cf, "status", argv, &journal);
    (void)quiet_run(argv, 1, out, sizeof(out), last, sizeof(last),
                    (char **)0);
    free(journal);
    for (p = out; *p != '\0'; ) {
        if (strncmp(p, "control seq ", 12) == 0) {
            p = strstr(p, "default ");
            if (p == NULL)
                return;
            *def = atol(p + 8);
            p = strstr(p, "trial ");
            if (p != NULL)
                *trial = atol(p + 6);
            return;
        }
        p = strchr(p, '\n');
        if (p == NULL)
            break;
        p++;
    }
}

/* Written after a refused trigger (build or commit, status 3 or 4):
 *   apkg-pending 1
 *   since <seconds>
 *   gate <kbootset's line>
 *   default <D> <T>             (kbootset status, read once, here: status
 *                                may record a re-found store, so it is not
 *                                run again at every command)
 *   pkg <name> <version>        (the set; "-" for a removal)
 * t == NULL (apkg recover): the set and since of the note already there
 * are kept, the gate line and the generations are the new ones. */
void kspace_pending_write(const struct conf *cf, const struct txn *t,
                          const char *gate)
{
    char line[1024];
    char *path;
    char *tmp;
    char *old;
    FILE *in;
    FILE *fp;
    long since;
    long def;
    long trial;
    int i;

    path = pending_path(cf);
    since = (long)time((time_t *)0);
    old = NULL;
    in = fopen(path, "r");
    if (in != NULL) {
        unsigned n;

        n = 0;
        while (fgets(line, (int)sizeof(line), in) != NULL) {
            if (strncmp(line, "since ", 6) == 0)
                since = atol(line + 6);
            else if (t == NULL && strncmp(line, "pkg ", 4) == 0) {
                old = xrealloc(old, n + (unsigned)strlen(line) + 1);
                strcpy(old + n, line);
                n += (unsigned)strlen(line);
            }
        }
        fclose(in);
    }
    tmp = cat2(path, ".n");
    fp = fopen(tmp, "w");
    if (fp == NULL) {
        warnx2("cannot write %s", tmp);
        free(tmp);
        free(path);
        if (old != NULL)
            free(old);
        return;
    }
    default_generation(cf, &def, &trial);
    fprintf(fp, "apkg-pending 1\nsince %ld\n", since);
    fprintf(fp, "gate %s\n", gate != NULL && gate[0] != '\0' ? gate :
            "(kbootset printed no line)");
    fprintf(fp, "default %ld %ld\n", def, trial);
    if (t != NULL) {
        for (i = 0; i < t->n; i++)
            if (t->p[i].done && (t->p[i].kspace ||
                strcmp(t->p[i].name, KBOOTSET_PKG) == 0))
                fprintf(fp, "pkg %s %s\n", t->p[i].name, t->p[i].version);
    } else if (old != NULL) {
        fputs(old, fp);
    }
    if (old != NULL)
        free(old);
    i = sync_stream(fp, tmp);       /* the note outlives a cut: on the disk */
    if (fclose(fp) != 0 || i != 0 || rename_synced(tmp, path) != 0) {
        warnx2("cannot write %s", path);
        (void)unlink(tmp);
    }
    free(tmp);
    free(path);
    kspace_pending_show(cf);
}

/* the note, in plain words, on stderr: shown by every apkg command until
 * a commit succeeds */
void kspace_pending_show(const struct conf *cf)
{
    char line[1024];
    char set[1024];
    char gate[1024];
    char when[64];
    char *path;
    char *e;
    FILE *fp;
    time_t since;
    long def;
    long trial;
    unsigned n;
    int npkg;

    def = -1;
    trial = -1;
    path = pending_path(cf);
    fp = fopen(path, "r");
    free(path);
    if (fp == NULL)
        return;
    gate[0] = '\0';
    set[0] = '\0';
    since = 0;
    npkg = 0;
    while (fgets(line, (int)sizeof(line), fp) != NULL) {
        e = strchr(line, '\n');
        if (e != NULL)
            *e = '\0';
        if (strncmp(line, "since ", 6) == 0) {
            since = (time_t)atol(line + 6);
        } else if (strncmp(line, "default ", 8) == 0) {
            def = atol(line + 8);
            e = strchr(line + 8, ' ');
            trial = e != NULL ? atol(e + 1) : -1;
        } else if (strncmp(line, "gate ", 5) == 0) {
            strncpy(gate, line + 5, sizeof(gate) - 1);
            gate[sizeof(gate) - 1] = '\0';
        } else if (strncmp(line, "pkg ", 4) == 0) {
            n = (unsigned)strlen(set);
            if (n + strlen(line + 4) + 3 < sizeof(set)) {
                if (n > 0)
                    strcat(set, ", ");
                strcat(set, line + 4);
            }
            npkg++;
        }
    }
    fclose(fp);
    when[0] = '\0';
    if (since != 0)
        (void)strftime(when, sizeof(when), "%Y-%m-%d %H:%M",
                       localtime(&since));
    warnx2("kernel space: %s installed that no boot generation holds%s%s%s",
           npkg == 1 ? "a package is" : "packages are",
           when[0] != '\0' ? " (since " : "", when,
           when[0] != '\0' ? ")" : "");
    if (set[0] != '\0')
        warnx2("  the set: %s", set);
    warnx2("  kbootset refused it: %s", gate);
    if (def > 0 && trial > 0)
        warnx2("the generations committed before still boot: the next "
               "boot tries generation %ld (on trial), and generation %ld is "
               "the default", trial, def);
    else if (def > 0)
        warnx2("the generation committed before still boots: generation %ld",
               def);
    else
        warnx2("the generation committed before still boots");
    warnx2("next: remove or replace what kbootset's line names ('apkg "
           "remove <name>', 'apkg upgrade <name>'), or fix it; 'apkg "
           "recover' then composes the installed set again");
}

