# Archive verification — 4 October 2026

Scope: preserve this generated reference pack in the repository. No runtime
code or Blender model changed, so no app build or gameplay test was required.

- All 15 generated PNGs match their recorded SHA-256, byte size and native
  dimensions: nine current candidates and six rejected generations.
- All three input PNGs match their original source hashes.
- Every actual generation reference resolves within this pack.
- The gallery's image and navigation links resolve without the original
  absolute source locations.
- Original prompts R01–R12 are present. R10–R12 images are absent and correctly
  marked pending selection.
- Repository art validation passed: `art pipeline: all rows pass`.
- `git diff --check` passed.

Storage: approved external volume UUID
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` was mounted and writable before the
copy. The pack occupied 32,140,716 bytes before this verification note and
checksum list; the new worktree measured 1,046,652 KiB at that point. Free
space measured 42 GiB internally and 495 GiB externally after the copy.
No build, environment or dependency cache was created. Unique original
outputs and the external source archive are retained.

The roadmap claim was published to master and its Pages mirror using the
supported HTTPS remote setting after the default SSH route lacked a usable
key. No Claude Artifact publishing tool is available in this session, so that
separate preview is not claimed updated.

These checks establish archive integrity and usable links. They do not
establish visual acceptance, consistent reconstructed geometry, correct
deformation, or device performance.
