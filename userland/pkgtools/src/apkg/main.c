/*
 * main.c - apkg: remote package client for Amiga Unix (Amix, SVR4 m68k).
 *
 * Copyright (c) 2026 Jussi Alanärä.
 * MIT license - see LICENSE in this directory.
 *
 * Verbs (docs/design.md section 2):
 *   update, list [installed|all], search <substr>, info <name>,
 *   download <name>, install <name>..., upgrade [<name>...],
 *   remove [--purge] <name>..., purge <name>..., conffiles [list|resolve]
 *   [<name>], recover, version
 * Options (before the verb): -n dry-run, -f force (applies to the
 *   packages NAMED on the command line, never to their dependencies),
 *   -v verbose, -c <conffile>, -R <root>, -y / --conf-keep, --conf-new
 *   (conffile.c), --force-remove-essential (remove and purge of a package
 *   whose pkginfo says APKG_ESSENTIAL=yes, install.c), --force-depends
 *   (remove and purge of a package an installed one depends on, install.c).
 *
 * Option scanning is hand-rolled (design allows getopt or hand-rolled):
 * GNU getopt permutes argv while the SVR4 one does not, and identical
 * behaviour on host and target matters more than the three lines saved.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <signal.h>
#include <unistd.h>

#include "apkg.h"
#include "source.h"

int opt_dryrun = 0;
int opt_force = 0;
int opt_verbose = 0;

static void usage(void)
{
    fprintf(stderr,
        "usage: apkg [-n] [-f] [-v] [-c conffile] [-R root] <verb> [args]\n"
        "verbs:\n"
        "  update              fetch the repository catalog\n"
        "  list [installed|all]  list catalog packages\n"
        "  search <substr>     case-insensitive search of name/description\n"
        "  info <name>         show one catalog entry + installed state\n"
        "  download <name>     fetch a package into the cache and verify\n"
        "  clean               remove the package files from the cache\n"
        "  licence <name>      print an installed package's licence notice\n"
        "  install <name>...   resolve deps, download, pkgadd\n"
        "  upgrade [<name>...] pkgadd over the installed instances when the\n"
        "                      catalog is newer, one transaction (no pkgrm;\n"
        "                      never uninstalls); no names: every newer\n"
        "                      package; a kernel brings its modules, the\n"
        "                      loader and kbootset\n"
        "  remove [--purge] <name>...  pkgrm, one transaction; edited\n"
        "                      config files stay; an essential package, or\n"
        "                      one an installed package depends on, is\n"
        "                      refused, and then nothing is removed\n"
        "  purge <name>...     remove, and delete their config files too\n"
        "  conffiles [list|resolve] [<name>]\n"
        "                      list pending and edited config files, or\n"
        "                      decide the pending ones\n"
        "  recover             finish (or with -f discard) an interrupted\n"
        "                      transaction from the journal /var/apkg/txn\n"
        "  version             print client version\n"
        "options: -n dry-run, -f force reinstall of the NAMED packages only,\n"
        "         -v verbose, -c conffile,\n"
        "         -R root install into an alternate target root (pkgadd -R),\n"
        "         -y or --conf-keep keep edited config files without asking,\n"
        "         --conf-new take every new config default (yours -> .old),\n"
        "         --force-remove-essential remove or purge an essential "
        "package,\n"
        "         --force-depends remove or purge a package installed ones "
        "depend on\n");
}

/* ---------------- update ---------------- */

/* read the first 32 hex chars (skipping leading whitespace) out of a
 * catalog.md5 file; accepts both bare digests and "md5sum" output */
