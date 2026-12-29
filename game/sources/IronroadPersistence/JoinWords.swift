/// The two words a person waiting to be let in reads out to Ollie, such as
/// "amber otter". They only say which request is theirs and open nothing.
enum JoinWords {
    /// 256 plain words that sound different read aloud. Words already given out
    /// are kept in full, so this list can change at any time.
    static let all = """
        acorn alarm amber anchor angel apron atlas aubergine avocado bakery balloon bamboo banjo barrel beacon beetle
        bicycle biscuit blanket bluebell bonfire bramble brick bridge broccoli bronze bucket buffalo butter cabbage
        cabin cactus calendar camel candle canyon caravan cardigan carpet carrot castle cathedral cauliflower cherry
        chimney chocolate cinnamon circle clover cobweb coconut comet compass copper coral cottage cricket crocodile
        crystal cucumber cushion daffodil dagger daisy diamond dinosaur dolphin doughnut dragon drum dustpan elbow
        elephant eleven emerald engine envelope feather firework flamingo flannel forest fossil fountain galaxy garden
        garlic gazelle ginger giraffe glacier goblet goose gorilla gravel guitar hamster harbour harvest hedge helmet
        hippo horizon hurricane igloo island ivory jaguar jasmine jelly jigsaw jungle juniper kangaroo kayak kennel
        kettle keyboard kingdom kitchen koala ladder ladybird lagoon lantern lavender lemon leopard lettuce library
        lighthouse lobster lollipop lotus magnet magpie mandarin mango marathon marble marigold meadow mermaid meteor
        microscope mirror monkey mosaic mountain muffin museum mushroom mustard napkin necklace newspaper noodle
        notebook nutmeg oasis octopus olive onion orange orchard orchestra ostrich otter oven palace pancake papaya
        parsley peacock peanut pebble pelican pencil penguin pepper peppermint piano pickle picnic pigeon pineapple
        pirate popcorn poppy porcupine postcard potato pumpkin puzzle pyramid quarry quilt rabbit raccoon radish
        rainbow raspberry ribbon river robin rocket rosemary ruby saddle salmon sandal saturn saxophone scarecrow
        scissors shovel skateboard spider spinach squirrel starfish sunflower tambourine teapot telescope temple
        thunder tiger toffee tornado tortoise tractor treasure trumpet tulip tunnel turquoise umbrella unicorn valley
        vanilla velvet violin volcano waffle walrus wardrobe waterfall whistle window wizard wombat yacht yoghurt
        zebra zigzag
        """.split(whereSeparator: \.isWhitespace).map(String.init)

    /// Two different words, as the database and the commands write them, that
    /// nobody else who is waiting has.
    static func pick(besides taken: Set<String>) -> String {
        while true {
            let pair = all.shuffled().prefix(2).joined(separator: "-")
            if !taken.contains(pair) { return pair }
        }
    }
}
