/*
 * install.c - installed-state reading, dependency resolution, and the
 * install / upgrade / remove verbs.
 *
 * Copyright (c) 2026 Jussi Alanärä.
 * MIT license - see LICENSE in this directory.
 *
 * Installed state (docs/stock-pkg-system.md section 2): a package
 * instance <pkginst> is installed iff <target>/var/sadm/pkg/<pkginst>/
 * pkginfo exists (cf->sadmpkg already carries the APKG_ROOT + -R target
 * prefix); its VERSION= line (absent on stock Amix packages until the
 * migration script has run) gives the installed version, displayed as
 * "(none)" when missing.  Its APKG_ESSENTIAL=yes marks a package remove
 * and purge refuse (pkg_essential, cmd_remove; docs/design.md 2c).
 *
 * Fetching + staging is delegated to the SOURCE layer (source.c): HTTP,
 * a mounted FILE tree (/cdrom), or a RAW slice.  cmd_install stages and
 * verifies EVERY package (md5 + size; SHA-256 + size for kernel space)
 * before the first pkgadd, so a bad source cannot leave a half-installed
 * chain.  The same phase checks the filesystem a package marked
 * APKG_FSTYPE needs (fsreq.c).  Kernel space, the journal and `apkg
 * recover`: see the section "kernel space and the journal" below.
 *
 * NOTHING IS EVER REMOVED BEFORE ITS REPLACEMENT IS IN PLACE.  The
 * upgrade verb is a single pkgadd over the installed instance
 * (instance=overwrite), not pkgrm-then-pkgadd; see cmd_upgrade for the
 * metal failure that retired the old sequence.  The admin(4) file every
 * engine call needs is materialised by conf_adminfile() at the call
 * site rather than assumed to exist -- the APKG package owns it, so a
 * pkgrm can delete it out from under a later pkgadd.
 *
 * The one exception is kernel space's "one kernel package per line"
 * (kernel/dlm C2-2 v5 §2.1): every kernel package of a line ships
 * /stand/<line>/unix, so a new kernel package under another pkginst can
 * only be added after the other one is removed (a pkgadd over another
 * package's file is a conflict).  That removal comes after every package
 * is staged and verified, inside the same journal, and the box still
 * boots meanwhile: the boot store's generations hold their own copies of
 * the kernel.
 *
 * pkgadd/pkgrm are driven with fork/execv rather than system(): no shell
 * quoting surface for paths, exact argv logging, and the child's exit
 * status comes back unmangled.  When cf->target is set the argv grows an
 * explicit "-R <target>" (byte-identical to the plain form otherwise).
 *
 * The child's stdin is redirected to /dev/null (the fail-fast fix): a batch /
 * installer run feeds the engine no stdin, yet the stock 1991 pkgadd will
 * PROMPT (conflict / "Do you want to continue") even under -n on some
 * error paths.  With an inherited, never-fed stdin such a prompt blocks
 * forever, wedging the waitpid() below so apkg never returns and the
 * failure is never propagated - observed on metal (2026-07-23): a
 * pkgadd "unable to open mount table" error left the console hung at "No
 * changes were made to the system." and the driver's fail-closed `die`
 * (which keys on apkg's rc) never fired.  /dev/null gives any such prompt
 * an immediate EOF, so pkgadd ABORTS non-zero and run_cmd reports it like
 * any other failure.  stdout/stderr are left attached so pkgadd's
 * diagnostics still reach the console/log.  This covers the shared install
 * loop (all of HTTP/FILE/RAW), upgrade, and remove alike.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <fcntl.h>
#include <dirent.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#include "apkg.h"

#include <time.h>
#include "source.h"

/* ---------------- installed state ---------------- */

int opt_force_essential = 0;   /* --force-remove-essential (main.c) */
int opt_force_depends = 0;     /* --force-depends (main.c) */

/* what installed userland packages depend on (below remove_plan) */
static void udeps_write(const struct conf *cf, const char *pkginst,
                        const char *name, const char *version,
                        const char *deps);
static void udeps_drop(const struct conf *cf, const char *pkginst);
char **apkg_argv = NULL;       /* main()'s argv, for the re-exec */

/* the value of parameter key (e.g. "VERSION") in the installed pkginfo,
 * CR/LF and one level of quotes stripped, "" when the line is absent:
 * 0 = not installed (no pkginfo), 1 = installed */
static int param_in(const char *sadmpkg, const char *pkginst,
                    const char *key, char *val, unsigned vallen)
{
    char *path;
    FILE *fp;
    char line[512];
    char *v;
    unsigned klen;
    unsigned len;

    val[0] = '\0';
    path = cat3(sadmpkg, "/", pkginst);
    {
        char *p2;

        p2 = cat2(path, "/pkginfo");
        free(path);
        path = p2;
    }
    fp = fopen(path, "r");
    free(path);
    if (fp == NULL)
        return 0;
    klen = (unsigned)strlen(key);
    while (fgets(line, (int)sizeof(line), fp) != NULL) {
        if (strncmp(line, key, klen) != 0 || line[klen] != '=')
            continue;
        v = line + klen + 1;
        len = (unsigned)strlen(v);
        while (len > 0 && (v[len - 1] == '\n' || v[len - 1] == '\r'))
            v[--len] = '\0';
        /* strip one level of surrounding quotes */
        if (len >= 2 && (v[0] == '"' || v[0] == '\'') &&
            v[len - 1] == v[0]) {
            v[len - 1] = '\0';
            v++;
            len -= 2;
        }
        if (len >= vallen)
            len = vallen - 1;
        memcpy(val, v, len);
        val[len] = '\0';
        break;
    }
    fclose(fp);
    return 1;
}

static int installed_param(const struct conf *cf, const char *pkginst,
                           const char *key, char *val, unsigned vallen)
{
    return param_in(cf->sadmpkg, pkginst, key, val, vallen);
}

int installed_version(const struct conf *cf, const char *pkginst,
                      char *ver, unsigned verlen)
{
    return installed_param(cf, pkginst, "VERSION", ver, verlen);
}

/* The engine's record of an install cut short (pkginstall/main.c):
 *  - <pkgloc>/!I-Lock!, made before the package's files are touched and
 *    removed only when the install ends without a warning or a failure;
 *    a cut or a failed script leaves it, with pkginfo already saying the
 *    new VERSION and the contents database holding the new entries;
 *  - <PKGLOC>/.save.<pkginst>: an update to another version first moves
 *    the installed record there (mv_pkgdirs) and writes a new one only
 *    later; a cut in between leaves the record moved aside and none in
 *    its place (quit() moves it back on an orderly failure).
 * pkgremove's !R-Lock! marks a removal cut short (2). */
int pkg_partial(const struct conf *cf, const char *pkginst)
{
    char *dir;
    char *p;
    int r;

    if (pkginst == NULL || pkginst[0] == '\0' || strcmp(pkginst, "-") == 0)
        return 0;
    dir = cat3(cf->sadmpkg, "/", pkginst);
    p = cat2(dir, "/!I-Lock!");
    r = file_exists(p);
    free(p);
    if (!r) {
        p = cat3(cf->sadmpkg, "/.save.", pkginst);
        r = file_exists(p);
        free(p);
    }
    if (!r) {
        p = cat2(dir, "/!R-Lock!");
        r = file_exists(p) ? 2 : 0;
        free(p);
    }
    free(dir);
    return r;
}

/* after a good pkgadd of pkginst: the record an update cut short had
 * moved aside (<PKGLOC>/.save.<pkginst>) is the old version's, and the
 * engine removes it only on its own way out; it goes */
static void drop_saved_record(const struct conf *cf, const char *pkginst)
{
    char *sav;

    if (opt_dryrun)
        return;
    sav = cat3(cf->sadmpkg, "/.save.", pkginst);
    if (file_exists(sav)) {
        if (rm_tree(sav) == 0)
            note("removed %s, the record an interrupted update had moved "
                 "aside", sav);
        else
            warnx2("cannot remove %s", sav);
    }
    free(sav);
}

int pkg_essential(const struct conf *cf, const char *pkginst,
                  char *val, unsigned vallen)
{
    unsigned len;
    unsigned i;

    if (!installed_param(cf, pkginst, APKG_ESSENTIAL_PARAM, val, vallen))
        return 0;
    /* blanks around the value, as gen-catalog tolerates them */
    len = (unsigned)strlen(val);
    while (len > 0 && (val[len - 1] == ' ' || val[len - 1] == '\t'))
        val[--len] = '\0';
    for (i = 0; val[i] == ' ' || val[i] == '\t'; i++)
        ;
    memmove(val, val + i, len - i + 1);
    return val[0] != '\0' && strcmp(val, "no") != 0;
}

/* version string for display: "(none)" for VERSION-less packages */
static const char *disp_ver(const char *v)
{
    return v[0] == '\0' ? "(none)" : v;
}

/* ---------------- running pkgadd / pkgrm ---------------- */

static void print_argv(const char *pfx, char **argv)
{
    int i;

    fflush(stdout);         /* a plan line before it stays before it in a file */
    fprintf(stderr, "apkg: %s", pfx);
    for (i = 0; argv[i] != NULL; i++)
        fprintf(stderr, " %s", argv[i]);
    fprintf(stderr, "\n");
}

/* fork/execv; returns child exit status (0..255), or -1 on
 * fork/exec/wait failure.  The child's stdin is redirected to /dev/null
 * so a pkgadd that would prompt gets EOF and aborts rather than blocking
 * this waitpid() forever (see the file header / the fail-fast fix). */
/* the signal that ended the last run_cmd child, 0 when it exited; its
 * caller says so (a crashing engine may be followed by the fallback) */
static int g_cmdsig;

static void say_signal(const char *cmd)
{
    if (g_cmdsig != 0)
        warnx2("%s terminated abnormally (signal %d)", cmd, g_cmdsig);
}

static int run_cmd(char **argv)
{
    int pid;
    int st;

    fflush(stdout);         /* what apkg said goes before what pkgadd says */
    fflush(stderr);
    pid = fork();
    if (pid < 0) {
        warnx2("fork failed");
        return -1;
    }
    if (pid == 0) {
        int nullfd;

        /* EOF-on-read stdin: a never-fed prompt must abort, not hang */
        nullfd = open("/dev/null", O_RDONLY);
        if (nullfd >= 0) {
            (void)dup2(nullfd, 0);
            if (nullfd > 0)
                (void)close(nullfd);
        } else {
            (void)close(0);   /* fallback: read() then fails, still aborts */
        }
        execv(argv[0], argv);
        fprintf(stderr, "apkg: cannot exec %s\n", argv[0]);
        _exit(127);
    }
    if (waitpid(pid, &st, 0) < 0) {
        warnx2("waitpid failed");
        return -1;
    }
    g_cmdsig = WIFSIGNALED(st) ? WTERMSIG(st) : 0;
    if (!WIFEXITED(st)) {
        if (g_cmdsig == 0)
            warnx2("%s terminated abnormally", argv[0]);
        return -1;
    }
    return WEXITSTATUS(st);
}

/* {pkgadd, ["-R" target,] "-n", "-a", admin, "-d", file, pkginst, NULL}
 *
 * The admin file is obtained from conf_adminfile(), which CREATES it if
 * it is not there -- never read cf->admin straight into the argv.  See
 * conf.c: the APKG package owns /var/apkg/admin, so a pkgrm can (and on
 * metal did) delete the very file the next pkgadd needs.
 *
 * overwrite != 0 asks for the instance=overwrite flavour, i.e. "replace
 * the installed instance of this package".  That is the upgrade verb's
 * whole mechanism, and it is also what makes -f meaningful when the
 * installed version differs from the catalog's. */
static int run_pkgadd(const struct conf *cf, const char *pkgadd,
                      const char *file, const char *pkginst, int overwrite)
{
    char *argv[12];
    char *admin;
    int a;
    int rc;

    admin = conf_adminfile(cf, pkgadd, overwrite);
    if (admin == NULL)
        return -1;
    a = 0;
    argv[a++] = (char *)pkgadd;
    if (cf->target[0] != '\0') {
        argv[a++] = (char *)"-R";
        argv[a++] = cf->target;
    }
    argv[a++] = (char *)"-n";
    /* no licence printed at install; pkgadd still saves the notice */
    if (!conf_stock_engine(cf, pkgadd))
        argv[a++] = (char *)"-S";
    argv[a++] = (char *)"-a";
    argv[a++] = admin;
    argv[a++] = (char *)"-d";
    argv[a++] = (char *)file;
    argv[a++] = (char *)pkginst;
    argv[a] = NULL;
    if (opt_dryrun) {
        print_argv("would run:", argv);
        free(admin);
        return 0;
    }
    if (opt_verbose)
        print_argv("running:", argv);
    rc = run_cmd(argv);
    free(admin);
    return rc;
}

/* Does this pkgrm take -E (APKGENG 1.12.13 and later: it keeps an
 * essential package and one with a kernel-space record without it)?
 * The stock one: no.  The default engine: when the APKGENG installed
 * beside it (the root's, not a -R target's) is ENG_GUARD_VERSION or
 * newer; an older one has no guards and no -E.  Another pkgrm set in
 * apkg.conf: yes. */
static int pkgrm_takes_override(const struct conf *cf, const char *pkgrm)
{
    char *sadm;
    char ver[128];
    int k;

    k = conf_pkgrm_kind(cf, pkgrm);
    if (k == 2)
        return 0;
    if (k == 0)
        return 1;
    sadm = cat2(cf->root, "/var/sadm/pkg");
    k = param_in(sadm, "APKGENG", "VERSION", ver, sizeof(ver));
    free(sadm);
    return k && ver[0] != '\0' && apkg_vercmp(ver, ENG_GUARD_VERSION) >= 0;
}

/* {pkgrm, ["-R" target,] "-n", ["-E",] "-a", admin, pkginst, NULL};
 * override: the package is one the engine's guards keep and apkg removes
 * it on purpose (kernel space, or --force-remove-essential): -E, when
 * the engine takes it */
