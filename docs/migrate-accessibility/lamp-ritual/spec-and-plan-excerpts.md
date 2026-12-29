# Accessibility text removed from the lamp ritual spec and plans (4 October 2026)

Unified diffs (zero context) of each document as edited. Lines starting with - are the removed accessibility text; lines starting with + are the neutral replacements. Spec decision 7 was not deleted: it was marked withdrawn and its text kept in place.

## docs/superpowers/specs/2026-10-03-lamp-ritual-design.md

```diff
@@ -22 +22 @@ These were agreed with the owner on 3 October 2026.
-7. **There is an accessible alternative to holding.** An accessible Rub action shows the same preview and asks for one ordinary confirmation. It uses the same coordinator and safety path as the hold. A timed gesture is never the only way to spend.
+7. **[Withdrawn by the 4 October 2026 rule: Ironroad carries no accessibility work. The text below is kept for the separate VoiceOver app; see `migrate_accessibility/lamp-ritual/`.] There is an accessible alternative to holding.** An accessible Rub action shows the same preview and asks for one ordinary confirmation. It uses the same coordinator and safety path as the hold. A timed gesture is never the only way to spend.
@@ -48 +48 @@ The concept renders in [`design/concepts/items/2026-10-03-lamp-ritual/`](../../..
-- **W1, choose.** Tap a lamp in the Watch inventory. One large skill card shows the predicted XP and its progress bar. The Digital Crown, or accessible previous and next actions, moves between skills, with level-up skills first.
+- **W1, choose.** Tap a lamp in the Watch inventory. One large skill card shows the predicted XP and its progress bar. The Digital Crown moves between skills, with level-up skills first.
@@ -81 +80,0 @@ Acceptance follows section 7 of the handover document. The checks that matter mo
-- **Accessibility.** The accessible Rub alternative and Reduce Motion both work.
```

## docs/superpowers/plans/2026-10-03-lamp-ritual-phone.md

