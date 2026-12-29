-- What the shop pays, in thousandths of a Kinetic (`wd-move-point-economy`).
-- Git cannot merge content/ironroad-content.sqlite, so this puts the prices
-- back after a join. Run `python3 tools/content/content.py check` first: it adds
-- the column to a file that lacks it. Then
--   sqlite3 -bail content/ironroad-content.sqlite < docs/superpowers/plans/2026-12-22-next-features/prices.sql
-- and run the check again. Running it twice changes nothing. It clears the
-- equipment ladder's own prices, so run tools/content/rows/equipment_ladder.py last.
BEGIN;
UPDATE item SET sell_thousandths = NULL;

-- Weapons and armour, by tier: 2, 4 or 8 Kinetics. Blackiron and the
-- Fellrunner's Spear are a fourth grade with no price on record.
UPDATE item SET sell_thousandths = 2000 WHERE id IN (
    'moor_cudgel', 'rusted_dirk', 'wood_axe', 'pitch_torch', 'stack_pin_dirk', 'plate_flail',
    'leather_hood', 'leather_jerkin', 'leather_leggings', 'leather_palm_guards', 'wayfarer_boots',
    'ironbound_barbell');
UPDATE item SET sell_thousandths = 4000 WHERE id IN (
    'iron_maul', 'ash_spear', 'quarry_blade', 'ember_brand', 'braemar_hammer',
    'chain_hauberk', 'chain_coif', 'chain_leggings',
    'ironbound_headguard', 'strongmans_harness', 'quilted_knee_wraps', 'knurled_gauntlets', 'wooden_heeled_boots');
UPDATE item SET sell_thousandths = 8000 WHERE id IN (
    'reeve_hammer', 'hart_spear', 'abbot_blade', 'ash_king_brand',
    'plate_helm', 'plate_cuirass', 'plate_greaves', 'plate_gauntlets', 'plate_sabatons');

-- Prayer and Endurance gear, by the same three tiers. Asking for level 70 or
-- more is the fourth grade, which has no price: the Book of the Dead.
UPDATE item SET sell_thousandths = 2000 WHERE id IN (
    'abbey_cowl', 'abbey_robe', 'abbey_robe_skirt', 'abbey_handwraps', 'rope_sandals', 'fellrunners_cap',
    'fellrunners_breeches', 'fellrunners_gloves');
UPDATE item SET sell_thousandths = 4000 WHERE id IN (
    'fellrunners_vest', 'fellrunners_studs', 'night_divers_goggles');
UPDATE item SET sell_thousandths = 8000 WHERE id IN (
    'still_hour_cowl', 'still_hour_robe', 'still_hour_skirt', 'still_hour_handwraps', 'still_hour_slippers',
    'tidewalker_hood', 'tidewalker_coat', 'tidewalker_breeches', 'tidewalker_gloves', 'tidewalker_boots');

-- Everything else, by rarity in the September item table: a quarter for common,
-- a half for uncommon.
UPDATE item SET sell_thousandths = 250 WHERE id IN (
    'bread', 'stew', 'strength_draught', 'hawkeye_tonic', 'stoneskin_draught', 'tattered_cape');
UPDATE item SET sell_thousandths = 500 WHERE id IN (
    'pie', 'llama_wool_scarf', 'roadwarden_boots', 'stoker_gauntlets', 'quarryman_ring', 'ironbelly_sash', 'willow_wreath');
COMMIT;
