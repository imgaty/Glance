# Features

`Created: 11 October 2026` | `Last updated: 31 December 2026`

Glance's current, planned, and rejected features.

<br>

## Current features

### Now Playing

Whatever is playing, in almost any app, with its cover, a progress bar to drag
through the song, and buttons to play, pause and skip. You choose in Settings
which apps show. Click the cover to go where it plays from: its browser tab, or
the playlist it plays from in Spotify or Music. While Spotify's DJ chooses the
music, its symbol takes a button's place, moving as the DJ talks. See the
[User Manual](USER-MANUAL.md#the-player).

### Tray

Drag files onto the notch to keep them close, and find what you copied and your
screenshots and screen recordings, newest first. Click something to select it,
double-click to paste it, drag it out, or send it with AirDrop. Copies stay for
30 minutes, 8 hours or 7 days, unless you keep them, and passwords never do.
Open items with any app, add things from any app's Share or Services menu, and
choose apps whose copies stay out. ⌥⇧2 opens it, or three fingers on the open
notch, and it grows wider with what it keeps. See the [User
Manual](USER-MANUAL.md#the-tray).

### Opening the notch

Hover over it, click it, or either, with an optional delay. Swipe down with two
fingers to close it, or up with natural scrolling off, and sideways to change
songs. From any app, ⌥⇧1 opens it with the player and ⌥⇧2 with the tray, or
shortcuts of your choice, and the keyboard works it until it closes. In the
Shortcuts app, Glance has actions to open the player or the tray, and to keep
files in the tray. On a MacBook Pro with Touch, or an iPad over Sidecar, tap it
and drag it the same ways with a finger. See the [User
Manual](USER-MANUAL.md#opening-and-closing).

### Layouts and backgrounds

Two layouts and three backgrounds for the player, on Liquid Glass or a blur, in
the cover's colors or your Mac's accent color, pulsing on the music's biggest
hits.

### Live Activities

While something plays, the closed notch shows its cover and a waveform that
moves with the music. When a new song starts, its name slides out for a moment.
As on the iPhone, it also shows the battery charging or running low, AirPods
and Beats connecting, and files coming in or going out over AirDrop, with a
button to stop them. It counts Clock's timer down and its stopwatch up, with
their buttons, and shows the screen or a voice memo being recorded, with a
button to stop it, and the screen shared by another app in place of macOS's
pill in the menu bar. With several at once, the first keeps the left of the
notch and the second goes in a bubble of its own off the right, as on the
iPhone. With more than one display, music, timers, calls and recordings show on
all of them, and what comes and goes only on the one in focus.
On macOS 27, the titles of the app's menus slide aside in the menu bar to make
room for the notch as it widens, and back as it narrows.
Clock alarms appear when an identifiable ringing alert is available, with the
actions that alert actually offers. Focus changes appear as short
announcements, and the volume and the brightness show as you press their keys,
in place of macOS's banners.
The brightness keys change the monitor in focus, when it takes its brightness
over its cable, rather than always the MacBook's own display.
Song searches started from Control Center or Siri, and shortcuts started from
the Shortcuts app or anywhere else, show beside the camera too.
On macOS 27.4, an app that can control your Mac, or read your keyboard and
mouse, shows there as well, after anything else that's going on, for as long as
it can, in place of macOS's notice in the menu bar.
Each kind can show in the notch, stay in the menu bar, or show nowhere at all,
but for calls, Clock and alarms, which ring and can't be hidden.
See the [User Manual](USER-MANUAL.md#live-activities).

### Timed lyrics

Click the waveform to see the words beside the player, lit line by line as
they're sung, and word by word in `Music` when its lyrics time each word. In
`Music` and `Spotify` they're the app's own, timed the same, read from what the
app keeps on the Mac. Lyrics you write yourself in `Music` show too, without
times. For other players they come from [LRCLIB](https://lrclib.net), and only
show when they match the song.

### Animated covers

Apple Music's animated album covers, whichever app is playing the song.

### Displays without a notch

Macs without a notch get one, and so do external displays, which can be left
out in Settings.

### Updates

Glance checks for a new version once a day and installs it on its own. See the
[User Manual](USER-MANUAL.md#updates).

<br>

## Known limitations

**Apple silicon only.** Glance needs an Apple silicon Mac with macOS 26 or
later.

**Before macOS 27.3.** The menu bar has no Live Activities of the Mac's own, so
they can only show in the notch or be turned off. The slider of the volume and
the brightness shows the level and can't be dragged. `App Control` doesn't show,
as macOS 27.4 is the first to have it. The welcome tour shows its Live
Activities in the notch only.

**Titles in the menu bar.** macOS sets the titles of an app's menus round the
camera and nothing else, and lets no other app move them. Glance shows them
aside, and shows them where they are again as the pointer comes up to them. On
macOS 26, a wide notch covers some of them.

**Shuffle, repeat and favorites.** They work in `Music` and `Spotify`
(favorites in `Music` only); for other apps, and in `Spotify` while its DJ or a
podcast plays, the buttons show dimmed.

**Copies from other devices.** What you copy on an iPhone or iPad, through
Universal Clipboard, isn't kept in the tray.

**Clock's alarms.** Glance sees an alarm only while it rings, through
`Accessibility`. It can't read the alarms you've set, so nothing shows before
one rings, or counts down after you snooze it. Its buttons are the ones Clock's
own alert offers, and that alert stays available.

**Music recognition.** To name a song itself, Glance needs microphone access, a
network connection and ShazamKit, which a copy built from source without a paid
Apple developer account can't use. It then shows the song macOS found.

**Running shortcuts.** Glance shows a run only once Shortcuts reports its
progress: a shortcut with no actions to count, such as one Spotlight runs for
itself, isn't shown. A shortcut that asks for input asks in Shortcuts, not in
the notch.

**Other system activities.** The notch shows nothing for printing, AirPlay to
your Mac, someone viewing it through Screen Sharing, SharePlay, Journal
recording, automatic AirPods routing offers or Live Activities from your iPhone.
With `Show Live Activities in` set to `Notch` and `Accessibility` allowed,
Glance hides those of them that macOS shows in the menu bar, as it does every
other app's, so they show nowhere. `Custom` and `Menu Bar` leave them in the
menu bar.

**macOS 27.3's banners.** On macOS 27.3, macOS doesn't let Glance move the
banners it shows under the menu bar, such as the one for AirPods connecting, out
of sight. Glance covers them with what's behind them instead, which needs
`Accessibility` and `Screen & System Audio Recording`. Without either, they show
beside the notch.

<br>

## Roadmap

- [x] `Animated covers`: Apple Music's animated album covers.
- [x] `More Live Activities`: battery, devices, Clock's timer and stopwatch, recordings.
- [x] `Displays without a notch`: a notch on any display.
- [x] `Now Playing`: whatever is playing, in any app, with its controls.
- [x] `Shortcuts`: shortcuts to open the player and the tray, and actions in
  the Shortcuts app.
- [x] `Timed lyrics`: the words beside the player, line by line.
- [x] `Tray`: files you drop and what you copy, on the notch.
- [x] `Updates`: check for updates, and install them automatically.
- [x] `Calls`: FaceTime and iPhone calls beside the camera, in place of macOS's
  popup.
- [ ] `AI overview`: AI usage and a chat box on the notch.
- [ ] `Homebrew`: install with `brew install --cask glance`.
- [ ] `Notarized releases`: open the first time without the extra step.

<br>

## Rejected

### Connectivity announcements

The iPhone's Dynamic Island shows nothing when Wi-Fi or a Personal Hotspot
connects or drops, so Glance doesn't either. The menu bar already shows the
connection.

### Other devices connecting

Keyboards, mice, trackpads, game controllers and other makers' headphones and
speakers aren't announced. Of the devices connecting, Apple is only known to
show AirPods on the Dynamic Island, so Glance keeps to AirPods and Beats.

### Spotify favorites

Spotify's AppleScript commands can't like a song the way Music's can. Its Web
API can, but only after you sign in to Spotify inside Glance, with Glance
registered as a Spotify developer app. That's a lot of setup, and a lot of
access to your account, for one heart button.
