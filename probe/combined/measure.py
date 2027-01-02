"""Measures each language's combined executable, mode by mode, on the machine it runs on.

Each language's executable runs each mode once cold, then through warmups and repeated runs interleaved across the
languages, in an order shuffled each round with a fixed seed. Each run's output is checked before the run counts. Each
run records its wall time, its processor time and its peak memory: the peak working set and the peak commit on Windows,
and the largest resident set on Linux and macOS. On Linux each run starts through launcher.c, built static and named by
MEASURE_LAUNCHER, since a child's peak there counts the process it started as: without it every peak would be the
harness's own. The launcher's figures stand for the run's there. Each language's shipped files are the executable and every other file in
its folder but debug symbols, so each executable is given in a folder of its own.

Usage: python measure.py <out-folder> <repeats> <language>=<executable> [<language>=<executable>...]
Writes <out-folder>/measure.json and <out-folder>/summary.md, and prints the summary.
"""
import json
import os
import pathlib
import platform
import random
import statistics
import subprocess
import sys
import threading
import time

COMBINED = pathlib.Path(__file__).resolve().parent
PROBE = COMBINED.parent
FIXTURES = PROBE / "fixtures"
VERSION = (PROBE.parent / "VERSION").read_text(encoding="utf-8").strip()
WARMUPS = 3
LAUNCHER = os.environ.get("MEASURE_LAUNCHER") if platform.system() == "Linux" else None
TIMEOUT_SECONDS = 120
MODES = ("version", "store", "mcp", "yaml", "lua")
EXPECTED = {
    "version": VERSION,
    "store": "store: journal wal, aggregate 100 250, remaining 0",
    "mcp": "server example-probe, tools count-words, result words: 3",
    "yaml": "\n".join([
        "yaml: minimal.yaml: project example, workflows 0, steps 0, hooks 0, conditions 0, settings 0, groups 0, policies 0",
        "yaml: representative.yaml: project example-app, workflows 2, steps 7, hooks 5, conditions 1, settings 2, groups 1, policies 1",
        "yaml: large.yaml: project example-large, workflows 50, steps 1000, hooks 200, conditions 200, settings 4000, groups 0, policies 0",
    ]),
    "lua": "lua: total 6, label example:3",
}

if platform.system() == "Windows":
    import ctypes
    from ctypes import wintypes

    class ProcessMemoryCounters(ctypes.Structure):
        _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
                    ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                    ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
                    ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                    ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t)]

    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.K32GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(ProcessMemoryCounters), wintypes.DWORD]
    kernel32.GetProcessTimes.argtypes = [wintypes.HANDLE] + [ctypes.POINTER(wintypes.FILETIME)] * 4

    def windows_usage(handle):
        """The processor seconds, peak working set and peak commit of an ended process, from its handle."""
        counters = ProcessMemoryCounters()
        counters.cb = ctypes.sizeof(counters)
        if not kernel32.K32GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb):
            raise OSError(ctypes.get_last_error(), "GetProcessMemoryInfo failed")
        times = [wintypes.FILETIME() for _ in range(4)]
        if not kernel32.GetProcessTimes(handle, *[ctypes.byref(item) for item in times]):
            raise OSError(ctypes.get_last_error(), "GetProcessTimes failed")
        ticks = lambda filetime: (filetime.dwHighDateTime << 32) | filetime.dwLowDateTime
        return (ticks(times[2]) + ticks(times[3])) / 1e7, counters.PeakWorkingSetSize, counters.PeakPagefileUsage


SYMBOLS = (".pdb", ".dbg")


def shipped_files(executable):
    """The size of each file a distribution of the executable carries: it and the other files in its folder but symbols."""
    folder = pathlib.Path(executable).resolve().parent
    return {path.name: path.stat().st_size for path in sorted(folder.iterdir()) if path.is_file() and not path.name.endswith(SYMBOLS)}


def arguments_for(mode, out, language):
    if mode == "version":
        return ["--version"]
    if mode == "store":
        return ["store", str(out / "stores" / f"{language}.db")]
    if mode == "yaml":
        return ["yaml"] + [str(FIXTURES / name) for name in ("minimal.yaml", "representative.yaml", "large.yaml")]
    return [mode]


