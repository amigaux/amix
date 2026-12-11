/*
 * include: what the overlay headers give every package that has a COMPAT line,
 * none of it a call of COMPAT. Built for Amix only: the build host has headers
 * of its own. MIT, this repository.
 */
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <inttypes.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <unistd.h>
#include "check.h"

#define FMT(letters, value, want) do { \
	(void)snprintf(t, sizeof t, "%" letters "|%d", value, 5); \
	CHECK(strcmp(t, want "|5") == 0); \
} while (0)

int
main(void)
{
	char t[64], *p;
	struct timespec ts;
	struct stat st;
	socklen_t len = sizeof t;
	int32_t i32;
	uint16_t u16;
	volatile double zero = 0.0, big = 1e308, one = 1.0;

	/* strings.h and string.h */
	strcpy(t, "Amix");
	CHECK(strcasecmp(t, "aMIX") == 0 && strncasecmp(t, "amiga", 3) == 0);
	CHECK(index(t, 'i') == t + 2 && rindex(t, 'z') == NULL && bcmp(t, "Amix", 5) == 0);
	bzero(t, 2);
	CHECK(t[0] == 0 && t[1] == 0 && t[2] == 'i');
	p = strdup("copy");
	CHECK(p != NULL && strcmp(p, "copy") == 0);
	CHECK(ffs(8) == 4);

	/* inttypes.h, through the toolchain's snprintf */
	FMT(PRId8, (int8_t)-8, "-8");
	FMT(PRIu16, (uint16_t)65535, "65535");
	FMT(PRId32, (int32_t)-2147483647L, "-2147483647");
	FMT(PRIX32, (uint32_t)0xdeadbeefUL, "DEADBEEF");
	FMT(PRId64, (int64_t)-1234567890123LL, "-1234567890123");
	FMT(PRIx64, (uint64_t)0xfedcba9876543210ULL, "fedcba9876543210");
	FMT(PRIuMAX, (uintmax_t)4294967296ULL, "4294967296");
	FMT(PRIdFAST16, (int_fast16_t)-3, "-3");
	FMT(PRIuFAST32, (uint_fast32_t)3, "3");
	FMT(PRIiLEAST32, (int_least32_t)4, "4");
	FMT(PRIxPTR, (uintptr_t)0x1234, "1234");
	CHECK(sscanf("-77 1f", "%" SCNd32 " %" SCNx16, &i32, &u16) == 2 && i32 == -77 && u16 == 0x1f);

	/* types */
	ts.tv_sec = 1;
	ts.tv_nsec = 999999999L;
	CHECK(sizeof ts == 8 && ts.tv_sec + ts.tv_nsec == 1000000000L);
	CHECK(sizeof len == sizeof(int));

	/* sys/stat.h */
	CHECK(S_ISLNK(S_IFLNK | 0777) && !S_ISLNK(S_IFREG | 0777) && !S_ISLNK(S_IFDIR));
	(void)unlink("/tmp/cptlink");
	CHECK(symlink("/etc/passwd", "/tmp/cptlink") == 0);
	CHECK(lstat("/tmp/cptlink", &st) == 0 && S_ISLNK(st.st_mode));
	(void)unlink("/tmp/cptlink");

	/* math.h; no infinity is computed, as that may trap */
	CHECK(isinf(__builtin_inf()) && !isinf(big) && isfinite(big) && !isfinite(__builtin_nan("")));
	CHECK(signbit(-one) && !signbit(one) && signbit(-zero));
	CHECK(fpclassify(zero) == FP_ZERO && fpclassify(one) == FP_NORMAL);
	CHECK(fpclassify(__builtin_nan("")) == FP_NAN && fpclassify(__builtin_inff()) == FP_INFINITE);

	/* stdlib.h: libc's pseudo-terminal calls */
	CHECK(ptsname(0) == NULL || ptsname(0)[0] == '/');
	CHECK(grantpt(-1) == -1 && unlockpt(-1) == -1);
	return check_done("include");
}
