/*
 * kbuild.c -- `kbootset build`, `commit` from a build, and the gates (see
 * kbuild.h).  A generation is a kernel, a static one or a module kernel
 * (sidecar version 5, C3-3), whose manifest gets its arena and identity
 * records for loader version 2, and the boot- and demand-class modules
 * installed under /etc/conf/mod.d (C3-5): copied to /stand/gen/<id>/mod/,
 * each with its manifest record and parameters.  Root-class modules on a
 * module kernel become members of the store beside the kernel, each with
 * its bss= (km_tail), match=, depend= and safe=1 for the safe-mode set
 * (C3-5 version 7, C4-4 version 3); gate 3's closure counts them, and
 * ks_commit's gate 4 counts the whole set against the arena.
 *
 * Gates 5 (store space) is ks_commit's.  Gates 8 and 9 (the boot disk) are
 * met when the store is named explicitly (--image, --dev); finding it on
 * the box is kbox.c's.
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
 */
#define _POSIX_C_SOURCE 200112L	/* mkdir, opendir */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#include <dirent.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <unistd.h>
#include "crc32.h"
#include "sha256.h"
#include "kbuild.h"
#include "kbox.h"
#include "kmod.h"
#include "knl.h"
#include "rel.h"

#define MAXFILE	(64UL << 20)

/* the switches' sizes in every kernel of record (kernrow below) */
#define KB_CDEVCNT	70
#define KB_BDEVCNT	32
static int kernrow(int type, long n);
static void majtable(char *text);
static void majrows(const char *text, char *out, size_t cap);
static int majsub(const char *got, const char *want, char *miss, size_t cap);
static int rowin(const char *text, const char *row);

static int
refuse(struct ks *k, int gate, const char *msg)
{
	static const char *const name[] = { "", "hash", "kabi", "closure", "arena",
		"store space", "memory", "loader", "boot disk", "one boot slice", "line" };

	k->gate = gate;
	if (gate)
		sprintf(k->msg, "gate %d (%s): %.360s", gate, name[gate], msg);
	else
		sprintf(k->msg, "%.300s", msg);
	return KS_EREFUSE;
}

static const char *
under(const char *root, const char *path)
{
	static char buf[2][1024];
	static int which;

	size_t rl = strlen(root);

	which ^= 1;
	/* one slash between them: the root "/" and "/stand" make "/stand",
	 * not "//stand", in every path a message names */
	if (rl > 500)
		rl = 500;
	if (rl && root[rl - 1] == '/' && path[0] == '/')
		rl--;
	sprintf(buf[which], "%.*s%s%.500s", (int)rl, root, path[0] == '/' ? "" : "/", path);
	return buf[which];
}

static ax_u8 *
slurp(const char *path, ax_u32 *len)
{
	FILE *f = fopen(path, "rb");
	ax_u8 *p;
	long n;

	if (!f)
		return 0;
	fseek(f, 0, SEEK_END);
	n = ftell(f);
	fseek(f, 0, SEEK_SET);
	if (n < 0 || (unsigned long)n > MAXFILE || (p = ks_alloc((unsigned long)n, path)) == 0) {
		fclose(f);
		return 0;
	}
	if (fread(p, 1, n, f) != (size_t)n) {
		free(p);
		fclose(f);
		return 0;
	}
	fclose(f);
	*len = (ax_u32)n;
	return p;
}

static void
hex(const ax_u8 *p, ax_u32 len, char out[65])
{
	ax_u8 d[32];
	int i;

	ax_sha256(p, len, d);
	for (i = 0; i < 32; i++)
		sprintf(out + 2 * i, "%02x", d[i]);
}

/* "key=value" (sidecar, facts): the value of key into out, or 0 */
static int
value(const char *text, const char *key, char *out, size_t cap)
{
	size_t kl = strlen(key), n;
	const char *p = text, *e;

	while (*p) {
		e = strchr(p, '\n');
		n = e ? (size_t)(e - p) : strlen(p);
		if (n > kl && !strncmp(p, key, kl) && p[kl] == '=') {
			n -= kl + 1;
			if (n >= cap)
				n = cap - 1;
			memcpy(out, p + kl + 1, n);
			out[n] = 0;
			return 1;
		}
		p += n + (e != 0);
	}
	out[0] = 0;
	return 0;
}

static int
sidecar(struct ks *k, const char *root, int line, struct kb_kernel *kk)
{
	char path[32], buf[64];
	ax_u8 *t;
	ax_u32 len;
	char *text;

	sprintf(path, "/stand/k%d/kabi", line);
	if ((t = slurp(under(root, path), &len)) == 0) {
		char m[120];
		FILE *other;

		sprintf(path, "/stand/k%d/kabi", line == 30 ? 46 : 30);
		if ((other = fopen(under(root, path), "r")) != 0) {
			fclose(other);
			sprintf(m, "the installed kernel is for line k%d, the box is k%d",
				line == 30 ? 46 : 30, line);
			return refuse(k, 10, m);
		}
		sprintf(m, "no kernel package for line k%d is installed (/stand/k%d/kabi)", line, line);
		return refuse(k, 1, m);
	}
	if ((text = ks_alloc(len + 1, "a record's text")) == 0) {
		free(t);
		return KS_EIO;
	}
	memcpy(text, t, len);
	text[len] = 0;
	free(t);
	memset(kk, 0, sizeof(*kk));
	value(text, "kabi", kk->kabi, sizeof(kk->kabi));
	value(text, "family", kk->family, sizeof(kk->family));
	value(text, "line", kk->line, sizeof(kk->line));
	value(text, "pin", kk->pin, sizeof(kk->pin));
	value(text, "build", kk->build, sizeof(kk->build));
	value(text, "sha256", kk->sha256, sizeof(kk->sha256));
	value(text, "abi", kk->abi, sizeof(kk->abi));
	value(text, "sym", kk->sym, sizeof(kk->sym));
	value(text, "root", kk->root, sizeof(kk->root));
	value(text, "rootfs", kk->rootfs, sizeof(kk->rootfs));
	kk->size = value(text, "size", buf, sizeof(buf)) ? (ax_u32)strtoul(buf, 0, 10) : 0;
	kk->loader_min = value(text, "loader-min", buf, sizeof(buf)) ? (ax_u32)strtoul(buf, 0, 10) : 1;
	kk->bss = value(text, "bss", buf, sizeof(buf)) ? (ax_u32)strtoul(buf, 0, 0) : 0;
	kk->rth1 = value(text, "rth1", buf, sizeof(buf)) ? atoi(buf) : 0;
	if (value(text, "arena", buf, sizeof(buf))) {
		char *e;
		kk->arena_off = (ax_u32)strtoul(buf, &e, 0);
		kk->arena_cap = (ax_u32)strtoul(e, 0, 0);
		kk->has_arena = 1;
	}
	if (value(text, "ksym", buf, sizeof(buf))) {
		char *e;
		kk->ksym_off = (ax_u32)strtoul(buf, &e, 0);
		kk->ksym_len = (ax_u32)strtoul(e, 0, 0);
		kk->has_ksym = 1;
	}
	if (value(text, "ident", buf, sizeof(buf))) {
		kk->ident_off = (ax_u32)strtoul(buf, 0, 0);
		kk->has_ident = 1;
	}
	free(text);
	return KS_OK;
}

/* the apkg record (C2-2) naming path: its file line, and the record's
 * kabi, pin and verified fields; 0 found, -1 not, -2 named by more than
 * one record (r->name and r->other hold two of them).  apkg writes a
 * record as <name>.new and renames it, so a .new left by an interrupted
 * write is not a record */
struct kb_rec {
	ax_u32 size;
	char sha256[65], kabi[24], pin[48], verified[8], name[64], other[64];
	char pkg[64];		/* the name line: the catalog name apkg installs by (C2-2 §2) */
};

static int
record(const char *root, const char *path, struct kb_rec *r)
{
	DIR *d = opendir(under(root, "/var/apkg/kpkg"));
	struct dirent *e;
	char line[1200], rp[1100];
	int found = -1;

	if (!d)
		return -1;
	while ((e = readdir(d)) != 0) {
		FILE *f;
		struct kb_rec t;
		size_t nl = strlen(e->d_name);
		int here = 0;

		if (e->d_name[0] == '.' || (nl > 4 && !strcmp(e->d_name + nl - 4, ".new")))
			continue;
		sprintf(rp, "/var/apkg/kpkg/%.60s", e->d_name);
		if ((f = fopen(under(root, rp), "r")) == 0)
			continue;
		memset(&t, 0, sizeof(t));
		sprintf(t.name, "%.60s", e->d_name);
		while (fgets(line, sizeof(line), f)) {
			char *fp, *fs, *fh;

			line[strcspn(line, "\n")] = 0;
			if (!strncmp(line, "name ", 5))
				sprintf(t.pkg, "%.60s", line + 5);
			else if (!strncmp(line, "kabi ", 5))
				sprintf(t.kabi, "%.23s", line + 5);
			else if (!strncmp(line, "pin ", 4))
				sprintf(t.pin, "%.47s", line + 4);
			else if (!strncmp(line, "verified ", 9))
				sprintf(t.verified, "%.7s", line + 9);
			else if (!strncmp(line, "file ", 5) &&
				 (fp = strtok(line + 5, " ")) != 0 && (fs = strtok(0, " ")) != 0 &&
				 (fh = strtok(0, " ")) != 0 && !strcmp(fp, path)) {
				/* no sscanf: its number scanner brings libc's floating point */
				t.size = (ax_u32)strtoul(fs, 0, 10);
				sprintf(t.sha256, "%.64s", fh);
				here = 1;
			}
		}
		fclose(f);
		if (here && found == 0) {
			sprintf(r->other, "%.60s", t.name);
			found = -2;
		} else if (here && found < 0 && found != -2) {
			*r = t;
			found = 0;
		}
	}
	closedir(d);
	return found;
}

/* comma-separated list membership, case-insensitive */
static int
listed(const char *list, const char *key)
{
	size_t n = strlen(key), i;
	const char *p = list;

	if (!n)
		return 0;
	while (*p) {
		const char *e = strchr(p, ',');
		size_t len = e ? (size_t)(e - p) : strlen(p);

		if (len == n) {
			for (i = 0; i < n; i++) {
				char a = p[i], b = key[i];
				if (a >= 'A' && a <= 'Z') a = (char)(a - 'A' + 'a');
				if (b >= 'A' && b <= 'Z') b = (char)(b - 'A' + 'a');
				if (a != b)
					break;
			}
			if (i == n)
				return 1;
		}
		p += len + (e != 0);
	}
	return 0;
}

/* a rank class's place in sd's order (C4-1 section 4): 1 z3660, 2 zorro,
 * 3 mobo, 4 ide; 0 for none */
static int
rankof(const char *r)
{
	static const char *const cls[] = { "z3660", "zorro", "mobo", "ide" };
	int i;

	for (i = 0; i < 4; i++)
		if (!strcmp(r, cls[i]))
			return i + 1;
	return 0;
}

/* one gate-1 check: the file under root against its record */
static int
hashed(struct ks *k, const char *root, const char *path, const ax_u8 *data, ax_u32 len,
       struct kb_rec *r, char sha[65])
{
	char m[400];

	hex(data, len, sha);
	switch (record(root, path, r)) {
	case -1:
		sprintf(m, "%s has no apkg record: placed by hand or by a bare pkgadd", path);
		return refuse(k, 1, m);
	case -2:
		sprintf(m, "%s is named by two apkg records (%s, %s)", path, r->name, r->other);
		return refuse(k, 1, m);
	}
	if (r->size != len || strcmp(r->sha256, sha)) {
		/* the package by its catalog name, the one apkg installs by; the
		 * record's file name (its pkginst) when it has no name line.  At
		 * most 79 + 60 + 60 + 111 = 310 bytes (path[80], %.60s) */
		const char *pk = r->pkg[0] ? r->pkg : r->name;

		sprintf(m, "%s differs from what package %s installed: changed by hand or by a bare pkgadd; "
		    "reinstall it with apkg (apkg -f install %s)", path, pk, pk);
		return refuse(k, 1, m);
	}
	/* the signature hook (60 §4): require-signature does not exist in 1.1,
	 * so verified=no passes */
	return KS_OK;
}

/*
 * An ET_REL kernel's bss: its allocated NOBITS sections and its COMMON
 * symbols, each aligned, which the loader places past the image (as
 * loader/common/rel.c lays them out).  0 for anything else.
 */
static ax_u32
etrel_bss(const ax_u8 *k, ax_u32 len)
{
	ax_u32 shoff, shnum, i, j, n = 0;

#define KG16(p)	((ax_u32)(p)[0] << 8 | (ax_u32)(p)[1])
#define KG32(p)	(KG16(p) << 16 | KG16((p) + 2))
	if (len < 52 || memcmp(k, "\177ELF", 4) || KG16(k + 16) != 1)
		return 0;
	shoff = KG32(k + 32);
	shnum = KG16(k + 48);
	if (KG16(k + 46) != 40 || shoff > len || shnum * 40 > len - shoff)
		return 0;
	for (i = 0; i < shnum; i++) {
		const ax_u8 *s = k + shoff + 40 * i;
		ax_u32 al = KG32(s + 32) ? KG32(s + 32) : 1;

		if (KG32(s + 4) == 8 && (KG32(s + 8) & 2))		/* NOBITS, ALLOC */
			n = (n + al - 1) / al * al + KG32(s + 20);
		if (KG32(s + 4) == 2 && KG32(s + 16) <= len && KG32(s + 20) <= len - KG32(s + 16))
			for (j = 0; j < KG32(s + 20) / 16; j++) {	/* SYMTAB: COMMONs */
				const ax_u8 *y = k + KG32(s + 16) + 16 * j;

				if (KG16(y + 14) == 0xfff2) {
					ax_u32 ca = KG32(y + 4) ? KG32(y + 4) : 1;

					n = (n + ca - 1) / ca * ca + KG32(y + 8);
				}
			}
	}
#undef KG16
#undef KG32
	return n;
}

static int ro_medium;	/* kb_spec: a read-only medium's generation (gate 3) */

