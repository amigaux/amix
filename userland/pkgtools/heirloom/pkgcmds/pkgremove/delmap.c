/*
 * CDDL HEADER START
 *
 * The contents of this file are subject to the terms of the
 * Common Development and Distribution License (the "License").
 * You may not use this file except in compliance with the License.
 *
 * You can obtain a copy of the license at src/OPENSOLARIS.LICENSE
 * or http://www.opensolaris.org/os/licensing.
 * See the License for the specific language governing permissions
 * and limitations under the License.
 *
 * When distributing Covered Code, include this CDDL HEADER in each
 * file and include the License file at src/OPENSOLARIS.LICENSE.
 * If applicable, add the following below this CDDL HEADER, with the
 * fields enclosed by brackets "[]" replaced with your own identifying
 * information: Portions Copyright [yyyy] [name of copyright owner]
 *
 * CDDL HEADER END
 *
 * Portions Copyright 2026 Jussi Alanärä.  Amix port changes are marked
 * "AMIX PORT" at each site and listed in heirloom/AMIX-PORT.md.
 */

/*
 * Copyright 2006 Sun Microsystems, Inc.  All rights reserved.
 * Use is subject to license terms.
 */

/* Copyright (c) 1984, 1986, 1987, 1988, 1989 AT&T */
/* All Rights Reserved */

/*	from OpenSolaris "delmap.c	1.27	06/11/17 SMI"	*/

/*
 * Portions Copyright (c) 2007 Gunnar Ritter, Freiburg i. Br., Germany
 *
 * Sccsid @(#)delmap.c	1.2 (gritter) 2/24/07
 */

#include <stdio.h>
#include <errno.h>
#include <string.h>
#include <limits.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/types.h>
#include <pkgstrct.h>
#include <locale.h>
#include <libintl.h>
#include <pkglib.h>
#include <libadm.h>
#include <libinst.h>

extern int	dbchg, warnflag, otherstoo;
extern char	*pkginst;

#define	EPTMALLOC	128

#define	ERR_WRENT	"write of entry failed, errno=%d"
#define	ERR_MEMORY	"no memory, errno=%d"
#define	ERR_READ_C	"bad read of contents file"
#define	ERR_READ_DB	"bad read of the database"

extern struct cfent	**eptlist;
extern int	eptnum;

/*
 * AMIX PORT: the contents line at the current position, when its text
 * does not hold the package instance name anywhere, is copied to vfpo
 * as it is and skipped: 1.  0 leaves the line to srchcfile (it names
 * the package, it is the last line, or it is not a path entry).
 *
 * srchcfile(ept, "*") parses every field of every line and putcvfpfile
 * writes it back; on a 68030 that cost about 6.6 ms a line, 85 s of CPU
 * per pass over a 12908-line contents file, and pkgremove makes two
 * passes (delmap 0 and 1) whatever the size of the package.  A line that
 * does not name the package is one eptstat leaves alone in both passes.
 */
static int
skip_foreign(VFP_T *vfp, VFP_T *vfpo, const char *pkg)
{
	char	*p = vfpGetCurrCharPtr(vfp);
	char	*e, *q;
	long	rem = (long)vfpGetBytesRemaining(vfp);
	size_t	plen = strlen(pkg);
	size_t	len;

	if (rem <= 1 || *p != '/' || plen == 0)
		return (0);
	e = memchr(p, '\n', (size_t)rem);
	if (e == NULL)
		return (0);
	len = (size_t)(e - p) + 1;
	for (q = p; q + plen <= e; q++) {
		if (*q == *pkg && strncmp(q, pkg, plen) == 0)
			return (0);
	}
	vfpPutBytes(vfpo, p, len);
	vfpIncCurrPtrBy(vfp, len);
	return (1);
}