static int run_pkgrm(const struct conf *cf, const char *pkgrm,
                     const char *pkginst, int override)
{
    char *argv[10];
    char *admin;
    int a;
    int rc;

    admin = conf_adminfile(cf, pkgrm, 0);
    if (admin == NULL)
        return -1;
    a = 0;
    argv[a++] = (char *)pkgrm;
    if (cf->target[0] != '\0') {
        argv[a++] = (char *)"-R";
        argv[a++] = cf->target;
    }
    argv[a++] = (char *)"-n";
    if (override && pkgrm_takes_override(cf, pkgrm))
        argv[a++] = (char *)"-E";
    argv[a++] = (char *)"-a";
    argv[a++] = admin;
    argv[a++] = (char *)pkginst;
    argv[a] = NULL;
    if (opt_dryrun) {
        print_argv("would run:", argv);
        free(admin);
        return 0;
    }
    if (opt_verbose)
        print_argv("running:", argv);
    rc = run_cmd(argv);
    if (rc < 0)
        say_signal(argv[0]);
    free(admin);
    return rc;
}

/* ---------------- dependency resolution ---------------- */

/* marks: 0 = unvisited, 1 = on the current DFS path, 2 = emitted */
#define M_WHITE 0
#define M_GREY  1
#define M_BLACK 2

static int resolve_visit(struct catalog *cat, struct pkgent *ent,
                         struct pkgent ***order, int *no)
{
    struct pkgent *dep;
    int i;
    int rc;

    if (ent->mark == M_BLACK)
        return 0;
    if (ent->mark == M_GREY) {
        warnx2("dependency cycle involving %s", ent->name);
        return -1;
    }
    ent->mark = M_GREY;
    for (i = 0; i < ent->ndeps; i++) {
        dep = catalog_find(cat, ent->deps[i]);
        if (dep == NULL) {
            warnx2("missing dependency: %s (needed by %s)",
                   ent->deps[i], ent->name);
            return -1;
        }
        rc = resolve_visit(cat, dep, order, no);
        if (rc != 0)
            return rc;
    }
    ent->mark = M_BLACK;
    *order = (struct pkgent **)xrealloc((char *)*order,
        (unsigned)((*no + 1) * sizeof(struct pkgent *)));
    (*order)[*no] = ent;
    (*no)++;
    return 0;
}

/* Was this catalog entry asked for by name on the command line, or did
 * it only arrive as somebody's dependency?  -f applies to the former. */
static int is_named(char **names, int nnames, const struct pkgent *ent)
{
    int i;

    for (i = 0; i < nnames; i++)
        if (strcmp(names[i], ent->name) == 0)
            return 1;
    return 0;
}

/* ---------------- kernel space and the journal ----------------
 *
 * apkg 0.3 (kernel/dlm contracts C2-2 and C2-4).  A
 * kernel-space package (an entry of the catalog's #ext kpkg block) is
 * installed by the same pkgadd as any other, with four differences:
 *
 *   - it is verified by SHA-256 + size, not md5 (source.c);
 *   - its installed state is apkg's own record /var/apkg/kpkg/<pkginst>
 *     (the entry's pkginst=, else its name; C2-2 v4),
 *     written after the pkgadd with the SHA-256 of every installed file
 *     (kspace.c); its pkginst comes from the datastream's header;
 *   - the transaction is pre-flighted (kabi, compiler pin, line) before
 *     anything is staged;
 *   - a transaction that changed kernel space ends with the kbootset
 *     trigger: `kbootset build`, then `kbootset commit`, two calls.
 *     apkg never writes a boot slice.  Atomicity for the boot path is
 *     kbootset's generation commit: a half-installed set never reaches
 *     the store.
 *
 * Every transaction (install, upgrade, remove) is journaled in
 * /var/apkg/txn once all its packages are staged and verified; the
 * journal is removed when apkg is done with it.  It stays behind only
 * when there is work `apkg recover` can finish: an interruption, a
 * failed pkgadd inside a kernel-space transaction, or a trigger that
 * could not run (EX_BOOTSET).  A gate refusal (EX_BOOTGATE) is an
 * answer, not an interruption: the journal goes, the message says what
 * to fix.  A userland-only transaction whose pkgadd FAILS clears its
 * journal too (exactly 0.2.x behaviour: re-run the install).
 */

static int ent_installed(const struct conf *cf, const struct pkgent *e,
                         char *ver, unsigned verlen)
{
    if (e->kspace)
        return kpkg_installed(cf, e->pkginst, ver, verlen);  /* C2-2 v4 */
    return installed_version(cf, e->pkginst, ver, verlen);
}

/* 1 when the entry's install was cut short (pkg_partial() == 1) */
static int ent_partial(const struct conf *cf, const struct pkgent *e)
{
    return pkg_partial(cf, e->pkginst) == 1;
}

/* ---------------- a system that is not a 1.1 install (0.3.16) ----------------
 *
 * amix-base is laid by the 1.1 installer (with the engine's own pkgadd,
 * under the target's chroot), never by apkg.  A system without it is not
 * an amigaux 1.1 install: a 1.0 system, or stock 2.1.  There, laying it
 * stops part-way (its /dev/audio needs a group the kept /etc/group does
 * not have), and every later upgrade lays it again and stops the same
 * way.  So an install whose plan holds amix-base, on a system that has
 * none (neither installed nor partial), is refused before anything is
 * fetched; an upgrade against a tree that carries amix-base says once
 * what the system is, and goes on (an upgrade never pulls amix-base in).
 */

static int ent_index(struct pkgent **v, int n, const struct pkgent *e);

/* the catalog's amix-base entry when the target has none, else NULL */
static struct pkgent *amixbase_missing(const struct conf *cf,
                                       struct catalog *cat)
{
    struct pkgent *e;
    char iver[128];

    e = catalog_find(cat, AMIXBASE_PKG);
    if (e == NULL || ent_partial(cf, e) ||
        ent_installed(cf, e, iver, sizeof(iver)))
        return NULL;
    return e;
}

/* install: refuse a plan that lays amix-base where there is none.
 * EX_DEPS with the message, or EX_OK. */
static int amixbase_refuse(const struct conf *cf, struct catalog *cat,
                           struct pkgent **order, int no,
                           char **names, int nnames)
{
    struct pkgent *ab;
    const char *who;
    int i, j;

    ab = amixbase_missing(cf, cat);
    if (ab == NULL || ent_index(order, no, ab) < 0)
        return EX_OK;
    who = NULL;
    if (!is_named(names, nnames, ab))
        for (i = 0; i < no && who == NULL; i++)
            for (j = 0; j < order[i]->ndeps; j++)
                if (strcmp(order[i]->deps[j], AMIXBASE_PKG) == 0) {
                    who = order[i]->name;
                    break;
                }
    if (who != NULL)
        warnx2("%s needs %s, and this system has none: it is not an "
               "amigaux 1.1 install", who, AMIXBASE_PKG);
    else
        warnx2("%s is laid by the amigaux 1.1 installer, and this system "
               "has none: it is not an amigaux 1.1 install", AMIXBASE_PKG);
    warnx2("what needs %s needs a 1.1 system, which is a clean install: %s",
           AMIXBASE_PKG, FROM10_URL);
    warnx2("a 1.0 system takes its packages from repo=http://pkg.amigaux.org");
    warnx2("nothing was changed");
    return EX_DEPS;
}

/* upgrade: the line, once per command (not again in the re-exec) */
static void amixbase_note(const struct conf *cf, struct catalog *cat)
{
    static int said = 0;

    if (said || getenv(APKG_REEXEC_ENV) != NULL ||
        amixbase_missing(cf, cat) == NULL)
        return;
    said = 1;
    warnx2("this system has no %s: it is not an amigaux 1.1 install, and "
           "what needs %s needs one: %s", AMIXBASE_PKG, AMIXBASE_PKG,
           FROM10_URL);
}

/* ---------------- dependency floors (0.3.14) ----------------
 *
 * A dependency may carry a floor in the catalog ("amixrt>=1.0-5"): the
 * lowest version of it the package works with.  The rule: every package
 * a transaction lays (installs, lays again or upgrades) finds each of its
 * floored dependencies at or above the floor when the transaction ends.
 * An installed dependency below its floor is upgraded in the same
 * transaction, before the package that needs it; a floor the catalog
 * cannot meet refuses the whole transaction before anything is fetched.
 * A dependency without a floor is left as it was (an older installed one
 * is reported, not upgraded).
 */

/* index of e in v[0..n-1], or -1 */
static int ent_index(struct pkgent **v, int n, const struct pkgent *e)
{
    int i;

    for (i = 0; i < n; i++)
        if (v[i] == e)
            return i;
    return -1;
}

static void floor_refused(const struct pkgent *e, int j,
                          const struct pkgent *d)
{
    warnx2("%s %s needs %s %s or newer; the catalog has %s %s",
           e->name, e->version, e->deps[j], e->depmin[j], d->name,
           d->version);
}

/* deps before dependents, among todo[] only, else in the order given
 * (a cycle is cut where it closes); ow[] moves with todo[] */
static void deps_visit(struct catalog *cat, struct pkgent **todo, int *ow,
                       int nt, int i, int *st, struct pkgent **out,
                       int *oo, int *no)
{
    struct pkgent *e;
    int j;
    int k;

    if (st[i])
        return;
    st[i] = 1;
    e = todo[i];
    for (j = 0; j < e->ndeps; j++) {
        k = ent_index(todo, nt, catalog_find(cat, e->deps[j]));
        if (k >= 0)
            deps_visit(cat, todo, ow, nt, k, st, out, oo, no);
    }
    out[*no] = e;
    oo[*no] = ow[i];
    (*no)++;
}

static void order_deps(struct catalog *cat, struct pkgent **todo, int *ow,
                       int nt)
{
    struct pkgent **out;
    int *oo;
    int *st;
    int no;
    int i;

    if (nt < 2)
        return;
    out = (struct pkgent **)xmalloc((unsigned)(nt * sizeof(struct pkgent *)));
    oo = (int *)xmalloc((unsigned)(nt * sizeof(int)));
    st = (int *)xmalloc((unsigned)(nt * sizeof(int)));
    for (i = 0; i < nt; i++)
        st[i] = 0;
    no = 0;
    for (i = 0; i < nt; i++)
        deps_visit(cat, todo, ow, nt, i, st, out, oo, &no);
    for (i = 0; i < nt; i++) {
        todo[i] = out[i];
        ow[i] = oo[i];
    }
    free((char *)out);
    free((char *)oo);
    free((char *)st);
}

/* install: which members of the closure order[0..no-1] the floors make
 * an upgrade.  lay[i] says whether order[i] is laid anyway (missing,
 * cut short, or named under -f); up[i] is set for an installed
 * dependency below a floor, and by[i]/min[i] name the package and the
 * floor that asked for it.  EX_DEPS (message printed) when a floor
 * cannot be met; EX_OK otherwise. */
static int install_floors(const struct conf *cf, struct catalog *cat,
                          struct pkgent **order, int no, const int *lay,
                          int *up, struct pkgent **by, const char **min)
{
    struct pkgent *e;
    struct pkgent *d;
    char iver[128];
    int changed;
    int i, j, k;

    for (i = 0; i < no; i++) {
        up[i] = 0;
        by[i] = NULL;
        min[i] = NULL;
    }
    do {
        changed = 0;
        for (i = 0; i < no; i++) {
            if (!lay[i] && !up[i])
                continue;
            e = order[i];
            for (j = 0; j < e->ndeps; j++) {
                if (e->depmin[j] == NULL)
                    continue;
                k = ent_index(order, no, catalog_find(cat, e->deps[j]));
                if (k < 0 || lay[k] || up[k])
                    continue;
                if (ent_installed(cf, order[k], iver, sizeof(iver)) &&
                    apkg_vercmp(iver, e->depmin[j]) < 0) {
                    up[k] = 1;
                    by[k] = e;
                    min[k] = e->depmin[j];
                    changed = 1;
                }
            }
        }
    } while (changed);
    /* each floor against what the transaction leaves */
    for (i = 0; i < no; i++) {
        if (!lay[i] && !up[i])
            continue;
        e = order[i];
        for (j = 0; j < e->ndeps; j++) {
            if (e->depmin[j] == NULL)
                continue;
            d = catalog_find(cat, e->deps[j]);
            k = ent_index(order, no, d);
            if (k < 0)
                continue;
            if ((lay[k] || up[k]) &&
                apkg_vercmp(d->version, e->depmin[j]) < 0) {
                floor_refused(e, j, d);
                return EX_DEPS;
            }
        }
    }
    return EX_OK;
}

/* upgrade: the installed dependencies of todo[] below a floor join the
 * transaction (*todo and *ow grow); a dependency that is not installed
 * is not pulled in, as before.  EX_DEPS (message printed) when a floor
 * cannot be met. */
static int upgrade_floors(const struct conf *cf, struct catalog *cat,
                          struct pkgent ***todo, int **ow, int *nt)
{
    struct pkgent *e;
    struct pkgent *d;
    char iver[128];
    int changed;
    int i, j;

    do {
        changed = 0;
        for (i = 0; i < *nt; i++) {
            e = (*todo)[i];
            for (j = 0; j < e->ndeps; j++) {
                if (e->depmin[j] == NULL)
                    continue;
                d = catalog_find(cat, e->deps[j]);
                if (d == NULL)
                    continue;
                if (ent_index(*todo, *nt, d) >= 0) {
                    if (apkg_vercmp(d->version, e->depmin[j]) < 0) {
                        floor_refused(e, j, d);
                        return EX_DEPS;
                    }
                    continue;
                }
                if (!ent_installed(cf, d, iver, sizeof(iver)) ||
                    apkg_vercmp(iver, e->depmin[j]) >= 0)
                    continue;
                if (apkg_vercmp(d->version, e->depmin[j]) < 0) {
                    floor_refused(e, j, d);
                    return EX_DEPS;
                }
                printf("upgrading %s %s -> %s (%s %s needs %s or newer)\n",
                       d->name, disp_ver(iver), d->version, e->name,
                       e->version, e->depmin[j]);
                *todo = (struct pkgent **)xrealloc((char *)*todo,
                    (unsigned)((*nt + 1) * sizeof(struct pkgent *)));
                *ow = (int *)xrealloc((char *)*ow,
                    (unsigned)((*nt + 1) * sizeof(int)));
                (*todo)[*nt] = d;
                (*ow)[*nt] = 1;
                (*nt)++;
                changed = 1;
            }
        }
    } while (changed);
    return EX_OK;
}