/* the oldest loader that may boot a new generation: the primary, and the
 * secondary as well while a new primary is on trial (gate 7) */
static ax_u32
loader_ver(const struct ks *k)
{
	ax_u32 ver = k->hdr.boot2[0].ver;

	if ((k->hdr.flags & AXF_LDRTRIAL) && k->hdr.boot2[1].len && k->hdr.boot2[1].ver < ver)
		ver = k->hdr.boot2[1].ver;
	return ver;
}

/*
 * A generation with nroot root-class records needs loader version 3,
 * the boot2 that places them (10 §5.1): its loader-min is raised,
 * and gate 7 refuses it on a store whose loader is older, at compose
 * time rather than with L9 at boot.  Gate 4 refuses a kernel whose arena
 * is not 16-aligned (C3-3 version 5): boot2 binds on 256 and aligns each
 * module within the arena, so such a kernel could never start one.
 */
static int
root_loader(struct ks *k, struct kb_kernel *kk, int nroot)
{
	char m[200];

	if (!nroot)
		return KS_OK;
	if (kk->arena_off & 15) {
		sprintf(m, "the kernel's arena is at image offset 0x%08lx, not a multiple of 16: "
			"no root-class module can start on 16 there (an identity record older "
			"than C3-3 version 5)", (unsigned long)kk->arena_off);
		return refuse(k, 4, m);
	}
	if (kk->loader_min < AX_LOADER_ROOT)
		kk->loader_min = AX_LOADER_ROOT;
	if (loader_ver(k) < AX_LOADER_ROOT) {
		sprintf(m, "the generation carries root-class modules, which need loader version %d; "
			"the installed loader is version %lu: run kbootset loader-install first",
			AX_LOADER_ROOT, (unsigned long)loader_ver(k));
		return refuse(k, 7, m);
	}
	return KS_OK;
}

static int
nroot_mods(void);

/*
 * The kernel's symbol block (C3-2, the sidecar's ksym=): the names a
 * module may import from this kernel, with their tier.  Found by binding
 * the kernel as boot2 does (the loader's layout) and reading the block at
 * its image offset.  Only the names are read, so the bind address does not
 * matter.
 */
static ax_u8 *kblk;
static ax_u32 kblklen;

/* the value of the global (or weak) symbol name in the ELF namelist nl,
 * or 0: a kernel may carry the name as file statics too (delay on the k30
 * cut 68030-261027-18), and the namelist puts its locals first */
static ax_u32
nl_value(const ax_u8 *nl, ax_u32 len, const char *name)
{
	ax_u32 shoff = AX_GET32(nl + 32), shnum = AX_GET16(nl + 48), i, k, so, sz, st, stsz, nm;

	for (i = 1; i < shnum && shoff + 40 * (i + 1) <= len; i++) {
		const ax_u8 *s = nl + shoff + 40 * i, *t;

		if (AX_GET32(s + 4) != 2 || AX_GET32(s + 24) >= shnum)
			continue;
		t = nl + shoff + 40 * AX_GET32(s + 24);
		so = AX_GET32(s + 16), sz = AX_GET32(s + 20), st = AX_GET32(t + 16), stsz = AX_GET32(t + 20);
		if (so > len || sz > len - so || st > len || stsz > len - st)
			return 0;
		for (k = 1; k < sz / 16; k++) {
			nm = AX_GET32(nl + so + 16 * k);
			if (nm < stsz && (nl[so + 16 * k + 12] >> 4) != 0 &&
			    !strcmp((const char *)nl + st + nm, name))
				return AX_GET32(nl + so + 16 * k + 4);
		}
	}
	return 0;
}

/*
 * The two gates that read inside the kernel image: the symbol block above
 * and the kernel's own build id, the string kinfo and uname -m read (C3-3
 * section 3: buildid on k46 (ET_REL), kinfo_buildid on k30 through its
 * unix.sym, without the leading blanks a stamp may write).  Both need the
 * image's layout, which ax_rel gives by relocating, and neither reads a
 * relocated word.  So the kernel is relocated in place, once, both are
 * read, and its bytes are read again from its file into the same buffer
 * and checked against their CRC-32: no second kernel-sized buffer at the
 * gates, the peak of a build's memory.  own gets the build id ("" when
 * the kernel has none to compare).
 */
static int
kernel_probe(struct ks *k, const char *root, const char *kpath, const struct kb_kernel *kk,
	     ax_u8 *kernel, ax_u32 klen, char *own, size_t cap)
{
	struct kb_layout lay;
	struct ax_bootdata bd;
	struct ax_relerr er;
	ax_u8 *sym = 0, *nl = 0;
	ax_u32 slen = 0, nlen, v = 0, o, a, crc, i;
	char path[40], why[120];
	int rel, rc = KS_OK;
	FILE *f;

	free(kblk);
	kblk = 0;
	own[0] = 0;
	if (kk->build[0] && (!kk->brel || !strncmp(kk->sym, "unix.sym ", 9))) {
		if (kk->brel) {
			sprintf(path, "/stand/%.3s/unix.sym", kk->line);
			sym = slurp(under(root, path), &slen);
		}
		/* the namelist from the raw kernel (ET_REL) or unix.sym (brel) */
		if ((!kk->brel || sym) &&
		    kb_namelist(sym ? 0 : kernel, sym ? 0 : klen, sym, slen, 0x08000000UL, 0, &lay, &nl,
				&nlen, why) == 0)
			v = nl_value(nl, nlen, kk->brel ? "kinfo_buildid" : "buildid");
		free(sym);
		free(nl);
	}
	if (!kk->has_ksym && !v)
		return KS_OK;		/* a static kernel and no build id: nothing to read */
	crc = ax_crc32(k->crctab, kernel, klen);
	rel = ax_rel(kernel, klen, 0x08000000UL, 1, &bd, &er) == AXR_OK;
	if (rel && kk->has_ksym) {
		a = 0x08000000UL + kk->ksym_off;
		o = 0;
		/* as boot2's img(): a brel is one image, its data inside "text" */
		if (bd.dsize && a >= bd.dvaddr && a - bd.dvaddr + kk->ksym_len <= bd.dsize)
			o = bd.doffset + (a - bd.dvaddr) + 1;
		else if (!bd.dsize && a >= bd.tvaddr && a - bd.tvaddr + kk->ksym_len <= bd.tsize)
			o = bd.toffset + (a - bd.tvaddr) + 1;
		if (o-- && kk->ksym_len >= 40 && o + kk->ksym_len <= klen &&
		    AX_GET32(kernel + o) == 0x4b53594dUL && AX_GET32(kernel + o + 4) == 2) {
			if ((kblk = ks_alloc(kk->ksym_len, "the kernel's symbol block")) == 0)
				rc = KS_EIO;
			else {
				memcpy(kblk, kernel + o, kk->ksym_len);
				kblklen = kk->ksym_len;
			}
		}
	}
	if (rel && v) {
		o = 0;
		if (bd.dsize && v >= bd.dvaddr && v - bd.dvaddr < bd.dsize)
			o = bd.doffset + (v - bd.dvaddr) + 1;
		else if (!bd.dsize && v >= bd.tvaddr && v - bd.tvaddr < bd.tsize)
			o = bd.toffset + (v - bd.tvaddr) + 1;
		if (o--) {
			while (o < klen && kernel[o] == ' ')
				o++;
			for (i = 0; i + 1 < cap && o + i < klen && kernel[o + i]; i++)
				own[i] = (char)kernel[o + i];
			own[i] = 0;
		}
	}
	/* the raw bytes again, as gate 1 hashed them */
	if ((f = fopen(under(root, kpath), "rb")) == 0 || fread(kernel, 1, klen, f) != klen ||
	    getc(f) != EOF || ax_crc32(k->crctab, kernel, klen) != crc) {
		if (f)
			fclose(f);
		return refuse(k, 1, "the kernel changed while it was read: run kbootset again");
	}
	fclose(f);
	if (rc != KS_OK)
		return rc;
	if (kk->has_ksym && !kblk)
		return refuse(k, 2, "the sidecar's ksym= names no KSYM version 2 block in the kernel");
	return KS_OK;
}

/* the block exports name to a module of this tier (0 ddi, 1 core) */
static int
kblock_has(const char *name, int tier)
{
	ax_u32 n = AX_GET32(kblk + 8), so = AX_GET32(kblk + 12), st = AX_GET32(kblk + 16),
	       sz = AX_GET32(kblk + 20), i, nm;

	if (so > kblklen || n > (kblklen - so) / 16 || st > kblklen || sz > kblklen - st)
		return 0;
	for (i = 1; i < n; i++) {
		const ax_u8 *y = kblk + so + 16 * i;

		nm = AX_GET32(y);
		if (nm < sz && !strcmp((const char *)kblk + st + nm, name) && y[13] <= tier)
			return 1;
	}
	return 0;
}


/* every gate this module owns, for the kernel of line f->line; on success
 * *kernel holds the kernel's bytes (malloc'd) */
static int
gates(struct ks *k, const char *root, const struct kb_facts *f, const char *rootfs,
      struct kb_kernel *kk, ax_u8 **kernel, ax_u32 *klen)
{
	char kpath[32], spath[32], sha[65], m[400], own[48];
	struct kb_rec rk, rs;
	ax_u8 *side;
	ax_u32 slen, need, ver;
	int rc;

	*kernel = 0;
	if (f->line != 30 && f->line != 46)
		return refuse(k, 10, "the box's line is unknown (no kinfo): name --line on a host build");
	if ((rc = sidecar(k, root, f->line, kk)) != KS_OK)
		return rc;
	sprintf(m, "k%d", f->line);
	if (strcmp(kk->line, m)) {
		sprintf(m, "the kernel is for line %s, the box is k%d", kk->line, f->line);
		return refuse(k, 10, m);
	}
	/* 1: hash -- the kernel and its sidecar against the apkg records */
	sprintf(kpath, "/stand/k%d/unix", f->line);
	sprintf(spath, "/stand/k%d/kabi", f->line);
	if ((*kernel = slurp(under(root, kpath), klen)) == 0)
		return refuse(k, 1, "the kernel /stand/kNN/unix cannot be read");
	if ((side = slurp(under(root, spath), &slen)) == 0)
		return refuse(k, 1, "the sidecar cannot be read");
	rc = hashed(k, root, spath, side, slen, &rs, sha);
	free(side);
	if (rc == KS_OK)
		rc = hashed(k, root, kpath, *kernel, *klen, &rk, sha);
	if (rc == KS_OK && (strcmp(kk->sha256, sha) || kk->size != *klen))
		rc = refuse(k, 1, "the kernel does not match its own sidecar (size, sha256)");
	/* 2: kabi -- the sidecar against the record it was installed with; a
	 * brel kernel records no bss, so its sidecar must give it */
	if (rc == KS_OK && (!kk->kabi[0] || !kk->pin[0]))
		rc = refuse(k, 2, "the sidecar names no kabi or no compiler pin");
	kk->brel = *klen > 18 && (*kernel)[16] == 0xFF && (*kernel)[17] == 0x00;
	if (rc == KS_OK && kk->brel && !kk->bss)
		rc = refuse(k, 2, "the kernel is a brel, whose bss is not recorded, and its sidecar "
			    "gives no bss=");
	/* a module kernel: arena=, ident= and loader-min=2 together (C3-3 §3) */
	if (rc == KS_OK && (kk->has_arena != kk->has_ident ||
			    (kk->has_arena && (!kk->arena_cap || kk->loader_min < 2))))
		rc = refuse(k, 2, "a module kernel's sidecar gives arena=, ident= and loader-min=2 "
			    "together, a static kernel's none of them");
	if (rc == KS_OK)
		rc = kernel_probe(k, root, kpath, kk, *kernel, *klen, own, sizeof(own));
	if (rc == KS_OK && kk->build[0]) {	/* the sidecar's build= is the kernel's own (C3-3 3) */
		if (own[0] && strcmp(own, kk->build)) {
			sprintf(m, "the sidecar's build=%.47s is not the kernel's own build id %.47s (C3-3 "
				"section 3)", kk->build, own);
			rc = refuse(k, 2, m);
		}
	}
	if (rc == KS_OK && kk->has_arena && !kk->abi[0])
		rc = refuse(k, 2, "a module kernel's sidecar gives no abi= (the fingerprint, C3-3 "
			    "section 4)");
	if (rc == KS_OK && kk->abi[0] && (strlen(kk->abi) != 64 ||
					  strspn(kk->abi, "0123456789abcdef") != 64))
		rc = refuse(k, 2, "the sidecar's abi= is not a fingerprint (64 lowercase hex digits)");
	if (rc == KS_OK && (strcmp(rk.kabi, kk->kabi) || strcmp(rk.pin, kk->pin))) {
		sprintf(m, "the kernel's sidecar says kabi %s pin %s, its package record %s %s",
			kk->kabi, kk->pin, rk.kabi, rk.pin);
		rc = refuse(k, 2, m);
	}
	/* 3: the controllers must be known; whether the kernel or a
	 * root-class module drives them is closure()'s, after the modules.  A
	 * read-only medium's boot device is read by its loader (dos.library,
	 * trackdisk), never by the kernel: only the root controller counts
	 * (C2-4 §13) */
	if (rc == KS_OK && ro_medium && !f->rootdev[0])
		rc = refuse(k, 3, "the root disk's controller is unknown: name --rootdev");
	if (rc == KS_OK && !ro_medium && (!f->bootdev[0] || !f->rootdev[0]))
		rc = refuse(k, 3, "the boot or root disk's controller is unknown (no kinfo): "
			    "name --bootdev and --rootdev on a host build");
	(void)rootfs;
	/* 4: arena -- the whole root set against the capacity is ks_commit's,
	 * with the manifest it writes (C4-4 version 3) */
	/* 6: memory -- about twice the kernel, its bss, arena and RAM disk; an
	 * ET_REL kernel's bss is in its section headers, a brel's only in the
	 * sidecar's bss= */
	need = 2 * (*klen + (kk->brel ? kk->bss : etrel_bss(*kernel, *klen)) +
		    (kk->has_arena ? kk->arena_cap : 0));
	if (rc == KS_OK && !f->mem)
		rc = refuse(k, 6, "the box's fast memory is unknown (no kinfo): name --mem on a host build");
	if (rc == KS_OK && f->mem < need) {
		sprintf(m, "%lu bytes of fast memory, %lu needed", (unsigned long)f->mem, (unsigned long)need);
		rc = refuse(k, 6, m);
	}
	/* 7: loader -- the oldest loader that may boot it: the secondary as
	 * well while a new primary is on trial */
	ver = loader_ver(k);
	if (rc == KS_OK && ver < kk->loader_min) {
		sprintf(m, "the installed loader is version %lu, the kernel needs %lu: "
			"run kbootset loader-install first", (unsigned long)ver, (unsigned long)kk->loader_min);
		rc = refuse(k, 7, m);
	}
	if (rc != KS_OK) {
		free(*kernel);
		*kernel = 0;
	}
	return rc;
}

