# GlassMotion: GIF and video widget for iOS

![App icon: default, dark and tinted](Tools/icon-preview.png)

An iPhone/iPad app with a Home Screen widget that shows your GIFs, short video clips and
photos. The picture keeps its full color when the Home Screen uses the Liquid Glass
tinted or clear look (iOS 26).

## What it does

- **App:** pick GIFs, videos or photos from Photos or Files. Each one is saved as a set of
  frames in a shared App Group folder. Long-press an item to rename or delete it.
- **Widget:** small, medium, large and extra large (iPad). Touch and hold the widget, then
  tap **Edit Widget** to choose the media, *Fill* or *Fit*, and whether it animates.
  Add several widgets to show different GIFs.
- **Liquid Glass:** every image uses `.widgetAccentedRenderingMode(.fullColor)`. Without
  it, tinted and clear modes turn widget pictures into a washed-out single color. In those
  modes iOS replaces the black background with glass, and the picture stays in color.

## How the animation works, and its limits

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
