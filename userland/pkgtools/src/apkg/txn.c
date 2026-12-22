/*
 * txn.c - apkg's transaction journal, /var/apkg/txn.
 *
 * Copyright (c) 2026 Jussi Alanärä.
 * MIT license - see LICENSE in this directory.
 *
 * A transaction is journaled from the moment every package in it is
 * staged and verified (nothing is journaled that has not passed its
 * hash) until apkg has finished it.  The journal says, per package,
 * whether its pkgadd (and, for kernel space, its install record) or its
 * pkgrm is done, and where the staged datastream is; and for the whole
 * transaction whether the kbootset trigger is still owed.  `apkg recover`
 * reads it and finishes the work (install.c).  apkg's journal is its own:
 * kbootset keeps a separate one (C2-4, --journal), and the boot path's
 * atomicity comes from kbootset's generation commit, not from this file.
 *
 * Format: text, one record per line, fields separated by one space, the
 * file replaced whole (write <txn>.new, then rename) at every change:
 *
 *   apkg-txn 3
 *   verb <install|upgrade|remove>
 *   state <installing|installed|built>
 *   started <seconds since 1970>
 *   kspace <0|1>
 *   pkg <done> <ow> <kspace> <size> <name> <version> <pkginst> <hash>
 *       <staged> <role> <line> <kabi> <pin> <loader> <sha256> <source>
 *       <reckey> [<deps>]
 *
 * (version 2: <loader>, the loader= of a loader entry, C2-2 v3;
 *  version 3: <reckey>, the record's file name, C2-2 v4;
 *  version 4: <deps>, a kernel-space entry's !deps=, C2-2 §1.5, and from
 *  0.3.34 a userland entry's catalog deps (for its deps record, install.c)
 *  -- written only when a package has some, so a journal of packages
 *  without dependencies stays version 3, which this apkg reads too, its
 *  <deps> "-")
 *
 * Absent values are "-".  <hash> is the catalog's md5 (userland) or
 * sha256 (kernel space) of <staged>, or "-" when <staged> is not the
 * verified datastream itself (a .Z decompressed into the cache); <size>
 * is <staged>'s size when it was journaled.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/types.h>
#include <sys/stat.h>
#ifdef F_FREESP
#include <sys/statvfs.h>
#endif

#include "apkg.h"

#define TXN_MAGIC "apkg-txn 3"
#define TXN_MAGIC4 "apkg-txn 4"
#define TXN_FIELDS 17

static const char *dash(const char *s)
{
    return (s == NULL || s[0] == '\0') ? "-" : s;
}

static int has_space(const char *s)
{
    if (s == NULL)
        return 0;
    while (*s != '\0') {
        if (*s == ' ' || *s == '\t' || *s == '\n')
            return 1;
        s++;
    }
    return 0;
}

void txn_init(struct txn *t, const char *verb)
{
    memset((char *)t, 0, sizeof(*t));
    strncpy(t->verb, verb, sizeof(t->verb) - 1);
    strcpy(t->state, "installing");
    t->started = (long)time((time_t *)0);
}

void txn_add(struct txn *t, const struct pkgent *e, const char *pkginst,
             const char *staged, int ow, const char *source)
{
    struct txnpkg *p;
    unsigned l;
    int z;

    t->p = (struct txnpkg *)xrealloc((char *)t->p,
        (unsigned)((t->n + 1) * sizeof(struct txnpkg)));
    p = &t->p[t->n++];
    memset((char *)p, 0, sizeof(*p));
    p->ow = ow;
    p->kspace = e->kspace;
    if (e->kspace)
        t->kspace = 1;
    p->name = xstrdup(e->name);
    p->version = xstrdup(e->version);
    p->pkginst = xstrdup(dash(pkginst));
    p->staged = xstrdup(dash(staged));
    l = (unsigned)strlen(e->filename);
    z = l >= 2 && strcmp(e->filename + l - 2, ".Z") == 0;
    if (strcmp(p->staged, "-") == 0 || z)
        p->hash = xstrdup("-");
    else
        p->hash = xstrdup(dash(e->kspace ? e->sha256 : e->md5));
    p->size = strcmp(p->staged, "-") == 0 ? -1 : file_size(p->staged);
    p->role = xstrdup(dash(e->kspace ? e->role : NULL));
    p->kline = xstrdup(dash(e->kspace ? e->kline : NULL));
    p->kabi = xstrdup(dash(e->kspace ? e->kabi : NULL));
    p->pin = xstrdup(dash(e->kspace ? e->pin : NULL));
    p->loaderv = xstrdup(dash(e->kspace ? e->loaderv : NULL));
    p->sha256 = xstrdup(dash(e->kspace ? e->sha256 : NULL));
    p->source = xstrdup(dash(source));
    /* the record file: the entry's pkginst= else its name (C2-2 v4 §2),
     * which is what struct pkgent's pkginst holds for kernel space */
    p->reckey = xstrdup(dash(e->kspace ? e->pkginst : NULL));
    /* the entry's dependencies: a kernel-space record's deps line, and
     * for userland the deps record install_one writes (install.c) */
    p->deps = deps_field(e);
}