static int read_md5_file(const char *path, char hex[33])
{
    FILE *fp;
    int c;
    int i;

    fp = fopen(path, "r");
    if (fp == NULL)
        return -1;
    do {
        c = getc(fp);
    } while (c == ' ' || c == '\t' || c == '\n' || c == '\r');
    i = 0;
    while (i < 32 && c != EOF &&
           ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') ||
            (c >= 'A' && c <= 'F'))) {
        hex[i++] = (char)((c >= 'A' && c <= 'F') ? c - 'A' + 'a' : c);
        c = getc(fp);
    }
    fclose(fp);
    hex[i] = '\0';
    return i == 32 ? 0 : -1;
}

/* A catalog missing from a medium (file://, a path, a raw device) is not
 * an HTTP status (0.3.17).  An ISO9660 CD written without Rock Ridge or
 * Joliet names shows "catalog" as CATALOG. (cdfs keeps the bare 8.3 name
 * and its dot): said, with the way to write one. */
static void no_catalog(const struct source *src)
{
    static const char *const upper[] = {
        "CATALOG.", "CATALOG.;1", "CATALOG", "catalog.", "catalog.;1"
    };
    const char *found;
    char *p;
    int i;

    if (src->kind != SRC_FILE) {
        warnx2("no catalog at %s", src->base);
        return;
    }
    warnx2("no catalog at %s/catalog", src->base);
    found = NULL;
    for (i = 0; i < (int)(sizeof(upper) / sizeof(upper[0])) && !found; i++) {
        p = cat3(src->base, "/", upper[i]);
        if (file_exists(p))
            found = upper[i];
        free(p);
    }
    if (found != NULL)
        warnx2("%s holds %s: the medium was written without Rock Ridge "
               "or Joliet names; write it with -R -J (mkisofs, genisoimage, "
               "xorriso -as mkisofs)", src->base, found);
}

static int cmd_update(const struct conf *cf)
{
    struct catalog cat;
    struct source src;
    char *tmp;
    char *md5tmp;
    char *catdir;
    char expect[33];
    char got[33];
    int rc;
    int status;
    int n;
    int nk;

    catdir = dirname_of(cf->catalog);
    if (mkpath(catdir) != 0) {
        warnx2("cannot create %s", catdir);
        free(catdir);
        return EX_USAGE;
    }
    free(catdir);

    if (src_open(cf->repo, &src) != 0)
        return EX_USAGE;
    http_opts_from_conf(&src.http, cf);

    if (opt_dryrun) {
        printf("would fetch %s/catalog -> %s\n", cf->repo, cf->catalog);
        src_close(&src);
        return EX_OK;
    }
    tmp = cat2(cf->catalog, ".new");
    rc = src_fetch(&src, "catalog", tmp, &status);
    if (rc == SRC_ESTATUS && src.kind != SRC_HTTP) {
        no_catalog(&src);                   /* 0.3.17: not an HTTP status */
        src_close(&src);
        free(tmp);
        return EX_NET;
    }
    if (rc == SRC_ESTATUS) {
        warnx2("catalog fetch from %s: status %d", cf->repo, status);
        src_close(&src);
        free(tmp);
        return EX_NET;
    }
    if (rc != SRC_OK) {
        src_close(&src);
        free(tmp);
        return EX_NET;
    }

    /* optional catalog.md5; an absent one (404-alike) means the source
     * does not carry one - skip verification, do not fail */
    md5tmp = cat2(cf->catalog, ".md5new");
    rc = src_fetch(&src, "catalog.md5", md5tmp, &status);
    if (rc == SRC_OK) {
        if (read_md5_file(md5tmp, expect) != 0) {
            warnx2("unparsable catalog.md5 from %s, ignoring it", cf->repo);
        } else if (md5_file(tmp, got) != 0 ||
                   strcmp(got, expect) != 0) {
            if (got[0] == '\0')
                warnx2("cannot read the fetched catalog %s.new (%s)",
                       cf->catalog, strerror(errno));
            else
                warnx2("catalog md5 mismatch (got %s, expected %s)",
                       got, expect);
            unlink(tmp);
            unlink(md5tmp);
            src_close(&src);
            free(md5tmp);
            free(tmp);
            return EX_VERIFY;
        } else {
            note("catalog md5 verified");
        }
        unlink(md5tmp);
    } else if (rc == SRC_ESTATUS && status == 404) {
        note("no catalog.md5 on the source, skipping verification");
    } else if (rc == SRC_ESTATUS) {
        warnx2("catalog.md5 fetch from %s: status %d", cf->repo, status);
        unlink(tmp);
        src_close(&src);
        free(md5tmp);
        free(tmp);
        return EX_NET;
    } else {
        unlink(tmp);
        src_close(&src);
        free(md5tmp);
        free(tmp);
        return EX_NET;
    }
    src_close(&src);
    free(md5tmp);

    /* header + format check before the new catalog goes live */
    rc = catalog_load(tmp, &cat);
    if (rc != CAT_OK) {
        if (rc == CAT_EBADHDR)
            warnx2("fetched catalog lacks the '%s' header, rejecting",
                   CATALOG_MAGIC);
        else
            warnx2("fetched catalog is malformed, rejecting");
        unlink(tmp);
        free(tmp);
        return EX_VERIFY;
    }
    n = cat.n - cat.nk;
    nk = cat.nk;
    catalog_free(&cat);

    if (rename_synced(tmp, cf->catalog) != 0) {
        warnx2("cannot rename %s to %s", tmp, cf->catalog);
        unlink(tmp);
        free(tmp);
        return EX_USAGE;
    }
    free(tmp);
    if (nk > 0)
        printf("catalog updated: %d package%s, %d kernel-space "
               "(unverified: no signature check in this release)\n",
               n, n == 1 ? "" : "s", nk);
    else
        printf("catalog updated: %d package%s\n", n, n == 1 ? "" : "s");
    return EX_OK;
}

