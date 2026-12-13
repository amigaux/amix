# Licence texts

The texts `LICENSE_TEXT=spdx` (`package.sh`) puts in a package's
`<PREFIX>/doc/<NAME>/LICENSE` when upstream ships none: the plain-text form of the
SPDX License List 3.29 (`text/<id>.txt` of its license-list-data), one file per
text. The `-only` and `-or-later` identifiers of a licence share one text
(`GPL-2.0.txt` for `GPL-2.0-only` and `GPL-2.0-or-later`).

A text whose template has a line for the copyright holders has the line
`<copyright holders>` in its place; the framework puts the package's `COPYRIGHT`
lines there, and a recipe that names such a licence must set `COPYRIGHT`. A text
without one (the GNU licences, Zlib) gets the `COPYRIGHT` lines, when set, above
it. Edits to the SPDX texts: trailing blanks removed, the holder line marked, and
GPL-3.0's copyright sign and quotation marks in ASCII, as in the GNU project's own plain text.

A licence is added here when a recipe needs it. `X11` and `BSD-4-Clause` are not:
their texts name the holder inside the terms (the X Consortium, the organization of
the advertising clause), so upstream's own text is shipped instead.