void txn_free(struct txn *t)
{
    int i;
    struct txnpkg *p;

    for (i = 0; i < t->n; i++) {
        p = &t->p[i];
        free(p->name);
        free(p->version);
        free(p->pkginst);
        free(p->hash);
        free(p->staged);
        free(p->role);
        free(p->kline);
        free(p->kabi);
        free(p->pin);
        free(p->loaderv);
        free(p->sha256);
        free(p->source);
        free(p->reckey);
        free(p->deps);
    }
    if (t->p != NULL)
        free((char *)t->p);
    t->p = NULL;
    t->n = 0;
}

int txn_exists(const struct conf *cf)
{
    return file_exists(cf->txnfile);
}

/* A transaction left behind blocks the next one: two transactions must
 * never interleave on one target.  Under -n this only warns. */
int txn_refuse_if_pending(const struct conf *cf)
{
    if (!txn_exists(cf))
        return 0;
    if (opt_dryrun) {
        warnx2("an unfinished transaction is journaled in %s "
               "(apkg recover finishes it)", cf->txnfile);
        return 0;
    }
    warnx2("an unfinished transaction is journaled in %s", cf->txnfile);
    warnx2("run 'apkg recover' or 'apkg upgrade' to finish it (or 'apkg -f recover' to "
           "discard the journal)");
    return -1;
}

int txn_save(const struct conf *cf, const struct txn *t)
{
    char *dir;
    char *tmp;
    FILE *fp;
    const struct txnpkg *p;
    int i;
    int v4;

    if (opt_dryrun)
        return 0;
    for (i = 0; i < t->n; i++) {
        p = &t->p[i];
        if (has_space(p->staged) || has_space(p->source) ||
            has_space(p->pkginst) || has_space(p->reckey)) {
            warnx2("cannot journal %s: a path holds a blank (%s)",
                   p->name, p->staged);
            return -1;
        }
    }
    dir = dirname_of(cf->txnfile);
    if (mkpath(dir) != 0) {
        warnx2("cannot create %s", dir);
        free(dir);
        return -1;
    }
    free(dir);
    tmp = cat2(cf->txnfile, ".new");
    fp = fopen(tmp, "w");
    if (fp == NULL) {
        warnx2("cannot write the journal %s", tmp);
        free(tmp);
        return -1;
    }
    v4 = 0;
    for (i = 0; i < t->n; i++)
        if (strcmp(t->p[i].deps, "-") != 0)
            v4 = 1;
    fprintf(fp, "%s\n", v4 ? TXN_MAGIC4 : TXN_MAGIC);
    fprintf(fp, "verb %s\n", t->verb);
    fprintf(fp, "state %s\n", t->state);
    fprintf(fp, "started %ld\n", t->started);
    fprintf(fp, "kspace %d\n", t->kspace);
    for (i = 0; i < t->n; i++) {
        p = &t->p[i];
        fprintf(fp, "pkg %d %d %d %ld %s %s %s %s %s %s %s %s %s %s %s %s "
                "%s", p->done, p->ow, p->kspace, p->size, p->name,
                p->version, p->pkginst, p->hash, p->staged, p->role,
                p->kline, p->kabi, p->pin, p->loaderv, p->sha256,
                p->source, p->reckey);
        if (v4)
            fprintf(fp, " %s", p->deps);
        fprintf(fp, "\n");
    }
    i = sync_stream(fp, tmp);
    if (fclose(fp) != 0 || i != 0 || rename_synced(tmp, cf->txnfile) != 0) {
        warnx2("cannot write the journal %s", cf->txnfile);
        unlink(tmp);
        free(tmp);
        return -1;
    }
    free(tmp);
    return 0;
}

