import SwiftUI

// MARK: - Pixel art

/// A small picture written as rows of letters, one letter a pixel ("." is empty), in the
/// companion's pixel style.
struct PixelArt {
    let rows: [String]
    var width: Int { rows.map(\.count).max() ?? 0 }
    var height: Int { rows.count }

    static let palette: [Character: Color] = [
        "k": Color(red: 0.2, green: 0.18, blue: 0.24),      // outline
        "w": Color(red: 0.96, green: 0.93, blue: 0.84),     // cream
        "W": Color(red: 0.86, green: 0.82, blue: 0.72),     // cream, shaded
        "r": Color(red: 0.84, green: 0.27, blue: 0.2),      // tomato
        "R": Color(red: 0.98, green: 0.55, blue: 0.45),     // tomato shine
        "g": Color(red: 0.4, green: 0.66, blue: 0.33),      // leaf
        "G": Color(red: 0.26, green: 0.47, blue: 0.24),     // leaf, dark
        "y": Color(red: 0.98, green: 0.82, blue: 0.36),     // warm yellow
        "Y": Color(red: 1, green: 0.94, blue: 0.66),        // light
        "b": Color(red: 0.55, green: 0.36, blue: 0.22),     // wood
        "B": Color(red: 0.4, green: 0.25, blue: 0.15),      // wood, dark
        "t": Color(red: 0.78, green: 0.45, blue: 0.3),      // terracotta
        "T": Color(red: 0.62, green: 0.33, blue: 0.22),     // terracotta, dark
        "c": Color(red: 0.62, green: 0.82, blue: 0.95),     // sky
        "m": Color(red: 0.45, green: 0.52, blue: 0.68),     // mountain
        "s": Color(red: 0.5, green: 0.55, blue: 0.72),      // sofa (the hoodie's blue)
        "S": Color(red: 0.36, green: 0.4, blue: 0.56),      // sofa, dark
        "q": Color(red: 0.93, green: 0.7, blue: 0.62),      // quilt
        "Q": Color(red: 0.8, green: 0.54, blue: 0.5),       // quilt, dark
        "p": Color(red: 0.72, green: 0.58, blue: 0.82),     // purple
        "P": Color(red: 0.55, green: 0.42, blue: 0.68),     // purple, dark
        "o": Color(red: 0.92, green: 0.62, blue: 0.4),      // orange
        "e": Color(red: 0.68, green: 0.72, blue: 0.75),     // steel
        "E": Color(red: 0.5, green: 0.54, blue: 0.58),      // steel, dark
        "u": Color(red: 0.42, green: 0.62, blue: 0.9),      // blue
    ]
}

/// Draws pixel art with square pixels `pixel` points wide.
struct PixelArtView: View {
    let art: PixelArt
    let pixel: CGFloat

