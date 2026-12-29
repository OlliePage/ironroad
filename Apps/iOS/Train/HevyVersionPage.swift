import IronroadCore
import SwiftUI

/// What the list last read says of the routine on the page: where it is kept,
/// and whether Hevy has a newer version of it.
struct RoutineShelf {
    /// Nil from a server that cannot move one.
    let folders: [RoutineFolder]?
    let folderID: Int?
    /// How many routines are in no folder.
    let loose: Int
    let isNewerInHevy: Bool

    init(_ home: TrainHomePayload?, _ document: RoutineDocument) {
        let card = home?.routines.first { $0.routineID == document.id || $0.routineID == document.sourceRoutineID }
        folders = home?.folders
        folderID = card?.folderID
        loose = home?.routines.count { $0.folderID == nil && $0.source != "starter" } ?? 0
        isNewerInHevy = card?.isNewerInHevy == true && document.isOwn
    }
}

/// "Newer in Hevy", on a routine's row.
struct NewerInHevy: View {
    var size: CGFloat = 16
    var gap: CGFloat = 5

    var body: some View {
        HStack(spacing: gap) {
            TrainTurn().stroke(lineWidth: size * 0.12).frame(width: size * 0.75, height: size * 0.75)
            IronroadStyle.wordsText(WorkoutLogCopy.newerInHevy, size: size)
        }
        .foregroundStyle(IronroadStyle.figure)
    }
}

/// An arrow most of the way round: there is something newer to read.
struct TrainTurn: Shape {
    func path(in rect: CGRect) -> Path {
        // The point stands out past the ring, so the ring is drawn inside.
        let centre = CGPoint(x: rect.midX, y: rect.midY), radius = min(rect.width, rect.height) / 2.4
        func point(_ degrees: Double, _ reach: Double) -> CGPoint {
            CGPoint(x: centre.x + radius * reach * cos(degrees * .pi / 180), y: centre.y + radius * reach * sin(degrees * .pi / 180))
        }
        return Path { path in
            path.move(to: point(20, 1))
            path.addArc(center: centre, radius: radius, startAngle: .degrees(20), endAngle: .degrees(310), clockwise: false)
            path.move(to: point(280, 1.45))
            path.addLine(to: point(314, 1))
            path.addLine(to: point(272, 0.5))
        }
    }
}

/// What a row says under its facts after an update: that it has just come in,
/// or that Hevy has changed one the player has changed too.
struct RoutineUpdateMark: View {
    let isNew: Bool
    let isNewer: Bool
    let size: CGFloat

    var body: some View {
        if isNew { IronroadStyle.wordsText(WorkoutLogCopy.newRow, size: size).foregroundStyle(IronroadStyle.figure) }
        if isNewer { NewerInHevy(size: size) }
    }
}

/// On a routine's page while Hevy's newer version waits for an answer.
struct NewerInHevyBand: View {
    let look: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            NewerInHevy(size: 21, gap: 9).frame(maxWidth: .infinity, alignment: .leading)
            Button(WorkoutLogCopy.look, action: look)
                .buttonStyle(TrainQuietButtonStyle(width: 76, height: 40, text: 20))
                .frame(width: 76)
                .accessibilityIdentifier("train.routine.newer")
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 8))
        .frame(minHeight: 56)
        .background {
            let shape = RoundedRectangle(cornerRadius: 10)
            shape.fill(Color(hex: 0x3A2F1A)).overlay { shape.strokeBorder(IronroadStyle.figure, lineWidth: 2) }
        }
    }
}

/// The name of a page that stands over a routine's own, with the routine's name under it.
struct RoutineSubheading: View {
    let caption: String
    let title: String
    let backIdentifier: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            RoutineBackButton(action: back, identifier: backIdentifier)
            VStack(alignment: .leading, spacing: 3) {
                Text(caption)
                    .font(IronroadStyle.gameFont(size: 15)).tracking(1.2)
                    .foregroundStyle(IronroadStyle.cream)
                IronroadStyle.wordsText(title, size: title.count > 48 ? 22 : 28)
                    .foregroundStyle(IronroadStyle.figure)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 50)
    }
}

