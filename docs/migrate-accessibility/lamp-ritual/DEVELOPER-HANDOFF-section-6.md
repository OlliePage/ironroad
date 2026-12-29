# Accessibility and motion section of the lamp ritual developer handoff (removed 4 October 2026)

Original section 6 of `design/concepts/items/2026-10-03-lamp-ritual/DEVELOPER-HANDOFF.md`, plus the other lines in that file that carried accessibility requirements. The reduce-motion reference image it links is `lamp-ritual-iphone-4-reduce-motion.png` in this folder.

## 6. Accessibility and motion

- VoiceOver tile labels include skill, current level, current progress, predicted XP and any level gain. Quantity chips expose selected state. The hold action announces which skill and quantity it will spend.
- [ASSUMPTION] Provide an accessible Rub action that presents the same concrete preview and a deliberate native confirmation for users unable to sustain a hold. Do not make a timed gesture the only way to spend. It must use the same coordinator and idempotency path.
- Reduce Motion uses the [static reward reference](lamp-ritual-iphone-4-reduce-motion.png): no lamp wobble, travelling particles, rays or count-up dependency. Show confirmed XP and final progress directly. Haptics respect the user's settings and supported hardware.
- Dimming unselected tiles must not make the selected preview or active control hard to read. Reduce Transparency should produce an opaque readable drawer.
- Watch Crown navigation must coexist with scrolling and offer accessible adjustment actions. At larger text sizes, grow or scroll the card instead of shrinking essential copy beyond readability.
- Cancel decorative work on disappear/background. Account changes remove the previous account's visible outcome. None of these actions may erase an unresolved spend.

## Other lines removed or trimmed in that file

Section 3 (W1 Choose), the clause: "provide accessible previous/next actions as an alternative."

Section 4 (animated motes), the sentence:

> For Reduce Motion, use a separate static radial illumination with no baked motes/rays; do not reuse the complete reward-light overlay and merely stop its transform.

Section 7 (acceptance checks), the row:

| Accessibility | VoiceOver, accessible commit alternative, large text, Reduce Motion, Reduce Transparency, unavailable haptics, Crown and finger input on the Watch. |

Section 8 (build sequence), step 3, the sentence: "Implement the static accessibility state separately from animated reward light."