```diff
@@ -50 +49,0 @@ cd $W && TEST_RUNNER_IRONROAD_LAMP_RECOVERY_TEST_ROOT=$S/lamp-fixtures xcodebuil
-- An accessible Rub action with one confirmation exists alongside the hold, on the same spend path.
@@ -292 +290,0 @@ public enum LampRitualCopy {
-    public static let accessibleRub = "Rub"
@@ -297 +295 @@ public enum LampRitualCopy {
-                                    accessibleRub, watchPhoneAway, watchPhoneAwayDetail]
+                                    watchPhoneAway, watchPhoneAwayDetail]
@@ -915 +913 @@ git commit -m "Add the lamp ritual flow reducer" -m "Co-Authored-By: Claude Opus
-The accessible Rub and the long-press gesture's own completion both need a latch that does not depend on the gate's clock. The gesture can report completion a few milliseconds before `systemUptime` reaches 1.0, and the accessible path has no hold at all. Add this to `Apps/Shared/Orchestration/LampHoldGate.swift`, with tests in `LampHoldGateTests`:
+The long-press gesture's own completion needs a latch that does not depend on the gate's clock. The gesture can report completion a few milliseconds before `systemUptime` reaches 1.0. Add this to `Apps/Shared/Orchestration/LampHoldGate.swift`, with tests in `LampHoldGateTests`:
@@ -918,3 +916,2 @@ The accessible Rub and the long-press gesture's own completion both need a latch
-    /// Submission without a timed hold: the accessible Rub after its
-    /// confirmation dialog, or the gesture system reporting a completed long
-    /// press. Latches like `shouldSubmit`, so whichever path comes first wins.
+    /// Submission without a timed hold: the gesture system reporting a completed
+    /// long press. Latches like `shouldSubmit`, so whichever path comes first wins.
@@ -1109 +1105,0 @@ struct PhoneLampRitualBarView: View {
-        .accessibilityHidden(true)
@@ -1150,3 +1145,0 @@ struct PhoneLampRitualTile: View {
-        .accessibilityLabel("\(option.skill.displayName), level \(option.level.map(String.init) ?? "unknown")")
-        .accessibilityValue(option.preview.map { LampRitualCopy.gain($0.xp) + ($0.levelAfter > $0.levelBefore ? ", reaches level \($0.levelAfter)" : "") } ?? option.detail)
-        .accessibilityAddTraits(isSelected ? .isSelected : [])
@@ -1173 +1165,0 @@ struct PhoneLampHoldButton: View {
-    @State private var confirmsAccessibly = false
@@ -1216,11 +1207,0 @@ struct PhoneLampHoldButton: View {
-        .accessibilityElement()
-        .accessibilityLabel(LampRitualCopy.holdToRub)
-        .accessibilityHint("Rubs \(quantity == 1 ? "one lamp" : "\(quantity) lamps") on \(skillName)")
-        .accessibilityAddTraits(.isButton)
-        .accessibilityAction { confirmsAccessibly = true }
-        .accessibilityAction(named: LampRitualCopy.accessibleRub) { confirmsAccessibly = true }
-        .confirmationDialog("\(LampRitualCopy.accessibleRub) \(quantity == 1 ? "one lamp" : "\(quantity) lamps") on \(skillName)?",
-                            isPresented: $confirmsAccessibly, titleVisibility: .visible) {
-            Button(LampRitualCopy.accessibleRub) { if gate.confirm() { finish() } }
-            Button("Cancel", role: .cancel) {}
-        }
@@ -1289 +1269,0 @@ struct PhoneLampRitualScreen: View {
-    @Environment(\.accessibilityReduceMotion) private var reduceMotion
@@ -1326 +1305,0 @@ struct PhoneLampRitualScreen: View {
-        .accessibilityElement(children: .contain)
@@ -1408 +1386,0 @@ struct PhoneLampRitualScreen: View {
-        .accessibilityAddTraits(selected ? .isSelected : [])
@@ -1490 +1468 @@ git commit -m "Replace the lamp sheet with the ritual chooser and hold to rub" -
-- Create: `Apps/iOS/LampRitual/PhoneLampRitualReveal.swift`, with `PhoneLampRitualLight` (rays, motes, static Reduce Motion glow) and `PhoneLampRitualReveal`.
+- Create: `Apps/iOS/LampRitual/PhoneLampRitualReveal.swift`, with `PhoneLampRitualLight` (rays and motes) and `PhoneLampRitualReveal`.
@@ -1537,2 +1515 @@ import SwiftUI
-/// reveal. Reduce Motion gets a separate static glow, not a frozen frame of
-/// the animated one.
+/// reveal.
@@ -1540,2 +1516,0 @@ struct PhoneLampRitualLight: View {
-    let reduceMotion: Bool
-
@@ -1543,31 +1518,25 @@ struct PhoneLampRitualLight: View {
-        if reduceMotion {
-            RadialGradient(colors: [Color(red: 1, green: 0.96, blue: 0.84), Color(red: 1, green: 0.84, blue: 0.42),
-                                    Color(red: 0.69, green: 0.42, blue: 0.11), .clear],
-                           center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: 520)
-        } else {
-            TimelineView(.animation) { context in
-                let t = context.date.timeIntervalSinceReferenceDate
-                Canvas { canvas, size in
-                    let source = CGPoint(x: size.width / 2, y: size.height * 0.29)
-                    let target = CGPoint(x: size.width / 2, y: size.height * 0.78)
-                    canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
-                        Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.84), Color(red: 1, green: 0.84, blue: 0.42),
-                                          Color(red: 0.69, green: 0.42, blue: 0.11).opacity(0.8), .clear]),
-                        center: source, startRadius: 0, endRadius: size.height * 0.6))
-                    for ray in 0..<14 {
-                        let angle = Double(ray) / 14 * 2 * .pi + t * 0.15
-                        var path = Path()
-                        path.move(to: source)
-                        path.addLine(to: CGPoint(x: source.x + cos(angle - 0.05) * 700, y: source.y + sin(angle - 0.05) * 700))
-                        path.addLine(to: CGPoint(x: source.x + cos(angle + 0.05) * 700, y: source.y + sin(angle + 0.05) * 700))
-                        canvas.fill(path, with: .color(Color(red: 1, green: 0.96, blue: 0.84).opacity(0.12)))
-                    }
-                    for mote in 0..<24 {
-                        let phase = (t * 0.45 + Double(mote) / 24).truncatingRemainder(dividingBy: 1)
-                        let sway = sin(Double(mote) * 1.7 + t) * 30 * (1 - phase)
-                        let point = CGPoint(x: source.x + (target.x - source.x) * phase + sway,
-                                            y: source.y + (target.y - source.y) * phase)
-                        let radius = 4 * (1 - phase * 0.6)
-                        canvas.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
-                                    with: .color(Color(red: 1, green: 0.97, blue: 0.86).opacity(1 - phase * 0.7)))
-                    }
+        TimelineView(.animation) { context in
+            let t = context.date.timeIntervalSinceReferenceDate
+            Canvas { canvas, size in
+                let source = CGPoint(x: size.width / 2, y: size.height * 0.29)
+                let target = CGPoint(x: size.width / 2, y: size.height * 0.78)
+                canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
+                    Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.84), Color(red: 1, green: 0.84, blue: 0.42),
+                                      Color(red: 0.69, green: 0.42, blue: 0.11).opacity(0.8), .clear]),
+                    center: source, startRadius: 0, endRadius: size.height * 0.6))
+                for ray in 0..<14 {
+                    let angle = Double(ray) / 14 * 2 * .pi + t * 0.15
+                    var path = Path()
+                    path.move(to: source)
+                    path.addLine(to: CGPoint(x: source.x + cos(angle - 0.05) * 700, y: source.y + sin(angle - 0.05) * 700))
+                    path.addLine(to: CGPoint(x: source.x + cos(angle + 0.05) * 700, y: source.y + sin(angle + 0.05) * 700))
+                    canvas.fill(path, with: .color(Color(red: 1, green: 0.96, blue: 0.84).opacity(0.12)))
+                }
+                for mote in 0..<24 {
+                    let phase = (t * 0.45 + Double(mote) / 24).truncatingRemainder(dividingBy: 1)
+                    let sway = sin(Double(mote) * 1.7 + t) * 30 * (1 - phase)
+                    let point = CGPoint(x: source.x + (target.x - source.x) * phase + sway,
+                                        y: source.y + (target.y - source.y) * phase)
+                    let radius = 4 * (1 - phase * 0.6)
+                    canvas.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
+                                with: .color(Color(red: 1, green: 0.97, blue: 0.86).opacity(1 - phase * 0.7)))
@@ -1584 +1552,0 @@ struct PhoneLampRitualReveal: View {
-    @Environment(\.accessibilityReduceMotion) private var reduceMotion
@@ -1590 +1558 @@ struct PhoneLampRitualReveal: View {
-            PhoneLampRitualLight(reduceMotion: reduceMotion).ignoresSafeArea()
+            PhoneLampRitualLight().ignoresSafeArea()
@@ -1593 +1561 @@ struct PhoneLampRitualReveal: View {
-                Text(LampRitualCopy.gain(reduceMotion ? outcome.xp : shownXP))
+                Text(LampRitualCopy.gain(shownXP))
@@ -1603,3 +1570,0 @@ struct PhoneLampRitualReveal: View {
-        .accessibilityElement(children: .ignore)
-        .accessibilityLabel("\(outcome.skill.displayName) \(LampRitualCopy.gain(outcome.xp))")
-        .accessibilityAddTraits(.isButton)
@@ -1610,2 +1575,2 @@ struct PhoneLampRitualReveal: View {
-            if !reduceMotion { withAnimation(.easeOut(duration: 1.6)) { shownXP = outcome.xp } }
-            try? await Task.sleep(for: .seconds(reduceMotion ? 1 : 2))
+            withAnimation(.easeOut(duration: 1.6)) { shownXP = outcome.xp }
+            try? await Task.sleep(for: .seconds(2))
@@ -1664 +1628,0 @@ struct PhoneLampRitualResult: View {
-        .accessibilityElement(children: .contain)
@@ -1820 +1783,0 @@ struct PhoneLampRitualFailureView: View {
-        .accessibilityElement(children: .contain)
@@ -1900 +1863 @@ It must be 100 characters or fewer. Count them, and shorten the line if it is ov
-Launch the review mode in the simulator. Capture the chooser, the selected drawer, the hold in progress, the pending state, the reveal, the result, the failure with Check result, and Reduce Motion (Settings → Accessibility → Motion) on the reveal. Save the PNGs and a README listing each one in the review folder.
+Launch the review mode in the simulator. Capture the chooser, the selected drawer, the hold in progress, the pending state, the reveal, the result, the failure with Check result. Save the PNGs and a README listing each one in the review folder.
@@ -1909,5 +1872 @@ Use an XCUITest-driven capture if timing the hold by hand is impractical. Compar
-- [ ] **Step 3: Check VoiceOver and the accessible Rub manually**
-
-In the simulator, turn on VoiceOver with the Accessibility Inspector. Focus a tile and confirm it reads the skill, level and gain. Activate the hold button and confirm the confirmation dialog appears, and that Rub in it spends once. Record the result in the review README.
-
-- [ ] **Step 4: Run all gates**
+- [ ] **Step 3: Run all gates**
```

