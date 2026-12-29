import IronroadCore

/// What Settings says, kept once so the iPhone's rows and the iPad's panes say the same.
public enum SettingsCopy {
    public static let bodyWeightDetail = "Measurements used for your training"
    /// Until there is a name to show there instead.
    public static let nameDetail = "What everybody who plays sees"
    public static let workoutsDetail = "Ironroad, Apple Health and Hevy"
    public static let mindfulnessDetail = "Apple Health & Prayer XP"
    public static let notificationsDetail = "Choose your workout alerts"
    public static let diagnosticsDetail = "Sync status & last update"
    public static let sendTrialRecord = "Send trial record"
    public static let vibrationTitle = "Vibration"
    public static let vibrationOn = "Feel the hammer, rewards and passing ghosts"
    public static let vibrationOff = "The app never vibrates"
    public static let welcomeTitle = "See the welcome"
    public static let welcomeDetail = "What the game is about"
    public static let nothingReleased = "Nothing recorded yet"
    public static let reviewHealthAccess = "Review Apple Health access"
    /// The font's own terms ask for its maker's name beside its own (`app/sources/Shared/Fonts/README.md`).
    public static let fontCredit = "Font: RuneScape UF by nayfan, CC BY-ND 3.0"

    public static func connectionDetail(canRead: Bool, canWrite: Bool) -> String {
        canRead ? (canWrite ? "Connected" : "Read access ready") : "Not connected"
    }

    // MARK: Sleep recovery

    public static func sleepDetail(isOn: Bool) -> String {
        isOn ? "Apple Health & Energy" : "When off, Iron Road counts a standard 8-hour night each morning."
    }
    public static let aboutSleep = "About sleep recovery"
    public static let sleepRestores = "Sleep restores Energy. It does not award skill XP."

    // MARK: Mindfulness

    public static let today = "Today"
    public static let lastRecorded = "Last recorded"
    public static let asleepNotCredited = "Minutes asleep are not credited"
    public static let howPrayerCounts = "How Prayer XP is counted"
    public static let prayerRule = "The first 60 minutes a day count in full, the next 30 at half, nothing beyond 90. The server applies your Prayer level's multiplier."

    // MARK: Fading speed

    public static let chooseFadingSpeed = "Choose how fast skills atrophy"
    public static let fadingHeading = "ATROPHY SPEED"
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

    public static func fadingDetail(_ speed: SkillDecay.Speed?) -> String {
        speed.map { "\(fadingName($0)): \(fadingRule($0).lowercased())" } ?? chooseFadingSpeed
    }

    public static func noTraining(_ skill: Skill) -> String { "\(skill.displayName) with no training" }

    // MARK: Pause decay

    public static let allowanceUnknown = "Allowance not yet confirmed"
    public static let aboutDecay = "About atrophy pauses"
    public static let decayRule = "Pausing stops every skill's atrophy clock, for injury, illness or a planned deload. Four weeks a year. Workouts and rewards continue."
    public static let lastKnownPause = "Showing the last known pause. Connect to confirm its status."

    public static func allowance(remainingSeconds: Double) -> String {
        let days = max(0, Int(remainingSeconds / 86_400))
        return days == 1 ? "1 day left this year" : "\(days) days left this year"
    }

    // MARK: Every workout counts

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
    public static let developerShown = "Developer settings are now in Connection."
    public static let developerHidden = "Developer settings are hidden."
    public static let accessIncluded = "Access is included in this build."
    public static let saveConnection = "Save connection"
    public static let developerHint = "Choose a world, then save to connect. Keys are stored securely on this device."

    public static func accessDetails(isOpen: Bool) -> String { isOpen ? "Hide access details" : "Access details" }
}
