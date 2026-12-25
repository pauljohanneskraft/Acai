#define _XOPEN_SOURCE 700

#include "CAcaiTestHome.h"

#include <ftw.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static char home[PATH_MAX];

static int remove_entry(const char *path, const struct stat *status, int type, struct FTW *walk) {
    (void)status;
    (void)type;
    (void)walk;
    return remove(path);
}

static void remove_home(void) {
    nftw(home, remove_entry, 16, FTW_DEPTH | FTW_PHYS);
}

// A test process that cannot redirect the store would write into the developer's own, so it stops instead.
__attribute__((constructor)) static void redirect_store(void) {
    const char *temporary = getenv("TMPDIR");
    if (temporary == NULL || temporary[0] == '\0') {
        temporary = "/tmp";
    }
    const char *separator = temporary[strlen(temporary) - 1] == '/' ? "" : "/";
    int length = snprintf(home, sizeof home, "%s%sacai-test-home-XXXXXX", temporary, separator);
    if (length < 0 || (size_t)length >= sizeof home || mkdtemp(home) == NULL
        || setenv("ACAI_HOME", home, 1) != 0) {
        fprintf(stderr, "acai tests: cannot create a temporary ACAI_HOME under %s\n", temporary);
        abort();
    }
    atexit(remove_home);
}

const char *acai_test_home(void) {
    return home;
}
