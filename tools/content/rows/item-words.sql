-- What each item says when it is examined, and the rarity of eleven pieces
-- (`qa-content-complete`). Git cannot merge content/ironroad-content.sqlite, so
-- when another branch's copy of that file is kept, run this again and compile:
--
--   sqlite3 -bail content/ironroad-content.sqlite < tools/content/rows/item-words.sql
--   python3 tools/content/content.py check
--
-- It can run any number of times. It only fills a blank: a line somebody has
-- since written or reworded stays as it is, and an item the file does not have
-- is passed over.

-- 1. Word for word from the September Armoury draft
--    (design/concepts/items/2026-09-23-armoury/items.json), as the first four were
--    on 22 December. Left out: "It guards what the body has built" for the whey
--    shake, which stopped being true on 5 October.
WITH line(id, words) AS (VALUES
    ('ironbound_barbell', 'A plate-loaded weapon wrapped for one more heavy lift.'),
    ('strongmans_harness', 'A broad lever-buckled belt and straps enough to drag a laden cart. Its marks take days to fade.'),
    ('quilted_knee_wraps', 'Quilted linen bound tight, for the bottom of a deep crouch and the hard climb out of it.'),
    ('knurled_gauntlets', 'The palms are cut in a fine diamond pattern, like the grip of a good bar. What they hold, they keep.'),
    ('wooden_heeled_boots', 'Raised hardwood heels and a strap across the instep. They let a body sink lower and rise the stronger for it.'),
    ('blackiron_helm', 'Black iron from the forge road, folded until it would take no more dents. The last smiths of the road made nothing lighter.'),
    ('blackiron_cuirass', 'Black iron from the forge road, folded until it would take no more dents. The last smiths of the road made nothing lighter.'),
    ('blackiron_greaves', 'Black iron from the forge road, folded until it would take no more dents. The last smiths of the road made nothing lighter.'),
    ('blackiron_gauntlets', 'Black iron from the forge road, folded until it would take no more dents. The last smiths of the road made nothing lighter.'),
    ('blackiron_sabatons', 'Black iron from the forge road, folded until it would take no more dents. The last smiths of the road made nothing lighter.'),
    ('whey_shake', 'Shaken until smooth.'),
    ('creatine_shake', 'Gritty at the bottom. The strong drink it anyway.'),
    ('creatine_salts', 'Fine white crystals that taste of nothing. The strong swear by them without quite knowing why.'),
    ('abbey_cowl', 'Grey wool, worn thin at the brow by years bowed over stone.'),
    ('abbey_robe', 'The brothers of the drowned abbey sat for hours in these, in silence, while the water rose.'),
    ('abbey_robe_skirt', 'Heavy enough to kneel in on cold flagstones, and to be buried in.'),
    ('rope_sandals', 'Plaited rope soles, quiet on stone. The brothers went nowhere in haste.'),
    ('fellrunners_cap', 'Waxed linen with a short peak. The rain on the fell comes sideways.'),
    ('fellrunners_vest', 'Light enough to forget, until the wind off the tops finds you.'),
    ('fellrunners_breeches', 'Cut above the knee. By noon the bog has claimed the rest.'),
    ('fellrunners_studs', 'Iron studs in thin soles, for wet grass, loose scree and the long way down.'),
    ('book_of_the_dead', 'Read aloud to the dying, to guide them through what lies between one life and the next. The drowned monks read it to the living as well.'),
    ('night_divers_goggles', 'Green glass ground by the drowned monks, for reading in the dark beneath the water. Some of what they read is still down there.')
)
UPDATE item SET examine = (SELECT words FROM line WHERE line.id = item.id)
WHERE id IN (SELECT id FROM line) AND trim(coalesce(examine, '')) = '';

