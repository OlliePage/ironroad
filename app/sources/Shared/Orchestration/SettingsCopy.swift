import IronroadCore

/// What Settings says, kept once so the iPhone's rows and the iPad's panes say the same.
public enum SettingsCopy {
    public static let pauseTitle = "Pause", pauseOffer = "Four weeks a year, if you need it"
    public static let sendTrialRecord = "Send trial record"
    public static let vibrationTitle = "Vibration"
    public static let vibrationDetail = "The hammer, rewards and ghosts"
    public static let welcomeTitle = "See the welcome"
    public static let nothingReleased = "Nothing recorded yet"
    public static let reviewHealthAccess = "Review Apple Health access"
    /// The font's own terms ask for its maker's name beside its own (`app/sources/Shared/Fonts/README.md`).
    public static let fontCredit = "Font: RuneScape UF by nayfan, CC BY-ND 3.0"

    // MARK: Connectors

    public static let on = "On", off = "Off", signedIn = "Signed in", signIn = "Sign in", connect = "Connect", connected = "Connected"
    public static let notPaired = "Not paired"
    public static let accountDetail = "How you sign in"
    public static let healthDetail = "Workouts, sleep, mindful minutes"
    public static let watchDetail = "Your heart rate, on iPhone and iPad"
    public static let latestIn = "LATEST IN"
    public static let missingDetail = "See when each one last checked in"

    public static let accountIntro = "You are signed in with Apple."
    public static let healthIntro = "Choose what Ironroad reads from Apple Health."
    public static let watchIntro = "Your heart rate shows on your iPhone and iPad as you train."
    public static let watchOnIPhone = "Your iPhone passes it on. The Watch's own switch is in Settings there."
    public static let watchNotPaired = "Pair an Apple Watch with this iPhone and it connects by itself."

    public static let workouts = "Workouts"
    public static let sleep = "Sleep", sleepOn = "Fills your Energy overnight", sleepOff = "Off. An ordinary night is counted."
    public static let mindfulMinutes = "Mindful minutes", mindfulOn = "Pay Prayer XP", mindfulOff = "Off. What you have stays."
    public static let heartRatesDetail = "Your highest and your resting rate"

    public static let sleepElsewhere = "Your latest Energy reading counts real sleep."
    public static let sleepRestores = "Sleep restores Energy. It does not award skill XP."

    // MARK: Mindfulness

    public static let today = "Today"
    public static let lastRecorded = "Last recorded"
    public static let asleepNotCredited = "Minutes asleep are not credited"
    public static let prayerRule = "The first 60 minutes a day count in full, the next 30 at half, nothing beyond 90. The server applies your Prayer level's multiplier."

    // MARK: Fading speed

    public static let fadingSpeedStarts = "Starts today. You keep the levels you have."
    public static let lastKnownSpeed = "Showing the last known speed. Connect to change it."
    public static let fadingColumns = ["trained", "2 weeks", "4 weeks", "12 weeks"]

    public static func fadingName(_ speed: SkillDecay.Speed) -> String {
        switch speed {
        case .easy: "Easy"
        case .normal: "Normal"
        case .hard: "Hard"
        }
    }

    public static func fadingRule(_ speed: SkillDecay.Speed) -> String {
        switch speed {
        case .easy: "Atrophy after 2 weeks"
        case .normal: "Atrophy after 1 week"
        case .hard: "1 week, then twice as fast"
        }
    }

    public static func noTraining(_ skill: Skill) -> String { "\(skill.displayName) with no training" }

    // MARK: Pause decay


    /// Under the switch while nothing is paused: the offer, until some of it has been used.
    public static func allowance(remainingSeconds: Double?, of whole: Double?) -> String {
        guard let remainingSeconds, let whole, remainingSeconds < whole else { return pauseOffer }
        let days = max(0, Int(remainingSeconds / 86_400))
        return days == 1 ? "1 day left this year" : "\(days) days left this year"
    }

    // MARK: Apple Health

