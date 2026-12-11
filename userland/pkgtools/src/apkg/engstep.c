/*
 * engstep.c - a copy of the package database around the engine step.
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT license - see LICENSE.
 *
 * An engine older than APKGENG 1.12.12 writes the contents file and lays
 * its own binaries without fsync: a power cut while it lays APKGENG can
 * leave the contents file at its size but mostly unwritten (NULs) and the
 * engine's binaries short, and then neither the engine nor the stock
 * pkgadd can lay APKGENG again.  So apkg keeps a copy of the contents file
 * and of <sadm>/pkg/APKGENG from before the step, settled, and a marker
 * that the step is in flight:
 *
 *   begin  (1) a copy without its marker is stale: removed
 *          (2) the copy, every file settled and every directory fsynced
 *          (3) sync(), then the marker (engsave/STEP) by rename_synced
 *   the engine lays APKGENG
 *   end    (5) sync(); the contents file settled; a short wait for what
 *              the engine wrote without fsync (its binaries, pkg records)
 *          (6) the marker removed, its directory fsynced
 *          (7) the copy removed
 *   and only then is the journal cleared, so a marker means a journal.
 *
 * Recovery (recover, and before every upgrade): the marker present means
 * the step was cut somewhere between (3) and (6): the copy goes back over
 * the contents file and the APKGENG records, said in one line and in
 * var/apkg/log, and APKGENG is laid again with the marker still set.  The
 * marker decides, never a size: without it a leftover copy is only
 * removed, whatever the contents file looks like.  The step is a single
 * package, so the copy is exact for every package but APKGENG.
 */

#include "apkg.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <time.h>
#include <unistd.h>
#include <utime.h>
#include <sys/stat.h>

#define ENGSTEP_PKGINST "APKGENG"
#define ENGSTEP_WAIT    2       /* s after sync() for the unsynced writes */

/* host tests: APKG_TEST_DIE_AT=<point> ends apkg there, as a cut would */
static void die_at(const char *point)
{
#ifdef APKG_TESTHOOKS
    const char *p = getenv("APKG_TEST_DIE_AT");

    if (p != NULL && strcmp(p, point) == 0) {
        fflush(stdout);
        _exit(99);
    }
#else
    (void)point;
#endif
}

static char *save_dir(const struct conf *cf)
{
    char *d = dirname_of(cf->txnfile);
    char *s = cat2(d, "/engsave");

    free(d);
    return s;
}

static void rec_back(const struct conf *cf, const char *pkginst);
static char *rec_aside(const struct conf *cf);

static char *pkg_dir(const struct conf *cf)
{
    return cat3(cf->sadmpkg, "/", ENGSTEP_PKGINST);
}

/* one line in var/apkg/log, on the disk */
static void log_line(const struct conf *cf, const char *what)
{
    char *d = dirname_of(cf->txnfile);
    char *path = cat2(d, "/log");
    char stamp[32];
    time_t now = time(NULL);
    FILE *fp;

    strftime(stamp, sizeof(stamp), "%Y-%m-%d %H:%M:%S", localtime(&now));
    fp = fopen(path, "a");
    if (fp != NULL) {
        fprintf(fp, "%s %s\n", stamp, what);
        (void)sync_stream(fp, path);
        fclose(fp);
    }
    free(path);
    free(d);
}

/* copy a regular file, settled, with the source's mode, owner and times */
static int copy_settled(const char *src, const char *dst)
{
    struct stat st;
    struct utimbuf ut;
    char buf[8192];
    FILE *in;
    FILE *out;
    size_t n;
    int rc = 0;

    if (stat(src, &st) != 0 || (in = fopen(src, "r")) == NULL)
        return -1;
    if ((out = fopen(dst, "w")) == NULL) {
        fclose(in);
        return -1;
    }
    osync_big(out, (long)st.st_size);
    while ((n = fread(buf, 1, sizeof(buf), in)) > 0)
        if (fwrite(buf, 1, n, out) != n) {
            rc = -1;
            break;
        }
    if (ferror(in))
        rc = -1;
    fclose(in);
    (void)fchmod(fileno(out), st.st_mode & 07777);
    if (fchown(fileno(out), st.st_uid, st.st_gid) != 0 && geteuid() == 0)
        rc = -1;
    ut.actime = st.st_atime;
    ut.modtime = st.st_mtime;
    if (rc == 0 && (fflush(out) != 0 || utime(dst, &ut) != 0 ||
                    sync_stream(out, dst) != 0))
        rc = -1;
    if (fclose(out) != 0)
        rc = -1;
    return rc;
}

static void fsync_dir(const char *dir)
{
    int fd = open(dir, O_RDONLY);

    if (fd >= 0) {
        (void)fsync(fd);
        close(fd);
    }
}

