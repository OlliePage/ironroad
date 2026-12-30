# Inventory paintings • 30 December 2026

[Gallery](../../../../docs/art/item-gallery.html) · [Audit](../../../../docs/art/inventory-review.md) · [Field guide](../../../../docs/art/field-guide.md) · [AD-074 and AD-075](../../../../docs/art/decision-log.md)

The original transparent sheets cover 99 subjects. The 47 IDs in [the export manifest](manifest.json) fill the missing pictures on phone, iPad and Watch. The other 13 in-catalogue revisions, 38 outside designs and retired Coins are gallery studies. Preserve earlier approvals separately.

Each wide PNG has three columns and two rows. The square `heirloom.png` has two of each. The matching prompt’s `cells` line names each subject from left to right, top row first. Four square drawings show individual items in more detail. Chalk Block also has a wrapped alternative.

The first 47 use 160, 320 and 480 px exports fitted to 76% of each canvas, from 512 px cells. The exporter rejects enlargement or a clipped edge. Run `swift tools/design/export_equipment_pilot.swift --field-guide --check` on macOS to compare all 141 files with their source cells. Omit `--check` only when deliberately rebuilding. The manifest locks the exact source hashes and [export record](runtime-exports.json) lists the results.

Regenerate the audit, then the gallery. Keep new drawings beside the originals, use the full-size master specification for future work and record the decision before changing a reference.
