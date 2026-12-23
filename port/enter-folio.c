// Run as a short-lived subprocess with pipes for stdin, stdout and stderr.
// The launcher creates, verifies and owns /tmp/folio.TOKEN/rootfs.
// No mounts, services, package manager or shell are needed here.
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <unistd.h>

// The generic Alpine ARM libc calls this compiler helper. The Cortex-A7
// target can perform unsigned division directly without a compiler runtime.
unsigned __aeabi_uidiv(unsigned value, unsigned divisor) {
    return value / divisor;
}

static void stop(const char *error) {
    const char *message = "Folio could not start. ";
    (void)write(2, message, strlen(message));
    (void)write(2, error, strlen(error));
    (void)write(2, "\n", 1);
    _exit(125);
}

// The host may have display and input devices open. Only inherit the pipes.
static void close_inherited(void) {
    for (int i = 0; i <= 2; i++) {
        if (fcntl(i, F_GETFD) < 0) stop("Three standard streams are required.");
    }
    if (syscall(SYS_close_range, 3U, UINT32_MAX, 0U) == 0) return;
    DIR *dir = opendir("/proc/self/fd");
    if (!dir) stop("Cannot enumerate inherited files.");
    while (1) {
        errno = 0;
        struct dirent *entry = readdir(dir);
        if (!entry) {
            if (errno) stop("Cannot read the list of inherited files.");
            break;
        }
        if (entry->d_name[0] == '.') continue;
        int fd = atoi(entry->d_name);
        if (fd > 2 && fd != dirfd(dir) && close(fd) != 0)
            stop("Cannot close an inherited file.");
    }
    if (closedir(dir) != 0) stop("Cannot close descriptor directory.");
}

static void enter_root(char *path) {
    const char prefix[] = "/tmp/folio.";
    if (strncmp(path, prefix, sizeof(prefix) - 1)) stop("Expected a Folio RAM directory.");
    char *start = path + sizeof(prefix) - 1;
    const char allowed[] = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-";
    size_t n = strspn(start, allowed);
    if (n == 0 || n > 128 || strcmp(start + n, "/rootfs"))
        stop("Invalid root directory name.");
    start[n] = '\0';
    const int flags = O_DIRECTORY | O_RDONLY | O_CLOEXEC | O_NOFOLLOW;
    int parent = open(path, flags);
    struct stat st;
    if (parent < 0 || fstat(parent, &st) || st.st_uid != 0 || (st.st_mode & 0777) != 0700)
        stop("Expected a private, root-owned staging directory.");
    int root = openat(parent, "rootfs", flags);
    if (root < 0 || fstat(root, &st) || st.st_uid != 0 || (st.st_mode & 0777) != 0755)
        stop("Expected a root-owned, mode 0755 rootfs directory.");
    struct statfs fs;
    // Both tmpfs (Kindle /tmp) and ramfs (initial RAM disk) are memory-backed.
    if (fstatfs(root, &fs) || ((unsigned)fs.f_type != 0x01021994U &&
                              (unsigned)fs.f_type != 0x858458f6U))
        stop("Expected the root filesystem to be in memory.");
    if (close(parent) || fchdir(root) || close(root) || chroot(".") || chdir("/"))
        stop("Cannot enter the temporary root.");
}

int main(int argc, char **argv) {
    if (argc != 2 || getuid() || geteuid())
        stop("Expected the regular privileged Folio launcher.");
    close_inherited();
    umask(077);
    const struct rlimit no_core = { 0, 0 };
    if (setrlimit(RLIMIT_CORE, &no_core) || prctl(PR_SET_NO_NEW_PRIVS, 1UL, 0UL, 0UL, 0UL))
        stop("Cannot apply process limits.");
    enter_root(argv[1]);
    if (setgroups(0, NULL) ||
        setresgid(65534, 65534, 65534) || setresuid(65534, 65534, 65534) ||
        getuid() != 65534 || geteuid() != 65534 || getgid() != 65534 ||
        getegid() != 65534 || getgroups(0, NULL) != 0)
        stop("Cannot switch to the unprivileged reader account.");
    char *const args[] = { "/usr/local/bin/ink", NULL };
    char *const env[] = { "HOME=/", "LANG=C", "TZ=UTC0", NULL };
    execve(args[0], args, env);
    stop("Cannot run Folio in the temporary root.");
}
