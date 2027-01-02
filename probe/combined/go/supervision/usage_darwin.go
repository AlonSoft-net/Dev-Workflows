//go:build darwin

package supervision

import (
	"errors"
	"fmt"
	"runtime"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

// libproc's and Mach's calls, through the runtime's libSystem call path and trampolines of the probe's own, as
// golang.org/x/sys binds its darwin calls, with no CGo and no dependency. x/sys binds none of these three.

//go:cgo_import_dynamic libc_proc_listpgrppids proc_listpgrppids "/usr/lib/libSystem.B.dylib"
//go:cgo_import_dynamic libc_proc_pid_rusage proc_pid_rusage "/usr/lib/libSystem.B.dylib"
//go:cgo_import_dynamic libc_mach_timebase_info mach_timebase_info "/usr/lib/libSystem.B.dylib"

var libc_proc_listpgrppids_trampoline_addr uintptr
var libc_proc_pid_rusage_trampoline_addr uintptr
var libc_mach_timebase_info_trampoline_addr uintptr

//go:linkname syscall_syscall syscall.syscall
func syscall_syscall(fn, a1, a2, a3 uintptr) (r1, r2 uintptr, err syscall.Errno)

// rusage_info_v1, from <sys/resource.h>.
type rusageInfoV1 struct {
	UUID                  [16]byte
	UserTime              uint64
	SystemTime            uint64
	PkgIdleWakeups        uint64
	InterruptWakeups      uint64
	Pageins               uint64
	WiredSize             uint64
	ResidentSize          uint64
	PhysFootprint         uint64
	ProcStartAbstime      uint64
	ProcExitAbstime       uint64
	ChildUserTime         uint64
	ChildSystemTime       uint64
	ChildPkgIdleWakeups   uint64
	ChildInterruptWakeups uint64
	ChildPageins          uint64
	ChildElapsedAbstime   uint64
}

var timebase = sync.OnceValues(func() ([2]uint32, error) {
	var info [2]uint32 // numer, denom
	result, _, _ := syscall_syscall(libc_mach_timebase_info_trampoline_addr, uintptr(unsafe.Pointer(&info)), 0, 0)
	if result != 0 || info[1] == 0 {
		return info, fmt.Errorf("mach_timebase_info returned %d", result)
	}
	return info, nil
})

func listGroup(processGroup int) ([]int32, error) {
	for capacity := 256; ; capacity *= 2 {
		buffer := make([]int32, capacity)
		result, _, errno := syscall_syscall(libc_proc_listpgrppids_trampoline_addr, uintptr(processGroup),
			uintptr(unsafe.Pointer(&buffer[0])), uintptr(capacity*4))
		runtime.KeepAlive(buffer)
		listed := int(int32(result))
		if listed < 0 {
			return nil, fmt.Errorf("proc_listpgrppids(%d): %w", processGroup, errno)
		}
		if listed >= capacity {
			continue
		}
		// The count may be of IDs or of their bytes, so the IDs are those the zeroed buffer holds as far as it reaches.
		var ids []int32
		for _, id := range buffer[:listed] {
			if id != 0 {
				ids = append(ids, id)
			}
		}
		return ids, nil
	}
}

func readGroup(processGroup int) (time.Duration, int64, int, error) {
	ids, err := listGroup(processGroup)
	if err != nil {
		return 0, 0, 0, err
	}
	scale, err := timebase()
	if err != nil {
		return 0, 0, 0, err
	}
	var ticks uint64
	var memory int64
	members := 0
	for _, id := range ids {
		var usage rusageInfoV1
		result, _, errno := syscall_syscall(libc_proc_pid_rusage_trampoline_addr, uintptr(id), 1, uintptr(unsafe.Pointer(&usage)))
		runtime.KeepAlive(&usage)
		if int32(result) != 0 {
			if errors.Is(errno, syscall.ESRCH) {
				continue
			}
			return 0, 0, 0, fmt.Errorf("proc_pid_rusage(%d): %w", id, errno)
		}
		members++
		ticks += usage.UserTime + usage.SystemTime + usage.ChildUserTime + usage.ChildSystemTime
		memory += int64(usage.PhysFootprint)
	}
	return time.Duration(float64(ticks) * float64(scale[0]) / float64(scale[1])), memory, members, nil
}
