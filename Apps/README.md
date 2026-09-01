# App previews

`FitnessXP.xcodeproj` contains two runnable SwiftUI targets:

- `FitnessXP` — the companion iPhone app. Its preview and reference simulator
  are configured for iPhone 17 Pro.
- `FitnessXPWatch` — the single-target watchOS app embedded in the iPhone app.

Open the project in Xcode 26 or later, choose either shared scheme, select a
matching simulator and press Run. Both screens currently use clearly labelled
preview data from `Apps/Shared/PreviewSkillState.swift`; no XP is persisted yet.

The checked-in project is generated from `project.yml` with XcodeGen 2.46.0.
You only need XcodeGen when changing project structure, not to open or run it.
