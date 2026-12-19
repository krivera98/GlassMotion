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

## Souvenirs

With souvenirs on (Companion tab, location set to Always), places you spend 10 minutes or
more at turn into decorations: iOS visit monitoring (App/CompanionVisits.swift) reports the
visit, Apple Maps says what kind of place it was, and the next time it's in a companion
widget it puts the souvenir up and says where it's from. At most three a day.

| Place | Souvenir |
| --- | --- |
| Café, bakery | Mug |
| Park | Flower |
| National park, campground | Plant |
| Beach, marina | Seashell |
| Library, school, university | Books |
| Museum | Painting |
| Restaurant, food market, brewery, winery | Plate |
| Gym | Dumbbell |
| Theater, cinema, nightlife, stadium | Gig poster |
| Shops | Shopping bag |
| Airport | Toy plane |
| A city you haven't been to, away from home | Postcard from it |

Home is the city that comes up most. Souvenirs go in an empty spot, else in place of one
of its own things, else of the oldest souvenir; when it decorates on its own it doesn't
take souvenirs down. Only the kind of place and the city's name are kept, on the phone.

## On the TV (Dayboard)

With the Dayboard app open on a Roku TV, the TV becomes one of the companion's
rooms. In **Companion › TV**, type the Dayboard wake helper's address (for
example `192.168.1.20:8787`). The app and the widget then ask the helper
whether Dayboard is open (it is when the TV synced in the last 20 minutes)
and send it the plan for the next three hours: each change with its room,
the frames to play, the move in between and the speech bubble. On the TV the
companion takes POMO's place on the Home page while it's "on the TV", and a
small card says where it is the rest of the time. The phone has to reach the
helper (home Wi-Fi, or a VPN such as Tailscale); nothing leaves your network.

## Gallery

Every animation as it plays (the moves in between also play backwards for the
opposite move).

### Animations

<table>
<tr><td align="center"><img src="companion/idle.gif" width="140"><br><sub>idle</sub></td><td align="center"><img src="companion/typing.gif" width="140"><br><sub>typing</sub></td><td align="center"><img src="companion/sleep.gif" width="140"><br><sub>sleep</sub></td><td align="center"><img src="companion/snooze.gif" width="140"><br><sub>snooze (alarm)</sub></td></tr>
<tr><td align="center"><img src="companion/walk.gif" width="140"><br><sub>walk</sub></td><td align="center"><img src="companion/stroll.gif" width="140"><br><sub>stroll (bored pacing)</sub></td><td align="center"><img src="companion/bored.gif" width="140"><br><sub>bored</sub></td><td align="center"><img src="companion/lazy.gif" width="140"><br><sub>lazy</sub></td></tr>
<tr><td align="center"><img src="companion/lounge.gif" width="140"><br><sub>lounge (pocket)</sub></td><td align="center"><img src="companion/happy.gif" width="140"><br><sub>happy</sub></td><td align="center"><img src="companion/celebrate.gif" width="140"><br><sub>celebrate</sub></td><td align="center"><img src="companion/pets.gif" width="140"><br><sub>pets</sub></td></tr>
<tr><td align="center"><img src="companion/hungry.gif" width="140"><br><sub>hungry</sub></td><td align="center"><img src="companion/angry.gif" width="140"><br><sub>angry</sub></td><td align="center"><img src="companion/ignoring.gif" width="140"><br><sub>ignoring</sub></td><td align="center"><img src="companion/music.gif" width="140"><br><sub>music</sub></td></tr>
<tr><td align="center"><img src="companion/coffee.gif" width="140"><br><sub>coffee</sub></td><td align="center"><img src="companion/sun.gif" width="140"><br><sub>sun</sub></td><td align="center"><img src="companion/heat.gif" width="140"><br><sub>heat</sub></td><td align="center"><img src="companion/hot.gif" width="140"><br><sub>hot</sub></td></tr>
<tr><td align="center"><img src="companion/cold.gif" width="140"><br><sub>cold</sub></td><td align="center"><img src="companion/rain.gif" width="140"><br><sub>rain</sub></td><td align="center"><img src="companion/storm.gif" width="140"><br><sub>storm</sub></td><td align="center"><img src="companion/windy.gif" width="140"><br><sub>windy</sub></td></tr>
</table>