/*
 * Module members (docs/contracts/C3-5-module-member.md section 2): every
 * module object under /etc/conf/mod.d, unless its modreg file says
 * disable, through gates 1 to 3; the records in manifest order.
 */
struct kb_mod {
	struct km_info i;
	ax_u8 *data;
	ax_u32 size;
	char sha[65];
	int np;
	char pv[KM_MAXPARAM][64];	/* each declared parameter's value */
	char dv[KM_MAXPARAM][64];	/* its declared default, in the same form */
	int placed;
	ax_u32 bss;			/* root class: its tail (km_tail, C3-5 §3) */
	int safe;			/* root class: in the safe-mode set (C4-4 §2) */
};
static struct kb_mod mods[AXM_MAXMOD];
static int nmods;

/*
 * Every parameter of the modules being composed or committed at its
 * declared default, as the record "<module>.<name>=<value>" would say it
 * (C3-5 section 2).  No record is written for one, and same_as_gen takes a
 * record that says one, as an older kbootset wrote them, for no record: a
 * module applies its own default to a name its parameter string lacks
 * (C3-6 section 1.1).
 */
static char pdefs[AXM_MAXMOD * KM_MAXPARAM][16 + 32 + 64];
static int npdefs;

static void
pdef_add(const struct km_info *mi)
{
	char v[64];
	int j;

	for (j = 0; j < mi->nparam && npdefs < AXM_MAXMOD * KM_MAXPARAM; j++)
		if (!km_value(&mi->param[j], mi->param[j].def, v))
			sprintf(pdefs[npdefs++], "%.15s.%.31s=%.63s", mi->name, mi->param[j].name, v);
}

static int
pdef_is(const char *rec)
{
	int i;

	for (i = 0; i < npdefs; i++)
		if (!strcmp(pdefs[i], rec))
			return 1;
	return 0;
}

struct def {
	const char *name;
	int found;
};

static int
def_one(void *ctx, const char *name, int undef)
{
	struct def *d = ctx;

	if (!undef && !strcmp(name, d->name))
		d->found = 1;
	return d->found;
}

/* module m defines the global name */
static int
defines(const struct kb_mod *m, const char *name)
{
	struct def d;
	char why[128];

	d.name = name, d.found = 0;
	return km_syms(m->data, m->size, def_one, &d, why) == 0 && d.found;
}

struct imp {
	const struct kb_mod *md;
	int tier, nmiss;
	char miss[300];
};

static int named(const char *list, const char *name);

/* one import of md: from a module it depends on, else from the kernel's block */
static int
imp_one(void *ctx, const char *name, int undef)
{
	struct imp *c = ctx;
	int j;

	if (!undef || kblock_has(name, c->tier))
		return 0;
	for (j = 0; j < nmods; j++)
		if (named(c->md->i.depend, mods[j].i.name) && defines(&mods[j], name))
			return 0;
	if (c->nmiss++ < 6 && strlen(c->miss) + strlen(name) + 2 < sizeof(c->miss))
		sprintf(c->miss + strlen(c->miss), "%s%s", c->miss[0] ? ", " : "", name);
	return 0;
}

/* every module md names in depend= is in the generation */
static int
deps_present(const struct kb_mod *md)
{
	const char *p = md->i.depend;
	int j;

	while (*p) {
		size_t len = strcspn(p, ",");

		for (j = 0; j < nmods && (strlen(mods[j].i.name) != len ||
					 strncmp(mods[j].i.name, p, len)); j++)
			;
		if (j == nmods)
			return 0;
		p += len + (p[len] == ',');
	}
	return 1;
}

/*
 * Gate 2, the imports: every undefined global of every module in the
 * generation comes from a module it depends on or from the kernel's
 * symbol block, a core-tier name only for a core-tier module (C3-2).
 * Otherwise the core would refuse it at link, in the boot, with error 165.
 * A module whose dependency is absent is left to gate 3, which names the
 * dependency: its missing names are most likely that module's.
 */
static int
imports(struct ks *k, const struct kb_kernel *kk)
{
	struct imp c;
	char m[600], why[128];
	int i;

	for (i = 0; kblk && i < nmods; i++) {
		if (!deps_present(&mods[i]))
			continue;
		memset(&c, 0, sizeof(c));
		c.md = &mods[i];
		c.tier = !strcmp(mods[i].i.tier, "core");
		if (km_syms(mods[i].data, mods[i].size, imp_one, &c, why)) {
			sprintf(m, "module %.15s: %.120s", mods[i].i.name, why);
			return refuse(k, 2, m);
		}
		if (c.nmiss) {
			sprintf(m, "module %.15s imports %d name(s) kernel %.47s (kabi %.23s) does not "
				"export: %s%s; it needs a newer kernel cut", mods[i].i.name, c.nmiss,
				kk->build[0] ? kk->build : "?", kk->kabi, c.miss, c.nmiss > 6 ? ", ..." : "");
			return refuse(k, 2, m);
		}
	}
	return KS_OK;
}

static void
mods_free(void)
{
	int i;

	for (i = 0; i < nmods; i++)
		free(mods[i].data);
	nmods = 0;
}

/* gate 2 for one module against the kernel (C3-1 section 3) */
/* the minor of a kabi tag (k46.1.4 -> 4), or -1 */
static long
kabi_minor(const char *t)
{
	const char *d = strchr(t, '.');
	char *e;

	if (d == 0 || (d = strchr(d + 1, '.')) == 0)
		return -1;
	return strtol(d + 1, &e, 10);
}

static int
mod_gate2(struct ks *k, const struct kb_kernel *kk, const struct km_info *mi)
{
	char m[300];
	const char *a = mi->kabi, *b = kk->kabi;
	size_t fa = strcspn(a, "."), fb = strcspn(b, ".");
	long ma, mb, na, nb;
	char *e;

	ma = strtol(a + fa + (a[fa] != 0), &e, 10);
	na = *e == '.' ? strtol(e + 1, &e, 10) : -1;
	mb = strtol(b + fb + (b[fb] != 0), &e, 10);
	nb = *e == '.' ? strtol(e + 1, &e, 10) : -1;
	if (fa != fb || strncmp(a, b, fa) || ma != mb || na < 0 || nb < 0 || na > nb) {
		sprintf(m, "module %.15s is built for kabi %s, the kernel is %s", mi->name, a, b);
		return refuse(k, 2, m);
	}
	if (strcmp(mi->cc, kk->pin)) {
		sprintf(m, "module %.15s is built with %s, the kernel with %s", mi->name, mi->cc, kk->pin);
		return refuse(k, 2, m);
	}
	if (!strcmp(mi->tier, "core") && strcmp(mi->build, kk->build)) {
		sprintf(m, "core-tier module %.15s is built for kernel %s, this one is %s", mi->name,
			mi->build, kk->build);
		return refuse(k, 2, m);
	}
	return KS_OK;
}

/*
 * modreg.d, then modreg.local.d (C3-5 section 1): disable, the parameter
 * values, a later line winning, and in modreg.local.d only `safe` on a
 * boot-class module: the local mark that it loads in safe mode too
 * (C4-4 section 2), its boot-class dependencies with it.  Between the two,
 * for a module whose match= lists mobo:z3660-window and which declares a
 * parameter `fixed`, the one setting all such modules share:
 * modreg.local.d/z3660-window, `param fixed=<value>` lines only, which
 * the module's own modreg.local.d file overrides (C3-5 section 2).
 */
#define KB_ZWIN	"/etc/conf/modreg.local.d/z3660-window"

static int
modreg(struct ks *k, const char *root, struct kb_mod *md, int *disabled)
{
	char p[96], line[300], m[400], v[64];
	int d, j, zwin;
	FILE *f;

	for (j = 0; j < md->i.nparam && strcmp(md->i.param[j].name, "fixed"); j++)
		;
	zwin = j < md->i.nparam && listed(md->i.match, "mobo:z3660-window");
	for (d = 0; d < 3; d++) {
		if (d == 1 && !zwin)
			continue;
		if (d == 1)
			strcpy(p, KB_ZWIN);
		else
			sprintf(p, "%s%.15s", d ? "/etc/conf/modreg.local.d/" : "/etc/conf/modreg.d/",
				md->i.name);
		if ((f = fopen(under(root, p), "r")) == 0)
			continue;
		while (fgets(line, sizeof(line), f)) {
			char *s = line, *eq;

			line[strcspn(line, "#\n")] = 0;
			while (*s == ' ' || *s == '\t')
				s++;
			if (!*s)
				continue;
			if (d != 1 && !strncmp(s, "disable", 7) && !s[7 + strspn(s + 7, " \t")]) {
				*disabled = 1;
				continue;
			}
			if (d != 1 && !strncmp(s, "safe", 4) && !s[4 + strspn(s + 4, " \t")]) {
				if (d == 0 || strcmp(md->i.cls, "boot")) {
					fclose(f);
					sprintf(m, "%s: safe is the administrator's mark for a boot-class module, "
						"in /etc/conf/modreg.local.d only", p);
					return refuse(k, 2, m);
				}
				md->safe = 1;
				continue;
			}
			if (strncmp(s, "param ", 6) || !(eq = strchr(s + 6, '='))) {
				fclose(f);
				if (d == 1)
					sprintf(m, "%s: %.60s: only param fixed=<value> belongs here", p, s);
				else
					sprintf(m, "%s: %.60s: neither param <name>=<value>, disable nor safe", p, s);
				return refuse(k, 2, m);
			}
			*eq = 0;
			for (s += 6; *s == ' '; s++)
				;
			eq[1 + strcspn(eq + 1, " \t\r")] = 0;
			for (j = 0; j < md->i.nparam && strcmp(md->i.param[j].name, s); j++)
				;
			if (d == 1 && strcmp(s, "fixed")) {
				fclose(f);
				sprintf(m, "%s: param %.31s: only param fixed=<value> belongs here", p, s);
				return refuse(k, 2, m);
			}
			if (j == md->i.nparam) {
				fclose(f);
				sprintf(m, "%s: module %s declares no parameter %.31s", p, md->i.name, s);
				return refuse(k, 2, m);
			}
			if (km_value(&md->i.param[j], eq + 1, v)) {
				fclose(f);
				sprintf(m, "%s: %.40s=%.60s is not a valid %s value for module %s", p, s,
					eq + 1, md->i.param[j].type, md->i.name);
				return refuse(k, 2, m);
			}
			strcpy(md->pv[j], v);
		}
		fclose(f);
	}
	return KS_OK;
}

static int
by_name(const void *a, const void *b)
{
	return strcmp(((const struct kb_mod *)a)->i.name, ((const struct kb_mod *)b)->i.name);
}

/* the name is in the comma-separated list */
static int
named(const char *list, const char *name)
{
	size_t n = strlen(name);

	while (*list) {
		size_t len = strcspn(list, ",");

		if (len == n && !strncmp(list, name, n))
			return 1;
		list += len + (list[len] == ',');
	}
	return 0;
}
/*
 * a module's match= names the controller whose key is key: the key itself,
 * or its stand-in.  The Buddha is zorro:1212:00, a key a core without
 * patch 0055 refuses, so its module lists mobo:buddha instead until
 * kernels with that patch ship (C4-2 section 8.2)
 */
static int
names_ctl(const char *match, const char *key)
{
	return listed(match, key) || (listed("zorro:1212:00", key) && listed(match, "mobo:buddha"));
}

/*
 * The modules for kernel kk, gates 1-3 (C3-5 section 2); their records,
 * paths under /stand/gen/<id>/mod/, into tail (cap bytes): boot class in
 * depend order, then demand class, then the param records.  mods[] keeps
 * the objects for mods_copy.
 */
/*
 * Gate 3, the closure: the root disk's controller -- and, on a writable
 * store, the boot disk's -- is driven by the kernel (its sidecar's root=)
 * or by a root-class module whose match= names it, and the root
 * filesystem is the kernel's (rootfs=) or a root-class module of that
 * name (C4-2, C4-4).  n root-class modules, their names and match= keys.
 */
#define KB_RNAME	16
#define KB_RMATCH	256

static int
covered(const char *keys, const char *key, int n, char (*match)[KB_RMATCH])
{
	int i;

	if (listed(keys, key))
		return 1;
	for (i = 0; i < n; i++)
		if (names_ctl(match[i], key))
			return 1;
	return 0;
}

static int
closure(struct ks *k, const struct kb_facts *f, const struct kb_kernel *kk, const char *rootfs,
	int n, char (*name)[KB_RNAME], char (*match)[KB_RMATCH])
{
	char m[800];
	int i;

	if (!ro_medium && !covered(kk->root, f->bootdev, n, match)) {
		sprintf(m, "the kernel has no driver for the boot disk's controller %s (it has %s), "
			"and no root-class module names it", f->bootdev, kk->root[0] ? kk->root : "none");
		return refuse(k, 3, m);
	}
	if (!covered(kk->root, f->rootdev, n, match)) {
		sprintf(m, "the kernel has no driver for the root disk's controller %s (it has %s), "
			"and no root-class module names it", f->rootdev, kk->root[0] ? kk->root : "none");
		return refuse(k, 3, m);
	}
	for (i = 0; i < n && strcmp(name[i], rootfs); i++)
		;
	if (i == n && !listed(kk->rootfs, rootfs)) {
		sprintf(m, "the kernel cannot mount a %s root (it has %s), and no root-class module is "
			"that filesystem", rootfs[0] ? rootfs : "(unknown)",
			kk->rootfs[0] ? kk->rootfs : "none");
		return refuse(k, 3, m);
	}
	return KS_OK;
}

