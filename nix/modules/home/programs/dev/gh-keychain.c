// Only the fixed GitHub reference may leave this helper. Never print the SA.
#include <Security/Security.h>
#include <pwd.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <unistd.h>

static int valid(const char *p, size_t n) {
    if (n <= 4 || n >= 8192 || memcmp(p, "ops_", 4)) return 0;
    for (size_t i = 4; i < n; i++) if (p[i] < 33 || p[i] > 126) return 0;
    return 1;
}

int main(int argc, char **argv) {
    struct rlimit limit = {0, 0};
    if (setrlimit(RLIMIT_CORE, &limit) || getuid() != geteuid() || !getuid()) return 1;
    struct passwd *pw = getpwuid(getuid());
    char path[4096], home[4096];
    if (!pw || !pw->pw_dir || pw->pw_dir[0] != '/') return 1;
    int n = snprintf(path, sizeof path, "%s/Library/Keychains/login.keychain-db", pw->pw_dir);
    if (n <= 0 || (size_t)n >= sizeof path) return 1;
    snprintf(home, sizeof home, "HOME=%s", pw->pw_dir);
    SecKeychainRef kc = NULL;
    SecKeychainStatus status = 0;
    if (SecKeychainSetUserInteractionAllowed(false) || SecKeychainOpen(path, &kc) ||
        SecKeychainGetStatus(kc, &status) || !(status & kSecUnlockStateStatus)) return 2;
    const char service[] = "dotfiles.agents.github", account[] = "Agents";
    char input[8192] = {0};
    int install = argc == 2 && !strcmp(argv[1], "install");
    if (!install && (argc != 2 || strcmp(argv[1], "github"))) return 3;
    size_t len = 0;
    if (install) {
        if (isatty(STDIN_FILENO)) return 3;
        len = fread(input, 1, sizeof input, stdin);
        if (ferror(stdin) || !valid(input, len)) return 3;
        // Add only: a collision must never overwrite another credential.
        if (SecKeychainAddGenericPassword(kc, sizeof service-1, service, sizeof account-1,
                                         account, (UInt32)len, input, NULL)) return 4;
    }
    UInt32 size = 0;
    void *data = NULL;
    if (SecKeychainFindGenericPassword(kc, sizeof service-1, service, sizeof account-1,
                                       account, &size, &data, NULL) || !data) return 5;
    if (!valid(data, size)) return 6;
    if (install) return size == len && !memcmp(input, data, size) ? 0 : 6;
    if (isatty(STDOUT_FILENO)) return 7;
    char token[8256];
    snprintf(token, sizeof token, "OP_SERVICE_ACCOUNT_TOKEN=%.*s", (int)size, (char *)data);
    SecKeychainItemFreeContent(NULL, data);
    char *env[] = {home, token, "PATH=/usr/bin:/bin", NULL};
    char *args[] = {"op", "read", "--no-newline", "op://Agents/GitHub/token", NULL};
    execve("@op@", args, env);
    return 8;
}
