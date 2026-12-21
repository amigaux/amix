/*
 * z3660gate_test.c -- host test of the fixed-window gate (src/z3660gate.c)
 * on the model machine of z3660gate_model.c.
 *
 *   z3660gate_test              the cells; exit 0 = all pass
 *   z3660gate_test --rom VPOSR FILE...
 *                               check a over Kickstart files (the ROM walk on
 *                               real images; VPOSR in hex, e.g. 2300 AGA, 2000
 *                               ECS): one line per file, model and verdict
 *
 * Every refusal path, both parameter values and the parser; that each
 * refusal is one console line and leaves the window unread (or read only
 * where the checks before it read); that no check reads memory above 1 GB;
 * the mirror check against a TF1260-shaped mirror, its limits (blank memory),
 * and chance data (blank windows beside blank or busy memory).
 *
 * The same file, byte for byte, is beside each copy of z3660gate.c's tests.
 * MIT licence, see LICENSE in the directory that holds this copy.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <errno.h>
#include "z3660gate_model.h"

int	zg_printf( const char *fmt, ...);

/* the gate's console: captured */
static char	said[4096];
static int	lines;
int
zg_printf( const char *fmt, ...)
{
	va_list	ap;
	size_t	n = strlen( said);
	const char *p;

	va_start( ap, fmt);
	vsnprintf( said + n, sizeof said - n, fmt, ap);
	va_end( ap);
	for (p = said + n; *p; p++)
		lines += *p == '\n';
	return 0;
}
#define	printf	zg_printf
/* the gate's own `extern int printf();` is skipped under ZFW_HOOKS */

#define	ZFW(n)	zg_fixed_ ## n
#define	ZFW_TAG	"zg"
#include "z3660gate.c"
#undef	printf

static int	g_pass, g_fail;
#define CHECK(cond, msg) do { \
	if (cond) { g_pass++; printf( "  ok    %s\n", (msg)); } \
	else { g_fail++; printf( "  FAIL: %s   [%s:%d]\n      said: %s", (msg), __FILE__, __LINE__, said); } \
} while (0)

static char	*k_a4000[] = { "exec.library", "scsi.device", "A4000 bonus", "dos.library" };
static char	*k_a4000t[] = { "exec.library", "scsi.device", "NCR scsi.device", "A4000 bonus" };
static char	*k_a4030[] = { "exec.library", "A1000 Bonus", "scsi.device" };	/* 3.0, 39.106 */
static char	*k_a3000[] = { "exec.library", "scsi.device", "A3000 bonus" };
static char	*k_a3000b[] = { "exec.library", "A3000 Bonus" };		/* 3.0 beta */
static char	*k_a1200[] = { "exec.library", "scsi.device", "card.resource" };
static char	*k_bare[] = { "exec.library", "scsi.device", "dos.library" };	/* A3000 2.0, A500+ */
static char	*k_near[] = { "A4000 bonus2", "a4000 bonus", "A4000 bonu", "card.resourcex" };

#define	N(k)	(int)(sizeof (k) / sizeof (k)[0])
#define	SPAN	0x90000UL		/* z3660scsi's span; the gate's checks b, c use it */

/* a machine: Kickstart, chipset; chip RAM; the cards' memory */
static void
machine( kick, n, vposr)
char		**kick;
int		n;
unsigned short	vposr;
{
	zm_reset();
	zg_fixed_reset();
	said[0] = 0;
	lines = 0;
	zm_kick( kick, n);
	zm_vposr = vposr;
	zm_mem( 0, 0x00000400UL, 0x00200000UL);		/* chip RAM, mh_Lower past the header */
}

static int
gate()
{
	said[0] = 0;
	lines = 0;
	return zg_fixed_gate( ZM_WIN, SPAN);
}