/* ---------------- list / search / info ---------------- */

/* installed state of any catalog entry: a kernel-space package is
 * installed when apkg holds its record (/var/apkg/kpkg/<name>) */
static int ent_installed_v(const struct conf *cf, const struct pkgent *e,
                           char *ver, unsigned verlen)
{
    if (e->kspace)
        return kpkg_installed(cf, e->pkginst, ver, verlen);  /* C2-2 v4 */
    return installed_version(cf, e->pkginst, ver, verlen);
}

/* installed-marker column, e.g. "[installed 1.1]" or "-" */
static void inst_marker(const struct conf *cf, const struct pkgent *e,
                        char *buf, unsigned buflen)
{
    char iver[128];
    char ess[64];
    const char *v;
    int essential;

    if (pkg_partial(cf, e->pkginst) == 1) {
        strcpy(buf, "[partial]");           /* an install cut short */
        return;
    }
    if (!ent_installed_v(cf, e, iver, sizeof(iver))) {
        if (e->refused != NULL)
            strcpy(buf, "[refused]");
        else if (!e->kspace && conffile_state(cf, e->pkginst))
            strcpy(buf, "[config-files]");  /* removed, edits kept */
        else
            strcpy(buf, "-");
        return;
    }
    v = iver[0] == '\0' ? "(none)" : iver;
    essential = pkg_essential(cf, e->pkginst, ess, sizeof(ess));
    if (strlen(v) + 24 > buflen)         /* "[installed , essential]" */
        v = "?";
    sprintf(buf, "[installed %s%s]", v,  /* bounded: checked above */
            essential ? ", essential" : "");
}

static void list_line(const struct conf *cf, const struct pkgent *e)
{
    char marker[160];

    inst_marker(cf, e, marker, sizeof(marker));
    printf("%-14s %-10s %-20s %-10s %.40s\n",
           e->name, e->version, marker, e->category, e->desc);
}

