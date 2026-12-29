/// Shared picture coverage; actual asset names remain in the apps.
public enum ExerciseArtworkCoverage {
    // Keep this set in sync with app/sources/Shared/ExercisePicture.swift. The parity
    // and fixture tests enforce coverage without importing SwiftUI on the server.
    public static let knownTemplateIDs: Set<String> = [
        "018ADC12", "01A35BF9", "0222DB42", "022DF610", "023943F1", "026FD047",
        "0393F233", "046E25A2", "0482DA98", "05293BCA", "05487216", "073032BB",
        "07B38369", "07EBC4DC", "08590920", "08A2974E", "091737FA", "09C9F635",
        "0EB695C9", "0EFE8162", "1006DF48", "108D7A14", "10D76E8F", "112FC6B7",
        "11A123F3", "12017185", "123EE239", "1283BBA6", "128A2381", "13b1a5f7-31eb-4355-a795-09fde9036937",
        "1837BA23", "18487FA7", "1ADF8723", "1B2B1E7C", "1B89CA1B", "1DF4A847",
        "1FF4097B", "207DC636", "20C1A3CB", "218DA87C",
        "234897AB", "234BC743", "238BA231", "23A48484", "23E92538", "243710DE", "9283BABA",
        "24706DCD", "286C1D0B", "28927A36", "28BB4A95", "10347BAC", "4B4BF8C2", "29083183", "291ABA92",
        "293483AD", "2982AA23", "2A48E443", "2AF8B552", "2B4B7310", "2DBCA395",
        "2EE45F81", "2F8D3067", "2FA77B28", "3092FADD", "30E293E3", "31436F5D",
        "32B0B590", "32C4D4A2", "33EDD7DB", "AC1BB830", "D8F7F851", "213AB238", "7FD2EC3E", "outdoor-row", "35B51B87", "3765684D",
        "37F9EDA7", "37FCC2BB", "38FC1AB9", "392887AA", "39C99849", "3BC06AD3",
        "3D0C7C75", "3D1CDC75", "3F5F8D40", "3FD83744", "3FF6A22E", "40C6A9FC",
        "4180C405", "422B08F1", "425805F4", "4288G454", "487B3755",
        "4C6721B9", "4E239ED8", "4E5257DE", "4F5866F8", "4F942934", "4e659e86-0a64-4959-8156-650937c71d15",
        "502FCE31", "5046D0A9", "50DFDFAB", "5122E7D9", "51A0EDAA", "527DA061",
        "542F3CD5", "54E60954", "552AB030", "55BA475A", "55E6546F", "56092DD1",
        "567FB505", "56808FD2", "582ADA23", "594450D2", "5BFF35BA", "5CC07A1F",
        "5E10D0E6", "5F09F0FC", "5f09865a-6411-4a91-86ea-d8829be2ca37", "6120CAAB", "6127A3AD", "6182EE83",
        "629AE73D", "6433CD93", "651F844C", "6575F52D", "6622E5A0", "67280085",
        "68B83EE0", "68CE0B9B", "6A6C31A5", "6A8D3193", "6AC96645", "6B4C797E",
        "6BE68B62", "6D54A050", "6FCD7755", "6c1c8c61-1ab5-4ca3-ae1a-49b3956532ef", "70D4EBBF", "72297E8C",
        "724CDE60", "72880C57", "729237D1", "72CFFAD5", "74103F24", "742E5BD5",
        "756EE329", "75A4F6C4", "75BAC5C3", "7952B5CD", "797F0782", "79D0BB3A",
        "7AB9A362", "7B8D84E8", "7C0028C3", "7C50F118", "7E3BC8B6", "7E93E23F",
        "7EB3F7C3", "8293E554", "8347DFD1", "8372BBCC", "867AC3B6",
        "875F585F", "878CD1D0", "8A2E6481", "8B5BED30", "8BAB2735", "8C331CD8",
        "90427D4A", "90B04F96", "914F3A96", "91FAFBA3", "9237BA12", "9237BAD1",
        "923874CA", "9264ADA1", "9273BA17", "9283ABD5", "92B8C7E1", "92D858EA",
        "93472AC1", "937292AB", "9372FFAA", "9373FSD1", "93A552C6", "942BAD12",
        "947DAC23", "94B7239B", "94cbe081-234b-440a-afc9-5af53d895538", "970ADF87", "98237BA2", "982734D4",
        "987234AB", "9930DF71", "99B49684", "99D5F10E", "9DCE2D64",
        "9ca4b1da-17cf-4bc1-b1ce-eb29c2a29998", "9eea2588-398c-4c4d-80f8-a1a6fd02bfe0", "A01BE509", "A05C064D", "A127DA73", "A2D838BD",
        "A351AED7", "A41C7261", "A57D38D5", "A5AC6449", "A69FF221", "A733CC5B",
        "A91838C0", "AA1EB7D8", "AA52E8D2", "ABEC557F", "AC5A4C58", "ACB2751D",
        "AEA56BDC", "AFC29472", "B140095E", "B2398CD1", "B33B526E", "B4F2FF72",
        "B537D09F", "B582299E", "B5D3A742", "B5EFBF9C", "B60A678F",
        "B7192800", "B74A95BB", "B8127AD1", "B9380898", "B94E35E1", "BC10A922",
        "BC3492DA", "BD0AD077", "BD5935CF", "BE640BA0", "BE89C631", "BF6ECE89",
        "C01F58D1", "C10A5AC9", "C284D923", "C315DC2A", "C3BCABB3", "C43825EA",
        "C6272009", "C6C9B8A0", "C732C341", "C7973E0E", "C7AE420A", "C8706C80",
        "CBA02382", "CBC0D834", "CC016611", "CC55119B", "CD6DC8E5", "CDA23948",
        "CDC472B1", "CE1054CE", "D04AC939", "D0C4A899", "D1CD146F", "D20D7BBE",
        "D2387AB1", "D23C609B", "D39EC9EB", "D3E2AB55", "D410F649", "D4A2FE7E",
        "D53F2886", "D57C2EC7", "D731CCA8", "D7D7FCCE", "D8281C62", "D82EA543",
        "D8460FA6", "D8911FC4", "D950429E", "DA0F0470", "DA5430FC", "DBE341AA",
        "DBF9273A", "DC59D143", "DDB29047", "DE68C825", "DF3BDB9C", "E3EDA509",
        "E5988A0A", "E644F828", "E8D86EE8", "EB43ADD4", "EC02979E", "EC3B69A3",
        "EE2938D1", "F1D60854", "F1E57334", "F21D5693", "F2A37357", "F30A4F01",
        "F5DEF1EB", "F60BDDF8", "F6948F17", "F72FA239", "F8356514", "FAF31231",
        "FBB62888", "FBEE8279", "FBF92739", "FE389074", "FFC106CB",
        "a93618dd-a9e7-4157-9f2b-4dc27e02d19f", "a9e2f19f-312e-4c2e-b0eb-455bba1e5602", "c77833f3-22c2-4e45-8c37-4d17dbf04ff5", "e36cea47-97de-4ee6-aaec-f9ba52c9a36e", "f0c2ce1f-b157-433e-950f-83ff35718df2",
        // Owner-selected held lifts, 16 Oct 2026 (AD-045).
        "062AB91A", "0E4523F4", "115CC72C", "50C613D0", "7DA843A3", "86B00DDE",
        "B3B1D947", "BB792A36", "BE3615CF", "D3095577", "F3717B0E", "F51D9080",
        // Exact additional owner selections, 19 Oct 2026 (AD-046).
        "91237BDD", "FA5D0DE1",
        // Approved on 19 Oct 2026, added 22 Dec to be improved later (AD-047).
        "0E608350", "30F03BF0", "47B9DF13", "652FEA39", "9202CC23", "95F2E076",
        "9E09CEC3", "F4E77594",
        // Put together from drawings already in the app, 28 Dec 2026 (AD-056).
        "3601968B", "DDCC3821", "9694DA61", "0B841777", "DCFF3E9F", "B09A1304",
        // The cleans and snatches, put together the same way (AD-056).
        "ABB00838", "BD4E7E53", "FB09C938", "F99C211D", "89304423",
        // More lifts put together the same way (AD-056).
        "F8A0FCCA", "6E6EE645", "91AF29E0", "5F4E6DD3", "20870ED5", "EB813C91",
        "ADA8623C", "E53CCBE5", "5DA40761", "7593855D",
        // Everyday exercises, put together the same way (AD-056).
        "DCF3B31B", "06745E58", "6DA40660", "BB83BDDE", "991833C2", "150E076B",
        "040BA2E3", "084A67CA", "A1F47ACC", "5F8903BF",
        // Machines and more barbell lifts, put together the same way (AD-056).
        "F4B4C6EE", "8BEBFED6", "E05C2C38", "1E9A6B8E", "0FBF7195", "B923B230",
        "D5D0354D", "0F24286A", "9F9C164B", "4377A52B",
        // Gym-floor cardio, sleds and cables, put together the same way (AD-056).
        "3303376C", "7757171F", "AC0A1BF3", "7D1BD41D", "5D99A2FA", "A0D8FA1B", "FFABC123",
        "DBB91A3C", "BD86EFD5", "C469EA70", "22578A94",
        // Bands, put together the same way (AD-056).
        "47B036EF", "DF200976", "1D4B3D6B", "99507114", "D2FE7B2E", "EA820646",
        "F1258206", "EAC7D9C5", "DDB7C19F", "10313AFD",
        // Suspension straps and the rest, put together the same way (AD-056).
        "9B13BA4B", "983274DD", "A8814C06", "B82D6418", "0B4C1902", "796E8E2C",
        "720B0D70", "2348AB72", "19A38071", "B05C2C29", "E51CCBE5",
    ]
    /// Deliberate owner exclusions, not an allowlist for unreviewed candidates.
    /// Source: docs/art/2026-09-28-approved-lift-art.json (AD-036).
    public static let exclusionReasons: [String: String] = [
        "B31EB524": "Wide-Elbow Triceps Press: rejected by the owner; do not redraw without a new decision.",
        "a677401e-df94-45f2-a0e1-04ea6e5b9a3b": "Weighted Kneeled Barista: deliberately skipped."
    ]

