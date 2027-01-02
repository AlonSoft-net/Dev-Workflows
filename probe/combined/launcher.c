// Runs a program as a child of its own and reports the child's peak resident set, processor time and wall time.
//
// Usage: launcher <report-descriptor> <program> [arguments...]
//
// On Linux a child's peak resident set counts the process it started as, before it ran its program, so a harness's
// own child never reads below the harness's size. This launcher is that first process: built static, it's a few
// hundred kilobytes, so the peak it reads is the program's. It writes "<peak KiB> <processor s> <wall s>" and a line
// break to the descriptor given, exits with the program's code, or 128 and the signal that ended it, and exits with
// 125 where it can't start or wait for the program.
#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static double seconds(struct timeval value) { return value.tv_sec + value.tv_usec / 1e6; }

int main(int argc, char **argv) {
    if (argc < 3) {
        fputs("launcher: usage: launcher <report-descriptor> <program> [arguments...]\n", stderr);
        return 125;
    }
    char *end = NULL;
    long report = strtol(argv[1], &end, 10);
    if (*argv[1] == '\0' || *end != '\0' || report < 3) {
        fprintf(stderr, "launcher: the report descriptor %s isn't a descriptor above the standard three\n", argv[1]);
        return 125;
    }

    struct timespec started, ended;
    clock_gettime(CLOCK_MONOTONIC, &started);
    pid_t child = fork();
    if (child < 0) {
        fprintf(stderr, "launcher: fork failed: %s\n", strerror(errno));
        return 125;
    }
    if (child == 0) {
        close((int)report);
        execv(argv[2], argv + 2);
        fprintf(stderr, "launcher: %s couldn't be run: %s\n", argv[2], strerror(errno));
        _exit(125);
    }

    int status = 0;
    struct rusage usage;
    while (wait4(child, &status, 0, &usage) < 0) {
        if (errno != EINTR) {
            fprintf(stderr, "launcher: waiting for %s failed: %s\n", argv[2], strerror(errno));
            return 125;
        }
    }
    clock_gettime(CLOCK_MONOTONIC, &ended);
    double wall = (ended.tv_sec - started.tv_sec) + (ended.tv_nsec - started.tv_nsec) / 1e9;
    if (dprintf((int)report, "%ld %.6f %.6f\n", usage.ru_maxrss, seconds(usage.ru_utime) + seconds(usage.ru_stime), wall) < 0) {
        fprintf(stderr, "launcher: the report couldn't be written: %s\n", strerror(errno));
        return 125;
    }
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 125;
}
