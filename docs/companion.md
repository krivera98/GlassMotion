# The companion

A little hooded creature with a twig and a tomato on its head that lives in your companion
widgets. Each widget is a room. It:

- wanders between your companion widgets like rooms. Every widget agrees on where it is.
  It moves more when it's curious or bored, and never stays put more than two hours.
- acts out the weather (cold, rain, storms, heat, wind, sun) and tells you about it
  (Open-Meteo, at the location the Sky tab saved),
- does what suits the room: types in the office, has coffee in the kitchen, lazes on the
  sofa or in bed, enjoys the sun in the garden,
- has a personality, fixed when it was born: how quickly it gets bored, how much it
  wanders, how lazy it is, how much it decorates. Left alone too long, it gets bored,
  lies around, then goes off to another room,
- decorates its rooms now and then (posters, plants, lamps, fairy lights, a rug…). The
  app's Companion tab shows each room, and you can take things down there,
- reminds you of events about to start and reminders that are due,
- shows today's list on the large widget, where you tick reminders off (it celebrates),
- gets hungry (feed it with the fork), then cross; likes being petted (tap it), but sulks
  and gives you the cold shoulder when left alone too long,
- listens along when you're listening to music: it sees what Spotify is playing (with a
  free Spotify app you make, see the Companion tab), or a Shortcuts automation tells it
  ("When Spotify is opened → Companion Listens Along"),
- notices the lights: happy when they go on, sleepy or cross when they go off,
- adds events, reminders and to-dos you ask for (it types them up), in the app, from the
  widget's + button or with Siri ("Ask GlassMotion companion").

## The art

The frames are cut from the pixel-art sheets, with the background taken out, all on the
same 420 × 420 canvas with the ground line 16 px from the bottom, and the character at the
same size in every animation. They're in `Shared/Renders/companion-<art>-<frame>.png`.

| Art | Frames | Plays when |
|---|---|---|
| `idle` | 6 | Nothing special; also stands in for walking and thinking |
| `typing` | 6 | In the office; writing down something you asked for |
| `snooze` | 6 | Frames 0–1 while asleep (11 PM–7 AM); all six when the alarm goes (7 AM, or an event about to start at night) |
| `storm` | 5 | Thunderstorms |
| `rain` | 4 | Rain |
| `cold` | 4 | Cold or snow |
| `heat`, `hot` | 5, 4 | Hot (they take turns) |
| `windy` | 4 | Wind of 30 km/h or more |
| `sun` | 4 | Sunny days, and in the garden |
| `happy` | 4 | In a great mood, lights on; stands in for alerts and waving for now |
| `bored` | 4 | Left alone longer than it likes |
| `lazy` | 4 | Lazing about, low mood |
| `celebrate` | 6 | Something ticked off, fed when hungry, decorating |
| `coffee` | 6 | In the kitchen in the morning, breaks; stands in for eating for now |
| `pets` | 6 | Petted |
| `hungry` | 6 | 8 hours without food |
| `angry` | 6 | 16 hours without food, a reminder left undone for hours, the lights turned off on it |
| `ignoring` | 6 | Left alone twice as long as it likes: it sulks, and the first pet after that gets the cold shoulder |
| `walk` | 12 (two rows) | Walking into a room (75 seconds, sliding in from the left) and out of it (75 seconds before it leaves, sliding out to the right) |
| `stroll` | 12 (two rows) | Pacing around a room when bored |
| `music` | 6 | You're listening to music (Spotify, or a Shortcuts automation) |

Animations without their own art yet (`wave`, `eat`, `alert`, `think`)
borrow one; see `CompanionAnimation.art` in `Shared/Companion.swift`. To add art for one,
put `companion-<name>-0.png`, `-1.png`, … in `Shared/Renders/` and point its `art` at it.
How long each frame shows is `frameTime` in the same file.

Rooms: `livingRoom`, `bedroom`, `kitchen`, `office`, `garden`, `hallway`. They're drawn in
code in the same pixel style (`CompanionRoomView`, `Shared/CompanionDecor.swift`); a
`room-<room>.png` (and `room-<room>-night.png`) in `Shared/Renders/` replaces the drawing.

The sheets were cut with a script that finds the frames, takes out the white, and lines
them up; the sheets themselves aren't in the repo.