    var body: some View {
        Canvas { context, _ in
            for (y, row) in art.rows.enumerated() {
                for (x, letter) in row.enumerated() {
                    guard letter != ".", let color = PixelArt.palette[letter] else { continue }
                    let rect = CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: pixel + 0.3, height: pixel + 0.3)
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
        .frame(width: CGFloat(art.width) * pixel, height: CGFloat(art.height) * pixel)
    }
}

// MARK: - Decorations

/// Things the companion puts up in its rooms.
enum CompanionDecorItem: String, Codable, CaseIterable {
    case poster, picture, clock, shelf, lights, plant, lamp, books, tomatoes, beanbag, rug

    enum Place { case wall, ceiling, floor, rug }

    var place: Place {
        switch self {
        case .poster, .picture, .clock, .shelf: .wall
        case .lights: .ceiling
        case .rug: .rug
        default: .floor
        }
    }

    /// "a poster", for what it says when it puts one up.
    var phrase: String {
        switch self {
        case .poster: "a tomato poster"
        case .picture: "a picture"
        case .clock: "a clock"
        case .shelf: "a little shelf"
        case .lights: "fairy lights"
        case .plant: "a plant"
        case .lamp: "a lamp"
        case .books: "some books"
        case .tomatoes: "a tomato plant"
        case .beanbag: "a beanbag"
        case .rug: "a rug"
        }
    }

    var title: String {
        switch self {
        case .poster: "Tomato Poster"
        case .picture: "Picture"
        case .clock: "Clock"
        case .shelf: "Shelf"
        case .lights: "Fairy Lights"
        case .plant: "Plant"
        case .lamp: "Lamp"
        case .books: "Books"
        case .tomatoes: "Tomato Plant"
        case .beanbag: "Beanbag"
        case .rug: "Rug"
        }
    }

    var art: PixelArt {
        switch self {
        case .poster: PixelArt(rows: [
            "kkkkkkkkkk",
            "kwwwwwwwwk",
            "kwwwgGwwwk",
            "kwwwrgwwwk",
            "kwwrrrrwwk",
            "kwrrRrrrwk",
            "kwrRrrrrwk",
            "kwrrrrrrwk",
            "kwwrrrrwwk",
            "kwwwwwwwwk",
            "kwkkkkkkwk",
            "kwwwwwwwwk",
            "kkkkkkkkkk"])
        case .picture: PixelArt(rows: [
            "bbbbbbbbbbbb",
            "bccccccccccb",
            "bccccccyyccb",
            "bccccccyyccb",
            "bcccmccccccb",
            "bccmmmcccmcb",
            "bcmmmmmcmmmb",
            "bmmmmmmmmmmb",
            "bggggggggggb",
            "bbbbbbbbbbbb"])
        case .clock: PixelArt(rows: [
            "..kkkkkk..",
            ".kwwwwwwk.",
            "kwwwwkwwwk",
            "kwwwwkwwwk",
            "kwwwwkkkwk",
            "kwwwwwwwwk",
            "kwwwwwwwwk",
            ".kwwwwwwk.",
            "..kkkkkk.."])
        case .shelf: PixelArt(rows: [
            "....g.g.....",
            "...gGgGg..ru",
            "....ggg...ru",
            "...ttttt..ru",
            "...TTTTT..ru",
            "bbbbbbbbbbbb",
            "BBBBBBBBBBBB",
            ".B........B."])
        case .lights: PixelArt(rows: [
            "kk.......kkk.......kkk.......kk",
            "..kk...kk...kk...kk...kk...kk..",
            "....kkk.......kkk.......kkk....",
            "...y...u....r...g....y...u..r..",
            "...Y...u....R...g....Y...u..R.."])
        case .plant: PixelArt(rows: [
            "...g..g...",
            "..gGg.gg..",
            ".ggGgggGg.",
            "gggGggGggg",
            ".gggGgggg.",
            "..gggGgg..",
            "...ggGg...",
            "....gg....",
            "..tttttt..",
            "..TTTTTT..",
            "..tttttt..",
            "...tttt...",
            "...tttt..."])
        case .lamp: PixelArt(rows: [
            "..yyyyy..",
            ".yyYYYyy.",
            "yyyyyyyyy",
            "yyyyyyyyy",
            "....k....",
            "....k....",
            "....k....",
            "....k....",
            "....k....",
            "....k....",
            "....k....",
            "....k....",
            "....k....",
            "....k....",
            "..kkkkk.."])
        case .books: PixelArt(rows: [
            ".rrrrrrrr..",
            ".rwwwwwwr..",
            "uuuuuuuuu..",
            "uwwwwwwwu..",
            "..ggggggggg",
            "..gwwwwwwwg",
            ".ppppppppp.",
            ".pwwwwwwwp."])
        case .tomatoes: PixelArt(rows: [
            "...g.g....",
            "..gGgGg...",
            ".grgggrg..",
            "gRrggrRgg.",
            ".rrgGgrr..",
            "..gggrg...",
            "...gRrg...",
            "....rg....",
            "..tttttt..",
            "..TTTTTT..",
            "..tttttt..",
            "...tttt..."])
        case .beanbag: PixelArt(rows: [
            "....pppppp......",
            "..pppppppppp....",
            ".ppppPpppppppp..",
            "pppppPPppppppppp",
            "pppppppppppppppp",
            "pppppppppppppppp",
            ".pppppppppppppp.",
            "..PPPPPPPPPPPP.."])
        case .rug: PixelArt(rows: [
            ".oooooooooooooooooooooooooo.",
            "oyoyoyoyoyoyoyoyoyoyoyoyoyoo",
            "ooyoyoyoyoyoyoyoyoyoyoyoyooo",
            ".oooooooooooooooooooooooooo."])
        }
    }
}

/// One thing in one place in a room.
struct CompanionDecor: Codable, Equatable, Identifiable {
    var item: CompanionDecorItem
    var slot: Int
    var id: Int { slot }
}

/// The places in a room where things go, as fractions of the room: wall spots, the
/// ceiling, the floor corners and the middle of the floor.
enum CompanionDecorSlot {
    static let all: [(place: CompanionDecorItem.Place, x: CGFloat, y: CGFloat)] = [
        (.wall, 0.13, 0.34),
        (.wall, 0.40, 0.26),
        (.ceiling, 0.5, 0.0),
        (.floor, 0.06, 0.8),
        (.floor, 0.95, 0.8),
        (.rug, 0.45, 0.86),
    ]
}

extension CompanionRoom {
    /// The big piece of furniture that's always there.
    var furniture: PixelArt {
        switch self {
        case .livingRoom: PixelArt(rows: [
            "..SSSSSSSSSSSSSSSSSSSSSSSS..",
            ".SsssssssssssssssssssssssS.",
            ".SsssssssssssssssssssssssS.",
            ".SsssssssssssssssssssssssS.",
            "SSSSSSSSSSSSSSSSSSSSSSSSSSSS",
            "SsSsssssssssssssssssssssSsSS",
            "SsSsssssssssssssssssssssSsSS",
            "SsSSSSSSSSSSSSSSSSSSSSSSSsSS",
            "SssssssssssssssssssssssssssS",
            "SSSSSSSSSSSSSSSSSSSSSSSSSSSS",
            ".BB......................BB."])
        case .bedroom: PixelArt(rows: [
            "BB............................",
            "BBb...........................",
            "BBwwwwww......................",
            "BBwwwwwwqqqqqqqqqqqqqqqqqqqqBB",
            "BBWWWWWWqqqqqqqqqqqqqqqqqqqqBB",
            "BBqqqqqqqqqqqqqqqqqqqqqqqqqqBB",
            "BBQQQQQQQQQQQQQQQQQQQQQQQQQQBB",
            "BBbbbbbbbbbbbbbbbbbbbbbbbbbbBB",
            "BB..........................BB"])
        case .kitchen: PixelArt(rows: [
            "......kkkkk...............",
            ".....kEEEEEk.......gg.....",
            ".....kEEEEEk......tttt....",
            "wwwwwwwwwwwwwwwwwwwwwwwwww",
            "WWWWWWWWWWWWWWWWWWWWWWWWWW",
            "bbbbbbbbbbbb.bbbbbbbbbbbbb",
            "bBBBBBBBBBBb.bBBBBBBBBBBBb",
            "bBBBBBBBBBBb.bBBBBBBBBBBBb",
            "bBBBBkBBBBBb.bBBBBkBBBBBBb",
            "bBBBBBBBBBBb.bBBBBBBBBBBBb",
            "bBBBBBBBBBBb.bBBBBBBBBBBBb",
            "bbbbbbbbbbbb.bbbbbbbbbbbbb"])
        case .office: PixelArt(rows: [
            ".......kkkkkkkkkk.........",
            ".......kuuuuuuuuk.........",
            ".......kucuuuuuuk.........",
            ".......kuuuuuuuuk.........",
            ".......kkkkkkkkkk.........",
            "...........kk.......rr....",
            ".........kkkkkk....wwww...",
            "bbbbbbbbbbbbbbbbbbbbbbbbbb",
            "BBBBBBBBBBBBBBBBBBBBBBBBBB",
            ".BB....................BB.",
            ".BB....................BB.",
            ".BB....................BB.",
            ".BB....................BB.",
            ".BB....................BB."])
        case .garden: PixelArt(rows: [
            ".......gggggg.......",
            ".....gggggggggg.....",
            "...gggGggggggGggg...",
            "..ggggggggGgrggggg..",
            ".gggGgggggggggGgggg.",
            ".gggrgggGgggggggggg.",
            "gggggGgggggggGgggrgg",
            ".gggggggggggggggggg.",
            "..ggggGgggggggGggg..",
            "....gggggggggggg....",
            "........bb..........",
            "........bb..........",
            "........bb..........",
            "........bB..........",
            ".......bbBb........."])
        case .hallway: PixelArt(rows: [
            "BBBBBBBBBBBBBB",
            "BbbbbbbbbbbbbB",
            "BbBBBBbBBBBBbB",
            "BbBbbBbBbbbBbB",
            "BbBbbBbBbbbBbB",
            "BbBBBBbBBBBBbB",
            "BbbbbbbbbbbbbB",
            "BbbbbbbbbbbyyB",
            "BbbbbbbbbbbyyB",
            "BbBBBBbBBBBBbB",
            "BbBbbBbBbbbBbB",
            "BbBbbBbBbbbBbB",
            "BbBbbBbBbbbBbB",
            "BbBBBBbBBBBBbB",
            "BbbbbbbbbbbbbB"])
        }
    }
}

// MARK: - Decorating

/// Every so often, when it's in a room with nothing better to do, the companion puts
/// something up (or swaps something out). Tidier companions do it more.
enum CompanionDecorator {
    /// Decorates `room` if it's time. Returns what it did, for it to say.
    static func maybeDecorate(_ state: inout CompanionState, room: CompanionRoom, at date: Date) -> String? {
        let personality = state.personality
        var placed = state.decor(in: room)
        let beat = CompanionSchedule.beatIndex(date)
        let first = placed.isEmpty
        if !first {
            let wait = (10 - 6 * personality.tidiness) * 3600 * (state.isBored(at: date) ? 0.5 : 1)
            guard date.timeIntervalSince(state.lastDecorated ?? state.born) >= wait,
                  CompanionSchedule.roll(beat, 21) < 0.35 + 0.5 * personality.tidiness else { return nil }
        }
        let taken = Set(placed.map(\.slot))
        let free = CompanionDecorSlot.all.indices.filter { !taken.contains($0) }
        // An empty spot if there is one, otherwise swap something.
        let slot: Int
        if !free.isEmpty {
            slot = free[Int(CompanionSchedule.roll(beat, 22) * Double(free.count))]
        } else {
            slot = Int(CompanionSchedule.roll(beat, 23) * Double(CompanionDecorSlot.all.count))
        }
        let place = CompanionDecorSlot.all[slot].place
        let have = Set(placed.map(\.item))
        let choices = CompanionDecorItem.allCases.filter { $0.place == place && !have.contains($0) }
        guard !choices.isEmpty else { return nil }
        let item = choices[Int(CompanionSchedule.roll(beat, 24) * Double(choices.count))]
        placed.removeAll { $0.slot == slot }
        placed.append(CompanionDecor(item: item, slot: slot))
        var all = state.decor ?? [:]
        all[room.rawValue] = placed
        state.decor = all
        state.lastDecorated = date
        return first ? "Making myself at home here!" : ["I put up \(item.phrase)!", "How about \(item.phrase) here?",
                                                       "Redecorating… \(item.phrase)!"][Int(CompanionSchedule.roll(beat, 25) * 3)]
    }
}