/* ---------------- dependencies an upgrade adds (0.3.31) ----------------
 *
 * The new version of a package may name a dependency the old one did
 * not.  When the system does not have it (neither installed nor cut
 * short), it is installed in the same transaction, before the package
 * that needs it, and so are its own missing dependencies; the plan and
 * the summary say "new, needed by <package>".  amix-base is never pulled
 * in (amixbase_note says what such a system is).  A dependency the catalog
 * cannot supply (not in it, refused, kernel space, or a cycle among the
 * new ones) refuses the upgrade of the package that needs it: a package
 * the call asked for is left out and the rest goes on; one the
 * transaction brought in itself (a floor) refuses the whole call.
 */

/* the missing dependencies of e, deepest first, appended to nv[] (count *nn)
 * (marks: grey on the path, black once taken).  NULL, or the name of the
 * dependency that cannot be had; *why says what is wrong with it, and
 * *at is the package that needs it. */
static const char *newdeps_visit(const struct conf *cf, struct catalog *cat,
                                 struct pkgent **todo, int nt,
                                 struct pkgent *e, struct pkgent ***nv,
                                 int *nn, const char **why,
                                 struct pkgent **at)
{
    struct pkgent *d;
    const char *bad;
    char iver[128];
    int j;

    for (j = 0; j < e->ndeps; j++) {
        if (strcmp(e->deps[j], AMIXBASE_PKG) == 0)
            continue;
        d = catalog_find(cat, e->deps[j]);
        *at = e;
        if (d == NULL) {
            *why = "which the catalog does not have";
            return e->deps[j];
        }
        if (d->mark == M_BLACK || ent_index(todo, nt, d) >= 0 ||
            ent_partial(cf, d) || ent_installed(cf, d, iver, sizeof(iver)))
            continue;
        if (d->mark == M_GREY) {
            *why = "and the new dependencies need each other (a cycle)";
            return e->deps[j];
        }
        if (d->refused != NULL) {
            *why = d->refused;
            return e->deps[j];
        }
        if (d->kspace) {
            *why = "a kernel-space package, which an upgrade does not "
                   "install: 'apkg install' it";
            return e->deps[j];
        }
        d->mark = M_GREY;
        bad = newdeps_visit(cf, cat, todo, nt, d, nv, nn, why, at);
        if (bad != NULL)
            return bad;
        d->mark = M_BLACK;
        d->needby = e;
        *nv = (struct pkgent **)xrealloc((char *)*nv,
            (unsigned)((*nn + 1) * sizeof(struct pkgent *)));
        (*nv)[(*nn)++] = d;
    }
    return NULL;
}

/* todo[first..] are looked at: their missing dependencies join todo[]
 * (with ow 0).  One that cannot be had leaves its package out when
 * `leave' is set (*nleft counts it), else refuses: EX_DEPS. */
static int upgrade_newdeps(const struct conf *cf, struct catalog *cat,
                           struct pkgent ***todo, int **ow, int *nt,
                           int first, int leave, int *nleft)
{
    struct pkgent **nv;
    struct pkgent *e;
    struct pkgent *at;
    const char *bad;
    const char *why;
    int nn;
    int n0;
    int last;
    int i, k;

    nv = NULL;
    nn = 0;
    last = *nt;
    for (i = first; i < last; i++) {
        e = (*todo)[i];
        if (e == NULL)
            continue;
        n0 = nn;
        e->mark = M_GREY;
        bad = newdeps_visit(cf, cat, *todo, *nt, e, &nv, &nn, &why, &at);
        e->mark = M_WHITE;
        if (bad == NULL)
            continue;
        for (k = 0; k < cat->n; k++)
            if (cat->ents[k].mark == M_GREY)
                cat->ents[k].mark = M_WHITE;
        for (k = n0; k < nn; k++) {
            nv[k]->mark = M_WHITE;
            nv[k]->needby = NULL;
        }
        nn = n0;
        if (at == e)
            warnx2("%s %s needs %s, %s", e->name, e->version, bad, why);
        else
            warnx2("%s %s: its new dependency %s needs %s, %s", e->name,
                   e->version, at->name, bad, why);
        if (!leave) {
            if (nv != NULL)
                free((char *)nv);
            return EX_DEPS;
        }
        warnx2("%s is not upgraded", e->name);
        (*todo)[i] = NULL;
        (*nleft)++;
    }
    /* the left-out entries go; the new ones follow */
    k = first;
    for (i = first; i < last; i++)
        if ((*todo)[i] != NULL) {
            (*todo)[k] = (*todo)[i];
            (*ow)[k] = (*ow)[i];
            k++;
        }
    *nt = k;
    if (nn > 0) {
        *todo = (struct pkgent **)xrealloc((char *)*todo,
            (unsigned)((*nt + nn) * sizeof(struct pkgent *)));
        *ow = (int *)xrealloc((char *)*ow,
            (unsigned)((*nt + nn) * sizeof(int)));
    }
    for (i = 0; i < nn; i++) {
        printf("installing %s %s (new, needed by %s %s)\n", nv[i]->name,
               nv[i]->version, nv[i]->needby->name, nv[i]->needby->version);
        (*todo)[*nt] = nv[i];
        (*ow)[*nt] = 0;
        (*nt)++;
    }
    if (nv != NULL)
        free((char *)nv);
    return EX_OK;
}

/* 0.3.26: what todo[] lays keeps the floors of the installed
 * kernel-space packages it does not replace (their records' deps lines):
 * every one it would break is named.  EX_OK or EX_DEPS. */
static int holds_lay(const struct conf *cf, struct pkgent **todo, int nt)
{
    int rc;
    int i;

    rc = EX_OK;
    for (i = 0; i < nt; i++)
        if (kspace_holds(cf, todo[i]->name, todo[i]->version, todo, nt,
                         NULL, 0) != EX_OK)
            rc = EX_DEPS;
    return rc;
}

/* the record's `source` (C2-2 §2/§3): the catalog URL for HTTP, the
 * mount path or the raw device as apkg saw it for a medium */
static char *source_id(const struct source *s)
{
    if (s->kind == SRC_HTTP)
        return cat2(s->base, "/catalog");
    return xstrdup(s->base);
}

static int count_kspace(struct pkgent **todo, int nt)
{
    int i;
    int n;

    n = 0;
    for (i = 0; i < nt; i++)
        if (todo[i]->kspace)
            n++;
    return n;
}

static void announce_kspace(int nk)
{
    if (nk > 0)
        printf("kernel space: %d package%s in this transaction; a "
               "generation build (kbootset) follows, and its last line says "
               "whether a power cycle is needed\n", nk, nk == 1 ? "" : "s");
}

/* the pkginst a staged kernel-space datastream installs as, after the
 * pure-files check; -1 when it cannot be read, contradicts the
 * catalog's pkginst= or carries anything but plain files (message
 * printed).  Runs on every staged package before the first pkgadd. */
static int kspace_inst(const struct pkgent *e, const char *staged,
                       char *out, unsigned cap)
{
    char why[256];

    if (ds_pkginst(staged, out, cap) != 0) {
        if (opt_dryrun) {
            strncpy(out, e->pkginst, cap - 1);
            out[cap - 1] = '\0';
            return 0;
        }
        warnx2("%s: %s is not a single-package datastream", e->name,
               staged);
        return -1;
    }
    if (e->kpkginst != NULL && strcmp(e->kpkginst, out) != 0) {
        warnx2("%s: the datastream installs %s, the catalog says %s",
               e->name, out, e->kpkginst);
        return -1;
    }
    if (ds_pure_files(staged, strcmp(e->role, "module") == 0,
                      why, sizeof(why)) != 0) {
        warnx2("%s: not a pure-file kernel-space package: %s", e->name, why);
        return -1;
    }
    return 0;
}

/* Finish a journaled transaction after its package loop.  failed is the
 * loop's EX_* (EX_OK when every package is done).  Returns the
 * transaction's exit code. */
static int txn_finish(const struct conf *cf, struct txn *t, int failed)
{
    int rc;

    if (failed != EX_OK) {
        if (t->kspace && !opt_dryrun) {
            warnx2("the transaction is incomplete; the boot store is "
                   "untouched");
            warnx2("'apkg recover' retries the rest from the journal %s",
                   cf->txnfile);
        } else {
            txn_clear(cf);
        }
        return failed;
    }
    if (!t->kspace) {
        txn_clear(cf);
        return EX_OK;
    }
    if (strcmp(t->state, "built") != 0) {
        strcpy(t->state, "installed");
        if (txn_save(cf, t) != 0)
            return EX_USAGE;
    }
    rc = kspace_trigger(cf, t);
    if (rc == EX_BOOTSET)
        return rc;          /* journal kept: recover re-runs the trigger */
    txn_clear(cf);
    return rc;
}

/* pkgrm one package and, for kernel space (key != NULL), delete its
 * record.  An instance that is already gone only loses its record.
 * override: see run_pkgrm (kernel space always). */
static int remove_one(const struct conf *cf, const char *pkgrm,
                      const char *name, const char *pkginst, const char *key,
                      int override)
{
    char iver[128];

    if (!installed_version(cf, pkginst, iver, sizeof(iver))) {
        warnx2("%s: the record names %s, which is not installed; "
               "removing the record", name, pkginst);
    } else if (run_pkgrm(cf, pkgrm, pkginst, override || key != NULL) != 0) {
        warnx2("pkgrm failed for %s", pkginst);
        return EX_PKGCMD;
    }
    if (key != NULL && kpkg_remove_record(cf, key) != 0)
        return EX_USAGE;
    if (key == NULL)
        udeps_drop(cf, pkginst);
    return EX_OK;
}

/* the journal entry of a pkgrm that an install makes first: the other
 * kernel package of a line (C2-2 v5 §2.1); its staged "-" marks it */
static void txn_add_removal(struct txn *t, const struct kreplace *r)
{
    struct pkgent kent;

    memset((char *)&kent, 0, sizeof(kent));
    kent.name = (char *)r->name;
    kent.version = (char *)"-";
    kent.filename = (char *)"-";
    kent.md5 = (char *)"-";
    kent.kspace = 1;
    kent.role = (char *)"kernel";
    kent.kline = (char *)r->line;
    kent.pkginst = (char *)r->key;      /* the record's file (txn_add) */
    txn_add(t, &kent, r->pkginst, "-", 0, "-");
}

/* a good transaction's staged file out of the cache: nothing reads it once
 * the journal has cleared.  A plain .pkg on a medium is staged in place and
 * is not in the cache; a decompressed one leaves its .Z beside it. */
static void drop_staged(const struct conf *cf, const char *path)
{
    unsigned n;
    char *z;

    n = (unsigned)strlen(cf->cachedir);
    if (cf->keepcache || opt_dryrun || strncmp(path, cf->cachedir, n) != 0 ||
        path[n] != '/' || strchr(path + n + 1, '/') != NULL)
        return;
    if (unlink(path) != 0 && file_exists(path))
        warnx2("cannot remove %s from the cache", path);
    else
        note("removed %s from the cache", path);
    z = cat2(path, ".Z");
    (void)unlink(z);
    free(z);
}

/* the saved notice of an installed package; the caller frees it */
static char *notice_path(const struct conf *cf, const char *pkginst)
{
    char *dir;
    char *path;

    dir = cat3(cf->sadmpkg, "/", pkginst);
    path = cat2(dir, "/install/copyright");
    free(dir);
    return path;
}

/* what a transaction of several packages did, before the generation lines:
 * the plan and each package's own lines have scrolled away by now */
static void txn_summary(const struct conf *cf, int upgrade,
                        struct pkgent **todo, char **insts, char **from,
                        const struct txnpkg *p, int nt)
{
    char *path;
    int ndone;
    int notices;
    int i;

    ndone = 0;
    notices = 0;
    for (i = 0; i < nt; i++)
        if (p[i].done) {
            ndone++;
            path = notice_path(cf, insts[i]);
            notices += file_exists(path) ? 1 : 0;
            free(path);
        }
    printf("summary: %d of %d packages %s\n", ndone, nt,
           upgrade ? "upgraded" : "installed");
    for (i = 0; i < nt; i++) {
        printf("  %s %s%s%s%s%s%s%s\n", todo[i]->name,
               from[i] != NULL ? from[i] : "",
               from[i] != NULL ? " -> " : "", todo[i]->version,
               todo[i]->needby != NULL ? " (new, needed by " : "",
               todo[i]->needby != NULL ? todo[i]->needby->name : "",
               todo[i]->needby != NULL ? ")" : "",
               p[i].done ? "" : ent_partial(cf, todo[i]) ?
               ": partially installed" : ": not done");
    }
    if (notices > 0)
        printf("licence notices: apkg licence <name>\n");
}

/* The engine's own pkgadd died by a signal while it laid the engine
 * package itself: a power cut during an engine update can leave its
 * binaries with unwritten blocks, and then every later pkgadd crashes
 * (a bus error) before it can lay the engine again.  The stock
 * /usr/sbin/pkgadd lays it instead.  It refuses an instance an install
 * cut short and removes it while doing so, so a refusal is followed by
 * one more run, which installs it fresh; a whole instance is set aside
 * first (engstep.c).  1 when it is
 * laid, 0 not. */
static int engine_fallback(const struct conf *cf, const char *pkgadd,
                           const char *file, const char *pkginst, int ow)
{
    char *stock;
    int sig;
    int rc;

    sig = g_cmdsig;
    if (sig == 0)
        return 0;
    if (conf_stock_engine(cf, pkgadd) ||
        strncmp(pkginst, "APKGENG", 7) != 0 ||
        (pkginst[7] != '\0' && pkginst[7] != '.') ||
        (stock = conf_stock_pkgadd(cf)) == NULL) {
        say_signal(pkgadd);
        return 0;
    }
    printf("apkg: %s crashed (signal %d); installing %s with %s\n",
           pkgadd, sig, pkginst, stock);
    fflush(stdout);
    engstep_aside(cf, pkginst);
    rc = run_pkgadd(cf, stock, file, pkginst, ow);
    if (rc > 0 && g_cmdsig == 0)
        rc = run_pkgadd(cf, stock, file, pkginst, ow);
    engstep_unaside(cf, pkginst, rc == 0);
    if (rc != 0)
        say_signal(stock);
    free(stock);
    return rc == 0;
}