static int cmd_list(const struct conf *cf, struct catalog *cat,
                    const char *which)
{
    char iver[128];
    int installed_only;
    int i;

    installed_only = 0;
    if (which != NULL) {
        if (strcmp(which, "installed") == 0)
            installed_only = 1;
        else if (strcmp(which, "all") != 0) {
            warnx2("list: expected 'installed' or 'all', not '%s'", which);
            return EX_USAGE;
        }
    }
    for (i = 0; i < cat->n; i++) {
        if (installed_only &&
            !pkg_partial(cf, cat->ents[i].pkginst) &&
            !ent_installed_v(cf, &cat->ents[i], iver, sizeof(iver)) &&
            (cat->ents[i].kspace ||
             !conffile_state(cf, cat->ents[i].pkginst)))
            continue;
        list_line(cf, &cat->ents[i]);
    }
    return EX_OK;
}

static int cmd_search(const struct conf *cf, struct catalog *cat,
                      const char *substr)
{
    int i;

    for (i = 0; i < cat->n; i++) {
        if (ci_strfind(cat->ents[i].name, substr) ||
            ci_strfind(cat->ents[i].desc, substr))
            list_line(cf, &cat->ents[i]);
    }
    return EX_OK;
}

static int cmd_info(const struct conf *cf, struct catalog *cat,
                    const char *name)
{
    struct pkgent *e;
    char iver[128];
    char ess[64];
    int i;

    e = catalog_find(cat, name);
    if (e == NULL) {
        warnx2("package %s not in catalog", name);
        return EX_USAGE;
    }
    printf("Name:        %s\n", e->name);
    printf("Version:     %s\n", e->version);
    printf("Pkginst:     %s%s\n", e->pkginst,
           e->kspace && e->kpkginst == NULL ? " (from the datastream)" : "");
    printf("Filename:    %s\n", e->filename);
    if (e->kspace) {
        printf("Kernel-space: %s, line %s\n", e->role, e->kline);
        if (strcmp(e->role, "loader") == 0) {
            printf("Loader:      %s\n", e->loaderv);
        } else {
            printf("Kabi:        %s\n", e->kabi);
            printf("Pin:         %s\n", e->pin);
        }
        printf("SHA256:      %s\n", e->sha256);
        printf("Signature:   unverified (no signature check in this "
               "release)\n");
        if (e->refused != NULL)
            printf("Refused:     %s%s\n", e->refused,
                   e->toonew ? " (this apkg is too old for it)" : "");
    } else {
        printf("MD5:         %s\n", e->md5);
    }
    printf("Size:        %ld\n", e->size);
    printf("Depends:     ");
    if (e->ndeps == 0) {
        printf("none\n");
    } else {
        for (i = 0; i < e->ndeps; i++) {
            printf("%s%s", i > 0 ? ", " : "", e->deps[i]);
            if (e->depmin[i] != NULL)
                printf(" (%s or newer)", e->depmin[i]);
        }
        printf("\n");
    }
    printf("Category:    %s\n", e->category);
    printf("Description: %s\n", e->desc);
    if (pkg_partial(cf, e->pkginst) == 1)
        printf("Installed:   partially: an install was cut short "
               "('apkg upgrade' installs %s again)\n", e->name);
    else if (pkg_partial(cf, e->pkginst) == 2)
        printf("Installed:   partially: a removal was cut short "
               "('apkg remove %s' finishes it)\n", e->name);
    else if (ent_installed_v(cf, e, iver, sizeof(iver))) {
        printf("Installed:   yes, version %s\n",
               iver[0] == '\0' ? "(none)" : iver);
        if (pkg_essential(cf, e->pkginst, ess, sizeof(ess)))
            printf("Essential:   yes (%s=%s; remove and purge refuse it)\n",
                   APKG_ESSENTIAL_PARAM, ess);
    }
    else if (!e->kspace && conffile_state(cf, e->pkginst))
        printf("Installed:   no (config-files: edited config files kept;"
               " apkg purge %s deletes them)\n", e->name);
    else
        printf("Installed:   no\n");
    return EX_OK;
}

/* ---------------- purge / conffiles ---------------- */

