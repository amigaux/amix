# Testing a package without an Amiga

You can run your package on Amix in an emulator on your own computer. You need Amiberry, the
ready-installed 68030 disk image from the release, and a ready machine file from amigaux.org. This
page takes a package from `make recipes/<name>` to the test lines you paste into your pull request.

Every command on this page was run as written, in December 2026, on a Linux x86-64 host. The run
used Amiberry 8.5.0, the 1.1.4 image and the `bzip2` package; the commands below name the 1.1.5
image, the current release. `tests/smoke.sh` is required in every new package, also in a first
pull request; only running it on an Amix system (this page) is optional there, as the maintainers
run every package on Amix when they merge
([`first-package.md`](first-package.md#9-man-pages-the-smoke-test-and-the-readme) §9).

## What you need

- **A Linux x86-64 host with docker** to build the package
  ([`docs/BUILDING.md`](../../../docs/BUILDING.md#what-you-need)). The emulator part should also
  work on macOS and Windows, but nobody has tried it there. The package build itself needs Linux
  with docker.
- **Amiberry 8.5.0 or a later tagged release**, from
  [Amiberry's releases](https://github.com/BlitterStudio/amiberry/releases). Use a release, not a
  development build: development builds between releases have had faults with this kind of system.
  The 68040/68060 image for the Z3660 will need the amigaux fork of Amiberry instead; this page
  uses only the 68030 image.
- **A Kickstart ROM image.** Bring your own Kickstart 2.04 (37.175) ROM image for the A3000, dumped
  from your own machine or from a commercial set; check it against the SHA-1 printed in the machine
  file. We never supply one.
- **No root on the host.** The emulator's network needs no set-up on the host.

## How long it takes

Measured on a busy host. Your times may be shorter.

| Step | Time |
|---|---|
| First boot: from Start to the first question | seconds |
| First boot: from the last answer to a working `ssh` | about 4.5 minutes |
| A later start, to a working `ssh` | 43 to 45 seconds |
| A start after the emulator ended abruptly (the system repairs its disk) | about 1.5 minutes |
| `make recipes/bzip2`, with the build images already on the host | about 1 minute |
| Copying the stage to the machine | 6 to 9 seconds |
| The `bzip2` test (`guest.sh`) | 3.5 to 4 minutes |
| `apkg update`, `apkg upgrade` | 4 seconds, about 2 minutes |

## 1. Get Amiberry

Work in an empty directory. On Linux, the release's AppImage:

```sh
curl -LO https://github.com/BlitterStudio/amiberry/releases/download/v8.5.0/Amiberry-8.5.0-x86_64.AppImage
chmod +x Amiberry-8.5.0-x86_64.AppImage
```

For a later release, take its AppImage from the releases page instead.

## 2. Get the disk image

The ready-installed 68030 image is in the
[latest release of amigaux/amix-media](https://github.com/amigaux/amix-media/releases/latest), as
`amix-<version>-k30-4g.zip`, with a `SHA256SUMS` file. For 1.1.5:

```sh
curl -LO https://github.com/amigaux/amix-media/releases/download/1.1.5/amix-1.1.5-k30-4g.zip
curl -LO https://github.com/amigaux/amix-media/releases/download/1.1.5/SHA256SUMS
sha256sum -c --ignore-missing SHA256SUMS
unzip amix-1.1.5-k30-4g.zip
```

`sha256sum` must print `OK` for the zip. The zip holds the disk image `amix-1.1.5-k30-4g.img`.

## 3. Get the machine file and check your Kickstart

The ready machine file is `amigaux-a3000-030-scsi.uae`, listed on
[amigaux.org's emulator page](https://amigaux.org/install/emulator/). It describes an A3000 with a
68030, the disk image as its SCSI disk, and a network that needs nothing on the host.

```sh
curl -LO https://amigaux.org/downloads/amiberry/amigaux-a3000-030-scsi.uae
sha1sum kickstart-a3000-2.04.rom          # your ROM image's name
```

The SHA-1 must be the one in the first lines of the `.uae` file. Then edit the file: replace the
two `/path/to/` paths, on the `kickstart_rom_file=` and `hardfile2=` lines, with the full paths of
your ROM image and of `amix-1.1.5-k30-4g.img`. Change no other line.

The file's two `slirp_redir=` lines forward the host's port 2222 to the machine's SSH server and
port 2323 to its telnet. How this network works:
[networking in the emulator](https://amigaux.org/docs/emulator-network/).

## 4. Start the machine

Start Amiberry from a shell where `trap '' PIPE` was run first:

```sh
trap '' PIPE; ./Amiberry-8.5.0-x86_64.AppImage -f amigaux-a3000-030-scsi.uae
```

Without it, an interrupted copy out of the machine ends the released emulator, and the machine with
it; the system then repairs its disk at the next start.

Amiberry opens with the file loaded. If it shows "First-run setup: Only the bundled AROS fallback
was detected", ignore it: the `.uae` file names your ROM. Press **Start**.

## 5. Answer the first-boot questions

The image has never been started, so it asks a few questions once, in the emulator's window; the
first comes within seconds of Start. They are listed on amigaux.org's
[first boot page](https://amigaux.org/docs/first-boot/); the default answer (RETURN) is right for
most of them. Wait for each question before you type.

**Give root a real password** when the system asks for one. The machine file's forwarded ports
listen on all of the host's network interfaces, not only on the local machine, so other computers
on your network may reach the machine's login. Answer RETURN (yes) to "Do you want to allow root to
log in over the network?".

Then wait for the `login:` prompt in the window. On the first boot it took about 4.5 minutes after
the last answer.

## 6. Log in with ssh

```sh
ssh -p 2222 root@127.0.0.1
```

The first time, `ssh` asks whether to trust the machine's host key: answer `yes`. Then give root's
password. `uname -a` on the machine prints a line like
`UNIX_System_V amix-ffff 4.0 2.1c 0800430 Amiga (Unlimited) m68k`. Type `exit` to leave.

If `ssh` says `Connection reset by peer`, the machine is still starting: wait for `login:` in the
window and try again.

## 7. Optional: bring the machine up to date

The image has the packages of its release. To test against the packages published on
pkg.amigaux.org today:

```sh
ssh -p 2222 root@127.0.0.1 'apkg update'
ssh -p 2222 root@127.0.0.1 'apkg upgrade'
```

`apkg upgrade` says in its last lines whether the machine must be restarted. In the run behind this
page it upgraded seven packages and needed no restart.

## 8. Build and stage your package

From the top of an amix checkout. The first two lines set up the build once, as in
[`first-package.md` §1](first-package.md#1-check-your-set-up); skip them if you have done that.
Use your package's name in place of `bzip2`:

```sh
system/fetch-amix-system ../amix-system
make tools SYSTEM=../amix-system
make recipes/bzip2 SYSTEM=../amix-system
AMIX_BUILD_ROOT=out/build/userland sh userland/packages/tools/pkg-smoke/prepare.sh userland/packages/bzip2
```

`prepare.sh` puts the package, its tests, an admin file and the test script `guest.sh` in
`out/pkg-smoke/stage/`. What it stages, and what `guest.sh` does, is in
[`tools/pkg-smoke/README.md`](../tools/pkg-smoke/README.md).

## 9. Copy the stage to the machine

Remove `/tmp/pks` on the machine before each copy. A second `scp -r` over an existing `/tmp/pks`
lands one level deeper, in `/tmp/pks/stage`, and the test then runs the old package again without a
word. Then copy with `scp`:

```sh
ssh -p 2222 root@127.0.0.1 'rm -rf /tmp/pks'
scp -O -P 2222 -r out/pkg-smoke/stage root@127.0.0.1:/tmp/pks
```

or with `tar` over `ssh`:

```sh
ssh -p 2222 root@127.0.0.1 'rm -rf /tmp/pks'
tar cf - -C out/pkg-smoke/stage . | ssh -p 2222 root@127.0.0.1 'mkdir /tmp/pks; cd /tmp/pks; tar xf -'
```

`scp` needs `-O`, because the machine's SSH server has no SFTP.

## 10. Run the test

```sh
ssh -p 2222 root@127.0.0.1 'sh /tmp/pks/guest.sh /tmp/pks 2>&1 | tee /tmp/pks/run.log'
```

`guest.sh` installs the package, checks it, runs its smoke test and removes it again. Every result
line starts with `RES`. For `bzip2` it printed, shortened here:

```
== guest: UNIX_System_V amix-ffff 4.0 2.1c 0800430 Amiga (Unlimited) m68k
RES push all files match MANIFEST.sum
RES pkgadd is /usr/apkg/bin/pkgadd
== bzip2 (bzip2-1.0.8-5.pkg)
RES pkgadd bzip2 rc=0
   PKGINST:  bzip2
   VERSION:  1.0.8-5
    STATUS:  completely installed
RES pkgchk bzip2 rc=0
RES files bzip2 22
RES smoke-rc bzip2 0
RES ok   sample1.ref -1 compresses byte-identical to upstream's sample1.bz2
...
RES smoke PASS
RES pkgrm bzip2 rc=0
RES after-rm bzip2 gone
RES after-rm bzip2 contents-lines 0
RES guest done
```

The package passed if you see `rc=0` after `pkgadd`, `pkgchk` and `pkgrm`, `RES smoke PASS`,
`gone` and `contents-lines 0`.

Let it finish. If you stop it with Ctrl-C, the test ends partway and the package stays installed on
the machine.

## 11. Fetch the log

```sh
scp -O -P 2222 root@127.0.0.1:/tmp/pks/run.log .
scp -O -P 2222 root@127.0.0.1:/tmp/pks/out.tar .
```

`run.log` is what step 10 printed. `out.tar` holds the logs of `pkgadd`, `pkgchk`, the smoke test
and `pkgrm`, for when something failed. Fetch them before you stop the machine: `/tmp` on the
machine is emptied at every start.

## 12. Stop the machine

```sh
ssh -p 2222 root@127.0.0.1 'cd /; shutdown -i0 -g0 -y'
```

Wait for `The system is halted` in the window, then press F12 and choose **Quit**. Next time, start
it as in step 4: there are no questions, and `ssh` works after about 45 seconds.

## 13. What to put in the pull request

Paste into the pull request:

- the emulator's name and version, for example Amiberry 8.5.0;
- the machine's `uname -a`: the first line of `run.log`, `== guest: …`;
- the disk image's name, for example `amix-1.1.5-k30-4g`, and whether you ran `apkg upgrade`;
- the `RES` lines of `run.log`.

Also write the result in your package's README, under **Test result**
([`first-package.md` §9](first-package.md#9-man-pages-the-smoke-test-and-the-readme)).

## Troubleshooting

- **`ssh` says `Connection reset by peer`.** The machine is still starting. Wait for `login:` in the
  window.
- **`scp` ends with `Connection closed`.** Add `-O`.
- **Amiberry closed while a copy was interrupted** (its exit status is 141). Start it from a shell
  where `trap '' PIPE` was run (step 4). The next start repairs the disk by itself and takes about
  1.5 minutes.
- **The test shows your old package, or `mkdir` fails in the `tar` copy.** `/tmp/pks` was already
  there: remove it and copy again (step 9).
- **Amiberry shows "First-run setup: Only the bundled AROS fallback was detected".** Ignore it and
  press Start; the `.uae` file names your ROM.
- **The first start stops.** amigaux.org's emulator page says a read-only image cannot be started,
  and gives `chmod u+w amix-1.1.5-k30-4g.img` for it. The 1.1.4 zip unpacked writable in the run
  behind this page, so this was not needed and is untested here.
- **Amiberry closed after a large `ping` from the machine.** Amiberry 8.5.0 does that with a 4000
  byte packet; keep `ping` to its usual size.
- **Anything else in the machine file.** Change only the two paths. amigaux.org's
  [emulator page](https://amigaux.org/install/emulator/) says which other lines break the system.

## Not tested

- macOS and Windows hosts;
- a Kickstart 3.x ROM in the A3000 machine;
- a build host that must first download the build images (`make tools` on a new machine);
- Amiberry from a distribution's packages instead of an upstream release.
