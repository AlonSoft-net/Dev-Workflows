//go:build windows

package supervision

import (
	"errors"
	"fmt"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

// PROC_THREAD_ATTRIBUTE_JOB_LIST, which x/sys doesn't declare: the process is created in the job, so every process it
// starts is in the job from its first instruction. os/exec can't pass it, so the probe calls CreateProcess itself.
const procThreadAttributeJobList = 0x0002000D

// JOBOBJECT_BASIC_ACCOUNTING_INFORMATION, which x/sys doesn't declare.
type basicAccounting struct {
	TotalUserTime             int64
	TotalKernelTime           int64
	ThisPeriodTotalUserTime   int64
	ThisPeriodTotalKernelTime int64
	TotalPageFaultCount       uint32
	TotalProcesses            uint32
	ActiveProcesses           uint32
	TotalTerminatedProcesses  uint32
}

type job struct {
	handle  windows.Handle
	process windows.Handle
}

func start(self string) (tree, error) {
	handle, err := windows.CreateJobObject(nil, nil)
	if err != nil {
		return nil, fmt.Errorf("CreateJobObject: %w", err)
	}
	var limits windows.JOBOBJECT_EXTENDED_LIMIT_INFORMATION
	limits.BasicLimitInformation.LimitFlags = windows.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
	if _, err := windows.SetInformationJobObject(handle, windows.JobObjectExtendedLimitInformation,
		uintptr(unsafe.Pointer(&limits)), uint32(unsafe.Sizeof(limits))); err != nil {
		return nil, fmt.Errorf("SetInformationJobObject: %w", err)
	}
	attributes, err := windows.NewProcThreadAttributeList(1)
	if err != nil {
		return nil, fmt.Errorf("NewProcThreadAttributeList: %w", err)
	}
	defer attributes.Delete()
	if err := attributes.Update(procThreadAttributeJobList, unsafe.Pointer(&handle), unsafe.Sizeof(handle)); err != nil {
		return nil, fmt.Errorf("UpdateProcThreadAttribute: %w", err)
	}
	startup := windows.StartupInfoEx{ProcThreadAttributeList: attributes.List()}
	startup.Cb = uint32(unsafe.Sizeof(startup))
	application, err := windows.UTF16PtrFromString(self)
	if err != nil {
		return nil, err
	}
	commandLine, err := windows.UTF16PtrFromString(windows.ComposeCommandLine([]string{self, "tree"}))
	if err != nil {
		return nil, err
	}
	var information windows.ProcessInformation
	if err := windows.CreateProcess(application, commandLine, nil, nil, false, windows.EXTENDED_STARTUPINFO_PRESENT,
		nil, nil, &startup.StartupInfo, &information); err != nil {
		return nil, fmt.Errorf("CreateProcess: %w", err)
	}
	_ = windows.CloseHandle(information.Thread)
	return &job{handle: handle, process: information.Process}, nil
}

func (run *job) accounting() string { return "job object" }

func (run *job) read() (basicAccounting, windows.JOBOBJECT_EXTENDED_LIMIT_INFORMATION, error) {
	var accounting basicAccounting
	var extended windows.JOBOBJECT_EXTENDED_LIMIT_INFORMATION
	if err := windows.QueryInformationJobObject(run.handle, windows.JobObjectBasicAccountingInformation,
		uintptr(unsafe.Pointer(&accounting)), uint32(unsafe.Sizeof(accounting)), nil); err != nil {
		return accounting, extended, fmt.Errorf("the job's accounting: %w", err)
	}
	if err := windows.QueryInformationJobObject(run.handle, windows.JobObjectExtendedLimitInformation,
		uintptr(unsafe.Pointer(&extended)), uint32(unsafe.Sizeof(extended)), nil); err != nil {
		return accounting, extended, fmt.Errorf("the job's limits: %w", err)
	}
	return accounting, extended, nil
}

// usage gives the job's processor time and its peak committed memory, as the engine's C# runner reads them.
func (run *job) usage() (time.Duration, int64, error) {
	accounting, extended, err := run.read()
	if err != nil {
		return 0, 0, err
	}
	return time.Duration((accounting.TotalUserTime + accounting.TotalKernelTime) * 100), int64(extended.PeakJobMemoryUsed), nil
}

func (run *job) stop() (bool, error) { return false, nil }

func (run *job) end() (result, error) {
	if err := windows.TerminateJobObject(run.handle, 1); err != nil {
		return result{}, fmt.Errorf("TerminateJobObject: %w", err)
	}
	event, err := windows.WaitForSingleObject(run.process, 5000)
	if err != nil || event != windows.WAIT_OBJECT_0 {
		return result{}, fmt.Errorf("waiting for the tree's root: %d, %v", event, err)
	}
	var code uint32
	if err := windows.GetExitCodeProcess(run.process, &code); err != nil {
		return result{}, err
	}
	accounting, extended, err := run.read()
	if err != nil {
		return result{}, err
	}
	return result{ExitCode: int(code),
		ProcessorS:    time.Duration((accounting.TotalUserTime + accounting.TotalKernelTime) * 100).Seconds(),
		PeakMemoryMiB: float64(extended.PeakJobMemoryUsed) / (1 << 20)}, nil
}

func (run *job) remaining() (int, error) {
	accounting, _, err := run.read()
	if err != nil {
		return 0, err
	}
	return int(accounting.ActiveProcesses), nil
}

func ignoreStopSignal() {}

func ownProcessorTime() time.Duration {
	var creation, exit, kernel, user windows.Filetime
	_ = windows.GetProcessTimes(windows.CurrentProcess(), &creation, &exit, &kernel, &user)
	return time.Duration((int64(kernel.HighDateTime)<<32 + int64(kernel.LowDateTime) +
		int64(user.HighDateTime)<<32 + int64(user.LowDateTime)) * 100)
}

// Windows has no group to forward a stop to: the job is ended, as the engine's C# runner ends it.
func stopByOwnSignal(run tree) (bool, bool, error) {
	if run == nil {
		return false, false, errors.New("no tree")
	}
	return false, false, nil
}