/* copy the tree src to dst (dst must not exist): directories, regular
 * files and symbolic links, each on the disk before its parent is fsynced */
static int copy_tree(const char *src, const char *dst)
{
    DIR *d;
    struct dirent *de;
    struct stat st;
    char lnk[1024];
    char *s;
    char *t;
    int n;
    int rc = 0;

    if (lstat(src, &st) != 0 || !S_ISDIR(st.st_mode))
        return -1;
    if (mkdir(dst, st.st_mode & 07777) != 0)
        return -1;
    if (chown(dst, st.st_uid, st.st_gid) != 0 && geteuid() == 0)
        return -1;
    if ((d = opendir(src)) == NULL)
        return -1;
    while (rc == 0 && (de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, ".") == 0 || strcmp(de->d_name, "..") == 0)
            continue;
        s = cat3(src, "/", de->d_name);
        t = cat3(dst, "/", de->d_name);
        if (lstat(s, &st) != 0)
            rc = -1;
        else if (S_ISDIR(st.st_mode))
            rc = copy_tree(s, t);
        else if ((st.st_mode & S_IFMT) == S_IFLNK) {
            n = (int)readlink(s, lnk, sizeof(lnk) - 1);
            if (n < 0)
                rc = -1;
            else {
                lnk[n] = '\0';
                rc = symlink(lnk, t);
            }
        } else if (S_ISREG(st.st_mode))
            rc = copy_settled(s, t);
        /* anything else in a package's records is not copied */
        free(s);
        free(t);
    }
    closedir(d);
    fsync_dir(dst);
    return rc;
}

/* the marker: started, the copy's md5 and size, whether a pkg dir was there */
static int write_marker(const struct conf *cf, const char *sd, long started,
                        int had_pkgdir)
{
    char hex[33];
    char *copy = cat2(sd, "/contents");
    char *mk = cat2(sd, "/STEP");
    char *tmp = cat2(sd, "/STEP.new");
    FILE *fp;
    int rc = -1;

    (void)cf;
    if (md5_file(copy, hex) == 0 && (fp = fopen(tmp, "w")) != NULL) {
        fprintf(fp, "apkg-engstep 1\nstarted %ld\ncontents %s %ld\n"
                "pkgdir %s\n", started, hex, file_size(copy),
                had_pkgdir ? "yes" : "no");
        if (sync_stream(fp, tmp) == 0 && fclose(fp) == 0)
            rc = rename_synced(tmp, mk);
        else
            fclose(fp);
    }
    free(tmp);
    free(mk);
    free(copy);
    return rc;
}

static int read_marker(const char *sd, char hex[33], long *size,
                       int *had_pkgdir, long *started)
{
    char *mk = cat2(sd, "/STEP");
    char line[256];
    char *p;
    char *e;
    FILE *fp;
    int got = 0;

    fp = fopen(mk, "r");
    free(mk);
    if (fp == NULL)
        return -1;
    *started = 0;
    while (fgets(line, sizeof(line), fp) != NULL) {
        if ((p = strchr(line, '\n')) != NULL)
            *p = '\0';
        if (strncmp(line, "contents ", 9) == 0 && strlen(line) > 9 + 33 &&
            line[9 + 32] == ' ') {
            memcpy(hex, line + 9, 32);
            hex[32] = '\0';
            *size = strtol(line + 9 + 33, &e, 10);
            if (*e == '\0' && e != line + 9 + 33)
                got |= 1;
        } else if (strncmp(line, "pkgdir ", 7) == 0) {
            *had_pkgdir = strcmp(line + 7, "yes") == 0;
            got |= 2;
        } else if (strncmp(line, "started ", 8) == 0)
            *started = strtol(line + 8, &e, 10);
    }
    fclose(fp);
    return got == 3 ? 0 : -1;
}

int engstep_marker(const struct conf *cf)
{
    char *sd = save_dir(cf);
    char *mk = cat2(sd, "/STEP");
    int r = file_exists(mk);

    free(mk);
    free(sd);
    return r;
}

/* the copy and its marker go; the marker first */
static void remove_copy(const char *sd)
{
    char *mk = cat2(sd, "/STEP");
    char *par;

    if (unlink(mk) == 0)
        fsync_dir(sd);
    free(mk);
    if (file_exists(sd)) {
        (void)rm_tree(sd);
        par = dirname_of(sd);
        fsync_dir(par);
        free(par);
    }
}

/* (1)-(3): before the engine lays APKGENG.  A marker already there (a
 * recovery re-lays the step) keeps its copy: that is the state before the
 * step, the files now are not.  0 ok, -1 the copy could not be made. */
