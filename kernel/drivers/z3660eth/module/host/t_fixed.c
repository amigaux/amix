/*
 * t_fixed.c -- host tests of _load without an AutoConfig entry: z3660eth.c
 * behind the fixed-window gate (src/z3660gate.c, whose own tests are in
 * test/), on the gate's model machine and the firmware model of zmock.c.
 * A refused window: ENXIO, one console line, no register written, nothing
 * attached.  A passed one: the driver goes on to the MAC and attaches.
 */
#include "zhostk.h"
#include "../../src/z3660eth.h"
#include "zmock.h"

extern int	z3660eth_load(), z3660eth_unload(), z3660eth_reprobe;
extern unsigned long	z3660eth_fixed_ok, z3660eth_fixed_never, z3660eth_fixed_machine;
extern unsigned long	z3660eth_fixed_berr, z3660eth_fixed_ram, z3660eth_fixed_mirror;
void	z3660eth_fixed_reset();

static int	n_checks, n_fail;
static char	*cur;
#define CHECK(c) do { n_checks++; if (!(c)) { n_fail++; \
	printf("FAIL %s: %s (line %d)\n", cur, #c, __LINE__); } } while (0)

#define UNTOUCHED	0x5A5A5A5AUL		/* no write reached ZZ_CONFIG */
static unsigned char MAC[6] = { 0x00, 0x80, 0x10, 0x00, 0x01, 0x00 };
static char	*k4000[] = { "exec.library", "A4000 bonus" };
static char	*k1200[] = { "exec.library", "card.resource" };

/* a machine with this Kickstart, chip RAM and no AutoConfig Z3660 */
static void
machine(char *name, char **kick)
{
    cur = name;
    host_console[0] = 0;
    zm_power_on(MAC);
    zm.present = 0;
    zm.config = UNTOUCHED;
    zm_reset();
    z3660eth_fixed_reset();
    zm_kick(kick, 2);
    zm_mem(0, 0x400UL, 0x200000UL);
    z3660eth_reprobe = 1;			/* a fresh module: no cached verdict */
}

static int
lines()
{
    char *p;
    int n = 0;

    for (p = host_console; *p; p++)
	n += *p == '\n';
    return n;
}

static void
refused(char *params, unsigned long *counter, char *says)
{
    CHECK(z3660eth_load(params) == ENXIO);
    CHECK(*counter == 1 && z3660eth_fixed_ok == 0);
    CHECK(lines() == 1 && strncmp(host_console, "zen: ", 5) == 0 && strstr(host_console, says));
    CHECK(zm.config == UNTOUCHED && zm.strobes == 0 && zm.wire_n == 0);
    CHECK(host_ifs_count == 0 && !host_tick_armed() && host_live == 0);
}

static void
passed(char *params)
{
    CHECK(z3660eth_load(params) == 0);
    CHECK(z3660eth_fixed_ok == 1);
    CHECK(zm.config == ZZ_CONFIG_DISABLE && host_ifs_count == 1);
    CHECK(z3660eth_unload() == 0 && host_ifs_count == 0);
}

int
main()
{
    machine("a1200", k1200);
    refused("", &z3660eth_fixed_machine, "no Z3660 expected on an A600/A1200-class machine");
    CHECK(zm_rd_win == 0 && zm_probe_calls == 0);
    machine("a4000-fixed=-1", k4000);
    refused("intr=0 fixed=-1", &z3660eth_fixed_never, "(fixed=-1)");
    CHECK(zm_rd_rom == 0 && zm_rd_win == 0 && zm_probe_calls == 0);
    machine("a4000-no-card", k4000);
    zm_probe_fault = 1;
    refused("", &z3660eth_fixed_berr, "took a bus error");
    CHECK(zm_rd_win == 0);
    machine("a4000-memory-there", k4000);
    zm_mem(1, 0x10000000UL, 0x18000000UL);
    refused("", &z3660eth_fixed_ram, "lies there");
    CHECK(zm_rd_win == 0 && zm_probe_calls == 0);
    machine("a1200-mirror-fixed=1", k1200);
    zm_mem(1, 0x08000000UL, 0x0C000000UL);
    zm_win_mode = ZM_WIN_MIRROR;
    zm_mirror_to = 0x08000000UL;
    refused("fixed=1", &z3660eth_fixed_mirror, "mirrors memory at 0x8000000");

    machine("a4000-card", k4000);
    passed("");
    machine("a1200-card-fixed=1", k1200);
    passed("fixed=1");
    machine("autoconfig-card", k1200);		/* the gate is not asked */
    zm.present = 1;
    CHECK(z3660eth_load("fixed=-1") == 0);
    CHECK(z3660eth_fixed_never == 0 && zm_rd_rom == 0 && zm_probe_calls == 0);
    CHECK(z3660eth_unload() == 0);
    printf("t_fixed: %d checks, %d failed\n", n_checks, n_fail);
    return n_fail != 0;
}
