// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

#include "go_asm.h"
#include "go_tls.h"
#include "funcdata.h"
#include "textflag.h"
#include "tls_arm64.h"

TEXT runtime·load_g(SB),NOSPLIT,$0
#ifdef TLSG_IS_DESCRIPTOR
	MOVB	runtime·iscgo(SB), R0
	CBZ	R0, nocgo
	// Tail call, so x_cgo_load_g returns straight to our caller.
	MOVD	_cgo_load_g(SB), R27
	B	(R27)
#else
#ifndef GOOS_darwin
#ifndef GOOS_openbsd
#ifndef GOOS_windows
	MOVB	runtime·iscgo(SB), R0
	CBZ	R0, nocgo
#endif
#endif
#endif

	MRS_TPIDR_R0
#ifdef TLS_darwin
	// Darwin sometimes returns unaligned pointers
	AND	$0xfffffffffffffff8, R0
#endif
#ifdef GOOS_windows
	MOVD	TEB_ThreadLocalStoragePointer(R0), R0
	MOVWU	_tls_index(SB), R27
	MOVD	(R0)(R27<<3), R0
	MOVWU	runtime·tls_g(SB), R27
#else
	MOVD	runtime·tls_g(SB), R27
#endif
	MOVD	(R0)(R27), g
#endif

nocgo:
	RET

TEXT runtime·save_g(SB),NOSPLIT,$0
#ifdef TLSG_IS_DESCRIPTOR
	MOVB	runtime·iscgo(SB), R0
	CBZ	R0, nocgo
	MOVD	_cgo_save_g(SB), R27
	B	(R27)
#else
#ifndef GOOS_darwin
#ifndef GOOS_openbsd
#ifndef GOOS_windows
	MOVB	runtime·iscgo(SB), R0
	CBZ	R0, nocgo
#endif
#endif
#endif

	MRS_TPIDR_R0
#ifdef TLS_darwin
	// Darwin sometimes returns unaligned pointers
	AND	$0xfffffffffffffff8, R0
#endif
#ifdef GOOS_windows
	MOVD	TEB_ThreadLocalStoragePointer(R0), R0
	MOVWU	_tls_index(SB), R27
	MOVD	(R0)(R27<<3), R0
	MOVWU	runtime·tls_g(SB), R27
#else
	MOVD	runtime·tls_g(SB), R27
#endif
	MOVD	g, (R0)(R27)
#endif

nocgo:
	RET

#ifdef TLSG_IS_DESCRIPTOR
// Unused: g lives in a C thread-local variable. Declared so code that
// names tls_g still assembles, without emitting a static TLS block.
GLOBL runtime·tls_g+0(SB), NOPTR, $8
#else
#ifdef TLSG_IS_VARIABLE
#ifdef GOOS_android
// Use the free TLS_SLOT_APP slot #2 on Android Q.
// Earlier androids are set up in gcc_android.c.
DATA runtime·tls_g+0(SB)/8, $16
#endif
#ifdef GOOS_windows
DATA runtime·tls_g+0(SB)/8, $0
#endif
GLOBL runtime·tls_g+0(SB), NOPTR, $8
#else
GLOBL runtime·tls_g+0(SB), TLSBSS, $8
#endif
#endif
