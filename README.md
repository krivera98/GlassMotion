# GlassMotion: GIF and video widget for iOS

![App icon: default, dark and tinted](Tools/icon-preview.png)

An iPhone/iPad app with a Home Screen widget that shows your GIFs, short video clips and
photos. The picture keeps its full color when the Home Screen uses the Liquid Glass
tinted or clear look (iOS 26).

## What it does

- **App:** pick GIFs, videos or photos from Photos or Files. Each one is saved as a set of
  frames in a shared App Group folder. Long-press an item to rename or delete it.
- **Widget:** one GlassMotion widget, in small, medium, large and extra large (iPad). Add
  it in the size you want, then touch and hold it and tap **Edit Widget**: **Show** picks a
  photo/GIF/video, the sky map or a pass, and the options below it change to match
  (media, frame, Second and Third Photo for frames that hold more than one, fill or fit,
  animation, pass, map style). **Colors** (Original, White, Black, Pink, Mint, Blue, Yellow,
  Lavender) and **Font** (Original, Rounded, Serif, Typewriter, Handwritten, Wide) restyle
  frames (paper, tape, camera bodies, a caption on polaroids), passes and the sky dome.
  Add several widgets to show different things.
- **Liquid Glass:** each widget has a **Style** option in Edit Widget. **Color** (the
  default) keeps full colors on a Clear or Tinted Home Screen, using
  `.widgetAccentedRenderingMode(.fullColor)`; without it iOS turns widget pictures into
  a washed-out single color. **Glass** lets iOS tint the widget like the rest of the Home
  Screen; the sky map then drops its black sky, so the stars and paths float on the
  wallpaper. iOS only applies glass on a Clear or Tinted Home Screen (Edit > Customize);
  on the Default one, widgets can't be see-through and both styles look alike.

## Sky Above You

The **Sky** tab and the widget's **Sky Map** paint the sky over where you are on a
dome ceiling, as if standing right under a glass dome and looking straight up: its base
is a circle overhead, a bronze lattice of panels shrinks toward the oculus in the middle,
and a lit ledge runs round the base. North is at the top (south in the southern
hemisphere) and east on the left. Small and large widgets show the whole circle; the medium
one is zoomed in so the sky fills it. The lattice is solid; the dotted lines are paths through the sky.

- **Planets, the Sun and the Moon**, with dotted paths for the next 24 hours. As the sky
  turns, these form rings around the pole star.
- **The ISS, Hubble and China's Tiangong station**, with their path for about the next
  orbit: the long arcs across the sky.
- **JWST**, drawn at the point opposite the Sun. It orbits a point 1.5 million km beyond
  Earth on the night side, so this is within about 15 degrees.
- **925 stars brighter than magnitude 4.5**, with faint daily circles for the brightest.

**Map Widget** (in the Sky tab) previews the widget at each size, lets you choose Color
or Glass and labels, and saves them; the widget follows what you saved unless you pick
something else in Edit Widget. iOS doesn't let apps place widgets themselves, so the
screen also lists the steps to add it from the widget gallery. If Sky Above You isn't in
the gallery after updating, restart the iPhone once: iOS keeps an old list of an app's
widgets.

The app follows your location while the Sky tab is open. The widget gets a fresh
location each time it refreshes (about every 30 minutes, when iOS allows), so the map
follows you as you move. Your location stays on the phone. The only download is public
satellite orbit data from CelesTrak, at most every 12 hours.

How accurate it is: the Sun, Moon and planets are within 0.05 degrees (checked against
astropy). Satellites use the published orbits with the main drift terms, within about 10
km of the full SGP4 model over a day, or about 1 degree on the map.



Widgets cannot play video or GIFs: WidgetKit draws them as still snapshots. The app
converts each GIF or clip into frames (at most 30), and the widget uses WidgetKit's
clock-hand rotation, the same thing that moves the hands on analog clock widgets, to show
the frames in turn (`Widget/AnimatedFramesView.swift`).

- That modifier is **not documented by Apple**, and the iOS 18 and iOS 26 SDKs no longer
  declare it, so the widget finds it inside iOS at run time
  (`Tools/probe-clockhand.swift` shows how its settings were worked out). A future iOS
  could remove it; the widget then shows the first frame. App Review could also question
  it, which doesn't matter for sideloading.
