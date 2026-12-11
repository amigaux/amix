/*
 * printf, fprintf, vprintf and vfprintf: 64-bit values and the arguments after
 * them, long results, what they return. MIT, this repository.
 */
#include "check.h"
#include <stdarg.h>
#include <stdlib.h>
#include <unistd.h>

static FILE *out;
static char got[2048];

/* what has been written to OUT since the last call */
static const char *
text(void)
{
	static long from;
	size_t n;

	(void)fflush(out);
	(void)fseek(out, from, 0);
	n = fread(got, 1, sizeof got - 1, out);
	got[n] = '\0';
	from += (long)n;
	(void)fseek(out, from, 0);
	return got;
}

static int
viav(FILE *fp, const char *f, ...)
{
	va_list ap;
	int n;

	va_start(ap, f);
	n = vfprintf(fp, f, ap);
	va_end(ap);
	return n;
}

static int
viastdout(const char *f, ...)
{
	va_list ap;
	int n;

	va_start(ap, f);
	n = vprintf(f, ap);
	va_end(ap);
	return n;
}

int
main(void)
{
	FILE *in;
	int n;

	out = tmpfile();
	CHECK(out != NULL);
	if (out == NULL)
		return check_done("printf");
	n = fprintf(out, "%d %s", 5, "five");
	CHECK(n == 6 && strcmp(text(), "5 five") == 0);
	/* the argument after a 64-bit one is the right one */
	n = fprintf(out, "%lld|%s|%llx|%d", 1234567890123LL, "next", 0xfedcba9876543210ULL, 9);
	CHECK(n == 37 && strcmp(text(), "1234567890123|next|fedcba9876543210|9") == 0);
	n = fprintf(out, "%lu %zu", 4000000000UL, sizeof(char));
	CHECK(n == 12 && strcmp(text(), "4000000000 1") == 0);
	n = viav(out, "%5.2f|%-4s|%04d", 3.14159, "ab", 42);
	CHECK(n == 15 && strcmp(text(), " 3.14|ab  |0042") == 0);
	/* longer than the buffer on the stack, and just at its end */
	n = fprintf(out, "%1500d.", 1);
	CHECK(n == 1501 && strlen(text()) == 1501 && got[1499] == '1' && got[1500] == '.');
	n = fprintf(out, "%511d", 1);
	CHECK(n == 511 && strlen(text()) == 511);
	n = fprintf(out, "%512d", 1);
	CHECK(n == 512 && strlen(text()) == 512 && got[511] == '1');
	n = fprintf(out, "%s", "");
	CHECK(n == 0 && *text() == '\0');
	(void)fclose(out);
	/* a stream that takes nothing */
	in = fopen("/dev/null", "r");
	CHECK(in != NULL);
	if (in != NULL) {
		CHECK(fprintf(in, "%d", 5) < 0);
		(void)fclose(in);
	}
	/* stdout, for the eye and the count */
	n = printf("  printf: %lld\n", 4294967296LL);
	CHECK(n == 21);
	n = viastdout("  vprintf: %lld\n", 4294967297LL);
	CHECK(n == 22);
	return check_done("printf");
}
