import AppIntents
import SwiftUI
import WidgetKit

struct CompanionEntry: TimelineEntry {
    var date: Date
    let room: CompanionRoom
    let shape: BoardShape
    /// The companion is in this room.
    let present: Bool
    /// Where it is (for the note on the door when it isn't here).
    let whereabouts: CompanionRoom
    let asleep: Bool
    let night: Bool
    let name: String
    let moment: CompanionBrain.Moment
    /// The animation's frames, when it's here.
    var frames: [UIImage]
    let backdrop: UIImage?
    /// Shown on the large sizes: the next events and open reminders.
    let agenda: [CompanionAgenda.Item]
    let canSeeAgenda: Bool
    var look: WidgetLook = .color
    /// Seconds for one loop of `frames`, and where in the loop to start (the moves in
    /// between are lined up so they start on their first frame).
    var period: Double = 1
    var phase = 0
}

enum CompanionTimeline {
    /// How far ahead one timeline reaches.
    static let span: TimeInterval = 2 * 3600

    /// The rooms of every companion widget on the Home Screen. When they've changed (a
    /// companion widget added or removed) every widget is redrawn, so they all agree on
    /// where it is.
    static func roomsInUse(including own: CompanionRoom) async -> [CompanionRoom] {
        var rooms: [CompanionRoom] = [own]
        if let infos = try? await WidgetCenter.shared.currentConfigurations() {
            for info in infos where info.kind == "GlassMotionWidget" {
                if let intent = info.widgetConfigurationIntent(of: SelectMediaIntent.self), intent.content == .companion {
                    rooms.append(intent.companionRoom)
                }
            }
        }
        let unique = Array(Set(rooms)).sorted { $0.rawValue < $1.rawValue }
        let saved = CompanionStore.load()
        if Set(saved.rooms) != Set(unique) {
            var state = saved
            state.rooms = unique
            CompanionStore.save(state, reload: true)
        }
        return unique
    }

    static func entries(room: CompanionRoom, size: CGSize, look: WidgetLook, preview: Bool) async -> [CompanionEntry] {
        let size = size.width > 0 ? size : CGSize(width: 364, height: 170)
        let rooms = preview ? [room] : await roomsInUse(including: room)
        // What you're listening to, from Spotify when it's connected.
        var state = preview ? CompanionStore.load() : await CompanionMusic.refresh()
        // Now and then, when it's here and awake, it decorates this room.
        if !preview {
            let now = CompanionSchedule.stay(at: .now, rooms: rooms, state: state)
            if now.room == room, !now.asleep, state.activeReaction(at: .now) == nil,
               let said = CompanionSouvenirs.placeNext(&state, room: room)
                   ?? CompanionDecorator.maybeDecorate(&state, room: room, at: .now) {
                state.reaction = .celebrate
                state.reactionText = said
                state.reactionUntil = Date().addingTimeInterval(CompanionSchedule.beat)
                CompanionStore.save(state, reload: false)
            }
        }
        let agenda = preview ? CompanionAgenda.cached() : await CompanionAgenda.load()
        let weather = preview ? CompanionWeather.cached() : await CompanionWeather.current()
        let now = Date()

        // Each time something changes: it moves, the topic changes, a reaction ends.
        var times: Set<Date> = [now]
        for change in CompanionSchedule.changes(from: now, to: now.addingTimeInterval(span), rooms: rooms, state: state) {
            times.insert(change)
            // It walks out of one room and into the next, then settles down.
            times.insert(change.addingTimeInterval(-CompanionBrain.walkIn))
            times.insert(change.addingTimeInterval(CompanionBrain.walkIn))
        }
        if let track = state.listening, track.until > now { times.insert(track.until) }
        var topic = Date(timeIntervalSinceReferenceDate:
            (floor(now.timeIntervalSinceReferenceDate / CompanionBrain.topicLength) + 1) * CompanionBrain.topicLength)
        while topic < now.addingTimeInterval(span) {
            times.insert(topic)
            topic.addTimeInterval(CompanionBrain.topicLength)
        }
        if let until = state.reactionUntil, until > now { times.insert(until) }
        // Events about to start: count down every 5 minutes in the last half hour.
        for event in agenda.events {
            guard let start = event.date, !event.allDay, start > now, start < now.addingTimeInterval(span) else { continue }
            for minutes in stride(from: 60, through: 0, by: -5) {
                let t = start.addingTimeInterval(-Double(minutes) * 60)
                if t > now { times.insert(t) }
            }
        }
        let sorted = times.sorted().prefix(24)

        return await MainActor.run {
            let shape = BoardShape.matching(size)
            let side = figureSide(shape: shape, size: size)
            // The room, drawn once by day and once by night if the timeline needs both.
            var backdrops: [Bool: UIImage] = [:]
            for night in Set(sorted.map { CompanionSchedule.isNight($0) }) {
                let renderer = ImageRenderer(content: CompanionRoomView(room: room, night: night, decor: state.decor(in: room))
                    .frame(width: size.width, height: size.height))
                renderer.scale = 2
                backdrops[night] = renderer.uiImage
            }
            let list = agenda.events.prefix(3) + CompanionBrain.todayList(agenda, at: now).prefix(4)
            var result: [CompanionEntry] = []
            var transitions = 0
            for (index, date) in sorted.enumerated() {
                let stay = CompanionSchedule.stay(at: date, rooms: rooms, state: state)
                let present = stay.room == room
                let night = CompanionSchedule.isNight(date)
                let moment = CompanionBrain.moment(at: date, state: state, agenda: agenda, weather: weather, stay: stay)
                var entry = CompanionEntry(
                    date: date, room: room, shape: shape, present: present, whereabouts: stay.room,
                    asleep: stay.asleep, night: night, name: state.name, moment: moment,
                    frames: present ? CompanionFrames.frames(moment.animation, side: side) : [],
                    backdrop: backdrops[night], agenda: Array(list),
                    canSeeAgenda: CompanionAgenda.canReadEvents || CompanionAgenda.canReadReminders,
                    look: look, period: moment.animation.period)
                // The move in between (standing up, lying down…), as its own short entry.
                // A few per timeline, to keep the widget's memory down.
                if let previous = result.last, previous.present, present, transitions < 3 {
                    let names = CompanionTransition.frames(from: previous.moment.animation, to: moment.animation)
                    let start = CompanionTransition.aligned(date)
                    let length = Double(names.count) * CompanionTransition.frameTime
                    let next = index + 1 < sorted.count ? sorted[index + 1] : .distantFuture
                    let images = CompanionFrames.images(names, side: side)
                    if !names.isEmpty, images.count == names.count, let last = images.last,
                       start.addingTimeInterval(length + 4) < next {
                        // It holds the last pose a moment, in case the next entry comes late.
                        let clip = images + Array(repeating: last, count: 12)
                        var move = entry
                        move.date = start
                        move.frames = clip
                        move.period = Double(clip.count) * CompanionTransition.frameTime
                        move.phase = CompanionTransition.phase(at: start, count: clip.count)
                        result.append(move)
                        entry.date = start.addingTimeInterval(length)
                        transitions += 1
                    }
                }
                result.append(entry)
            }
            return result
        }
    }

