# Technical runtime proof, not art sign-off

Actual screenshots from the signed iPhone 17 Pro / iOS 26.6.1 test run on
2026-09-08, approximately 17:06–17:07 BST. Exported unchanged from
`phone-final.xcresult`; the test passed. No AI image generation or compositing.

- [Untrained, perspective map](phone-untrained-map.png)
- [Trained, walking map](phone-trained-map.png)
- [Trained, armoured, orthographic fight](phone-trained-fight.png)
- [Asymmetric, armoured fight](phone-asymmetric-fight.png)
- [Reduce Motion, asymmetric](phone-reduce-motion.png)

The app's own component samples are [moving with kit](phone-fight-moving.json),
[paused after background/resume](phone-fight-still.json), and
[Reduce Motion](phone-reduce-motion.json). They record requested/retained growth,
appearance key and sampled motion/kit alignment. They do not grade the image,
measure sustained frame rate or certify production clothing fit.

These deliberately show the old technical mesh, **not** an approved replacement
for `design/style/character.png`, `fight.png` or `map-framing.png`.
No visual rubric score is assigned to this engineering proof.

[Implementation, device/build evidence and remaining work](../../../docs/character/2026-09-08-runtime-proof.md).
