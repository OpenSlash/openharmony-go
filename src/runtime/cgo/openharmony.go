// Copyright 2026 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

package cgo

import _ "unsafe" // for go:linkname

// x_cgo_load_g and x_cgo_save_g read and write g through a TLS
// descriptor. See gcc_openharmony_arm64.S.

//go:cgo_import_static x_cgo_load_g
//go:linkname x_cgo_load_g x_cgo_load_g
//go:linkname _cgo_load_g _cgo_load_g
var x_cgo_load_g byte
var _cgo_load_g = &x_cgo_load_g

//go:cgo_import_static x_cgo_save_g
//go:linkname x_cgo_save_g x_cgo_save_g
//go:linkname _cgo_save_g _cgo_save_g
var x_cgo_save_g byte
var _cgo_save_g = &x_cgo_save_g