int engstep_begin(const struct conf *cf, long started)
{
    char *sd;
    char *pd;
    char *t;
    int had;
    int rc;

    if (opt_dryrun || engstep_marker(cf))
        return 0;
    sd = save_dir(cf);
    pd = pkg_dir(cf);
    remove_copy(sd);                                    /* (1) */
    rc = mkpath(sd);
    die_at("copy");
    t = cat2(sd, "/contents");                           /* (2) */
    if (rc == 0)
        rc = copy_settled(cf->contents, t);
    free(t);
    had = file_exists(pd);
    if (rc == 0 && had) {
        t = cat2(sd, "/" ENGSTEP_PKGINST);
        rc = copy_tree(pd, t);
        free(t);
    }
    fsync_dir(sd);
    die_at("premarker");
    if (rc == 0) {
        sync();                                         /* (3) */
        rc = write_marker(cf, sd, started, had);
    }
    if (rc != 0) {
        warnx2("cannot keep a copy of %s and %s in %s; the engine step is "
               "not started", cf->contents, pd, sd);
        remove_copy(sd);
    }
    free(pd);
    free(sd);
    die_at("preengine");
    return rc;
}

/* (5)-(7): the engine laid APKGENG */
void engstep_end(const struct conf *cf)
{
    FILE *fp;
    char *sd;

    if (opt_dryrun || !engstep_marker(cf))
        return;
    die_at("postengine");
    sync();                                             /* (5) */
    die_at("settle");
    fp = fopen(cf->contents, "r+");
    if (fp != NULL) {
        (void)sync_stream(fp, cf->contents);
        fclose(fp);
    }
    sleep(ENGSTEP_WAIT);
    die_at("postsettle");
    sd = save_dir(cf);
    {
        char *mk = cat2(sd, "/STEP");                   /* (6) */

        if (unlink(mk) == 0)
            fsync_dir(sd);
        free(mk);
    }
    die_at("postmarker");
    remove_copy(sd);                                    /* (7) */
    free(sd);
}

/* put the copy back: the contents file, then the APKGENG records */
static int restore(const struct conf *cf, const char *sd, int had_pkgdir)
{
    char *copy = cat2(sd, "/contents");
    char *tmp = cat2(cf->contents, ".apkgrst");
    char *pd = pkg_dir(cf);
    char *pold = cat2(pd, ".apkgold");
    char *pnew = cat2(pd, ".apkgnew");
    char *saved = cat2(sd, "/" ENGSTEP_PKGINST);
    char *par;
    int rc;

    (void)unlink(tmp);
    rc = copy_settled(copy, tmp);
    if (rc == 0)
        rc = rename_synced(tmp, cf->contents);
    die_at("restore");
    /* leftovers of a restore that was cut */
    if (file_exists(pnew))
        (void)rm_tree(pnew);
    if (rc == 0 && file_exists(pd)) {
        if (file_exists(pold))
            (void)rm_tree(pold);
        if (rename(pd, pold) != 0)
            rc = -1;
    }
    if (rc == 0 && had_pkgdir) {
        rc = copy_tree(saved, pnew);
        if (rc == 0)
            rc = rename_synced(pnew, pd);
    }
    if (rc == 0 && file_exists(pold))
        (void)rm_tree(pold);
    /* the engine's own aside of the old record (.save.<pkginst>, made
     * when it overwrites another version, gone only when it ends): the
     * copy is that record, and left there it marks the one put back as
     * cut short */
    if (rc == 0) {
        char *esav = cat3(cf->sadmpkg, "/.save.", ENGSTEP_PKGINST);

        if (file_exists(esav))
            (void)rm_tree(esav);
        free(esav);
    }
    par = dirname_of(pd);
    fsync_dir(par);
    free(par);
    free(saved);
    free(pnew);
    free(pold);
    free(pd);
    free(tmp);
    free(copy);
    return rc;
}

/* Before recover and upgrade.  The marker: put the copy back and say so
 * (1 = restored: APKGENG is laid again by the caller's transaction or
 * upgrade); no marker: a leftover copy is removed, nothing else (0).
 * -1: a marker whose copy does not match it; nothing is changed. */
static int restored_once = 0;