static char rnames[AXM_MAXMOD][KB_RNAME], rmatch[AXM_MAXMOD][KB_RMATCH];

/* the first of a module's match= keys that the kernel's own root= list
 * names (a controller it drives statically), or 0 */
static const char *
drives(const char *kroot, const char *match)
{
	static char key[64];
	const char *p = match;
	size_t n;

	while (*p) {
		n = strcspn(p, ",");
		sprintf(key, "%.*s", (int)(n < 63 ? n : 63), p);
		if (key[0] && listed(kroot, key))
			return key;
		p += n + (p[n] == ',');
	}
	return 0;
}

/* how many of mods[] are root class */
static int
nroot_mods(void)
{
	int i, n = 0;

	for (i = 0; i < nmods; i++)
		n += !strcmp(mods[i].i.cls, "root");
	return n;
}

/* the closure over mods[]'s root-class modules */
static int
mods_closure(struct ks *k, const struct kb_facts *f, const struct kb_kernel *kk, const char *rootfs)
{
	int i, n = 0;

	for (i = 0; i < nmods; i++)
		if (!strcmp(mods[i].i.cls, "root")) {
			sprintf(rnames[n], "%.15s", mods[i].i.name);
			sprintf(rmatch[n++], "%.255s", mods[i].i.match);
		}
	return closure(k, f, kk, rootfs, n, rnames, rmatch);
}

/*
 * The modules into tail: root class first (their records with a
 * placeholder at=, which kbootset commit turns into store members; for a
 * medium's spec, mkstore's `module NAME root FILE attrs` lines), then boot
 * class in depend order, then demand class, then the param records.
 * f and rootfs mark the safe-mode set (C4-4 version 3 §2).
 */
static int
modules(struct ks *k, const char *root, const struct kb_kernel *kk, ax_u32 id, char *tail,
	size_t cap, const struct kb_facts *f, const char *rootfs, int media, int deflate)
{
	DIR *dd;
	struct dirent *e;
	struct kb_rec r;
	char path[80], m[400], rec[600], sha[65], why[128];
	int i, j, n, rc = KS_OK, cls, order[AXM_MAXMOD], nparam = 0;
	size_t tl = 0;

	mods_free();
	npdefs = 0;
	tail[0] = 0;
	if ((dd = opendir(under(root, "/etc/conf/mod.d"))) == 0)
		return KS_OK;			/* no module package installed */
	while (rc == KS_OK && (e = readdir(dd)) != 0) {
		struct kb_mod *md = &mods[nmods];
		int disabled = 0;

		if (e->d_name[0] == '.')
			continue;
		if (nmods == AXM_MAXMOD) {
			rc = refuse(k, 0, "more than 32 module packages: over the manifest's limit");
			break;
		}
		memset(md, 0, sizeof(*md));
		sprintf(path, "/etc/conf/mod.d/%.40s", e->d_name);
		if ((md->data = slurp(under(root, path), &md->size)) == 0) {
			sprintf(m, "%s cannot be read", path);
			rc = refuse(k, 1, m);
			break;
		}
		nmods++;
		if ((rc = hashed(k, root, path, md->data, md->size, &r, sha)) != KS_OK)
			break;
		strcpy(md->sha, sha);
		if (km_read(md->data, md->size, &md->i, why)) {
			sprintf(m, "%s: %.120s", path, why);
			rc = refuse(k, 2, m);
			break;
		}
		if (strcmp(md->i.name, e->d_name)) {
			sprintf(m, "%s names itself %.15s: the file name is the module's name", path,
				md->i.name);
			rc = refuse(k, 2, m);
			break;
		}
		if ((rc = mod_gate2(k, kk, &md->i)) != KS_OK)
			break;
		/* the root filesystem's module, boot or demand class elsewhere, is
		 * root class on a generation that roots on it: the core links a
		 * filesystem module from the arena only for the manifest's rootfs
		 * (C4-4 section 1.3) */
		if ((!strcmp(md->i.cls, "boot") || !strcmp(md->i.cls, "demand")) && md->i.fs[0] &&
		    rootfs && !strcmp(md->i.fs, rootfs)) {
			strcpy(md->i.cls, "root");
			if (!md->i.match[0])	/* a filesystem needs no board */
				strcpy(md->i.match, "always");
		}
		if (!strcmp(md->i.cls, "root") && km_tail(md->data, md->size, &md->bss, why)) {
			sprintf(m, "%s: %.120s", path, why);
			rc = refuse(k, 2, m);
			break;
		}
		for (j = 0; j < md->i.nparam; j++)
			if (km_value(&md->i.param[j], md->i.param[j].def, md->pv[j])) {
				sprintf(m, "module %.15s: its own default %s=%s is not a valid %s value",
					md->i.name, md->i.param[j].name, md->i.param[j].def,
					md->i.param[j].type);
				rc = refuse(k, 2, m);
				break;
			} else
				strcpy(md->dv[j], md->pv[j]);
		if (rc == KS_OK)
			rc = modreg(k, root, md, &disabled);
		if (rc == KS_OK && disabled) {
			free(md->data);
			nmods--;
		} else if (rc == KS_OK)
			pdef_add(&md->i);
	}
	closedir(dd);
	if (rc == KS_OK)
		rc = imports(k, kk);
	if (rc != KS_OK) {
		mods_free();
		return rc;
	}
	qsort(mods, (size_t)nmods, sizeof(mods[0]), by_name);

	/* gate 3: class, match, majors, depend; first the registry's rows,
	 * which the manifest carries: one past a switch would make the core
	 * refuse the whole table */
	{
		const char *nm;
		int t, n;

		for (i = 0; rc == KS_OK && (nm = km_entry(i, &t, &n)) != 0; i++)
			if (n >= (t == 'c' ? KB_CDEVCNT : KB_BDEVCNT))
				sprintf(m, "the registry's row %c %d (%.15s) is past the kernel's switch",
					t, n, nm), rc = refuse(k, 3, m);
	}
	for (i = 0; i < nmods && rc == KS_OK; i++) {
		struct km_info *mi = &mods[i].i;
		const char *p = mi->majors, *key;
		int isroot = !strcmp(mi->cls, "root");

		if (isroot && !kk->has_arena)
			sprintf(m, "module %.15s is root class: the kernel has no arena (a static kernel)",
				mi->name), rc = refuse(k, 3, m);
		else if (isroot && !mi->match[0])
			sprintf(m, "root-class module %.15s has no match=", mi->name), rc = refuse(k, 3, m);
		else if (isroot && !strcmp(mi->unload, "allowed"))
			sprintf(m, "root-class module %.15s says unload=allowed: a root module is pinned "
				"(C4-2 section 1)", mi->name), rc = refuse(k, 3, m);
		else if (isroot && (key = drives(kk->root, mi->match)) != 0)
			sprintf(m, "root-class module %.15s is for %.40s, which the kernel drives itself "
				"(its sidecar's root=): two drivers on one board (C4-4 section 4)", mi->name,
				key), rc = refuse(k, 3, m);
		else if (!isroot && strcmp(mi->cls, "boot") && strcmp(mi->cls, "demand"))
			sprintf(m, "module %.15s has class %s", mi->name, mi->cls), rc = refuse(k, 3, m);
		else if (!strcmp(mi->cls, "boot") && !mi->match[0])
			sprintf(m, "boot-class module %.15s has no match= (one that needs no board says "
				"match=always)", mi->name), rc = refuse(k, 3, m);
		else if (!strcmp(mi->cls, "demand") && !mi->majors[0] && !mi->fs[0])
			sprintf(m, "demand-class module %.15s has no majors= and no fs=: nothing would load it",
				mi->name), rc = refuse(k, 3, m);
		else if (!strcmp(mi->cls, "demand") && mi->majors[0] && mi->fs[0])
			sprintf(m, "demand-class module %.15s has majors= and fs=: it loads by one of them",
				mi->name), rc = refuse(k, 3, m);
		else if (!strcmp(mi->cls, "demand") && mi->fs[0] && kabi_minor(kk->kabi) < 4)
			sprintf(m, "demand-class filesystem %.15s needs a kernel that loads a filesystem at "
				"its first mount, kabi minor 4 or later (the kernel is %s)", mi->name, kk->kabi),
				rc = refuse(k, 3, m);
		for (j = 0; rc == KS_OK && mi->fs[0] && j < i; j++)
			if (!strcmp(mods[j].i.fs, mi->fs))
				sprintf(m, "modules %.15s and %.15s are both filesystem type %.15s",
					mods[j].i.name, mi->name, mi->fs), rc = refuse(k, 3, m);
		while (rc == KS_OK && *p) {
			char *q;
			long maj = (p[0] == 'c' || p[0] == 'b') && p[1] == ':' ? strtol(p + 2, &q, 10) : -1;
			const char *own;

			if (maj < 0 || (*q && *q != ',')) {
				sprintf(m, "module %.15s: majors=%s is malformed", mi->name, mi->majors);
				rc = refuse(k, 3, m);
			} else if (p[0] == 'b' && !isroot) {
				sprintf(m, "module %.15s: a block major needs a root-class module, which is "
					"pinned (core patch 0031)", mi->name);
				rc = refuse(k, 3, m);
			} else if ((own = km_owner(p[0], (int)maj)) == 0 || strcmp(own, mi->name)) {
				sprintf(m, "module %.15s: major %c:%ld is %s", mi->name, p[0], maj,
					own ? "registered to another module" : "not in the registry");
				rc = refuse(k, 3, m);
			} else if (kernrow(p[0], maj)) {
				sprintf(m, "module %.15s: major %c:%ld is a row the kernel's own switch fills",
					mi->name, p[0], maj);
				rc = refuse(k, 3, m);
			} else
				p = *q ? q + 1 : q;
		}
		for (p = mi->depend; rc == KS_OK && *p; ) {
			size_t len = strcspn(p, ",");

			for (j = 0; j < nmods && (strlen(mods[j].i.name) != len ||
						 strncmp(mods[j].i.name, p, len)); j++)
				;
			if (j == nmods) {
				sprintf(m, "module %.15s depends on %.*s, which is not in the generation",
					mi->name, (int)(len > 15 ? 15 : len), p);
				rc = refuse(k, 3, m);
			} else if (isroot && strcmp(mods[j].i.cls, "root")) {
				sprintf(m, "root-class module %.15s depends on %.15s, which is not root class",
					mi->name, mods[j].i.name);
				rc = refuse(k, 3, m);
			}
			p += len + (p[len] == ',');
		}
	}

	/* the order: each module after its dependencies, root class, then
	 * boot class, then demand class, names breaking ties */
	for (n = 0, cls = 0; cls < 3 && rc == KS_OK; cls++) {
		int progress = 1;

		while (progress) {
			progress = 0;
			for (i = 0; i < nmods; i++) {
				int ready = 1;

				if (mods[i].placed || strcmp(mods[i].i.cls, cls == 0 ? "root" : cls == 1 ?
								     "boot" : "demand"))
					continue;
				for (j = 0; j < nmods; j++)
					if (!mods[j].placed && j != i && named(mods[i].i.depend, mods[j].i.name))
						ready = 0;
				if (ready) {
					mods[i].placed = 1;
					order[n++] = i;
					progress = 1;
					break;
				}
			}
		}
	}
	if (rc == KS_OK && n != nmods) {
		for (i = 0; i < nmods && mods[i].placed; i++)
			;
		sprintf(m, "module %.15s: its depend= closure has a cycle%s", mods[i].i.name,
			!strcmp(mods[i].i.cls, "boot") ? " or a demand-class dependency" : "");
		rc = refuse(k, 3, m);
	}

	/* the safe-mode set: the root controller's module, the root
	 * filesystem's, and the root-class modules they depend on.  On a
	 * RAM-disk root the controller is the RAM disk: the module that owns
	 * block major 20 (C4-3 section 1) */
	for (i = 0; i < nmods && rc == KS_OK; i++)
		if (!strcmp(mods[i].i.cls, "root") &&
		    (names_ctl(mods[i].i.match, f->rootdev) || !strcmp(mods[i].i.name, rootfs) ||
		     (!strcmp(f->root, "ramdisk") && named(mods[i].i.majors, "b:20"))))
			mods[i].safe = 1;
	/* and every controller module ranked at or before the root's class,
	 * so the card numbers stay those of a normal boot (spec 70 section 4):
	 * sd orders by class, then base (C4-1 section 4), and the core
	 * links none whose board is absent.  The root's class is its module's,
	 * or a built-in controller's from its key */
	if (rc == KS_OK && strcmp(f->root, "ramdisk")) {
		int rk = 0;

		for (i = 0; i < nmods && !rk; i++)
			if (!strcmp(mods[i].i.cls, "root") && names_ctl(mods[i].i.match, f->rootdev))
				rk = rankof(mods[i].i.rank);
		if (!rk)
			rk = !strncmp(f->rootdev, "zorro:", 6) ? 2 : !strcmp(f->rootdev, "mobo:gayle") ? 4 :
			     !strncmp(f->rootdev, "mobo:", 5) ? 3 : 0;
		for (i = 0; i < nmods; i++)
			if (!strcmp(mods[i].i.cls, "root") && rankof(mods[i].i.rank) &&
			    rankof(mods[i].i.rank) <= rk)
				mods[i].safe = 1;
	}
	for (cls = 1; cls && rc == KS_OK; ) {
		for (cls = 0, i = 0; i < nmods; i++)
			for (j = 0; mods[i].safe && j < nmods; j++)
				if (!mods[j].safe && named(mods[i].i.depend, mods[j].i.name))
					mods[j].safe = cls = 1;
	}

	for (i = 0; i < n && rc == KS_OK; i++) {
		struct kb_mod *md = &mods[order[i]];
		int boot = !strcmp(md->i.cls, "boot"), isroot = !strcmp(md->i.cls, "root");

		if (isroot && media) {
			char p2[64];

			sprintf(p2, "/stand/gen/%lu/mod/%.15s", (unsigned long)id, md->i.name);
			sprintf(rec, "module %.15s root %.400s%s bss=%lu match=%s", md->i.name, under(root, p2),
				deflate ? " z=deflate" : "", (unsigned long)md->bss, md->i.match);
		} else if (isroot)
			sprintf(rec, "module %.15s root %lu at=0x10000 crc32=00000000 sha256=%s "
				"path=/stand/gen/%lu/mod/%s bss=%lu match=%s", md->i.name,
				(unsigned long)md->size, md->sha, (unsigned long)id, md->i.name,
				(unsigned long)md->bss, md->i.match);
		else
			sprintf(rec, "module %.15s %s %lu path=/stand/gen/%lu/mod/%s sha256=%s", md->i.name,
				md->i.cls, (unsigned long)md->size, (unsigned long)id, md->i.name, md->sha);
		if (boot)
			sprintf(rec + strlen(rec), " match=%s", md->i.match);
		else if (!isroot && md->i.fs[0])	/* loaded by its first mount (C4-6 section 5) */
			sprintf(rec + strlen(rec), " fs=%s", md->i.fs);
		else if (!isroot)
			sprintf(rec + strlen(rec), " majors=%s", md->i.majors);
		if (md->i.depend[0])
			sprintf(rec + strlen(rec), " depend=%s", md->i.depend);
		if ((isroot || boot) && md->safe)
			strcat(rec, " safe=1");
		if (!strcmp(md->i.tier, "core"))
			sprintf(rec + strlen(rec), " tier=core build=%s", md->i.build);
		if ((!media && strlen(rec) > AXM_MAXLINE) || tl + strlen(rec) + 2 > cap) {
			sprintf(m, "module %.15s: its record is longer than the manifest's 255 bytes",
				md->i.name);
			rc = refuse(k, 0, m);
			break;
		}
		tl += (size_t)sprintf(tail + tl, "%s\n", rec);
	}
	for (i = 0; i < n && rc == KS_OK; i++) {
		struct kb_mod *md = &mods[order[i]];

		for (j = 0; j < md->i.nparam && rc == KS_OK; j++) {
			if (!strcmp(md->pv[j], md->dv[j]))
				continue;	/* at its declared default: no record */
			sprintf(rec, "param %s.%s=%s", md->i.name, md->i.param[j].name, md->pv[j]);
			if (++nparam > AXM_MAXPARAM || strlen(rec) > AXM_MAXLINE || tl + strlen(rec) + 2 > cap)
				rc = refuse(k, 0, "the modules' parameters are over the manifest's limits "
					    "(32 param records other than declared defaults, of 255 bytes)");
			else
				tl += (size_t)sprintf(tail + tl, "%s\n", rec);
		}
	}
	if (rc != KS_OK)
		mods_free();
	return rc;
}

