// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// On openharmony, Go code is loaded as a shared library with dlopen.
// The dynamic linker may place the library's TLS block anywhere for
// threads that already exist, so the g slot has no fixed offset from
// the thread pointer and must be found through a TLS descriptor.
// Only the C toolchain emits TLS descriptor sequences, so the lookup
// lives here; runtime·load_g and runtime·save_g branch to these
// functions when cgo is in use.
//
// Both functions are called with LR holding the return address of
// load_g or save_g's caller and must preserve every register except
// R0, R27 and the flags, which load_g and save_g may clobber.

.section .tbss,"awT",@nobits
.balign 8
.type x_cgo_tls_g, %object
.hidden x_cgo_tls_g
x_cgo_tls_g:
	.zero 8
.size x_cgo_tls_g, 8

.text

// x_cgo_tls_g_offset leaves the offset of x_cgo_tls_g from the thread
// pointer in x0. Clobbers x27 and x30.
.macro TLS_G_OFFSET
	adrp	x0, :tlsdesc:x_cgo_tls_g
	ldr	x27, [x0, #:tlsdesc_lo12:x_cgo_tls_g]
	add	x0, x0, #:tlsdesc_lo12:x_cgo_tls_g
	.tlsdesccall x_cgo_tls_g
	blr	x27
.endm

.p2align 2
.globl x_cgo_load_g
.hidden x_cgo_load_g
.type x_cgo_load_g, %function
x_cgo_load_g:
	str	x30, [sp, #-16]!
	TLS_G_OFFSET
	mrs	x27, tpidr_el0
	ldr	x28, [x27, x0]
	ldr	x30, [sp], #16
	ret
.size x_cgo_load_g, .-x_cgo_load_g

.p2align 2
.globl x_cgo_save_g
.hidden x_cgo_save_g
.type x_cgo_save_g, %function
x_cgo_save_g:
	str	x30, [sp, #-16]!
	TLS_G_OFFSET
	mrs	x27, tpidr_el0
	str	x28, [x27, x0]
	ldr	x30, [sp], #16
	ret
.size x_cgo_save_g, .-x_cgo_save_g

.section .note.GNU-stack,"",%progbits