- **No sound**, and videos use only their **first 4 seconds** (`maxVideoSeconds` in
  `App/FrameExtractor.swift`).
- Widgets have a memory limit of about 30 MB, so long GIFs get fewer frames and
  animated items get lower resolution than still photos. A 6-second GIF plays at about
  5 frames a second.
- iOS may pause widget animation in Low Power Mode or when the screen dims.

## Frames

In Edit Widget, the GIF & Video widget can put the picture in a **Taped Polaroid**,
**Pinned Polaroid** (blue push pins), **Photo Stack** (old prints underneath), **Film
Strip** or the back of a **Camera**. Wide widgets show two polaroids or three film frames,
each playing from a different point. **Background** picks what's behind the frame on the
Default Home Screen (dark, light or cork board). On the Clear or Tinted Home Screen, iOS
removes the background, so the frame sits right on the glass. **Widget Frames** in the
Media tab previews them all with your own pictures.

## Pass

The **Pass** tab and the **Pass** widget show the passes below. The widget comes in all
three sizes, each with its own layout: small is a torn-off ticket stub, a date-due slip or
a compact pass with the route and countdown; large is a tall ticket with a big poster, a
book card with ten lines, or a full boarding pass with the stub along the bottom. The Pass
tab previews whichever size you pick.

- **Movie Ticket**: your last film, from Letterboxd (your profile's public RSS feed) or
  from your own Jellyfin server (Jellyfin's built-in API, no plugin; sign in with Quick
  Connect or a username and password), with its poster, a ticket number and a QR code. Or
  type a film in.
- **Library Card**: a reading record. The top line is the book you're reading now, its due
  date is when you'll finish at your own pace (worked out from the pages you log), and the
  books you've finished are stamped below and crossed off. Books come from Fable or
  Goodreads, your choice. Fable: sign in with your Fable email and password (your lists are
  found for you and pages you log are sent back to Fable), or share your Currently Reading
  and Finished lists. Fable has no official API, so this works the way Fable's own app
  does (as documented by the open-source ShelfSync project) and may break if Fable changes
  it. Fable doesn't give out your page, so you log it with Log Page.
  Goodreads: your public Currently Reading and Read shelves, with your page taken from
  the progress updates you post.
- **Boarding Pass**: filled from your actual boarding pass. Import a screenshot from the
  airline app, the Wallet pass file, the PDF from the airline's email, or scan the
  barcode with the camera. The barcode (IATA BCBP) gives your name, flight, route, seat,
  class and booking code; the time and gate come from the printed text when shown. Or
  find the flight in your calendar, or type it in. The plane moves along the route from
  when the countdown starts until departure. On the small widget the pass sits tucked in
  a passport with only its top showing, and the plane is the countdown.

Each pass has a **Style** button (the palette icon): pick a color palette or your own
accent color, and mix fonts for titles, text and handwriting. Besides iOS's own fonts it
includes Special Elite (typewriter), Nanum Brush Script (ink brush), Mrs Saint Delafield
(fine script), Homemade Apple (handwriting) and Syncopate (wide), all open-license.

## Sideload it with Impactor (no Mac needed)

GitHub builds an unsigned `GlassMotion.ipa` on a Mac runner every time `main` changes
(`.github/workflows/build.yml`).

1. On GitHub, open **Actions > Build IPA**, click the latest green run, and
   download **GlassMotion-ipa** under Artifacts. Unzip it to get `GlassMotion.ipa`.
2. Open it in Impactor, sign in with your Apple ID, and install it on your iPhone.
   Leave the app extension (the widget) included.
3. On the iPhone, trust your Apple ID under **Settings > General > VPN & Device
   Management**, and turn on **Developer Mode** if iOS asks for it.

With a free Apple ID the app stops opening after 7 days; install it again with Impactor
to renew it (your saved GIFs stay). The app and the widget count as 2 of the 10 app IDs a
free account can register per week.

The widget and app share files through an App Group. Impactor gives the group a new name
when it re-signs, and the app reads the real name from its signing profile. If the app
shows an orange App Group warning, the widget won't see your media: tell me which
Impactor version you used.

## Build it yourself (needs a Mac with Xcode 26)

1. Install XcodeGen: `brew install xcodegen`
2. Open `project.yml` and change the two lines at the top to your own name, for example
   `BUNDLE_ID_PREFIX: com.yourname` and `APP_GROUP_ID: group.com.yourname.glassmotion`.
   The App Group ID must start with `group.`.
3. In the repository folder, run `xcodegen generate`, then open `GlassMotion.xcodeproj`.
4. Select each target (GlassMotion and GlassMotionWidget), open **Signing &
   Capabilities**, and choose your team. A free Apple ID works, but the app then has to
   be reinstalled from Xcode every 7 days.
5. Plug in your iPhone, pick it as the run destination, and press Run.
6. Add a GIF in the app, then add the **GlassMotion** widget from the Home Screen editor.

If the app shows an orange warning about the App Group, signing didn't create the group:
check that both targets list the same App Group under Signing & Capabilities.

## Files

| Path | Purpose |
| --- | --- |
| `project.yml` | XcodeGen project: app, widget extension, App Group |
| `Shared/MediaStore.swift` | Saves and loads frames in the App Group (used by both) |
| `App/FrameExtractor.swift` | GIF/APNG/WebP/photo and video to frames, sized for the widget |
| `App/ContentView.swift` | Library, import from Photos/Files, rename, delete |
| `Widget/MediaIntent.swift` | Edit Widget options: media, sizing, animate |
| `Widget/GlassMotionWidget.swift` | Widget, timeline, full-color frame view |
| `Widget/AnimatedFramesView.swift` | Frame-by-frame animation on the Home Screen |
| `App/Assets.xcassets` | App icon: light, dark and tinted versions |
| `Tools/make-icon.py` | Draws the icon (`python3 Tools/make-icon.py`, needs Pillow) |
| `Shared/Astronomy.swift` | Sun, Moon, planet and satellite positions |
| `Shared/BrightStars.swift` | Star catalog (from the HYG database) |
| `Shared/SkyMap.swift` | Builds and draws the sky map |
| `Shared/SkyStore.swift` | Location and satellite orbits shared with the widget |
| `App/SkyView.swift` | Sky tab |
| `App/SkyWidgetDesigner.swift` | Map Widget designer: style, labels, preview |
| `Shared/SkyWidgetSettings.swift` | Widget look saved by the designer |
| `Widget/SkyMapWidget.swift` | Sky Above You widget |
| `Shared/PhotoFrames.swift` | Polaroid, photo stack, film strip and camera frames |
| `App/FrameGallery.swift` | Frame previews in the Media tab |
| `Shared/PassStore.swift` | Saved passes, QR codes and barcodes |
| `Shared/PassCards.swift` | Movie ticket, library card and boarding pass designs |
| `App/PassFeeds.swift` | Letterboxd and Fable feeds, flight from Calendar |
| `App/BoardingPassImport.swift` | Boarding pass import: barcode, Wallet pass, screenshot, PDF, camera |
| `App/PassView.swift` | Pass tab and its editors |
| `App/PassSetup.swift` | Step-by-step setup for each pass, and Log Page |
| `App/JellyfinFeed.swift` | Jellyfin sign-in (Quick Connect or password) and last film |
| `App/FableAccount.swift` | Fable sign-in, lists and page updates |
| `App/Keychain.swift` | Sign-in tokens |
| `Widget/PassWidget.swift` | Pass widget |

## Credits

Fonts in `Shared/Fonts`: Special Elite, Syncopate and Homemade Apple (Apache License 2.0);
Mrs Saint Delafield and Nanum Brush Script (SIL Open Font License 1.1), from Google Fonts.


- Star positions: [HYG database](https://github.com/astronexus/HYG-Database) v4.1 by
  David Nash, CC BY-SA 4.0.
- Planet positions: orbital elements from Paul Schlyter's
  [How to compute planetary positions](https://stjarnhimlen.se/comp/ppcomp.html).
- Satellite orbits: [CelesTrak](https://celestrak.org).
