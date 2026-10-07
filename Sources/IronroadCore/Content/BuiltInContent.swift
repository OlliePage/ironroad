// Generated from content/ironroad-content.sqlite by the content check
// (python3 tools/content/content.py check). Do not edit by hand.
enum BuiltInContent {
    static let json = ##"""
    {
      "diaries" : [
        {
          "icon" : "barbell",
          "id" : "barbell",
          "motto" : "The big lifts on the bar.",
          "name" : "Barbell",
          "position" : 1
        },
        {
          "icon" : "rings",
          "id" : "calisthenics",
          "motto" : "Your own body is the weight.",
          "name" : "Calisthenics",
          "position" : 3
        },
        {
          "icon" : "shield",
          "id" : "core",
          "motto" : "Everything passes through the middle.",
          "name" : "Core",
          "position" : 4
        },
        {
          "icon" : "dumbbell",
          "id" : "dumbbell",
          "motto" : "Two bells, two sides.",
          "name" : "Dumbbell",
          "position" : 2
        },
        {
          "icon" : "hills",
          "id" : "hills",
          "motto" : "What goes up.",
          "name" : "Hills",
          "position" : 6
        },
        {
          "icon" : "lotus",
          "id" : "mobility",
          "motto" : "Supple joints, steady practice.",
          "name" : "Mobility",
          "position" : 8
        },
        {
          "icon" : "road",
          "id" : "road",
          "motto" : "Distance and pace on foot.",
          "name" : "Road",
          "position" : 5
        },
        {
          "icon" : "water",
          "id" : "water",
          "motto" : "Swim, row, paddle.",
          "name" : "Water",
          "position" : 7
        }
      ],
      "movements" : [
        {
          "anyTitle" : false,
          "exactTitles" : "Ab Wheel",
          "id" : "ab-wheel",
          "types" : "reps_only"
        },
        {
          "anyOf" : "(barbell)",
          "anyTitle" : false,
          "exactTitles" : "Front Squat|Full Squat|Zercher Squat|Overhead Squat|Clean|Clean Pull|Clean and Jerk|Clean and Press|Hang Clean|Hang Snatch|Power Clean|Power Snatch|Snatch|Split Jerk|Sumo Deadlift|Straight Leg Deadlift|Push Press|Deadlift High Pull|Rack Pull|Jump Shrug|Press Under",
          "id" : "barbell-any",
          "types" : "weight_reps"
        },
        {
          "allOf" : "bench press|barbell",
          "anyTitle" : false,
          "id" : "bench",
          "noneOf" : "incline|decline|close grip",
          "primaryMuscles" : "chest",
          "types" : "weight_reps"
        },
        {
          "anyTitle" : true,
          "excludedPrimaryMuscles" : "cardio|other",
          "id" : "bodyweight-any",
          "noneOf" : "assisted|band|negative|kipping|bench dip|kneeling push",
          "types" : "bodyweight_reps|bodyweight_weighted|reps_only"
        },
        {
          "anyTitle" : true,
          "id" : "core-any",
          "primaryMuscles" : "abdominals",
          "types" : "duration|reps_only|weight_reps|bodyweight_reps|bodyweight_weighted"
        },
        {
          "allOf" : "deadlift|barbell",
          "anyTitle" : false,
          "id" : "deadlift",
          "noneOf" : "romanian|stiff|sumo|deficit|trap bar|hex|single leg|rdl|high pull",
          "primaryMuscles" : "glutes|hamstrings|lower_back",
          "types" : "weight_reps"
        },
        {
          "anyOf" : "chest dip|triceps dip|ring dips",
          "anyTitle" : false,
          "id" : "dip",
          "noneOf" : "assisted|weighted|floor|bench|seated|machine",
          "types" : "bodyweight_reps|reps_only"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Dragon Flag",
          "id" : "dragon-flag",
          "types" : "reps_only"
        },
        {
          "anyOf" : "dumbbell",
          "anyTitle" : false,
          "exactTitles" : "Goblet Squat|Concentration Curl|Cross Body Hammer Curl|Reverse Grip Concentration Curl",
          "id" : "dumbbell-any",
          "types" : "weight_reps"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Bench Press (Dumbbell)",
          "id" : "dumbbell-bench",
          "types" : "weight_reps"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Arnold Press (Dumbbell)|Overhead Press (Dumbbell)|Seated Overhead Press (Dumbbell)|Shoulder Press (Dumbbell)",
          "id" : "dumbbell-press",
          "types" : "weight_reps"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Bent Over Row (Dumbbell)|Chest Supported Incline Row (Dumbbell)|Dumbbell Row|Seal Row (Dumbbell)",
          "id" : "dumbbell-row",
          "types" : "weight_reps"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Front Lever Hold",
          "id" : "front-lever",
          "types" : "duration"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Handstand Hold",
          "id" : "handstand",
          "types" : "duration"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Dead Hang",
          "id" : "hang",
          "types" : "duration"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Hanging Leg Raise",
          "id" : "hanging-leg-raise",
          "types" : "reps_only"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Hanging Leg Raise|Toes to Bar",
          "id" : "hanging-raise",
          "types" : "reps_only"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "L-Sit Hold",
          "id" : "l-sit",
          "types" : "duration"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Muscle Up",
          "id" : "muscle-up",
          "types" : "bodyweight_reps|reps_only"
        },
        {
          "allOf" : "barbell",
          "anyOf" : "overhead press|military press",
          "anyTitle" : false,
          "id" : "overhead-press",
          "noneOf" : "seated|push press",
          "primaryMuscles" : "shoulders",
          "types" : "weight_reps"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Pistol Squat",
          "id" : "pistol-squat",
          "types" : "bodyweight_reps|reps_only"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Plank",
          "id" : "plank",
          "types" : "duration"
        },
        {
          "anyOf" : "pull up|pull-up|pullup|chin up|chin-up|chinup",
          "anyTitle" : false,
          "id" : "pull-or-chin-up",
          "noneOf" : "assisted|weighted|band|machine|negative|kipping|scapular",
          "types" : "bodyweight_reps|reps_only"
        },
        {
          "anyOf" : "pull up|pull-up|pullup",
          "anyTitle" : false,
          "id" : "pull-up",
          "noneOf" : "assisted|weighted|band|machine|negative|kipping|scapular|chin",
          "types" : "bodyweight_reps|reps_only"
        },
        {
          "anyOf" : "push up|pushup|push-up",
          "anyTitle" : false,
          "id" : "push-up",
          "noneOf" : "kneeling|incline|pike|plank|handstand|weighted|knee",
          "types" : "bodyweight_reps|reps_only"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Side Plank",
          "id" : "side-plank",
          "types" : "duration"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Bulgarian Split Squat (Dumbbell)|Curtsy Lunge (Dumbbell)|Dumbbell Step Up|Lunge (Dumbbell)|Reverse Lunge (Dumbbell)|Split Squat (Dumbbell)",
          "id" : "single-leg-loaded",
          "types" : "weight_reps"
        },
        {
          "allOf" : "squat|barbell",
          "anyTitle" : false,
          "id" : "squat",
          "noneOf" : "front|box|pause|hack|split|bulgarian|goblet|zercher|overhead|belt",
          "primaryMuscles" : "quadriceps",
          "types" : "weight_reps"
        },
        {
          "allOf" : "bench press|barbell",
          "anyTitle" : false,
          "id" : "standard-bench-press",
          "noneOf" : "incline|decline|close grip|wide grip|feet up",
          "note" : "Strict strength-standard variants; captured Hevy identities retain their original movement.",
          "primaryMuscles" : "chest",
          "types" : "weight_reps"
        },
        {
          "allOf" : "deadlift|barbell",
          "anyTitle" : false,
          "id" : "standard-deadlift",
          "noneOf" : "romanian|stiff|sumo|deficit|trap bar|hex|single leg|rdl",
          "note" : "Strict strength-standard variants; captured Hevy identities retain their original movement.",
          "primaryMuscles" : "glutes|lower_back|hamstrings",
          "types" : "weight_reps"
        },
        {
          "allOf" : "barbell",
          "anyOf" : "overhead press|military press",
          "anyTitle" : false,
          "id" : "standard-overhead-press",
          "noneOf" : "seated|push press",
          "note" : "Strict strength-standard variants; captured Hevy identities retain their original movement.",
          "primaryMuscles" : "shoulders",
          "types" : "weight_reps"
        },
        {
          "anyOf" : "pull up|pull-up|pullup",
          "anyTitle" : false,
          "id" : "standard-pull-up",
          "noneOf" : "assisted|weighted|band|machine|negative|chin|kipping|scapular|wide|ring|sternum",
          "note" : "Strict strength-standard variants; captured Hevy identities retain their original movement.",
          "primaryMuscles" : "lats|upper_back",
          "types" : "bodyweight_reps|reps_only"
        },
        {
          "allOf" : "squat|barbell",
          "anyTitle" : false,
          "id" : "standard-squat",
          "noneOf" : "front|box|pause|hack|split|bulgarian|goblet|zercher|sumo",
          "note" : "Strict strength-standard variants; captured Hevy identities retain their original movement.",
          "primaryMuscles" : "quadriceps",
          "types" : "weight_reps"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Toes to Bar",
          "id" : "toes-to-bar",
          "types" : "reps_only"
        },
        {
          "anyOf" : "single arm|single leg|one arm|split squat|lunge|step up|pistol|curtsy|dumbbell row|landmine press",
          "anyTitle" : false,
          "id" : "unilateral",
          "noneOf" : "assisted",
          "types" : "bodyweight_weighted|reps_only|short_distance_weight|weight_reps"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Chest Dip (Weighted)|Triceps Dip (Weighted)",
          "id" : "weighted-dip",
          "types" : "bodyweight_weighted"
        },
        {
          "anyTitle" : false,
          "exactTitles" : "Pull Up (Weighted)|Chin Up (Weighted)",
          "id" : "weighted-pull-or-chin-up",
          "types" : "bodyweight_weighted"
        }
      ],
      "rewards" : [
        {
          "diaryID" : "barbell",
          "itemID" : "lamp_lesser",
          "quantity" : 1,
          "tier" : "easy"
        },
        {
          "diaryID" : "barbell",
          "itemID" : "knurled_tabard",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "barbell",
          "itemID" : "lamp_radiant",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "barbell",
          "itemID" : "lamp_greater",
          "quantity" : 1,
          "tier" : "hard"
        },
        {
          "diaryID" : "barbell",
          "itemID" : "lamp_standard",
          "quantity" : 1,
          "tier" : "medium"
        },
        {
          "diaryID" : "calisthenics",
          "itemID" : "lamp_lesser",
          "quantity" : 1,
          "tier" : "easy"
        },
        {
          "diaryID" : "calisthenics",
          "itemID" : "chalked_cape",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "calisthenics",
          "itemID" : "lamp_radiant",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "calisthenics",
          "itemID" : "lamp_greater",
          "quantity" : 1,
          "tier" : "hard"
        },
        {
          "diaryID" : "calisthenics",
          "itemID" : "lamp_standard",
          "quantity" : 1,
          "tier" : "medium"
        },
        {
          "diaryID" : "core",
          "itemID" : "lamp_lesser",
          "quantity" : 1,
          "tier" : "easy"
        },
        {
          "diaryID" : "core",
          "itemID" : "lamp_radiant",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "core",
          "itemID" : "lamp_greater",
          "quantity" : 1,
          "tier" : "hard"
        },
        {
          "diaryID" : "core",
          "itemID" : "lamp_standard",
          "quantity" : 1,
          "tier" : "medium"
        },
        {
          "diaryID" : "dumbbell",
          "itemID" : "lamp_lesser",
          "quantity" : 1,
          "tier" : "easy"
        },
        {
          "diaryID" : "dumbbell",
          "itemID" : "lamp_radiant",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "dumbbell",
          "itemID" : "twinbell_bracers",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "dumbbell",
          "itemID" : "lamp_greater",
          "quantity" : 1,
          "tier" : "hard"
        },
        {
          "diaryID" : "dumbbell",
          "itemID" : "lamp_standard",
          "quantity" : 1,
          "tier" : "medium"
        },
        {
          "diaryID" : "hills",
          "itemID" : "lamp_lesser",
          "quantity" : 1,
          "tier" : "easy"
        },
        {
          "diaryID" : "hills",
          "itemID" : "lamp_radiant",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "hills",
          "itemID" : "summit_hood",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "hills",
          "itemID" : "lamp_greater",
          "quantity" : 1,
          "tier" : "hard"
        },
        {
          "diaryID" : "hills",
          "itemID" : "lamp_standard",
          "quantity" : 1,
          "tier" : "medium"
        },
        {
          "diaryID" : "mobility",
          "itemID" : "lamp_lesser",
          "quantity" : 1,
          "tier" : "easy"
        },
        {
          "diaryID" : "mobility",
          "itemID" : "lamp_radiant",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "mobility",
          "itemID" : "lotus_band",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "mobility",
          "itemID" : "lamp_greater",
          "quantity" : 1,
          "tier" : "hard"
        },
        {
          "diaryID" : "mobility",
          "itemID" : "lamp_standard",
          "quantity" : 1,
          "tier" : "medium"
        },
        {
          "diaryID" : "road",
          "itemID" : "lamp_lesser",
          "quantity" : 1,
          "tier" : "easy"
        },
        {
          "diaryID" : "road",
          "itemID" : "lamp_radiant",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "road",
          "itemID" : "mile_eaters_leggings",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "road",
          "itemID" : "lamp_greater",
          "quantity" : 1,
          "tier" : "hard"
        },
        {
          "diaryID" : "road",
          "itemID" : "lamp_standard",
          "quantity" : 1,
          "tier" : "medium"
        },
        {
          "diaryID" : "water",
          "itemID" : "lamp_lesser",
          "quantity" : 1,
          "tier" : "easy"
        },
        {
          "diaryID" : "water",
          "itemID" : "lamp_radiant",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "water",
          "itemID" : "tidewater_amulet",
          "quantity" : 1,
          "tier" : "elite"
        },
        {
          "diaryID" : "water",
          "itemID" : "lamp_greater",
          "quantity" : 1,
          "tier" : "hard"
        },
        {
          "diaryID" : "water",
          "itemID" : "lamp_standard",
          "quantity" : 1,
          "tier" : "medium"
        }
      ],
      "schemaVersion" : 1,
      "tasks" : [
        {
          "checkKind" : "log_lift",
          "diaryID" : "barbell",
          "id" : "barbell.easy.bench-press",
          "movement" : "bench",
          "position" : 1,
          "text" : "Log a working set of the barbell bench press.",
          "tier" : "easy"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "barbell",
          "id" : "barbell.easy.deadlift",
          "movement" : "deadlift",
          "position" : 3,
          "text" : "Log a working set of the barbell deadlift.",
          "tier" : "easy"
        },
        {
          "checkKind" : "distinct_lifts",
          "count" : 5,
          "diaryID" : "barbell",
          "id" : "barbell.easy.five-lifts",
          "movement" : "barbell-any",
          "position" : 5,
          "text" : "Log five different barbell lifts.",
          "tier" : "easy"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "barbell",
          "id" : "barbell.easy.overhead-press",
          "movement" : "overhead-press",
          "position" : 4,
          "text" : "Log a working set of the barbell overhead press.",
          "tier" : "easy"
        },
        {
          "checkKind" : "volume_in_one_sitting",
          "diaryID" : "barbell",
          "id" : "barbell.easy.sitting-5000kg",
          "kilograms" : 5000,
          "movement" : "barbell-any",
          "position" : 6,
          "text" : "Move 5,000 kg on the bar in one sitting.",
          "tier" : "easy"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "barbell",
          "id" : "barbell.easy.squat",
          "movement" : "squat",
          "position" : 2,
          "text" : "Log a working set of the barbell back squat.",
          "tier" : "easy"
        },
        {
          "bodyMassRatio" : 1.75,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.elite.bench-175pc",
          "movement" : "bench",
          "position" : 5,
          "text" : "Reach an estimated one-rep max of 1.75 × body mass on the bench press.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 2.75,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.elite.deadlift-275pc",
          "movement" : "deadlift",
          "position" : 3,
          "text" : "Reach an estimated one-rep max of 2.75 × body mass on the deadlift.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 1.1,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.elite.overhead-press-110pc",
          "movement" : "overhead-press",
          "position" : 4,
          "text" : "Reach an estimated one-rep max of 1.1 × body mass on the overhead press.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 2.25,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.elite.squat-225pc",
          "movement" : "squat",
          "position" : 2,
          "text" : "Reach an estimated one-rep max of 2.25 × body mass on the squat.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 1,
          "checkKind" : "estimated_max_with_rep_limit",
          "detail" : "Use a working set of 2–10 repetitions and a recorded body mass.",
          "diaryID" : "barbell",
          "id" : "barbell.elite.standard-overhead-100pc",
          "movement" : "standard-overhead-press",
          "position" : 7,
          "repetitions" : 10,
          "text" : "Reach an estimated one-rep max of your body mass on the overhead press.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 6.5,
          "checkKind" : "estimated_total",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.elite.total-650pc",
          "movements" : "squat|bench|deadlift",
          "position" : 1,
          "text" : "Reach a barbell total of 6.5 × body mass.",
          "tier" : "elite"
        },
        {
          "checkKind" : "total_volume",
          "diaryID" : "barbell",
          "id" : "barbell.elite.volume-2500000kg",
          "kilograms" : 2500000,
          "movement" : "barbell-any",
          "position" : 6,
          "text" : "Move 2,500,000 kg on the bar in all.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 1.25,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.hard.bench-125pc",
          "movement" : "bench",
          "position" : 3,
          "text" : "Reach an estimated one-rep max of 1.25 × body mass on the bench press.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 1.5,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.hard.bench-150pc",
          "movement" : "bench",
          "position" : 7,
          "text" : "Reach an estimated one-rep max of 1.5 × body mass on the bench press.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 2.25,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.hard.deadlift-225pc",
          "movement" : "deadlift",
          "position" : 5,
          "text" : "Reach an estimated one-rep max of 2.25 × body mass on the deadlift.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 0.8,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.hard.overhead-press-80pc",
          "movement" : "overhead-press",
          "position" : 2,
          "text" : "Reach an estimated one-rep max of 0.8 × body mass on the overhead press.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 1.75,
          "checkKind" : "estimated_max",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.hard.squat-175pc",
          "movement" : "squat",
          "position" : 4,
          "text" : "Reach an estimated one-rep max of 1.75 × body mass on the squat.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 2,
          "checkKind" : "estimated_max_with_rep_limit",
          "detail" : "Use a working set of 2–10 repetitions and a recorded body mass.",
          "diaryID" : "barbell",
          "id" : "barbell.hard.standard-deadlift-200pc",
          "movement" : "standard-deadlift",
          "position" : 8,
          "repetitions" : 10,
          "text" : "Reach an estimated one-rep max of 2 × body mass on the deadlift.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 5,
          "checkKind" : "estimated_total",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.hard.total-500pc",
          "movements" : "squat|bench|deadlift",
          "position" : 1,
          "text" : "Reach a barbell total of 5 × body mass.",
          "tier" : "hard"
        },
        {
          "checkKind" : "total_volume",
          "diaryID" : "barbell",
          "id" : "barbell.hard.volume-1000000kg",
          "kilograms" : 1000000,
          "movement" : "barbell-any",
          "position" : 6,
          "text" : "Move 1,000,000 kg on the bar in all.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 0.75,
          "checkKind" : "load_for_reps",
          "detail" : "Against your body mass on the day of the set.",
          "diaryID" : "barbell",
          "id" : "barbell.medium.bench-75pc-x5",
          "movement" : "bench",
          "position" : 2,
          "repetitions" : 5,
          "text" : "Bench press three quarters of your body mass for five repetitions in one set.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 1.25,
          "checkKind" : "load_for_reps",
          "detail" : "Against your body mass on the day of the set.",
          "diaryID" : "barbell",
          "id" : "barbell.medium.deadlift-125pc-x5",
          "movement" : "deadlift",
          "position" : 4,
          "repetitions" : 5,
          "text" : "Deadlift 1.25 × your body mass for five repetitions in one set.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 0.5,
          "checkKind" : "load_for_reps",
          "detail" : "Against your body mass on the day of the set.",
          "diaryID" : "barbell",
          "id" : "barbell.medium.overhead-press-50pc-x5",
          "movement" : "overhead-press",
          "position" : 1,
          "repetitions" : 5,
          "text" : "Overhead press half your body mass for five repetitions in one set.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 1,
          "checkKind" : "load_for_reps",
          "detail" : "Against your body mass on the day of the set.",
          "diaryID" : "barbell",
          "id" : "barbell.medium.squat-100pc-x5",
          "movement" : "squat",
          "position" : 3,
          "repetitions" : 5,
          "text" : "Squat your body mass for five repetitions in one set.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 1,
          "checkKind" : "estimated_max_with_rep_limit",
          "detail" : "Use a working set of 2–10 repetitions and a recorded body mass.",
          "diaryID" : "barbell",
          "id" : "barbell.medium.standard-bench-100pc",
          "movement" : "standard-bench-press",
          "position" : 7,
          "repetitions" : 10,
          "text" : "Reach an estimated one-rep max of your body mass on the bench press.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 1.5,
          "checkKind" : "estimated_max_with_rep_limit",
          "detail" : "Use a working set of 2–10 repetitions and a recorded body mass.",
          "diaryID" : "barbell",
          "id" : "barbell.medium.standard-squat-150pc",
          "movement" : "standard-squat",
          "position" : 8,
          "repetitions" : 10,
          "text" : "Reach an estimated one-rep max of 1.5 × body mass on the squat.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 4,
          "checkKind" : "estimated_total",
          "detail" : "Estimated from a working set of two to twelve repetitions, against your body mass that day.",
          "diaryID" : "barbell",
          "id" : "barbell.medium.total-400pc",
          "movements" : "squat|bench|deadlift",
          "position" : 6,
          "text" : "Reach a barbell total of 4 × body mass: your best estimated squat, bench press and deadlift added together.",
          "tier" : "medium"
        },
        {
          "checkKind" : "total_volume",
          "diaryID" : "barbell",
          "id" : "barbell.medium.volume-100000kg",
          "kilograms" : 100000,
          "movement" : "barbell-any",
          "position" : 5,
          "text" : "Move 100,000 kg on the bar in all.",
          "tier" : "medium"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.easy.dips-5",
          "movement" : "dip",
          "position" : 2,
          "repetitions" : 5,
          "text" : "Do five dips in one set.",
          "tier" : "easy"
        },
        {
          "checkKind" : "distinct_lifts",
          "count" : 5,
          "diaryID" : "calisthenics",
          "id" : "calisthenics.easy.five-movements",
          "movement" : "bodyweight-any",
          "position" : 4,
          "text" : "Log five different bodyweight movements.",
          "tier" : "easy"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.easy.hang-30s",
          "movement" : "hang",
          "position" : 3,
          "seconds" : 30,
          "text" : "Hang from a bar for 30 seconds.",
          "tier" : "easy"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.easy.pull-up",
          "movement" : "pull-or-chin-up",
          "position" : 5,
          "text" : "Log a pull-up or a chin-up.",
          "tier" : "easy"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.easy.push-ups-10",
          "movement" : "push-up",
          "position" : 1,
          "repetitions" : 10,
          "text" : "Do ten push-ups in one set.",
          "tier" : "easy"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.easy.push-ups-20",
          "movement" : "push-up",
          "position" : 6,
          "repetitions" : 20,
          "text" : "Do 20 push-ups in one set.",
          "tier" : "easy"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.elite.front-lever-10s",
          "movement" : "front-lever",
          "position" : 5,
          "seconds" : 10,
          "text" : "Hold a front lever for ten seconds.",
          "tier" : "elite"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.elite.handstand-60s",
          "movement" : "handstand",
          "position" : 4,
          "seconds" : 60,
          "text" : "Hold a handstand for 60 seconds.",
          "tier" : "elite"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.elite.pull-ups-20",
          "movement" : "pull-up",
          "position" : 1,
          "repetitions" : 20,
          "text" : "Do 20 pull-ups in one set.",
          "tier" : "elite"
        },
        {
          "checkKind" : "total_reps",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.elite.pull-ups-5000",
          "movement" : "pull-or-chin-up",
          "position" : 2,
          "repetitions" : 5000,
          "text" : "Do 5,000 pull-ups and chin-ups in all.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 0.5,
          "checkKind" : "added_load_for_reps",
          "detail" : "Against your body mass on the day of the set.",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.elite.weighted-pull-50pc-x3",
          "movement" : "weighted-pull-or-chin-up",
          "position" : 3,
          "repetitions" : 3,
          "text" : "Do three pull-ups or chin-ups with half your body mass added.",
          "tier" : "elite"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.hard.handstand-30s",
          "movement" : "handstand",
          "position" : 5,
          "seconds" : 30,
          "text" : "Hold a handstand for 30 seconds.",
          "tier" : "hard"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.hard.muscle-up",
          "movement" : "muscle-up",
          "position" : 6,
          "text" : "Do a muscle-up.",
          "tier" : "hard"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.hard.pistols-5",
          "movement" : "pistol-squat",
          "position" : 2,
          "repetitions" : 5,
          "text" : "Do five pistol squats in one set.",
          "tier" : "hard"
        },
        {
          "checkKind" : "total_reps",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.hard.pull-ups-1000",
          "movement" : "pull-or-chin-up",
          "position" : 1,
          "repetitions" : 1000,
          "text" : "Do 1,000 pull-ups and chin-ups in all.",
          "tier" : "hard"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.hard.pull-ups-15",
          "movement" : "pull-up",
          "position" : 4,
          "repetitions" : 15,
          "text" : "Do 15 pull-ups in one set.",
          "tier" : "hard"
        },
        {
          "checkKind" : "reps_in_one_set",
          "detail" : "No added load, assistance, kipping or grip variants.",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.hard.standard-pull-ups-10",
          "movement" : "standard-pull-up",
          "position" : 7,
          "repetitions" : 10,
          "text" : "Do ten strict, unweighted pull-ups in one set.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 0.25,
          "checkKind" : "added_load_for_reps",
          "detail" : "Against your body mass on the day of the set.",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.hard.weighted-pull-25pc-x5",
          "movement" : "weighted-pull-or-chin-up",
          "position" : 3,
          "repetitions" : 5,
          "text" : "Do five pull-ups or chin-ups with a quarter of your body mass added.",
          "tier" : "hard"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.medium.dips-15",
          "movement" : "dip",
          "position" : 3,
          "repetitions" : 15,
          "text" : "Do 15 dips in one set.",
          "tier" : "medium"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.medium.handstand-10s",
          "movement" : "handstand",
          "position" : 5,
          "seconds" : 10,
          "text" : "Hold a handstand for ten seconds.",
          "tier" : "medium"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.medium.hang-60s",
          "movement" : "hang",
          "position" : 1,
          "seconds" : 60,
          "text" : "Hang from a bar for 60 seconds.",
          "tier" : "medium"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.medium.pull-ups-5",
          "movement" : "pull-up",
          "position" : 4,
          "repetitions" : 5,
          "text" : "Do five pull-ups in one set.",
          "tier" : "medium"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.medium.push-ups-30",
          "movement" : "push-up",
          "position" : 2,
          "repetitions" : 30,
          "text" : "Do 30 push-ups in one set.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 0.25,
          "checkKind" : "added_load_for_reps",
          "detail" : "Against your body mass on the day of the set.",
          "diaryID" : "calisthenics",
          "id" : "calisthenics.medium.weighted-dip-25pc-x5",
          "movement" : "weighted-dip",
          "position" : 6,
          "repetitions" : 5,
          "text" : "Do five dips with a quarter of your body mass added.",
          "tier" : "medium"
        },
        {
          "checkKind" : "distinct_lifts",
          "count" : 5,
          "diaryID" : "core",
          "id" : "core.easy.five-movements",
          "movement" : "core-any",
          "position" : 3,
          "text" : "Log five different core exercises.",
          "tier" : "easy"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.easy.leg-raises-5",
          "movement" : "hanging-leg-raise",
          "position" : 4,
          "repetitions" : 5,
          "text" : "Do five hanging leg raises in one set.",
          "tier" : "easy"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "core",
          "id" : "core.easy.plank-60s",
          "movement" : "plank",
          "position" : 1,
          "seconds" : 60,
          "text" : "Hold a plank for 60 seconds.",
          "tier" : "easy"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "core",
          "id" : "core.easy.side-plank-30s",
          "movement" : "side-plank",
          "position" : 2,
          "seconds" : 30,
          "text" : "Hold a side plank for 30 seconds.",
          "tier" : "easy"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.elite.dragon-flags-10",
          "movement" : "dragon-flag",
          "position" : 4,
          "repetitions" : 10,
          "text" : "Do ten dragon flags in one set.",
          "tier" : "elite"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "core",
          "id" : "core.elite.l-sit-60s",
          "movement" : "l-sit",
          "position" : 3,
          "seconds" : 60,
          "text" : "Hold an L-sit for 60 seconds.",
          "tier" : "elite"
        },
        {
          "checkKind" : "total_reps",
          "diaryID" : "core",
          "id" : "core.elite.raises-5000",
          "movement" : "hanging-raise",
          "position" : 1,
          "repetitions" : 5000,
          "text" : "Do 5,000 hanging leg raises and toes-to-bar in all.",
          "tier" : "elite"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.elite.toes-to-bar-30",
          "movement" : "toes-to-bar",
          "position" : 2,
          "repetitions" : 30,
          "text" : "Do 30 toes-to-bar in one set.",
          "tier" : "elite"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.hard.dragon-flags-3",
          "movement" : "dragon-flag",
          "position" : 4,
          "repetitions" : 3,
          "text" : "Do three dragon flags in one set.",
          "tier" : "hard"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "core",
          "id" : "core.hard.l-sit-30s",
          "movement" : "l-sit",
          "position" : 3,
          "seconds" : 30,
          "text" : "Hold an L-sit for 30 seconds.",
          "tier" : "hard"
        },
        {
          "checkKind" : "total_reps",
          "diaryID" : "core",
          "id" : "core.hard.raises-1000",
          "movement" : "hanging-raise",
          "position" : 2,
          "repetitions" : 1000,
          "text" : "Do 1,000 hanging leg raises and toes-to-bar in all.",
          "tier" : "hard"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.hard.toes-to-bar-10",
          "movement" : "toes-to-bar",
          "position" : 1,
          "repetitions" : 10,
          "text" : "Do ten toes-to-bar in one set.",
          "tier" : "hard"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.hard.toes-to-bar-20",
          "movement" : "toes-to-bar",
          "position" : 5,
          "repetitions" : 20,
          "text" : "Do 20 toes-to-bar in one set.",
          "tier" : "hard"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.medium.ab-wheel-10",
          "movement" : "ab-wheel",
          "position" : 3,
          "repetitions" : 10,
          "text" : "Do ten ab-wheel rollouts in one set.",
          "tier" : "medium"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "core",
          "id" : "core.medium.l-sit-10s",
          "movement" : "l-sit",
          "position" : 4,
          "seconds" : 10,
          "text" : "Hold an L-sit for ten seconds.",
          "tier" : "medium"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.medium.leg-raises-10",
          "movement" : "hanging-leg-raise",
          "position" : 2,
          "repetitions" : 10,
          "text" : "Do ten hanging leg raises in one set.",
          "tier" : "medium"
        },
        {
          "checkKind" : "hold",
          "diaryID" : "core",
          "id" : "core.medium.plank-120s",
          "movement" : "plank",
          "position" : 1,
          "seconds" : 120,
          "text" : "Hold a plank for two minutes.",
          "tier" : "medium"
        },
        {
          "checkKind" : "reps_in_one_set",
          "diaryID" : "core",
          "id" : "core.medium.toes-to-bar-5",
          "movement" : "toes-to-bar",
          "position" : 5,
          "repetitions" : 5,
          "text" : "Do five toes-to-bar in one set.",
          "tier" : "medium"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.easy.bench-press",
          "movement" : "dumbbell-bench",
          "position" : 1,
          "text" : "Log a working set of the dumbbell bench press.",
          "tier" : "easy"
        },
        {
          "checkKind" : "distinct_lifts",
          "count" : 5,
          "diaryID" : "dumbbell",
          "id" : "dumbbell.easy.five-lifts",
          "movement" : "dumbbell-any",
          "position" : 5,
          "text" : "Log five different dumbbell lifts.",
          "tier" : "easy"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.easy.one-side",
          "movement" : "unilateral",
          "position" : 4,
          "text" : "Log a single-arm or single-leg lift.",
          "tier" : "easy"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.easy.row",
          "movement" : "dumbbell-row",
          "position" : 3,
          "text" : "Log a working set of a dumbbell row.",
          "tier" : "easy"
        },
        {
          "checkKind" : "log_lift",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.easy.shoulder-press",
          "movement" : "dumbbell-press",
          "position" : 2,
          "text" : "Log a working set of the dumbbell shoulder press.",
          "tier" : "easy"
        },
        {
          "bodyMassRatio" : 0.2,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.easy.shoulder-press-20pc-x8",
          "movement" : "dumbbell-press",
          "position" : 6,
          "repetitions" : 8,
          "text" : "Dumbbell shoulder press 0.2 × your body mass in each hand for eight repetitions in one set.",
          "tier" : "easy"
        },
        {
          "bodyMassRatio" : 0.6,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.elite.bench-60pc-x8",
          "movement" : "dumbbell-bench",
          "position" : 4,
          "repetitions" : 8,
          "text" : "Dumbbell bench press 0.6 × your body mass in each hand for eight repetitions in one set.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 0.75,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.elite.row-75pc-x10",
          "movement" : "dumbbell-row",
          "position" : 2,
          "repetitions" : 10,
          "text" : "Row a dumbbell of 0.75 × your body mass for ten repetitions in one set.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 0.4,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.elite.shoulder-press-40pc-x8",
          "movement" : "dumbbell-press",
          "position" : 1,
          "repetitions" : 8,
          "text" : "Dumbbell shoulder press 0.4 × your body mass in each hand for eight repetitions in one set.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 0.5,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.elite.single-leg-50pc-x8",
          "movement" : "single-leg-loaded",
          "position" : 3,
          "repetitions" : 8,
          "text" : "Hold half your body mass in each hand for eight repetitions of a single-leg squat or lunge.",
          "tier" : "elite"
        },
        {
          "checkKind" : "total_volume",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.elite.volume-1000000kg",
          "kilograms" : 1000000,
          "movement" : "dumbbell-any",
          "position" : 5,
          "text" : "Move 1,000,000 kg with dumbbells in all.",
          "tier" : "elite"
        },
        {
          "bodyMassRatio" : 0.5,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.hard.bench-50pc-x8",
          "movement" : "dumbbell-bench",
          "position" : 5,
          "repetitions" : 8,
          "text" : "Dumbbell bench press half your body mass in each hand for eight repetitions in one set.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 0.5,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.hard.row-50pc-x10",
          "movement" : "dumbbell-row",
          "position" : 2,
          "repetitions" : 10,
          "text" : "Row a dumbbell of 0.5 × your body mass for ten repetitions in one set.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 0.3,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.hard.shoulder-press-30pc-x8",
          "movement" : "dumbbell-press",
          "position" : 1,
          "repetitions" : 8,
          "text" : "Dumbbell shoulder press 0.3 × your body mass in each hand for eight repetitions in one set.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 0.35,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.hard.single-leg-35pc-x8",
          "movement" : "single-leg-loaded",
          "position" : 3,
          "repetitions" : 8,
          "text" : "Hold 0.35 × your body mass in each hand for eight repetitions of a single-leg squat or lunge.",
          "tier" : "hard"
        },
        {
          "checkKind" : "total_volume",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.hard.volume-250000kg",
          "kilograms" : 250000,
          "movement" : "dumbbell-any",
          "position" : 4,
          "text" : "Move 250,000 kg with dumbbells in all.",
          "tier" : "hard"
        },
        {
          "bodyMassRatio" : 0.3,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.medium.bench-30pc-x8",
          "movement" : "dumbbell-bench",
          "position" : 3,
          "repetitions" : 8,
          "text" : "Dumbbell bench press 0.3 × your body mass in each hand for eight repetitions in one set.",
          "tier" : "medium"
        },
        {
          "checkKind" : "distinct_lifts",
          "count" : 4,
          "diaryID" : "dumbbell",
          "id" : "dumbbell.medium.four-one-side",
          "movement" : "unilateral",
          "position" : 1,
          "text" : "Log four different single-arm or single-leg lifts.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 0.35,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.medium.row-35pc-x10",
          "movement" : "dumbbell-row",
          "position" : 4,
          "repetitions" : 10,
          "text" : "Row a dumbbell of 0.35 × your body mass for ten repetitions in one set.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 0.25,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.medium.shoulder-press-25pc-x8",
          "movement" : "dumbbell-press",
          "position" : 2,
          "repetitions" : 8,
          "text" : "Dumbbell shoulder press 0.25 × your body mass in each hand for eight repetitions in one set.",
          "tier" : "medium"
        },
        {
          "bodyMassRatio" : 0.25,
          "checkKind" : "load_for_reps",
          "detail" : "Hevy's weight for one dumbbell, against your body mass that day.",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.medium.single-leg-25pc-x8",
          "movement" : "single-leg-loaded",
          "position" : 6,
          "repetitions" : 8,
          "text" : "Hold 0.25 × your body mass in each hand for eight repetitions of a single-leg squat or lunge.",
          "tier" : "medium"
        },
        {
          "checkKind" : "total_volume",
          "diaryID" : "dumbbell",
          "id" : "dumbbell.medium.volume-50000kg",
          "kilograms" : 50000,
          "movement" : "dumbbell-any",
          "position" : 5,
          "text" : "Move 50,000 kg with dumbbells in all.",
          "tier" : "medium"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "activity_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.easy.climb-100m",
          "metres" : 100,
          "position" : 2,
          "text" : "Climb 100 m in one outing.",
          "tier" : "easy"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "activity_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.easy.climb-300m",
          "metres" : 300,
          "position" : 4,
          "text" : "Climb 300 m in one outing.",
          "tier" : "easy"
        },
        {
          "activities" : "hiking",
          "checkKind" : "log_activity",
          "diaryID" : "hills",
          "id" : "hills.easy.hike",
          "position" : 1,
          "text" : "Go for a hike.",
          "tier" : "easy"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.easy.total-500m",
          "metres" : 500,
          "position" : 3,
          "text" : "Climb 500 m in all.",
          "tier" : "easy"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "activity_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.elite.climb-2000m",
          "metres" : 2000,
          "position" : 2,
          "text" : "Climb 2,000 m in one outing.",
          "tier" : "elite"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.elite.everest-three-times",
          "metres" : 26547,
          "position" : 4,
          "text" : "Climb the height of Everest three times (26,547 m) in all.",
          "tier" : "elite"
        },
        {
          "activities" : "hiking",
          "checkKind" : "activity_distance",
          "diaryID" : "hills",
          "id" : "hills.elite.hike-40km",
          "metres" : 40000,
          "position" : 1,
          "text" : "Hike 40 km in one outing.",
          "tier" : "elite"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "climb_within",
          "detail" : "Every walk, hike or run that starts and ends inside one 24-hour window adds up, as the challenge is walked: three climbs with drives between them.",
          "diaryID" : "hills",
          "id" : "hills.elite.three-peaks",
          "metres" : 3064,
          "position" : 3,
          "text" : "Climb 3,064 m inside 24 hours, the ascent of the National Three Peaks.",
          "tier" : "elite",
          "windowHours" : 24
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "activity_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.hard.ben-nevis",
          "metres" : 1345,
          "position" : 4,
          "text" : "Climb the height of Ben Nevis (1,345 m) in one outing.",
          "tier" : "hard"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "activity_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.hard.climb-1000m",
          "metres" : 1000,
          "position" : 2,
          "text" : "Climb 1,000 m in one outing.",
          "tier" : "hard"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.hard.everest",
          "metres" : 8849,
          "position" : 3,
          "text" : "Climb the height of Everest (8,849 m) in all.",
          "tier" : "hard"
        },
        {
          "activities" : "hiking",
          "checkKind" : "activity_distance",
          "diaryID" : "hills",
          "id" : "hills.hard.hike-20km",
          "metres" : 20000,
          "position" : 1,
          "text" : "Hike 20 km in one outing.",
          "tier" : "hard"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "activity_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.medium.climb-500m",
          "metres" : 500,
          "position" : 3,
          "text" : "Climb 500 m in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "activity_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.medium.climb-750m",
          "metres" : 750,
          "position" : 5,
          "text" : "Climb 750 m in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "hiking",
          "checkKind" : "activity_distance",
          "diaryID" : "hills",
          "id" : "hills.medium.hike-10km",
          "metres" : 10000,
          "position" : 2,
          "text" : "Hike 10 km in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.medium.mont-blanc",
          "metres" : 4808,
          "position" : 4,
          "text" : "Climb the height of Mont Blanc (4,808 m) in all.",
          "tier" : "medium"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_climb",
          "detail" : "Elevation gain recorded by Apple Health on a walk, hike or run.",
          "diaryID" : "hills",
          "id" : "hills.medium.scafell-pike",
          "metres" : 978,
          "position" : 1,
          "text" : "Climb the height of Scafell Pike (978 m) in all.",
          "tier" : "medium"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "activity_duration",
          "diaryID" : "mobility",
          "id" : "mobility.easy.ten-minutes",
          "minutes" : 10,
          "position" : 1,
          "text" : "Do ten minutes of mobility work in one sitting.",
          "tier" : "easy"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "activity_duration",
          "diaryID" : "mobility",
          "id" : "mobility.easy.thirty-minutes",
          "minutes" : 30,
          "position" : 5,
          "text" : "Do 30 minutes of mobility work in one sitting.",
          "tier" : "easy"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "total_duration",
          "diaryID" : "mobility",
          "id" : "mobility.easy.two-hours",
          "minutes" : 120,
          "position" : 4,
          "text" : "Do two hours of mobility work in all.",
          "tier" : "easy"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "weeks_in_a_row",
          "detail" : "Ten minutes or more in each Monday-to-Sunday week. Any week inside a decay pause is skipped.",
          "diaryID" : "mobility",
          "id" : "mobility.easy.two-weeks",
          "minutes" : 10,
          "position" : 3,
          "text" : "Do mobility work in two weeks in a row.",
          "tier" : "easy",
          "weeks" : 2
        },
        {
          "activities" : "yoga",
          "checkKind" : "log_activity",
          "diaryID" : "mobility",
          "id" : "mobility.easy.yoga",
          "position" : 2,
          "text" : "Log some yoga.",
          "tier" : "easy"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "weeks_in_a_row",
          "detail" : "Ten minutes or more in each Monday-to-Sunday week. Any week inside a decay pause is skipped.",
          "diaryID" : "mobility",
          "id" : "mobility.elite.fifty-two-weeks",
          "minutes" : 10,
          "position" : 2,
          "text" : "Do mobility work in 52 weeks in a row.",
          "tier" : "elite",
          "weeks" : 52
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "weeks_in_a_row",
          "detail" : "An hour or more in each Monday-to-Sunday week. Any week inside a decay pause is skipped.",
          "diaryID" : "mobility",
          "id" : "mobility.elite.hour-a-week-26-weeks",
          "minutes" : 60,
          "position" : 1,
          "text" : "Do an hour of mobility work in each of 26 weeks in a row.",
          "tier" : "elite",
          "weeks" : 26
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "total_duration",
          "diaryID" : "mobility",
          "id" : "mobility.elite.two-hundred-hours",
          "minutes" : 12000,
          "position" : 3,
          "text" : "Do 200 hours of mobility work in all.",
          "tier" : "elite"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "total_duration",
          "diaryID" : "mobility",
          "id" : "mobility.hard.fifty-hours",
          "minutes" : 3000,
          "position" : 2,
          "text" : "Do 50 hours of mobility work in all.",
          "tier" : "hard"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "activity_duration",
          "diaryID" : "mobility",
          "id" : "mobility.hard.ninety-minutes",
          "minutes" : 90,
          "position" : 1,
          "text" : "Do 90 minutes of mobility work in one sitting.",
          "tier" : "hard"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "weeks_in_a_row",
          "detail" : "Ten minutes or more in each Monday-to-Sunday week. Any week inside a decay pause is skipped.",
          "diaryID" : "mobility",
          "id" : "mobility.hard.twenty-six-weeks",
          "minutes" : 10,
          "position" : 3,
          "text" : "Do mobility work in 26 weeks in a row.",
          "tier" : "hard",
          "weeks" : 26
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "weeks_in_a_row",
          "detail" : "Ten minutes or more in each Monday-to-Sunday week. Any week inside a decay pause is skipped.",
          "diaryID" : "mobility",
          "id" : "mobility.medium.six-weeks",
          "minutes" : 10,
          "position" : 3,
          "text" : "Do mobility work in six weeks in a row.",
          "tier" : "medium",
          "weeks" : 6
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "activity_duration",
          "diaryID" : "mobility",
          "id" : "mobility.medium.sixty-minutes",
          "minutes" : 60,
          "position" : 2,
          "text" : "Do 60 minutes of mobility work in one sitting.",
          "tier" : "medium"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "total_duration",
          "diaryID" : "mobility",
          "id" : "mobility.medium.ten-hours",
          "minutes" : 600,
          "position" : 4,
          "text" : "Do ten hours of mobility work in all.",
          "tier" : "medium"
        },
        {
          "activities" : "yoga|pilates|stretching|mindAndBody",
          "checkKind" : "weeks_in_a_row",
          "detail" : "Ten minutes or more in each Monday-to-Sunday week. Any week inside a decay pause is skipped.",
          "diaryID" : "mobility",
          "id" : "mobility.medium.twelve-weeks",
          "minutes" : 10,
          "position" : 5,
          "text" : "Do mobility work in twelve weeks in a row.",
          "tier" : "medium",
          "weeks" : 12
        },
        {
          "activities" : "yoga|pilates|stretching",
          "checkKind" : "log_each_activity",
          "diaryID" : "mobility",
          "id" : "mobility.medium.yoga-pilates-stretching",
          "position" : 1,
          "text" : "Log yoga, Pilates and stretching.",
          "tier" : "medium"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_distance",
          "diaryID" : "road",
          "id" : "road.easy.run-1km",
          "metres" : 1000,
          "position" : 1,
          "text" : "Run 1 km in one outing.",
          "tier" : "easy"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_distance",
          "diaryID" : "road",
          "id" : "road.easy.run-5km",
          "metres" : 5000,
          "position" : 4,
          "text" : "Run 5 km in one outing.",
          "tier" : "easy"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_distance",
          "diaryID" : "road",
          "id" : "road.easy.total-25km",
          "metres" : 25000,
          "position" : 3,
          "text" : "Cover 25 km on foot in all.",
          "tier" : "easy"
        },
        {
          "activities" : "walking|hiking",
          "checkKind" : "activity_distance",
          "diaryID" : "road",
          "id" : "road.easy.walk-10km",
          "metres" : 10000,
          "position" : 2,
          "text" : "Walk 10 km in one outing.",
          "tier" : "easy"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.elite.10km-42min",
          "metres" : 10000,
          "minutes" : 42,
          "position" : 3,
          "text" : "Run 10 km in 42 minutes or less.",
          "tier" : "elite"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.elite.5km-20min",
          "metres" : 5000,
          "minutes" : 20,
          "position" : 4,
          "text" : "Run 5 km in 20 minutes or less.",
          "tier" : "elite"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.elite.half-marathon-1h35",
          "metres" : 21097.5,
          "minutes" : 95,
          "position" : 2,
          "text" : "Run a half marathon in 1 hour 35 minutes or less.",
          "tier" : "elite"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.elite.marathon-3h30",
          "metres" : 42195,
          "minutes" : 210,
          "position" : 1,
          "text" : "Run a marathon in 3 hours 30 minutes or less.",
          "tier" : "elite"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_distance",
          "diaryID" : "road",
          "id" : "road.elite.total-2500km",
          "metres" : 2500000,
          "position" : 5,
          "text" : "Cover 2,500 km on foot in all.",
          "tier" : "elite"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.hard.10km-50min",
          "metres" : 10000,
          "minutes" : 50,
          "position" : 2,
          "text" : "Run 10 km in 50 minutes or less.",
          "tier" : "hard"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.hard.5km-25min",
          "metres" : 5000,
          "minutes" : 25,
          "position" : 1,
          "text" : "Run 5 km in 25 minutes or less.",
          "tier" : "hard"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.hard.half-marathon-1h45",
          "metres" : 21097.5,
          "minutes" : 105,
          "position" : 3,
          "text" : "Run a half marathon in 1 hour 45 minutes or less.",
          "tier" : "hard"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_distance",
          "diaryID" : "road",
          "id" : "road.hard.marathon",
          "metres" : 42195,
          "position" : 5,
          "text" : "Run a marathon (42.2 km) in one outing.",
          "tier" : "hard"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_distance",
          "diaryID" : "road",
          "id" : "road.hard.total-1000km",
          "metres" : 1000000,
          "position" : 4,
          "text" : "Cover 1,000 km on foot in all.",
          "tier" : "hard"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.medium.10km-55min",
          "metres" : 10000,
          "minutes" : 55,
          "position" : 5,
          "text" : "Run 10 km in 55 minutes or less.",
          "tier" : "medium"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "road",
          "id" : "road.medium.5km-30min",
          "metres" : 5000,
          "minutes" : 30,
          "position" : 1,
          "text" : "Run 5 km in 30 minutes or less.",
          "tier" : "medium"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_distance",
          "diaryID" : "road",
          "id" : "road.medium.half-marathon",
          "metres" : 21097.5,
          "position" : 6,
          "text" : "Run a half marathon (21.1 km) in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_distance",
          "diaryID" : "road",
          "id" : "road.medium.run-10km",
          "metres" : 10000,
          "position" : 2,
          "text" : "Run 10 km in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "running",
          "checkKind" : "activity_distance",
          "diaryID" : "road",
          "id" : "road.medium.run-15km",
          "metres" : 15000,
          "position" : 4,
          "text" : "Run 15 km in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "running|walking|hiking",
          "checkKind" : "total_distance",
          "diaryID" : "road",
          "id" : "road.medium.total-100km",
          "metres" : 100000,
          "position" : 3,
          "text" : "Cover 100 km on foot in all.",
          "tier" : "medium"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.easy.row-2000m",
          "metres" : 2000,
          "position" : 2,
          "text" : "Row 2,000 m in one outing.",
          "tier" : "easy"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "water",
          "id" : "water.easy.row-2000m-8m30",
          "metres" : 2000,
          "minutes" : 8.5,
          "position" : 4,
          "text" : "Row 2,000 m in 8 minutes 30 seconds or less.",
          "tier" : "easy"
        },
        {
          "activities" : "swimming",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.easy.swim-400m",
          "metres" : 400,
          "position" : 1,
          "text" : "Swim 400 m in one outing.",
          "tier" : "easy"
        },
        {
          "activities" : "swimming|rowing|paddling",
          "checkKind" : "total_distance",
          "diaryID" : "water",
          "id" : "water.easy.total-10km",
          "metres" : 10000,
          "position" : 3,
          "text" : "Cover 10 km swimming, rowing or paddling in all.",
          "tier" : "easy"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "water",
          "id" : "water.elite.row-2000m-7m",
          "metres" : 2000,
          "minutes" : 7,
          "position" : 4,
          "text" : "Row 2,000 m in 7 minutes or less.",
          "tier" : "elite"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.elite.row-marathon",
          "metres" : 42195,
          "position" : 2,
          "text" : "Row a marathon (42,195 m) in one outing.",
          "tier" : "elite"
        },
        {
          "activities" : "swimming",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "water",
          "id" : "water.elite.swim-1500m-22m30",
          "metres" : 1500,
          "minutes" : 22.5,
          "position" : 3,
          "text" : "Swim 1,500 m in 22 minutes 30 seconds or less.",
          "tier" : "elite"
        },
        {
          "activities" : "swimming",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.elite.swim-3800m",
          "metres" : 3800,
          "position" : 1,
          "text" : "Swim 3,800 m in one outing.",
          "tier" : "elite"
        },
        {
          "activities" : "swimming|rowing|paddling",
          "checkKind" : "total_distance",
          "diaryID" : "water",
          "id" : "water.elite.total-1000km",
          "metres" : 1000000,
          "position" : 5,
          "text" : "Cover 1,000 km swimming, rowing or paddling in all.",
          "tier" : "elite"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.hard.row-10000m",
          "metres" : 10000,
          "position" : 2,
          "text" : "Row 10,000 m in one outing.",
          "tier" : "hard"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "water",
          "id" : "water.hard.row-2000m-7m30",
          "metres" : 2000,
          "minutes" : 7.5,
          "position" : 3,
          "text" : "Row 2,000 m in 7 minutes 30 seconds or less.",
          "tier" : "hard"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.hard.row-half-marathon",
          "metres" : 21097,
          "position" : 4,
          "text" : "Row a half marathon (21,097 m) in one outing.",
          "tier" : "hard"
        },
        {
          "activities" : "swimming",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "water",
          "id" : "water.hard.swim-1000m-20min",
          "metres" : 1000,
          "minutes" : 20,
          "position" : 1,
          "text" : "Swim 1,000 m in 20 minutes or less.",
          "tier" : "hard"
        },
        {
          "activities" : "swimming",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "water",
          "id" : "water.hard.swim-1500m-25min",
          "metres" : 1500,
          "minutes" : 25,
          "position" : 6,
          "text" : "Swim 1,500 m in 25 minutes or less.",
          "tier" : "hard"
        },
        {
          "activities" : "swimming|rowing|paddling",
          "checkKind" : "total_distance",
          "diaryID" : "water",
          "id" : "water.hard.total-200km",
          "metres" : 200000,
          "position" : 5,
          "text" : "Cover 200 km swimming, rowing or paddling in all.",
          "tier" : "hard"
        },
        {
          "activities" : "paddling",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.medium.paddle-5km",
          "metres" : 5000,
          "position" : 3,
          "text" : "Paddle 5 km in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_pace",
          "detail" : "Judged on the average pace of an outing at least that long.",
          "diaryID" : "water",
          "id" : "water.medium.row-2000m-8m",
          "metres" : 2000,
          "minutes" : 8,
          "position" : 4,
          "text" : "Row 2,000 m in 8 minutes or less.",
          "tier" : "medium"
        },
        {
          "activities" : "rowing",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.medium.row-5000m",
          "metres" : 5000,
          "position" : 2,
          "text" : "Row 5,000 m in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "swimming",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.medium.swim-1000m",
          "metres" : 1000,
          "position" : 1,
          "text" : "Swim 1,000 m in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "swimming",
          "checkKind" : "activity_distance",
          "diaryID" : "water",
          "id" : "water.medium.swim-1500m",
          "metres" : 1500,
          "position" : 6,
          "text" : "Swim 1,500 m in one outing.",
          "tier" : "medium"
        },
        {
          "activities" : "swimming|rowing|paddling",
          "checkKind" : "total_distance",
          "diaryID" : "water",
          "id" : "water.medium.total-50km",
          "metres" : 50000,
          "position" : 5,
          "text" : "Cover 50 km swimming, rowing or paddling in all.",
          "tier" : "medium"
        }
      ]
    }
    """##
}
