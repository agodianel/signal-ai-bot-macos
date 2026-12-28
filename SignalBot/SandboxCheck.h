#include <stdbool.h>
#include <sys/types.h>

/// True when the process runs in a sandbox that explicitly allows this made-up service name.
bool sandbox_has_mark(pid_t pid, const char *mark);