/* the composed objects into /stand/gen/<id>/mod/ (mkdirs made the parent) */
static int
mods_copy(struct ks *k, const char *root, ax_u32 id)
{
	char p[96];
	FILE *f;
	int i;

	if (!nmods)
		return KS_OK;
	sprintf(p, "/stand/gen/%lu/mod", (unsigned long)id);
	if (mkdir(under(root, p), 0755) != 0 && errno != EEXIST)
		return refuse(k, 0, "cannot create /stand/gen/<id>/mod");
	for (i = 0; i < nmods; i++) {
		sprintf(p, "/stand/gen/%lu/mod/%.15s", (unsigned long)id, mods[i].i.name);
		if ((f = fopen(under(root, p), "wb")) == 0 ||
		    fwrite(mods[i].data, 1, mods[i].size, f) != mods[i].size || fclose(f) != 0)
			return refuse(k, 0, "cannot write /stand/gen/<id>/mod/<name>");
	}
	return KS_OK;
}

static int
mkdirs(struct ks *k, const char *root, ax_u32 id)
{
	char p[64];

	if (mkdir(under(root, "/stand"), 0755) != 0 && errno != EEXIST)
		return refuse(k, 0, "cannot create /stand");
	if (mkdir(under(root, "/stand/gen"), 0755) != 0 && errno != EEXIST)
		return refuse(k, 0, "cannot create /stand/gen");
	sprintf(p, "/stand/gen/%lu", (unsigned long)id);
	if (mkdir(under(root, p), 0755) != 0 && errno != EEXIST)
		return refuse(k, 0, "cannot create /stand/gen/<id>");
	return KS_OK;
}

static int
put_text(struct ks *k, const char *root, ax_u32 id, const char *name, const char *text)
{
	char p[80];
	FILE *f;

	sprintf(p, "/stand/gen/%lu/%s", (unsigned long)id, name);
	if ((f = fopen(under(root, p), "w")) == 0 || fputs(text, f) < 0 || fclose(f) != 0)
		return refuse(k, 0, "cannot write /stand/gen/<id>");
	return KS_OK;
}

int
kb_check(struct ks *k, const char *root, void (*say)(const char *line))
{
	static struct ax_manifest m;
	struct kb_rec r;
	char line[600], sha[65], dsha[65], differs[120], kpath[32], *buf, *txt;
	ax_u8 *data;
	ax_u32 len;
	DIR *d;
	int i, j, bad = 0;

	differs[0] = 0;
	if ((d = opendir(under(root, "/var/apkg/kpkg"))) == 0) {
		sprintf(line, "no apkg records under %.400s: the root-side checks are skipped", root);
		say(line);
		return 0;
	}
	closedir(d);
	for (i = 0; i < k->ctl.ngen; i++) {
		const struct ax_gen *g = &k->ctl.gen[i];

		if ((buf = ks_manifest(k, g->id, &m)) == 0)
			continue;		/* ks_check reports it */
		for (j = 0; j < m.nmod; j++) {
			const struct ax_member *mb = &m.mod[j];

			if (mb->has_at || !mb->path)
				continue;
			if ((data = slurp(under(root, mb->path), &len)) == 0) {
				sprintf(line, "generation %lu module %s: %.300s %s", (unsigned long)g->id,
					mb->name, mb->path, ks_nomem.bytes ? "not read: not enough memory" :
					"missing");
				bad++;
			} else {
				hex(data, len, sha);
				free(data);
				if (mb->sha256 && strncmp(sha, mb->sha256, 64)) {
					sprintf(line, "generation %lu module %s: %.300s SHA-256 BAD",
						(unsigned long)g->id, mb->name, mb->path);
					bad++;
				} else {
					sprintf(line, "generation %lu module %s: %.300s ok", (unsigned long)g->id,
						mb->name, mb->path);
				}
			}
			say(line);
		}
		/* a module kernel's major table against this kbootset's registry */
		if (m.has_arena && (txt = ks_manifest_text(k, g->id)) != 0) {
			char want[2048], got[2048];

			want[0] = 0;
			majtable(want);
			majrows(txt, got, sizeof got);
			if (!got[0])
				sprintf(line, "generation %lu has no major table (an older kbootset composed it): "
					"a kernel that reads it refuses every major; kbootset build composes one",
					(unsigned long)g->id);
			else if (strcmp(got, want)) {
				/* row by row: an older registry's table (each of its rows a
				 * row of this one, only rows added since missing) is a note */
				char miss[300];

				if (majsub(got, want, miss, sizeof miss)) {
					sprintf(line, "generation %lu: its major table differs from this kbootset's "
						"registry", (unsigned long)g->id);
					bad++;
				} else
					sprintf(line, "generation %lu's major table predates the registry's%s (an "
						"older kbootset composed it): a module with %s does not load "
						"while generation %lu boots%s", (unsigned long)g->id, miss,
						strchr(miss + 1, ',') ? "those majors" : "that major",
						(unsigned long)g->id, g->state == AXG_PRISTINE ? "" :
						"; kbootset build composes a current one");
			} else
				sprintf(line, "generation %lu: major table ok", (unsigned long)g->id);
			say(line);
			free(txt);
		}
		/* the default generation against what is installed now */
		if (g->id == k->ctl.default_gen && m.line && m.kernel.sha256) {
			sprintf(kpath, "/stand/%.3s/unix", m.line);
			if ((data = slurp(under(root, kpath), &len)) == 0) {
				sprintf(line, "%s: %s", kpath,
					ks_nomem.bytes ? "not read: not enough memory" : "not installed");
				say(line);
			} else {
				hex(data, len, sha);
				free(data);
				if (record(root, kpath, &r) != 0 || strcmp(r.sha256, sha)) {
					sprintf(line, "%s differs from its apkg record (or has none)", kpath);
					say(line);
					bad++;
				} else if (strncmp(sha, m.kernel.sha256, 64)) {
					/* said below, once it is known who holds these bytes */
					sprintf(differs, "%s (package %.60s)", kpath, r.name);
					memcpy(dsha, sha, sizeof(dsha));
				} else {
					sprintf(line, "%s is the default generation %lu's kernel", kpath,
						(unsigned long)g->id);
					say(line);
				}
			}
		}
		free(buf);
	}
	if (differs[0]) {	/* a generation that holds them, on trial or good, is no step to do */
		ax_u32 trial = 0, good = 0;

		for (i = 0; i < k->ctl.ngen; i++) {
			const struct ax_gen *g = &k->ctl.gen[i];

			if (g->id == k->ctl.default_gen || (buf = ks_manifest(k, g->id, &m)) == 0)
				continue;
			if (m.kernel.sha256 && !strncmp(dsha, m.kernel.sha256, 64)) {
				if (g->id == k->ctl.trial_gen)
					trial = g->id;
				else if (g->state == AXG_GOOD || g->state == AXG_PRISTINE)
					good = g->id;
			}
			free(buf);
		}
		if (trial)
			sprintf(line, "%s is generation %lu's kernel, on trial: power-cycle to boot it",
				differs, (unsigned long)trial);
		else if (good)
			sprintf(line, "%s is generation %lu's kernel, not the default: "
				"kbootset default %lu boots it again", differs, (unsigned long)good,
				(unsigned long)good);
		else
			sprintf(line, "%s differs from the default generation %lu: "
				"kbootset build and commit compose it", differs,
				(unsigned long)k->ctl.default_gen);
		say(line);
	}
	return bad;
}

int
kb_loader_new(struct ks *k, const char *root)
{
	ax_u8 *b2;
	ax_u32 len;
	int differs;

	if ((b2 = slurp(under(root, "/stand/loader/boot2"), &len)) == 0)
		return 0;
	differs = len != k->hdr.boot2[0].len || ax_crc32(k->crctab, b2, len) != k->hdr.boot2[0].crc;
	free(b2);
	return differs;
}

void
kb_canonkey(char *key)
{
	if (!strcmp(key, "mobo:z3660-window"))
		strcpy(key, "zorro:144b:01");
}

void
kb_canonrec(const char *rec, const char *key, char *out)
{
	static const char *const mobo[] = { "", "mobo:a3000-wd", "mobo:gayle", "mobo:a4000t-710" };
	char buf[128], *tok[16], *p;
	unsigned long id = 0, base = 0;
	int n = 0, i, hasid = 0, hasmobo = 0, o;

	sprintf(buf, "%.127s", rec);
	for (p = strtok(buf, " \t"); p && n < 16; p = strtok(0, " \t"))
		tok[n++] = p;
	for (i = 1; i < n; i++)
		if (!strncmp(tok[i], "id=", 3))
			id = strtoul(tok[i] + 3, 0, 16), hasid = 1;
		else if (!strncmp(tok[i], "base=", 5))
			base = strtoul(tok[i] + 5, 0, 16);
		else if (!strcmp(tok[i], "mobo"))
			hasmobo = 1;
	if (n && !strcmp(tok[0], "sd") && id == 0 && base == 0 && hasmobo && key && *key)
		for (i = 1; i <= 3; i++)	/* an old mobo record, named by its controller (§5.2) */
			if (!strcmp(key, mobo[i]))
				id = (unsigned long)i, hasid = 1;
	if (n && !strcmp(tok[0], "sd") && id == 0 && base == 0 && hasmobo && key &&
	    !strcmp(key, "zorro:144b:01"))
		id = 0x144B0100UL, hasid = 1;	/* a Z3660 is never written as mobo (§5.1) */
	if (!n || strcmp(tok[0], "sd") || !hasid) {
		sprintf(out, "%.127s", rec);
		return;
	}
	if (id >= 1 && id <= 3)
		o = sprintf(out, "sd id=%08lx base=00000000", id);
	else if (id == 0x144B0100UL || id == 4 || (id == 0 && base == 0x10000000UL))
		o = sprintf(out, "sd id=144b0100 base=00000000");
	else {
		sprintf(out, "%.127s", rec);
		return;
	}
	for (i = 1; i < n; i++)
		if (strncmp(tok[i], "id=", 3) && strncmp(tok[i], "base=", 5) && strcmp(tok[i], "mobo") &&
		    o + 1 + (int)strlen(tok[i]) < 128)
			o += sprintf(out + o, " %s", tok[i]);
}

/* the switches of every kernel of record: 70 character rows, 32 block rows,
 * and the rows their own drivers fill (M-REG1 on 68030-261101-67 and
 * 68060-261031-55, the same on both lines).  A module never gets one of
 * those; the core refuses it at registration too (dlm_creg). */
static int
kernrow(int type, long n)
{
	if (type == 'b')
		return n >= 16 && n <= 19;
	return n <= 6 || (n >= 8 && n <= 37) || n == 40 || n == 41 || n == 46 || n == 50 || n == 53;
}

/* the major table of a module kernel's manifest (C3-5 section 3, version
 * 22): every registry row as "major <c|b> <n> <name>", which the core
 * reads instead of a table built into the kernel (core patch 0051) */
static void
majtable(char *text)
{
	const char *nm;
	int i, t, n;

	for (i = 0; (nm = km_entry(i, &t, &n)) != 0; i++)
		sprintf(text + strlen(text), "major %c %d %s\n", t, n, nm);
}