/* The Amix ufs writes a create, a rename and the inode with its size at
 * once and file data up to v_autoup (60) s later, so a power cut after a
 * rename can leave the new name over blocks that were never written.  Every
 * file apkg commits by a rename (the journal, the cache, the catalog, the
 * conffile and kernel-space records) goes through sync_stream() first:
 * stdio's buffer, then fsync(2).  fsync is not the whole of it: a file past
 * its 12 direct blocks (98304 bytes at 8 KB) keeps its block addresses in
 * the indirect block, a delayed write fsync never pushes, and a cut reads
 * the file as its first 98304 bytes and zeros.  So such a file's last block
 * is freed (F_FREESP: the indirect block is written at once, every earlier
 * entry with it) and written again with O_SYNC (allocated afresh, the
 * indirect block written again).  That covers files up to 12 + NINDIR
 * blocks (16 MB + 96 KB); a larger one is written O_SYNC from the start
 * when its size is known (osync_big) or copied through O_SYNC here.  A
 * file system without fsync (EINVAL) is not an error.  0 / -1. */

#define SETTLE_NDADDR 12        /* direct blocks in a ufs inode */

/* the largest file the single indirect block covers, 0 when this does
 * not apply (only ufs where F_FREESP exists; on a host without it any
 * file system, where the steps are harmless and get tested) */
static long settle_limit(int fd, long *bsize)
{
    struct stat st;
#ifdef F_FREESP
    struct statvfs vf;

    if (fstatvfs(fd, &vf) != 0 || strcmp(vf.f_basetype, "ufs") != 0)
        return 0;
#endif
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_blksize < 512)
        return 0;
    *bsize = (long)st.st_blksize;
    return (SETTLE_NDADDR + (long)st.st_blksize / 4) * (long)st.st_blksize;
}

static int settle_free(int fd, long off)
{
#ifdef F_FREESP
    struct flock fl;

    memset(&fl, 0, sizeof(fl));
    fl.l_whence = 0;
    fl.l_start = (off_t)off;
    fl.l_len = 0;
    return fcntl(fd, F_FREESP, &fl);
#else
    return ftruncate(fd, (off_t)off);
#endif
}

static int fsync_ok(int fd)
{
    if (fsync(fd) != 0 && errno != EINVAL)
        return -1;
    return 0;
}

/* before the first write of a stream that will be `size' bytes: O_SYNC
 * (with block-sized stdio writes) when sync_stream could not cover it */
void osync_big(FILE *fp, long size)
{
    long bsize = 0;
    long lim;
    int fl;

    lim = settle_limit(fileno(fp), &bsize);
    if (lim == 0 || size <= lim)
        return;
    if ((fl = fcntl(fileno(fp), F_GETFL, 0)) >= 0 &&
        fcntl(fileno(fp), F_SETFL, fl | O_SYNC) == 0)
        (void)setvbuf(fp, NULL, _IOFBF, (size_t)bsize);
}

