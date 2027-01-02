// The supervision probe: runs a process tree the way the engine's admission does, reads its processor time and memory
// while it runs, stops it, and checks that no process of it outlives the run.
//
//	supervise          runs the probe and prints its result as one JSON object
//	tree               the tree's root: starts two burners and waits for them
//	burn <s> <MiB> <t> takes that memory and burns that processor time, then waits to be ended; t=1 ignores a stop
package supervision

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"runtime"
	"strconv"
	"time"
)

// A run's process tree, as each platform holds it.
type tree interface {
	// usage reads the tree's processor time and the memory it holds now.
	usage() (processor time.Duration, memory int64, err error)
	// stop asks the tree to end, where the platform has a way to ask.
	stop() (asked bool, err error)
	// end ends every process of the tree and waits for its root.
	end() (final result, err error)
	// remaining counts the tree's processes still alive.
	remaining() (int, error)
	accounting() string
}

type result struct {
	ExitCode       int     `json:"exit_code"`
	ProcessorS     float64 `json:"processor_s"`
	PeakMemoryMiB  float64 `json:"peak_memory_mib"`
	ReapedMaxRSSMi float64 `json:"reaped_max_rss_mib,omitempty"`
}

type report struct {
	Language        string    `json:"language"`
	OS              string    `json:"os"`
	Arch            string    `json:"arch"`
	Accounting      string    `json:"accounting"`
	Readings        int       `json:"readings"`
	PeakProcessorS  float64   `json:"peak_processor_s"`
	PeakMemoryMiB   float64   `json:"peak_memory_mib"`
	ReadMicros      []float64 `json:"read_micros"`
	ReadMeanMicros  float64   `json:"read_mean_micros"`
	StopAsked       bool      `json:"stop_asked"`
	StopBySignal    bool      `json:"stop_by_own_signal"`
	Final           result    `json:"final"`
	Remaining       int       `json:"remaining"`
	Failures        []string  `json:"failures"`
	ElapsedS        float64   `json:"elapsed_s"`
	StartMicros     float64   `json:"start_micros"`
	ExecutableBytes int64     `json:"executable_bytes"`
}

// Main runs the mode os.Args[1] names: supervise, or the tree and burn modes the probe starts itself in.
func Main() {
	mode := "supervise"
	if len(os.Args) > 1 {
		mode = os.Args[1]
	}
	switch mode {
	case "burn":
		seconds, _ := strconv.ParseFloat(os.Args[2], 64)
		mib, _ := strconv.Atoi(os.Args[3])
		burn(seconds, mib, os.Args[4] == "1")
	case "tree":
		self, _ := os.Executable()
		var burners []*exec.Cmd
		for _, arguments := range [][]string{{"burn", "1.5", "64", "1"}, {"burn", "1.0", "32", "0"}} {
			burner := exec.Command(self, arguments...)
			burner.Stdout, burner.Stderr = os.Stderr, os.Stderr
			if err := burner.Start(); err != nil {
				fmt.Fprintln(os.Stderr, "tree:", err)
				os.Exit(125)
			}
			burners = append(burners, burner)
		}
		for _, burner := range burners {
			_ = burner.Wait()
		}
	case "supervise":
		os.Exit(supervise())
	default:
		fmt.Fprintln(os.Stderr, "unknown mode", mode)
		os.Exit(2)
	}
}

func burn(seconds float64, mib int, ignoreStop bool) {
	if ignoreStop {
		ignoreStopSignal()
	}
	memory := make([]byte, mib<<20)
	for i := 0; i < len(memory); i += 4096 {
		memory[i] = 1
	}
	target := time.Duration(seconds * float64(time.Second))
	spin := 0
	for ownProcessorTime() < target {
		for range 100000 {
			spin++
		}
	}
	time.Sleep(time.Hour)
	runtime.KeepAlive(memory)
	fmt.Println(spin)
}

func supervise() int {
	self, _ := os.Executable()
	var failures []string
	fail := func(format string, arguments ...any) { failures = append(failures, fmt.Sprintf(format, arguments...)) }

	began := time.Now()
	run, err := start(self)
	if err != nil {
		fmt.Fprintln(os.Stderr, "start:", err)
		return 125
	}
	started := time.Since(began)

	rep := report{Language: "go " + runtime.Version(), OS: runtime.GOOS, Arch: runtime.GOARCH, Accounting: run.accounting(),
		StartMicros: float64(started.Microseconds())}
	if info, err := os.Stat(self); err == nil {
		rep.ExecutableBytes = info.Size()
	}

	deadline := time.Now().Add(10 * time.Second)
	for time.Now().Before(deadline) {
		time.Sleep(200 * time.Millisecond)
		readBegan := time.Now()
		processor, memory, err := run.usage()
		rep.ReadMicros = append(rep.ReadMicros, float64(time.Since(readBegan).Microseconds()))
		if err != nil {
			fail("usage: %v", err)
			break
		}
		rep.Readings++
		rep.PeakProcessorS = max(rep.PeakProcessorS, processor.Seconds())
		rep.PeakMemoryMiB = max(rep.PeakMemoryMiB, float64(memory)/(1<<20))
		if processor >= 2200*time.Millisecond && memory >= 90<<20 {
			break
		}
	}

	// A reading's cost, over many readings, since one reading can take less than the clock's step.
	const batch = 1000
	batchBegan := time.Now()
	for range batch {
		if _, _, err := run.usage(); err != nil {
			fail("usage: %v", err)
			break
		}
	}
	rep.ReadMeanMicros = float64(time.Since(batchBegan).Nanoseconds()) / 1000 / batch

	rep.StopBySignal, rep.StopAsked, err = stopByOwnSignal(run)
	if err != nil {
		fail("stop: %v", err)
	}
	if rep.StopAsked {
		time.Sleep(time.Second)
	}
	rep.Final, err = run.end()
	if err != nil {
		fail("end: %v", err)
	}
	for wait := 0; wait < 50; wait++ {
		if rep.Remaining, err = run.remaining(); err != nil || rep.Remaining == 0 {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if err != nil {
		fail("remaining: %v", err)
	}
	rep.ElapsedS = time.Since(began).Seconds()

	if rep.PeakProcessorS < 2.0 {
		fail("the tree's processor time read %.2f s, below the 2.5 s it burns", rep.PeakProcessorS)
	}
	if rep.PeakMemoryMiB < 90 {
		fail("the tree's memory read %.1f MiB, below the 96 MiB it holds", rep.PeakMemoryMiB)
	}
	if rep.Remaining != 0 {
		fail("%d processes of the tree outlived it", rep.Remaining)
	}
	rep.Failures = failures
	if rep.Failures == nil {
		rep.Failures = []string{}
	}
	out, _ := json.Marshal(rep)
	fmt.Println(string(out))
	if len(failures) > 0 {
		return 1
	}
	return 0
}
