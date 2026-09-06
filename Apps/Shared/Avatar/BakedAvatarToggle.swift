/// Whether the baked-sprite presentation (the map marker and the equipment
/// avatar) is shown at all. OFF by default: today's painted pixel art draws
/// even when a matching bake exists, until a DEBUG build explicitly opts in
/// with the `--ironroad-baked-avatar` launch argument or the
/// `IRONROAD_BAKED_AVATAR=1` environment variable. This exists as a pure
/// function of `arguments`/`environment` (rather than reading
/// `ProcessInfo.processInfo` directly) so it is testable without launching
/// a real process with different arguments.
public enum BakedAvatarToggle {
    public static let launchArgument = "--ironroad-baked-avatar"
    public static let environmentVariable = "IRONROAD_BAKED_AVATAR"

    public static func isEnabled(arguments: [String], environment: [String: String]) -> Bool {
        if arguments.contains(launchArgument) {
            return true
        }
        return environment[environmentVariable] == "1"
    }
}
