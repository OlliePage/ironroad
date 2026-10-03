/// The welcome a fresh install shows (spec §1). Registered under
/// `firstRun` so the strict vocabulary scan holds every line to the rule
/// that no screen names a training action.
public enum FirstRunCopy {
    public static let welcomeTitle = "IRONROAD"
    public static let welcomeBody = "Every level here is earned in real life. Ironroad reads what you record in Hevy and Apple Health and turns it into fifteen skills, rewards and collections."
    public static let welcomeAction = "BEGIN"

    public static let connectTitle = "CONNECT YOUR WORLD"
    public static let connectBody = "Paste the setup code you were given. It starts with IRONROAD1."
    public static let connectPaste = "PASTE CODE"
    public static let connectFieldPlaceholder = "IRONROAD1…"
    public static let connectNoCode = "I don't have a code"
    public static let noCodeBody = "Ironroad is in private testing. The person who invited you can send a setup code. You can connect any time from Settings → Connection."
    public static let connectedProduction = "Connected to Ironroad."
    public static let connectedTest = "Connected to the test world."
    public static let connectedOther = "Connected to your server."
    public static let hevyLinked = "Lifting: Hevy is linked, so recorded lifts arrive by themselves."
    public static let hevyMissing = "Lifting: this world has no Hevy link yet, so lifting levels stay still until its owner adds one."
    public static let readOnlyCode = "This code can show your progress but cannot change anything, so lamps, drops and Health XP stay locked. Ask for a full setup code to unlock them."

    public static let alertsTitle = "LEVEL-UP ALERTS"
    public static let alertsBody = "May Ironroad tell you when a skill levels up? Never reminders, and never between 10pm and 6am."
    public static let alertsAllow = "ALLOW ALERTS"

    public static let healthTitle = "APPLE HEALTH"
    public static let healthBody = "Choose what Ironroad may read. Raw Health data stays on this iPhone."
    public static let healthAsk = "ASK APPLE HEALTH"
    public static let healthActivity = "Runs, rides, swims and other recorded activity earn Endurance and Conditioning XP."
    public static let healthMindful = "Mindful minutes earn Prayer XP."
    public static let healthSleep = "Sleep restores Energy. It never earns XP."
    public static let healthWeighIns = "Your recorded weight keeps strength fair to your size."
    public static let healthNeedsFullCode = "Needs a full setup code."

    public static let readyTitle = "YOU'RE READY"
    public static let readyBody = "Your levels arrive with your next recorded lift, run or mindful minute. Everything here can be changed in Settings."
    public static let readyAction = "ENTER"

    public static let notNow = "Not now"
    public static let continueAction = "CONTINUE"

    public static let promptTitle = "NOT CONNECTED YET"
    public static let promptBody = "Ironroad needs your setup code before it can show your progress."
    public static let promptAction = "CONNECT"
    public static let showAgain = "Show the welcome again"

    public static var all: [String] {
        [welcomeTitle, welcomeBody, welcomeAction, connectTitle, connectBody, connectPaste,
         connectNoCode, noCodeBody, connectedProduction, connectedTest, connectedOther,
         hevyLinked, hevyMissing, readOnlyCode, alertsTitle, alertsBody, alertsAllow,
         healthTitle, healthBody, healthAsk, healthActivity, healthMindful, healthSleep,
         healthWeighIns, healthNeedsFullCode, readyTitle, readyBody, readyAction, notNow,
         continueAction, promptTitle, promptBody, promptAction, showAgain]
    }
}
