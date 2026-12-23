// QEMU-only test of the unprivileged Folio process, never deployed.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <unistd.h>

int main(void) {
    uid_t ru, eu, su;
    gid_t rg, eg, sg;
    if (getresuid(&ru, &eu, &su) || ru != 65534 || eu != ru || su != ru) return 1;
    if (getresgid(&rg, &eg, &sg) || rg != 65534 || eg != rg || sg != rg) return 2;
    if (getgroups(0, NULL) != 0) return 3;
    if (fcntl(8, F_GETFD) != -1 || errno != EBADF) return 4;
    if (prctl(PR_GET_NO_NEW_PRIVS, 0UL, 0UL, 0UL, 0UL) != 1) return 5;
    if (getenv("FOLIO_PARENT_TEST")) return 6;
    if (access("/host-marker", F_OK) == 0 || errno != ENOENT) return 7;
    if (access("root-marker", R_OK) != 0) return 8;
    if (access("/", W_OK) == 0) return 9;
    return 0;
}