    /// Exercises that use another exercise's drawing: the left one shows the right one's.
    /// Only where the body is in the same position and the drawing has the same equipment in it, so a
    /// barbell never stands for a dumbbell, a band or a Smith machine. One step only: the right one has a
    /// drawing of its own. When the left one is drawn, take it out and give it its own.
    public static let sharedPictures: [String: String] = [
        // The same lift under another name, or from another start. The drawing shows where it ends.
        "36E8F14E": "234897AB", // Hammer Curl (Cable): Rope Cable Curl
        "BE289E45": "DE68C825", // Lateral Raise (Cable): Single Arm Lateral Raise (Cable)
        "78683336": "9DCE2D64", // Chest Fly (Machine): Butterfly (Pec Deck)
        "059E835D": "9237BAD1", // Shoulder Press (Machine Plates): Seated Shoulder Press (Machine), drawn with plates
        "473CF5B8": "72880C57", // Lat Pulldown (Machine): Vertical Traction (Machine)
        "5E1A7777": "C284D923", // Lunge: Reverse Lunge, drawn with nothing in the hands
        "C628D768": "BD4E7E53", // Power Clean: Hang Clean, both caught high
        "E22F9358": "F4E77594", // Power Snatch: Hang Snatch, both caught high
        "2CFED196": "FB09C938", // Overhead Squat: Snatch, both a full squat with the bar overhead
        "E764B907": "9E09CEC3", // Split Jerk: Clean and Jerk
        "0B9B92BA": "20870ED5", // Romanian Deadlift (Smith Machine): Deadlift (Smith Machine), drawn with the hips high
        "C9CCB878": "150E076B", // High Knee Skips: High Knees
        "F49E31D6": "C10A5AC9", // Mountain Climber: Spiderman, both a knee driven up from the top of a push up
        "90E506D5": "542F3CD5", // Thruster (Barbell): Push Press, both end with the bar overhead
        "BA3DE542": "652FEA39", // Jump Shrug: Clean Pull, both end on the toes with the shoulders high
        "4377A52C": "4377A52B", // Stair Machine (Steps): Stair Machine (Floors)
        "AF328E3D": "1E9A6B8E", // Bicep Curl (Machine): Preacher Curl (Machine), the same seat and pad
        "CC35A01F": "30E293E3", // Squat (Machine): Pendulum Squat (Machine)
        "43573BB8": "213AB238", // Air Bike: Spinning, the bike with the big front wheel
        "8C9D2928": "7DA843A3", // Yoga: Downward Dog
        "1C34A172": "33EDD7DB", // Hiking: Walking
        // Until 29 December these showed a drawing with other equipment than their name.
        "49C922A1": "FBEE8279", // Glute Bridge (Barbell): Partial Glute Bridge (Barbell)
        "1E42FD5F": "30E293E3", // Hack Squat (Machine): Pendulum Squat (Machine)
        "9F48F858": "ADA8623C", // Reverse Curl (Cable): Bicep Curl (Cable), the grip too small to see
        "B567DD46": "37FCC2BB", // Reverse Curl (Dumbbell): Bicep Curl (Dumbbell)
        "818BA121": "6E6EE645", // Reverse Lunge (Barbell): Lunge (Barbell)
        "FFDA283B": "B537D09F", // Reverse Lunge (Dumbbell): Lunge (Dumbbell)
        "21310F5F": "B5EFBF9C", // Triceps Extension (Cable): Overhead Triceps Extension (Cable)
        "32HKJ34K": "C284D923", // Walking Lunge: Reverse Lunge, both drawn with nothing in the hands
        // The same exercise with weight or help added, which the drawing leaves out, as Ollie accepted
        // for the chin up and the sit up (AD-036).
        "29472BE1": "6FCD7755", // Chest Dip (Weighted): Chest Dip
        "E9E4089F": "6FCD7755", // Chest Dip (Assisted): Chest Dip
        "2C37EC5E": "1B2B1E7C", // Pull Up (Assisted): Pull Up
        "19372ABC": "392887AA", // Push Up (Weighted): Push Up
        "D928C232": "DCF3B31B", // Crunch (Weighted): Crunch
    ]

    /// The exercise whose drawing this one shows: its own, the one it shares, or none.
    public static func pictureTemplateID(for templateID: String?) -> String? {
        guard let templateID else { return nil }
        return knownTemplateIDs.contains(templateID) ? templateID : sharedPictures[templateID]
    }

    public static func needsArtwork(templateID: String?) -> Bool {
        guard let templateID else { return true }
        return pictureTemplateID(for: templateID) == nil && exclusionReasons[templateID] == nil
    }
}