## docs/superpowers/plans/2026-10-03-lamp-ritual-watch.md

```diff
@@ -801 +800,0 @@ struct WatchLampRitualScreen: View {
-    @Environment(\.accessibilityReduceMotion) private var reduceMotion
@@ -850,7 +848,0 @@ struct WatchLampRitualScreen: View {
-            .accessibilityAdjustableAction { direction in
-                switch direction {
-                case .increment: crown = min(Double(ordered.count - 1), crown + 1)
-                case .decrement: crown = max(0, crown - 1)
-                @unknown default: break
-                }
-            }
@@ -872 +863,0 @@ struct WatchLampRitualScreen: View {
-        .accessibilityElement(children: .combine)
@@ -898,4 +888,0 @@ struct WatchLampRitualScreen: View {
-        .accessibilityElement()
-        .accessibilityLabel(LampRitualCopy.holdToRub)
-        .accessibilityAddTraits(.isButton)
-        .accessibilityAction(named: LampRitualCopy.accessibleRub) { if gate.confirm() { submit(option) } }
@@ -921 +908 @@ struct WatchLampRitualScreen: View {
-                Circle().trim(from: 0, to: reduceMotion ? 1 : 1).stroke(IronroadStyle.figure, style: StrokeStyle(lineWidth: 8, lineCap: .round))
+                Circle().trim(from: 0, to: 1).stroke(IronroadStyle.figure, style: StrokeStyle(lineWidth: 8, lineCap: .round))
@@ -935 +921,0 @@ struct WatchLampRitualScreen: View {
-        .accessibilityElement(children: .contain)
@@ -967 +952,0 @@ private struct LampRitualWatchBar: View {
-        .accessibilityHidden(true)
```