int engstep_recover(const struct conf *cf)
{
    char hex[33];
    char now[33];
    char msg[512];
    char when[32];
    char *sd = save_dir(cf);
    char *copy;
    long size;
    long started;
    int had = 0;
    int rc;

    if (restored_once) {
        free(sd);
        return 1;
    }
    if (!engstep_marker(cf)) {
        if (!opt_dryrun) {
            if (file_exists(sd))
                remove_copy(sd);
            rec_back(cf, ENGSTEP_PKGINST);
        }
        free(sd);
        return 0;
    }
    copy = cat2(sd, "/contents");
    if (read_marker(sd, hex, &size, &had, &started) != 0 ||
        file_size(copy) != size || md5_file(copy, now) != 0 ||
        strcmp(now, hex) != 0) {
        warnx2("the copy in %s does not match its marker: nothing is "
               "restored ('apkg -f recover' discards it)", sd);
        free(copy);
        free(sd);
        return -1;
    }
    free(copy);
    if (opt_dryrun) {
        printf("would restore the contents file and the %s records from "
               "before the cut engine step\n", ENGSTEP_PKGINST);
        free(sd);
        return 1;
    }
    rc = restore(cf, sd, had);
    if (rc == 0) {
        char *ra = rec_aside(cf);

        if (file_exists(ra)) {
            (void)rm_tree(ra);
            fsync_dir_of(ra);
        }
        free(ra);
    }
    {
        time_t t = (time_t)started;

        strftime(when, sizeof(when), "%Y-%m-%d %H:%M:%S", localtime(&t));
    }
    if (rc == 0)
        sprintf(msg, "apkg: the engine step was cut; restored the contents "
                "file and the %s records from before it (copy of %s)",
                ENGSTEP_PKGINST, when);
    else
        sprintf(msg, "apkg: the engine step was cut; restoring the copy of "
                "%s in %s FAILED", when, sd);
    printf("%s\n", msg);
    log_line(cf, msg + 6);
    if (rc == 0)
        restored_once = 1;
    free(sd);
    return rc == 0 ? 1 : -1;
}

/* `apkg -f recover`: the journal goes, and with it the copy */
void engstep_discard(const struct conf *cf)
{
    char *sd = save_dir(cf);

    if (file_exists(sd) && !opt_dryrun) {
        printf("discarding the copy of the package database in %s (-f)\n",
               sd);
        remove_copy(sd);
    }
    free(sd);
}

/* The stock pkgadd refused to lay a package over a whole instance of
 * another version, because it did not read as far as instance=overwrite
 * (conf.c; since 0.3.30 it does).  A fresh instance needs no such answer:
 * before the stock pkgadd lays the engine, a whole record goes aside to <var/apkg>/engrec, outside the
 * records it scans, and it lays a fresh one; engstep_unaside() removes
 * it when the package is laid and puts it back when not.  One a cut left
 * goes back first when no whole record took its place; a recovery that
 * puts the copy back removes it (the copy holds the record). */
static char *rec_aside(const struct conf *cf)
{
    char *d = dirname_of(cf->txnfile);
    char *s = cat2(d, "/engrec");

    free(d);
    return s;
}

static int rec_whole(const struct conf *cf, const char *pkginst)
{
    char *pd = cat3(cf->sadmpkg, "/", pkginst);
    char *pi = cat2(pd, "/pkginfo");
    int r = file_exists(pi) && pkg_partial(cf, pkginst) == 0;

    free(pi);
    free(pd);
    return r;
}

static void rec_back(const struct conf *cf, const char *pkginst)
{
    char *pd = cat3(cf->sadmpkg, "/", pkginst);
    char *ra = rec_aside(cf);

    if (file_exists(ra)) {
        if (rec_whole(cf, pkginst))
            (void)rm_tree(ra);
        else {
            if (file_exists(pd))
                (void)rm_tree(pd);
            if (rename_synced(ra, pd) != 0)
                warnx2("cannot put the record %s back from %s", pd, ra);
        }
        fsync_dir_of(ra);
    }
    free(ra);
    free(pd);
}

void engstep_aside(const struct conf *cf, const char *pkginst)
{
    char *pd;
    char *ra;

    if (opt_dryrun || strcmp(pkginst, ENGSTEP_PKGINST) != 0)
        return;
    rec_back(cf, pkginst);
    if (!rec_whole(cf, pkginst))
        return;
    pd = cat3(cf->sadmpkg, "/", pkginst);
    ra = rec_aside(cf);
    if (rename_synced(pd, ra) != 0)
        warnx2("cannot set the record %s aside in %s", pd, ra);
    else
        fsync_dir_of(pd);
    free(ra);
    free(pd);
    die_at("aside");
}

void engstep_unaside(const struct conf *cf, const char *pkginst, int laid)
{
    char *ra;

    if (opt_dryrun)
        return;
    if (!laid) {
        rec_back(cf, pkginst);
        return;
    }
    die_at("stocklaid");
    ra = rec_aside(cf);
    if (file_exists(ra)) {
        (void)rm_tree(ra);
        fsync_dir_of(ra);
    }
    free(ra);
}

/* the engine step: APKGENG, laid by an engine other than the stock one */
int engstep_applies(const struct conf *cf, const char *pkgadd,
                    const char *pkginst)
{
    return strcmp(pkginst, ENGSTEP_PKGINST) == 0 &&
           !conf_stock_engine(cf, pkgadd);
}