int
delmap(int flag, char *pkginst)
{
	struct cfent	*ept;
	struct pinfo	*pinfo;
	VFP_T		*vfp;
	VFP_T		*vfpo;
	int		n;
	char		*unknown = "Unknown";


	if (!ocfile(&vfp, &vfpo, 0L)) {
		quit(99);
	}

	/* re-use any memory used to store pathnames */
	(void) pathdup(NULL);

	if (eptlist != NULL)
		free(eptlist);
	eptlist = (struct cfent **)calloc(EPTMALLOC,
					sizeof (struct cfent *));
	if (eptlist == NULL) {
		progerr(gettext(ERR_MEMORY), errno);
		quit(99);
	}

	ept = (struct cfent *)calloc(1,
				(unsigned)sizeof (struct cfent));
	if (!ept) {
		progerr(gettext(ERR_MEMORY), errno);
		quit(99);
	}

	eptnum = 0;
	for (;;) {
		if (skip_foreign(vfp, vfpo, pkginst))
			continue;
		if ((n = srchcfile(ept, "*", vfp, (VFP_T *)NULL)) == 0)
			break;
		if (n < 0) {
			char	*errstr = getErrstr();
			progerr(gettext("bad read of contents file"));
			progerr(gettext("pathname=%s"),
				(ept->path && *ept->path) ? ept->path :
				unknown);
			progerr(gettext("problem=%s"),
				(errstr && *errstr) ? errstr : unknown);
			/*
			 * AMIX PORT: was a raw exit(99) - it bypassed
			 * quit() entirely: no cleanup, no unlockinst
			 * (leaving a bogus ST_QUIT "stale lock" record
			 * for the next run) and none of the quit
			 * diagnostics.
			 */
			quit(99);
		}
		pinfo = eptstat(ept, pkginst, (flag ? '@' : '-'));
		if (ept->npkgs > 0) {
			if (putcvfpfile(ept, vfpo)) {
				progerr(gettext(ERR_WRENT), errno);
				quit(99);
			}
		}

		if (flag || (pinfo == NULL)) {
			/*
			 * AMIX PORT: srchcfile() callocs a fresh pinfo
			 * chain for EVERY record read, and reusing the
			 * same cfent for the next record orphaned the
			 * old chain: on a 28k-record contents file
			 * several MB leaked here, killing pkgremove
			 * with "no memory for package information"
			 * under the Amix per-process budget.  When our
			 * package is not referenced (pinfo == NULL)
			 * the chain is guaranteed to contain only
			 * srchcfile-allocated nodes (eptstat makes no
			 * pool insertions in that case), so it can be
			 * freed safely.
			 */
			if (pinfo == NULL) {
				struct pinfo	*pi, *pinext;

				for (pi = ept->pinfo; pi != NULL;
				    pi = pinext) {
					pinext = pi->next;
					free(pi);
				}
				ept->pinfo = NULL;
			}
			continue;
		}

		dbchg++;

		/*
		 * If (otherstoo > 0), more than one package has an
		 * interest in the ept entry in the database. Setting
		 * ept->ftype = '\0' effectively marks the file as being
		 * "shared", thus ensuring the ept entry will not
		 * subsequently be removed. Shared editable files (ftype
		 * 'e') are a special case: they should be passed to a
		 * class action script if present. Setting ept->ftype =
		 * '^' indicates this special case of shared editable
		 * file, allowing the distinction to be made later.
		 */
		if (!pinfo->editflag && otherstoo)
			ept->ftype = (ept->ftype == 'e') ? '^' : '\0';
		if (*pinfo->aclass)
			(void) strcpy(ept->pkg_class, pinfo->aclass);
		eptlist[eptnum] = ept;

		ept->path = pathdup(ept->path);
		if (ept->ainfo.local != NULL)
			ept->ainfo.local = pathdup(ept->ainfo.local);

		ept = (struct cfent *)calloc(1, sizeof (struct cfent));
		if ((++eptnum % EPTMALLOC) == 0) {
			eptlist = (struct cfent **)realloc(eptlist,
			(eptnum+EPTMALLOC)*sizeof (struct cfent *));
			if (eptlist == NULL) {
				progerr(gettext(ERR_MEMORY), errno);
				quit(99);
			}
		}
	}

	eptlist[eptnum] = (struct cfent *)NULL;

	n = swapcfile(&vfp, &vfpo, pkginst, dbchg);
	if (n == RESULT_WRN) {
		/*
		 * AMIX PORT: this warnflag++ was SILENT - the eventual
		 * exit code 2 ("partially failed") gave no hint of the
		 * cause.  swapcfile itself logs details to stderr; name
		 * the phase here.
		 */
		progerr(gettext(
		    "contents file swap reported a warning (delmap flag=%d)"),
		    flag);
		warnflag++;
	} else if (n == RESULT_ERR) {
		quit(99);
	}

	return (0);
}