/* pkgadd one staged package and, for kernel space, write its record */
static int install_one(const struct conf *cf, const char *pkgadd,
                       const char *file, const char *pkginst, int ow,
                       const struct txnpkg *p)
{
    char iver[128];
    int step;
    int rc;

    /* a file that becomes a conffile: untouched ones take the new
     * default (conffile.c); an installed instance only, or one an
     * install cut short (the contents entries say which files) */
    if (!p->kspace && (installed_version(cf, pkginst, iver, sizeof(iver)) ||
                       pkg_partial(cf, pkginst) == 1)) {
        (void)conffile_prepare(cf, file, pkginst);
        (void)conffile_unconf(cf, file, pkginst);
    }
    /* the engine laying itself: a copy of the package database first,
     * kept until what the engine wrote is on the disk (engstep.c) */
    step = !p->kspace && engstep_applies(cf, pkgadd, pkginst);
    if (step && engstep_begin(cf, (long)time(NULL)) != 0)
        return EX_PKGCMD;
    g_cmdsig = 0;
    if (run_pkgadd(cf, pkgadd, file, pkginst, ow) != 0 &&
        !engine_fallback(cf, pkgadd, file, pkginst, ow))
        return EX_PKGCMD;
    if (step)
        engstep_end(cf);
    drop_saved_record(cf, pkginst);
    if (!p->kspace) {
        udeps_write(cf, pkginst, p->name, p->version, p->deps);
        return EX_OK;
    }
    rc = kpkg_write_record_fields(cf, p->reckey, p->name, p->version,
                                  p->role,
                                  p->kline, p->kabi, p->pin, p->loaderv,
                                  p->sha256, pkginst, p->source, p->deps);
    return rc;
}

/* the shared phase 2 of install and upgrade: journal, the pkgrm of each
 * other kernel package a new kernel replaces (rep[], C2-2 v5 §2.1), pkgadd
 * in order, the trigger.  files[]/insts[] are the staged datastreams and
 * the pkginst each installs as. */
static int commit_txn(const struct conf *cf, const struct source *src,
                      const char *verb, struct pkgent **todo, int *ow,
                      char **files, char **insts, int nt,
                      const char *pkgadd, const struct kreplace *rep,
                      int nrep)
{
    struct txn t;
    struct txnpkg *p;
    char *sid;
    char *pkgrm;
    char iver[128];
    char **from;
    int i;
    int rc;
    int upgrade;

    upgrade = strcmp(verb, "upgrade") == 0;
    pkgrm = NULL;
    if (nrep > 0 && (pkgrm = conf_pkgcmd(cf, 1)) == NULL)
        return EX_USAGE;
    sid = source_id(src);
    txn_init(&t, verb);
    for (i = 0; i < nrep; i++)
        txn_add_removal(&t, &rep[i]);
    for (i = 0; i < nt; i++)
        txn_add(&t, todo[i], insts[i], files[i], ow[i], sid);
    free(sid);
    /* the compose check: refused, and nothing is installed */
    if ((rc = compose_check(cf, &t)) != EX_OK) {
        txn_free(&t);
        if (pkgrm != NULL)
            free(pkgrm);
        return rc;
    }
    if (txn_save(cf, &t) != 0) {
        txn_free(&t);
        if (pkgrm != NULL)
            free(pkgrm);
        return EX_USAGE;
    }

    /* the versions these replace, for the summary */
    from = (char **)xmalloc((unsigned)(nt * sizeof(char *)));
    for (i = 0; i < nt; i++)
        from[i] = ent_installed(cf, todo[i], iver, sizeof(iver)) &&
                  iver[0] != '\0' ? xstrdup(iver) : NULL;

    /* the other kernel package of the line first: both ship
     * /stand/<line>/unix */
    rc = EX_OK;
    for (i = 0; i < nrep; i++) {
        p = &t.p[i];
        if (remove_one(cf, pkgrm, p->name, p->pkginst, p->reckey, 1) !=
            EX_OK) {
            warnx2("%s was not replaced; nothing was installed", p->name);
            rc = EX_PKGCMD;
            break;
        }
        p->done = 1;
        (void)txn_save(cf, &t);
        if (!opt_dryrun)
            printf("removed %s\n", p->pkginst);
    }
    if (pkgrm != NULL)
        free(pkgrm);

    for (i = 0; i < nt && rc == EX_OK; i++) {
        p = &t.p[nrep + i];
        if (upgrade)
            (void)ent_installed(cf, todo[i], iver, sizeof(iver));
        if (install_one(cf, pkgadd, files[i], insts[i], ow[i],
                        p) != EX_OK) {
            if (!opt_dryrun && !t.kspace && ent_partial(cf, todo[i])) {
                /* the engine stopped after it began laying files: the
                 * old instance is not intact, whatever it was */
                warnx2("pkgadd of %s %s stopped part-way: %s is partially "
                       "installed", todo[i]->name, todo[i]->version,
                       todo[i]->name);
                warnx2("once the cause above is fixed, 'apkg %s %s' "
                       "lays it again", upgrade ? "upgrade" : "install",
                       todo[i]->name);
            } else if (upgrade && todo[i]->needby == NULL)
                warnx2("pkgadd of %s %s failed; the installed %s is "
                       "untouched", todo[i]->name, todo[i]->version,
                       disp_ver(iver));
            else
                warnx2("pkgadd failed for %s, stopping", todo[i]->name);
            rc = EX_PKGCMD;
            break;
        }
        p->done = 1;
        (void)txn_save(cf, &t);
        if (!opt_dryrun) {
            if (upgrade && todo[i]->needby != NULL)
                printf("installed %s-%s (new, needed by %s)\n",
                       todo[i]->name, todo[i]->version,
                       todo[i]->needby->name);
            else if (upgrade)
                printf("upgraded %s to %s\n", todo[i]->name,
                       todo[i]->version);
            else
                printf("installed %s-%s\n", todo[i]->name,
                       todo[i]->version);
        }
    }
    if (nt > 1 && !opt_dryrun) {
        txn_summary(cf, upgrade, todo, insts, from, t.p + nrep, nt);
    } else if (!opt_dryrun && t.p[nrep].done) {
        char *np;

        np = notice_path(cf, insts[0]);
        if (file_exists(np))
            printf("licence notice: apkg licence %s\n", todo[0]->name);
        free(np);
    }
    for (i = 0; i < nt; i++)
        if (from[i] != NULL)
            free(from[i]);
    free((char *)from);
    /* a new kbootset composes the generation again, so what an older one
     * refused (a major it did not know) is built now */
    if (rc == EX_OK && !t.kspace && kspace_has_records(cf))
        for (i = 0; i < nt; i++)
            if (!todo[i]->kspace && t.p[nrep + i].done &&
                strcmp(todo[i]->name, KBOOTSET_PKG) == 0) {
                t.kspace = 1;
                if (!opt_dryrun)
                    printf("kbootset %s is installed; composing the "
                           "generation with it\n", todo[i]->version);
            }
    rc = txn_finish(cf, &t, rc);
    txn_free(&t);
    /* good, and the journal cleared: recover will not read them */
    if (rc == EX_OK && !txn_exists(cf))
        for (i = 0; i < nt; i++)
            drop_staged(cf, files[i]);
    /* the config files a class action script kept beside a new default
     * (conffile(5)): reported, and decided here, after the engine ran */
    if (!opt_dryrun) {
        i = conffile_after(cf, insts, nt);
        if (rc == EX_OK)
            rc = i;
    }
    return rc;
}

/* ---------------- verbs ---------------- */

int cmd_download(const struct conf *cf, struct catalog *cat,
                 const char *name)
{
    struct source src;
    struct pkgent *ent;
    char *staged;
    int eph;
    int rc;

    ent = catalog_find(cat, name);
    if (ent == NULL) {
        warnx2("package %s not in catalog", name);
        return EX_USAGE;
    }
    if (ent->refused != NULL) {
        warnx2("%s: the catalog entry is refused: %s", name, ent->refused);
        catalog_hint(ent);
        return EX_VERIFY;
    }
    if (src_open(cf->repo, &src) != 0)
        return EX_USAGE;
    http_opts_from_conf(&src.http, cf);
    rc = src_stage(&src, ent, cf->cachedir, &staged, &eph);
    src_close(&src);
    if (rc != EX_OK)
        return rc;
    if (!opt_dryrun) {
        note("staged %s%s", staged, eph ? "" : " (in place)");
        printf("%s\n", staged);
    }
    free(staged);
    return EX_OK;
}

static void free_strv(char **v, int n)
{
    int i;

    for (i = 0; i < n; i++)
        free(v[i]);
    free((char *)v);
}

int cmd_install(const struct conf *cf, struct catalog *cat,
                char **names, int nnames)
{
    struct source src;
    struct pkgent **order;
    struct pkgent **todo;
    int *ow;               /* parallel to todo[]: pass instance=overwrite */
    char **files;
    char **insts;
    struct pkgent *ent;
    struct kreplace *rep;
    char *pkgadd;
    char *staged;
    char iver[128];
    char inst[64];
    int eph;
    int no, nt;
    int nrep;
    int i;
    int cmp;
    int named;
    int rc;
    int *lay;              /* parallel to order[]: laid anyway */
    int *up;               /* parallel to order[]: upgraded for a floor */
    struct pkgent **by;    /* ... by whose floor */
    const char **min;      /* ... and which */

    /* resolve the dependency closure, deps first */
    for (i = 0; i < cat->n; i++)
        cat->ents[i].mark = M_WHITE;
    order = NULL;
    no = 0;
    for (i = 0; i < nnames; i++) {
        ent = catalog_find(cat, names[i]);
        if (ent == NULL) {
            warnx2("package %s not in catalog", names[i]);
            if (order != NULL)
                free((char *)order);
            return EX_DEPS;
        }
        if (resolve_visit(cat, ent, &order, &no) != 0) {
            if (order != NULL)
                free((char *)order);
            return EX_DEPS;
        }
    }
    /* amix-base onto a system that is not a 1.1 install (0.3.16) */
    if (amixbase_refuse(cf, cat, order, no, names, nnames) != EX_OK) {
        if (order != NULL)
            free((char *)order);
        return EX_DEPS;
    }

    /* Decide what actually gets pkgadd'ed.  Three rules, all learned
     * the hard way on the metal (A4000D/68LC060, 2026-09-16):
     *
     *  - -f APPLIES TO THE NAMED PACKAGES ONLY.  It used to force a
     *    re-pkgadd of the whole dependency closure, so `apkg -f install
     *    apkg` re-installed the 2.3 MB APKGENG engine as well and took
     *    >4 minutes on a 68LC060 before it even reached the package the
     *    operator asked for.  A dependency is still installed when it is
     *    MISSING -- that is what makes the closure a closure -- but an
     *    already-satisfied one is left alone.
     *
     *  - AN INSTALLED PACKAGE WITH A NEWER CATALOG VERSION IS NOT A
     *    "skip".  Reporting "already installed" there is a lie of
     *    omission, and letting it fall through to pkgadd is worse: the
     *    default admin file says instance=quit, so pkgadd stops with
     *    "Unable to determine whether to overwrite an existing package
     *    instance".  Named -> refuse and point at the upgrade verb.
     *    Dependency -> say so and carry on; upgrading a dep behind the
     *    operator's back is not this verb's job.
     *
     *  - An installed version NEWER than the catalog's is reported, not
     *    silently reinstalled.
     *
     * Kernel-space packages follow the same rules; their installed
     * version is their record's.
     */
    /* the floors (0.3.14): an installed dependency below one is
     * upgraded, before the package that needs it */
    lay = (int *)xmalloc((unsigned)((no > 0 ? no : 1) * sizeof(int)));
    up = (int *)xmalloc((unsigned)((no > 0 ? no : 1) * sizeof(int)));
    by = (struct pkgent **)xmalloc(
        (unsigned)((no > 0 ? no : 1) * sizeof(struct pkgent *)));
    min = (const char **)xmalloc(
        (unsigned)((no > 0 ? no : 1) * sizeof(char *)));
    for (i = 0; i < no; i++)
        lay[i] = ent_partial(cf, order[i]) ||
                 !ent_installed(cf, order[i], iver, sizeof(iver)) ||
                 (opt_force && is_named(names, nnames, order[i]));
    rc = install_floors(cf, cat, order, no, lay, up, by, min);
    free((char *)lay);
    if (rc != EX_OK) {
        warnx2("nothing was changed");
        free((char *)up);
        free((char *)by);
        free((char *)min);
        if (order != NULL)
            free((char *)order);
        return rc;
    }

    todo = (struct pkgent **)xmalloc(
        (unsigned)((no > 0 ? no : 1) * sizeof(struct pkgent *)));
    ow = (int *)xmalloc((unsigned)((no > 0 ? no : 1) * sizeof(int)));
    nt = 0;
    for (i = 0; i < no; i++) {
        ent = order[i];
        named = is_named(names, nnames, ent);
        if (up[i]) {
            (void)ent_installed(cf, ent, iver, sizeof(iver));
            printf("upgrading %s %s -> %s (%s %s needs %s or newer)\n",
                   ent->name, disp_ver(iver), ent->version, by[i]->name,
                   by[i]->version, min[i]);
            todo[nt] = ent;
            ow[nt] = 1;
            nt++;
            continue;
        }
        if (ent_partial(cf, ent)) {
            /* an install cut short: lay the package again, over the
             * instance the engine left */
            printf("%s is partially installed (an install was cut short); "
                   "installing %s again\n", ent->name, ent->version);
            todo[nt] = ent;
            ow[nt] = 1;
            nt++;
            continue;
        }
        if (!ent_installed(cf, ent, iver, sizeof(iver))) {
            todo[nt] = ent;
            ow[nt] = 0;
            nt++;
            continue;
        }
        cmp = apkg_vercmp(ent->version, iver);
        if (named && opt_force) {
            /* deliberate reinstall/replacement of what was asked for.
             * Always instance=overwrite, the same version too: under
             * instance=quit pkgadd quits on ANY installed instance
             * (pkginstall/getinst.c), before its same-version path
             * (0.3.6) */
            todo[nt] = ent;
            ow[nt] = 1;
            nt++;
            continue;
        }
        if (cmp == 0) {
            printf("%s-%s already installed, skipping (use -f to reinstall)\n",
                   ent->name, ent->version);
        } else if (cmp > 0) {
            if (named) {
                warnx2("%s %s is installed and the catalog has %s",
                       ent->name, disp_ver(iver), ent->version);
                warnx2("use 'apkg upgrade %s' to update it, "
                       "or -f to force a reinstall", ent->name);
                free((char *)up);
                free((char *)by);
                free((char *)min);
                free((char *)order);
                free((char *)todo);
                free((char *)ow);
                return EX_USAGE;
            }
            printf("%s %s installed, catalog has %s "
                   "(dependency satisfied; 'apkg upgrade %s' to update it)\n",
                   ent->name, disp_ver(iver), ent->version, ent->name);
        } else {
            printf("%s %s installed is newer than the catalog's %s, "
                   "skipping\n", ent->name, disp_ver(iver), ent->version);
        }
    }
    free((char *)up);
    free((char *)by);
    free((char *)min);
    if (order != NULL)
        free((char *)order);
    if (nt == 0) {
        printf("nothing to do\n");
        free((char *)todo);
        free((char *)ow);
        return EX_OK;
    }

    /* one transaction at a time on a target; then the plan of one kernel
     * package per line and the kernel-space pre-flight, before anything
     * is fetched */
    kspace_floor(cf, cat, &todo, &ow, &nt);
    rep = NULL;
    nrep = 0;
    rc = txn_refuse_if_pending(cf) != 0 ? EX_USAGE :
         kspace_foreign(cf, todo, nt);
    if (rc == EX_OK)
        rc = holds_lay(cf, todo, nt);
    if (rc == EX_OK)
        rc = kspace_replaces(cf, todo, nt, &rep, &nrep);
    if (rc == EX_OK)
        rc = kspace_loader(cf, cat, &todo, &ow, &nt);
    if (rc == EX_OK)
        rc = kspace_preflight(cf, cat, todo, nt, 0);
    if (rc == EX_OK)
        rc = medium_check(cf, todo, nt);    /* 0.3.17: CD on /cdrom */
    if (rc != EX_OK) {
        warnx2("nothing was changed");
        if (rep != NULL)
            free((char *)rep);
        free((char *)todo);
        free((char *)ow);
        return rc;
    }
    announce_kspace(count_kspace(todo, nt));

    pkgadd = conf_pkgcmd(cf, 0);
    if (pkgadd == NULL) {
        if (rep != NULL)
            free((char *)rep);
        free((char *)todo);
        free((char *)ow);
        return EX_USAGE;
    }
    if (src_open(cf->repo, &src) != 0) {
        free(pkgadd);
        if (rep != NULL)
            free((char *)rep);
        free((char *)todo);
        free((char *)ow);
        return EX_USAGE;
    }
    http_opts_from_conf(&src.http, cf);

    /* phase 1: stage + verify EVERYTHING before touching the system,
     * so a bad source cannot leave a half-installed chain */
    files = (char **)xmalloc((unsigned)(nt * sizeof(char *)));
    insts = (char **)xmalloc((unsigned)(nt * sizeof(char *)));
    for (i = 0; i < nt; i++) {
        rc = src_stage(&src, todo[i], cf->cachedir, &staged, &eph);
        if (rc == EX_OK && todo[i]->kspace &&
            kspace_inst(todo[i], staged, inst, sizeof(inst)) != 0) {
            free(staged);
            rc = EX_VERIFY;
        }
        if (rc == EX_OK &&
            (rc = fs_check(cf, todo[i]->name, staged)) != EX_OK)
            free(staged);           /* the filesystem it needs (fsreq.c) */
        if (rc != EX_OK) {
            free_strv(files, i);
            free_strv(insts, i);
            if (rep != NULL)
                free((char *)rep);
            free((char *)todo);
            free((char *)ow);
            free(pkgadd);
            src_close(&src);
            return rc;
        }
        note("staged %s%s", staged, eph ? "" : " (in place)");
        files[i] = staged;
        insts[i] = xstrdup(todo[i]->kspace ? inst : todo[i]->pkginst);
        /* kernel space is installed by its record: files a bare pkgadd
         * laid leave an engine instance and no record, and only
         * instance=overwrite replaces that instance (0.3.6) */
        if (todo[i]->kspace && !ow[i] &&
            installed_version(cf, inst, iver, sizeof(iver)))
            ow[i] = 1;
    }

    /* phase 2: journal, the pkgrm of the other kernel package of a line,
     * pkgadd in dependency order (stop on the first failure), then the
     * trigger when kernel space changed */
    rc = commit_txn(cf, &src, "install", todo, ow, files, insts, nt,
                    pkgadd, rep, nrep);

    free_strv(files, nt);
    free_strv(insts, nt);
    if (rep != NULL)
        free((char *)rep);
    free((char *)todo);
    free((char *)ow);
    free(pkgadd);
    src_close(&src);
    return rc;
}

