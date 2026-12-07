// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

#include "textflag.h"

TEXT _rt0_arm64_openharmony(SB),NOSPLIT,$0
	JMP	_rt0_arm64(SB)

// The musl-derived C library does not pass argc and argv to library
// initializers, so R0 and R1 hold no arguments. Like android, start
// with an empty argument and environment list.
TEXT _rt0_arm64_openharmony_lib(SB),NOSPLIT,$0
	MOVW	$1, R0                                // argc
	MOVD	$_rt0_arm64_openharmony_argv(SB), R1  // **argv
	JMP	_rt0_arm64_lib(SB)

DATA _rt0_arm64_openharmony_argv+0x00(SB)/8,$_rt0_arm64_openharmony_argv0(SB)
DATA _rt0_arm64_openharmony_argv+0x08(SB)/8,$0 // end argv
DATA _rt0_arm64_openharmony_argv+0x10(SB)/8,$0 // end envv
DATA _rt0_arm64_openharmony_argv+0x18(SB)/8,$0 // end auxv
GLOBL _rt0_arm64_openharmony_argv(SB),NOPTR,$0x20

DATA _rt0_arm64_openharmony_argv0(SB)/8, $"golib"
GLOBL _rt0_arm64_openharmony_argv0(SB),RODATA,$8
