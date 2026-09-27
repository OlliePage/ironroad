# Exercise pictures: first sample set (2026-09-22)

Roadmap node `ch-exercise-pictures`. One pixel-art picture per exercise in the
skill icons' style: the same man, tan skin, working muscles in red, dark
outline, side or three-quarter view.

- `bench-press-barbell` is the style reference every later picture is given.
- `incline-bench-press-barbell`, `chest-dip`, `pull-up-band`, `deadlift-barbell`
  are the four exercises confirmed logged on the app (the 4 Sep 2026 workout).
- The first deadlift was rejected (standing upright, bar drawn across the
  body) and redrawn at the mid-pull hinge; its prompt is `deadlift-barbell.prompt.txt`.

Each full-size `.png` is the generator's output on flat black; `-64.png` is the
cleaned icon from `tools/art/clean_exercise_picture.py` (black background
removed, cropped, box-downsampled to 64 x 64, hard alpha). Generated with the
Codex CLI 0.154.0 built-in image tool, signed in with ChatGPT. The remaining
logged exercises came from Ollie's Hevy export (see `sample-set.md`) and were
drawn on 2026-09-23 in two batches of four (`batch2.prompt.txt`,
`batch3.prompt.txt`). All thirteen are in `sample-set-sheet.png`.