def drive_mcp(process):
    """Drives the MCP session: initialize, initialized, tools/list and one tools/call, then closes the input."""
    def request(message):
        process.stdin.write((json.dumps(message) + "\n").encode())
        process.stdin.flush()
        if "id" not in message:
            return None
        while True:
            line = process.stdout.readline()
            if not line:
                raise RuntimeError(f"the server closed its output before answering {message['method']}")
            answer = json.loads(line)
            if answer.get("id") == message["id"]:
                if "error" in answer:
                    raise RuntimeError(f"{message['method']} failed: {answer['error']}")
                return answer["result"]

    initialized = request({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
        "protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "example-harness", "version": "1.0.0"}}})
    request({"jsonrpc": "2.0", "method": "notifications/initialized"})
    tools = request({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    called = request({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "count-words", "arguments": {"text": "one two three"}}})
    process.stdin.close()
    remaining = process.stdout.read()
    names = ",".join(tool["name"] for tool in tools["tools"])
    text = " ".join(block["text"] for block in called["content"] if block["type"] == "text")
    return f"server {initialized['serverInfo']['name']}, tools {names}, result {text}" + (remaining.decode() if remaining.strip() else "")


def run_once(command, mode, stderr_path):
    """Runs one process to its end, and gives its sample and output, or no sample and the harness's error."""
    report_read, report_write = os.pipe() if LAUNCHER else (None, None)
    if LAUNCHER:
        command = [LAUNCHER, str(report_write)] + command
    with open(stderr_path, "wb") as stderr:
        started = time.perf_counter()
        try:
            process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=stderr,
                                       pass_fds=(report_write,) if LAUNCHER else ())
        finally:
            if LAUNCHER:
                os.close(report_write)
        timer = threading.Timer(TIMEOUT_SECONDS, process.kill)
        timer.start()
        try:
            if mode == "mcp":
                output = drive_mcp(process)
            else:
                process.stdin.close()
                output = process.stdout.read().decode()
            if platform.system() == "Windows":
                process.wait()
                wall = time.perf_counter() - started
                processor, peak, commit = windows_usage(int(process._handle))
            elif LAUNCHER:
                process.wait()
                with os.fdopen(report_read, "rb") as report:
                    report_read, fields = None, report.read().decode().split()
                if len(fields) != 3:
                    raise RuntimeError(f"the launcher gave no report, but {fields!r}")
                peak, processor, wall, commit = int(fields[0]) * 1024, float(fields[1]), float(fields[2]), None
            else:
                _, status, usage = os.wait4(process.pid, 0)
                wall = time.perf_counter() - started
                process.returncode = os.waitstatus_to_exitcode(status)
                processor = usage.ru_utime + usage.ru_stime
                peak, commit = usage.ru_maxrss, None  # macOS gives the peak in bytes.
        except Exception as exception:
            process.kill()
            process.wait()
            return None, process.returncode, f"harness: {exception}"
        finally:
            timer.cancel()
            if report_read is not None:
                os.close(report_read)
    sample = {"wall": wall, "processor": processor, "peak": peak, "commit": commit}
    return sample, process.returncode, output.replace("\r\n", "\n").strip()


def drop_caches():
    system = platform.system()
    if system == "Linux":
        subprocess.run("sync; echo 3 | sudo tee /proc/sys/vm/drop_caches > /dev/null", shell=True, check=True)
        return "dropped the file cache"
    if system == "Darwin":
        subprocess.run(["sudo", "purge"], check=True)
        return "purged"
    return "first run, cache not dropped"


def percentile(values, fraction):
    ordered = sorted(values)
    index = fraction * (len(ordered) - 1)
    low, high = int(index), min(int(index) + 1, len(ordered) - 1)
    return ordered[low] + (ordered[high] - ordered[low]) * (index - low)


def summarize(values):
    return {"median": statistics.median(values), "p10": percentile(values, 0.1), "p90": percentile(values, 0.9), "runs": len(values)} if values else None


def machine():
    system = platform.system()
    processor = platform.processor()
    if system == "Linux":
        for line in pathlib.Path("/proc/cpuinfo").read_text().splitlines():
            if line.startswith("model name"):
                processor = line.split(":", 1)[1].strip()
                break
    elif system == "Darwin":
        processor = subprocess.run(["sysctl", "-n", "machdep.cpu.brand_string"], capture_output=True, text=True).stdout.strip()
    elif system == "Windows":
        import winreg
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DESCRIPTION\System\CentralProcessor\0") as key:
            processor = winreg.QueryValueEx(key, "ProcessorNameString")[0].strip()
    return {"system": system, "release": platform.release(), "machine": platform.machine(), "processor": processor,
            "logicalProcessors": os.cpu_count(), "image": f"{os.environ.get('ImageOS', 'local')} {os.environ.get('ImageVersion', '')}".strip()}


def main():
    out, repeats = pathlib.Path(sys.argv[1]).resolve(), int(sys.argv[2])
    executables = dict(argument.split("=", 1) for argument in sys.argv[3:])
    if not executables:
        raise SystemExit("Name at least one <language>=<executable>.")
    if platform.system() == "Linux" and not (LAUNCHER and os.access(LAUNCHER, os.X_OK)):
        raise SystemExit("On Linux, MEASURE_LAUNCHER must name launcher.c built static: a child's peak through wait4 counts the harness.")
    (out / "stores").mkdir(parents=True, exist_ok=True)
    for path in (out / "stores").iterdir():
        path.unlink()
    stderr_path = out / "stderr.txt"
    runs = {(language, mode): {"cold": None, "repeated": [], "failures": []} for language in executables for mode in MODES}

    def record(key, phase):
        language, mode = key
        sample, code, output = run_once([executables[language]] + arguments_for(mode, out, language), mode, stderr_path)
        if sample and code == 0 and output == EXPECTED[mode]:
            return sample
        runs[key]["failures"].append({"phase": phase, "code": code, "output": output[-800:],
                                      "stderr": stderr_path.read_text(encoding="utf-8", errors="replace")[-1500:]})
        return None

    # The cold first run of each, with the file cache dropped where the platform allows it.
    for key in runs:
        runs[key]["coldNote"] = drop_caches()
        runs[key]["cold"] = record(key, "cold")

    order = list(runs)
    shuffler = random.Random(20270102)
    for round_number in range(WARMUPS + repeats):
        shuffler.shuffle(order)
        for key in order:
            sample = record(key, "repeat")
            if sample and round_number >= WARMUPS:
                runs[key]["repeated"].append(sample)

    report = {"machine": machine(), "repeats": repeats, "warmups": WARMUPS,
              "executables": {language: {"path": path, "bytes": pathlib.Path(path).stat().st_size, "shipped": shipped_files(path)}
                              for language, path in executables.items()},
              "results": []}
    for (language, mode), run in runs.items():
        repeated = run["repeated"]
        commits = [sample["commit"] for sample in repeated if sample["commit"] is not None]
        report["results"].append({
            "language": language, "mode": mode, "cold": run["cold"], "coldNote": run["coldNote"],
            "wall": summarize([sample["wall"] for sample in repeated]),
            "processor": summarize([sample["processor"] for sample in repeated]),
            "peak": summarize([sample["peak"] for sample in repeated]),
            "commit": summarize(commits),
            "failures": run["failures"][:3], "failureCount": len(run["failures"]),
        })
    (out / "measure.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    summary = render(report)
    (out / "summary.md").write_text(summary, encoding="utf-8")
    print(summary)
    return 1 if any(result["failureCount"] for result in report["results"]) else 0


def render(report):
    m = report["machine"]
    lines = [f"## {m['system']} {m['machine']}: {m['image']}", "",
             f"{m['processor']}, {m['logicalProcessors']} logical processors; {report['warmups']} warmups, {report['repeats']} repeated runs each.", "",
             "| Language | Executable KiB | Shipped KiB | Shipped files |", "| --- | ---: | ---: | --- |"]
    lines += [f"| {language} | {executable['bytes'] / 1024:.0f} | {sum(executable['shipped'].values()) / 1024:.0f} | {', '.join(executable['shipped'])} |"
              for language, executable in report["executables"].items()]
    lines += ["", "| Mode | Language | Cold ms | Median ms | p10 | p90 | CPU ms | Peak MiB | Commit MiB | Failures |",
              "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
    mebibytes = lambda summary: f"{summary['median'] / 1048576:.1f}" if summary else "-"
    milliseconds = lambda summary, name: f"{summary[name] * 1000:.1f}" if summary else "-"
    for result in sorted(report["results"], key=lambda result: (MODES.index(result["mode"]), result["language"])):
        cold = result["cold"]
        lines.append(f"| {result['mode']} | {result['language']} | {f'{cold['wall'] * 1000:.0f}' if cold else 'fail'} | "
                     f"{milliseconds(result['wall'], 'median')} | {milliseconds(result['wall'], 'p10')} | {milliseconds(result['wall'], 'p90')} | "
                     f"{milliseconds(result['processor'], 'median')} | {mebibytes(result['peak'])} | {mebibytes(result['commit'])} | {result['failureCount']} |")
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    sys.exit(main())