-- 2. New on 28 December 2026, in the same voice, for items the draft had no line
--    for. They promise nothing: what an item does is shown beside them. The three
--    fragments are left blank, because what fragments are for is Ollie's question 44.
WITH line(id, words) AS (VALUES
    ('moor_cudgel', 'Cut from a thorn on the moor and dried at somebody''s hearth. It has settled a few arguments.'),
    ('rusted_dirk', 'The rust comes off on your hand. The point is still sound.'),
    ('wood_axe', 'It has had two new heads and three new handles. It is still the same axe.'),
    ('pitch_torch', 'Rag and pitch on a green stick. It spits, and it burns longer than you would like.'),
    ('iron_maul', 'Made for breaking stone. Nobody has told it the difference.'),
    ('ash_spear', 'A straight pole of seasoned ash and a leaf of iron. The road had these before it had walls.'),
    ('quarry_blade', 'Ground down from a stone saw. The teeth are gone. The temper is not.'),
    ('ember_brand', 'The edge has never quite gone out. Keep it away from thatch.'),
    ('reeve_hammer', 'The Iron Reeve passed sentence with it. One face is worn smooth.'),
    ('hart_spear', 'Tipped with a tine the Pale Hart shed. It is always cold.'),
    ('abbot_blade', 'Carried in procession at the drowned abbey, and never once drawn there.'),
    ('ash_king_brand', 'It burned through every scabbard the Ash King had made for it.'),
    ('leather_jerkin', 'Stiff at the shoulders until the first rain. After that it is yours.'),
    ('leather_hood', 'Keeps the weather out, and most opinions.'),
    ('leather_leggings', 'The knees went first. Somebody who cared has patched them.'),
    ('leather_palm_guards', 'Two straps and a square of hide, dark where other hands have held on.'),
    ('chain_hauberk', 'Thousands of small rings, each closed by hand. It sounds like rain when you walk.'),
    ('chain_coif', 'Wear something under it. Everybody learns that once.'),
    ('chain_leggings', 'They hang from the belt, and by noon the belt lets you know.'),
    ('ironbound_headguard', 'A padded band bound in iron. All the dents are on the front.'),
    ('plate_cuirass', 'One deep dent over the heart, and no hole.'),
    ('plate_helm', 'You see less in it, and mind less.'),
    ('plate_greaves', 'Shaped so that a blow slides off. Most of them do.'),
    ('plate_gauntlets', 'Every finger is jointed. You can still tie a lace, slowly.'),
    ('plate_sabatons', 'Nobody has ever crept up on anybody in these.'),
    ('wayfarer_shield', 'It has propped open more gates than it has stopped blows.'),
    ('road_amulet', 'A winding road is cut into it. Nobody has found where it begins.'),
    ('stew', 'Whatever was to hand, left alone for a long time.'),
    ('pie', 'Still warm in the middle. Somebody has pressed their initials into the crust.'),
    ('strength_draught', 'Bitter, and it goes to the arms first.'),
    ('hawkeye_tonic', 'Sip it. The far hills come closer than they should.'),
    ('stoneskin_draught', 'It tastes of wet slate. Your skin will feel tight for a while.'),
    ('preservation_potion', 'Nobody makes it now. What it was meant to keep, nobody can say.'),
    ('bonus_xp_potion', 'Amber, and warm through the glass. Save it for a day you mean to work.'),
    ('lamp_standard', 'The oil never runs down. Nobody has seen it filled.'),
    ('lamp_greater', 'The metal is bright where a great many thumbs have hoped.'),
    ('lamp_radiant', 'It is lit before you touch it.'),
    ('llama_wool_scarf', 'Spun from what the llama left on the fence. It weighs less than it should.'),
    ('stoker_gauntlets', 'Scorched at the fingertips. The stoker has another pair.'),
    ('quarryman_ring', 'Plain, heavy and a little too big. The quarryman said you would grow into it.'),
    ('ironbelly_sash', 'It goes round the waist many times. Breathe out before the last one.'),
    ('willow_wreath', 'The leaves have not dried out. Nobody has seen them watered.'),
    ('knurled_tabard', 'Given to those who have finished the Barbell Diary. It needs no explaining to the others.'),
    ('twinbell_bracers', 'Given to those who have finished the Dumbbell Diary. The left is as worn as the right.'),
    ('chalked_cape', 'Given to those who have finished the Calisthenics Diary. It leaves white on everything you lean against.'),
    ('mile_eaters_leggings', 'Given to those who have finished the Road Diary. They have been further than most carts.'),
    ('summit_hood', 'Given to those who have finished the Hills Diary. It is always windy where it has been.'),
    ('tidewater_amulet', 'Given to those who have finished the Water Diary. The sea took years to make it smooth.'),
    ('lotus_band', 'Given to those who have finished the Mobility Diary. It turns easily.'),
    ('whey_lump', 'It does not look like much. Few useful things do.'),
    ('fortified_whey_shake', 'The spoon stands up in it.'),
    ('fortified_creatine_shake', 'Thick and gritty at once. Chew if you have to.'),
    ('abbey_handwraps', 'Linen strips, wound the same way each morning for a hundred years.'),
    ('still_hour_cowl', 'Lined with felt, so that the wearer hears only their own breath.'),
    ('still_hour_robe', 'Woven in the still hour before dawn, when the loom was the only sound.'),
    ('still_hour_skirt', 'It falls without a crease and says nothing on stone.'),
    ('still_hour_handwraps', 'Soft from use. The knot can be undone with your eyes shut.'),
    ('still_hour_slippers', 'Felt soles. The floor they crossed is worn, and they are not.'),
    ('fellrunners_gloves', 'Thin wool, darned at every finger. Enough to open a gate on a cold morning.'),
    ('tidewalker_hood', 'Oiled each autumn, and smells of it. The sea runs off.'),
    ('tidewalker_coat', 'Cut long at the back, for sitting on wet rock and waiting for the tide.'),
    ('tidewalker_breeches', 'White with salt to the knee, which is as deep as a sensible person goes.'),
    ('tidewalker_gloves', 'They grip best when they are soaked.'),
    ('tidewalker_boots', 'There is a hole at each heel, to let the water out again.')
)
UPDATE item SET examine = (SELECT words FROM line WHERE line.id = item.id)
WHERE id IN (SELECT id FROM line) AND trim(coalesce(examine, '')) = '';

-- 3. Rarities the approved Armoury catalogue records
--    (design/items/approved/armoury-v1/balance-draft/catalogue.json, approved on
--    14 October 2026). Leather Grips are the one common piece, so finding them alone
--    now gets the small celebration.
WITH known(id, word) AS (VALUES
    ('leather_palm_guards', 'common'),
    ('ironbound_headguard', 'uncommon'), ('strongmans_harness', 'uncommon'), ('quilted_knee_wraps', 'uncommon'),
    ('knurled_gauntlets', 'rare'), ('wooden_heeled_boots', 'rare'),
    ('blackiron_helm', 'uncommon'), ('blackiron_cuirass', 'uncommon'), ('blackiron_greaves', 'uncommon'),
    ('blackiron_gauntlets', 'uncommon'), ('blackiron_sabatons', 'uncommon')
)
UPDATE item SET rarity = (SELECT word FROM known WHERE known.id = item.id)
WHERE id IN (SELECT id FROM known) AND trim(coalesce(rarity, '')) = '';