/* a catalog name to its pkginst; anything else is taken as a pkginst */
static const char *to_pkginst(struct catalog *cat, const char *name)
{
    struct pkgent *e;

    if (cat == NULL)
        return name;
    e = catalog_find(cat, name);
    return e != NULL ? e->pkginst : name;
}

/* remove, then delete the config files remove keeps (conffile(5)).
 * Several names: every one is checked first; the installed ones are
 * removed in one transaction, then each one's config files go */
static int cmd_purge(const struct conf *cf, struct catalog *cat,
                     char **names, int nnames)
{
    const char *pkginst;
    struct pkgent *e;
    char **rm;
    char *ks;
    char iver[128];
    char key[256];
    int nrm;
    int i;
    int rc;

    rm = (char **)xmalloc((unsigned)(nnames * sizeof(char *)));
    ks = (char *)xmalloc((unsigned)nnames);
    nrm = 0;
    rc = EX_OK;
    for (i = 0; i < nnames; i++) {
        /* a kernel-space package is known by its record and has no
         * config files (pure files, C2-2 §1.2): it is removed only */
        e = cat != NULL ? catalog_find(cat, names[i]) : NULL;
        ks[i] = kpkg_find(cf, names[i], key, sizeof(key)) ||
                (e != NULL && e->kspace &&
                 kpkg_find(cf, e->pkginst, key, sizeof(key)));
        pkginst = to_pkginst(cat, names[i]);
        if (ks[i] || installed_version(cf, pkginst, iver, sizeof(iver)))
            rm[nrm++] = names[i];
        else if (!conffile_state(cf, pkginst)) {
            warnx2("%s (pkginst %s) is not installed and has no config "
                   "files", names[i], pkginst);
            if (rc == EX_OK)
                rc = EX_USAGE;
        }
    }
    if (rc != EX_OK && nnames > 1)
        warnx2("nothing was removed");
    if (rc == EX_OK && nrm > 0)
        rc = cmd_remove(cf, cat, rm, nrm);
    free((char *)rm);
    for (i = 0; i < nnames && rc == EX_OK; i++) {
        if (ks[i])
            continue;
        pkginst = to_pkginst(cat, names[i]);
        rc = conffile_purge(cf, pkginst);
        if (rc == EX_OK && !opt_dryrun)
            printf("purged %s\n", pkginst);
    }
    free(ks);
    return rc;
}

/* ---------------- catalog loading with user-facing errors -------- */

static int load_catalog_or_die(const struct conf *cf, struct catalog *cat,
                               int *exitcode)
{
    int rc;

    rc = catalog_load(cf->catalog, cat);
    if (rc == CAT_OK)
        return 0;
    if (rc == CAT_ENOENT) {
        warnx2("no catalog at %s - run 'apkg update' first", cf->catalog);
        *exitcode = EX_USAGE;
    } else if (rc == CAT_EBADHDR) {
        warnx2("%s lacks the '%s' header - refusing to use it",
               cf->catalog, CATALOG_MAGIC);
        *exitcode = EX_VERIFY;
    } else {
        warnx2("%s is malformed - run 'apkg update'", cf->catalog);
        *exitcode = EX_VERIFY;
    }
    return -1;
}

/* ---------------- entry point ---------------- */

