//go:build linux

package supervision

import (
	"encoding/binary"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
)

// The clock ticks a second, from the kernel's AT_CLKTCK entry in the process's auxiliary vector: Go has no sysconf
// without CGo.
var clockTicks = sync.OnceValues(func() (int64, error) {
	vector, err := os.ReadFile("/proc/self/auxv")
	if err != nil {
		return 0, err
	}
	for offset := 0; offset+16 <= len(vector); offset += 16 {
		if binary.NativeEndian.Uint64(vector[offset:]) == 17 {
			return int64(binary.NativeEndian.Uint64(vector[offset+8:])), nil
		}
	}
	return 0, errors.New("/proc/self/auxv holds no AT_CLKTCK")
})

// readGroup reads the group's processes from /proc, as the engine's C# reader does: each one's own and waited-for
// children's times from stat, and its resident pages less those shared with files from statm.
func readGroup(processGroup int) (time.Duration, int64, int, error) {
	ticksPerSecond, err := clockTicks()
	if err != nil {
		return 0, 0, 0, fmt.Errorf("reading the clock ticks a second: %w", err)
	}
	folders, err := os.ReadDir("/proc")
	if err != nil {
		return 0, 0, 0, err
	}
	var ticks, pages int64
	members := 0
	for _, folder := range folders {
		name := folder.Name()
		if name == "" || name[0] < '0' || name[0] > '9' {
			continue
		}
		status, err := os.ReadFile("/proc/" + name + "/stat")
		if errors.Is(err, fs.ErrNotExist) || errors.Is(err, fs.ErrPermission) {
			continue
		} else if err != nil {
			return 0, 0, 0, err
		}
		text := string(status)
		fields := strings.Fields(text[strings.LastIndexByte(text, ')')+2:])
		if len(fields) < 15 {
			return 0, 0, 0, fmt.Errorf("/proc/%s/stat gives no process group: %s", name, text)
		}
		group, err := strconv.Atoi(fields[2])
		if err != nil {
			return 0, 0, 0, fmt.Errorf("/proc/%s/stat gives no process group: %s", name, text)
		}
		if group != processGroup {
			continue
		}
		members++
		for field := 11; field <= 14; field++ {
			value, err := strconv.ParseInt(fields[field], 10, 64)
			if err != nil {
				return 0, 0, 0, fmt.Errorf("/proc/%s/stat field %d: %w", name, field, err)
			}
			ticks += value
		}
		if memory, err := os.ReadFile("/proc/" + name + "/statm"); err == nil {
			counts := strings.Fields(string(memory))
			resident, _ := strconv.ParseInt(counts[1], 10, 64)
			shared, _ := strconv.ParseInt(counts[2], 10, 64)
			pages += max(0, resident-shared)
		}
	}
	processor := time.Duration(float64(ticks) / float64(ticksPerSecond) * float64(time.Second))
	return processor, pages * int64(os.Getpagesize()), members, nil
}