/* upgrade: ONE pkgadd, over the installed instance.  No pkgrm.
 *
 * It used to be pkgrm-then-pkgadd, and on the metal (2026-09-16,
 * real A4000D/68LC060) `apkg upgrade apkg` BRICKED apkg
 * with exactly that sequence: the pkgrm succeeded (the running apkg
 * kept executing on its old inode) and took /var/apkg/admin with it,
 * because the APKG package OWNS that file; the follow-on pkgadd then
 * died with "unable to open admin file </var/apkg/admin>", leaving the
 * box with no apkg at all and no way to fetch one.
 *
 * Two independent changes remove that class of failure:
 *
 *   1. conf_adminfile() materialises the admin file immediately before
 *      every engine call, so no engine step can ever be starved of it.
 *   2. There is no pkgrm here any more.  pkgadd with instance=overwrite
 *      replaces the installed instance in one step, which is what the
 *      SVR4 engine is for (pkginstall/getinst.c:153).  Nothing is
 *      removed before the replacement exists, so EVERY failure path --
 *      fetch, md5, staging, pkgadd itself -- leaves the currently
 *      installed package in place and working.
 *
 * That also answers the "can pkgadd replace the RUNNING apkg binary?"
 * question the way SVR4 always could: the old inode stays alive for the
 * running process while the directory entry is replaced.
 */
/* the place of a package in an upgrade: the package tools first (0.3.12:
 * the engine, apkg, kbootset; 0.3.5 had kbootset alone), the other
 * ordinary packages, the loader, the modules, the kernel last.  The
 * generation is built once, after all of them; the order decides what a
 * failure midway leaves (the journal, 'apkg recover'). */
#define RANK_TOOLS 1            /* ranks 0..1: the tools that install
                                 * packages, upgraded before the re-exec;
                                 * kbootset leads the rest, so the
                                 * generation is built once, at the end */
static int set_rank(const struct pkgent *e)
{
    if (!e->kspace) {
        if (strcmp(e->name, APKGENG_PKG) == 0)
            return 0;
        if (strcmp(e->name, APKG_PKG) == 0)
            return 1;
        return strcmp(e->name, KBOOTSET_PKG) == 0 ? 2 : 3;
    }
    if (strcmp(e->role, "loader") == 0)
        return 4;
    if (strcmp(e->role, "module") == 0)
        return 5;
    return 6;
}

/* After an upgrade of the package tools that took apkg itself, run the
 * new apkg with this call's arguments for the rest; it finds the tools
 * up to date.  It must answer `apkg version` first; when it cannot, this
 * returns and the running apkg does the rest. */
static void reexec_self(const struct conf *cf)
{
    static char envset[] = APKG_REEXEC_ENV "=1";
    char *argv[3];
    char line[128];
    int fd[2];
    int pid;
    int st;
    int n;
    int got;

    line[0] = '\0';
    got = 0;
    fflush(stdout);
    fflush(stderr);
    if (access(cf->self, X_OK) == 0 && pipe(fd) == 0) {
        pid = fork();
        if (pid == 0) {
            (void)close(fd[0]);
            (void)dup2(fd[1], 1);
            (void)close(fd[1]);
            argv[0] = cf->self;
            argv[1] = (char *)"version";
            argv[2] = NULL;
            execv(argv[0], argv);
            _exit(127);
        }
        (void)close(fd[1]);
        if (pid > 0) {
            while (got < (int)sizeof(line) - 1 &&
                   (n = (int)read(fd[0], line + got,
                                  (unsigned)(sizeof(line) - 1 - got))) > 0)
                got += n;
            line[got] = '\0';
            if (waitpid(pid, &st, 0) < 0 || !WIFEXITED(st) ||
                WEXITSTATUS(st) != 0)
                got = 0;
        }
        (void)close(fd[0]);
    }
    if (got < 6 || strncmp(line, "apkg ", 5) != 0) {
        warnx2("the new apkg %s does not run; this apkg (%s) does the "
               "rest", cf->self, APKG_VERSION);
        return;
    }
    line[strcspn(line, "\n")] = '\0';
    printf("the package tools are upgraded; %s does the rest\n", line);
    fflush(stdout);
    (void)putenv(envset);
    execv(cf->self, apkg_argv);
    warnx2("cannot run %s; this apkg (%s) does the rest", cf->self,
           APKG_VERSION);
}

/* stable: insertion sort by rank, todo[] and ow[] together */
static void order_set(struct pkgent **todo, int *ow, int nt)
{
    struct pkgent *e;
    int o;
    int i, j;

    for (i = 1; i < nt; i++) {
        e = todo[i];
        o = ow[i];
        for (j = i; j > 0 && set_rank(todo[j - 1]) > set_rank(e); j--) {
            todo[j] = todo[j - 1];
            ow[j] = ow[j - 1];
        }
        todo[j] = e;
        ow[j] = o;
    }
}

int cmd_upgrade(const struct conf *cf, struct catalog *cat,
                char **names, int nnames);

/* set for the one cmd_upgrade call upgrade_all makes */
static int upgrading_all = 0;
/* an entry was left out because this apkg is too old for it: when apkg
 * itself is upgraded, the new one is run for the rest even if nothing
 * else follows, so it takes that entry in the same call */
static int reexec_wanted = 0;

/* the partial packages (an install cut short) the catalog cannot repair:
 * named, with the way out */
static void warn_partial_elsewhere(const struct conf *cf,
                                   struct catalog *cat)
{
    DIR *d;
    struct dirent *de;
    const char *name;
    char *sav;
    int i;

    d = opendir(cf->sadmpkg);
    if (d == NULL)
        return;
    while ((de = readdir(d)) != NULL) {
        name = de->d_name;
        if (strncmp(name, ".save.", 6) == 0)
            name += 6;          /* an update cut short (pkg_partial) */
        else if (name[0] == '.')
            continue;
        if (pkg_partial(cf, name) != 1)
            continue;
        if (name != de->d_name) {
            /* named once: by its .save. entry only when there is no
             * record directory to be named by */
            sav = cat3(cf->sadmpkg, "/", name);
            i = file_exists(sav);
            free(sav);
            if (i)
                continue;
        }
        for (i = 0; i < cat->n; i++)
            if (strcmp(cat->ents[i].pkginst, name) == 0)
                break;
        if (i == cat->n)
            warnx2("%s is partially installed and not in the catalog: "
                   "pkgadd it again from its package file", name);
    }
    closedir(d);
}

/* a no-name upgrade refused for its kernel space: the userland packages
 * and the loader in it have no part in that, and go when named (the
 * loader serves both lines and has no kabi, C2-2 v3 §1.1); the kernels
 * and modules wait for the set, and are named as left out */
static void hint_by_name(struct pkgent **todo, int nt)
{
    char *line;
    char *out;
    char *next;
    int i;

    line = xstrdup("");
    out = xstrdup("");
    for (i = 0; i < nt; i++) {
        if (todo[i]->kspace && strcmp(todo[i]->role, "loader") != 0) {
            next = cat3(out, " ", todo[i]->name);
            free(out);
            out = next;
            continue;
        }
        next = cat3(line, " ", todo[i]->name);
        free(line);
        line = next;
    }
    if (line[0] != '\0')
        warnx2("these have no part in that and can go by name: apkg upgrade%s",
               line);
    if (line[0] != '\0' && out[0] != '\0')
        warnx2("left out: the kernel set refused above:%s", out);
    free(line);
    free(out);
}

/* `apkg upgrade` with no names: every installed package the catalog has a
 * newer version of, one transaction (a refused entry is left out, and named) */
static int upgrade_all(const struct conf *cf, struct catalog *cat)
{
    char **names;
    char iver[128];
    struct pkgent *e;
    int n;
    int nleft;
    int i;
    int rc;

    names = (char **)xmalloc((unsigned)((cat->n + 1) * sizeof(char *)));
    n = 0;
    nleft = 0;
    for (i = 0; i < cat->n; i++) {
        e = &cat->ents[i];
        if (!ent_partial(cf, e) &&
            (!ent_installed(cf, e, iver, sizeof(iver)) ||
             apkg_vercmp(e->version, iver) <= 0))
            continue;
        if (e->refused != NULL) {
            warnx2("%s %s is left out: the catalog entry is refused: %s",
                   e->name, e->version, e->refused);
            catalog_hint(e);
            if (e->toonew)
                reexec_wanted = 1;
            nleft++;
            continue;
        }
        names[n++] = e->name;
    }
    warn_partial_elsewhere(cf, cat);
    if (n == 0) {
        printf(nleft > 0 ? "no other installed package has a newer version\n"
                         : "every installed package is up to date\n");
        free((char *)names);
        return EX_OK;
    }
    upgrading_all = 1;
    rc = cmd_upgrade(cf, cat, names, n);
    upgrading_all = 0;
    free((char *)names);
    return rc;
}

