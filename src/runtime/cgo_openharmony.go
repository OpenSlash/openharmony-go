// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

package runtime

import "unsafe"

// Filled in by runtime/cgo. load_g and save_g branch to them,
// see tls_arm64.s.

//go:linkname _cgo_load_g _cgo_load_g
//go:linkname _cgo_save_g _cgo_save_g

var (
	_cgo_load_g unsafe.Pointer
	_cgo_save_g unsafe.Pointer
)
