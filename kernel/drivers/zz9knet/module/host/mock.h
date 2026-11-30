/* mock.h -- the host tests' model card and kernel controls (mock.c) */
#ifndef _MOCK_H
#define _MOCK_H

#define NCARDS		3
#define FW_SLOTS	32		/* MNT's firmware's backlog */
#define EMU_CAP		128		/* the emulator's queue, and the 2.8 line's backlog */

/* struct card's kind */
#define K_MNT		0		/* MNT's firmware (1.13) */
#define K_EMU		1		/* Amiberry's emulation (reports 2.8) */
#define K_FW28		2		/* the 2.8 line (BlitterStudio 2.8.0-2.9.1; models 2.9.1) */
#define WIRE_MAX	512

struct slot {
    unsigned int	len, serial;
    unsigned char	bytes[2048];
};

struct card {
    unsigned long	id, phys, size;
    int			kind;		/* K_* */
    unsigned int	caps;		/* K_FW28: the capability bits at 0x8A */
    int			link;		/* K_FW28: link ready (0x8A bit 8) */
    int			offset2;	/* K_FW28: frames placed 2 bytes later, length bit 15 */
    int			land_len;	/* a frame that arrives just after the driver reads an empty header */
    unsigned char	land[1600];
    int			dead;		/* a bus error at its registers */
    unsigned int	fw;
    int			line;		/* 6 or 2: the line its interrupt is wired to */
    int			int_dead;	/* its interrupt never comes */
    int			enabled, pending;
    unsigned char	mac[6], mac_was[6];
    int			mac_stuck;	/* a write to MAC_LO puts mac_was back */
    unsigned int	serial;		/* the last serial given */
    int			n, r;		/* frames held, the one shown */
    struct slot		slot[EMU_CAP];
    unsigned int	dropped;
    unsigned char	tx[0x2000];
    unsigned int	tx_result;
    int			tx_fail;
    int			sends, wire_n, wire_len[WIRE_MAX];
    unsigned char	wire[WIRE_MAX][1600];
    /* what the driver did */
    int			reads, writes, long_reads, long_writes, config_writes;
    int			releases, empty_releases, refused_releases, rx_win_writes;
    int			bare_releases;	/* releases written as 1 */
    int			odd_releases;	/* releases whose value was not the serial shown */
    int			hdr_long_reads;	/* header reads as one longword */
    int			restarts;	/* K_FW28: receive side restarted */
    int			mac_hi_writes, mac_mid_writes, mac_lo_writes;
};
extern struct card	cards[];
extern int		ncards;

extern int	host_ipl, host_alloc_fail, host_live, host_attach_fail, host_raised;
extern int	host_l6_dead, host_l6_storm, host_ifs_count, host_spt_pages, host_spt_frees;
extern char	host_console[];
extern void	(*host_upstream_hook)();

void	card_new(), card_receive(), card_pass(), card_restart();
int	card_line();
void	host_tick();
int	host_tick_armed(), host_interrupts(), host_attached();
#endif
