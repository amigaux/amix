/*
 * inttypes.h -- C99's, which Amix lacks: the toolchain's <stdint.h> and the
 * printf and scanf letters of its types.
 *
 * Amix's printf family prints no 64-bit value: use the PRI*64 and PRI*MAX
 * letters with snprintf, or list printf in COMPAT. There are no SCN letters for
 * 8-bit and 64-bit types, as Amix's scanf reads neither; strtoimax and
 * strtoumax are COMPAT calls.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_INTTYPES_H
#define AMIX_COMPAT_INTTYPES_H
#include <stdint.h>

#define PRId8		"d"
#define PRIdLEAST8	"d"
#define PRId16		"d"
#define PRIdLEAST16	"d"
#define PRId32		"ld"
#define PRIdLEAST32	"ld"
#define PRId64		"lld"
#define PRIdLEAST64	"lld"
#define PRIdFAST8	"d"
#define PRIdFAST16	"d"
#define PRIdFAST32	"d"
#define PRIdFAST64	"lld"
#define PRIdMAX		"lld"
#define PRIdPTR		"ld"

#define PRIi8		"i"
#define PRIiLEAST8	"i"
#define PRIi16		"i"
#define PRIiLEAST16	"i"
#define PRIi32		"li"
#define PRIiLEAST32	"li"
#define PRIi64		"lli"
#define PRIiLEAST64	"lli"
#define PRIiFAST8	"i"
#define PRIiFAST16	"i"
#define PRIiFAST32	"i"
#define PRIiFAST64	"lli"
#define PRIiMAX		"lli"
#define PRIiPTR		"li"

#define PRIo8		"o"
#define PRIoLEAST8	"o"
#define PRIo16		"o"
#define PRIoLEAST16	"o"
#define PRIo32		"lo"
#define PRIoLEAST32	"lo"
#define PRIo64		"llo"
#define PRIoLEAST64	"llo"
#define PRIoFAST8	"o"
#define PRIoFAST16	"o"
#define PRIoFAST32	"o"
#define PRIoFAST64	"llo"
#define PRIoMAX		"llo"
#define PRIoPTR		"lo"

#define PRIu8		"u"
#define PRIuLEAST8	"u"
#define PRIu16		"u"
#define PRIuLEAST16	"u"
#define PRIu32		"lu"
#define PRIuLEAST32	"lu"
#define PRIu64		"llu"
#define PRIuLEAST64	"llu"
#define PRIuFAST8	"u"
#define PRIuFAST16	"u"
#define PRIuFAST32	"u"
#define PRIuFAST64	"llu"
#define PRIuMAX		"llu"
#define PRIuPTR		"lu"

#define PRIx8		"x"
#define PRIxLEAST8	"x"
#define PRIx16		"x"
#define PRIxLEAST16	"x"
#define PRIx32		"lx"
#define PRIxLEAST32	"lx"
#define PRIx64		"llx"
#define PRIxLEAST64	"llx"
#define PRIxFAST8	"x"
#define PRIxFAST16	"x"
#define PRIxFAST32	"x"
#define PRIxFAST64	"llx"
#define PRIxMAX		"llx"
#define PRIxPTR		"lx"

#define PRIX8		"X"
#define PRIXLEAST8	"X"
#define PRIX16		"X"
#define PRIXLEAST16	"X"
#define PRIX32		"lX"
#define PRIXLEAST32	"lX"
#define PRIX64		"llX"
#define PRIXLEAST64	"llX"
#define PRIXFAST8	"X"
#define PRIXFAST16	"X"
#define PRIXFAST32	"X"
#define PRIXFAST64	"llX"
#define PRIXMAX		"llX"
#define PRIXPTR		"lX"

#define SCNd16		"hd"
#define SCNdLEAST16	"hd"
#define SCNd32		"ld"
#define SCNdLEAST32	"ld"
#define SCNdFAST8	"d"
#define SCNdFAST16	"d"
#define SCNdFAST32	"d"
#define SCNdPTR		"ld"

#define SCNi16		"hi"
#define SCNiLEAST16	"hi"
#define SCNi32		"li"
#define SCNiLEAST32	"li"
#define SCNiFAST8	"i"
#define SCNiFAST16	"i"
#define SCNiFAST32	"i"
#define SCNiPTR		"li"

#define SCNo16		"ho"
#define SCNoLEAST16	"ho"
#define SCNo32		"lo"
#define SCNoLEAST32	"lo"
#define SCNoFAST8	"o"
#define SCNoFAST16	"o"
#define SCNoFAST32	"o"
#define SCNoPTR		"lo"

#define SCNu16		"hu"
#define SCNuLEAST16	"hu"
#define SCNu32		"lu"
#define SCNuLEAST32	"lu"
#define SCNuFAST8	"u"
#define SCNuFAST16	"u"
#define SCNuFAST32	"u"
#define SCNuPTR		"lu"

#define SCNx16		"hx"
#define SCNxLEAST16	"hx"
#define SCNx32		"lx"
#define SCNxLEAST32	"lx"
#define SCNxFAST8	"x"
#define SCNxFAST16	"x"
#define SCNxFAST32	"x"
#define SCNxPTR		"lx"

#ifdef __cplusplus
extern "C" {
#endif
#ifdef COMPAT_strtoimax
extern intmax_t strtoimax(const char *, char **, int);
#endif /* COMPAT_strtoimax */
#ifdef COMPAT_strtoumax
extern uintmax_t strtoumax(const char *, char **, int);
#endif /* COMPAT_strtoumax */
#ifdef __cplusplus
}
#endif
#endif
