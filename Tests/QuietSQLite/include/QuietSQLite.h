#ifndef QUIET_SQLITE_H
#define QUIET_SQLITE_H

#include <stdint.h>

/// Bytes SQLite says it is using, or 0 when it isn't counting. See QuietSQLite.c.
int64_t quietSQLiteBytesCounted(void);

#endif