int cmd_upgrade(const struct conf *cf, struct catalog *cat,
                char **names, int nnames)
{
    struct source src;
    struct pkgent *ent;
    struct pkgent **todo;
    int *ow;
    char **files;
    char **insts;
    struct kreplace *rep;
    char iver[128];
    char inst[64];
    char *pkgadd;
    char *staged;
    int eph;
    int nt;
    int nrep;
    int i, j;
    int nk;
    int ntools;
    int self;
    int nleft;
    int first;
    int rc;

    /* Several names, ONE transaction (one journal, one kbootset build +
     * commit): kernel/dlm's stage-2 exit test upgrades a kernel,
     * the loader and kbootset together, and one name per call meant one
     * generation per package.  Every name is checked before anything is
     * fetched: one that is not in the catalog (exit 5) or not installed
     * (exit 1) refuses the whole call; one already up to date is
     * reported and left out.  A dependency the system does not have is
     * installed with the package that needs it (0.3.31, upgrade_newdeps);
     * an installed one moves only for a floor; a kernel brings its set
     * (kspace_expand: the modules of its line, the loader, kbootset).  No
     * names: every installed package the catalog has a newer version of
     * (0.3.5). */
    amixbase_note(cf, cat);
    for (i = 0; i < cat->n; i++) {
        cat->ents[i].mark = M_WHITE;
        cat->ents[i].needby = NULL;
    }
    if (nnames == 0)
        return upgrade_all(cf, cat);
    todo = (struct pkgent **)xmalloc(
        (unsigned)(nnames * sizeof(struct pkgent *)));
    ow = (int *)xmalloc((unsigned)(nnames * sizeof(int)));
    nt = 0;
    rc = EX_OK;
    for (i = 0; i < nnames && rc == EX_OK; i++) {
        ent = catalog_find(cat, names[i]);
        if (ent == NULL) {
            warnx2("package %s not in catalog", names[i]);
            rc = EX_DEPS;
            break;
        }
        for (j = 0; j < nt; j++)
            if (todo[j] == ent)
                break;
        if (j < nt)
            continue;                         /* named twice */
        if (ent_partial(cf, ent)) {
            printf("%s is partially installed (an install was cut short); "
                   "installing %s again\n", names[i], ent->version);
        } else if (!ent_installed(cf, ent, iver, sizeof(iver))) {
            warnx2("%s is not installed; use 'apkg install %s'",
                   names[i], names[i]);
            rc = EX_USAGE;
            break;
        } else if (apkg_vercmp(ent->version, iver) <= 0) {
            printf("%s is up to date (installed %s, catalog %s)\n",
                   names[i], disp_ver(iver), ent->version);
            continue;
        } else {
            printf("upgrading %s %s -> %s\n", names[i], disp_ver(iver),
                   ent->version);
        }
        todo[nt] = ent;
        ow[nt] = 1;
        nt++;
    }
    if (rc != EX_OK || nt == 0) {
        if (rc != EX_OK && nnames > 1)
            warnx2("nothing was upgraded");
        free((char *)todo);
        free((char *)ow);
        return rc;
    }
    /* the dependencies the new versions add, and the floors, until
     * neither brings more: what a floor brings is looked at too */
    nleft = 0;
    first = 0;
    for (;;) {
        if (upgrade_newdeps(cf, cat, &todo, &ow, &nt, first, first == 0,
                            &nleft) != EX_OK ||
            (nt > 0 && (first = nt,
                        upgrade_floors(cf, cat, &todo, &ow, &nt)) != EX_OK)) {
            warnx2("nothing was upgraded");
            free((char *)todo);
            free((char *)ow);
            return EX_DEPS;
        }
        if (nt == 0 || nt == first)
            break;
    }
    if (nt == 0) {
        warnx2("nothing was upgraded");
        free((char *)todo);
        free((char *)ow);
        return EX_DEPS;
    }
    kspace_expand(cf, cat, &todo, &ow, &nt);
    kspace_floor(cf, cat, &todo, &ow, &nt);
    /* 0.3.26: the floors of what the kernel brought (a !deps= row) */
    if (upgrade_floors(cf, cat, &todo, &ow, &nt) != EX_OK) {
        warnx2("nothing was upgraded");
        free((char *)todo);
        free((char *)ow);
        return EX_DEPS;
    }
    order_deps(cat, todo, ow, nt);
    order_set(todo, ow, nt);
    /* an upgrade keeps its pkginst, so it replaces no other kernel
     * package; kspace_replaces() still refuses a line with two kernel
     * records (C2-2 v5 §2.1) */
    rep = NULL;
    nrep = 0;
    rc = txn_refuse_if_pending(cf) != 0 ? EX_USAGE :
         kspace_foreign(cf, todo, nt);
    if (rc == EX_OK && (rc = holds_lay(cf, todo, nt)) != EX_OK)
        warnx2("nothing was changed");
    if (rc == EX_OK)
        rc = kspace_replaces(cf, todo, nt, &rep, &nrep);
    if (rc == EX_OK) {
        rc = kspace_loader(cf, cat, &todo, &ow, &nt);
        order_set(todo, ow, nt);    /* a loader it added goes first */
    }
    if (rc == EX_OK) {
        rc = kspace_preflight(cf, cat, todo, nt, upgrading_all);
        if (rc != EX_OK && upgrading_all) {
            warnx2("nothing was changed");
            hint_by_name(todo, nt);
        } else if (rc != EX_OK) {
            warnx2("nothing was changed");
        }
    }
    if (rc == EX_OK && (rc = medium_check(cf, todo, nt)) != EX_OK)
        warnx2("nothing was changed");      /* 0.3.17: CD on /cdrom */
    if (rc != EX_OK) {
        if (rep != NULL)
            free((char *)rep);
        free((char *)todo);
        free((char *)ow);
        return rc;
    }
    nk = 0;
    for (i = 0; i < nt; i++)
        nk += todo[i]->kspace;
    announce_kspace(nk);

    pkgadd = conf_pkgcmd(cf, 0);
    if (pkgadd == NULL || src_open(cf->repo, &src) != 0) {
        if (pkgadd != NULL)
            free(pkgadd);
        if (rep != NULL)
            free((char *)rep);
        free((char *)todo);
        free((char *)ow);
        return EX_USAGE;
    }
    http_opts_from_conf(&src.http, cf);

    /* fetch + verify EVERY package BEFORE anything touches the system: a
     * bad source must cost nothing but a failed exit */
    files = (char **)xmalloc((unsigned)(nt * sizeof(char *)));
    insts = (char **)xmalloc((unsigned)(nt * sizeof(char *)));
    for (i = 0; i < nt; i++) {
        rc = src_stage(&src, todo[i], cf->cachedir, &staged, &eph);
        if (rc == EX_OK && todo[i]->kspace &&
            kspace_inst(todo[i], staged, inst, sizeof(inst)) != 0) {
            free(staged);
            rc = EX_VERIFY;
        }
        if (rc == EX_OK &&
            (rc = fs_check(cf, todo[i]->name, staged)) != EX_OK)
            free(staged);           /* the filesystem it needs (fsreq.c) */
        if (rc != EX_OK) {
            if (todo[i]->needby != NULL)
                warnx2("%s not fetched (new, needed by %s)", todo[i]->name,
                       todo[i]->needby->name);
            else {
                (void)ent_installed(cf, todo[i], iver, sizeof(iver));
                warnx2("%s not fetched; the installed %s %s is untouched",
                       todo[i]->name, todo[i]->name, disp_ver(iver));
            }
            if (nt > 1)
                warnx2("nothing was upgraded");
            free_strv(files, i);
            free_strv(insts, i);
            if (rep != NULL)
                free((char *)rep);
            free((char *)todo);
            free((char *)ow);
            free(pkgadd);
            src_close(&src);
            return rc;
        }
        note("staged %s%s", staged, eph ? "" : " (in place)");
        files[i] = staged;
        insts[i] = xstrdup(todo[i]->kspace ? inst : todo[i]->pkginst);
    }

    /* the engine and apkg in a transaction of their own when apkg itself
     * is among them and other packages follow: the new apkg does the rest
     * (kbootset first) */
    ntools = 0;
    self = 0;
    for (i = 0; i < nt; i++)
        if (set_rank(todo[i]) <= RANK_TOOLS) {
            ntools++;
            if (strcmp(todo[i]->name, APKG_PKG) == 0)
                self = 1;
        }
    if (self && (ntools < nt || reexec_wanted) && !opt_dryrun &&
        getenv(APKG_REEXEC_ENV) == NULL &&
        (cf->target[0] == '\0' || cf->self_set)) {
        rc = commit_txn(cf, &src, "upgrade", todo, ow, files, insts, ntools,
                        pkgadd, NULL, 0);
        if (rc == EX_OK) {
            reexec_self(cf);
            if (nt > ntools)
                rc = commit_txn(cf, &src, "upgrade", todo + ntools,
                                ow + ntools, files + ntools, insts + ntools,
                                nt - ntools, pkgadd, rep, nrep);
        } else {
            warnx2("the package tools were not all upgraded; nothing else "
                   "was");
        }
    } else {
        rc = commit_txn(cf, &src, "upgrade", todo, ow, files, insts, nt,
                        pkgadd, rep, nrep);
    }
    /* a package left out for a dependency it cannot have: the call did
     * not do all it was asked */
    if (rc == EX_OK && nleft > 0)
        rc = EX_DEPS;
    free_strv(files, nt);
    free_strv(insts, nt);
    if (rep != NULL)
        free((char *)rep);
    free((char *)todo);
    free((char *)ow);
    free(pkgadd);
    src_close(&src);
    return rc;
}

/* ---------------- what installed packages depend on (0.3.34) ----------
 *
 * remove (and purge) refuses a package that an installed package depends
 * on: it names those packages, and nothing is removed.  Removing the
 * package together with every package that needs it, in one call, goes
 * through, and --force-depends removes it anyway, naming what is left
 * without it.  An upgrade lays the new version over the installed one
 * (no pkgrm), so it is not affected.  A kernel-space package that needs
 * it is kspace_holds' (its record's deps line); this is for the userland
 * ones.
 *
 * What an installed userland package depends on is read on the target
 * itself, so a remove works offline and goes by what was installed, not
 * by what the repository serves today:
 *  1. its deps record, <root>/var/apkg/deps/<pkginst>, when the record's
 *     version is the installed one: lines "name", "version" and "deps"
 *     (the catalog entry's deps field as laid, "a>=1,b", "-" for none),
 *     written after each good pkgadd by apkg 0.3.34 and later, deleted
 *     with the package;
 *  2. else, for a package installed before such records, the local
 *     catalog's entry for its pkginst at the installed version (the file
 *     the last `apkg update` fetched: no network);
 *  3. else the APKG_DEPS of its installed pkginfo, when it has one (what
 *     the package itself declares; a deps.conf line wins over it in the
 *     catalog, so it comes after the catalog's entry);
 *  4. else the catalog's entry of another version, then a record of
 *     another version (a pkgadd done outside apkg);
 *  5. else nothing is known, and the package counts as needing nothing.
 * A dependency names a catalog name; the package removed answers to the
 * name given, its record's name, its catalog entry's name, its pkginst
 * and that in lower case (gen-catalog's default name: an older package
 * removed offline by its pkginst).  A floor ("x>=1.2") does not matter
 * to a remove: a package that needs any version of it loses it.  Another
 * installed instance of the same package (pkginst x.2 beside x) that
 * stays still provides it.
 */

#define UD_CAP 1024

struct udrec {
    char name[128];
    char version[128];
    char deps[UD_CAP];
};

static void ud_copy(char *dst, unsigned cap, const char *v)
{
    unsigned n;

    n = (unsigned)strlen(v);
    while (n > 0 && (v[n - 1] == '\n' || v[n - 1] == '\r' ||
                     v[n - 1] == ' ' || v[n - 1] == '\t'))
        n--;
    if (n >= cap)
        n = cap - 1;
    memcpy(dst, v, n);
    dst[n] = '\0';
}

/* a pkginst's record: 0 when it has its three lines, -1 otherwise */
static int ud_read(const struct conf *cf, const char *pkginst,
                   struct udrec *r)
{
    char *path;
    FILE *fp;
    char line[UD_CAP + 32];
    int got;

    memset((char *)r, 0, sizeof(*r));
    if (strchr(pkginst, '/') != NULL)
        return -1;
    path = cat3(cf->depsdir, "/", pkginst);
    fp = fopen(path, "r");
    free(path);
    if (fp == NULL)
        return -1;
    got = 0;
    while (fgets(line, (int)sizeof(line), fp) != NULL) {
        if (strncmp(line, "name ", 5) == 0) {
            ud_copy(r->name, sizeof(r->name), line + 5);
            got |= 1;
        } else if (strncmp(line, "version ", 8) == 0) {
            ud_copy(r->version, sizeof(r->version), line + 8);
            got |= 2;
        } else if (strncmp(line, "deps ", 5) == 0) {
            ud_copy(r->deps, sizeof(r->deps), line + 5);
            got |= 4;
        }
    }
    fclose(fp);
    return got == 7 && r->name[0] != '\0' && r->deps[0] != '\0' ? 0 : -1;
}

/* after a good pkgadd of a userland package: what it was laid with */
static void udeps_write(const struct conf *cf, const char *pkginst,
                        const char *name, const char *version,
                        const char *deps)
{
    char *path;
    char *tmp;
    FILE *fp;
    int bad;

    if (opt_dryrun || strchr(pkginst, '/') != NULL)
        return;
    if (mkpath(cf->depsdir) != 0) {
        warnx2("cannot create %s: apkg remove goes by the catalog for %s",
               cf->depsdir, pkginst);
        return;
    }
    path = cat3(cf->depsdir, "/", pkginst);
    tmp = cat2(cf->depsdir, "/.new");
    bad = 1;
    fp = fopen(tmp, "w");
    if (fp != NULL) {
        fprintf(fp, "name %s\nversion %s\ndeps %s\n", name, version,
                deps[0] != '\0' ? deps : "-");
        bad = sync_stream(fp, tmp) != 0;
        if (fclose(fp) != 0)
            bad = 1;
        if (!bad)
            bad = rename_synced(tmp, path) != 0;
        if (bad)
            unlink(tmp);
    }
    if (bad)
        warnx2("cannot write %s: apkg remove goes by the catalog for %s",
               path, pkginst);
    free(tmp);
    free(path);
}

/* after a good pkgrm of a userland package */
static void udeps_drop(const struct conf *cf, const char *pkginst)
{
    char *path;

    if (opt_dryrun || strchr(pkginst, '/') != NULL)
        return;
    path = cat3(cf->depsdir, "/", pkginst);
    if (file_exists(path) && unlink(path) != 0)
        warnx2("cannot remove %s", path);
    free(path);
}

/* "x.2" -> "x": the package an instance is of */
static void ud_base(const char *pkginst, char *buf, unsigned cap)
{
    const char *dot;
    unsigned n;

    dot = strchr(pkginst, '.');
    n = dot != NULL ? (unsigned)(dot - pkginst) : (unsigned)strlen(pkginst);
    if (n >= cap)
        n = cap - 1;
    memcpy(buf, pkginst, n);
    buf[n] = '\0';
}

