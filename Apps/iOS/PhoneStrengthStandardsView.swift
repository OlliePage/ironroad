import IronroadCore
import SwiftUI

/// The Achievements list's way in to the strength standards (audit 3 Oct
/// 2026, F47): one compact stone row beside the diaries, in their own style
/// (`DiaryListRowView`) — the name, "confirmed/total" and one bar segment
/// per standard. Tapping it opens `PhoneStrengthStandardsView` inside the
/// panel. It owns the read, so the count is current before it is opened.
/// Standards do not depend on the diary flag.
struct PhoneStrengthStandardsEntryRow: View {
    @ObservedObject var store: PhoneStrengthStandardsStore
    let open: () -> Void

    private var countText: String {
        guard let report = store.report else { return "" }
        return "\(report.awarded)/\(report.standards.count)"
    }

    private var statusText: String? {
        guard store.report == nil else { return nil }
        if !store.isConfigured { return "Connect in Settings to see them." }
        if store.isLoading { return "Reading…" }
        return store.errorMessage == nil ? nil : "Could not be read. Tap to try again."
    }

    private var accessibilityText: String {
        if let report = store.report {
            return "Strength standards, \(report.awarded) of \(report.standards.count) confirmed"
        }
        return ["Strength standards", statusText].compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    PixelSpriteView(sprite: .barbell, scale: 1)
                        .frame(width: 22)
                    Text("Strength standards")
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(countText)
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.figure)
                }
                if let report = store.report {
                    PhoneStrengthStandardsBar(standards: report.standards)
                } else if let statusText {
                    Text(statusText)
                        .font(IronroadStyle.gameFont(size: 12))
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IronroadStyle.phoneTile)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens the strength standards")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("strength-standards.entry")
        .task(id: store.configurationVersion) { await store.refresh() }
    }
}

/// The diaries' segmented bar with one segment per standard: green once
/// confirmed, orange in proportion to the best assessed lift, dark when
/// there is none. Hidden from VoiceOver; the row speaks the count.
struct PhoneStrengthStandardsBar: View {
    let standards: [StrengthStandardPayload]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(standards) { standard in
                let presentation = PhoneStrengthStandardPresentation(standard)
                PhoneStrengthStandardMeter(
                    fraction: presentation.progressFraction,
                    confirmed: presentation.status == .confirmed
                )
            }
        }
        .frame(height: 7)
        .accessibilityHidden(true)
    }
}

/// The standards themselves, opened inside the panel (`InFrameDetail`) from
/// the Achievements list. Pixel rows in the diary-visit style, game face
/// throughout.
///
/// Data contract: each row reads only the server's `StrengthStandardPayload`
/// and `PhoneStrengthStandardPresentation` (status, its words, progress and
/// the no-lift line), so copy that explains an excluded set can replace
/// those words without touching this layout.
struct PhoneStrengthStandardsView: View {
    @ObservedObject var store: PhoneStrengthStandardsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let report = store.report, let readAt = store.refreshedAt {
                PhoneStrengthStandardsReportView(report: report, readAt: readAt)
            } else if !store.isConfigured {
                StrengthStandardsLine("Connect to your server in Settings to see your strength standards.",
                                      colour: IronroadStyle.cream)
            } else if !store.isLoading, store.errorMessage == nil {
                StrengthStandardsLine("Your standards will appear after the first read.")
            }
            if store.isLoading {
                StrengthStandardsLine("Reading strength standards…", colour: IronroadStyle.cream)
            }
            if let message = store.errorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    if store.report != nil {
                        StrengthStandardsLine("Showing the last successful read.", colour: IronroadStyle.figure)
                    }
                    StrengthStandardsLine(message, colour: IronroadStyle.cream)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("strength-standards.error")
            }
            if store.isConfigured {
                Button { Task { await store.refresh() } } label: {
                    Text(store.errorMessage == nil ? "Refresh standards" : "Try again")
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.figure)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { StoneBevel(fill: CelebrationPalette.stone) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.isLoading)
                .opacity(store.isLoading ? 0.5 : 1)
                .accessibilityIdentifier("strength-standards.refresh")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("strength-standards")
        .task(id: store.configurationVersion) {
            // The entry row has usually read already; read again only when
            // there is nothing to show.
            if store.report == nil { await store.refresh() }
        }
    }
}

/// The same report view is rendered by the native narrow/large-text checks.
struct PhoneStrengthStandardsReportView: View {
    let report: StrengthStandardsPayload
    let readAt: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(report.awarded) of \(report.standards.count) confirmed")
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.figure)
                    .accessibilityAddTraits(.isHeader)
                PhoneStrengthStandardsBar(standards: report.standards)
                if report.achieved > report.awarded {
                    StrengthStandardsLine("\(report.achieved - report.awarded) awaiting body-mass verification",
                                          colour: IronroadStyle.lagging)
                }
            }
            StrengthStandardsLine("Body-mass standards count qualifying barbell working sets; pull-ups must be strict and unweighted. The body-mass comparison uses an estimated one-rep max and your body mass on the day of the lift.")
            ForEach(report.standards) { standard in
                PhoneStrengthStandardRow(standard: standard)
            }
            StrengthStandardsLine("Read \(readAt.formatted(date: .abbreviated, time: .shortened)). Your standards update when your recorded history changes.", size: 12)
                .accessibilityIdentifier("strength-standards.read-date")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One standard as a diary-visit checklist row: the crest, the standard and