/* the major records of a manifest's text, in order, into out (cap bytes;
 * empty when there are none) */
static void
majrows(const char *text, char *out, size_t cap)
{
	const char *p = text, *e;
	size_t n = 0, len;

	out[0] = 0;
	while (p && *p) {
		e = strchr(p, '\n');
		len = e ? (size_t)(e - p) : strlen(p);
		if (len > 6 && !strncmp(p, "major ", 6) && n + len + 2 <= cap) {
			memcpy(out + n, p, len);
			n += len;
			out[n++] = '\n';
			out[n] = 0;
		}
		p = e ? e + 1 : 0;
	}
}

/* majsub: whether the table got (majrows form) has a row the registry's want
 * lacks (1) or is want less some rows (0, those rows into miss, as
 * " c 57 zz9knet, ..."; cut short with " ..." past cap) */
static int
majsub(const char *got, const char *want, char *miss, size_t cap)
{
	const char *p, *e;
	char row[80];
	size_t len;

	for (p = got; *p; p = e + 1) {
		e = strchr(p, '\n');
		len = (size_t)(e - p) + 1;
		if (len >= sizeof row)
			return 1;
		memcpy(row, p, len);
		row[len] = 0;
		if (!rowin(want, row))
			return 1;
	}
	miss[0] = 0;
	for (p = want; *p; p = e + 1) {
		e = strchr(p, '\n');
		len = (size_t)(e - p) + 1;
		if (len >= sizeof row)
			continue;
		memcpy(row, p, len);
		row[len] = 0;
		if (rowin(got, row))
			continue;
		if (strlen(miss) + len + 8 > cap) {
			strcat(miss, " ...");
			break;
		}
		sprintf(miss + strlen(miss), "%s %.*s", miss[0] ? "," : "", (int)(len - 7), row + 6);
	}
	return 0;
}

/* rowin: whether the newline-ended row is one of text's lines */
static int
rowin(const char *text, const char *row)
{
	size_t len = strlen(row);
	const char *p = text;

	for (; *p; p = strchr(p, '\n') + 1)
		if (!strncmp(p, row, len))
			return 1;
	return 0;
}

/* the generation's records before its members (10 §5.1); a root or swap
 * record on a Z3660 card in its canonical form (C4-1 §5.1) */
static void
head(char *text, const struct kb_facts *f, const struct kb_kernel *kk, const char *rootfs,
     const char *rootrec, const char *swaprec, const char *boards, ax_u32 created)
{
	time_t t = (time_t)created;
	struct tm *tm = gmtime(&t);	/* by hand: strftime brings libc's locale tables */
	char rr[128], sr[128];

	sprintf(text, "line k%d\nkabi %s\ncpu %s\nloader-min %lu\n"
		"created %04d-%02d-%02dT%02d:%02d:%02dZ\n", f->line, kk->kabi,
		f->line == 30 ? "68030" : "68040 68060", (unsigned long)kk->loader_min,
		tm->tm_year + 1900, tm->tm_mon + 1, tm->tm_mday, tm->tm_hour, tm->tm_min, tm->tm_sec);
	if (kk->family[0])
		sprintf(text + strlen(text), "family %s\n", kk->family);
	if (kk->build[0])
		sprintf(text + strlen(text), "kernel-build %s\n", kk->build);
	sprintf(text + strlen(text), "rootfs %s\n", rootfs);
	if (kk->has_arena) {
		sprintf(text + strlen(text), "arena 0x%08lx 0x%08lx\nident 0x%08lx\n",
			(unsigned long)kk->arena_off, (unsigned long)kk->arena_cap,
			(unsigned long)kk->ident_off);
		majtable(text);
	}
	if (rootrec && rootrec[0]) {
		kb_canonrec(rootrec, kk->rth1 >= 2 ? f->rootdev : "", rr);
		sprintf(text + strlen(text), "root %.120s\n", rr);
	}
	if (swaprec && swaprec[0]) {
		kb_canonrec(swaprec, "", sr);
		sprintf(text + strlen(text), "swap %.120s\n", sr);
	}
	if (boards)
		sprintf(text + strlen(text), "boards %.200s\n", boards);
}

int
kb_spec(const char *root, const struct kb_facts *f, ax_u32 loader_version, ax_u32 created,
	int deflate, const char *ramdisk, char *out, char *msg)
{
	static struct ks k;
	static char mtail[16384];
	struct kb_kernel kk;
	ax_u8 *kernel;
	ax_u32 klen;
	int rc;

	memset(&k, 0, sizeof(k));
	k.hdr.boot2[0].ver = loader_version;	/* gate 7: the loader the medium carries */
	ro_medium = 1;
	rc = gates(&k, root, f, f->rootfs, &kk, &kernel, &klen);
	ro_medium = 0;
	if (rc != KS_OK) {
		strcpy(msg, k.msg);
		return k.gate ? 4 : 3;
	}
	free(kernel);
	/* the modules of the pristine generation: records as build writes them,
	 * the copies under root's /stand/gen/1/mod/, for the medium's root */
	ro_medium = 1;
	rc = modules(&k, root, &kk, 1, mtail, sizeof(mtail), f, f->rootfs, 1, deflate);
	if (rc == KS_OK)
		rc = mods_closure(&k, f, &kk, f->rootfs);
	if (rc == KS_OK)
		rc = root_loader(&k, &kk, nroot_mods());
	ro_medium = 0;
	if (rc != KS_OK ||
	    (nmods && ((rc = mkdirs(&k, root, 1)) != KS_OK || (rc = mods_copy(&k, root, 1)) != KS_OK))) {
		mods_free();
		strcpy(msg, k.msg);
		return k.gate ? 4 : 3;
	}
	mods_free();
	sprintf(out, "generation 1\nstate pristine\n");
	head(out + strlen(out), f, &kk, f->rootfs, f->root, f->swap, 0, created);
	sprintf(out + strlen(out), "kernel unix %.500s%s", under(root, f->line == 30 ?
		"/stand/k30/unix" : "/stand/k46/unix"), deflate ? " z=deflate" : "");
	if (kk.brel)
		sprintf(out + strlen(out), " bss=%lu", (unsigned long)kk.bss);
	strcat(out, "\n");
	strcat(out, mtail);
	/* the RAM-disk image after the root modules: mkstore places members
	 * in this order and boot2 reads kernel, modules, image, so a floppy
	 * pair asks for volume 2 once (the other order asked 2, 1, 2) */
	if (ramdisk)
		sprintf(out + strlen(out), "ramdisk miniroot %.500s%s\n", ramdisk, deflate ? " z=deflate" : "");
	msg[0] = 0;
	return 0;
}

static int
same(const char *a, const char *b)
{
	return a == b || (a && b && !strcmp(a, b));
}

/*
 * The param records of a and b say the same, a record at its declared
 * default (pdefs) taken for no record: the members are the same objects
 * by then, so their declarations are too
 */
static int
same_params(const struct ax_manifest *a, const struct ax_manifest *b)
{
	int i = 0, j = 0;

	for (;;) {
		while (i < a->nparam && pdef_is(a->param[i]))
			i++;
		while (j < b->nparam && pdef_is(b->param[j]))
			j++;
		if (i == a->nparam || j == b->nparam)
			return i == a->nparam && j == b->nparam;
		if (!same(a->param[i++], b->param[j++]))
			return 0;
	}
}

/*
 * Does generation id already hold what head and this kernel (hx its
 * SHA-256) describe?  Both sides go through the loader's parser, so the comparison
 * is of what the manifests say (line, kabi, CPUs, loader-min, root,
 * swap, filesystem, boards, arena, identity record, every member by size
 * and SHA-256, the parameters other than those at their declared defaults,
 * the major table), not of their layout; the generation id and created
 * time are not compared.
 */
static int
same_as_gen(struct ks *k, ax_u32 id, const char *head, const char *hx, ax_u32 klen, ax_u32 bss,
	    const char *tail)
{
	static char cand[8192 + 512 + 16384];
	static struct ax_manifest d, n;
	char *dman;
	int i, errline, eq;
	size_t l;

	if (!id || (dman = ks_manifest(k, id, &d)) == 0)
		return 0;
	l = (size_t)sprintf(cand, "GMF1\ngeneration %lu\n%.8192s", (unsigned long)d.generation, head);
	l += (size_t)sprintf(cand + l, "kernel unix %lu at=0x10000 crc32=00000000 sha256=%s",
			     (unsigned long)klen, hx);
	if (bss)
		l += (size_t)sprintf(cand + l, " bss=%lu", (unsigned long)bss);
	cand[l++] = '\n';
	l += (size_t)sprintf(cand + l, "%.16384s", tail);
	l += (size_t)sprintf(cand + l, "end crc32=%08lx\n",
			     (unsigned long)ax_crc32(k->crctab, (ax_u8 *)cand, (ax_u32)l));
	eq = ax_manifest_parse(k->crctab, cand, (ax_u32)l, &n, &errline) == AXM_OK &&
	     same(d.line, n.line) && same(d.kabi, n.kabi) && same(d.cpu, n.cpu) &&
	     d.loader_min == n.loader_min && same(d.rootfs, n.rootfs) && same(d.root, n.root) &&
	     same(d.swap, n.swap) && same(d.boards, n.boards) &&
	     d.has_arena == n.has_arena && d.arena_off == n.arena_off && d.arena_cap == n.arena_cap &&
	     d.has_ident == n.has_ident && d.ident_off == n.ident_off &&
	     d.has_kernel && d.kernel.size == n.kernel.size && same(d.kernel.sha256, n.kernel.sha256) &&
	     d.kernel.bss == n.kernel.bss && d.nmod == n.nmod && d.has_ramdisk == n.has_ramdisk;
	for (i = 0; eq && i < d.nmod; i++)
		eq = same(d.mod[i].name, n.mod[i].name) && same(d.mod[i].sha256, n.mod[i].sha256) &&
		     d.mod[i].cls == n.mod[i].cls && d.mod[i].safe == n.mod[i].safe &&
		     d.mod[i].bss == n.mod[i].bss;
	eq = eq && same_params(&d, &n);
	if (eq) {	/* and the major table: a default without one is not this */
		static char dr[2048], nr[2048];
		char *dt = ks_manifest_text(k, id);

		majrows(dt ? dt : "", dr, sizeof dr);
		majrows(head, nr, sizeof nr);
		eq = dt && !strcmp(dr, nr);
		free(dt);
	}
	free(dman);
	return eq;
}

/* what the default does not hold: another good or pristine generation that does, or 0 */
static ax_u32
same_as_good(struct ks *k, const char *head, const char *hx, ax_u32 klen, ax_u32 bss,
	     const char *tail)
{
	int i;

	for (i = 0; i < k->ctl.ngen; i++) {
		const struct ax_gen *g = &k->ctl.gen[i];

		if (g->id != k->ctl.default_gen && (g->state == AXG_GOOD || g->state == AXG_PRISTINE) &&
		    same_as_gen(k, g->id, head, hx, klen, bss, tail))
			return g->id;
	}
	return 0;
}

int
kb_build(struct ks *k, const char *root, const struct kb_facts *f, ax_u32 created, ax_u32 *idp)
{
	static char text[8192 + 16384], facts[2048], mtail[16384];
	static struct ax_manifest m;
	struct kb_kernel kk;
	char rootfs[16], *dman = 0;
	const char *rootrec = f->root, *swaprec = f->swap, *boards = 0;
	ax_u8 *kernel;
	ax_u32 klen, id = ks_next_id(k), dflt = 0;
	int rc, same_default = 0;
	ax_u32 same_good = 0;
	char hx[65];

	k->gate = 0;
	k->msg[0] = 0;
	/* what the new generation does not say for itself comes from the
	 * default generation: the same root, swap, filesystem and boards */
	if (k->ctl.default_gen && (dman = ks_manifest(k, k->ctl.default_gen, &m)) != 0) {
		if (!rootrec[0] && m.root)
			rootrec = m.root;
		if (!swaprec[0] && m.swap)
			swaprec = m.swap;
		boards = m.boards;
	}
	sprintf(rootfs, "%.15s", f->rootfs[0] ? f->rootfs : dman && m.rootfs ? m.rootfs : "");
	rc = gates(k, root, f, rootfs, &kk, &kernel, &klen);
	if (rc != KS_OK)
		goto out;
	if ((rc = modules(k, root, &kk, id, mtail, sizeof(mtail), f, rootfs, 0, 0)) != KS_OK ||
	    (rc = mods_closure(k, f, &kk, rootfs)) != KS_OK ||
	    (rc = root_loader(k, &kk, nroot_mods())) != KS_OK) {
		free(kernel);
		goto out;
	}
	head(text, f, &kk, rootfs, rootrec, swaprec, boards, created);
	hex(kernel, klen, hx);
	dflt = k->ctl.default_gen;
	if (!k->ctl.trial_gen) {	/* with a trial pending, the next boot takes the trial */
		same_default = same_as_gen(k, dflt, text, hx, klen, kk.brel ? kk.bss : 0, mtail);
		same_good = same_default ? 0 :
			    same_as_good(k, text, hx, klen, kk.brel ? kk.bss : 0, mtail);
	}
	free(kernel);
	sprintf(text + strlen(text), "kernel unix /stand/k%d/unix\n%s", f->line, mtail);
	sprintf(facts, "line=%d\nbootdev=%s\nrootdev=%s\nrootfs=%s\nmem=%lu\ncreated=%lu\n",
		f->line, f->bootdev, f->rootdev, rootfs, (unsigned long)f->mem, (unsigned long)created);
	if ((rc = mkdirs(k, root, id)) == KS_OK && (rc = mods_copy(k, root, id)) == KS_OK &&
	    (rc = put_text(k, root, id, "build", text)) == KS_OK &&
	    (rc = put_text(k, root, id, "facts", facts)) == KS_OK) {
		*idp = id;
		sprintf(k->msg, "generation %lu built in /stand/gen/%lu; kbootset commit writes it",
			(unsigned long)id, (unsigned long)id);
		if (same_default)	/* a loader-only transaction, say (C2-4 §3) */
			sprintf(k->msg + strlen(k->msg), "; it equals the default generation %lu: "
				"kbootset commit will write nothing (commit --again writes it)",
				(unsigned long)dflt);
		else if (same_good)	/* after a rollback, say: no store space needed */
			sprintf(k->msg + strlen(k->msg), "; good generation %lu already holds this: "
				"kbootset default %lu makes it the default without a new generation",
				(unsigned long)same_good, (unsigned long)same_good);
	}
out:
	mods_free();
	free(dman);
	return rc;
}