/// What LOOK opens on a wide iPad, in the place of the card it was pressed on.
struct HevyVersionBesideList: View {
    let store: LiveWorkoutStore
    let place: TrainPlace

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8), close = { place.leaveLook(store) }
        Group {
            if let page = store.routines.page {
                HevyVersionPage(store: store.routines, page: page, margin: 14, close: close)
            } else {
                // Never read here, and it is on its way.
                VStack(spacing: 12) {
                    RoutineSubheading(caption: WorkoutLogCopy.hevysVersion, title: store.home?.routines.first { $0.routineID == place.lookedAtID }?.title ?? "",
                                      backIdentifier: "train.hevy.back", back: close)
                    ProgressView().tint(IronroadStyle.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 14)
            }
        }
        .padding(.top, 12)
        .background { TrainPalette.card.opacity(0.93) }
        .clipShape(shape)
        .overlay { shape.strokeBorder(TrainPalette.edge) }
        // Deleted on another device while it was open.
        .onChange(of: store.routines.page == nil) { _, isGone in if isGone { close() } }
    }
}

/// Hevy's newer version of a routine the player has changed too, to be taken or
/// left. Nothing on it can be changed, and nothing starts from it.
struct HevyVersionPage: View {
    let store: RoutineStore
    /// The player's own.
    let page: RoutineStore.Page
    let margin: CGFloat
    let close: () -> Void

    @State private var version: HevyVersionPayload?
    @State private var isAnswering = false

    var body: some View {
        VStack(spacing: 12) {
            RoutineSubheading(caption: WorkoutLogCopy.hevysVersion, title: version?.start.title ?? page.document.title,
                              backIdentifier: "train.hevy.back", back: close)
            if let version {
                shown(version, store.page(of: version))
            } else {
                ProgressView().tint(IronroadStyle.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
        .task { await read() }
        .containerIdentifier("train.hevy")
    }

    /// With no signal, or once none waits any more, it goes back to the routine.
    private func read() async {
        version = await store.readHevysVersion()
        if version == nil, !Task.isCancelled { close() }
    }

    private func answer(_ takes: Bool) {
        guard let version, !isAnswering else { return }
        isAnswering = true
        Task {
            switch await store.answerHevy(takes: takes, version: version) {
            case .done: close()
            case .changedAgain: await read()
            case .notDone: break
            }
            isAnswering = false
        }
    }

    @ViewBuilder
    private func shown(_ version: HevyVersionPayload, _ hevys: RoutineStore.Page) -> some View {
        let rows = WorkoutLogCopy.hevysVersion(hevys.document, mine: page.document)
        HStack(spacing: 10) {
            RoutineSize(page: hevys, size: 20)
            Spacer(minLength: 0)
            if hevys.plan.total >= 0.5 { CountingXP(xp: hevys.plan.total, isPartial: hevys.plan.isPartial, unit: " XP", size: 28) }
        }
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    // Those only the player has come after all of Hevy's.
                    let isMine = index >= hevys.document.exercises.count
                    self.row(RoutineExerciseFacts(exercise: row.exercise, page: isMine ? page : hevys), row.mark, isMine: isMine)
                }
            }
            .padding(.bottom, 8)
        }
        .scrollIndicators(.hidden)
        HStack(spacing: 10) {
            Button(WorkoutLogCopy.keepMine) { answer(false) }.accessibilityIdentifier("train.hevy.keep")
            Button(WorkoutLogCopy.useHevys) { answer(true) }.accessibilityIdentifier("train.hevy.use")
        }
        .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
        .disabled(isAnswering)
    }

    private func row(_ facts: RoutineExerciseFacts, _ mark: String?, isMine: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10), name = facts.name
        return HStack(spacing: 10) {
            TrainExerciseArt(templateID: facts.exercise.templateID).frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 2) {
                IronroadStyle.wordsText(name, size: name.count > 24 ? 20 : 23).foregroundStyle(IronroadStyle.cream)
                HStack(spacing: 8) {
                    if isMine {
                        IronroadStyle.wordsText(mark ?? "", size: 18).foregroundStyle(IronroadStyle.muted)
                    } else {
                        IronroadStyle.wordsText(WorkoutLogCopy.sets(facts.exercise.sets.count { !$0.set.isWarmUp }), size: 18)
                            .foregroundStyle(IronroadStyle.muted)
                        if let mark { IronroadStyle.wordsText(mark, size: 18).foregroundStyle(IronroadStyle.figure) }
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 13))
        .frame(minHeight: 76)
        .background(TrainPalette.card, in: shape)
        .overlay { shape.strokeBorder(mark != nil && !isMine ? IronroadStyle.figure : TrainPalette.edge) }
        .opacity(isMine ? 0.5 : 1)
    }
}
