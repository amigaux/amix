# The distributions' image signing keys

`tools/vm-test` checks the signature of a distribution's checksum file with
these keys before it trusts the checksum of the cloud image it boots. Each key
here was taken from the vendor's own page, and its fingerprint was compared
with that page.

| File | Key | Fingerprint | From |
|---|---|---|---|
| `fedora.asc` | Fedora 43 | `C6E7 F081 CF80 E131 4667 6E88 829B 6066 3164 5531` | https://fedoraproject.org/fedora.gpg |
| | Fedora 44 | `36F6 12DC F27F 7D1A 48A8 35E4 DBFC F71C 6D9F 90A6` | |
| | Fedora 45 | `4F50 A611 4CD5 C697 6A7F 1179 655A 4B02 F577 861E` | |
| | Fedora 46 | `D924 B10D 3E81 0DAB DD8B 56B5 96E7 E914 9121 1FCE` | |
| `ubuntu.asc` | UEC Image Automatic Signing Key | `D2EB 4462 6FDD C30B 513D 5BB7 1A5D 6C4C 7DB8 7C81` | https://keyserver.ubuntu.com, the key https://cloud-images.ubuntu.com signs with |

Debian publishes no signature for its cloud images (`SHA512SUMS` only), so
for Debian the checksum file is trusted for having come over https from
cloud.debian.org, and the result says so.

**A new key.** Fedora has a new key for each release, and a vendor may
replace a key. A checksum file signed by a key that is not here stops the run
with `[FAIL] vm-test: ... signed by a key not in tools/vm-test.keys (key
<id>)`. Take the new key from the vendor's page above, compare its fingerprint
with the one on https://fedoraproject.org/security/ (Fedora) or with the
signature's key id (Ubuntu), add it to the file and to this table, and commit
the two together. Never take a key from the signature's own download.
