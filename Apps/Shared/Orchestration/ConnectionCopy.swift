/// One sentence for every action a read-only setup code cannot take, in
/// place of a dozen variations naming the "app write key" (spec §5 T20).
public enum ConnectionCopy {
    public static func needsFullAccess(to action: String) -> String {
        "To \(action), reconnect with a full setup code in Settings → Connection."
    }
}
