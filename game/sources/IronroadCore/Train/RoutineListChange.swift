/// Which routines have come since the list was last on this screen.
public enum RoutineListChange {
    /// `before` is nil when there was no list, and then nothing is news.
    public static func new(before: [String]?, now: [String]) -> Set<String> {
        before.map { Set(now).subtracting($0) } ?? []
    }
}
