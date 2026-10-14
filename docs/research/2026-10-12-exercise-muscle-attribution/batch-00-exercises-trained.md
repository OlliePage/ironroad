# Exercise-to-muscle attribution for Ironroad (Hevy templates)

Written 2026-10-12. Research document only; no code changed.

## Method

Sources were searched in this order: systematic reviews, peer-reviewed surface EMG (%MVIC or %MVC) studies, MRI hypertrophy trials, and one unpublished thesis where nothing peer reviewed existed (plank). The earlier ExRx.net placeholder was removed because no ExRx page was opened. Every citation was re-checked on 2026-10-12 against PubMed, the DOI record or the article full text (open-access papers) and carries `verified: true` in the JSON; each row has a Verification paragraph recording what the source actually shows. Two earlier author lists (Lehman 2004, Marcolin 2018) were wrong and are corrected, the Escamilla 2002 DOI prefix is corrected, and a university-proxy URL and a malformed PubMed URL are replaced by DOI links. Schoenfeld 2015 and Escamilla 2006 were checked at abstract level only (not open access).

Main versus supporting rule: a main muscle is a prime mover of the lift's principal joint actions with the highest relative activation or the strongest growth evidence, at most two per exercise, paid 100% of a set's XP. A supporting muscle is a clearly active synergist (roughly 30-40% MVIC or more, or documented growth), paid 33%. Low-activation stabilisers are left out and listed in notes. Each skill appears once per exercise.

Anatomy mapping: erector spinae, lats, trapezius, rhomboids, teres go to back; rectus abdominis, obliques, transverse abdominis to core; all deltoid heads to shoulders; gluteus maximus and medius to glutes; biceps femoris, semitendinosus and semimembranosus to hamstrings; brachioradialis and wrist muscles to forearms; gastrocnemius and soleus to calves. Adductors (including adductor magnus), hip flexors and the rotator cuff map to no skill and cannot earn XP.

Caveats that apply to everything: EMG amplitude is not a direct measure of growth stimulus (Vigotsky and colleagues have raised this), %MVIC values come from different normalisation protocols and loads, and most studies have 10-20 participants. Where an inference replaces a measurement the text carries [ASSUMPTION].

## Conventional barbell deadlift: what the evidence says

The best quantitative data found (Diamant 2021, 15 trained men, 8RM) puts erector spinae at about 70-76% MVIC, gluteus maximus at 66% overall (86% in the concentric phase), biceps femoris at 60% (74% concentric) and gluteus medius at 48%. Vastus lateralis was not measured there. Escamilla 2002 describes moderate-to-high quadriceps, hamstring and gastrocnemius co-contraction in the lift. Hamstrings are therefore well activated, but ranked below the back extensors and glutes, so the evidence supports back and glutes as the two mains with hamstrings and quadriceps supporting. No training study isolating deadlift-driven growth by muscle was found. The owner's report that hamstrings feel most worked is plausible as soreness, which tracks eccentric force at long muscle length, but it is not evidence that hamstrings are the primary driver. The Romanian deadlift is a different story: hamstrings and glutes are prime movers there.

## Exercises

### 1. Pull Up (Band)

- Template id(s): 56808FD2
- Proposed main: back
- Proposed supporting: biceps, forearms, shoulders
- Hevy's current tags: lats; upper_back, biceps, forearms
- Confidence: medium

Evidence. Snarr 2017 (15 trained adults) recorded latissimus dorsi 80 %MVC, middle trapezius 61, biceps brachii 44 and posterior deltoid 106 (large SD, +/-70) during a traditional pull-up, with no grip-device differences for lats, biceps or rear delt. Dickie 2017 (19 strength-trained men, %MVIC) found brachioradialis, biceps brachii and pectoralis major higher in the concentric phase, and grip orientation changed little overall. The band lowers the load but not the movement pattern, so the same ranking is assumed [ASSUMPTION: band assistance scales all muscles roughly in proportion].

Citations:

- Snarr RL, Hallmark AV, Casey JC, Esco MR (2017). Electromyographical Comparison of a Traditional, Suspension Device, and Towel Pull-Up. Journal of Human Kinetics 58:5-13. https://doi.org/10.1515/hukin-2017-0068
- Dickie JA, Faulkner JA, Barnes MJ, Lark SD (2017). Electromyographic analysis of muscle activation during pull-up variations. Journal of Electromyography and Kinesiology 32:30-36. https://doi.org/10.1016/j.jelekin.2016.11.004

Notes. Back is one skill, so lats plus trapezius collapse into a single main. Pectoralis major is active in pull-ups (Dickie) but left out as an eccentric/stabilising role. Posterior deltoid maps to shoulders and is added as supporting (new relative to Hevy). Forearms rest on brachioradialis (Dickie) and grip demand; no %MVIC for forearm flexors was retrieved.

Verification. Snarr 2017 confirmed at full text (n=15): pull-up %MVC latissimus dorsi 79.8, mid-trapezius 60.5, biceps brachii 43.9, posterior deltoid 106.1 (SD 69.6); no significant lat, biceps or rear-delt differences between pull-up variants. The posterior deltoid mean is the highest of the four muscles (with a very large SD), so 'shoulders' is arguably under-weighted as supporting; the row is unchanged. Dickie 2017 confirmed: brachioradialis, biceps and pectoralis major higher in the concentric phase; grip changed only mid-trapezius (pronated 60.1 vs neutral 37.1 %MVIC peak). No study measured forearm flexors, and no band-assisted pull-up was studied.

### 2. Deadlift (Barbell), conventional

- Template id(s): C6272009
- Proposed main: back, glutes
- Proposed supporting: hamstrings, quads
- Hevy's current tags: glutes; hamstrings, quadriceps, lower_back, upper_back, lats, traps
- Confidence: low

Evidence. Diamant 2021 (15 trained men, 8RM, %MVIC, combined phases) measured erector spinae 70-76, gluteus maximus 66 (86 concentric), biceps femoris 60 (74 concentric) and gluteus medius 48; vastus lateralis was not recorded. Escamilla 2002 (13 football players, 12RM, 16 muscles) concluded that quadriceps, hamstrings and gastrocnemius show moderate-to-high co-contraction in the deadlift and that conventional versus sumo shifts the balance between muscles. Hamstrings are therefore well activated (60%) and rank slightly below the back extensors and glutes, although the gaps (60 versus 66% for gluteus maximus) are inside the standard deviations (about 20-25 points), so the hamstrings-as-supporting call is a judgement, not a finding. No training study that isolates deadlift-induced growth by muscle was found.

