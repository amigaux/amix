# ambtool

`ambtool` is a small AMIX command-line companion for the **Amiberry Host Tools** interface. It runs inside AMIX and uses Amiberry's UAE Host Tools dispatcher to inspect and change emulator configuration, transfer files between AMIX and the emulator host, access the host clipboard, and control emulated floppy drives.

The project is a focused AMIX/m68k port of selected Host Tools functionality. It is based on the Host Tools project and its UAE resource / Host Tools dispatcher interfaces, rather than being a port of the complete AmigaOS installer, drivers, or libraries.  Currently not every feature of Host Tools is supported.  Currently tested with **Amiberry 8.6.0** but should work with any later versions with host tool support.

- Reference: <https://github.com/BlitterStudio/host-tools>
- Install prefix used by the AMIX package: `/opt/amix`
- Licence: **GNU GPL version 3 or later (`GPL-3.0-or-later`)**

Every invocation validates the Host Tools dispatcher before doing command-specific work. The current port intentionally fails closed when the dispatcher is missing or the emulator version is not >=8.6.0.  You may need to add the following to your Amiberry config to get the host tool interface to be available:

```
uaeboard=full_off
```

## Commands

### Version

Print the detected Host Tools dispatcher version:

```sh
ambtool version
```

### Configuration

Read or set an Amiberry configuration preference.  It is important to note that not every configuration change can happen dynamically within the emulator, some values can only be set during emulator startup.  The examples given are known to work, otherwise YMMV.

```sh
ambtool config get <name>
ambtool config set <name> <value>
ambtool config list
```

Examples:

```sh
ambtool config get native_code
ambtool config get cpu_model
ambtool config set native_code true
ambtool config set cpu_throttle -5.0
ambtool config set cpu_threaded true
```

The `config` command uses Amiberry's configuration interface. A successful `set` is not a substitute for a subsequent `get` when verifying a preference; read the value back to confirm what Amiberry accepted. Amiberry also reports success for a name it does not know, so `set` exits with status 0 for a misspelt name; `get` of that name then fails. A changed value can take a moment to show in `get`, because Amiberry applies it at its next preferences update.


Run `ambtool config list` to list the configuration options exposed by the
running Amiberry build. It prints one `name=value` entry per line, including
each option's current value. The list is generated from the active Amiberry
configuration store at runtime, so it follows the options exposed by that
build instead of a hard-coded list. Section comments are omitted. It lists
option names and their current values; it does not describe every permitted
value or range for each option.

### Copy a file from the host to AMIX (`get`)

```sh
ambtool get <host-path> <amix-destination> [force]
```

Examples:

```sh
ambtool get /home/user/Documents/readme.txt /mnt/readme.txt
ambtool get "/home/user/Amiga Disks/game.adf" "/mnt/game.adf"
ambtool get /home/user/Documents/readme.txt /mnt/readme.txt force
```

The source path is interpreted on the **Amiberry host**. The destination path is interpreted inside AMIX. Existing destinations are not overwritten unless `force` is supplied.

### Copy a file from AMIX to the host (`put`)

```sh
ambtool put <amix-source> <host-path-or-directory> [force]
```

Examples:

```sh
ambtool put /mnt/readme.txt /home/user/Documents/readme.txt
ambtool put /mnt/game.adf /home/user/Amiga Disks/
ambtool put /mnt/readme.txt /home/user/Documents/readme.txt force
```

The source path is interpreted inside AMIX. The destination path is interpreted on the **Amiberry host**. An existing destination is protected unless `force` is supplied. Both directions support binary data and paths containing spaces.

The copy implementation uses the HostShell pipe operations and a dedicated 4 KiB UAE Board transfer buffer. File sizes are limited to 2 GiB).

### Delete a host file


```sh
ambtool delete <host-path>
```

Example:

```sh
ambtool delete /tmp/somefile.dat
```

The path is interpreted on the Amiberry host, not on AMIX.  Only regular files can be deleted. Directories and symbolic links, including dangling symbolic links, are refused.