/* the local catalog's entry of an installed pkginst (or its base) */
static struct pkgent *ud_catent(struct catalog *cat, const char *pkginst)
{
    char base[256];
    int i;

    if (cat == NULL)
        return NULL;
    ud_base(pkginst, base, sizeof(base));
    for (i = 0; i < cat->n; i++)
        if (strcmp(cat->ents[i].pkginst, pkginst) == 0)
            return &cat->ents[i];
    for (i = 0; i < cat->n; i++)
        if (strcmp(cat->ents[i].pkginst, base) == 0)
            return &cat->ents[i];
    return NULL;
}

/* what an installed userland package depends on (the order above): 1
 * with *who its name and deps the field, 0 when nothing is known or the
 * package is kernel space */
static int ud_deps(const struct conf *cf, struct catalog *cat,
                   const char *pkginst, const char *iver, char *who,
                   unsigned whocap, char *deps, unsigned depscap)
{
    struct udrec r;
    struct pkgent *e;
    char own[UD_CAP];
    char *f;
    int rec;
    int i;
    int j;

    rec = ud_read(cf, pkginst, &r) == 0;
    if (rec && strcmp(r.version, iver) == 0) {
        ud_copy(who, whocap, r.name);
        ud_copy(deps, depscap, r.deps);
        return 1;
    }
    e = ud_catent(cat, pkginst);
    if (e != NULL && e->kspace)
        return 0;
    if (e != NULL && strcmp(e->version, iver) == 0) {
        ud_copy(who, whocap, e->name);
        f = deps_field(e);
        ud_copy(deps, depscap, f);
        free(f);
        return 1;
    }
    /* gen-catalog's form: commas, blanks around words, "none"; an empty
     * value is no parameter (installed_param says 1 for any pkginfo) */
    if (!installed_param(cf, pkginst, "APKG_DEPS", own, sizeof(own)))
        own[0] = '\0';
    for (i = j = 0; own[i] != '\0'; i++)
        if (own[i] != ' ' && own[i] != '\t')
            own[j++] = own[i];
    own[j] = '\0';
    if (own[0] != '\0') {
        if (strcmp(own, "none") == 0)
            strcpy(own, "-");
        ud_copy(who, whocap, e != NULL ? e->name : pkginst);
        ud_copy(deps, depscap, own);
        return 1;
    }
    if (e != NULL) {
        ud_copy(who, whocap, e->name);
        f = deps_field(e);
        ud_copy(deps, depscap, f);
        free(f);
        return 1;
    }
    if (rec) {
        ud_copy(who, whocap, r.name);
        ud_copy(deps, depscap, r.deps);
        return 1;
    }
    return 0;
}

/* the word of deps that names one of names[] ("openssl>=3.5.10-2.s"),
 * copied to tok: 1, else 0 */
static int ud_match(const char *deps, char **names, int nn, char *tok,
                    unsigned cap)
{
    const char *p;
    const char *end;
    const char *op;
    unsigned len;
    int k;

    if (strcmp(deps, "-") == 0)
        return 0;
    for (p = deps; *p != '\0'; p = *end != '\0' ? end + 1 : end) {
        end = strchr(p, ',');
        if (end == NULL)
            end = p + strlen(p);
        op = strstr(p, ">=");
        len = op != NULL && op < end ? (unsigned)(op - p)
                                     : (unsigned)(end - p);
        for (k = 0; k < nn; k++)
            if (names[k] != NULL && strlen(names[k]) == len &&
                strncmp(p, names[k], len) == 0) {
                len = (unsigned)(end - p);
                if (len >= cap)
                    len = cap - 1;
                memcpy(tok, p, len);
                tok[len] = '\0';
                return 1;
            }
    }
    return 0;
}

/* an installed kernel-space package: its record is named by its pkginst
 * (kspace.c), and kspace_holds reads what it needs from there */
static int ud_kspace(const struct conf *cf, const char *pkginst)
{
    char *path;
    int ks;

    path = cat3(cf->kpkgdir, "/", pkginst);
    ks = file_exists(path);
    free(path);
    return ks;
}

static int ud_strcmp(const void *a, const void *b)
{
    return strcmp(*(char * const *)a, *(char * const *)b);
}

/* the installed pkginsts, sorted (so the messages come in one order) */
static char **ud_installed(const struct conf *cf, int *n)
{
    DIR *d;
    struct dirent *de;
    char **v;
    int cap;

    *n = 0;
    cap = 16;
    v = (char **)xmalloc((unsigned)(cap * sizeof(char *)));
    d = opendir(cf->sadmpkg);
    if (d == NULL)
        return v;
    while ((de = readdir(d)) != NULL) {
        if (de->d_name[0] == '.')
            continue;
        if (*n == cap) {
            cap *= 2;
            v = (char **)xrealloc((char *)v,
                                  (unsigned)(cap * sizeof(char *)));
        }
        v[(*n)++] = xstrdup(de->d_name);
    }
    closedir(d);
    qsort((char *)v, (unsigned)*n, sizeof(char *), ud_strcmp);
    return v;
}

/* one name of a remove, resolved and checked before anything is removed */
struct rmplan {
    const char *name;
    char pkginst[256];
    char key[256];      /* kernel space: the record's file (C2-2 v4 §2)  */
    int kspace;
    int forced;         /* essential, --force-remove-essential: pkgrm -E */
};

/* resolve and check one name: 0, or the EX_* of its refusal (printed).
 * A kernel-space package is known by its record -- the file named by
 * its pkginst, found by name or pkginst (C2-2 v4 §2); its pkginst is the
 * one owning its recorded files in the contents database */
static int remove_plan(const struct conf *cf, struct catalog *cat,
                       const char *name, struct rmplan *r)
{
    struct pkgent *ent;
    const char *pkginst;
    char iver[128];
    char ess[64];
    char kinst[64];

    memset((char *)r, 0, sizeof(*r));
    r->name = name;
    pkginst = name;
    ent = NULL;
    if (cat != NULL)
        ent = catalog_find(cat, name);
    r->kspace = kpkg_find(cf, name, r->key, sizeof(r->key));
    if (!r->kspace && ent != NULL && ent->kspace)
        r->kspace = kpkg_find(cf, ent->pkginst, r->key, sizeof(r->key));
    if (r->kspace) {
        if (kpkg_owner(cf, r->key, kinst, sizeof(kinst)) == 0)
            pkginst = kinst;
        else if (ent != NULL)
            pkginst = ent->pkginst;
    } else if (ent != NULL) {
        /* map catalog name -> pkginst when we have a catalog; otherwise
         * (or when the name is unknown there) treat it as a pkginst */
        pkginst = ent->pkginst;
    }
    if (strlen(pkginst) >= sizeof(r->pkginst)) {
        warnx2("%s: the pkginst is too long", name);
        return EX_USAGE;
    }
    strcpy(r->pkginst, pkginst);
    if (!installed_version(cf, pkginst, iver, sizeof(iver)) && !r->kspace) {
        warnx2("%s (pkginst %s) is not installed", name, pkginst);
        return EX_USAGE;
    }
    if (pkg_essential(cf, pkginst, ess, sizeof(ess))) {
        if (!opt_force_essential) {
            warnx2("%s (pkginst %s) is essential (%s=%s): the system may "
                   "not boot without it; not removed "
                   "(--force-remove-essential overrides)", name, pkginst,
                   APKG_ESSENTIAL_PARAM, ess);
            return EX_DEPS;
        }
        warnx2("%s (pkginst %s) is essential (%s=%s); removing it "
               "(--force-remove-essential)", name, pkginst,
               APKG_ESSENTIAL_PARAM, ess);
        r->forced = 1;
    }
    return EX_OK;
}

/* plan idx of pl[np]: the installed userland packages that need it and
 * stay (not among pl[]).  EX_OK, or EX_DEPS with each named; with
 * --force-depends EX_OK, each named as left without it */
static int udeps_holds(const struct conf *cf, struct catalog *cat,
                       const struct rmplan *pl, int np, int idx)
{
    const struct rmplan *t;
    struct pkgent *e;
    struct udrec r;
    char *names[5];
    char lower[256];
    char **inst;
    char tbase[256];
    char ibase[256];
    char iver[128];
    char who[128];
    char deps[UD_CAP];
    char tok[256];
    int ni;
    int i, j;
    int bad;
    int provided;

    t = &pl[idx];
    names[0] = (char *)t->name;
    names[1] = (char *)t->pkginst;
    names[2] = ud_read(cf, t->pkginst, &r) == 0 ? r.name : NULL;
    e = ud_catent(cat, t->pkginst);
    names[3] = e != NULL ? e->name : NULL;
    ud_base(t->pkginst, tbase, sizeof(tbase));
    /* gen-catalog's default name: the pkginst in lower case */
    for (i = 0; tbase[i] != '\0'; i++)
        lower[i] = (char)tolower((unsigned char)tbase[i]);
    lower[i] = '\0';
    names[4] = lower;
    inst = ud_installed(cf, &ni);
    bad = 0;
    /* another instance of it that stays still provides it */
    provided = 0;
    for (i = 0; i < ni && !provided; i++) {
        if (strcmp(inst[i], t->pkginst) == 0)
            continue;
        ud_base(inst[i], ibase, sizeof(ibase));
        if (strcmp(ibase, tbase) != 0 ||
            !installed_version(cf, inst[i], iver, sizeof(iver)))
            continue;
        for (j = 0; j < np; j++)
            if (strcmp(pl[j].pkginst, inst[i]) == 0)
                break;
        provided = j == np;
    }
    for (i = 0; i < ni && !provided; i++) {
        for (j = 0; j < np; j++)
            if (strcmp(pl[j].pkginst, inst[i]) == 0)
                break;
        if (j < np || !installed_version(cf, inst[i], iver, sizeof(iver)) ||
            ud_kspace(cf, inst[i]) ||
            !ud_deps(cf, cat, inst[i], iver, who, sizeof(who), deps,
                     sizeof(deps)) ||
            !ud_match(deps, names, 5, tok, sizeof(tok)))
            continue;
        if (opt_force_depends)
            warnx2("%s %s (installed) needs %s; %s is removed anyway "
                   "(--force-depends), and %s is left without it", who,
                   disp_ver(iver), tok, t->name, who);
        else
            warnx2("%s %s (installed) needs %s: %s stays", who,
                   disp_ver(iver), tok, t->name);
        bad = 1;
    }
    for (i = 0; i < ni; i++)
        free(inst[i]);
    free((char *)inst);
    if (bad && !opt_force_depends) {
        warnx2("%s (pkginst %s) is needed by the installed package(s) "
               "above: remove them in the same call, or --force-depends "
               "removes it anyway", t->name, t->pkginst);
        return EX_DEPS;
    }
    return EX_OK;
}

/* remove packages: pkgrm each, and for kernel space its record; then the
 * trigger, once (one generation without them is built and committed).
 * Several names are ONE transaction (0.3.20): every name is checked
 * before anything is removed, and one refused name -- not installed,
 * essential -- refuses the whole call, as does the compose check. */
int cmd_remove(const struct conf *cf, struct catalog *cat,
               char **names, int nnames)
{
    struct rmplan *pl;
    struct pkgent kent;
    struct txn t;
    char *pkgrm;
    int np;
    int nk;
    int first;
    int i, j;
    int r;
    int rc;

    pl = (struct rmplan *)xmalloc(
        (unsigned)((nnames > 0 ? nnames : 1) * sizeof(struct rmplan)));
    np = 0;
    nk = 0;
    first = EX_OK;
    for (i = 0; i < nnames; i++) {
        for (j = 0; j < i; j++)
            if (strcmp(names[j], names[i]) == 0)
                break;
        if (j < i)
            continue;                         /* named twice */
        /* 0.3.26: an installed kernel-space package that needs it, and
         * stays, keeps it (its record's deps line); first, so the
         * package that holds it is named whatever else refuses */
        if (kspace_holds(cf, names[i], NULL, NULL, 0, names, nnames) !=
            EX_OK) {
            if (first == EX_OK)
                first = EX_DEPS;
            continue;
        }
        r = remove_plan(cf, cat, names[i], &pl[np]);
        if (r != EX_OK) {
            if (first == EX_OK)
                first = r;
            continue;                         /* every name is checked */
        }
        for (j = 0; j < np; j++)
            if (strcmp(pl[j].pkginst, pl[np].pkginst) == 0)
                break;
        if (j < np)
            continue;                         /* two names, one package */
        nk += pl[np].kspace;
        np++;
    }
    /* 0.3.34: an installed userland package that needs one and stays */
    for (i = 0; i < np; i++)
        if ((r = udeps_holds(cf, cat, pl, np, i)) != EX_OK &&
            first == EX_OK)
            first = r;
    if (first != EX_OK) {
        if (nnames > 1 || np > 0)
            warnx2("nothing was removed");
        free((char *)pl);
        return first;
    }
    if (txn_refuse_if_pending(cf) != 0) {
        free((char *)pl);
        return EX_USAGE;
    }
    announce_kspace(nk);
    pkgrm = conf_pkgcmd(cf, 1);
    if (pkgrm == NULL) {
        free((char *)pl);
        return EX_USAGE;
    }

    txn_init(&t, "remove");
    for (i = 0; i < np; i++) {
        memset((char *)&kent, 0, sizeof(kent));
        kent.name = (char *)pl[i].name;
        kent.version = (char *)"-";
        kent.filename = (char *)"-";
        kent.kspace = pl[i].kspace;
        kent.md5 = (char *)"-";
        kent.pkginst = pl[i].key;       /* the record's file (txn_add) */
        txn_add(&t, &kent, pl[i].pkginst, "-", 0, "-");
    }
    if ((rc = compose_check(cf, &t)) != EX_OK || txn_save(cf, &t) != 0) {
        if (rc == EX_OK)
            rc = EX_USAGE;
        txn_free(&t);
        free(pkgrm);
        free((char *)pl);
        return rc;
    }

    rc = EX_OK;
    for (i = 0; i < np && rc == EX_OK; i++) {
        rc = remove_one(cf, pkgrm, pl[i].name, pl[i].pkginst,
                        pl[i].kspace ? pl[i].key : NULL, pl[i].forced);
        if (rc != EX_OK)
            break;
        t.p[i].done = 1;
        (void)txn_save(cf, &t);
        if (!opt_dryrun)
            printf("removed %s\n", pl[i].pkginst);
        conffile_prune(cf, pl[i].pkginst);
    }
    if (rc != EX_OK && np > 1)
        warnx2("%d of %d packages removed", i, np);
    rc = txn_finish(cf, &t, rc);
    txn_free(&t);
    free(pkgrm);
    free((char *)pl);
    return rc;
}

