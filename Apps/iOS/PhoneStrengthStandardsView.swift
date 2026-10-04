import IronroadCore
import SwiftUI

/// Embedded beside the diaries; standards do not depend on the diary flag.
struct PhoneStrengthStandardsView: View {
    @ObservedObject var store: PhoneStrengthStandardsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let report = store.report, let readAt = store.refreshedAt {
                PhoneStrengthStandardsReportView(report: report, readAt: readAt)
            } else {
                Text("Strength standards").ironroadText(.title, size: 18).foregroundStyle(IronroadStyle.header)
                if !store.isConfigured {
                    Text("Connect to your server in Settings to see your strength standards.")
                        .ironroadText(.body).foregroundStyle(IronroadStyle.cream)
                } else if !store.isLoading, store.errorMessage == nil {
                    Text("Your standards will appear after the first read.")
                        .ironroadText(.body).foregroundStyle(IronroadStyle.muted)
                }
            }
            if store.isLoading {
                ProgressView("Reading strength standards…").tint(IronroadStyle.cream)
                    .ironroadText(.body).foregroundStyle(IronroadStyle.cream)
            }
            if let message = store.errorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    if store.report != nil {
                        Text("Showing the last successful read.").ironroadText(.body)
                    }
                    Text(message).ironroadText(.body)
                }.foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("strength-standards.error")
            }
            if store.isConfigured {
                Button(store.errorMessage == nil ? "Refresh standards" : "Try again") {
                    Task { await store.refresh() }
                }
                .ironroadText(.link)
                .foregroundStyle(IronroadStyle.figure)
                .frame(minHeight: 44)
                .disabled(store.isLoading)
                .accessibilityIdentifier("strength-standards.refresh")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("strength-standards")
        .task(id: store.configurationVersion) { await store.refresh() }
    }
}

/// The same report view is rendered by the native narrow/large-text checks.
struct PhoneStrengthStandardsReportView: View {
    let report: StrengthStandardsPayload
    let readAt: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Strength standards")
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(IronroadStyle.header)
            Text("\(report.awarded) of \(report.standards.count) confirmed")
                .ironroadText(.title, size: 18).foregroundStyle(IronroadStyle.cream)
            if report.achieved > report.awarded {
                Text("\(report.achieved - report.awarded) awaiting body-mass verification")
                    .ironroadText(.body).foregroundStyle(IronroadStyle.muted)
            }
            Text("Body-mass standards count qualifying barbell working sets; pull-ups must be strict and unweighted. The body-mass comparison uses an estimated one-rep max and your body mass on the day of the lift.")
                .ironroadText(.body).foregroundStyle(IronroadStyle.muted)
            ForEach(report.standards) { standard in
                PhoneStrengthStandardRow(standard: standard)
            }
            Text("Read \(readAt.formatted(date: .abbreviated, time: .shortened)). Your standards update when your recorded history changes.")
                .ironroadText(.body, size: 14).foregroundStyle(IronroadStyle.muted)
                .accessibilityIdentifier("strength-standards.read-date")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PhoneStrengthStandardRow: View {
    let standard: StrengthStandardPayload
    private var presentation: PhoneStrengthStandardPresentation { .init(standard) }
    private var confirmed: Bool { presentation.status == .confirmed }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(standard.title).ironroadText(.title, size: 18).foregroundStyle(IronroadStyle.cream)
            Text(standard.requirement).ironroadText(.body).foregroundStyle(IronroadStyle.figure)
            // The diaries' own pixel tick marks a confirmed standard (audit F44).
            HStack(spacing: 6) {
                if confirmed { PixelSpriteView(sprite: .tick, scale: 2) }
                Text(presentation.statusText)
                    .ironroadText(.body)
                    .foregroundStyle(confirmed ? IronroadStyle.progress : IronroadStyle.cream)
            }
            PhoneStrengthStandardProgressBar(fraction: presentation.progressFraction, confirmed: confirmed)
            Text("\(presentation.progressFraction.formatted(.percent.precision(.fractionLength(0)))) of requirement")
                .ironroadText(.body, size: 14).foregroundStyle(IronroadStyle.cream)
            if let achievedAt = standard.achievedAt {
                Text("First met \(achievedAt.formatted(date: .abbreviated, time: .omitted))")
                    .ironroadText(.body, size: 14).foregroundStyle(IronroadStyle.cream)
            }
            if presentation.status == .needsVerification {
                Text("The body-mass reading for the qualifying lift could not be verified. This standard is not confirmed.")
                    .ironroadText(.body).foregroundStyle(IronroadStyle.cream)
            }
            if let best = standard.bestLift {
                evidence(best)
            } else {
                Text(presentation.requiresBodyMass
                    ? "This standard needs an eligible working set and a body-mass reading for that date."
                    : "This standard needs an eligible unweighted pull-up set.")
                    .ironroadText(.body).foregroundStyle(IronroadStyle.cream)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.phoneTile)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(IronroadStyle.phoneBronze.opacity(0.45)))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("strength-standard.\(standard.id)")
    }

    private func evidence(_ lift: StrengthStandardLiftPayload) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Best assessed lift: \(lift.title)").ironroadText(.body, size: 15)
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
        .ironroadText(.body, size: 14)
        .foregroundStyle(IronroadStyle.cream)
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

/// Pure SwiftUI geometry, matching the adjacent diaries' determinate bars.
/// The text immediately above/below carries the percentage.
private struct PhoneStrengthStandardProgressBar: View {
    let fraction: Double
    let confirmed: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).fill(IronroadStyle.diaryBarEmpty)
                RoundedRectangle(cornerRadius: 2)
                    .fill(confirmed ? IronroadStyle.progress : IronroadStyle.lagging)
                    .frame(width: geometry.size.width * fraction)
            }
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(IronroadStyle.diaryBarEmptyBorder, lineWidth: 0.75))
        }
        .frame(height: 7)
    }
}