The path must be absolute (`/...`) or start with `~/` (the host user's home directory); a relative path is refused, because it would start in the Amiberry process's working directory. If the path does not exist, the command reports it and exits with status 1. After removing an existing file, `ambtool` verifies that the path no longer exists.

This operation requires a working Amiberry Host Tools interface and `native_code=true`.

### Host clipboard (`clip`)

Copy text supplied as arguments:

```sh
ambtool clip "Text copied to the host clipboard"
ambtool clip copy "Text copied to the host clipboard"
ambtool clip -c "Text copied to the host clipboard"
```

Copy standard input. This is the `wl-copy`-style interface and is designed to work naturally in a shell pipeline:

```sh
cat somefile.txt | ambtool clip
```

Other examples:

```sh
cat somefile.txt | ambtool clip copy
cat somefile.txt | ambtool clip -c
git diff | ambtool clip
echo "Copied from AMIX" | ambtool clip
```

Paste the current host clipboard to standard output:

```sh
ambtool clip paste
ambtool clip -p
ambtool clip paste > clipboard.txt
```

Clipboard input is treated as text. NUL bytes are rejected. The implementation spools standard input to a temporary file so it can send an exact byte count, then transfers the data in 4 KiB chunks. The current clipboard input limit is 2 GiB.

On the Amiberry host, clipboard backends are tried in this order:

1. Wayland: `wl-copy` / `wl-paste`
2. X11: `xclip`, then `xsel`
3. macOS: `pbcopy` / `pbpaste`

The intended AMIX deployment is Linux/Wayland. The selected clipboard utility must be installed and available in the environment used by the Amiberry process. When `iconv` is available, the implementation converts AMIX ISO-8859-1 text to UTF-8 on copy and converts UTF-8 back to ISO-8859-1 on paste, with transliteration for characters that cannot be represented.

### Host floppy drives (`disk`)

List the configured emulated floppy drives and their current image state:

```sh
ambtool disk
ambtool disk list
ambtool host-disk list
```

Insert a floppy image into a drive:

```sh
ambtool disk insert 0 /home/user/Disks/workbench.adf
ambtool disk insert DF0: "/home/user/Amiga Disks/Speedball 2.adf"
ambtool host-disk insert DF1 /home/user/Disks/utility.adf
```

Eject a disk:

```sh
ambtool disk eject 0
ambtool disk eject DF0:
ambtool host-disk eject 1
```

Drive selectors may be `0` through `3`, `DF0` through `DF3`, or `DF0:` through `DF3:`. The image path is a path on the **Amiberry host**, not an AMIX path; it must be accessible to the Amiberry process. The UAE resource interface accepts paths up to 255 bytes.

When inserting a different image, `ambtool` ejects the current image first, waits for the drive state to change, applies a disk-change delay, inserts the requested image, and polls for confirmation. Eject waits for Amiberry to report an empty drive. This is emulator drive control only: it does not provide an AmigaDOS filesystem driver or mount an ADF inside AMIX.

The `disk` command uses UAE resource operations and does **not** require `native_code=true`. The file-copy and clipboard commands use HostShell operations and require `native_code=true`; they check the live preference before invoking gated operations and refuse to proceed if the value is false or cannot be read.

## Runtime requirements

- Amiberry **8.6.0** or later with the UAE Host Tools dispatcher enabled. (Only tested on 8.6.0 on Linux at this point)
- AMIX running under that Amiberry instance.
- For `get`, `put`, `clip` and `delete`: Amiberry's `native_code` preference must be enabled. `ambtool` verifies the live value before using HostShell operations.
- For clipboard operations: the appropriate host clipboard backend (`wl-copy`/`wl-paste`, `xclip`, `xsel`, or `pbcopy`/`pbpaste`) must be available to the Amiberry process.
- For disk operations: the selected floppy drive must exist in the current Amiberry configuration, and image paths must be readable by the Amiberry process.

## Implementation notes

- The UAE Board is found by its AutoConfig identity (manufacturer 6502, product 1) in the Zorro II I/O area 0xE90000-0xEFFFFF. The Host Tools dispatcher entry is the address the board holds at offset 0x48, plus 0xFF60: `0x00F0FF60` with `uaeboard=min`, `0x00EBFF60` with `uaeboard=full_off` when the board is at 0xEA0000.
- The supported dispatcher version is checked before any command-specific operation.
- The file-copy and clipboard implementation uses guest-visible UAE Board RAM for all dispatcher arguments and data buffers; AMIX virtual addresses are not passed directly to the emulator.
- The file-copy implementation uses a dedicated 4 KiB transfer page and preserves the existing guest scratch/stack page contents around each operation.
- HostShell reads and writes are limited to 4,096 bytes per dispatcher call; partial writes are handled.
- Disk control uses UAE resource operations for drive state and image insertion/ejection; it is separate from the HostShell Native Code gate.

## Test status

The development build has been exercised under Amiberry 8.6.0. File transfer boundary checks (including 0, 1, 2,047, 2,048, 2,049, 4,095, 4,096, 4,097, 8,193 and 65,537 bytes) passed in both directions. The 1, 4 and 16 MiB GET/PUT benchmark transfers passed byte-for-byte verification. Clipboard runtime tests passed for argument copy, a 65,537-byte stdin pipe, a 32,771-byte paste, NUL rejection and preserving the clipboard after rejection. Overwrite protection, `force`, paths containing spaces and failed-transfer cleanup were also tested.

Disk drive listing was exercised in Amiberry and DF0 was confirmed to read a complete 901,120-byte ADF image through both block and raw floppy devices. The AMIX S5 floppy-format/write/eject/reinsert/remount round trip is a separate filesystem test and is not a capability provided by `ambtool` itself.

## Acknowledgements

ambtool is a port of Host-Tools, <https://github.com/BlitterStudio/host-tools>, Copyright (C) 2020-2026 Dimitris Panokostas. It was ported to Amiga UNIX in 2026 by SonnyJim, with the help of an LLM. It is licensed under the GNU General Public License version 3 or (at your option) any later version (`GPL-3.0-or-later`); the full licence is installed as `/opt/amix/doc/ambtool/LICENSE`.


