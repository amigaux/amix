/*
 * localtime_r.c -- local time into the caller's struct tm.
 *
 * Defines: localtime_r
 * Origin: isoriano1968, the amix python3 package, port/amix-time.c
 * License: MIT
 *
 * It copies localtime's static result, so it is safe between calls and under GNU
 * Pth, which switches threads only inside its own calls; a signal handler that
 * calls localtime can still change the result.
 */

/*
 * Copyright (c) 2026 isoriano1968 (Ignacio Soriano)
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 */

#include <time.h>

struct tm *
localtime_r(const time_t *t, struct tm *out)
{
	struct tm *tm = localtime(t);

	if (tm == NULL)
		return NULL;
	*out = *tm;
	return out;
}