static void
test_param()
{
	static struct { char *p; long mode; unsigned long bad; int lines; } t[] = {
		{ 0, 0, 0, 0 },		{ "", 0, 0, 0 },	{ "fixed=0", 0, 0, 0 },
		{ "fixed=1", 1, 0, 0 },	{ "fixed=-1", -1, 0, 0 },
		{ "cache=60 fixed=-1", -1, 0, 0 },	{ "fixed=1 cache=60", 1, 0, 0 },
		{ "fixedx=1", 0, 0, 0 },	{ "xfixed=1", 0, 0, 0 },
		{ "fixed=2", 0, 1, 1 },	{ "fixed=-2", 0, 1, 1 },	{ "fixed=", 0, 1, 1 },
		{ "fixed=1x", 0, 1, 1 },	{ "fixed=99999999", 0, 1, 1 },
	};
	char	msg[160];
	int	i;

	printf( "\n=== the fixed= parameter ===\n");
	for (i = 0; i < N(t); i++) {
		zg_fixed_reset();
		zg_fixed_mode = 7;
		said[0] = 0;
		lines = 0;
		zg_fixed_param( t[i].p);
		sprintf( msg, "\"%s\": mode %ld (want %ld), refused %lu, %d line(s)",
			t[i].p ? t[i].p : "(none)", zg_fixed_mode, t[i].mode, zg_fixed_bad, lines);
		CHECK( zg_fixed_mode == t[i].mode && zg_fixed_bad == t[i].bad && lines == t[i].lines, msg);
	}
}

static void
test_machine()
{
	static struct { char **k; int n; unsigned short v; long model; int pass; char *what; } t[] = {
		{ k_a4000, N(k_a4000), 0x2300, 4000, 1, "A4000 Kickstart, AGA (id 0x23)" },
		{ k_a4000, N(k_a4000), 0x2200, 4000, 1, "A4000 Kickstart, AGA (id 0x22)" },
		{ k_a4000, N(k_a4000), 0x3300, 4000, 1, "A4000 Kickstart, AGA NTSC (id 0x33)" },
		{ k_a4000t, N(k_a4000t), 0x2300, 4000, 1, "A4000T Kickstart, AGA" },
		{ k_a4030, N(k_a4030), 0x2300, 4000, 1, "A4000 3.0 Kickstart (A1000 Bonus), AGA" },
		{ k_a3000, N(k_a3000), 0x2000, 3000, 1, "A3000 Kickstart, ECS PAL (id 0x20)" },
		{ k_a3000, N(k_a3000), 0x3000, 3000, 1, "A3000 Kickstart, ECS NTSC (id 0x30)" },
		{ k_a3000b, N(k_a3000b), 0x2000, 3000, 1, "A3000 3.0 beta Kickstart (A3000 Bonus), ECS" },
		{ k_a1200, N(k_a1200), 0x2300, 1200, 0, "A1200 Kickstart, AGA" },
		{ k_a1200, N(k_a1200), 0x2000, 1200, 0, "A600 Kickstart, ECS" },
		{ k_a4000, N(k_a4000), 0x2000, 0, 0, "A4000 Kickstart, ECS" },
		{ k_a4000, N(k_a4000), 0x3000, 0, 0, "A4000 Kickstart, ECS NTSC (id 0x30, not AGA)" },
		{ k_a3000, N(k_a3000), 0x2300, 0, 0, "A3000 Kickstart, AGA" },
		{ k_a3000, N(k_a3000), 0x1000, 0, 0, "A3000 Kickstart, OCS" },
		{ k_bare, N(k_bare), 0x2000, 0, 0, "no tag (A3000 2.0, A500+), ECS" },
		{ k_bare, N(k_bare), 0x2300, 0, 0, "no tag, AGA" },
		{ k_near, N(k_near), 0x2300, 0, 0, "near-miss names, AGA" },
		{ 0, 0, 0x2300, 0, 0, "an empty ROM, AGA" },
	};
	char	msg[200];
	int	i, r;

	printf( "\n=== check a: the machine ===\n");
	for (i = 0; i < N(t); i++) {
		machine( t[i].k, t[i].n, t[i].v);
		r = gate();
		sprintf( msg, "%s: %s, model %ld, %d line(s), probe %lu, window reads %lu",
			t[i].what, r ? "refused" : "passed", zg_fixed_model, lines, zm_probe_calls, zm_rd_win);
		if (t[i].pass)
			CHECK( r == 0 && zg_fixed_model == t[i].model && zg_fixed_ok == 1
			       && zg_fixed_machine == 0 && lines == 0 && zm_probe_calls == 1, msg);
		else
			CHECK( r == ENXIO && zg_fixed_model == t[i].model && zg_fixed_machine == 1
			       && lines == 1 && strstr( said, ": no Z3660 expected") != 0
			       && strstr( said, "; 0x10000000 left alone (fixed=1 probes it)\n") != 0
			       && zm_probe_calls == 0 && zm_rd_win == 0 && zm_rd_bi == 0, msg);
	}
	machine( k_a1200, N(k_a1200), 0x2300);
	gate();
	CHECK( strcmp( said, "zg: no Z3660 expected on an A600/A1200-class machine; "
		       "0x10000000 left alone (fixed=1 probes it)\n") == 0,
	       "the A600/A1200 line, information in full");
	machine( k_a4000t, N(k_a4000t), 0x2300);
	gate();
	CHECK( zg_fixed_tags == 4, "the walk counts the four real tags, not the decoy");
	machine( k_a1200, N(k_a1200), 0x2300);
	zg_fixed_mode = 1;
	r = gate();
	CHECK( r == 0 && zg_fixed_machine == 0 && zm_rd_vposr == 0 && zm_rd_rom == 0 && zg_fixed_ok == 1,
	       "fixed=1 on the A1200 Kickstart: check a skipped (no ROM or VPOSR read), the board passes");
}