## docs/superpowers/plans/2026-10-04-lamp-ritual-visual-fidelity.md

```diff
@@ -32 +32 @@ The spec's decisions still override the renders in two places: the skill grid ke
-  These are starting proportions. Adapt them to the device and to larger text.
+  These are starting proportions. Adapt them to the device.
@@ -64 +64 @@ The spec's decisions still override the renders in two places: the skill grid ke
-### Task R3: Reveal and result to match frames 4, 4 (Reduce Motion) and 5
+### Task R3: Reveal and result to match frames 4 and 5
@@ -73 +72,0 @@ The spec's decisions still override the renders in two places: the skill grid ke
-- [ ] **Reduce Motion.** Static glows only, as in frame 4's Reduce Motion version, with no plate and no motes.
@@ -81 +80 @@ The spec's decisions still override the renders in two places: the skill grid ke
-- [ ] Capture the reveal, the Reduce Motion reveal (simulator Reduce Motion setting on, `TEST_RUNNER_IRONROAD_LAMP_CAPTURES=1`) and the result. Compare them side by side with frames 4, 4 Reduce Motion and 5, and fix differences.
+- [ ] Capture the reveal and the result (`TEST_RUNNER_IRONROAD_LAMP_CAPTURES=1`). Compare them side by side with frames 4 and 5, and fix differences.
```


## Removed on 4 October 2026 after review

- Spec, decision 13: "Accessible text carries the exact gain." (the gold marker's VoiceOver equivalent).
- Spec, How it is built, Art: "Reduce Motion gets its own static illumination."
- Visual fidelity plan: the Reduce Motion frame `lamp-ritual-iphone-4-reduce-motion.png` as an authority frame, and "keep ... Dynamic Type".
