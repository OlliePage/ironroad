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
                Text("Strength standards").font(.headline).foregroundStyle(IronroadStyle.header)
                    .accessibilityAddTraits(.isHeader)
                if !store.isConfigured {
                    Text("Connect to your server in Settings to see your strength standards.")
                        .foregroundStyle(IronroadStyle.cream)
                } else if !store.isLoading, store.errorMessage == nil {
                    Text("Your standards will appear after the first read.")
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            if store.isLoading {
                ProgressView("Reading strength standards…").tint(IronroadStyle.cream)
                    .foregroundStyle(IronroadStyle.cream)
            }
            if let message = store.errorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    if store.report != nil {
                        Text("Showing the last successful read.").font(.subheadline.bold())
                    }
                    Text(message).font(.subheadline)
                }.foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("strength-standards.error")
            }
            if store.isConfigured {
                Button(store.errorMessage == nil ? "Refresh standards" : "Try again") {
                    Task { await store.refresh() }
                }
                .font(.subheadline.bold())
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
                .accessibilityAddTraits(.isHeader)
            Text("\(report.awarded) of \(report.standards.count) confirmed")
                .font(.headline).foregroundStyle(IronroadStyle.cream)
            if report.achieved > report.awarded {
                Text("\(report.achieved - report.awarded) awaiting body-mass verification")
                    .font(.subheadline).foregroundStyle(IronroadStyle.muted)
            }
            Text("Body-mass standards count qualifying barbell working sets; pull-ups must be strict and unweighted. The body-mass comparison uses an estimated one-rep max and your body mass on the day of the lift.")
                .font(.subheadline).foregroundStyle(IronroadStyle.muted)
            ForEach(report.standards) { standard in
                PhoneStrengthStandardRow(standard: standard)
            }
            Text("Read \(readAt.formatted(date: .abbreviated, time: .shortened)). Your standards update when your recorded history changes.")
                .font(.caption).foregroundStyle(IronroadStyle.muted)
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
            Text(standard.title).font(.headline).foregroundStyle(IronroadStyle.cream)
            Text(standard.requirement).font(.subheadline).foregroundStyle(IronroadStyle.figure)
            Label(presentation.statusText, systemImage: confirmed ? "checkmark.seal.fill" : "circle")
                .font(.subheadline.bold())
                .foregroundStyle(confirmed ? IronroadStyle.progress : IronroadStyle.cream)
            PhoneStrengthStandardProgressBar(fraction: presentation.progressFraction, confirmed: confirmed)
            Text("\(presentation.progressFraction.formatted(.percent.precision(.fractionLength(0)))) of requirement")
                .font(.caption).foregroundStyle(IronroadStyle.cream)
            if let achievedAt = standard.achievedAt {
                Text("First met \(achievedAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(IronroadStyle.cream)
            }
            if presentation.status == .needsVerification {
                Text("The body-mass reading for the qualifying lift could not be verified. This standard is not confirmed.")
                    .font(.subheadline).foregroundStyle(IronroadStyle.cream)
            }
            if let best = standard.bestLift {
                evidence(best)
            } else {
                Text(presentation.requiresBodyMass
                    ? "This standard needs an eligible working set and a body-mass reading for that date."
                    : "This standard needs an eligible unweighted pull-up set.")
                    .font(.subheadline).foregroundStyle(IronroadStyle.cream)
            }
            if let exclusion = presentation.exclusionText {
                Text(exclusion)
                    .font(.subheadline).foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("strength-standard.\(standard.id).exclusion")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.phoneTile)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(IronroadStyle.phoneBronze.opacity(0.45)))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("strength-standard.\(standard.id)")
    }

    private func evidence(_ lift: StrengthStandardLiftPayload) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Best assessed lift: \(lift.title)").font(.subheadline.bold())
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
        .font(.caption)
        .foregroundStyle(IronroadStyle.cream)
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

/// Pure SwiftUI geometry, matching the adjacent diaries' determinate bars.
/// The text immediately above/below carries the percentage for VoiceOver.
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
        .accessibilityHidden(true)
    }
}
