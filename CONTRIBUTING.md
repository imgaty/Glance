# Contributing

`Created: 11 October 2026` | `Last updated: 1 January 2027`

A guide to contributing to the Glance project.

<br>

## Project scope

Glance turns the notch into a place for anything worth a glance, starting with
what's playing. It should feel like Apple made it: native SwiftUI and AppKit,
Liquid Glass, SF Symbols, and Apple's spacing and wording.

A feature fits when it's worth seeing at a glance or reaching from the notch,
would look at home in macOS, and works without an account or a server of
Glance's own. Check [Features](docs/FEATURES.md) first, in case it's already
planned or rejected. Glance's only dependency is
[Sparkle](https://sparkle-project.org), for updates; anything else should come
from macOS.

<br>

## Project structure

```text
├── assets/screenshots/       # Documentation screenshots
├── docs/                     # Features and user manual
├── Resources/
│   ├── AppIcon.icon/         # The app icon's layers, for Icon Composer
│   ├── Info.plist            # Info.plist, with the update feed and key
│   └── GlanceShare-*         # The Share extension's Info.plist and sandbox
├── Sources/
│   ├── Glance/
│   │   ├── App/              # Entry point, settings, menu bar, updates
│   │   ├── Media/            # Now Playing, scripting, lyrics, audio
│   │   ├── Notch/            # The notch's window and view
│   │   ├── Onboarding/       # The welcome tour and the permissions
│   │   ├── Player/           # The player and its controls
│   │   ├── Settings/         # The Settings window and pages
│   │   └── Tray/             # The tray: files dropped and what's copied
│   ├── GlancePills/          # Runs Apple's own code for the tour's pills
│   ├── GlanceShare/          # Glance Tray, in the Share menu
│   ├── NowPlayingHelper/     # Reads Now Playing inside perl
│   └── SystemBannerUI/       # What draws macOS's banners, to link with
├── Tests/GlanceTests/        # Unit tests
├── updater/appcast.xml       # Every release, for Check for Updates…
├── build.sh                  # Builds and signs Glance.app
└── release.sh                # Makes and publishes a release
```

<br>

## Running Glance

Building needs Xcode 26 or later, on an Apple silicon Mac with macOS 26 or
later. This builds `build/Glance.app` and opens it with the welcome tour:

```sh
./build.sh --run
```

To open it as if it had never been on this Mac, as `Rebuild` in the menu bar
does, add `--reset`. It erases Glance's settings, caches and permissions, and
moves the tray to the Trash:

```sh
./build.sh --reset --run
```

`Package.swift` also opens in Xcode.

### Trying a live activity

A build from source can show one live activity alone, made up, round after
round, with the rest of the notch off and nothing saved, so Settings stay as
they are. The notch opens only to that activity, and its buttons change only
what's made up:

```sh
open build/Glance.app --args --bench airdrop
```

The scenes are `call`, `callRinging`, `callSwiped`, `callOutgoing`,
`callOngoing`, `callLong`, `callNumber`, `callOtherApp`, `callUnread`,
`screenRecording`, `screenCountdown`, `screenSaving`, `screenSaved`,
`screenSavedToTray`, `screenNotSaved`, `voiceMemo`, `voiceMemoPaused`, `music`,
`airdrop`, `airdropSend`, `airdropReal`, `timer`, `stopwatch`, `charging`,
`lowBattery`, `lowBatteryReal`, `headphones`, `deviceBattery` and
`caseBattery`. In `lowBatteryReal` the button changes the Mac's Low Power Mode.
A number after the name is how long each round lasts, in seconds, 300 unless
said. Open Glance again without it to go back.

Alternatively, click Glance's icon in the menu bar and choose a scene from
**Try a Live Activity**, where each has a name of its own under a label for what
it is: Calls, Recording, Music, AirDrop, Clock and Announced. Choose `None` to
go back.

### Why the Share extension hands over on a pasteboard

Every app extension runs in a sandbox, so `GlanceShare` can't reach the tray
itself. It leaves what's shared on a pasteboard of Glance's own, tells Glance
with a distributed notification, and waits for Glance's answer before it
finishes, so a file the sharing app made only for the moment is kept first.

### Why NowPlayingHelper runs inside perl

Since macOS 15.4, MediaRemote, the private framework behind Control Center's
media controls, only answers processes signed by Apple. `/usr/bin/perl` is one,
and can load a library, so Glance runs its Now Playing reader inside it.

### Why SystemBannerUI is in the sources

macOS 27.3 draws its banners under the menu bar with SystemBannerUI, a private
framework. The welcome tour, the pictures in Settings, and the notch's volume,
brightness, battery, headphones and Focus show those same views rather than
drawings of them, so a change to them in macOS shows in Glance by itself. The
folder has what building with it takes: its interface, and the names of the
parts Glance uses. It's linked weakly, so Glance opens without it on an earlier
macOS, and draws its own. To use one more part of it, add its name to `SystemBannerUI.tbd` and to
`MacBanners.names`, or Glance won't link.

### When macOS moves its own code

Glance runs macOS's own code wherever it can, and has a drawing of its own for
when it can't. An update of macOS can move that code, so what can't be reached
is told in an issue on GitHub, with the error and the versions of macOS and
Glance, and nothing else. Glance has no account there: it sends the issue
through GitHub's `gh`, and only where that's signed in as somebody who may write
to the repository. On any other Mac nothing is sent. To have something new told
too, call `MacTroubles.tell`.

### Why the welcome tour's pills are menu bar items

macOS lets only Apple's own programs have it show a view of theirs in a pill.
What any other app puts in a Live Activity, macOS keeps as pictures, which can't
hold Apple's views or move as they do. A menu bar item can hold anything, so the
tour has one that shows each pill in its turn (`TourItem`). macOS places it,
brings it in and takes it away as it does any other. It also asks for a copy of
it for the menu bar of each other display. That's private, and without it those
copies stand still. The menu bar lights up any item that's pressed, 10 points
wider than what's in it on either side, and an app can't turn that off. The pill
has a light of its own, so a clear window over it takes the presses
(`PillPresses`), and none reaches the item.

### Why GlancePills runs code from Apple's own apps

What's in macOS's own pills, and on the cards they open to, is drawn by Clock,
AirDrop and the other apps they come from. All that's round it is
MenuBarAgent's, the program that runs the menu bar: a pill's black and its
arrow, its card's window and glass, and how they open and close. While an app
uses the camera or the microphone, MenuBarAgent has Control Center's sign for it
take the right end of the app's pill, so a call's and a voice memo's have it. So
that the tour's look and move as macOS's do, after every update of macOS too,
helpers call the functions macOS calls for all three, with a Live Activity
that's made up. They make a copy of each program that can be loaded as a
library, from the Mac they're on and again with every new macOS, and nothing of
Apple's comes with Glance. They find the functions, and what they're given, by
the names they have there. A few of MenuBarAgent's have no name, and are found
by which functions call them, never by their address, as that changes with every
update.

There are two programs of it, as a call's pill and Voice Memos' come from iPad
code, which macOS runs through Mac Catalyst, and one program can't load that and
the Mac's own. `GlancePills` is what's in the `Mac` folder, and
`GlancePillsCatalyst` what's in `Catalyst`. Apple's code for a call looks its
caller up in Contacts, follows the Mac's real calls, and keeps asking for
translation it isn't allowed. The second one shuts itself off from all three
before anything else, so no question comes up and it stands still while it
waits.

Each pill has a helper for its app, and one for the menu bar runs for them all.
An app's draws in layers, the menu bar's puts those in the pill and on its card,
and Glance's menu bar item shows the pill as it runs there. The card is a window
of the menu bar helper's own. As starting one takes half a second, one of each
waits from the start of the step, drawn and at rest, so a pill comes as soon as
its symbol is clicked. Glance only says where the pill is and what was pressed,
and sets no size, color or motion. A button on a call's card tells Apple's own
model of the call what has changed, as FaceTime does, so the card changes the
way Apple has it change. The real menu bar goes on as it is: what MenuBarAgent
takes it over with is never called. The buttons on a card are only seen: there
are some of Glance's own over them, as pressing Apple's could reach what's
really going on, such as your own stopwatch. They're in a window one level over
the card's, which the helper says: under it, no press would reach them.

If a macOS update changes what the helpers go by, that pill doesn't show, and
`MacActivitiesTests` names it. `build.sh` builds both programs by itself, for
arm64e, as Apple's are, which the package manager can't.

### Why the tour's song is told to macOS

macOS shows its own pill and player for anything that says it plays, so the
tour's song takes nothing of Glance's: `GlancePills` tells macOS about it, as
any player does. It isn't Glance that does, as macOS takes a program that has
played for what plays until it quits, even once it has stopped. What the Mac
really plays goes on, and Glance leaves the tour's song out of the notch's own
player.

The bars of macOS's pill go by what the program that plays is heard to play, so
the helper plays half a minute of the song, from Apple's catalog. No one hears
it: a program can ask macOS to mute it, as macOS mutes one for another that
listens to it, and what listens still hears it. The helper plays nothing unless
macOS says it's muted, and stops for good should the sound service start over.

A made-up call can be told to macOS too, but for each one macOS pauses what
plays and opens FaceTime. For the other kinds, macOS only takes the word of its
own apps.

### Why Glance looks for what three fingers take

macOS documents neither reading a trackpad's fingers without a permission nor
turning off its own swipes, which would slide the desktops as three fingers turn
the notch's page. Glance does the first with MultitouchSupport and the second
through the trackpad's input service, as Trackpad settings does, and an update
of macOS can take either away. So it looks for all of it by name each time it
opens, checks how a finger is laid out at every look, and asks whether macOS's
swipes are really off each time three fingers land on the notch. With
Accessibility allowed, it can also catch macOS's swipe on its way to the Dock,
and each way stands in for the other. If anything is gone and nothing stands in,
three fingers are left to macOS, and the rest goes on. `TrackpadTests` names
what's gone, and so does the log, under the category `trackpads`.

### Why build.sh makes optimized debug builds

A release build optimizes Glance as one whole module, which compiles all of it
again each time and takes about a minute and a half. `build.sh` makes a debug
build with `-O` instead: the same optimization level, applied file by file and
incrementally, so a build after a small change compiles only the files it
touches and takes seconds. It builds in `.build/app`, apart from the tests'
build in `.build`, and compiles the String Catalogs and the icon again only
when they change. `./build.sh --release`, which `release.sh` runs, still makes
the whole-module release build that ships.

<br>

## Translations

Glance's words live in String Catalogs, `Resources/Localizable.xcstrings` and
`Resources/InfoPlist.xcstrings`, which `build.sh` compiles into the app. SwiftUI's
`Text("…")` and the like are translatable as they are; anything else the user sees or
hears goes through `String(localized: "…")`. After changing the words, this adds the
new ones to the catalog, and the tests name anything still to translate:

```sh
Tools/sync-strings.sh
```

## Before a pull request

1. Run the tests with `swift test`, or `Cmd U` in Xcode.
2. Format the code:

   ```sh
   xcrun swift-format format --in-place --recursive \
       --configuration .swift-format Sources Tests
   ```

3. Keep the look Apple's: SF Symbols, system controls, and Apple's spacing and
   wording.
4. Don't rename or remove a setting, or change the values it takes, without
   adding the next change to `Preferences.settingsChanges`, which moves the
   old value over once, or everyone loses that setting.
5. Record your changes in `CHANGELOG.md`, under the next version.

For anything larger than a bug fix, open an
[issue](https://github.com/imgaty/Glance/issues) first.

<br>

## Releasing

Releases are zips on
[GitHub Releases](https://github.com/imgaty/Glance/releases), each with the
`appcast.xml` that Glance reads through Sparkle to find new versions.

### The update key, once

Sparkle only installs updates signed with Glance's key. Create it, and copy the
public key it prints into `Resources/Info.plist` as `SUPublicEDKey`:

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys
```

The private key stays in your keychain. Back it up somewhere safe: without it,
no copy of Glance out there can be updated again.

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys -x glance-update-key
```

### Each release

1. Add a `## Release x.y.z` section to `CHANGELOG.md`. It becomes the release
   notes.
2. Run `./release.sh x.y.z`. It sets the version, builds Glance, packs and signs
   `dist/Glance.zip`, and adds it to `updater/appcast.xml`.
3. Open `dist/Glance.zip` and check that Glance works.
4. Commit and push.
5. Run `./release.sh x.y.z --publish` to put it on GitHub. Every copy of Glance
   finds it from then on.