/* a file past the single indirect block, written without O_SYNC: copied
 * through O_SYNC to `path'~ and renamed over `path' (a temporary the caller
 * commits by its own rename later) */
static int settle_copy(const char *path, long bsize)
{
    char *tmp;
    char *buf;
    int in;
    int out;
    int n;
    int rc = 0;

    tmp = cat2(path, "~");
    buf = xmalloc((unsigned)bsize);
    in = open(path, O_RDONLY);
    out = in < 0 ? -1 : open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_SYNC, 0644);
    if (out < 0)
        rc = -1;
    while (rc == 0 && (n = (int)read(in, buf, (unsigned)bsize)) > 0)
        if (write(out, buf, (unsigned)n) != n)
            rc = -1;
    if (rc == 0 && n < 0)
        rc = -1;
    if (in >= 0)
        close(in);
    if (out >= 0 && (fsync_ok(out) != 0 || close(out) != 0))
        rc = -1;
    if (rc == 0 && rename(tmp, path) != 0)
        rc = -1;
    if (rc != 0)
        (void)unlink(tmp);
    free(buf);
    free(tmp);
    return rc;
}

/* fsync the directory `path' is in: on the Amix ufs a directory that grew
 * (a new entry needing a new block) has its new size and block address in
 * its inode, which waits for the delayed update (~60 s); a cut then loses
 * the entries in the new block.  fsync of a read-only descriptor writes it.
 * A directory past its direct blocks is not covered on 1.1 (its indirect
 * block, as for files): apkg's directories stay far below that. */
void fsync_dir_of(const char *path)
{
    char *dir;
    int fd;

    dir = dirname_of(path);
    fd = open(dir, O_RDONLY);
    if (fd >= 0) {
        (void)fsync(fd);
        close(fd);
    }
    free(dir);
}

static int settle_stream(FILE *fp, const char *path);

/* rename, then the target's directory on the disk (fsync_dir_of) */
int rename_synced(const char *from, const char *to)
{
    if (rename(from, to) != 0)
        return -1;
    fsync_dir_of(to);
    return 0;
}

static int settle_stream(FILE *fp, const char *path)
{
    struct stat st;
    char *buf;
    long bsize = 0;
    long lim;
    long off;
    long len;
    int fd = fileno(fp);
    int rfd;
    int fl;
    int n;

    if (fflush(fp) != 0 || fsync_ok(fd) != 0)
        return -1;
    if ((fl = fcntl(fd, F_GETFL, 0)) < 0 || (fl & O_SYNC) != 0)
        return 0;
    lim = settle_limit(fd, &bsize);
    if (lim == 0 || fstat(fd, &st) != 0 ||
        (long)st.st_size <= SETTLE_NDADDR * bsize)
        return 0;
    if ((long)st.st_size > lim)
        return settle_copy(path, bsize);

    /* the last block: from its start to the end of the file */
    off = (((long)st.st_size - 1) / bsize) * bsize;
    len = (long)st.st_size - off;
    buf = xmalloc((unsigned)len);
    rfd = open(path, O_RDONLY);
    n = rfd < 0 ? -1 : (lseek(rfd, (off_t)off, SEEK_SET) == (off_t)off ?
                        (int)read(rfd, buf, (unsigned)len) : -1);
    if (rfd >= 0)
        close(rfd);
    if (n != len || settle_free(fd, off) != 0 ||
        fcntl(fd, F_SETFL, fl | O_SYNC) < 0 ||
        lseek(fd, (off_t)off, SEEK_SET) != (off_t)off ||
        write(fd, buf, (unsigned)len) != len) {
        free(buf);
        return -1;
    }
    free(buf);
    (void)fcntl(fd, F_SETFL, fl);
    /* the stream's own position is past the end it wrote: put it back */
    (void)fseek(fp, 0L, SEEK_END);
    return fsync_ok(fd);
}

