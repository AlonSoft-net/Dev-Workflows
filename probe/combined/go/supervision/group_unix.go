//go:build linux || darwin

package supervision

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"runtime"
	"syscall"
	"time"
)

// A tree in a process group of its own, whose root is waited for through wait4 with WUNTRACED, as the engine waits.
type group struct {
	processGroup int
	reaped       chan waited
}

type waited struct {
	status syscall.WaitStatus
	usage  syscall.Rusage
	err    error
}

func start(self string) (tree, error) {
	root := exec.Command(self, "tree")
	root.Stdout, root.Stderr = os.Stderr, os.Stderr
	root.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	if err := root.Start(); err != nil {
		return nil, fmt.Errorf("starting the tree: %w", err)
	}
	run := &group{processGroup: root.Process.Pid, reaped: make(chan waited, 1)}
	go func() {
		for {
			var ending waited
			_, ending.err = syscall.Wait4(run.processGroup, &ending.status, syscall.WUNTRACED, &ending.usage)
			if errors.Is(ending.err, syscall.EINTR) {
				continue
			}
			if ending.err == nil && ending.status.Stopped() {
				_ = syscall.Kill(-run.processGroup, syscall.SIGKILL)
				continue
			}
			run.reaped <- ending
			return
		}
	}()
	return run, nil
}

func (run *group) accounting() string { return "process group, wait4" }

func (run *group) usage() (time.Duration, int64, error) {
	processor, memory, _, err := readGroup(run.processGroup)
	return processor, memory, err
}

func (run *group) stop() (bool, error) {
	if err := syscall.Kill(-run.processGroup, syscall.SIGTERM); err != nil {
		return false, fmt.Errorf("signalling group %d: %w", run.processGroup, err)
	}
	return true, nil
}

func (run *group) end() (result, error) {
	if err := syscall.Kill(-run.processGroup, syscall.SIGKILL); err != nil && !errors.Is(err, syscall.ESRCH) {
		return result{}, fmt.Errorf("killing group %d: %w", run.processGroup, err)
	}
	select {
	case ending := <-run.reaped:
		if ending.err != nil {
			return result{}, fmt.Errorf("waiting for the tree's root: %w", ending.err)
		}
		code := ending.status.ExitStatus()
		if ending.status.Signaled() {
			code = 128 + int(ending.status.Signal())
		}
		maxRSS := float64(ending.usage.Maxrss) / 1024 // KiB on Linux
		if runtime.GOOS == "darwin" {
			maxRSS = float64(ending.usage.Maxrss) / (1 << 20) // bytes on macOS
		}
		processor := time.Duration(ending.usage.Utime.Nano() + ending.usage.Stime.Nano())
		return result{ExitCode: code, ProcessorS: processor.Seconds(), ReapedMaxRSSMi: maxRSS}, nil
	case <-time.After(5 * time.Second):
		return result{}, errors.New("the tree's root wasn't reaped within 5 s of its group's kill")
	}
}

func (run *group) remaining() (int, error) {
	_, _, members, err := readGroup(run.processGroup)
	return members, err
}

func ignoreStopSignal() { signal.Ignore(syscall.SIGTERM) }

func ownProcessorTime() time.Duration {
	var usage syscall.Rusage
	_ = syscall.Getrusage(syscall.RUSAGE_SELF, &usage)
	return time.Duration(usage.Utime.Nano() + usage.Stime.Nano())
}

// The engine's own interrupt: the probe sends itself SIGINT, and the handler forwards a stop to the tree's group.
func stopByOwnSignal(run tree) (bySignal bool, asked bool, err error) {
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, syscall.SIGINT, syscall.SIGTERM)
	defer signal.Stop(signals)
	if err := syscall.Kill(os.Getpid(), syscall.SIGINT); err != nil {
		return false, false, fmt.Errorf("interrupting the probe: %w", err)
	}
	select {
	case <-signals:
	case <-time.After(2 * time.Second):
		return false, false, errors.New("the probe's own interrupt didn't arrive within 2 s")
	}
	asked, err = run.stop()
	return true, asked, err
}
