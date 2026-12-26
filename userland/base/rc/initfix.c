/*
 * initfix -- correct the SIGPOLL handler of the stock 2.1c /sbin/init, or undo it.
 *
 *	initfix [-f file] status | apply | revert
 *
 * The stock init's handler for /etc/initpipe sets SIGCLD to SIG_DFL while it reads and always
 * ends by installing init's SIGCLD handler.  When it runs inside one of init's own forks (where
 * SIGCLD is SIG_DFL until the child's pid is recorded), the new child can be reaped before it is
 * recorded, and init then waits for it forever: a run-level change stops after "New run level".
 * The correction (two places, 28 bytes, the file's length unchanged) makes the handler hold
 * SIGCLD (sighold) instead of changing its disposition, and release it (sigrelse) at the end, so
 * the disposition init set is never touched.  It replaces an earlier 8-byte correction, which put
 * back the disposition it found but left a moment in which a signal could make init jump to
 * address 0 on a 68060; initfix knows that form and replaces it too.
 *
 * initfix changes the file only when its SHA-256 is one of the three it knows (stock, earlier
 * correction, correction), checks the result's SHA-256 before it replaces the file, and replaces
 * it by rename, so a running init keeps the file it started from until the next boot.  apply keeps
 * the stock file as <file>.stock if there is none yet; from the earlier correction it starts from
 * <file>.stock when that is the exact stock init, else it undoes the 8 bytes.
 *
 * Exit status: 0 done, or already in the state asked for; 1 the file is none of the three
 * (nothing changed); 2 an error (nothing changed).
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define LEN	31480L
enum { STOCK, OLD, HR, NFORM };
static const char *const SUM[NFORM] = {
	"9dcea83c74d8bf2994f17804dfd040639dd83c4c35fc2e6f0940037ba6bfb11b",	/* stock 2.1c */
	"cda97b97181f9aacb9d3d8cfc8f66c92f32435b70689f9862660c852ef38a250",	/* earlier 8-byte form */
	"27d8d8ed78250e122a0d73303106d5ad4a59e5fd412d125ec5ddd8d7eeee1737",	/* hold/release */
};
static const char *const SAY[NFORM] = {
	"stock 2.1c init, not corrected",
	"stock 2.1c init, earlier 8-byte correction (to be replaced)",
	"stock 2.1c init, corrected",
};
/* the two places, whole, in each form (text address = 0x80000000 + file offset) */
static const struct {
	long off;
	int len;
	unsigned char b[NFORM][16];
} edit[2] = {
	/* 0x8000440a: signal(SIGCLD, SIG_DFL) -> sighold(SIGCLD); the 8-byte form only keeps the result */
	{ 17418, 14, {
		{ 0x42, 0xa7, 0x48, 0x78, 0x00, 0x12, 0x4e, 0xb9, 0x80, 0x00, 0x10, 0x80, 0x50, 0x4f },
		{ 0x42, 0xa7, 0x48, 0x78, 0x00, 0x12, 0x4e, 0xb9, 0x80, 0x00, 0x10, 0x80, 0x2e, 0x88 },
		{ 0x48, 0x78, 0x00, 0x12, 0x4e, 0xb9, 0x80, 0x00, 0x12, 0x24, 0x58, 0x4f, 0x4e, 0x71 } } },
	/* 0x80004436: signal(SIGCLD, <SIGCLD handler>) -> sigrelse(SIGCLD); the 8-byte form passes the kept one */
	{ 17462, 16, {
		{ 0x48, 0x79, 0x80, 0x00, 0x2f, 0xfe, 0x48, 0x78, 0x00, 0x12, 0x4e, 0xb9, 0x80, 0x00, 0x10, 0x80 },
		{ 0x2f, 0x17, 0x4e, 0x71, 0x4e, 0x71, 0x48, 0x78, 0x00, 0x12, 0x4e, 0xb9, 0x80, 0x00, 0x10, 0x80 },
		{ 0x48, 0x78, 0x00, 0x12, 0x4e, 0xb9, 0x80, 0x00, 0x12, 0x38, 0x4e, 0x71, 0x4e, 0x71, 0x4e, 0x71 } } },
};

