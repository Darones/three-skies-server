//go:build !windows

package main

import "runtime"

// The load test is normally run on the Windows dev box; other platforms report
// zero RSS/CPU instead of pulling a dependency into a server that has none.

func loadProcessRSS() (uint64, bool) { return 0, false }

func loadHeapAlloc() (uint64, bool) {
	var stats runtime.MemStats
	runtime.ReadMemStats(&stats)
	return stats.HeapAlloc, true
}
