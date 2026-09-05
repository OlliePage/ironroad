import Foundation

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Line-buffers standard output, so every `print` reaches the file descriptor
/// as soon as it is written.
///
/// Why it matters: `writeStandardError` goes straight to the unbuffered fd 2,
/// while `print` defaults to *fully* buffered stdout whenever stdout is not a
/// terminal — any redirected transcript. Without line buffering, a line
/// printed early can still be sitting in the buffer when a later error line
/// writes past it, so a transcript reads as though events happened in the
/// wrong order, and a kill or a Ctrl-C erases whatever never flushed. Both
/// `reset` and `send` need this for that reason.
///
/// Why it is guarded: Glibc declares `stdout` as a mutable global, and Swift
/// 6 strict concurrency refuses to read one — `error: reference to var
/// 'stdout' is not concurrency-safe because it involves shared mutable
/// state`. Darwin declares it immutably, so the same line compiles there and
/// fails only on Linux. CI builds this whole package in a Linux container
/// (`.github/workflows/ci.yml`'s `server-linux` job runs `swift test`), so
/// the file must compile there even though the tool cannot *run* there: every
/// command in this CLI ultimately shells out to `xcrun`/`simctl`, which exist
/// only on macOS. Guarding the call keeps the behaviour on the one platform
/// where it is observable and keeps the Linux build green.
///
/// Found by running CI's own Linux image locally rather than by reading: the
/// macOS build had been green throughout.
func enableLineBufferedStandardOutput() {
    #if canImport(Darwin)
    setvbuf(stdout, nil, _IOLBF, 0)
    #endif
}
