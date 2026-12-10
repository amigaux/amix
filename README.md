# amix

One repository that builds the Amiga UNIX (Amix) system: the kernels for the
68030 and the 68040/68060, the loadable-module system, the drivers, the
generic modules, the package tools, the outside software packaged for Amix,
and the install media.

Amix 1.1 is out: the install media are on
[amigaux/amix-media](https://github.com/amigaux/amix-media/releases), and the
packages at <http://pkg.amigaux.org/1.1>. Installing it:
<https://amigaux.org/install/>.

## Just want to build one package, or a program of your own?

You need Linux on x86-64 with git, make and docker; `tools/host-setup` prints
the packages for your machine ([What you need](docs/BUILDING.md#what-you-need)).

You need no cross compiler of your own, and you need not clone or build
gcc14-cross-amix. `make tools` pulls the build container, which holds both
cross toolchains and the Amix sysroot, and `make recipes/<name>` builds one
package in it, in minutes:

```sh
git clone https://github.com/amigaux/amix.git && cd amix
system/fetch-amix-system ../amix-system
make tools SYSTEM=../amix-system
make recipes/grep SYSTEM=../amix-system    # out/userland/pkgs/grep-2.5.1a-10.pkg
```

The full guide is
[Building one package, the easy way](userland/packages/README.md#building-one-package-the-easy-way);
its "A new package" part shows how to port your own software.

To compile one C program of your own you need only docker:
`tools/amix-cc hello.c -o hello`
([Compile your own program](docs/BUILDING.md#compile-your-own-program)).

## Build it yourself

You need Linux on x86-64 with git, make and docker (the packages and commands
for Debian, Ubuntu, Fedora and Arch are in [What you need](docs/BUILDING.md#what-you-need);
`tools/host-setup` prints them for your machine), a full clone (not shallow),
network for the first run, about 7 GB of disk, and time.

`make dist` builds the whole release from this repository, every kernel,
module, driver and package and the install media, in a container, the same
bytes on any machine:

```sh
git clone https://github.com/amigaux/amix.git && cd amix
system/fetch-amix-system ../amix-system
make tools SYSTEM=../amix-system
make dist  SYSTEM=../amix-system RELEASE_PUBLIC=1
```

`make tools` downloads the published build images (about 0.9 GB); with
`TOOLS_FROM_SOURCE=1`, or when the download fails, it builds them, in about 19
minutes on a 32-thread machine. `make dist` took 28 minutes there. Everything
lands in `out/`. If `make tools` stops on a download, run it again later:
every download is pinned, and what was fetched is kept.
[docs/BUILDING.md](docs/BUILDING.md) explains each step, what it builds, and how
to check a build against a release; [docs/RELEASING.md](docs/RELEASING.md) how
releases are made.

## Which repository do I need?

- To install and use Amix: <https://amigaux.org> and the media on
  [amigaux/amix-media](https://github.com/amigaux/amix-media/releases).
- To build or port software for Amix, one package or the whole release: this
  repository.
- To work on the compiler itself: [toolchain/README.md](toolchain/README.md)
  and [amigaux/gcc14-cross-amix](https://github.com/amigaux/gcc14-cross-amix).
  Building packages does not need it.
- Facts about the platform (the hardware, the kernel, the system):
  [amigaux/grimoire](https://github.com/amigaux/grimoire).

## Status

Every directory below holds its project, moved in with its history kept.
Projects that other developers lead are pinned by commit (see Principles).

## Layout

| Directory | What lives there |
|-----------|------------------|
| `kernel/port/` | The 68040/68060 kernel, pinned by commit to a fork of Antti Sokero's port |
| `kernel/k30/` | The 68030 kernel, cut from Commodore's relink kit |
| `kernel/dlm/` | Loadable modules: boot loaders, module core, ABI kit, spec, kbootset |
| `kernel/drivers/` | Hardware drivers, one directory each, recipe inside |
| `kernel/modules/` | Generic loadable modules, recipe inside |
| `userland/pkgtools/` | apkg, the Heirloom package engine, catalog tools |
| `userland/packages/` | Outside software, flat, one directory per package |
| `media/` | CD, netinstall and floppy builders, install profiles |
| `toolchain/` | Cross-compiler pins and the container recipe |
| `system/` | The system-file manifest and the replaced-files list; the files live in `amix-system` |
| `release/` | Lock files, one per release |
| `build/` | `make dist`, the build container, the packaging framework |
| `tools/` | Host-side developer tools |
| `docs/` | Building, layout, ownership, release process |
| `.github/` | CODEOWNERS, CI, templates |

## Principles

- The tree follows the two catalogs: everything under `kernel/` ships in the
  kernel-space catalog, everything under `userland/` in the userland catalog.
- A package's recipe lives next to its code; `userland/packages/` holds only
  outside software.
- Packages are flat: the installer set and the category are fields, not
  directories.
- The cross compilers that build Amix are pinned in `toolchain/`; developer
  tools that run on the box are ordinary packages.
- Projects that other developers lead stay in their own repositories and are
  pinned here by commit; they can move in later with their history.

## More

What each release brings: [docs/WHATS-NEW.md](docs/WHATS-NEW.md). The
project's home is <https://amigaux.org>.

## Licence

MIT, see [LICENSE](LICENSE). A directory that carries its own LICENSE keeps it.