static void
test_never()
{
	printf( "\n=== fixed=-1 ===\n");
	machine( k_a4000, N(k_a4000), 0x2300);
	zg_fixed_mode = -1;
	CHECK( gate() == ENXIO && zg_fixed_never == 1 && lines == 1
	       && zm_rd_rom == 0 && zm_rd_vposr == 0 && zm_rd_bi == 0 && zm_rd_win == 0
	       && zm_probe_calls == 0 && strstr( said, "left alone (fixed=-1)") != 0,
	       "fixed=-1: ENXIO, one line, nothing read at all (ROM, VPOSR, bootinfo, window, probe)");
}

static void
test_ram_board()
{
	printf( "\n=== checks b and c: memory and boards in the window ===\n");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x10000000UL, 0x14000000UL);		/* Z3 RAM placed at the window */
	CHECK( gate() == ENXIO && zg_fixed_ram == 1 && zg_fixed_at == 0x10000000UL && lines == 1
	       && zm_probe_calls == 0 && zm_rd_win == 0,
	       "listed RAM at 0x10000000: refused (ram), one line, no probe, no window read");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x0FFF0000UL, 0x10000004UL);		/* reaches just into it */
	CHECK( gate() == ENXIO && zg_fixed_ram == 1, "memory ending 4 bytes into the window: refused");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x08000000UL, 0x10000000UL);		/* ends at it */
	zm_mem( 2, 0x10090000UL, 0x10100000UL);		/* starts past the span */
	CHECK( gate() == 0 && zg_fixed_ram == 0, "memory ending at the window, and starting past the span: passes");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x10000000UL, 0x10000000UL);		/* empty region */
	CHECK( gate() == 0, "an empty region (lower == upper) at the window: passes");

	machine( k_a4000, N(k_a4000), 0x2300);
	zm_board( 0, 0x0202, 0x54, 0x10000000UL, 0x01000000UL);	/* an A4091 placed there */
	CHECK( gate() == ENXIO && zg_fixed_board == 1 && zg_fixed_at == 0x10000000UL && lines == 1
	       && zm_probe_calls == 0 && zm_rd_win == 0 && strstr( said, "board 202:54 at 0x10000000") != 0,
	       "another Zorro III board at 0x10000000: refused (board), one line naming it, no probe");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_board( 0, 0x0202, 0x54, 0x0F000000UL, 0x01000001UL);
	CHECK( gate() == ENXIO && zg_fixed_board == 1, "a board ending 1 byte into the window: refused");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_board( 0, 0x144B, 0x01, 0x10000000UL, 0x08000000UL);	/* the Z3660 window's own entry */
	zm_board( 1, 0x0202, 0x54, 0x40000000UL, 0x01000000UL);	/* elsewhere */
	zm_board( 2, 0x2140, 0x0B, 0x00E90000UL, 0x00010000UL);	/* a Zorro II board */
	CHECK( gate() == 0 && zg_fixed_board == 0, "zorro:144b:01 itself, a board elsewhere, a Zorro II board: pass");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_board( 0, 0x144B, 0x02, 0x10000000UL, 0x01000000UL);	/* another Z3660 product */
	CHECK( gate() == ENXIO && zg_fixed_board == 1, "zorro:144b:02 over the window: refused (only 144b:01 is skipped)");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_board( 0, 0x0000, 0x00, 0x10000000UL, 0x00000000UL);	/* address but no id */
	CHECK( gate() == ENXIO && zg_fixed_board == 1, "a slot with an address and no id: not empty, refused");
}