/* ---------------- recover ---------------- */

/* the staged datastream still there and still the verified bytes? */
static int staged_ok(const struct txnpkg *p)
{
    char hex[65];

    if (!file_exists(p->staged)) {
        warnx2("%s: the staged datastream %s is gone", p->name, p->staged);
        return 0;
    }
    if (p->size >= 0 && file_size(p->staged) != p->size) {
        warnx2("%s: %s changed size since it was verified", p->name,
               p->staged);
        return 0;
    }
    if (strcmp(p->hash, "-") == 0)
        return 1;
    if (p->kspace) {
        if (sha256_file(p->staged, hex) != 0 || strcmp(hex, p->hash) != 0) {
            warnx2("%s: %s no longer matches its sha256", p->name,
                   p->staged);
            return 0;
        }
    } else if (md5_file(p->staged, hex) != 0 || strcmp(hex, p->hash) != 0) {
        warnx2("%s: %s no longer matches its md5", p->name, p->staged);
        return 0;
    }
    return 1;
}

/* a pkgrm entry of the journal: a remove, or the other kernel package
 * of a line that an install replaces first (C2-2 v5 §2.1) */
static int is_rmstep(const struct txn *t, const struct txnpkg *p)
{
    return strcmp(t->verb, "remove") == 0 || strcmp(p->staged, "-") == 0;
}

/* `apkg -f recover` after a cut between the removal of the other kernel
 * package and the new pkgadd: say that the line has no kernel package */
static void warn_kernelless(const struct txn *t)
{
    const struct txnpkg *r;
    const struct txnpkg *k;
    int i, j;

    if (strcmp(t->verb, "remove") == 0)
        return;
    for (i = 0; i < t->n; i++) {
        r = &t->p[i];
        if (!r->done || strcmp(r->staged, "-") != 0 ||
            strcmp(r->role, "kernel") != 0)
            continue;
        for (j = 0; j < t->n; j++) {
            k = &t->p[j];
            if (k->done || strcmp(k->staged, "-") == 0 || !k->kspace ||
                strcmp(k->role, "kernel") != 0 ||
                strcmp(k->kline, r->kline) != 0)
                continue;
            warnx2("line %s has no kernel package now: %s was removed and "
                   "%s is not installed ('apkg install %s' installs it; "
                   "the boot store still boots its committed generation)",
                   r->kline, r->name, k->name, k->name);
        }
    }
}

/* set while recover_before_upgrade() runs cmd_recover() */
static int recover_for_upgrade = 0;

int cmd_recover(const struct conf *cf)
{
    struct txn t;
    struct txnpkg *p;
    char iver[128];
    char *addeng;
    char *rmeng;
    int remove;
    int rmstep;
    int ndone;
    int i;
    int rc;

    /* a cut engine step: the copy of the package database goes back
     * first, and APKGENG is laid again below (or by the upgrade) */
    if (opt_force)
        engstep_discard(cf);
    else if (engstep_recover(cf) < 0)
        return EX_USAGE;
    if (!txn_exists(cf)) {
        if (kspace_pending_exists(cf) && !opt_force) {
            printf("no unfinished transaction; composing the installed "
                   "kernel-space set again (the pending note)\n");
            return kspace_trigger(cf, NULL);
        }
        /* 0.3.25: a loader apkg wrote that did not complete a boot, or
         * one a stopped transaction did not write */
        if (!opt_force && kspace_has_records(cf) && loader_retry(cf)) {
            printf("no unfinished transaction; the loader is not on the "
                   "boot store yet: writing it and composing the installed "
                   "kernel-space set again\n");
            return kspace_trigger(cf, NULL);
        }
        printf("no unfinished transaction\n");
        return EX_OK;
    }
    rc = txn_load(cf, &t);
    if (rc != 0) {
        if (opt_force && !opt_dryrun) {
            warnx2("discarding the unreadable journal %s", cf->txnfile);
            txn_clear(cf);
            return EX_OK;
        }
        return EX_USAGE;
    }
    ndone = 0;
    for (i = 0; i < t.n; i++)
        ndone += t.p[i].done;
    printf("unfinished %s transaction (started %ld): %d of %d package%s "
           "done, state %s%s\n", t.verb, t.started, ndone, t.n,
           t.n == 1 ? "" : "s", t.state,
           t.kspace ? ", kernel space" : "");
    remove = strcmp(t.verb, "remove") == 0;
    for (i = 0; i < t.n; i++)
        printf("  %s %s%s%s%s\n", t.p[i].done ? "done   " : "pending",
               t.p[i].name, strcmp(t.p[i].version, "-") != 0 ? "-" : "",
               strcmp(t.p[i].version, "-") != 0 ? t.p[i].version : "",
               !remove && is_rmstep(&t, &t.p[i]) ?
                   " (removed first: one kernel package per line)" : "");
    if (opt_force) {
        warn_kernelless(&t);
        printf("discarding the journal (-f); nothing else is changed\n");
        txn_clear(cf);
        txn_free(&t);
        return EX_OK;
    }

    /* the engines the pending entries need: pkgrm and/or pkgadd */
    addeng = NULL;
    rmeng = NULL;
    rc = EX_OK;
    for (i = 0; i < t.n && rc == EX_OK; i++) {
        if (t.p[i].done)
            continue;
        if (is_rmstep(&t, &t.p[i])) {
            if (rmeng == NULL && (rmeng = conf_pkgcmd(cf, 1)) == NULL)
                rc = EX_USAGE;
        } else if (addeng == NULL && (addeng = conf_pkgcmd(cf, 0)) == NULL) {
            rc = EX_USAGE;
        }
    }
    for (i = 0; i < t.n && rc == EX_OK; i++) {
        p = &t.p[i];
        if (p->done)
            continue;
        rmstep = is_rmstep(&t, p);
        if (rmstep) {
            if (installed_version(cf, p->pkginst, iver, sizeof(iver)) &&
                run_pkgrm(cf, rmeng, p->pkginst,
                          p->kspace || opt_force_essential) != 0) {
                warnx2("pkgrm failed for %s", p->pkginst);
                rc = EX_PKGCMD;
                break;
            }
            if (p->kspace && kpkg_remove_record(cf, p->reckey) != 0) {
                rc = EX_USAGE;
                break;
            }
            if (!p->kspace)
                udeps_drop(cf, p->pkginst);
        } else {
            if (!staged_ok(p)) {
                warnx2("cannot finish %s from the journal: 'apkg -f "
                       "recover' discards it, then 'apkg upgrade' installs "
                       "%s again", p->name, p->name);
                rc = EX_VERIFY;
                break;
            }
            /* instance=overwrite: replaces whatever a cut pkgadd left */
            if (install_one(cf, addeng, p->staged, p->pkginst, 1, p) !=
                EX_OK) {
                warnx2("pkgadd failed for %s", p->name);
                rc = EX_PKGCMD;
                break;
            }
        }
        p->done = 1;
        (void)txn_save(cf, &t);
        if (!opt_dryrun)
            printf("%s %s\n", rmstep ? "removed" : "installed",
                   rmstep && !remove ? p->pkginst : p->name);
    }
    if (addeng != NULL)
        free(addeng);
    if (rmeng != NULL)
        free(rmeng);
    if (rc != EX_OK) {
        if (!recover_for_upgrade || rc != EX_VERIFY || t.kspace ||
            remove)
            warnx2("the journal %s is kept", cf->txnfile);
        txn_free(&t);
        return rc;
    }
    if (t.kspace) {
        rc = kspace_trigger(cf, &t);
        if (rc != EX_BOOTSET)
            txn_clear(cf);
    } else {
        txn_clear(cf);
    }
    if (rc == EX_OK) {
        printf("transaction finished\n");
        for (i = 0; i < t.n; i++)
            drop_staged(cf, t.p[i].staged);
    }
    txn_free(&t);
    return rc;
}

/* Before `apkg upgrade`: finish the journaled transaction (apkg recover).
 * A journal of ordinary packages whose staged datastream is gone or has
 * changed (apkg clean, a repository that moved on) cannot be finished from
 * itself: it is dropped, said so, and the upgrade installs the packages it
 * left partial again from the catalog.  A journal with kernel-space work
 * or a removal is kept, and the upgrade stops with recover's words. */
int recover_before_upgrade(const struct conf *cf)
{
    struct txn t;
    int rc;

    if (engstep_recover(cf) < 0)
        return EX_USAGE;
    if (!txn_exists(cf))
        return EX_OK;
    printf("finishing the interrupted transaction first (apkg recover)\n");
    recover_for_upgrade = 1;
    rc = cmd_recover(cf);
    recover_for_upgrade = 0;
    if (rc != EX_VERIFY || !txn_exists(cf) || txn_load(cf, &t) != 0)
        return rc;
    if (t.kspace || strcmp(t.verb, "remove") == 0) {
        txn_free(&t);
        return rc;
    }
    txn_free(&t);
    warnx2("the journal is dropped; what it left partial is installed "
           "again from the catalog");
    txn_clear(cf);
    return EX_OK;
}

/* `apkg recover` with no journal: every package of the catalog whose
 * install was cut short, installed again (an upgrade by name) */
int cmd_repair(const struct conf *cf, struct catalog *cat)
{
    char **names;
    int n;
    int i;
    int rc;

    names = (char **)xmalloc((unsigned)((cat->n + 1) * sizeof(char *)));
    n = 0;
    for (i = 0; i < cat->n; i++)
        if (ent_partial(cf, &cat->ents[i]))
            names[n++] = cat->ents[i].name;
    warn_partial_elsewhere(cf, cat);
    rc = EX_OK;
    if (n > 0)
        rc = cmd_upgrade(cf, cat, names, n);
    free((char *)names);
    return rc;
}

/* ---------------- the cache and the notices ---------------- */

/* what `apkg clean` takes: package files and their cut downloads only */
static int is_cache_file(const char *name)
{
    static const char *const suf[] = {
        ".pkg", ".pkg.Z", ".pkg.part", ".pkg.Z.part", NULL
    };
    unsigned n;
    unsigned m;
    int i;

    n = (unsigned)strlen(name);
    for (i = 0; suf[i] != NULL; i++) {
        m = (unsigned)strlen(suf[i]);
        if (n > m && strcmp(name + n - m, suf[i]) == 0)
            return 1;
    }
    return 0;
}

int cmd_clean(const struct conf *cf)
{
    DIR *d;
    struct dirent *de;
    struct stat st;
    char *path;
    long bytes;
    int nfiles;
    int rc;

    if (txn_refuse_if_pending(cf) != 0)
        return EX_USAGE;
    bytes = 0;
    nfiles = 0;
    rc = EX_OK;
    d = opendir(cf->cachedir);
    while (d != NULL && (de = readdir(d)) != NULL) {
        if (!is_cache_file(de->d_name))
            continue;
        path = cat3(cf->cachedir, "/", de->d_name);
        if (lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG) {
            if (opt_dryrun) {
                printf("would remove %s (%ld bytes)\n", path, (long)st.st_size);
            } else if (unlink(path) != 0) {
                warnx2("cannot remove %s", path);
                rc = EX_USAGE;
                free(path);
                continue;
            } else {
                note("removed %s (%ld bytes)", path, (long)st.st_size);
            }
            bytes += (long)st.st_size;
            nfiles++;
        }
        free(path);
    }
    if (d != NULL)
        closedir(d);
    if (nfiles == 0)
        printf("the cache holds no package files\n");
    else
        printf("%s %d package file%s, %ld bytes\n",
               opt_dryrun ? "would remove" : "removed", nfiles,
               nfiles == 1 ? "" : "s", bytes);
    return rc;
}

/* the last path component names a licence file */
static int names_licence(const char *path, unsigned len)
{
    static const char *const word[] = {
        "licen", "copying", "copyright", "notice", ".lic", NULL
    };
    char base[256];
    unsigned b;
    int i;

    b = len;
    while (b > 0 && path[b - 1] != '/')
        b--;
    if (len - b >= sizeof(base))
        return 0;
    memcpy(base, path + b, len - b);
    base[len - b] = '\0';
    for (i = 0; word[i] != NULL; i++)
        if (ci_strfind(base, word[i]))
            return 1;
    return 0;
}

/* name the licence files the package database lists for pkginst; the
 * count.  Its lines read: <path>[=<target>] <fields...> <pkginst...> */
static int list_licence_files(const struct conf *cf, const char *pkginst)
{
    FILE *fp;
    char line[2048];
    char *sp;
    char *w;
    unsigned plen;
    int n;

    n = 0;
    fp = fopen(cf->contents, "r");
    if (fp == NULL)
        return 0;
    plen = (unsigned)strlen(pkginst);
    while (fgets(line, sizeof(line), fp) != NULL) {
        sp = strchr(line, ' ');
        if (line[0] != '/' || sp == NULL ||
            !names_licence(line, (unsigned)(sp - line)))
            continue;
        for (w = sp; (w = strstr(w, pkginst)) != NULL; w += plen) {
            if (w[-1] == ' ' && (w[plen] == ' ' || w[plen] == '\n' ||
                                 w[plen] == '\0')) {
                *sp = '\0';
                printf("licence file: %s\n", line);
                n++;
                break;
            }
        }
    }
    fclose(fp);
    return n;
}

int cmd_licence(const struct conf *cf, const char *name, const char *pkginst)
{
    FILE *fp;
    char buf[512];
    char iver[128];
    char *path;
    int shown;

    if (!installed_version(cf, pkginst, iver, sizeof(iver))) {
        warnx2("%s is not installed", name);
        return EX_USAGE;
    }
    shown = 0;
    path = notice_path(cf, pkginst);
    fp = fopen(path, "r");
    free(path);
    if (fp != NULL) {
        while (fgets(buf, sizeof(buf), fp) != NULL)
            fputs(buf, stdout);
        fclose(fp);
        shown = 1;
    }
    shown += list_licence_files(cf, pkginst);
    if (!shown)
        printf("%s carries no licence notice and lists no licence file\n",
               name);
    return EX_OK;
}
