import IronroadCore
import SwiftUI

/// Where a routine is kept: one of the folders, none, or a new one.
struct RoutineFolderPicker: View {
    let store: RoutineStore
    let title: String
    let shelf: RoutineShelf
    let margin: CGFloat
    let close: () -> Void

    @State private var isNaming = false
    @State private var isMoving = false

    var body: some View {
        VStack(spacing: 12) {
            RoutineSubheading(caption: WorkoutLogCopy.moveToFolder.uppercased(), title: title, backIdentifier: "train.folder.back", back: close)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(shelf.folders ?? []) { folder in
                        row(folder.title, count: folder.count, isHere: folder.folderID == shelf.folderID) { move(.folder(folder.folderID)) }
                            .accessibilityIdentifier("train.folder.\(folder.folderID)")
                    }
                    row(WorkoutLogCopy.noFolder, count: shelf.loose, isHere: shelf.folderID == nil) { move(.none) }
                        .accessibilityIdentifier("train.folder.none")
                    if isNaming { NewFolderField { move(.new($0)) } } else {
                        Button { isNaming = true } label: { NewFolderRow().frame(height: 60).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("train.folder.new")
                    }
                }
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .disabled(isMoving)
        }
        .padding(.horizontal, margin)
        .containerIdentifier("train.folders")
    }

    private func move(_ place: RoutineMoveRequest.Place) {
        guard !isMoving else { return }
        isMoving = true
        Task {
            // It says why when it could not, and the folders stay to try again.
            if await store.move(to: place) { close() }
            isMoving = false
        }
    }

    private func row(_ title: String, count: Int, isHere: Bool, press: @escaping () -> Void) -> some View {
        Button { isHere ? close() : press() } label: { RoutineFolderRow(title: title, count: count, isLit: isHere, isTicked: isHere).contentShape(Rectangle()) }
            .buttonStyle(.plain)
    }
}

/// A folder and how many routines it holds.
struct RoutineFolderRow: View {
    let title: String
    let count: Int?
    let isLit: Bool
    var isTicked = false
    /// Off over the list, where every folder has the same height.
    var isTall = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        HStack(spacing: 12) {
            TrainFolder().stroke(Color(hex: 0xC8A060), lineWidth: 2.5).frame(width: 24, height: 18)
            IronroadStyle.wordsText(title, size: 23)
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: isTall)
                .lineLimit(isTall ? nil : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let count {
                Text(XPForecastFolderFolding.summary(routineCount: count, tickedCount: 0))
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize()
            }
            if isTicked { TrainCheck().stroke(IronroadStyle.figure, lineWidth: 3.5).frame(width: 15, height: 11) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isTall ? 8 : 0)
        .frame(minHeight: isTall ? 60 : 0, maxHeight: isTall ? nil : .infinity)
        .background(isLit ? Color(hex: 0x3A2F1A) : TrainPalette.card, in: shape)
        .overlay { shape.strokeBorder(isLit ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isLit ? 2 : 1) }
    }
}

/// "+ New folder".
struct NewFolderRow: View {
    var isLit = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        HStack(spacing: 12) {
            TrainPlus().stroke(IronroadStyle.figure, lineWidth: 3).frame(width: 13, height: 13)
            Text(WorkoutLogCopy.newFolder).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.cream)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isLit ? Color(hex: 0x3A2F1A) : .clear, in: shape)
        .overlay { shape.strokeBorder(isLit ? IronroadStyle.figure : TrainPalette.quietEdge, style: StrokeStyle(lineWidth: 2, dash: isLit ? [] : [7, 5])) }
    }
}

/// The name of a new folder, and the button that puts the routine in it.
struct NewFolderField: View {
    let move: (String) -> Void

    @State private var name = ""
    @FocusState private var isTyping: Bool

    private var typed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(spacing: 10) {
            TextField("", text: $name, prompt: Text(WorkoutLogCopy.nameTheFolder).foregroundStyle(IronroadStyle.muted))
                .font(IronroadStyle.gameFont(size: 23))
                .foregroundStyle(IronroadStyle.cream)
                .tint(IronroadStyle.figure)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isTyping)
                .onSubmit { if !typed.isEmpty { move(typed) } }
                .onChange(of: name) { _, text in name = String(text.prefix(RoutineDocument.titleLength.upperBound)) }
                .frame(minHeight: 46)
                .accessibilityIdentifier("train.folder.name")
            Button(WorkoutLogCopy.moveIn) { move(typed) }
                .buttonStyle(TrainStartButtonStyle(height: 46, text: 21))
                .frame(width: 92)
                .disabled(typed.isEmpty)
                .opacity(typed.isEmpty ? 0.45 : 1)
                .accessibilityIdentifier("train.folder.move")
        }
        .padding(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 6))
        .background {
            let shape = RoundedRectangle(cornerRadius: 10)
            shape.fill(Color(hex: 0x3A2F1A)).overlay { shape.strokeBorder(IronroadStyle.figure, lineWidth: 2) }
        }
        .onAppear { isTyping = true }
    }
}

private struct TrainFolder: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for (index, point) in [(0, 0), (0.38, 0), (0.5, 0.2), (1, 0.2), (1, 1), (0, 1)].enumerated() {
                let place = CGPoint(x: rect.minX + rect.width * point.0, y: rect.minY + rect.height * point.1)
                if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
            }
            path.closeSubpath()
        }
    }
}