/* SHA-256 (FIPS 180-4) */
static const unsigned long K[64] = {
	0x428a2f98UL, 0x71374491UL, 0xb5c0fbcfUL, 0xe9b5dba5UL, 0x3956c25bUL, 0x59f111f1UL, 0x923f82a4UL, 0xab1c5ed5UL,
	0xd807aa98UL, 0x12835b01UL, 0x243185beUL, 0x550c7dc3UL, 0x72be5d74UL, 0x80deb1feUL, 0x9bdc06a7UL, 0xc19bf174UL,
	0xe49b69c1UL, 0xefbe4786UL, 0x0fc19dc6UL, 0x240ca1ccUL, 0x2de92c6fUL, 0x4a7484aaUL, 0x5cb0a9dcUL, 0x76f988daUL,
	0x983e5152UL, 0xa831c66dUL, 0xb00327c8UL, 0xbf597fc7UL, 0xc6e00bf3UL, 0xd5a79147UL, 0x06ca6351UL, 0x14292967UL,
	0x27b70a85UL, 0x2e1b2138UL, 0x4d2c6dfcUL, 0x53380d13UL, 0x650a7354UL, 0x766a0abbUL, 0x81c2c92eUL, 0x92722c85UL,
	0xa2bfe8a1UL, 0xa81a664bUL, 0xc24b8b70UL, 0xc76c51a3UL, 0xd192e819UL, 0xd6990624UL, 0xf40e3585UL, 0x106aa070UL,
	0x19a4c116UL, 0x1e376c08UL, 0x2748774cUL, 0x34b0bcb5UL, 0x391c0cb3UL, 0x4ed8aa4aUL, 0x5b9cca4fUL, 0x682e6ff3UL,
	0x748f82eeUL, 0x78a5636fUL, 0x84c87814UL, 0x8cc70208UL, 0x90befffaUL, 0xa4506cebUL, 0xbef9a3f7UL, 0xc67178f2UL,
};
#define M32(x)		((x) & 0xffffffffUL)
#define ROR(x, n)	M32(((x) >> (n)) | ((x) << (32 - (n))))

static void block(unsigned long h[8], const unsigned char *p)
{
	unsigned long w[64], a, b, c, d, e, f, g, k, t1, t2;
	int i;

	for (i = 0; i < 16; i++)
		w[i] = (unsigned long)p[4 * i] << 24 | (unsigned long)p[4 * i + 1] << 16 |
		    (unsigned long)p[4 * i + 2] << 8 | p[4 * i + 3];
	for (; i < 64; i++)
		w[i] = M32((ROR(w[i - 2], 17) ^ ROR(w[i - 2], 19) ^ (w[i - 2] >> 10)) + w[i - 7] +
		    (ROR(w[i - 15], 7) ^ ROR(w[i - 15], 18) ^ (w[i - 15] >> 3)) + w[i - 16]);
	a = h[0]; b = h[1]; c = h[2]; d = h[3]; e = h[4]; f = h[5]; g = h[6]; k = h[7];
	for (i = 0; i < 64; i++) {
		t1 = M32(k + (ROR(e, 6) ^ ROR(e, 11) ^ ROR(e, 25)) + ((e & f) ^ (~e & g)) + K[i] + w[i]);
		t2 = M32((ROR(a, 2) ^ ROR(a, 13) ^ ROR(a, 22)) + ((a & b) ^ (a & c) ^ (b & c)));
		k = g; g = f; f = e; e = M32(d + t1); d = c; c = b; b = a; a = M32(t1 + t2);
	}
	h[0] = M32(h[0] + a); h[1] = M32(h[1] + b); h[2] = M32(h[2] + c); h[3] = M32(h[3] + d);
	h[4] = M32(h[4] + e); h[5] = M32(h[5] + f); h[6] = M32(h[6] + g); h[7] = M32(h[7] + k);
}

static void sha256(const unsigned char *p, long n, char out[65])
{
	unsigned long h[8] = { 0x6a09e667UL, 0xbb67ae85UL, 0x3c6ef372UL, 0xa54ff53aUL,
	    0x510e527fUL, 0x9b05688cUL, 0x1f83d9abUL, 0x5be0cd19UL };
	unsigned char last[128];
	long i, r = n % 64, m = r < 56 ? 64 : 128;

	for (i = 0; i + 64 <= n; i += 64)
		block(h, p + i);
	memset(last, 0, sizeof last);
	memcpy(last, p + i, (size_t)r);
	last[r] = 0x80;
	for (i = 0; i < 8; i++)		/* the length in bits, 64-bit big-endian; n < 2^29 */
		last[m - 1 - i] = i < 4 ? (unsigned char)(((unsigned long)n << 3) >> (8 * i)) : 0;
	i = 0;
	if (m == 128) {
		block(h, last);
		i = 64;
	}
	block(h, last + i);
	for (i = 0; i < 8; i++)
		sprintf(out + 8 * i, "%08lx", h[i]);
}

static const char *file = "/sbin/init";
static unsigned char buf[LEN + 1], kbuf[LEN + 1];