Citations:

- Diamant W, Geisler S, Havers T, Knicker A (2021). Comparison of EMG Activity between Single-Leg Deadlift and Conventional Bilateral Deadlift in Trained Amateur Athletes - An Empirical Analysis. International Journal of Exercise Science 14(1):187-201. https://doi.org/10.70252/MVFY4610
- Escamilla RF, Francisco AC, Kayes AV, Speer KP, Moorman CT 3rd (2002). An electromyographic analysis of sumo and conventional style deadlifts. Medicine & Science in Sports & Exercise 34(4):682-688. https://doi.org/10.1097/00005768-200204000-00019

Notes. Disagreement with the owner: hamstring soreness after deadlifts is plausible because the biarticular hamstrings carry high force while being stretched at the hip in the start position and during the lowering phase, and soreness follows eccentric load at long length. That is a different quantity from activation or growth stimulus, and EMG ranks the hamstrings below erector spinae and gluteus maximus. [ASSUMPTION: the biarticular hamstrings change length little in a conventional pull because hip extension shortens them while knee extension lengthens them, which would also limit the growth stimulus; this is a biomechanical inference, not a finding I found stated in a paper.] Adductor magnus is a major hip extensor in deep hip flexion and is active in deadlifts but maps to no skill. Hevy summed four back tags (lower back, upper back, lats, traps); under the new scheme back counts once. Forearms/grip are heavily loaded but no %MVIC was found, so forearms are left out (straps are common).

Verification. Diamant 2021 confirmed at full text (15 men, 8RM, bilateral deadlift, %MVIC): combined phases erector spinae 69.8 (right) and 76.1 (left), gluteus maximus 65.6, biceps femoris 60.2, gluteus medius 47.8; concentric phase gluteus maximus 85.7, biceps femoris 74.2, erector spinae 75.5 and 82.7. The gluteus maximus versus biceps femoris gap (65.6 vs 60.2 combined, SDs about 20-25) was not tested and is well inside the variability, so 'hamstrings supporting, not main' is a judgement, not a finding. Quadriceps were not measured by Diamant; Escamilla 2002 (13 football players, 12RM) reports only 'moderate to high co-contraction' of quadriceps, hamstrings and gastrocnemius in its abstract, with no %MVIC. Plotkin 2023 used the deadlift only as a strength test and was removed as a citation. The earlier unverified 'search-summarised review' was dropped. Confidence lowered from medium to low.

### 3. Chest Dip

- Template id(s): 6FCD7755
- Proposed main: chest, triceps
- Proposed supporting: shoulders
- Hevy's current tags: chest; shoulders, triceps
- Confidence: low

Evidence. No dip-specific %MVIC study was found (McKenzie 2022 compared bench, bar and ring dips in 13 men but reports raw peak mV, not %MVIC, and its abstract says only that the bench dip predominantly targets triceps brachii). The bench-press systematic review (Stastny 2017) found pectoralis major and triceps EMG both higher than anterior deltoid. Dips with a forward lean add shoulder extension and anterior deltoid load. Triceps get a large share because a bodyweight dip needs deep elbow extension [ASSUMPTION: transfer from bench evidence].

Citations:

- Stastny P, Gołaś A, Blazek D, Maszczyk A, Wilk M, Pietraszewski P, Petr M, Uhlir P, Zając A (2017). A systematic review of surface electromyography analyses of the bench press movement task. PLoS One 12(2):e0171632. https://doi.org/10.1371/journal.pone.0171632
- McKenzie A, Crowley-McHattan Z, Meir R, Whitting J, Volschenk W (2022). Bench, Bar, and Ring Dips: Do Kinematics and Muscle Activity Differ?. International Journal of Environmental Research and Public Health 19(20):13211. https://doi.org/10.3390/ijerph192013211

Notes. Confidence is low because the mapping is inferred from bench press evidence. Forward trunk lean emphasises chest, upright emphasises triceps (coaching claim, no direct comparison found). Lower pectoralis fibres and serratus not separately modelled.

Verification. No dip study was in the previous citations: Stastny 2017 covers the flat barbell bench press only. Added McKenzie 2022 (13 experienced men; bench, parallel-bar and ring dips): it recorded pectoralis major clavicular head, anterior deltoid and triceps brachii lateral head (plus six stabilisers) as raw peak mV, not %MVIC, and its abstract reports only that the bench dip 'predominantly targets the triceps brachii' and that triceps peak was 0.83 mV on the bench, 1.04 mV on the bar and 1.05 mV on rings. It does not rank pectoralis against triceps for the bar dip, so 'chest' as co-main is still an inference from bench-press data.

### 4. Bench Press (Barbell)

- Template id(s): 79D0BB3A
- Proposed main: chest, triceps
- Proposed supporting: shoulders
- Hevy's current tags: chest; triceps, shoulders
- Confidence: high

Evidence. Stastny 2017 systematic review: pectoralis major and triceps EMG are 'more dominant' than anterior deltoid; examples include 80% 1RM peak RMS of 81 (pec) and 80 (triceps) %MVIC (Calatayud 2016) and Snyder and Fry 2012 at 80% 1RM of 148 / 125 / 123 (pec / triceps / anterior deltoid, mean RMS). Effects of intensity dominate. A systematic review of upper-body RCTs found large pectoralis major size gains from bench pressing (g about 1.0-1.2).

Citations:

- Stastny P, Gołaś A, Blazek D, Maszczyk A, Wilk M, Pietraszewski P, Petr M, Uhlir P, Zając A (2017). A systematic review of surface electromyography analyses of the bench press movement task. PLoS One 12(2):e0171632. https://doi.org/10.1371/journal.pone.0171632
- Yagiz G, Akaras E, Kubis H-P, Owen JA (2022). The Effects of Resistance Training on Architecture and Volume of the Upper Extremity Muscles: A Systematic Review of Randomised Controlled Trials and Meta-Analyses. Applied Sciences 12(3):1593. https://doi.org/10.3390/app12031593

Notes. Anterior deltoid is nonetheless worked at 60-120+ %MVIC in some studies, so it stays supporting. Pec minor, serratus, and rotator-cuff stabilisers left out.

