/* Read only the selected owner's push registrations. No migrations, writes,
 * workout reads or arbitrary SQL. Loaded SQLite is the host's library.
 * Usage: helper DATABASE USER [ios|watchos INSTALLATION_ID]
 * Without the last two arguments, list the registrations, never a token: a
 * line "PLATFORM INSTALLATION ENVIRONMENT" for each device that is on, for
 * operator setup, then "off PLATFORM INSTALLATION ENVIRONMENT revision=N
 * reason=WORD since=TIME" for each one switched off, the latest first.
 * With them, print "ENVIRONMENT TOKEN": a direct Xcode install registers with
 * sandbox APNs and a TestFlight build re-registers the same installation with
 * production, so the sender must follow whichever the row currently holds. */
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
#define LOAD(result, name, arguments) \
    result (*name) arguments = dlsym(library, #name); if (!name) return 70

static int fail(void) {
    fputs("Push registration lookup failed; no token returned.\n", stderr);
    return 1;
}

static int safe_identifier(const unsigned char *value) {
    return value && value[0] && strlen((const char *)value) <= 128 &&
        strspn((const char *)value, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") == strlen((const char *)value);
}

/* Only a word like the server's own, "apns_invalid_token". A token would have
 * digits or be longer, so one stored here by mistake is not shown. */
static const char *safe_reason(const unsigned char *value) {
    if (!value) return "not-recorded";
    size_t length = strlen((const char *)value);
    return length && length <= 32 && strspn((const char *)value, "abcdefghijklmnopqrstuvwxyz_") == length ?
        (const char *)value : "unrecognised";
}

#define LISTING(reason) \
    "SELECT installation_id, platform, environment, enabled, revision, " reason ", " \
    "strftime('%Y-%m-%dT%H:%M:%SZ', updated_at, 'unixepoch') FROM device_push_registration " \
    "WHERE user_id=?1 AND environment IN ('sandbox', 'production') AND " \
    "((platform='ios' AND topic='uk.co.ollie.ironroad') OR (platform='watchos' AND topic='uk.co.ollie.ironroad.watch')) " \
    "ORDER BY enabled DESC, updated_at DESC"

int main(int argc, char **argv) {
    if (argc != 3 && argc != 5) return fail();
    if (argc == 5 && strcmp(argv[3], "ios") && strcmp(argv[3], "watchos")) return fail();
#ifdef __APPLE__
    void *library = dlopen("/usr/lib/libsqlite3.dylib", RTLD_NOW);
#else
    void *library = dlopen("libsqlite3.so.0", RTLD_NOW);
#endif
    if (!library) return fail();
    LOAD(int, sqlite3_open_v2, (const char *, sqlite3 **, int, const char *));
    LOAD(int, sqlite3_busy_timeout, (sqlite3 *, int));
    LOAD(int, sqlite3_prepare_v2, (sqlite3 *, const char *, int, sqlite3_stmt **, const char **));
    LOAD(int, sqlite3_bind_text, (sqlite3_stmt *, int, const char *, int, void (*)(void *)));
    LOAD(int, sqlite3_step, (sqlite3_stmt *));
    LOAD(const unsigned char *, sqlite3_column_text, (sqlite3_stmt *, int));
    LOAD(const void *, sqlite3_column_blob, (sqlite3_stmt *, int));
    LOAD(int, sqlite3_column_bytes, (sqlite3_stmt *, int));
    LOAD(int, sqlite3_column_int, (sqlite3_stmt *, int));
    LOAD(int, sqlite3_finalize, (sqlite3_stmt *));
    LOAD(int, sqlite3_close, (sqlite3 *));
    sqlite3 *db = NULL;
    /* SQLITE_OPEN_READONLY; deliberately no CREATE, READWRITE or URI flags. */
    if (sqlite3_open_v2(argv[1], &db, 1, NULL)) return fail();
    if (sqlite3_busy_timeout(db, 5000)) return fail();
    /* Migration v80 added the reason, and the running server may be older. */
    int has_reason = 0;
    if (argc == 3) {
        sqlite3_stmt *column = NULL;
        if (sqlite3_prepare_v2(db, "SELECT 1 FROM pragma_table_info('device_push_registration') WHERE name='disabled_reason'", -1, &column, NULL)) return fail();
        int found = sqlite3_step(column);
        if (found != 100 && found != 101) return fail();
        has_reason = found == 100;
        sqlite3_finalize(column);
    }
    const char *query = argc == 3 ? (has_reason ? LISTING("disabled_reason") : LISTING("NULL")) :
        "SELECT environment, token FROM device_push_registration WHERE user_id=?1 AND enabled=1 AND environment IN ('sandbox', 'production') AND platform=?2 AND installation_id=?3 AND topic=CASE platform WHEN 'ios' THEN 'uk.co.ollie.ironroad' WHEN 'watchos' THEN 'uk.co.ollie.ironroad.watch' END";
    sqlite3_stmt *statement = NULL;
    if (sqlite3_prepare_v2(db, query, -1, &statement, NULL)) return fail();
    if (sqlite3_bind_text(statement, 1, argv[2], -1, NULL)) return fail();
    if (argc == 5 && (sqlite3_bind_text(statement, 2, argv[3], -1, NULL) ||
                     sqlite3_bind_text(statement, 3, argv[4], -1, NULL))) return fail();
    int result = sqlite3_step(statement);
    if (argc == 3) {
        while (result == 100) {
            const unsigned char *installation = sqlite3_column_text(statement, 0);
            const unsigned char *platform = sqlite3_column_text(statement, 1);
            const unsigned char *environment = sqlite3_column_text(statement, 2);
            if (!safe_identifier(installation) || !safe_identifier(platform) || !safe_identifier(environment)) return fail();
            if (sqlite3_column_int(statement, 3)) {
                printf("%s %s %s\n", platform, installation, environment);
            } else {
                const unsigned char *since = sqlite3_column_text(statement, 6);
                printf("off %s %s %s revision=%d reason=%s since=%s\n", platform, installation, environment,
                       sqlite3_column_int(statement, 4), safe_reason(sqlite3_column_text(statement, 5)),
                       since ? (const char *)since : "unknown");
            }
            result = sqlite3_step(statement);
        }
        if (result != 101) return fail();
        if (!has_reason) puts("Note: this database is from before migration v80, so it has no disabled_reason column "
                              "and cannot say why a device was switched off.");
    } else {
        if (result != 100) return fail();
        const unsigned char *environment = sqlite3_column_text(statement, 0);
        if (!environment || (strcmp((const char *)environment, "sandbox") &&
                             strcmp((const char *)environment, "production"))) return fail();
        char environment_name[16];
        snprintf(environment_name, sizeof environment_name, "%s", (const char *)environment);
        const unsigned char *token = sqlite3_column_blob(statement, 1);
        int length = sqlite3_column_bytes(statement, 1);
        if (!token || length < 1 || length > 256) return fail();
        char hex[513];
        for (int i = 0; i < length; ++i) snprintf(hex + i * 2, 3, "%02x", token[i]);
        /* Refuse ambiguous results before emitting any secret. */
        if (sqlite3_step(statement) != 101) return fail();
        printf("%s %s\n", environment_name, hex);
    }
    sqlite3_finalize(statement);
    sqlite3_close(db);
    dlclose(library);
    return 0;
}