/// its requirement, a tick box that fills once it is confirmed, then the
/// meter and what the best assessed lift was.
private struct PhoneStrengthStandardRow: View {
    let standard: StrengthStandardPayload
    private var presentation: PhoneStrengthStandardPresentation { .init(standard) }
    private var confirmed: Bool { presentation.status == .confirmed }

    /// What the row says when there is no assessed lift yet.
    private var noLiftText: String {
        presentation.requiresBodyMass
            ? "This standard needs an eligible working set and a body-mass reading for that date."
            : "This standard needs an eligible unweighted pull-up set."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 9) {
                DiaryCrestView(glyph: standard.id == "pull-up" ? .shield : .barbell, gold: confirmed, scale: 1)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(standard.title)
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(standard.requirement) · \(presentation.statusText)")
                        .font(IronroadStyle.gameFont(size: 12))
                        .foregroundStyle(confirmed ? IronroadStyle.progress : IronroadStyle.header)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                StrengthStandardTickBox(done: confirmed)
            }
            PhoneStrengthStandardMeter(fraction: presentation.progressFraction, confirmed: confirmed)
                .frame(height: 7)
                .accessibilityHidden(true)
            progressLine
            if presentation.status == .needsVerification {
                StrengthStandardsLine("The body-mass reading for the qualifying lift could not be verified. This standard is not confirmed.",
                                      colour: IronroadStyle.lagging, size: 12)
            }
            if let best = standard.bestLift {
                evidence(best)
            } else {
                StrengthStandardsLine(noLiftText, colour: IronroadStyle.cream, size: 12)
            }
            // Sets of this movement on other equipment, and why they did
            // not count (audit F48).
            if let exclusion = presentation.exclusionText {
                StrengthStandardsLine(exclusion, colour: IronroadStyle.cream, size: 12)
                    .accessibilityIdentifier("strength-standard.\(standard.id).exclusion")
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(presentation.status == .needsVerification ? CelebrationPalette.rowCurrent : CelebrationPalette.row)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(
            presentation.status == .needsVerification ? IronroadStyle.lagging : CelebrationPalette.rowBorder,
            lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("strength-standard.\(standard.id)")
    }

    /// "40% of requirement · First met 3 Oct 2026": the share in muted
    /// text, the date (once met) in gold, as the diary visit's progress line.
    private var progressLine: some View {
        let share = Text("\(presentation.progressFraction.formatted(.percent.precision(.fractionLength(0)))) of requirement")
            .foregroundColor(IronroadStyle.muted)
        let line = standard.achievedAt.map { achievedAt in
            share + Text(" · First met \(achievedAt.formatted(date: .abbreviated, time: .omitted))")
                .foregroundColor(IronroadStyle.figure)
        } ?? share
        return line
            .font(IronroadStyle.gameFont(size: 12))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func evidence(_ lift: StrengthStandardLiftPayload) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Best assessed lift: \(lift.title)")
                .foregroundStyle(IronroadStyle.cream)
            Group {
                Text("\(lift.occurredAt.formatted(date: .abbreviated, time: .omitted)) · \(number(lift.repetitions)) repetitions")
                if let weight = lift.weightKilograms, weight > 0 {
                    Text("Load: \(number(weight)) kg")
                }
                if let maximum = lift.estimatedOneRepMaxKilograms {
                    Text("Estimated one-rep max: \(number(maximum)) kg")
                }
                if let mass = lift.bodyMassKilograms {
                    Text("Body mass for this lift: \(number(mass)) kg")
                }
            }
            .foregroundStyle(IronroadStyle.muted)
        }
        .font(IronroadStyle.gameFont(size: 12))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

/// A line of standards copy in the game face; muted unless told otherwise.
private struct StrengthStandardsLine: View {
    let text: String
    let colour: Color
    let size: CGFloat

    init(_ text: String, colour: Color = IronroadStyle.muted, size: CGFloat = 13) {
        self.text = text
        self.colour = colour
        self.size = size
    }

    var body: some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(colour)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The diary visit's tick box: a sunken 24 pt box with a bronze border that
/// fills green with the pixel tick once the standard is confirmed.
private struct StrengthStandardTickBox: View {
    let done: Bool

    var body: some View {
        ZStack {
            Rectangle().fill(done ? CelebrationPalette.green : CelebrationPalette.box)
            Rectangle().strokeBorder(done ? CelebrationPalette.boxDoneBorder : CelebrationPalette.bronze, lineWidth: 2)
            if !done { Rectangle().strokeBorder(Color.black, lineWidth: 1).padding(2) }
            if done { PixelSpriteView(sprite: .tick, scale: 2) }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// One determinate segment, matching the adjacent diaries' bars. The text
/// beside it carries the percentage for VoiceOver.
private struct PhoneStrengthStandardMeter: View {
    let fraction: Double
    let confirmed: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(confirmed ? IronroadStyle.progress : IronroadStyle.diaryBarEmpty)
                if !confirmed {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(IronroadStyle.lagging)
                        .frame(width: max(0, geometry.size.width * fraction))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(IronroadStyle.diaryBarEmptyBorder, lineWidth: 0.75))
        }
    }
}