    public static let maximumHeartRate = "Maximum heart rate"
    public static let maximumField = "Set a maximum in bpm"
    public static let maximumReset = "Use Health's figure instead"
    public static let restingHeartRate = "Resting heart rate"
    public static let restingField = "Set a resting rate in bpm"
    public static let restingReset = "Use Health's resting rate instead"
    public static let use = "Use"
    public static let waiting = "Waiting"
    public static let howWorkoutsEarn = "A workout recorded in Apple Health earns XP from its distance, power, heart rate or time, depending on the workout. Its page in your Log shows which."
    public static let howEffortIsMeasured = "When heart rate is used, effort is measured on heart-rate reserve, as Fitness measures its zones: how far each reading sits between your resting and maximum heart rate. Bands two to five match the Apple Fitness app's zones two to five."

    // MARK: Body weight

    public static let currentAverage = "Current average"
    public static let waitingForWeight = "Waiting for your recorded weight."
    public static let latestMeasurement = "Latest measurement"
    public static let noMeasurement = "No measurement used yet."
    public static let fromAppleHealth = "From Apple Health"
    public static let weighIns = "Weigh-ins from Health"
    public static let lastSynced = "Last synced"
    public static let weighInRule = "Weigh-ins recorded in Apple Health are sent automatically, the same way a manual entry is. Enter a weight below any time to add another reading for the day."
    public static let recordMeasurement = "Record a measurement"
    public static let weightField = "Weight (kg)"
    public static let weightExample = "e.g. 82.4"
    public static let measuredAt = "Measured at"
    public static let recordWeight = "Record weight"
    public static let weightRule = "Enter 40–250 kg. Recorded measurements help calculate workout XP."
    public static let typedIn = "Typed in"
    public static let weightRecorded = "Weight recorded."
    public static let waitingForConfirmation = "Waiting for confirmation"
    public static let retryKeeps = "Retry keeps this same measurement."
    public static let sendingReading = "Sending reading…"
    public static let retry = "Retry"
    public static let discard = "Discard pending attempt"
    public static let showingSaved = "Showing saved values."
    public static let updating = "Updating…"
    public static let unreachable = "Couldn't reach the server. Try again later."

    public static func weighInsWaiting(_ count: Int) -> String {
        "\(count) weigh-in\(count == 1 ? "" : "s") waiting to reach the server."
    }

    public static func discardExplained(on device: String) -> String {
        "This removes the retry on this \(device). It does not delete a recorded measurement."
    }

    // MARK: Notifications

    public static let applePermission = "Apple permission"
    public static let whyNotifications = "Get an alert when your workout rewards are ready."
    public static let enableNotifications = "Enable workout notifications"
    public static let openSystemSettings = "Open System Settings"
    public static let retryRegistration = "Retry device registration"
    public static let workoutAlerts = "Workout alerts"
    public static let saveNotifications = "Save notification preferences"
    public static let notificationsRule = "Choose which alerts you receive. Apple permissions and Focus still apply."
    public static let deliveredQuietly = "Apple is delivering notifications quietly. Open System Settings to allow prominent alerts."
    public static let deliveredForNow = "Apple granted temporary delivery. Open System Settings to review it."
    public static let notificationsDenied = "Notifications are denied. Ironroad will not ask again inside the app; change permission in System Settings."

    // MARK: Connection

    public static let paste = "Paste"
    public static let nothingToPaste = "There is nothing on the clipboard."
    public static let cancel = "Cancel"
    public static let productionWorld = "Ironroad"
    public static let testWorld = "Test world"
    public static let developerSettings = "Developer settings"
    public static let developerShown = "Developer settings are now in Connectors, under Apple account."
    public static let developerHidden = "Developer settings are hidden."
    public static let accessIncluded = "Access is included in this build."
    public static let saveConnection = "Save connection"
    public static let developerHint = "Choose a world, then save to connect. Keys are stored securely on this device."

    public static func accessDetails(isOpen: Bool) -> String { isOpen ? "Hide access details" : "Access details" }
}