Verification. Stastny 2017 confirmed (14 studies, flat barbell bench): triceps brachii and pectoralis major have similar activity, significantly higher than anterior deltoid. Calatayud 2016 as tabulated in the review: 80% 1RM peak %MVIC pectoralis 81, triceps 80. Snyder and Fry 2012 as tabulated: 80% 1RM mean RMS %MVIC pectoralis 147.9, triceps 124.7, anterior deltoid 122.9, so the anterior deltoid is close to triceps in that study. The replacement for the unidentified 2022 source is Yagiz 2022, confirmed: high-intensity bench press g=1.03 and 12RM bench press g=1.21 for pectoralis major size.

### 5. Shoulder Press (Dumbbell), standing or unspecified

- Template id(s): 878CD1D0
- Proposed main: shoulders
- Proposed supporting: triceps
- Hevy's current tags: shoulders; triceps
- Confidence: medium

Evidence. Saeterbakken and Fimland 2013 (15 men, 80% 1RM) found dumbbell presses gave about 11-15% higher anterior deltoid and 7% higher medial deltoid activity than barbell presses, while barbell presses gave about 39% higher triceps activity than dumbbell presses; standing raised posterior deltoid about 24-25% over seated. They report relative differences, not %MVIC. Campos 2020 (13 men, 12 reps at 60% 1RM, deltoids only) recorded a shoulder press at anterior 33.3, medial 27.9 and posterior 11.4 %MVIC. Triceps size grows with elbow-extension training generally (Maeo 2023 for cable work).

Citations:

- Saeterbakken AH, Fimland MS (2013). Effects of body position and loading modality on muscle activity and strength in shoulder presses. Journal of Strength and Conditioning Research 27(7):1824-1831. https://doi.org/10.1519/JSC.0b013e318276b873
- Campos YAC, Vianna JM, Guimarães MP, Oliveira JLD, Hernández-Mosqueira C, da Silva SF, Marchetti PH (2020). Different Shoulder Exercises Affect the Activation of Deltoid Portions in Resistance-Trained Individuals. Journal of Human Kinetics 75:5-14. https://doi.org/10.2478/hukin-2020-0033
- Maeo S, Wu Y, Huang M, Sakurai H, Kusagawa Y, Sugiyama T, Kanehisa H, Isaka T (2023). Triceps brachii hypertrophy is substantially greater after elbow extension training performed in the overhead versus neutral arm position. European Journal of Sport Science 23(7):1240-1250. https://doi.org/10.1080/17461391.2022.2100279

Notes. Triceps as supporting is a judgement: no %MVIC for dumbbell-press triceps was retrieved, and a case exists for triceps being a second main (it is a prime elbow extensor). Pectoralis major clavicular head assists at low level and is left out. Core is a stabiliser when standing.

Verification. Saeterbakken and Fimland 2013 confirmed (15 men, 80% 1RM): anterior deltoid about 11% lower for seated barbell and about 15% lower for standing barbell versus dumbbell; medial deltoid about 7% lower standing barbell versus dumbbell; posterior deltoid about 24-25% lower seated versus standing; triceps about 39% greater for standing barbell versus dumbbell. These are relative differences between variants, not %MVIC, and no triceps-versus-deltoid ranking is given. Campos 2020 now confirmed at source (13 men, 12 reps at 60% 1RM, deltoids only): shoulder press anterior 33.3, medial 27.9, posterior 11.4 %MVIC; triceps was not recorded and the abstract does not state the equipment. Maeo 2023 is a cable elbow-extension study and supports triceps growth from elbow extension only indirectly.

### 6. Lat Pulldown (Cable)

- Template id(s): 6A6C31A5
- Proposed main: back
- Proposed supporting: biceps, forearms, shoulders
- Hevy's current tags: lats; upper_back, biceps, forearms
- Confidence: medium

Evidence. Lehman 2004 compared pulldown variations and seated rows (isometric holds): highest lat-to-biceps ratio occurred in the wide pulldown and the seated row, and exercise type did not change biceps activity. Grip width and orientation changes lat activation only slightly in the studies found. Pull-up figures (Snarr 2017: lat 80, biceps 44 %MVC) are used as the closest quantitative proxy [ASSUMPTION].

Citations:

- Lehman GJ, Buchan DD, Lundy A, Myers N, Nalborczyk A (2004). Variations in muscle activation levels during traditional latissimus dorsi weight training exercises: an experimental study. Dynamic Medicine 3:4. https://doi.org/10.1186/1476-5918-3-4
- Snarr RL, Hallmark AV, Casey JC, Esco MR (2017). Electromyographical Comparison of a Traditional, Suspension Device, and Towel Pull-Up. Journal of Human Kinetics 58:5-13. https://doi.org/10.1515/hukin-2017-0068

Notes. Teres major goes to back. Forearms rest on grip and brachioradialis; shoulders on posterior deltoid, both inferred from pull-up data.

Verification. Lehman 2004 confirmed; the previous author list was wrong (the real authors are Lehman, Buchan, Lundy, Myers, Nalborczyk). It measured lats, biceps and mid-trapezius/rhomboids only, during 10-second isometric holds in four tasks (wide-grip pulldown, reverse-grip pulldown, two seated-row styles): the highest lat-to-biceps ratio was in the wide-grip pulldown and the seated row, and exercise type did not change biceps activity. It did not measure forearms or posterior deltoid, so those two supporting skills rest on the pull-up proxy (Snarr 2017) and are assumptions. The unverified 'search-summarised review' on grip width was dropped.

### 7. Russian Twist (Weighted)

- Template id(s): 2982AA23
- Proposed main: core
- Proposed supporting: none
- Hevy's current tags: abdominals
- Confidence: low