    static func figureSide(shape: BoardShape, size: CGSize) -> CGFloat {
        switch shape {
        case .small: 104
        case .medium: min(150, size.height * 0.88)
        default: 200
        }
    }
}

struct CompanionWidgetView: View {
    let entry: CompanionEntry

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                if let backdrop = entry.backdrop {
                    Image(uiImage: backdrop)
                        .resizable()
                        .widgetAccentedRenderingMode(entry.look.imageRendering)
                        .frame(width: size.width, height: size.height)
                }
                if entry.present {
                    here(size)
                        .transition(.asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .trailing)))
                } else {
                    away(size)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 1.6), value: entry.present)
        }
        .containerBackground(for: .widget) {
            Color(red: 0.95, green: 0.9, blue: 0.82)
        }
    }

    // MARK: Here

    @ViewBuilder
    private func here(_ size: CGSize) -> some View {
        let side = CompanionTimeline.figureSide(shape: entry.shape, size: size)
        // Feet on the floor: the art's ground line is 4% up from the bottom of its frame.
        let floorY = size.height * 0.86 + side * 0.04
        switch entry.shape {
        case .small:
            ZStack(alignment: .topLeading) {
                bubbleButton(fontSize: 12)
                    .frame(width: size.width - 16, alignment: .leading)
                    .offset(x: 8, y: 8)
                figure(side)
                    .position(x: size.width * 0.42, y: floorY - side / 2)
                feedButton(28).position(x: size.width - 24, y: size.height - 22)
                askButton(26).position(x: size.width - 22, y: size.height - 56)
            }
        case .medium:
            ZStack(alignment: .topLeading) {
                figure(side)
                    .position(x: side / 2 + 12, y: floorY - side / 2)
                bubbleButton(fontSize: 14)
                    .frame(width: size.width - side - 40, alignment: .leading)
                    .offset(x: side + 22, y: 14)
                HStack(spacing: 10) {
                    feedButton(32)
                    askButton(32)
                }
                .position(x: size.width - 48, y: size.height - 26)
            }
        default:
            ZStack(alignment: .topLeading) {
                bubbleButton(fontSize: 15)
                    .frame(width: size.width - 28, alignment: .leading)
                    .offset(x: 14, y: 14)
                if entry.canSeeAgenda {
                    agendaNote(width: size.width * 0.5)
                        .offset(x: size.width * 0.46, y: size.height * 0.26)
                }
                figure(side)
                    .position(x: side / 2 + 10, y: floorY - side / 2)
                HStack(spacing: 12) {
                    feedButton(36)
                    askButton(36)
                }
                .position(x: size.width - 58, y: size.height - 30)
            }
        }
    }

    /// The companion, animated; tap to pet.
    private func figure(_ side: CGFloat) -> some View {
        Button(intent: CompanionActionIntent(.pet, room: entry.room)) {
            Group {
                if entry.frames.count > 1, ClockHandRotation.isAvailable {
                    AnimatedFramesView(frames: entry.frames, period: entry.period, fill: false, look: entry.look, phase: entry.phase)
                } else if let first = entry.frames.first {
                    FrameView(image: first, fill: false, look: entry.look)
                } else {
                    CompanionFigure(animation: entry.moment.animation)
                }
            }
            .frame(width: side, height: side)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// What it's saying; tap for the next thing.
    private func bubbleButton(fontSize: CGFloat) -> some View {
        Button(intent: CompanionActionIntent(.next, room: entry.room)) {
            CompanionBubble(text: entry.moment.text, urgent: entry.moment.urgent, fontSize: fontSize)
        }
        .buttonStyle(.plain)
    }

    private func feedButton(_ size: CGFloat) -> some View {
        Button(intent: CompanionActionIntent(.feed, room: entry.room)) {
            roundIcon("fork.knife", size: size)
        }
        .buttonStyle(.plain)
    }

    /// Opens the app to ask it to add an event, reminder or to-do.
    private func askButton(_ size: CGFloat) -> some View {
        Button(intent: OpenURLIntent(CompanionLink.ask)) {
            roundIcon("plus", size: size)
        }
        .buttonStyle(.plain)
    }

    private func roundIcon(_ symbol: String, size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(Color(red: 0.3, green: 0.24, blue: 0.2))
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(0.85)).shadow(color: .black.opacity(0.15), radius: 2, y: 1))
    }

    /// A note on the wall: what's next, and today's reminders with a box to tick.
    private func agendaNote(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Today")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
            if entry.agenda.isEmpty {
                Text("Nothing planned ✿").font(.system(size: 12, design: .rounded))
            }
            ForEach(entry.agenda) { item in
                if item.kind == .reminder {
                    Button(intent: CompanionCompleteIntent(reminder: item.id)) {
                        row(item, symbol: "circle")
                    }
                    .buttonStyle(.plain)
                } else {
                    row(item, symbol: "calendar")
                }
            }
        }
        .foregroundStyle(Color(red: 0.2, green: 0.18, blue: 0.2))
        .padding(10)
        .frame(width: width, alignment: .leading)
        .background(
            Rectangle().fill(Color(red: 1, green: 0.96, blue: 0.7))
                .shadow(color: .black.opacity(0.18), radius: 3, x: 1, y: 2)
        )
        .rotationEffect(.degrees(1.5))
    }

    private func row(_ item: CompanionAgenda.Item, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            Text(item.title).font(.system(size: 12, weight: .medium, design: .rounded)).lineLimit(1)
            Spacer(minLength: 2)
            if let date = item.date, !item.allDay {
                Text(date.formatted(.dateTime.hour().minute()))
                    .font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Away

    /// An empty room, with a note saying where it went, and a button to call it here.
    private func away(_ size: CGSize) -> some View {
        VStack(spacing: entry.shape == .small ? 6 : 10) {
            Image(systemName: entry.asleep ? "moon.zzz.fill" : "pawprint.fill")
                .font(.system(size: entry.shape == .small ? 18 : 22))
                .foregroundStyle(Color(red: 0.4, green: 0.32, blue: 0.26).opacity(0.7))
            Text(entry.asleep ? "\(entry.name) is asleep \(entry.whereabouts.phrase)"
                              : "\(entry.name) is \(entry.whereabouts.phrase)")
                .font(.system(size: entry.shape == .small ? 13 : 15, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(red: 0.25, green: 0.2, blue: 0.18))
            if !entry.asleep {
                Button(intent: CompanionActionIntent(.call, room: entry.room)) {
                    Text("Call \(entry.name) here")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.9)))
                        .foregroundStyle(Color(red: 0.3, green: 0.24, blue: 0.2))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.55)))
        .frame(width: size.width, height: size.height)
    }
}
