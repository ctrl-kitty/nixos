#define _GNU_SOURCE
#include <grp.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc < 4)
        return 125;

    uid_t uid = strtoul(argv[1], NULL, 10);
    gid_t gid = strtoul(argv[2], NULL, 10);
    if (uid == 0 || setgroups(0, NULL) < 0 || setresgid(gid, gid, gid) < 0 ||
        setresuid(uid, uid, uid) < 0 || prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) < 0) {
        perror("drop guest privileges");
        return 125;
    }

    execv(argv[3], argv + 3);
    perror("launch guest session");
    return 125;
}