static void
test_berr()
{
	printf( "\n=== check d: the probe read ===\n");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_probe_fault = 1;
	CHECK( gate() == ENXIO && zg_fixed_berr == 1 && zm_probe_calls == 1
	       && zm_probe_addr == ZM_WIN + 0x2024 && zm_rd_win == 0 && lines == 1
	       && zg_fixed_at == ZM_WIN + 0x2024,
	       "the probe at 0x10002024 faults: refused (berr), one line, no other window read");
	machine( k_a3000, N(k_a3000), 0x2000);
	zm_probe_fault = 1;
	CHECK( gate() == ENXIO && zg_fixed_berr == 1, "A3000 without a Z3660 (the probe faults): refused");
}

/* a TF1260-shaped A1200: 128 MB at 0x08000000, the window a mirror of it */
static void
tf1260( kick, n, vposr)
char		**kick;
int		n;
unsigned short	vposr;
{
	machine( kick, n, vposr);
	zm_mem( 1, 0x08000000UL, 0x10000000UL);
	zm_win_mode = ZM_WIN_MIRROR;
	zm_mirror_to = 0x08000000UL;
}

static void
test_mirror()
{
	printf( "\n=== check e: mirrors ===\n");
	tf1260( k_a1200, N(k_a1200), 0x2300);
	CHECK( gate() == ENXIO && zg_fixed_machine == 1 && zm_rd_win == 0 && zm_probe_calls == 0,
	       "issue 19 (A1200, TF1260 mirror), auto: refused at check a, the window never read");
	tf1260( k_a1200, N(k_a1200), 0x2300);
	zg_fixed_mode = 1;
	CHECK( gate() == ENXIO && zg_fixed_mirror == 1 && zg_fixed_at == 0x08000000UL && lines == 1
	       && zm_rd_win_lo >= 0x2024 && zm_rd_win_hi < 0x90000 && zm_rd_high == 0,
	       "issue 19 with fixed=1: refused at check e, the mirror named at 0x08000000, reads only in the span");
	tf1260( k_a4000, N(k_a4000), 0x2300);			/* an A4000 Kickstart on that card */
	CHECK( gate() == ENXIO && zg_fixed_mirror == 1, "an A4000 Kickstart on the TF1260 A1200: refused at check e");

	tf1260( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x08000020UL, 0x0FFFFFF0UL);		/* mh_Lower past the header, upper trimmed */
	CHECK( gate() == ENXIO && zg_fixed_mirror == 1 && zg_fixed_at == 0x08000000UL,
	       "region from 0x08000020: the bank's 64 KB-aligned start still found");

	machine( k_a4000, N(k_a4000), 0x2300);			/* a 64 MB card decoded twice in 128 MB */
	zm_mem( 1, 0x08000000UL, 0x0C000000UL);
	zm_win_mode = ZM_WIN_MIRROR;
	zm_mirror_to = 0x08000000UL;
	CHECK( gate() == ENXIO && zg_fixed_mirror == 1, "64 MB at 0x08000000 mirrored at the window: refused");

	machine( k_a4000, N(k_a4000), 0x2300);			/* chip RAM mirrored there */
	zm_win_mode = ZM_WIN_MIRROR;
	zm_mirror_to = 0;
	CHECK( gate() == ENXIO && zg_fixed_mirror == 1 && zg_fixed_at == 0,
	       "a mirror of chip RAM at 0: refused, named at 0x0");

	tf1260( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 0, 0, 0);
	zm_mem( 1, 0x08000000UL, 0x08088000UL);		/* the aperture's 64 KB not inside */
	zm_mirror_to = 0x08000000UL;
	CHECK( gate() == 0 && zg_fixed_undecided == 1, "a region too short to hold the aperture: no place, undecided, passes");

	/* the limit: a mirror of memory that is blank across the aperture
	 * (chip RAM left out, so that no other place decides) */
	tf1260( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 0, 0, 0);
	zm_blank_lo = 0x08080000UL; zm_blank_hi = 0x08090000UL;
	CHECK( gate() == 0 && zg_fixed_undecided == 1 && zg_fixed_mirror == 0,
	       "LIMIT: a mirror of blank memory (all zero over the 64 KB): undecided, passes (counted)");
	tf1260( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 0, 0, 0);
	zm_blank_lo = 0x08080000UL; zm_blank_hi = 0x08090000UL;
	zm_blank_v0 = 0x4E714E71UL; zm_blank_v1 = 0;
	CHECK( gate() == 0 && zg_fixed_undecided == 1, "LIMIT: a mirror of a two-value pattern: undecided, passes (counted)");
	tf1260( k_a4000, N(k_a4000), 0x2300);
	zm_blank_lo = 0x08080000UL; zm_blank_hi = 0x08090000UL;
	CHECK( gate() == 0 && zg_fixed_undecided == 0 && zg_fixed_mirror == 0,
	       "LIMIT: the same blank mirror beside chip RAM: chip RAM decides \"not a mirror of chip RAM\", passes");
	tf1260( k_a4000, N(k_a4000), 0x2300);
	zm_blank_lo = 0x08080000UL; zm_blank_hi = 0x0808FE00UL;	/* one busy sample left at the top */
	CHECK( gate() == ENXIO && zg_fixed_mirror == 1, "a mirror with one informative run in the 64 KB: refused");

	printf( "\n=== check e: boards with chance data ===\n");
	machine( k_a4000, N(k_a4000), 0x2300);			/* A4000 + Z3660: card RAM below the window */
	zm_mem( 1, 0x08000000UL, 0x10000000UL);
	CHECK( gate() == 0 && zg_fixed_mirror == 0 && zg_fixed_undecided == 0 && zg_fixed_ok == 1,
	       "a Z3660 beside 128 MB at 0x08000000: passes, decided (not a mirror)");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x08000000UL, 0x10000000UL);
	zm_win_mode = ZM_WIN_ZERO;
	CHECK( gate() == 0 && zg_fixed_mirror == 0 && zg_fixed_undecided == 0,
	       "a board whose aperture reads all zero, beside busy memory: passes");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x08000000UL, 0x10000000UL);
	zm_win_mode = ZM_WIN_ONES;
	CHECK( gate() == 0 && zg_fixed_mirror == 0, "a board whose aperture reads all ones: passes");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x08000000UL, 0x10000000UL);
	zm_win_mode = ZM_WIN_ZERO;
	zm_blank_lo = 0x08000000UL; zm_blank_hi = 0x10000000UL;	/* and memory all zero too */
	zm_mem( 0, 0, 0);
	CHECK( gate() == 0 && zg_fixed_mirror == 0 && zg_fixed_undecided == 1,
	       "a zero aperture beside all-zero memory: never refused (undecided)");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x08000000UL, 0x10000000UL);
	zm_win_mode = ZM_WIN_PATTERN;
	zm_blank_v0 = 0x11111111UL; zm_blank_v1 = 0x22222222UL;
	zm_blank_lo = 0x08080000UL; zm_blank_hi = 0x08090000UL;	/* memory: the same two-value pattern */
	zm_mem( 0, 0, 0);
	CHECK( gate() == 0 && zg_fixed_mirror == 0,
	       "a board and memory holding the same two-value pattern: never refused");
	machine( k_a3000, N(k_a3000), 0x2000);			/* A3000: 16 MB motherboard RAM */
	zm_mem( 1, 0x07000000UL, 0x08000000UL);
	CHECK( gate() == 0 && zg_fixed_model == 3000 && zg_fixed_ok == 1,
	       "A3000 (ECS) with a Z3660 at the fixed window: passes");

	printf( "\n=== memory the gate may not read ===\n");
	machine( k_a4000, N(k_a4000), 0x2300);
	zm_mem( 1, 0x40000000UL, 0x50000000UL);		/* Z3 RAM up high */
	zm_mem( 2, 0x3FFF0000UL, 0x48000000UL);		/* straddling 1 GB */
	CHECK( gate() == 0 && zm_rd_high == 0, "regions at or above 1 GB: nothing read there");
}

static void
romfiles( argc, argv)
int	argc;
char	**argv;
{
	int	i, r;

	for (i = 3; i < argc; i++) {
		machine( 0, 0, (unsigned short)strtoul( argv[2], 0, 16));
		if (zm_load_rom( argv[i])) {
			printf( "%-60s  not a 256 KB, 512 KB or 1 MB image\n", argv[i]);
			continue;
		}
		r = gate();
		printf( "%-60s  tags %3lu  model %4ld  %s", argv[i], zg_fixed_tags, zg_fixed_model,
			r ? said : "passes check a\n");
	}
}

int
main( argc, argv)
int	argc;
char	**argv;
{
	if (argc > 3 && strcmp( argv[1], "--rom") == 0) {
		romfiles( argc, argv);
		return 0;
	}
	printf( "=== the Z3660 fixed-window gate (z3660gate.c) ===\n");
	test_param();
	test_never();
	test_machine();
	test_ram_board();
	test_berr();
	test_mirror();
	printf( "\n=== FIXED-WINDOW GATE: %d passed, %d failed ===\n", g_pass, g_fail);
	return g_fail ? 1 : 0;
}