/* commit: a built module record's copy under /stand/gen as it is now: its
 * size and SHA-256 as recorded, and gate 2 against the kernel again */
static int
mod_verify(struct ks *k, const char *root, const struct kb_kernel *kk, const char *line)
{
	char buf[600], *tok[16], *p, m[400], sha[65], why[128];
	const char *path = 0, *want = 0;
	struct km_info mi;
	ax_u8 *data;
	ax_u32 len;
	int n = 0, i, rc;

	sprintf(buf, "%.590s", line);
	for (p = strtok(buf, " "); p && n < 16; p = strtok(0, " "))
		tok[n++] = p;
	for (i = 4; i < n; i++)
		if (!strncmp(tok[i], "path=", 5))
			path = tok[i] + 5;
		else if (!strncmp(tok[i], "sha256=", 7))
			want = tok[i] + 7;
	if (n < 4 || !path || !want)
		return refuse(k, 0, "a module record of the build lacks path= or sha256=");
	if ((data = slurp(under(root, path), &len)) == 0) {
		sprintf(m, "%.200s, built for this generation, is missing", path);
		return refuse(k, 1, m);
	}
	hex(data, len, sha);
	if (len != (ax_u32)strtoul(tok[3], 0, 10) || strcmp(sha, want)) {
		free(data);
		sprintf(m, "%.200s changed since kbootset build", path);
		return refuse(k, 1, m);
	}
	rc = km_read(data, len, &mi, why) ? refuse(k, 2, why) : mod_gate2(k, kk, &mi);
	if (rc == KS_OK)
		pdef_add(&mi);		/* for same_as_gen */
	free(data);
	return rc;
}

/*
 * A built root-class record (mod_verify has checked its copy) as a store
 * member: its bytes from the copy, and as attributes what C3-5 §3 puts on
 * a root record besides at=, crc32= and sha256= (which ks_commit writes):
 * bss=, match=, depend=, safe=, and a core-tier module's tier= and build=,
 * copied as the build wrote them (boot2 skips them; the core decides from
 * the object's own .moddata).  Its name and match= for the closure.
 */
static int
root_member(struct ks *k, const char *root, const char *line, struct ks_member *mb, char *attrs,
	    char *name, char *match)
{
	static char nbuf[AXM_MAXMOD + 1][KB_RNAME];
	static int nn;
	char buf[600], *tok[16], *p;
	const char *path = 0;
	int n = 0, i;

	sprintf(buf, "%.590s", line);
	for (p = strtok(buf, " "); p && n < 16; p = strtok(0, " "))
		tok[n++] = p;
	attrs[0] = match[0] = 0;
	for (i = 4; i < n; i++)
		if (!strncmp(tok[i], "path=", 5))
			path = tok[i] + 5;
		else if (!strncmp(tok[i], "bss=", 4) || !strncmp(tok[i], "match=", 6) ||
			 !strncmp(tok[i], "depend=", 7) || !strncmp(tok[i], "safe=", 5) ||
			 !strncmp(tok[i], "tier=", 5) || !strncmp(tok[i], "build=", 6)) {
			if (!strncmp(tok[i], "match=", 6))
				sprintf(match, "%.255s", tok[i] + 6);
			sprintf(attrs + strlen(attrs), "%s%.200s", attrs[0] ? " " : "", tok[i]);
		}
	if (!path || n < 4)
		return refuse(k, 0, "a root-class record of the build lacks path=");
	nn = (nn + 1) % (AXM_MAXMOD + 1);
	sprintf(nbuf[nn], "%.15s", tok[1]);
	strcpy(name, nbuf[nn]);
	memset(mb, 0, sizeof(*mb));
	mb->kind = AXK_MODULE;
	mb->name = name;
	mb->attrs = attrs;
	mb->deflate = 0;		/* raw in a disk store (10 §5.5) */
	if ((mb->data = slurp(under(root, path), &mb->size)) == 0)
		return refuse(k, 1, "a root-class module's copy cannot be read");
	return KS_OK;
}

/* the copies a build made for a generation that will not be committed */
static void
mods_remove(const char *root, ax_u32 id)
{
	char p[80], f[100];
	struct dirent *e;
	DIR *d;

	sprintf(p, "/stand/gen/%lu/mod", (unsigned long)id);
	if ((d = opendir(under(root, p))) == 0)
		return;
	while ((e = readdir(d)) != 0)
		if (strcmp(e->d_name, ".") && strcmp(e->d_name, "..")) {
			sprintf(f, "%s/%.15s", p, e->d_name);
			remove(under(root, f));
		}
	closedir(d);
	rmdir(under(root, p));
}

void
kb_gen_sweep(struct ks *k, const char *root, ax_u32 booted)
{
	char p[80], f[80];
	struct dirent *e, *x;
	DIR *d, *g;
	ax_u32 next = ks_next_id(k);

	if ((d = opendir(under(root, "/stand/gen"))) == 0)
		return;
	while ((e = readdir(d)) != 0) {
		char *end;
		unsigned long o = strtoul(e->d_name, &end, 10);

		if (*end != 0 || o == 0 || o >= next || o == booted || ks_find(k, (ax_u32)o))
			continue;
		mods_remove(root, (ax_u32)o);
		sprintf(p, "/stand/gen/%lu", o);
		if ((g = opendir(under(root, p))) != 0) {
			while ((x = readdir(g)) != 0)
				if (strcmp(x->d_name, ".") && strcmp(x->d_name, "..")) {
					sprintf(f, "%.40s/%.32s", p, x->d_name);
					remove(under(root, f));
				}
			closedir(g);
		}
		rmdir(under(root, p));
	}
	closedir(d);
}

int
kb_commit(struct ks *k, const char *root, ax_u32 *idp, int again)
{
	static char head[8192], tail[16384], rtail[16384], cmp[32768];
	static char attrs[AXM_MAXMOD][300];
	static struct ks_member mb[1 + AXM_MAXMOD];
	struct kb_facts f;
	struct kb_kernel kk;
	struct ks_newgen g;
	char p[80], buf[64], hx[65], *text, *line, *next;
	ax_u8 *t, *kernel;
	ax_u32 len, klen, id = ks_next_id(k), created, dflt;
	size_t hl = 0, tl = 0, rl = 0;
	int rc, nr = 0, i;

	k->gate = 0;
	k->msg[0] = 0;
	npdefs = 0;
	sprintf(p, "/stand/gen/%lu/facts", (unsigned long)id);
	if ((t = slurp(under(root, p), &len)) == 0) {
		sprintf(p, "nothing built for generation %lu: run kbootset build", (unsigned long)id);
		return refuse(k, 0, p);
	}
	if ((text = ks_alloc(len + 1, "a record's text")) == 0) {
		free(t);
		return KS_EIO;
	}
	memcpy(text, t, len);
	text[len] = 0;
	free(t);
	memset(&f, 0, sizeof(f));
	f.line = value(text, "line", buf, sizeof(buf)) ? atoi(buf) : 0;
	value(text, "bootdev", f.bootdev, sizeof(f.bootdev));
	value(text, "rootdev", f.rootdev, sizeof(f.rootdev));
	value(text, "rootfs", f.rootfs, sizeof(f.rootfs));
	f.mem = value(text, "mem", buf, sizeof(buf)) ? (ax_u32)strtoul(buf, 0, 10) : 0;
	created = value(text, "created", buf, sizeof(buf)) ? (ax_u32)strtoul(buf, 0, 10) : 0;
	free(text);
	/* the gates again, on the files as they are now */
	if ((rc = gates(k, root, &f, f.rootfs, &kk, &kernel, &klen)) != KS_OK)
		return rc;
	sprintf(p, "/stand/gen/%lu/build", (unsigned long)id);
	if ((t = slurp(under(root, p), &len)) == 0) {
		free(kernel);
		return refuse(k, 0, "the build record is missing");
	}
	if ((text = ks_alloc(len + 1, "a record's text")) == 0) {
		free(t);
		return KS_EIO;
	}
	memcpy(text, t, len);
	text[len] = 0;
	free(t);
	head[0] = tail[0] = rtail[0] = 0;
	memset(mb, 0, sizeof(mb));
	for (line = text; *line; line = next) {
		next = strchr(line, '\n');
		if (next)
			*next++ = 0;
		else
			next = line + strlen(line);
		if (!strncmp(line, "kernel ", 7))
			continue;		/* the kernel is the member checked above */
		if (!strncmp(line, "module ", 7) && strstr(line, " root ") &&
		    strstr(line, " root ") == line + 7 + strcspn(line + 7, " ")) {
			/* a root-class module: a store member of the generation */
			if ((rc = mod_verify(k, root, &kk, line)) != KS_OK ||
			    (rc = root_member(k, root, line, &mb[1 + nr], attrs[nr], rnames[nr],
					      rmatch[nr])) != KS_OK ||
			    (rl + strlen(line) + 2 > sizeof(rtail) &&
			     (rc = refuse(k, 0, "the build's module records are too long")) != KS_OK)) {
				for (i = 0; i < nr; i++)
					free((void *)mb[1 + i].data);
				free(text);
				free(kernel);
				return rc;
			}
			rl += (size_t)sprintf(rtail + rl, "%s\n", line);
			nr++;
			continue;
		}
		if (!strncmp(line, "module ", 7) || !strncmp(line, "param ", 6)) {
			if ((line[0] == 'm' && (rc = mod_verify(k, root, &kk, line)) != KS_OK) ||
			    (tl + strlen(line) + 2 > sizeof(tail) &&
			     (rc = refuse(k, 0, "the build's module records are too long")) != KS_OK)) {
				free(text);
				free(kernel);
				return rc;
			}
			tl += (size_t)sprintf(tail + tl, "%s\n", line);
			continue;
		}
		if (!strncmp(line, "ramdisk ", 8)) {
			free(text);
			free(kernel);
			return refuse(k, 0, "RAM disks are composed from stage 4 on");
		}
		if (hl + strlen(line) + 2 > sizeof(head))
			break;
		hl += (size_t)sprintf(head + hl, "%s\n", line);
	}
	free(text);
	if ((rc = closure(k, &f, &kk, f.rootfs, nr, rnames, rmatch)) != KS_OK ||
	    (rc = root_loader(k, &kk, nr)) != KS_OK) {
		for (i = 0; i < nr; i++)
			free((void *)mb[1 + i].data);
		free(kernel);
		return rc;
	}
	mb[0].kind = AXK_KERNEL;
	mb[0].name = "unix";
	mb[0].data = kernel;
	mb[0].size = klen;
	mb[0].deflate = 0;		/* raw in a disk store (10 §5.5) */
	if (kk.brel) {			/* the loader adds it to the brel's end */
		static char battr[32];

		sprintf(battr, "bss=%lu", (unsigned long)kk.bss);
		mb[0].attrs = battr;
	}
	sprintf(cmp, "%s%s", rtail, tail);
	dflt = k->ctl.default_gen;
	if (!again)
		hex(kernel, klen, hx);
	if (!again && !k->ctl.trial_gen &&
	    same_as_gen(k, dflt, head, hx, klen, kk.brel ? kk.bss : 0, cmp)) {
		/* nothing new: write nothing, and drop the build so the next one
		 * starts clean (C2-4 §3).  Not while a trial is pending: the next
		 * boot takes the trial, so this one replaces it (C2-4 §10) */
		free(kernel);
		for (i = 0; i < nr; i++)
			free((void *)mb[1 + i].data);
		sprintf(p, "/stand/gen/%lu/build", (unsigned long)id);
		remove(under(root, p));
		sprintf(p, "/stand/gen/%lu/facts", (unsigned long)id);
		remove(under(root, p));
		mods_remove(root, id);
		sprintf(p, "/stand/gen/%lu", (unsigned long)id);
		rmdir(under(root, p));
		*idp = dflt;
		sprintf(k->msg, "the default generation %lu already has these members; nothing to commit",
			(unsigned long)dflt);
		return KS_OK;
	}
	memset(&g, 0, sizeof(g));
	g.head = head;
	g.tail = tail;
	g.n = 1 + nr;
	g.m = mb;
	g.created = created;
	g.id = id;
	rc = ks_commit(k, &g, idp);
	free(kernel);
	for (i = 0; i < nr; i++)
		free((void *)mb[1 + i].data);
	return rc;
}

/*
 * The namelist's added symbols (C2-4 section 12): each loaded module's
 * globals, at the addresses the module core gives (getksym), kept only
 * when they lie in that module's run (kinfo's list); a name another module
 * or the kernel answers first is left out.
 */
struct modsyms {
	struct kb_nlsym *s;
	int n, cap;
	ax_u32 lo, size;
};

static int
modsym_one(void *c, const char *name, ax_u32 size, int type)
{
	struct modsyms *ms = (struct modsyms *)c;
	struct kb_nlsym *t;
	ax_u32 v, ty;
	char *nm;

	if (kb_getksym(name, &v, &ty) != 0 || v < ms->lo || v - ms->lo >= ms->size)
		return 0;
	if (ms->n == ms->cap) {
		if ((t = realloc(ms->s, (ms->cap + 64) * sizeof(*t))) == 0)
			return 1;
		ms->s = t;
		ms->cap += 64;
	}
	if ((nm = malloc(strlen(name) + 1)) == 0)
		return 1;
	strcpy(nm, name);
	ms->s[ms->n].name = nm;
	ms->s[ms->n].value = v;
	ms->s[ms->n].size = size;
	ms->s[ms->n].info = (ax_u8)(0x10 | (type ? type : (int)(ty & 15)));	/* STB_GLOBAL */
	ms->n++;
	return 0;
}