static int form(const unsigned char *p, long n)
{
	char sum[65];
	int f;

	if (n != LEN)
		return -1;
	sha256(p, n, sum);
	for (f = 0; f < NFORM; f++)
		if (strcmp(sum, SUM[f]) == 0)
			return f;
	return -1;
}

static long readall(const char *path, unsigned char *p, struct stat *st)
{
	int fd = open(path, O_RDONLY);
	long n;

	if (fd < 0)
		return -1;
	if (st && fstat(fd, st) < 0) {
		close(fd);
		return -1;
	}
	n = read(fd, p, (size_t)LEN + 1);
	close(fd);
	return n;
}

/* turn buf from form a into form b; 0 when the bytes and the result's SHA-256 are as expected */
static int turn(int a, int b)
{
	int i;

	for (i = 0; i < 2; i++)
		if (memcmp(buf + edit[i].off, edit[i].b[a], (size_t)edit[i].len)) {
			fprintf(stderr, "initfix: %s: unexpected bytes at %ld: not changed\n", file, edit[i].off);
			return -1;
		}
	for (i = 0; i < 2; i++)
		memcpy(buf + edit[i].off, edit[i].b[b], (size_t)edit[i].len);
	if (form(buf, LEN) != b) {
		fprintf(stderr, "initfix: %s: the result is not the expected file: not changed\n", file);
		return -1;
	}
	return 0;
}

static int writeto(const char *path, const struct stat *st)
{
	int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0600);

	if (fd < 0)
		return -1;
	if (write(fd, buf, (size_t)LEN) != LEN || fsync(fd) < 0) {
		close(fd);
		unlink(path);
		return -1;
	}
	if (close(fd) < 0 || chown(path, st->st_uid, st->st_gid) < 0 || chmod(path, st->st_mode & 07777) < 0) {
		unlink(path);
		return -1;
	}
	return 0;
}

int main(int argc, char **argv)
{
	char tmp[1024], keep[1024];
	const char *cmd;
	struct stat st;
	long n;
	int f, to, rev;

	if (argc > 2 && strcmp(argv[1], "-f") == 0)
		file = argv[2], argc -= 2, argv += 2;
	cmd = argc == 2 ? argv[1] : "";
	if (strcmp(cmd, "status") && strcmp(cmd, "apply") && strcmp(cmd, "revert")) {
		fprintf(stderr, "usage: initfix [-f file] status | apply | revert\n");
		return 2;
	}
	if (strlen(file) > sizeof tmp - 8) {
		fprintf(stderr, "initfix: %s: name too long\n", file);
		return 2;
	}
	if ((n = readall(file, buf, &st)) < 0) {
		fprintf(stderr, "initfix: %s: %s\n", file, strerror(errno));
		return 2;
	}
	f = form(buf, n);
	if (strcmp(cmd, "status") == 0) {
		printf("%s: %s\n", file, f < 0 ? "not the stock 2.1c init" : SAY[f]);
		return f < 0 ? 1 : 0;
	}
	if (f < 0) {
		fprintf(stderr, "initfix: %s is not the stock 2.1c init (%ld bytes): not changed\n", file, n);
		return 1;
	}
	rev = strcmp(cmd, "revert") == 0;
	to = rev ? STOCK : HR;
	if (f == to) {
		printf("%s: already %s\n", file, rev ? "the stock init" : "corrected");
		return 0;
	}
	sprintf(tmp, "%s.new", file);
	sprintf(keep, "%s.stock", file);
	if (f == OLD && !rev && form(kbuf, readall(keep, kbuf, (struct stat *)0)) == STOCK)
		memcpy(buf, kbuf, (size_t)LEN), f = STOCK;	/* the kept stock file */
	if (rev) {
		if (turn(f, STOCK) < 0)
			return 2;
	} else {
		if (f == OLD && turn(OLD, STOCK) < 0)	/* undo the 8 bytes */
			return 2;
		if (access(keep, F_OK) != 0 && writeto(keep, &st) < 0) {	/* buf is the stock init here */
			fprintf(stderr, "initfix: %s: %s: not changed\n", keep, strerror(errno));
			return 2;
		}
		if (turn(STOCK, HR) < 0)
			return 2;
	}
	if (writeto(tmp, &st) < 0 || rename(tmp, file) < 0) {
		fprintf(stderr, "initfix: %s: %s: not changed\n", tmp, strerror(errno));
		unlink(tmp);
		return 2;
	}
	sync();
	printf("%s: %s (sha256 %s); in use from the next boot\n", file,
	    rev ? "the stock init again" : "corrected", SUM[to]);
	return 0;
}