### Moves in between

<table>
<tr><td align="center"><img src="companion/standup.gif" width="140"><br><sub>stand up from the laptop</sub></td><td align="center"><img src="companion/lieasleep.gif" width="140"><br><sub>lie down to sleep</sub></td><td align="center"><img src="companion/wakeup.gif" width="140"><br><sub>wake up</sub></td><td align="center"><img src="companion/liedown.gif" width="140"><br><sub>lie down, bored</sub></td></tr>
<tr><td align="center"><img src="companion/pocket-situp.gif" width="140"><br><sub>sit up to lounge</sub></td><td align="center"><img src="companion/sitcoffee.gif" width="140"><br><sub>sit down with coffee</sub></td><td align="center"><img src="companion/sitdrink.gif" width="140"><br><sub>sit down with a drink</sub></td><td align="center"><img src="companion/headphoneson.gif" width="140"><br><sub>headphones on</sub></td></tr>
<tr><td align="center"><img src="companion/headphonesoff.gif" width="140"><br><sub>headphones off</sub></td></tr>
</table>

### In context

<img src="companion/in-between-in-context.gif" width="440">

## The art

The frames are cut from the pixel-art sheets, with the background taken out, all on the
same 420 × 420 canvas with the ground line 16 px from the bottom, and the character at the
same size in every animation. They're in `Shared/Renders/companion-<art>-<frame>.png`.

| Art | Frames | Plays when |
|---|---|---|
| `idle` | 6 | Nothing special; also stands in for thinking |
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
| `music` | 6 | You're listening to music (Apple Music, Spotify, or a Shortcuts automation) |
| `pocket` | 6 | Frames 2–5 (`lounge`): sitting on the floor, hands in the pocket, when bored or in the living room or bedroom. Frames 0–1: sitting up from lying down |

The moves in between (`CompanionTransition` in `Shared/Companion.swift`) play when it
changes from one pose to another: each pose is left by getting up to standing and entered
from standing.

| Art | Frames | Plays |
| --- | --- | --- |
| `standup` | 6 | Getting up from the laptop; backwards, sitting down to type |
| `wakeup` | 6 | Waking up; frames 4–5, getting up from sitting on the floor |
| `lieasleep` | 6 | Lying down to sleep |
| `liedown` | 6 | Lying down bored; backwards, getting up again |
| `sitcoffee` | 6 | Sitting down with a coffee; backwards, getting up |
| `sitdrink` | 6 | Sitting down with a cold drink when it's hot; backwards, getting up |
| `headphoneson`, `headphonesoff` | 6, 6 | Before and after listening to music |

In the app they play whenever the animation changes. On the widget each is a short
timeline entry of its own, lined up so the clip starts on its first frame (widget frame
loops turn with the clock from midnight); a few per timeline, to keep memory down.

Animations without their own art yet (`wave`, `eat`, `alert`, `think`)
borrow one; see `CompanionAnimation.art` in `Shared/Companion.swift`. To add art for one,
put `companion-<name>-0.png`, `-1.png`, … in `Shared/Renders/` and point its `art` at it.
How long each frame shows is `frameTime` in the same file.

Rooms: `livingRoom`, `bedroom`, `kitchen`, `office`, `garden`, `hallway`. They're drawn in
code in the same pixel style (`CompanionRoomView`, `Shared/CompanionDecor.swift`); a
`room-<room>.png` (and `room-<room>-night.png`) in `Shared/Renders/` replaces the drawing.

The sheets were cut with a script that finds the frames, takes out the white, and lines
them up (each still pose on its own lowest pixel, the stand-up by the bottom of the pants
because the laptop hangs lower, and a few sheets resized by eye to match idle and the poses
they join); the sheets themselves aren't in the repo.