int main(int argc, char **argv)
{
    struct conf cf;
    struct catalog cat;
    const char *conffile;
    const char *root_opt;
    const char *verb;
    const char *p;
    int i;
    int rc;
    int ec;

    apkg_argv = argv;
    conffile = NULL;
    root_opt = NULL;
    i = 1;
    while (i < argc && argv[i][0] == '-' && argv[i][1] != '\0') {
        if (argv[i][1] == '-') {
            if (strcmp(argv[i], "--conf-keep") == 0) {
                opt_conf = CONF_KEEP;
            } else if (strcmp(argv[i], "--conf-new") == 0) {
                opt_conf = CONF_NEW;
            } else if (strcmp(argv[i], "--force-remove-essential") == 0) {
                opt_force_essential = 1;
            } else if (strcmp(argv[i], "--force-depends") == 0) {
                opt_force_depends = 1;
            } else {
                warnx2("unknown option %s", argv[i]);
                usage();
                return EX_USAGE;
            }
            i++;
            continue;
        }
        for (p = argv[i] + 1; *p != '\0'; p++) {
            switch (*p) {
            case 'n':
                opt_dryrun = 1;
                break;
            case 'f':
                opt_force = 1;
                break;
            case 'v':
                opt_verbose = 1;
                break;
            case 'y':
                opt_conf = CONF_KEEP;
                break;
            case 'c':
                if (p[1] != '\0') {
                    conffile = p + 1;
                    p += strlen(p) - 1;
                } else if (i + 1 < argc) {
                    i++;
                    conffile = argv[i];
                } else {
                    warnx2("-c needs a file argument");
                    usage();
                    return EX_USAGE;
                }
                break;
            case 'R':
                if (p[1] != '\0') {
                    root_opt = p + 1;
                    p += strlen(p) - 1;
                } else if (i + 1 < argc) {
                    i++;
                    root_opt = argv[i];
                } else {
                    warnx2("-R needs a root argument");
                    usage();
                    return EX_USAGE;
                }
                break;
            default:
                warnx2("unknown option -%c", *p);
                usage();
                return EX_USAGE;
            }
        }
        i++;
    }
    if (i >= argc) {
        usage();
        return EX_USAGE;
    }
    verb = argv[i];
    i++;

    if (strcmp(verb, "version") == 0) {
        printf("apkg %s\n", APKG_VERSION);
        return EX_OK;
    }

    signal(SIGPIPE, SIG_IGN);

    if (conf_load(conffile, root_opt, &cf) != 0)
        return EX_USAGE;
    /* a set kbootset refused after it was installed: said every time */
    kspace_pending_show(&cf);

    if (strcmp(verb, "update") == 0) {
        if (i != argc) {
            usage();
            return EX_USAGE;
        }
        return cmd_update(&cf);
    }

    if (strcmp(verb, "list") == 0) {
        if (argc - i > 1) {
            usage();
            return EX_USAGE;
        }
        if (load_catalog_or_die(&cf, &cat, &ec) != 0)
            return ec;
        rc = cmd_list(&cf, &cat, i < argc ? argv[i] : NULL);
        catalog_free(&cat);
        return rc;
    }

    if (strcmp(verb, "search") == 0) {
        if (argc - i != 1) {
            usage();
            return EX_USAGE;
        }
        if (load_catalog_or_die(&cf, &cat, &ec) != 0)
            return ec;
        rc = cmd_search(&cf, &cat, argv[i]);
        catalog_free(&cat);
        return rc;
    }

    if (strcmp(verb, "info") == 0) {
        if (argc - i != 1) {
            usage();
            return EX_USAGE;
        }
        if (load_catalog_or_die(&cf, &cat, &ec) != 0)
            return ec;
        rc = cmd_info(&cf, &cat, argv[i]);
        catalog_free(&cat);
        return rc;
    }

    if (strcmp(verb, "download") == 0) {
        if (argc - i != 1) {
            usage();
            return EX_USAGE;
        }
        if (load_catalog_or_die(&cf, &cat, &ec) != 0)
            return ec;
        rc = cmd_download(&cf, &cat, argv[i]);
        catalog_free(&cat);
        return rc;
    }

    if (strcmp(verb, "install") == 0) {
        if (argc - i < 1) {
            usage();
            return EX_USAGE;
        }
        if (load_catalog_or_die(&cf, &cat, &ec) != 0)
            return ec;
        rc = cmd_install(&cf, &cat, argv + i, argc - i);
        catalog_free(&cat);
        return rc;
    }

    if (strcmp(verb, "upgrade") == 0) {
        /* a transaction an interruption left journaled is finished first
         * (apkg recover), so a plain `apkg upgrade` gets the system back */
        if (txn_exists(&cf) && opt_dryrun) {
            warnx2("an interrupted transaction is journaled in %s; "
                   "apkg upgrade finishes it first (apkg recover)",
                   cf.txnfile);
        } else if ((rc = recover_before_upgrade(&cf)) != EX_OK) {
            return rc;
        }
        if (load_catalog_or_die(&cf, &cat, &ec) != 0)
            return ec;
        rc = cmd_upgrade(&cf, &cat, argv + i, argc - i);
        catalog_free(&cat);
        return rc;
    }

    if (strcmp(verb, "remove") == 0 || strcmp(verb, "purge") == 0) {
        int purge;

        purge = strcmp(verb, "purge") == 0;
        if (!purge && argc - i >= 2 && strcmp(argv[i], "--purge") == 0) {
            purge = 1;
            i++;
        }
        if (argc - i < 1) {
            usage();
            return EX_USAGE;
        }
        /* the catalog is optional for remove: it only maps a friendly
         * name to a pkginst.  Several names: one transaction (0.3.20) */
        if (catalog_load(cf.catalog, &cat) == CAT_OK) {
            rc = purge ? cmd_purge(&cf, &cat, argv + i, argc - i)
                       : cmd_remove(&cf, &cat, argv + i, argc - i);
            catalog_free(&cat);
        } else {
            rc = purge ? cmd_purge(&cf, NULL, argv + i, argc - i)
                       : cmd_remove(&cf, NULL, argv + i, argc - i);
        }
        return rc;
    }

    if (strcmp(verb, "conffiles") == 0) {
        int resolve;
        const char *name;

        resolve = 0;
        if (i < argc && strcmp(argv[i], "prepare") == 0) {
            if (argc - i != 1) {
                usage();
                return EX_USAGE;
            }
            return cmd_conffiles_prepare(&cf);
        }
        if (i < argc && strcmp(argv[i], "list") == 0) {
            i++;
        } else if (i < argc && strcmp(argv[i], "resolve") == 0) {
            resolve = 1;
            i++;
        }
        if (argc - i > 1) {
            usage();
            return EX_USAGE;
        }
        name = i < argc ? argv[i] : NULL;
        if (name != NULL && catalog_load(cf.catalog, &cat) == CAT_OK) {
            rc = cmd_conffiles(&cf, resolve, to_pkginst(&cat, name));
            catalog_free(&cat);
            return rc;
        }
        return cmd_conffiles(&cf, resolve, name);
    }

    if (strcmp(verb, "recover") == 0) {
        if (i != argc) {
            usage();
            return EX_USAGE;
        }
        rc = cmd_recover(&cf);
        /* no journal (any more): the packages an install left partial,
         * installed again from the catalog */
        if (rc == EX_OK && !txn_exists(&cf) &&
            catalog_load(cf.catalog, &cat) == CAT_OK) {
            rc = cmd_repair(&cf, &cat);
            catalog_free(&cat);
        }
        return rc;
    }

    if (strcmp(verb, "clean") == 0) {
        if (i != argc) {
            usage();
            return EX_USAGE;
        }
        return cmd_clean(&cf);
    }

    if (strcmp(verb, "licence") == 0 || strcmp(verb, "license") == 0) {
        if (argc - i != 1) {
            usage();
            return EX_USAGE;
        }
        /* the catalog is optional: it only maps a friendly name */
        if (catalog_load(cf.catalog, &cat) == CAT_OK) {
            rc = cmd_licence(&cf, argv[i], to_pkginst(&cat, argv[i]));
            catalog_free(&cat);
            return rc;
        }
        return cmd_licence(&cf, argv[i], argv[i]);
    }

    warnx2("unknown verb '%s'", verb);
    usage();
    return EX_USAGE;
}
