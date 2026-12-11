/*
 * math.h -- Amix's, with the calls of COMPAT and C99's classifying macros,
 * which are the compiler's own and take a float, double or long double.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_MATH_H
#define AMIX_COMPAT_MATH_H
#include_next <math.h>
#ifndef isinf
#define isinf(x)	__builtin_isinf(x)
#endif
#ifndef isfinite
#define isfinite(x)	__builtin_isfinite(x)
#endif
#ifndef signbit
#define signbit(x)	__builtin_signbit(x)
#endif
#ifndef fpclassify
#define fpclassify(x)	__builtin_fpclassify(FP_NAN, FP_INFINITE, FP_NORMAL, \
			    FP_SUBNORMAL, FP_ZERO, (x))
#endif
#ifdef __cplusplus
extern "C" {
#endif
#ifdef COMPAT_round
extern double round(double);
#endif /* COMPAT_round */
#ifdef __cplusplus
}
#endif
#endif
