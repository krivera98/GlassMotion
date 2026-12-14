# The companion

A little creature that lives in your companion widgets. Each widget is a room. With two
or more companion widgets in different rooms, it walks from one to the other about every
half hour, and every widget agrees on where it is. It:

- reminds you of events about to start and reminders that are due (countdown in the last hour),
- tells you the weather (Open-Meteo, at the location the Sky tab saved),
- shows today's list on the large widget, where you tick reminders off,
- gets hungry (feed it with the fork) and likes being petted (tap it),
- adds events, reminders and to-dos you ask for, in the app, from the widget's + button or with Siri ("Ask GlassMotion companion").

## Adding the art

Until the art is added, a placeholder drawn in code is used. To use real art, put PNGs
with transparent backgrounds in `Shared/Renders/`:

| File | What |
|---|---|
| `companion-<animation>-0.png`, `-1.png`, … | Frames of one animation, square, played in a loop |
| `room-<room>.png` | A room's background (optional) |
| `room-<room>-night.png` | The same room at night (optional) |

Animations and the loop length the widget uses (change `period` in `Shared/Companion.swift`):

| Animation | When | Loop |
|---|---|---|
| `idle` | Nothing special | 2.4 s |
| `walk` | Arriving in a room | 0.8 s |
| `sleep` | 11 PM to 7 AM | 3 s |
| `wave` | Greeting, called to a room | 1.2 s |
| `happy` | Petted, something ticked off or added | 1 s |
| `eat` | Fed | 1.2 s |
| `hungry` | 8 hours without food | 2.4 s |
| `alert` | Event about to start, reminder due | 1 s |
| `rain` | Rain or storms | 2.4 s |
| `sun` | Sunny or hot | 2.4 s |
| `cold` | Cold or snow | 0.6 s |
| `think` | What's next, your list | 2.4 s |

Rooms: `livingRoom`, `bedroom`, `kitchen`, `office`, `garden`, `hallway`.

Keep frames small (about 450 × 450 px is plenty) and loops short (6–12 frames): every frame
of the animation on screen is held in the widget's memory.