Evidence. No peer-reviewed EMG of the weighted Russian twist was found. Indirect evidence: Vinstrup 2015 (17 men, machine torso-twist) found left external oblique at 77% (machine) and 54% (elastic) of MVC against rectus abdominis at 16% and 10%, with erector spinae at 24-50%. Willett 2001 found the V-sit (the Russian twist's seated posture) and reverse curl gave the greatest external oblique activity of five abdominal exercises. Everything relevant maps to the single core skill.

Citations:

- Willett GM, Hyde JE, Uhrlaub MB, Wendel CL, Karst GM (2001). Relative activity of abdominal muscles during commonly prescribed strengthening exercises. Journal of Strength and Conditioning Research 15(4):480-485. https://pubmed.ncbi.nlm.nih.gov/11726260/
- Vinstrup J, Sundstrup E, Brandt M, Jakobsen MD, Calatayud J, Andersen LL (2015). Core Muscle Activity, Exercise Preference, and Perceived Exertion during Core Exercise with Elastic Resistance versus Machine. Scientifica (Cairo) 2015:403068. https://doi.org/10.1155/2015/403068

Notes. Hip flexors (iliopsoas, rectus femoris) hold the seated posture and are not mapped to any skill. Lower-back extensors were moderately active in the torso-twist study (24-50% MVC) but are left out.

Verification. The previous Escamilla 2006 citation did not study a trunk twist or Russian twist (its abstract lists the Power Wheel, hanging knee-up with straps, reverse crunch, bent-knee sit-up and similar) and was removed, as was the unopened ExRx.net placeholder. No Russian twist EMG study was found. Replacements: Willett 2001 (25 subjects): the V-sit and reverse curl gave the greatest external oblique activity; the trunk curl with a twist, trunk curl, reverse curl and V-sit gave similar upper rectus activity. Vinstrup 2015 (17 men, machine torso-twist, %MVC): left external oblique 77% (machine) and 54% (elastic), rectus abdominis 16% and 10%, left erector spinae 24% (machine), right erector spinae 32% machine and 50% elastic. Erector spinae activity was therefore not trivial, contrary to the 'left out' note. Both studies are indirect, so confidence stays low.

### 8. Squat (Barbell), back squat

- Template id(s): D04AC939
- Proposed main: quads, glutes
- Proposed supporting: hamstrings
- Hevy's current tags: quadriceps; hamstrings, glutes
- Confidence: low

Evidence. Plotkin 2023 (MRI, 9 weeks; 34 untrained adults, 16 squat vs 18 hip thrust): gluteus maximus hypertrophy was similar to hip thrust, quadriceps growth was 3.6 cm2 greater with squats and adductor growth 2.5 cm2 greater, while the hamstring difference was about zero (0.1 cm2, CI -0.9 to 1.4) and the authors describe hamstrings as showing little to no growth, so hamstring growth from squatting is not supported. Lee 2022 (22 participants) compared unloaded general, wall and Spanish squats and found no hamstring differences between them; it says nothing about hamstring magnitude or barbell squats.

Citations:

- Plotkin DL, Rodas MA, Vigotsky AD, McIntosh MC, Breeze E, Ubrik R, et al. (2023). Hip thrust and back squat training elicit similar gluteus muscle hypertrophy and transfer similarly to the deadlift. Frontiers in Physiology 14:1279170. https://doi.org/10.3389/fphys.2023.1279170
- Lee J-H, Kim S, Heo J, Park D-H, Chang E (2022). Differences in the muscle activities of the quadriceps femoris and hamstrings while performing various squat exercises. BMC Sports Science, Medicine and Rehabilitation 14:12. https://doi.org/10.1186/s13102-022-00404-6

Notes. Adductor magnus grew substantially in Plotkin (maps to no skill). Hamstrings as supporting is contradicted by Plotkin 2023 and could be dropped. Erector spinae and abdominals work isometrically to hold the torso (left out; with heavy loads back could be considered a supporting skill, but no %MVIC retrieved). Calves left out.

Verification. Plotkin 2023 confirmed (34 untrained adults, 9 weeks, MRI): gluteal hypertrophy similar between back squat and hip thrust; quadriceps +3.6 cm2 and adductors +2.5 cm2 greater with squat; hamstrings difference 0.1 cm2 (CI -0.9 to 1.4), and the abstract states hamstrings and gluteus medius/minimus 'demonstrated little to no growth'. The earlier reading that squats grew hamstrings to a similar degree as hip thrusts is therefore not supported: the hamstrings barely grew in either group. Lee 2022 confirmed but weaker than described: 22 people performed unloaded general, wall and Spanish squats, and the semitendinosus, biceps femoris and semimembranosus showed no significant differences between variants; it measures no barbell squat and gives no hamstring magnitude. Quadriceps and gluteus maximus as mains are supported; hamstrings as supporting is contradicted. Confidence lowered from medium to low.

### 9. Goblet Squat

- Template id(s): 3D0C7C75
- Proposed main: quads
- Proposed supporting: glutes
- Hevy's current tags: quadriceps; hamstrings, glutes
- Confidence: low

Evidence. Collins 2021 (16 men and 16 women, goblet squat loaded at 30% body mass) found the landmine squat reduced vastus medialis and lateralis activity relative to the goblet squat, and the authors conclude the goblet squat targets the quadriceps; gluteal activity was not recorded. Yavuz 2015 (front versus back squat, maximal loads) reports greater vastus medialis activity in the front squat and greater semitendinosus activity in the back squat during the ascent, with more trunk lean in the back squat. The goblet position has an even more upright torso, so a further shift towards quadriceps is expected [ASSUMPTION]. Loads are light, which reduces all muscles but does not change ranking.

Citations:

- Collins KS, Klawitter LA, Waldera RW, Mahoney SJ, Christensen BK (2021). Differences in Muscle Activity and Kinetics Between the Goblet Squat and Landmine Squat in Men and Women. Journal of Strength and Conditioning Research 35(10):2661-2668. https://doi.org/10.1519/JSC.0000000000004094
- Yavuz HU, Erdağ D, Amca AM, Aritan S (2015). Kinematic and EMG activities during front and back squat variations in maximum loads. Journal of Sports Sciences 33(10):1058-1066. https://doi.org/10.1080/02640414.2014.984240

Notes. Hamstrings dropped from Hevy's list: back squat evidence already shows modest hamstring involvement, and the goblet squat is more quad-dominant. Core and upper back are isometric stabilisers (left out). Adductor magnus unmapped.

Verification. No goblet squat EMG existed in the earlier citations. Added Collins 2021 (16 men and 16 women, loaded at 30% body mass, EMG of vastus medialis, vastus lateralis, semitendinosus and biceps femoris): the landmine squat reduced quadriceps activity relative to the goblet squat and the authors conclude the goblet squat 'can better target quadriceps activity'. Gluteal activity was not measured, so glutes as supporting remains unmeasured. Yavuz 2015 (12 participants, maximal loads) confirmed: vastus medialis greater in front than back squat, semitendinosus greater in back squat on ascent, more trunk lean in back squat; its abstract does not mention gluteal EMG. The earlier 'authors not retrieved' BISp record was this Yavuz paper. Plotkin 2023 (back squat only) and ExRx.net were removed.

### 10. Hanging Leg Raise

- Template id(s): F8356514
- Proposed main: core
- Proposed supporting: forearms
- Hevy's current tags: abdominals; forearms
- Confidence: low

Evidence. McGill 2015 (14 men) measured a hanging straight leg raise at above 130% MVC in rectus abdominis and 88% MVC in external oblique. Escamilla 2006 found a hanging knee-up with forearm straps gave the highest upper and lower rectus abdominis, oblique and latissimus dorsi activity of its exercises. No forearm EMG for hanging was found.

Citations:

- McGill S, Andersen J, Cannon J (2015). Muscle activity and spine load during anterior chain whole body linkage exercises: the body saw, hanging leg raise and walkout from a push-up. Journal of Sports Sciences 33(4):419-426. https://doi.org/10.1080/02640414.2014.946437
- Escamilla RF, Babb E, DeWitt R, Jew P, Kelleher P, Burnham T, Busch J, D'Anna K, Mowbray R, Imamura RT (2006). Electromyographic analysis of traditional and nontraditional abdominal exercises: implications for rehabilitation and training. Physical Therapy 86(5):656-671. https://pubmed.ncbi.nlm.nih.gov/16649890/

Notes. Hip flexors do much of the work and map to no skill. Lats and shoulder stabilisers hold the hang (left out). Forearms are supporting only because grip is the limiting isometric task; no %MVIC retrieved, so this is a judgement.

Verification. McGill 2015 added and confirmed (14 men, hanging straight leg raise): rectus abdominis above 130% MVC, external oblique 88% MVC, about 3000 N spine compression, the highest abdominal-wall challenge of the three tasks. This directly supports core as main. Escamilla 2006 confirmed but tested a hanging knee-up with forearm straps, not a hand hang: it gave the highest upper and lower rectus abdominis, internal oblique and latissimus dorsi activity among its exercises. Neither study measured forearm muscles, so forearms as supporting is unsupported; ExRx.net removed.

### 11. Seated Cable Row - Bar Grip

- Template id(s): F1D60854
- Proposed main: back
- Proposed supporting: biceps, forearms, shoulders
- Hevy's current tags: upper_back; lats, biceps, forearms
- Confidence: medium

Evidence. Lehman 2004: highest middle trapezius/rhomboid activity of the tasks tested occurred in the seated row, and the lat-to-biceps ratio was among the highest; biceps activity did not depend on exercise type. Fenwick 2009 (7 men) compared an inverted row, a standing bent-over row and a standing one-arm cable row (not a seated cable row) and found the bent-over row loaded the lumbar spine most and the inverted row least, so trunk-extensor work, which maps to back, varies by row style.

Citations:

- Lehman GJ, Buchan DD, Lundy A, Myers N, Nalborczyk A (2004). Variations in muscle activation levels during traditional latissimus dorsi weight training exercises: an experimental study. Dynamic Medicine 3:4. https://doi.org/10.1186/1476-5918-3-4
- Fenwick CMJ, Brown SHM, McGill SM (2009). Comparison of different rowing exercises: trunk muscle activation and lumbar spine motion, load, and stiffness. Journal of Strength and Conditioning Research 23(2):350-358. https://doi.org/10.1519/JSC.0b013e3181942019

Notes. Erector spinae isometric work is counted inside back. Posterior deltoid is supporting by inference from row kinematics; no %MVIC retrieved for the cable row.

Verification. Lehman 2004 confirmed (author list corrected, see the lat pulldown row): highest mid-trapezius/rhomboid activity occurred in the seated row, and biceps activity did not depend on exercise. Isometric holds, three muscle groups only. Fenwick 2009 confirmed (7 men) but did not test a seated cable row: it compared an inverted row (highest lat, upper-back and hip extensor activation, lowest lumbar load), a standing bent-over row (largest lumbar load) and a standing one-arm cable row. The unverified 'cable-trapezius comparison' claim was dropped. Posterior deltoid and forearm activity were not measured by either source.

### 12. Chest Supported Incline Row (Dumbbell)

- Template id(s): 914F3A96
- Proposed main: back
- Proposed supporting: biceps, forearms, shoulders
- Hevy's current tags: upper_back; lats, biceps, forearms
- Confidence: low

Evidence. No EMG study of the chest-supported dumbbell row was found. Bent-over and inverted row studies (Fenwick 2009) and seated row data (Lehman 2004) are the nearest evidence, giving back muscles as dominant and biceps as synergist. Support removes the trunk-extensor demand, so back here is mostly lats, rhomboids and trapezius.

Citations:

- Lehman GJ, Buchan DD, Lundy A, Myers N, Nalborczyk A (2004). Variations in muscle activation levels during traditional latissimus dorsi weight training exercises: an experimental study. Dynamic Medicine 3:4. https://doi.org/10.1186/1476-5918-3-4
- Fenwick CMJ, Brown SHM, McGill SM (2009). Comparison of different rowing exercises: trunk muscle activation and lumbar spine motion, load, and stiffness. Journal of Strength and Conditioning Research 23(2):350-358. https://doi.org/10.1519/JSC.0b013e3181942019

Notes. Posterior deltoid mapped to shoulders by inference. Hevy tags are retained for biceps and forearms; nothing is added beyond shoulders.

Verification. No chest-supported row EMG study was found. Lehman 2004 (seated row) and Fenwick 2009 (inverted, bent-over and one-arm cable rows; trunk-extensor activation was lowest in the inverted row) are indirect. Author list for Lehman corrected. ExRx.net removed. Posterior deltoid and forearms were not measured by either study.

### 13. Calf Press (Machine)

- Template id(s): 91237BDD
- Proposed main: calves
- Proposed supporting: none
- Hevy's current tags: calves
- Confidence: high

Evidence. Kinoshita 2023 (MRI, 14 adults, 12 weeks) showed gastrocnemius growth much greater with knee-extended (standing) than knee-flexed (seated) calf raises, and soleus growth similar (2.1% vs 2.9%). A leg-press-style calf press has the knee extended, so it lies on the favourable side for both muscles. One skill, so no supporting muscles are needed.

Citations:

- Kinoshita M, Maeo S, Kobayashi Y, Eihara Y, Ono M, Sato M, Sugiyama T, Kanehisa H, Isaka T (2023). Triceps surae muscle hypertrophy is greater after standing versus seated calf-raise training. Frontiers in Physiology 14:1272106. https://doi.org/10.3389/fphys.2023.1272106

Notes. Tibialis posterior and peroneals are minor stabilisers. If the machine is a seated knee-bent version, gastrocnemius contribution is reduced but both still map to calves.

Verification. Kinoshita 2023 confirmed (14 untrained adults, 12 weeks, 70% 1RM, MRI): standing (knee-extended) versus seated (knee-flexed) volume change lateral gastrocnemius 12.4% vs 1.7%, medial gastrocnemius 9.2% vs 0.6%, whole triceps surae 5.6% vs 2.1%, soleus 2.1% vs 2.9% (similar). [ASSUMPTION: the Hevy 'Calf Press (Machine)' is performed knee-extended; a knee-flexed seated version would still grow the soleus but gastrocnemius growth was not significant.] The study tested calf raises, not a machine calf press, and calves is a single skill, so the row stands.

### 14. Incline Bench Press (Barbell)

- Template id(s): 50DFDFAB
- Proposed main: chest, triceps
- Proposed supporting: shoulders
- Hevy's current tags: chest; triceps, shoulders
- Confidence: medium

Evidence. Rodriguez-Ridao 2020 (30 trained adults, 60% 1RM) found upper pectoralis activity peaked at 30 degrees, mid and lower pectoralis were higher flat, anterior deltoid was highest at 60 degrees and triceps (medial head) was similar at every angle. Trebs 2010 (15 men) found clavicular pectoralis greater at 44 and 56 degrees than flat, sternocostal head greater flat, and anterior deltoid greater at 28 degrees and above. Stastny 2017 does not cover incline presses (it excluded them) and is no longer cited here.

Citations:

- Rodríguez-Ridao D, Antequera-Vique JA, Martín-Fuentes I, Muyor JM (2020). Effect of Five Bench Inclinations on the Electromyographic Activity of the Pectoralis Major, Anterior Deltoid, and Triceps Brachii during the Bench Press Exercise. International Journal of Environmental Research and Public Health 17(19):7339. https://doi.org/10.3390/ijerph17197339
- Trebs AA, Brandenburg JP, Pitney WA (2010). An electromyography analysis of 3 muscles surrounding the shoulder joint during the performance of a chest press exercise at several angles. Journal of Strength and Conditioning Research 24(7):1925-1930. https://doi.org/10.1519/JSC.0b013e3181ddfae7

Notes. At steeper angles (45+) shoulders could be argued as co-main; at the usual 30 degrees chest/triceps main with shoulders supporting is kept consistent with the flat bench. Pectoralis minor and serratus left out.

Verification. The previous sole citation, Stastny 2017, does not cover incline pressing (it excluded studies comparing bench inclinations), so the earlier incline claims were not supported by it. Replaced with Rodriguez-Ridao 2020 (30 trained adults, 60% 1RM, five angles): upper pectoralis peak at 30 degrees, mid and lower pectoralis higher at 0 degrees, anterior deltoid highest at 60 degrees, triceps (medial head) similar at all angles. Trebs 2010 (15 men, 70% 1RM at 0, 28, 44 and 56 degrees) also confirmed: clavicular pectoralis greater at 44 and 56 degrees than flat, sternocostal head greater when flat, anterior deltoid greater at 28, 44 and 56 degrees than flat. Neither compares muscles against each other, so triceps as co-main rests on the flat-bench review.

### 15. Romanian Deadlift (Dumbbell and Barbell)

- Template id(s): 72CFFAD5, 2B4B7310
- Proposed main: hamstrings, glutes
- Proposed supporting: back
- Hevy's current tags: hamstrings; glutes, lower_back, upper_back, lats
- Confidence: medium

Evidence. Coratella 2022 (10 bodybuilders, 80% 1RM) recorded gluteus maximus, biceps femoris, semitendinosus and erector spinae in all variants: semitendinosus activity was higher in the Romanian than the stiff-leg deadlift, gluteus maximus higher in stiff-leg, with no biceps femoris difference. Schoenfeld 2015 (10 trained men, 8RM; abstract checked) found lower-hamstring activity was greater in the lying leg curl than the stiff-legged deadlift, supporting regional targeting; the abstract does not report the upper-hamstring result. Maeo 2021 shows hamstring growth favours long-length training, which describes the Romanian deadlift's lengthened bottom position [ASSUMPTION: transfer from curl to hinge].

Citations:

- Coratella G, Tornatore G, Longo S, Esposito F, Cè E (2022). An Electromyographic Analysis of Romanian, Step-Romanian, and Stiff-Leg Deadlift: Implication for Resistance Training. International Journal of Environmental Research and Public Health 19(3):1903. https://doi.org/10.3390/ijerph19031903
- Schoenfeld BJ, Contreras B, Tiryaki-Sonmez G, Wilson JM, Kolber MJ, Peterson MD (2015). Regional differences in muscle activation during hamstrings exercise. Journal of Strength and Conditioning Research 29(1):159-164. https://doi.org/10.1519/JSC.0000000000000598
- Maeo S, Huang M, Wu Y, Sakurai H, Kusagawa Y, Sugiyama T, Kanehisa H, Isaka T (2021). Greater Hamstrings Muscle Hypertrophy but Similar Damage Protection after Training at Long versus Short Muscle Lengths. Medicine & Science in Sports & Exercise 53(4):825-837. https://doi.org/10.1249/MSS.0000000000002523

Notes. Erector spinae are strongly active but isometric; lats and upper back are stabilisers at low activation and are folded into the single back supporting entry. Adductor magnus is a hip extensor in this lift (unmapped). Both templates (dumbbell and barbell) share one row.

Verification. Coratella 2022 confirmed (10 bodybuilders, 80% 1RM, normalised RMS rather than %MVIC): Romanian deadlift semitendinosus greater than stiff-leg (ES 1.38), gluteus maximus greater in stiff-leg than Romanian (ES 0.99), step-Romanian highest, biceps femoris no difference between variants. It does not rank hamstrings against glutes or erector spinae, so the main/supporting split is a judgement. Schoenfeld 2015 confirmed at abstract level only (10 resistance-trained men, 8RM): lying leg curl gave greater lower lateral and lower medial hamstring activation than the stiff-leg deadlift; the abstract does not report the earlier claim that upper-hamstring activity was similar, so that was removed. Maeo 2021 is a leg-curl study; transfer to the hinge is an inference.

### 16. Overhead Press (Barbell), standing

- Template id(s): 7B8D84E8
- Proposed main: shoulders
- Proposed supporting: triceps
- Hevy's current tags: shoulders; triceps, abdominals
- Confidence: medium

Evidence. Saeterbakken and Fimland 2013 (15 men, 80% 1RM) found the barbell press gave about 39% higher triceps activity than the standing dumbbell press, and standing raised posterior deltoid activity about 25% over seated. Anterior deltoid was higher with dumbbells (about 15%). They report relative differences rather than %MVIC.

Citations:

- Saeterbakken AH, Fimland MS (2013). Effects of body position and loading modality on muscle activity and strength in shoulder presses. Journal of Strength and Conditioning Research 27(7):1824-1831. https://doi.org/10.1519/JSC.0b013e318276b873

Notes. Core, erector spinae and glutes are isometric stabilisers when standing, so abdominals are dropped from Hevy's list. Upper trapezius assists scapular upward rotation and maps to back at low weight; omitted.

Verification. Saeterbakken and Fimland 2013 confirmed: standing barbell press gave about 39% greater triceps activity than standing dumbbell press, and standing gave about 25% greater posterior deltoid activity than seated barbell. The study reports relative differences only and does not rank deltoids against triceps, so deltoid as main and triceps as supporting rests on anatomy and on the weaker shoulder-press data in Campos 2020 (see the dumbbell press row).

### 17. Triceps Pushdown

- Template id(s): 93A552C6
- Proposed main: triceps
- Proposed supporting: none
- Hevy's current tags: triceps
- Confidence: high

Evidence. Maeo 2023 (21 adults, 12 weeks, MRI) trained cable elbow extension in neutral versus overhead arm positions: both increased triceps size, with the overhead position producing about 1.4 times more, mainly in the long head. A pushdown is the neutral (arm-at-side) condition, so it grows the triceps, though not the long head to the same degree.

Citations:

- Maeo S, Wu Y, Huang M, Sakurai H, Kusagawa Y, Sugiyama T, Kanehisa H, Isaka T (2023). Triceps brachii hypertrophy is substantially greater after elbow extension training performed in the overhead versus neutral arm position. European Journal of Sport Science 23(7):1240-1250. https://doi.org/10.1080/17461391.2022.2100279

Notes. Anconeus and forearm muscles are minor. Latissimus dorsi pushes down on the arm statically (omitted).

Verification. Maeo 2023 confirmed (21 adults, 12 weeks, cable elbow extension 90-0 degrees, MRI): whole triceps volume +19.9% overhead versus +13.9% neutral (1.4-fold), long head +28.5% vs +19.6%. [ASSUMPTION: a pushdown corresponds to the neutral arm position.] Both positions grew the triceps substantially, so triceps as the sole skill is supported.

### 18. Seated Overhead Press (Dumbbell)

- Template id(s): 9930DF71
- Proposed main: shoulders
- Proposed supporting: triceps
- Hevy's current tags: shoulders; triceps
- Confidence: medium

Evidence. Saeterbakken and Fimland 2013: seated dumbbell press anterior deltoid was about 11% above seated barbell and posterior deltoid about 24% lower than standing; triceps higher in barbell variants. Seated removes stabilisation load, so the prime-mover mapping is the same as for the standing dumbbell press.

Citations:

- Saeterbakken AH, Fimland MS (2013). Effects of body position and loading modality on muscle activity and strength in shoulder presses. Journal of Strength and Conditioning Research 27(7):1824-1831. https://doi.org/10.1519/JSC.0b013e318276b873

Notes. Same caveat as row 5 about triceps being a possible second main.

Verification. Saeterbakken and Fimland 2013 confirmed: seated barbell anterior deltoid about 11% lower than seated dumbbell, posterior deltoid about 24% lower seated than standing dumbbell. Triceps was higher in the standing barbell than standing dumbbell press (about 39%); the abstract does not give a seated triceps comparison. No triceps-versus-deltoid ranking.

### 19. Bicep Curl (Machine)

- Template id(s): AF328E3D
- Proposed main: biceps
- Proposed supporting: forearms
- Hevy's current tags: biceps
- Confidence: low

Evidence. Marcolin 2018 (12 participants, 10 reps at 65% 1RM) recorded biceps brachii and brachioradialis during dumbbell, barbell and EZ-bar curls; both were active in all variants and higher for the EZ than the dumbbell curl in the whole range and eccentric phase. The abstract gives no percentages. Machine preacher-style curls follow the same elbow flexion pattern with less wrist and shoulder involvement.

Citations:

- Marcolin G, Panizzolo FA, Petrone N, Moro T, Grigoletto D, Piccolo D, Paoli A (2018). Differences in electromyographic activity of biceps brachii and brachioradialis while performing three variants of curl. PeerJ 6:e5165. https://doi.org/10.7717/peerj.5165

Notes. Brachialis is deep and is not recorded by surface EMG; it is lumped with biceps by function. Forearms as supporting rests on brachioradialis. Evidence is for free-weight curls, not the machine.

Verification. Marcolin 2018 confirmed but the previous author list was wrong (real list: Marcolin, Panizzolo, Petrone, Moro, Grigoletto, Piccolo, Paoli). 12 participants, 10 reps at 65% 1RM, dumbbell, straight-bar and EZ-bar curls: biceps brachii and brachioradialis both active, higher with EZ than dumbbell curl in whole-range and eccentric phases, and brachioradialis higher in the concentric phase with EZ than dumbbell. The abstract gives no %MVIC and no machine curl was tested; forearms as supporting rests on brachioradialis only. Confidence lowered from medium to low.

### 20. Lying Leg Curl (Machine)

- Template id(s): B8127AD1
- Proposed main: hamstrings
- Proposed supporting: calves
- Hevy's current tags: hamstrings; calves
- Confidence: medium

Evidence. Maeo 2021 (MRI, 12 weeks) found whole-hamstring growth of 9.3% from prone curls versus 14.1% from seated curls, so prone curls clearly grow the hamstrings. Schoenfeld 2015 found lying leg curl lower-lateral and lower-medial hamstring EMG significantly greater than a stiff-leg deadlift (abstract gives no magnitude).

Citations:

- Maeo S, Huang M, Wu Y, Sakurai H, Kusagawa Y, Sugiyama T, Kanehisa H, Isaka T (2021). Greater Hamstrings Muscle Hypertrophy but Similar Damage Protection after Training at Long versus Short Muscle Lengths. Medicine & Science in Sports & Exercise 53(4):825-837. https://doi.org/10.1249/MSS.0000000000002523
- Schoenfeld BJ, Contreras B, Tiryaki-Sonmez G, Wilson JM, Kolber MJ, Peterson MD (2015). Regional differences in muscle activation during hamstrings exercise. Journal of Strength and Conditioning Research 29(1):159-164. https://doi.org/10.1519/JSC.0000000000000598

Notes. Gastrocnemius is a knee flexor and co-contracts, but no %MVIC was found for leg-curl calves, so calves as supporting is low confidence and could be dropped. Popliteus and sartorius/gracilis minor.

Verification. Maeo 2021 confirmed at full text (20 adults, 12 weeks, 70% 1RM, MRI): whole-hamstring volume +14.1% with seated curls versus +9.3% with prone (lying) curls (ANCOVA-adjusted), so prone curls clearly grow the hamstrings though less than seated curls. Schoenfeld 2015 confirmed at abstract level: lying leg curl produced greater lower lateral and lower medial hamstring activation than the stiff-leg deadlift; the abstract gives no magnitude, so 'far higher' is not verifiable. Neither study measured gastrocnemius, so calves as supporting has no evidence. Confidence lowered from high to medium.

### 21. Plank

- Template id(s): C6C9B8A0
- Proposed main: core
- Proposed supporting: none
- Hevy's current tags: abdominals
- Confidence: low

Evidence. An unpublished master's thesis (Clark 2015; 19 analysed participants) measured rectus abdominis 30.2 +/- 26.0 %MVIC, external oblique 29.7 +/- 14.0 and anterior deltoid 42.0 +/- 20.9 in the forearm plank (straight-arm planks lower). Byrne 2014 (21 participants) found floor-plank abdominal activation rose when the arms or feet were suspended. Activity is modest, but all of it falls within the single core skill.

Citations:

- Byrne JM, Bishop NS, Caines AM, Crane KA, Feaver AM, Pearcey GE (2014). Effect of using a suspension training system on muscle activation during the performance of a front plank exercise. Journal of Strength and Conditioning Research 28(11):3049-3055. https://doi.org/10.1519/JSC.0000000000000510
- Clark JR (2015). Effects of the JAQBLOQ Forearm and Straight Arm Plank on Core Muscle Activation (unpublished MSEd thesis, Old Dominion University; n=19 analysed). Old Dominion University HMS theses & dissertations, no. 106. https://digitalcommons.odu.edu/hms_etds/106

Notes. Gluteus maximus and serratus are stabilisers at low load and are left out; the anterior deltoid was as active as the abdominals in the thesis (42% MVIC) and is also left out. Activation rises sharply in plank variations with arm or leg movement or on a ball.

Verification. The previous Escamilla 2006 citation did not test a plank and was removed. Clark 2015 is an unpublished master's thesis (not peer reviewed), confirmed at its repository page: 19 analysed participants, 30-second holds, forearm plank rectus abdominis 30.2 +/- 26.0, external oblique 29.7 +/- 14.0 and anterior deltoid 42.0 +/- 20.9 %MVIC. The anterior deltoid was therefore as active as or more active than the abdominals, which the row's 'shoulders are low-load stabilisers' note ignored. Added Byrne 2014 (21 participants): floor plank activated rectus abdominis, external oblique, rectus femoris and serratus anterior, and suspended variants raised abdominal activity; amplitude-normalised, no %MVIC in the abstract. Confidence lowered from medium to low.

## Summary table

| id(s) | title | main | supporting | confidence |
|---|---|---|---|---|
| 56808FD2 | Pull Up (Band) | back | biceps, forearms, shoulders | medium |
| C6272009 | Deadlift (Barbell), conventional | back, glutes | hamstrings, quads | low |
| 6FCD7755 | Chest Dip | chest, triceps | shoulders | low |
| 79D0BB3A | Bench Press (Barbell) | chest, triceps | shoulders | high |
| 878CD1D0 | Shoulder Press (Dumbbell), standing or unspecified | shoulders | triceps | medium |
| 6A6C31A5 | Lat Pulldown (Cable) | back | biceps, forearms, shoulders | medium |
| 2982AA23 | Russian Twist (Weighted) | core | - | low |
| D04AC939 | Squat (Barbell), back squat | quads, glutes | hamstrings | low |
| 3D0C7C75 | Goblet Squat | quads | glutes | low |
| F8356514 | Hanging Leg Raise | core | forearms | low |
| F1D60854 | Seated Cable Row - Bar Grip | back | biceps, forearms, shoulders | medium |
| 914F3A96 | Chest Supported Incline Row (Dumbbell) | back | biceps, forearms, shoulders | low |
| 91237BDD | Calf Press (Machine) | calves | - | high |
| 50DFDFAB | Incline Bench Press (Barbell) | chest, triceps | shoulders | medium |
| 72CFFAD5, 2B4B7310 | Romanian Deadlift (Dumbbell and Barbell) | hamstrings, glutes | back | medium |
| 7B8D84E8 | Overhead Press (Barbell), standing | shoulders | triceps | medium |
| 93A552C6 | Triceps Pushdown | triceps | - | high |
| 9930DF71 | Seated Overhead Press (Dumbbell) | shoulders | triceps | medium |
| AF328E3D | Bicep Curl (Machine) | biceps | forearms | low |
| B8127AD1 | Lying Leg Curl (Machine) | hamstrings | calves | medium |
| C6C9B8A0 | Plank | core | - | low |

## Gaps

No peer-reviewed EMG or training study was found for: weighted Russian twist (only machine torso-twist and V-sit studies), chest-supported dumbbell row, forearm involvement in hanging leg raises, machine bicep curl (free-weight curls only), gluteal involvement in goblet squats, calf involvement in lying leg curls, and the chest-versus-triceps split in parallel-bar dips (McKenzie 2022 reports raw mV only). Those rows lean on inference from related exercises. Rows whose confidence was lowered after verification: conventional deadlift (medium to low), back squat (medium to low), machine bicep curl (medium to low), plank (medium to low), lying leg curl (high to medium).
