/// Where the phone's shell opens. A player's launch opens Home, connected or
/// not, so the first screen says something instead of showing the bare gate.
/// Development and UI-test launches carry `--` arguments and keep opening on
/// the gate (or on the panel their own argument picks), so the tests and
/// review captures built around that keep their meaning; the force argument
/// lets a test prove the player's path.
public enum ShellLaunchPolicy {
    public static let homeFirstArgument = "--ironroad-home-first"

    public static func opensHome(arguments: [String]) -> Bool {
        if arguments.contains(homeFirstArgument) { return true }
        return !arguments.dropFirst().contains { $0.hasPrefix("--") }
    }
}