int sync_stream(FILE *fp, const char *path)
{
    if (settle_stream(fp, path) != 0)
        return -1;
    fsync_dir_of(path);     /* its entry, made by this file's create */
    return 0;
}

void txn_clear(const struct conf *cf)
{
    if (opt_dryrun)
        return;
    if (unlink(cf->txnfile) != 0 && file_exists(cf->txnfile))
        warnx2("cannot remove the journal %s", cf->txnfile);
}

/* split a writable line on single blanks; returns the field count */
static int split_blank(char *s, char **f, int max)
{
    int n;

    n = 0;
    while (*s != '\0' && n < max) {
        while (*s == ' ')
            s++;
        if (*s == '\0')
            break;
        f[n++] = s;
        while (*s != '\0' && *s != ' ')
            s++;
        if (*s != '\0')
            *s++ = '\0';
    }
    return n;
}

int txn_load(const struct conf *cf, struct txn *t)
{
    FILE *fp;
    char line[4096];
    char *f[TXN_FIELDS + 3];
    struct txnpkg *p;
    unsigned len;
    int nf;
    int lineno;
    int v4;

    memset((char *)t, 0, sizeof(*t));
    fp = fopen(cf->txnfile, "r");
    if (fp == NULL)
        return -1;
    lineno = 0;
    v4 = 0;
    while (fgets(line, (int)sizeof(line), fp) != NULL) {
        lineno++;
        len = (unsigned)strlen(line);
        while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r'))
            line[--len] = '\0';
        if (lineno == 1) {
            v4 = strcmp(line, TXN_MAGIC4) == 0;
            if (!v4 && strcmp(line, TXN_MAGIC) != 0)
                goto bad;
            continue;
        }
        nf = split_blank(line, f, TXN_FIELDS + 3);
        if (nf == 0)
            continue;
        if (strcmp(f[0], "verb") == 0 && nf == 2) {
            strncpy(t->verb, f[1], sizeof(t->verb) - 1);
        } else if (strcmp(f[0], "state") == 0 && nf == 2) {
            strncpy(t->state, f[1], sizeof(t->state) - 1);
        } else if (strcmp(f[0], "started") == 0 && nf == 2) {
            t->started = atol(f[1]);
        } else if (strcmp(f[0], "kspace") == 0 && nf == 2) {
            t->kspace = atoi(f[1]);
        } else if (strcmp(f[0], "pkg") == 0 &&
                   nf == TXN_FIELDS + 1 + v4) {
            t->p = (struct txnpkg *)xrealloc((char *)t->p,
                (unsigned)((t->n + 1) * sizeof(struct txnpkg)));
            p = &t->p[t->n++];
            p->done = atoi(f[1]);
            p->ow = atoi(f[2]);
            p->kspace = atoi(f[3]);
            p->size = atol(f[4]);
            p->name = xstrdup(f[5]);
            p->version = xstrdup(f[6]);
            p->pkginst = xstrdup(f[7]);
            p->hash = xstrdup(f[8]);
            p->staged = xstrdup(f[9]);
            p->role = xstrdup(f[10]);
            p->kline = xstrdup(f[11]);
            p->kabi = xstrdup(f[12]);
            p->pin = xstrdup(f[13]);
            p->loaderv = xstrdup(f[14]);
            p->sha256 = xstrdup(f[15]);
            p->source = xstrdup(f[16]);
            p->reckey = xstrdup(f[17]);
            p->deps = xstrdup(v4 ? f[18] : "-");
        } else {
            goto bad;
        }
    }
    fclose(fp);
    if (t->verb[0] == '\0' || t->state[0] == '\0')
        goto bad2;
    return 0;
bad:
    fclose(fp);
bad2:
    warnx2("%s is not a journal this apkg can read", cf->txnfile);
    txn_free(t);
    return -2;
}
