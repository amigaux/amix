# package.sh -- compat-test: every COMPAT call's test, to run on Amix; assignments only.
NAME=compat-test
PKG=cpttest
VERSION=1
PKGREV=1
SUMMARY="the tests of COMPAT, build/pkg/common/compat"
DESC="Not for users and not in the package catalog: each test of build/pkg/common/compat/tests as a program, linked with the call it tests, and compat-test, which runs them all."
CATEGORY=utility
SET=extra
LICENSE=MIT
LICENSE_TEXT=spdx
# the repository's own code: the holder line of its LICENSE
COPYRIGHT="Copyright (c) 2026 Jussi Alanärä"
STYLE=hooks
TOOLCHAIN=gcc14
SOURCE_EPOCH=1796947200
# every call there is; tests/test-compat compares
COMPAT="asprintf atoll bzero clock_gettime fnmatch ftruncate getaddrinfo getopt_long getpagesize gmtime_r inet_aton inet_ntop inet_pton isblank localtime_r mkstemp nanosleep printf pwgr round setenv strndup strnlen strtof strtoimax strtok_r strtoll strtoull strtoumax vasprintf"
