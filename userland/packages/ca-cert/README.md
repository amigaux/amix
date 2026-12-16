# ca-cert

Installs Certifi's Mozilla CA certificate bundle for applications using OpenSSL
on Amiga UNIX (AMIX). This is a data-only package: it installs no executables
or libraries and requires no Python runtime on the target system.

## Version

Certifi 2026.11.20. The source is the upstream Certifi release archive from
PyPI, pinned by URL and SHA-256 in `package.sh`. Certifi maintains a curated
Mozilla CA certificate bundle; using its release archive lets this package
ship that bundle without depending on Python at runtime.

Maintainer: AMIX package maintainers.

## Patches

None. The upstream certificate bundle and licence are used unchanged.

## Build notes

This package has `TOOLCHAIN=none` because it contains data, not compiled code.

The build checks that `certifi/cacert.pem` and the upstream `LICENSE` are
present and non-empty, and counts the PEM certificate entries; the count must
equal `WANT` in `tests/smoke.sh`, which checks the installed bundle against it.
A new Certifi release therefore also sets `WANT`.

Staging installs:

- `certifi/cacert.pem` as `/opt/amix/ssl/cert.pem`;
- the upstream licence notice as `/opt/amix/doc/ca-cert/LICENSE`;
- the MPL-2.0 text as `/opt/amix/doc/ca-cert/MPL-2.0` (from `files/`).

The certificate path is the `openssl` package's `OPENSSLDIR` (`/opt/amix/ssl`)
default CA file, which `openssl` and the programs built against its libraries
read without being told.

## Linkage

There are no executables, shared libraries or runtime dependencies. Applications
must use OpenSSL's default verification paths, or explicitly load
`/opt/amix/ssl/cert.pem`, to use this bundle.

Installing this package does not automatically change the CA configuration
of applications that use a different TLS implementation or a separately
configured CA file.

## Limits

The bundle is an upstream snapshot. It is not updated automatically: updates
come as new versions of this package, each a newer Certifi release, through the
usual `apkg upgrade`. `cert.pem` is not a configuration file, so an upgrade
replaces it, removed roots included; do not edit it.

Locally trusted or private certificate authorities are not added to this
upstream bundle. With the `openssl` package, put each local CA certificate in
`/opt/amix/ssl/certs/` as a PEM file and run `openssl rehash /opt/amix/ssl/certs`:
OpenSSL also searches that directory, and the package leaves it to
the administrator.

## Licence

Certifi is distributed under the Mozilla Public License 2.0 (MPL-2.0).
Upstream's `LICENSE` is Certifi's notice, which names the licence and where to
get it; it is installed at `/opt/amix/doc/ca-cert/LICENSE`, and the full
MPL-2.0 text (Mozilla's, https://www.mozilla.org/media/MPL/2.0/index.txt) at
`/opt/amix/doc/ca-cert/MPL-2.0`.

## Test result

Built with `make recipes/ca-cert SYSTEM=../amix-system/`; package staging
and prototype checks passed. On AMIX, `pkgadd`, `pkgchk ca-cert` and the
on-box smoke test passed (113 PEM certificate entries). OpenSSL-backed Wget
successfully retrieved `https://example.com/` and correctly rejected the
self-signed certificate at `https://self-signed.badssl.com/` (exit status 5).
`pkgrm ca-cert` succeeded and removed both installed files and the package
registration.

With OpenSSL 3.5.10, on the 68030 and 68060 images in Amiberry and on an A4000T with a 68060:
the smoke test found the packaged 113 certificates and OpenSSL parsed all of them, and `apkg
remove ca-cert` left nothing behind. On the A4000T, `openssl s_client` verified `example.com` and
`github.com` with the bundle and refused the expired, self-signed, untrusted-root and wrong-host
certificates of `badssl.com`.