/* section i of namelist n (the layout knl.c writes): 1, *addr and *size; or 0 */
static int
nl_sec(const ax_u8 *n, ax_u32 len, int i, ax_u32 *addr, ax_u32 *size)
{
	ax_u32 sh;

	if (len < 52 || memcmp(n, "\177ELF", 4) || AX_GET16(n + 16) != 2 ||
	    AX_GET16(n + 46) != 40 || AX_GET16(n + 48) < 8)
		return 0;
	sh = AX_GET32(n + 32) + 40 * (ax_u32)i;
	if (sh > len || len - sh < 40)
		return 0;
	*addr = AX_GET32(n + sh + 12);
	*size = AX_GET32(n + sh + 20);
	return 1;
}

/* the same kernel at the same place, whatever modules the two list */
static int
nl_same_kernel(const ax_u8 *a, ax_u32 alen, const ax_u8 *b, ax_u32 blen)
{
	ax_u32 aa, as, ba, bs;
	int i;

	for (i = 1; i <= 4; i++)
		if (!nl_sec(a, alen, i, &aa, &as) || !nl_sec(b, blen, i, &ba, &bs) || aa != ba || as != bs)
			return 0;
	return AX_GET32(a + 24) == AX_GET32(b + 24);
}

/* where the loader bound the booted kernel, by kinfo: is namelist n laid out there? */
static int
nl_is_booted(const ax_u8 *n, ax_u32 len, const struct kb_kinfo *ki)
{
	ax_u32 a, s;

	return nl_sec(n, len, 1, &a, &s) && a == ki->bd_tvaddr &&
	       (!ki->bd_rsize || (nl_sec(n, len, 2, &a, &s) && a == ki->bd_rvaddr && s == ki->bd_rsize)) &&
	       (!ki->bd_dsize || (nl_sec(n, len, 3, &a, &s) && a == ki->bd_dvaddr && s == ki->bd_dsize));
}

/*
 * A brel has no symbols, and the package replaces /stand/<line>/unix.sym with
 * the kernel: so a generation keeps its own, for a boot of it once another
 * kernel is installed (a rollback).  Written at a boot of the generation, when
 * the installed file is known to be its.  Best effort: without one the namelist
 * says why.
 */
static void
sym_keep(const char *root, ax_u32 id, const ax_u8 *sym, ax_u32 slen)
{
	char p[64], np[1100];
	FILE *f;

	sprintf(p, "/stand/gen/%lu/unix.sym", (unsigned long)id);
	if ((f = fopen(under(root, p), "rb")) != 0) {
		fclose(f);
		return;
	}
	mkdir(under(root, "/stand/gen"), 0755);
	sprintf(p, "/stand/gen/%lu", (unsigned long)id);
	mkdir(under(root, p), 0755);
	sprintf(p, "/stand/gen/%lu/unix.sym", (unsigned long)id);
	sprintf(np, "%.1000s.new", under(root, p));
	if ((f = fopen(np, "wb")) == 0)
		return;
	if (fwrite(sym, 1, slen, f) != slen || fclose(f) != 0 || chmod(np, 0644) != 0 ||
	    rename(np, under(root, p)) != 0)
		remove(np);
}

static int
kmem_read(void *c, ax_u32 a, ax_u8 *b, ax_u32 n)
{
	(void)c;
	return kb_kmem(a, b, n);
}

int
kb_namelist_run(struct ks *k, const char *root, const struct kb_kinfo *ki, int write,
		char line[300])
{
	struct ax_manifest m;
	struct kb_layout lay;
	struct kb_nlx x;
	struct modsyms ms;
	ax_u8 *kern = 0, *sym = 0, *nl = 0, *old = 0;
	ax_u32 klen, slen = 0, nlen, olen = 0;
	int i, j;
	char *buf, why[120], path[96], text[4096], v[200], sha[65], ksha[65], lname[16], np[1100];
	int rc = KB_NL_NONE, fresh = 0;
	FILE *f;

	memset(&ms, 0, sizeof(ms));	/* before any goto out */
	if (!ki || !ki->has_axl1) {
		strcpy(line, "no namelist: which generation booted is unknown (no kinfo loader record)");
		return KB_NL_NONE;
	}
	if (ki->version < 3 || !ki->has_bootdata) {
		sprintf(line, "no namelist: kinfo version %lu gives no bind address", (unsigned long)ki->version);
		return KB_NL_NONE;
	}
	if (ki->flags & 8) {
		strcpy(line, "no namelist: kinfo flags a loader fault (0x8)");
		return KB_NL_NONE;
	}
	/*
	 * The booted kernel: the generation's, from the store; or, on a boot
	 * from a read-only medium (a CD, a floppy pair: AXL1 flag 0x08), whose
	 * generation is not this box's, the line's installed kernel when its
	 * build id is kinfo's (C2-4 section 13)
	 */
	buf = 0;
	if (KB_MEDIUM(ki)) {
		sprintf(lname, "k%lu", (unsigned long)ki->line);
		sprintf(path, "/stand/%s/kabi", lname);
		if ((f = fopen(under(root, path), "r")) == 0) {
			sprintf(line, "no namelist: booted from a read-only medium, and %s cannot be read", path);
			return KB_NL_NONE;
		}
		text[fread(text, 1, sizeof(text) - 1, f)] = 0;
		fclose(f);
		if (!value(text, "build", v, sizeof(v)) || strcmp(v, ki->build)) {
			sprintf(line, "no namelist: booted from a read-only medium whose kernel (%.32s) is not "
				"the one installed here (%.32s)", ki->build, value(text, "build", v, sizeof(v)) ? v : "none");
			return KB_NL_NONE;
		}
		sprintf(path, "/stand/%s/unix", lname);
		if ((kern = slurp(under(root, path), &klen)) == 0) {
			sprintf(line, "no namelist: %s cannot be read", path);
			return KB_NL_NONE;
		}
		hex(kern, klen, ksha);
	} else {
		/*
		 * Only what the namelist uses (C2-4 section 12): of a brel, whose
		 * symbols are unix.sym's, its ELF header up to e_type, unchecked;
		 * any other kernel whole, with its CRC-32 but no SHA-256 (the
		 * loader checked the CRC-32 when it loaded it).  A head that does
		 * not say brel sends it whole, so a damaged one fails the CRC-32
		 */
		if ((buf = ks_manifest(k, ki->gen_id, &m)) != 0 && m.has_kernel &&
		    (kern = ks_member_head(k, &m.kernel, 18)) != 0) {
			klen = 18;
			if (kern[16] != 0xff || kern[17] != 0) {
				free(kern);
				kern = 0;
			}
		}
		if (buf && m.has_kernel && !kern)
			kern = ks_member_crc(k, &m.kernel, &klen);
		if (!buf || !m.has_kernel || !kern) {
			sprintf(line, "no namelist: generation %lu's kernel cannot be read from the store",
				(unsigned long)ki->gen_id);
			free(buf);
			free(kern);
			return KB_NL_NONE;
		}
		sprintf(lname, "%.3s", m.line ? m.line : "k??");
		sprintf(ksha, "%.64s", m.kernel.sha256 ? m.kernel.sha256 : "");
	}
	if (klen >= 18 && kern[16] == 0xff && kern[17] == 0) {	/* a brel: the generation's unix.sym */
		const char *p;

		if (buf) {
			sprintf(path, "/stand/gen/%lu/unix.sym", (unsigned long)ki->gen_id);
			sym = slurp(under(root, path), &slen);
		}
		if (sym)
			goto have_sym;
		/* or the line's, while the generation's kernel is the installed one */
		sprintf(path, "/stand/%s/kabi", lname);
		if ((f = fopen(under(root, path), "r")) == 0) {
			sprintf(line, "no namelist: %s cannot be read", path);
			goto out;
		}
		text[fread(text, 1, sizeof(text) - 1, f)] = 0;
		fclose(f);
		if (!value(text, "sym", v, sizeof(v)) || strncmp(v, "unix.sym ", 9)) {
			strcpy(line, "no namelist: the kernel has no symbols (no unix.sym)");
			goto out;
		}
		if (!value(text, "sha256", sha, sizeof(sha)) || strncmp(sha, ksha, 64)) {
			/* what the boot wrote may still stand: a new kernel installed, not booted */
			old = slurp(under(root, "/stand/unix"), &olen);
			if (old && nl_is_booted(old, olen, ki)) {
				sprintf(line, "namelist for generation %lu is current", (unsigned long)ki->gen_id);
				rc = KB_NL_CURRENT;
				goto out;
			}
			sprintf(line, "no namelist: generation %lu's kernel is not the installed one, whose "
				"unix.sym this is", (unsigned long)ki->gen_id);
			goto out;
		}
		sprintf(path, "/stand/%s/unix.sym", lname);
		p = strchr(v + 9, ' ');
		if ((sym = slurp(under(root, path), &slen)) == 0 || !p ||
		    strtoul(v + 9, 0, 10) != slen) {
			sprintf(line, "no namelist: %s is missing or not the size its sidecar says", path);
			goto out;
		}
		hex(sym, slen, sha);
		if (strncmp(sha, p + 1, 64)) {
			sprintf(line, "no namelist: %s differs from its sidecar's sym=", path);
			goto out;
		}
		fresh = 1;
	}
have_sym:
	/* the modules loaded from this generation: their globals (a root
	 * module from the store with its CRC-32, no SHA-256; one that cannot
	 * be read or fails it adds none, and the namelist is the kernel's) */
	for (i = 0; buf && i < ki->nmods; i++)
		for (j = 0; j < m.nmod; j++) {
			ax_u8 *mb;
			ax_u32 mlen;

			if (!m.mod[j].name || strcmp(m.mod[j].name, ki->mods[i]))
				continue;
			mb = m.mod[j].path ? slurp(under(root, m.mod[j].path), &mlen) :
			     ks_member_crc(k, &m.mod[j], &mlen);
			ms.lo = ki->modbase[i];
			ms.size = ki->modsize[i];
			if (mb)
				km_defs(mb, mlen, modsym_one, &ms, why);
			free(mb);
			break;
		}
	memset(&x, 0, sizeof(x));
	x.nsym = ms.n;
	x.sym = ms.s;
	x.mem = kmem_read;
	if (kb_namelist(sym ? 0 : kern, sym ? 0 : klen, sym, slen, ki->bd_tvaddr, &x, &lay, &nl, &nlen, why)) {
		sprintf(line, "no namelist: %s", why);
		goto out;
	}
	/* the layout against where the loader says it bound the kernel */
	if (lay.vaddr[0] != ki->bd_tvaddr ||
	    (ki->bd_rsize && (lay.vaddr[1] != ki->bd_rvaddr || lay.size[1] != ki->bd_rsize)) ||
	    (ki->bd_dsize && (lay.vaddr[2] != ki->bd_dvaddr || lay.size[2] != ki->bd_dsize)) ||
	    (!sym && lay.size[0] != ki->bd_tsize)) {
		strcpy(line, "no namelist: the layout does not match kinfo");
		goto out;
	}
	if (fresh && write && buf)
		sym_keep(root, ki->gen_id, sym, slen);
	old = slurp(under(root, "/stand/unix"), &olen);
	if (old && olen == nlen && !memcmp(old, nl, nlen)) {
		if (KB_MEDIUM(ki))
			sprintf(line, "namelist for the medium's kernel (%.32s) is current", ki->build);
		else
			sprintf(line, "namelist for generation %lu is current", (unsigned long)ki->gen_id);
		rc = KB_NL_CURRENT;
		goto out;
	}
	if (!write) {
		if (old && nl_same_kernel(old, olen, nl, nlen))	/* only the extras differ (C2-4 section 12) */
			sprintf(line, "namelist: /stand/unix is the booted kernel's, bound at 0x%08lx; "
				"kbootset namelist adds the modules loaded since", (unsigned long)ki->bd_tvaddr);
		else
			strcpy(line, old ? "namelist: /stand/unix is not the booted kernel's: run kbootset namelist"
					 : "namelist: /stand/unix is missing: run kbootset namelist");
		rc = KB_NL_STALE;
		goto out;
	}
	/* a new file renamed over the name: a link to /stand/2.1_unix keeps its file */
	sprintf(np, "%.1000s", under(root, "/stand/unix.new"));
	if ((f = fopen(np, "wb")) != 0) {
		int bad = fwrite(nl, 1, nlen, f) != nlen || fflush(f) != 0;

#ifdef KS_SYNC
		bad = bad || fsync(fileno(f)) != 0;
#endif
		bad = fclose(f) != 0 || bad;
		bad = bad || chmod(np, 0644) != 0;	/* as the stock /stand/unix, whatever the umask */
		if (bad)
			remove(np);
		else if (rename(np, under(root, "/stand/unix")) == 0)
			f = (FILE *)1;		/* written */
		else
			f = 0;
	}
	if (f != (FILE *)1) {
		strcpy(line, "no namelist: /stand/unix cannot be written");
		rc = -1;
		goto out;
	}
	/*
	 * Stock netstat and ifconfig keep the kernel addresses they looked up in
	 * /etc/netstat_data and trust it while it is newer than /stand/unix: a
	 * clock behind the one that wrote it would keep another bind's addresses.
	 * A new namelist takes the cache away; the next netstat makes it again.
	 * Best effort: a missing file or a failure changes nothing (C2-4 section 12)
	 */
	remove(under(root, "/etc/netstat_data"));
	if (KB_MEDIUM(ki))
		sprintf(line, "namelist /stand/unix written for the medium's kernel (%.32s), bound at 0x%08lx",
			ki->build, (unsigned long)ki->bd_tvaddr);
	else
		sprintf(line, "namelist /stand/unix written for generation %lu, bound at 0x%08lx",
			(unsigned long)ki->gen_id, (unsigned long)ki->bd_tvaddr);
	rc = KB_NL_WRITTEN;
out:
	for (i = 0; i < ms.n; i++)
		free((char *)ms.s[i].name);
	free(ms.s);
	free(buf);
	free(kern);
	free(sym);
	free(nl);
	free(old);
	return rc;
}

