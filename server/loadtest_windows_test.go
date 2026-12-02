//go:build windows

package main

import (
	"runtime"
	"syscall"
	"unsafe"
)

// Process-level counters for the load test. Go exposes goroutines and heap,
// but not RSS; it comes from psapi so the report shows what the operating
// system sees, not only what the Go runtime reports. CPU time comes from
// runtime/metrics (see loadtest_test.go).

var (
	loadPsapi                = syscall.NewLazyDLL("psapi.dll")
	loadGetProcessMemoryInfo = loadPsapi.NewProc("GetProcessMemoryInfo")
)

type loadProcessMemoryCounters struct {
	cb                      uint32
	pageFaultCount          uint32
	peakWorkingSetSize      uintptr
	workingSetSize          uintptr
	quotaPeakPagedPoolUsage uintptr
	quotaPagedPoolUsage     uintptr
	quotaPeakNonPagedUsage  uintptr
	quotaNonPagedUsage      uintptr
	pagefileUsage           uintptr
	peakPagefileUsage       uintptr
}

func loadProcessRSS() (uint64, bool) {
	var counters loadProcessMemoryCounters
	counters.cb = uint32(unsafe.Sizeof(counters))
	handle, err := syscall.GetCurrentProcess()
	if err != nil {
		return 0, false
	}
	result, _, _ := loadGetProcessMemoryInfo.Call(
		uintptr(handle),
		uintptr(unsafe.Pointer(&counters)),
		uintptr(counters.cb),
	)
	if result == 0 {
		return 0, false
	}
	return uint64(counters.workingSetSize), true
}

func loadHeapAlloc() (uint64, bool) {
	var stats runtime.MemStats
	runtime.ReadMemStats(&stats)
	return stats.HeapAlloc, true
}
