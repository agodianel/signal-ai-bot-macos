#include "SandboxCheck.h"
#include <dlfcn.h>
#include <stddef.h>

bool sandbox_has_mark(pid_t pid, const char *mark) {
    static int (*check)(pid_t, const char *, int, ...) = NULL;
    if (!check) check = (int (*)(pid_t, const char *, int, ...))dlsym(RTLD_DEFAULT, "sandbox_check");
    if (!check || check(pid, NULL, 0) != 1) return false;
    const int globalName = 2, noReport = 0x40000000;
    return check(pid, "mach-lookup", globalName | noReport, mark) == 0;
}
