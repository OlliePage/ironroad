#include "QuietSQLite.h"
#include <sqlite3.h>

// Ubuntu's SQLite counts its memory behind one lock for the whole process. With
// hundreds of test databases open at once, the storage tests mostly waited for that
// lock: 231 seconds instead of 82 on four cores. This stops the counting as the test
// bundle loads, because SQLite only allows it before its first use. Apple's SQLite
// is built without the counting, so Macs need nothing.
#if defined(__linux__)
__attribute__((constructor)) static void stopCounting(void) {
    sqlite3_config(SQLITE_CONFIG_MEMSTATUS, 0);
}
#endif

int64_t quietSQLiteBytesCounted(void) { return sqlite3_memory_used(); }
