# xmine 1.0.3-Xaw

xmine is an X11 Minesweeper game for AMIX using the X Consortium Athena Widget Set (Xaw) and the bundled Free Widget Foundation Canvas widget. The AMIX port is maintained by SonnyJim.

## Version

- Upstream version: 1.0.3-Xaw
- Package revision: 1
- Package variant: shared (`1.s`)
- Upstream URL: http://distcache.freebsd.org/local-distfiles/joerg/xmine-1.0.3-Xaw.tar.gz
- SHA256: `6b2d3db4875d6b350f5d03e7d5d0379fc38e5f7ab6898152d0d7fc77b1b01f1f`

The build uses a fresh extraction of the verified upstream archive. No upstream source modifications are made.

## Patches

None. The package builds the unmodified upstream source archive.

## Configure and build notes

The upstream generated FreeBSD/XFree86 Makefile is not used. The package compiles `Canvas.c` and `xmine.c` directly with the AMIX GCC14 toolchain.

The package provides a shared X11 build installed under `/opt/amix/X11R6`.

The installed package filenames are kept within the 14-byte filename limit of the AMIX S5 filesystem.

The application uses X bitmap resources (`.xbm`); Xpm is not required.

## Linkage

The executable dynamically links against the X11R6.3 shared client libraries:

- Xaw
- Xt
- Xmu
- Xext
- X11
- SM
- ICE

The executable uses `/opt/amix/X11R6/lib` as its runtime RPATH. It also supplies its own `_XtInherit` symbol using X11R6.3's `libXtInherit.a`.

The bundled Canvas widget is compiled directly into the executable. It is not a separate shared library.

## Limits

The application requires a working X11 display and an installed Xaw client-library environment.

The application checks the X screen plane count and selects its monochrome or colour presentation accordingly. It does not require Xpm or Xaw3d; standard Xaw is sufficient.

## Licensing

The xmine application source contains Paul Falstad's copyright notice and Joerg Wunsch's four-clause BSD-style redistribution terms. The required acknowledgement is:

> This product includes software developed by Paul Falstad and Joerg Wunsch.

The bundled Canvas widget by Robert H. Forsman Jr. is licensed under the GNU Library General Public License, version 2 or (at your option) any later version.

The package declares:

`BSD-4-Clause AND LGPL-2.0-or-later`

The package installs the complete BSD-4-Clause and LGPL-2.0-or-later licence texts as `LICENSE.BSD` and `LICENSE.LGPL`, along with the component copyright notices, original source archive, and X11R6.3 notices.

Because Canvas is compiled into the executable, the package includes the target `Canvas.o` and `xmine.o` files and instructions for relinking against a modified Canvas widget. These files are installed under:

`/opt/amix/X11R6/doc/xmine/source/relink/`

## Gates and test results

The shared build checks its Xaw and Xt dependencies, runtime RPATH, `_XtInherit` definition, text relocations, and GCC14 dynamic-string ordering.

The build rejects implicit declarations and pointer/integer conversion diagnostics.

`tests/smoke.sh` checks the installed executable, app-defaults, documentation, notices, licence texts, source archive, relinking materials, and manual page. It does not perform an X server or interactive GUI test.

Test result: the pre-rename package passed all 17 AMIX smoke checks. The S5-compatible filename changes require a fresh package build, installation and smoke test before submission.
