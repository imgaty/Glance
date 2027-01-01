# User Manual

`Created: 11 October 2026` | `Last updated: 1 January 2027`

Installing, using, updating, and removing Glance and all its features.

<br>

## Installation

Glance needs a Mac with Apple silicon and macOS 26 or later.

### From a release

Download `Glance.zip` from the
[releases](https://github.com/imgaty/Glance/releases/latest). If your browser
doesn't unpack it, open it, then open Glance.

Opened from anywhere but Applications, Glance offers to move there itself, at
the notch: drag its icon up to **Applications**. Alternatively, click
**Applications**, or press Return. Glance copies itself there, in place of an
older copy, and opens again from there. If your account can't change
Applications, it goes to the one in your home folder. The downloaded copy stays
where it is, and you can delete it.

Click **Not Now** to use Glance from where it is; it doesn't ask again. If the
copy fails, **Show in Finder** shows you the downloaded Glance, to drag to
Applications yourself.

### Opening it the first time

Glance is signed but not notarized by Apple, so the first time it opens, macOS
says it couldn't verify it. Click **Done**, then:

1. Open **System Settings > Privacy & Security**.
2. Scroll down to "Glance was blocked to protect your Mac." and click
   **Open Anyway**.
3. Confirm with your password or Touch ID, and click **Open Anyway** once more.

macOS remembers the choice, so updates open without asking. Alternatively, run
this in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Glance.app
```

### From source

Building needs Xcode 26 or later. Clone the repository, then build and open
Glance:

```sh
git clone https://github.com/imgaty/Glance.git
```
```sh
cd Glance && ./build.sh --run
```

The app is built into `build/Glance.app`. See [Contributing](../CONTRIBUTING.md)
for more.

In builds made from source, click Glance's icon in the menu bar and choose
**Try a Live Activity** to try made-up activities. **Add a Second** places
another beside the first. Choose **None** to return to your usual activities.
Test timers, calls and recordings change only their made-up activity.
**Sound Output** still shows your Mac's actual outputs.

### The welcome tour

The first time Glance opens, a short tour teaches it at the notch itself, one
thing at a time: opening it, changing songs, showing the lyrics and closing it,
then dropping a photo in the tray, going there from the player to find it, and
keeping screenshots there. A card under the notch says what to do, and the tour
goes on once you've done it, whichever way: with a swipe, a click, the player's
own buttons, or ⌥⇧1 and ⌥⇧2. A swipe it teaches counts with the pointer anywhere
on the display. What your Mac or your settings have no use for is left out, such
as the swipes without a trackpad.

What needs a permission says why first, then macOS asks. The tour goes on once
you've allowed it: if you turn it down, **Allow** asks again. To change the
permissions later, use **Settings > General > Permissions**.

Near the end, Live Activities show in the notch one after another, made up.
Click a symbol on the card to see that one and keep it there, and click it again
to go on with the rest. What's only said for a moment, such as a low battery,
goes by itself and comes again. Open one as you would any other, and try its
buttons, which change nothing on your Mac: one you stop or close is back two
seconds later.

From macOS 27.3, **Use menu bar** has macOS show them, in the menu bar or as a
banner under it. A click opens one there too, with buttons to try. A call has
macOS's own sign for the camera at its right end, or for the microphone once you
turn the camera off on its card, and a voice memo has the microphone's, as macOS
says there what a real one uses. On a call's card, **…** opens the menu macOS
has there, which any click closes again, and the keypad is gray, as a FaceTime
call has no use for it. The song's waveform moves as macOS has it move: for five
seconds as the song begins, and while the pointer is on it. It moves to half a
minute of the song, which plays without a sound and needs the internet. **Use
notch** brings them back: yours show wherever they are.

Until the tour is over yours stay hidden, on every display, but for what rings:
a call, a timer or an alarm.

On a MacBook whose low battery shows in the notch, the tour then asks for power
control, which lets the button beside it turn on Low Power Mode. **Allow** opens
**System Settings > General > Login Items & Extensions**: turn on Glance under
**Background App Activity**, with an administrator's approval, and System
Settings closes by itself. If macOS remembers that you allowed it before, it's
on at once. The tour doesn't ask if your account isn't an administrator's, or if
your copy of Glance was built without a signing certificate.

**Allow** means macOS asks next. **Skip** goes on to the next step, and the arrow
beside them goes back to the one before. A permission can't be skipped.

<br>

## Language

Glance speaks the language macOS shows it in, so there's nothing to set in Glance,
and it comes in every language macOS does. To use another one for Glance alone,
choose it in **System Settings > General > Language & Region > Applications**, then
open Glance again. The same words macOS uses, such as those for its own settings,
are taken from macOS. Names like AirDrop and Spotify stay as they are, and so does
what a song or a file calls itself.

In Arabic and Hebrew, Glance reads right to left: the notch, Settings, the
welcome tour and the tray's row mirror, and so do the arrows, swipes and
scrolling that move through them. Playback doesn't: the progress bar still fills
from the left, previous stays on the left and next on the right, and the same
swipe still brings the next song. Times and percentages use the digits of your
language and region.

## Opening and closing

Click the notch to open it, or hover over it, depending on
**Settings > Behavior > Open with**: `Click` at first, `Hover`, or
`Hover or click`. Opened with a click, the player and the tray stay open with
the pointer away, until you click outside the notch, press Escape (with
`Accessibility` allowed) or swipe it closed. Opened by hovering, the notch
closes as the pointer leaves it, whatever it shows. A live activity opened with
a click goes back beside the camera by itself three seconds after the pointer
leaves it; point at it again and the three seconds start over. The choice of
`Open with` holds for every live activity: with `Click`, the pointer only swells
the notch, and a device or a Focus extends only when clicked. What needs you
opens by itself (see [Live Activities](#live-activities)). With no song, playing
or paused, and no live activity, there's no player to open: the notch opens to
the tray, and with the tray off it stays closed, though it still swells under
the pointer and gives under a click. The player's shortcut then does nothing,
and swiping stays on the tray. A paused song leaves the notch after a moment;
clicking or hovering then opens the tray, with the player a swipe away, or the
player with the tray off. The player's shortcut still opens the player. Swipes
follow your fingers and settle on their own spring; changing tools keeps the
notch open, including while the pointer remains over the wider tray. Tools
remain interactive during animation.

With the pointer on it, the closed notch swells a little at its ends and bottom,
leaning toward the pointer: the end nearer the pointer reaches out, the other
stays still. Only the black follows the pointer: what the notch shows, such as
the cover and the waveform, doesn't move. A bubble beside it swells and leans
too, and the notch's swell pushes its black along, with its own symbol staying
where it is. Pressing gives back the width, keeping the height, and letting go
opens it. A pointer only passing over barely swells it, and nothing happens as
it only comes near. The open notch takes no notice of the pointer.

The moment the arrow touches the closed notch, or its bubble, it starts
shrinking into it, toward where it touches, and the notch swells; the moment it
leaves the notch as drawn, it grows back out of its edge, where it last touched,
and the notch settles. It grows back more quickly the less it had shrunk, and
moving it away fast brings it back to its full size within a short distance of
the notch. The part of the arrow on the notch is hidden under it, so moved onto
it fast, the arrow slides under the notch as it shrinks. Flung up against the
top of the screen under the notch, it's gone at once. It's the arrow as it shows
on your screen, at the size set in **System Settings > Accessibility >
Display**; other pointers, such as the text cursor, don't shrink. Pressing on
the notch keeps it shrunk until the notch opens, and a pointer coming onto it
with a button held, such as while dragging a file to the tray, doesn't shrink.
Nor does one over a live activity that's extended, where its buttons are: as one
opens under the pointer, the arrow grows back.

Every opening, closing and switch moves on one spring, with a slight overshoot.
What the notch shows grows straight into its open view and closes straight back
to it: an activity beside the camera, or the player with music there. Beside a
bubble, the bubble runs back into the notch and all of it folds first, and the
bubble buds off again once it has closed. Anything that changes what the notch
shows first folds to the camera housing, then grows into the next view about a
quarter of a second after it began: opening the bubble's activity, closing back
into it, switching activities, an announcement, and a second activity coming or
going. What opens comes in once the notch has grown, sharp in about a quarter of
a second, and goes at once as it closes. What shows beside the camera does the
reverse: it goes at once as the notch opens, and comes back out of a blur as it
closes. After closing, the notch comes back a little taller and settles. Only
the open notch casts a shadow, and what's behind its edge blurs slightly, fading
out with the shadow, and bends toward the edge, as if through thick glass.
Device announcements use this sequence too. When the last activity ends, it
stays at the housing. Time and progress updates keep their place, and a new
action replaces an unfinished transition.

With Reduce Motion on, nothing bounces or swells: the notch, bubbles and cover
settle straight where they're going, the star glows without swelling, the skip
arrows stay where they are, and the welcome tour's pages fade rather than
slide.

Activity controls become available as they appear. Escape can close an opening
activity, and the activity navigation keys can change its destination during the
animation. With `Haptic feedback` on in **Settings > Behavior**, the pointer
coming onto the notch or its bubble gives one light tap as it swells, and
opening an activity gives one when the notch reaches the housing, just before
expanding. Tools give their tap when opening starts. Canceling before a delayed
activity tap prevents it; automatic activity updates stay silent. Reduce Motion
gives the tap immediately. Releasing a hold before its delay ends cancels
opening, even during a fold. The next visible AirDrop transfer uses the same
activity transition; the current transfer's progress updates without restarting
it.
With `Hide in full screen` enabled, entering full screen folds directly to the
camera housing. Leaving full screen restores the compact activities and bubble.

When the screen locks, the notch folds into the camera housing, above the lock
screen, and stays there until you unlock. It still swells under the pointer and
shrinks it, but a click, a swipe or a shortcut opens nothing, and no live
activity comes out beside it except the volume and the brightness, as you press
their keys. On a display without a camera, it folds the same way to the notch it
rests as, and stays in sight. Unlocked, it comes back as it was.

| Gesture | Operation |
| --- | --- |
| Hover | Swells the notch toward the pointer, and with `Click` does nothing more, whatever live activity shows; with `Hover` or `Hover or click`, opens it after the hover delay, or extends a device or a Focus showing, or with two activities showing, opens the notch or the bubble once the pointer stops on it |
| Click | Opens the notch, and the player and the tray then stay open until you click anywhere outside the notch, right up to its edge; or extends a device or a Focus showing; click and hold, if a hold time is set |
| Swipe down with two fingers, or up with `Natural scrolling` off | Closes the notch, and ends what only says how something went, such as `No song found.`; on the closed notch, swipes its live activity away, but not a call or a recording (see [Live Activities](#live-activities)) |
| Swipe left or right with two fingers | Changes songs; on the tray, scrolls it; on a live activity's own view, does nothing |
| Swipe left or right with three fingers, on the open notch | Goes one page along the notch's pages, stretching the notch and what's in it with your fingers and easing into place as you let go; past either end, only stretches, or scrolls a tray with more than fits |
| Hold Shift and scroll sideways | Goes one page along the notch's pages; a mouse's wheel scrolls a tray with more than fits instead, and, scrolled on past the row's end, goes back a page |
| Right-click | On an item in the tray, shows the item's menu; the notch itself has no menu |
| Drag something near the notch and hold it there a moment | Opens the tray, to drop it there |
| ⌥⇧1, from any app | Opens the notch with the player; again, closes it |
| ⌥⇧2, from any app | Opens the notch with the tray; again, closes it |

The open notch's pages are in one row: the live activity you opened, if any,
then the player, then the tray. The player is there while something plays, and
the tray while it's on. Swipe left or right with three fingers on the open
notch, or hold Shift and scroll, to go one page on or back. Opened on a call,
for example, the player is the next page and the tray the one after, whatever
else is going on. To see another live activity, click it beside the camera or in
its bubble, or press the up or down arrow on the open notch. Swiping sideways
never puts anything away: only the swipe that closes the notch does. Three
fingers anywhere else still move between desktops, and need no permission on the
notch. Switching these pages in Settings, or turning the Tray off while it
shows, uses the same slide.

Swipes and scrolling go along these pages, change songs and close the notch the
way your Mac scrolls, natural or not, with a trackpad or a mouse. With
`Natural scrolling` on, as macOS has it at first, swiping down with two fingers
closes the notch, swiping right with two brings the next song, and swiping left
with three goes on toward the tray. With it off, each goes the other way. Three
fingers go the way `Natural scrolling` is set in **System Settings > Trackpad**.

Swiped sideways with two fingers, or the way that closes it while it's open, the
notch stretches, and what's in it half as much, then settles back as you let go.
Swiping the other way doesn't open it or stretch it. The player, the tray and
the lyrics stay where they are.

Opened with a shortcut, the notch stays open until you press it again, click
elsewhere, or move the pointer onto the notch and away. It takes the keyboard
too, as Spotlight does, until it closes. A click in the tray gives it the
keyboard the same way:

| Key | Operation |
| --- | --- |
| Escape or ⌘W | Closes the notch |
| Tab or Shift-Tab | On the player, goes from control to control, with a ring around the one it's on, and through the lyrics while they show; on a live activity's own view, from button to button |
| Space | Presses the control with the ring; otherwise plays or pauses; on the tray, shows the selected items in Quick Look |
| Left or right arrow | Goes to the song before or after, or with the ring on the progress bar, ten seconds back or ahead; on the tray, selects the item before or after it, or with Shift, a run of them |
| Up or down arrow | With a timer, the stopwatch, AirDrop or a recording showing, goes from the player to its own view, the ring on its first button, and back; with the ring on the lyrics, goes from line to line, and Space or Return plays from there; with the ring on `Sound Output`, turns the playing app's sound up or down |
| Return | Presses the control with the ring; on the tray, pastes the selected items where you were typing (with `Accessibility` allowed) |
| ⌘C | On the tray, copies the selected items |
| ⌘A | On the tray, selects everything |
| ⌘Delete | On the tray, removes the selected items |
| ⌘Z | On the tray, brings back what you last removed, for a minute |
| Type a name | On the tray, selects the first item whose name starts with it; Space typed partway is part of the name |

⌥⇧1 and ⌥⇧2 work ahead of every app's own shortcuts. To use other shortcuts,
change them in **Settings > Behavior**.

### In Shortcuts

Glance has three actions of its own in the Shortcuts app, to use in a shortcut
or an automation:

| Action | What it does |
| --- | --- |
| `Open Player` | Opens the notch with the player, or says there's nothing to show |
| `Open Tray` | Opens the notch with the tray |
| `Keep in Tray` | Keeps the files you give it in the tray, the first at the front, until you remove them |

They open Glance if it isn't open. An action that can't do what it says, as with
the tray turned off, stops the shortcut and tells you why.

### With a finger

On a MacBook Pro with Touch, or an iPad's display over Sidecar, the notch also
works with a finger:

| Gesture | Operation |
| --- | --- |
| Tap | Opens the notch, whatever `Open with` is set to; on a bubble, opens its activity; on a ringing timer, presses its button |
| Drag up | Closes the notch; on the closed notch, swipes its live activity away, but not a call or a recording |
| Drag left or right | Changes songs; on the tray, scrolls it, gliding on as you let go; on a live activity's own view, does nothing |
| Drag left or right with two fingers, on the open notch | Goes one page along the notch's pages |
| Touch and hold | On an item in the tray, shows the item's menu |

A finger brings no pointer to leave the notch with, so once it opens the notch,
the notch stays open until you swipe it up, tap just outside it, switch to
another app, or move the pointer onto it and away. Dragging is turned on and off
with swiping on the trackpad, by `Gestures` in **Settings > Behavior**. Three
fingers on the display are macOS's, as they are on the trackpad.

<br>

## The player

Glance reads Music and Spotify only while they are already running; background
updates do not reopen a player you quit.

Player buttons show their names after a short hover. Pressing gives immediate
feedback; Reduce Motion keeps it still.
Long titles keep their explicit-content badge when Reduce Motion stops scrolling.
VoiceOver reads each full title and artist once, including the explicit-content
label when present.

The open notch shows the cover, the song's name and artist, a progress bar, and
the controls. Drag the progress bar to move through the song. With
**Show app icon on cover** on, the playing app's icon sits on the cover's
corner, sized with the cover.

For a song in your `Music` library, downloaded or in iCloud, everything the
player shows is as your library has it: if you change the song's name, artist,
album, composer, cover or lyrics in `Music`, the player follows. Anything your
library leaves empty comes from Apple Music.

Play, pause, back and forward move as the buttons in macOS's own Now Playing
activity do: they shrink a little as a faint circle closes in around them, and
spring back as they're let go. The other buttons use the system's symbol
transition when their state or assigned control changes. With Reduce Motion on,
all of their symbols change without motion.

The cover lifts gently under the pointer, with a soft shadow, squashes as it's
pressed, and springs back as it's let go. Paused, it settles to 85% of its
playing width and height.

When the song changes, the new cover turns in: the last one turns over on its
upright axis, as a card does, and the new one is on its back, clearing out of a
blur. The next song turns one way, and one you go back to from Glance turns the
other. Going back in the playing app itself turns the same way as the next song,
as Glance can't tell the two apart. The title, artist and times change at once,
and the waveform takes on the new cover's colors. A cover that comes after its
title turns in when it comes, the last one staying until then, for up to two
seconds. An animated cover keeps playing as it turns over. The new song's comes
round playing too if Glance has shown its album since it opened, or fades in
over the cover once it's found. With Reduce Motion on, covers fade instead.

Click the cover, or the app's icon, to go where the music plays from: the tab
playing it in Safari, Chrome, Brave, Edge or Vivaldi, the playlist or album
Spotify plays it from, or the song in the playlist Music plays it from. Other
browsers switch to the tab with `Accessibility` allowed, in the windows on the
current desktop. With `Accessibility` allowed, Spotify uses its own current-song
navigation, including the current position in a playlist. Without it, Glance
opens the last source Spotify recorded, or the song when no source is known.
If no source can be found, Glance brings the playing app forward.

Changing the background reshapes the same field of color into the spotlight.
The colors stay pinned to the notch while the soft mask moves and shrinks,
keeping the transition free of a moving rectangular edge. Choosing `None`
shrinks and fades the current shape away. The background shows behind the
player alone: turning to the tray, it slides and fades away with the player,
and it comes back with it.
Changing the layout moves the title, timeline and controls with the cover and
the notch, keeping them visible throughout.

Behind the player, the cover's colors drift slowly, three copies of the cover
turning and bending under a soft blur. They pulse with the music as you hear it,
not only on its biggest hits: the bass makes them swell and the treble deepens
their colors, so most songs move them a little all the time. On AirPods and
other wireless headphones, which play a moment late, the pulse waits for the
sound, while the waveform moves a moment ahead of it, as the menu bar's own
does. The pulse needs the `Audio from apps` permission. With
Reduce Motion on, the colors move ten times slower and still pulse. With
Increase Contrast on, they hold still.

<img src="../assets/screenshots/player.png"
     width="450"
     alt="The open notch: a cover beside the song's name and artist, a progress
     bar, and the playback controls below.">
<br>
<sub>The player, with the cover on top</sub>

### Controls

Live streams and other audio without a known duration show `--:--` for their
time. The timeline cannot be dragged or selected with Tab until a duration
is available.

Beside the playback controls are two buttons of your choice. Choose them in
**Settings > Player > Controls**: drag a control to either side of the player in
the picture above, or click one to add it or take it out. Control-click it to
choose its side. **Restore Defaults** brings back the first two.

| Control | Operation |
| --- | --- |
| `Favorite` | Adds the song to favorites (`Music`). The star swells and glows as you add one, and again when the song changes to a favorite while the player shows |
| `Shuffle` | Turns shuffle on or off (`Music` and `Spotify`) |
| `Repeat` | Repeats all songs, one song, or none (`Music` and `Spotify`) |
| `Sound Output` | Chooses where the sound plays, and the app's volume |
| `Lyrics` | Shows the song's words |

While Spotify's DJ chooses the music, its symbol takes the left button's place,
as it takes shuffle's in Spotify. It stays still while the music plays, and
moves with the DJ's voice while the DJ talks. Click it for different picks: the
music goes on to what the DJ says next, and to the songs that come with it, and
plays if it was paused. Spotify stays as it is, whether it's in front, behind
other windows or hidden. While Spotify shows its own button for this to other
apps, which it rarely does, Glance presses that one instead, through
`Accessibility`. Glance tells the DJ from other music by that same button, round
and blue beside `Lyrics` in Spotify's bar, or, where it can't be seen, by what
Spotify was last asked to play. Shuffle and repeat show dimmed with the DJ or a
podcast, because Spotify doesn't offer them then.

While the DJ talks, the cover becomes its green ring on blue, following the same
sound as the waveform, the colors behind the player turn blue, and the times
show `--:--`. Next skips the DJ's words and goes on to the song.

To keep the left button as it is while the DJ plays, turn off `Spotify DJ` in
**Settings > Player > Controls**.

### Sound output and volume

The `Sound Output` button opens Sound as a popover: in native glass with an
arrow and round corners, centered under the button with the arrow pointing at
it, as soon as you press it. The button stays lit while Sound is open. You can also
hold the button, drag onto an output and let go to choose it. The app you're
using stays in front while Sound takes the keys for its own rows and slider,
and the notch stays open under it. Sound grows and shrinks as outputs come and
go. Escape, another press on the button, or a click outside closes it.

Sound is laid out as the menu bar's Sound menu: the same width, insets, row
heights and lines, and a row lit under the pointer or the arrow keys in the
system's own fill, with corners that follow the menu's. The system slider sets
the playing app's volume, its filled track in your Mac's accent color. Drag the
knob or click the track to change it. The slider stays visible and is disabled
when no app is playing. For `Music` and
`Spotify`, it reads their volume as Sound opens; other apps need the `Audio from
apps` permission. Left and Right adjust the volume while Sound is open. Up and
Down move between outputs and **Sound Settings…**; Return chooses the
highlighted row.

Connected speakers and headphones appear under **Output**, with a circle in your
Mac's accent color for the current output and battery details when available.
Long output names wrap above their battery details. The list expands as outputs
connect, with new rows fading in. Existing rows move into
place and disconnected outputs fade away. Reduce Motion removes these
animations. Nearby wireless destinations that are not connected
appear only in macOS. Selecting an output closes Sound.

**Sound Settings…** opens **System Settings > Sound**. Headphone listening modes
and other headphone options are managed in macOS. Output rows and settings
use native buttons. The settings row stays compact.

When the laptop speakers are selected, the button is a speaker whose three waves
always show, as in the menu bar: one lights up at a low volume, two at a medium
one and all three at a high one, as the volume slider in Sound moves. It shows
muted when the Mac is muted or turned all the way down.

On a call, the sound button shows what the call plays on, such as your AirPods,
or a speaker for the Mac's own, and opens the outputs alone. If macOS moves the
sound back to AirPods you're wearing within a few seconds, as their automatic
switching does while a call plays on them, Glance puts your choice back, twice
at most. The call's app follows only if its own output is set to its default.

### Lyrics

Click the waveform to show the song's words beside the player, and click it
again to hide them. The line being sung is large and bright. The surrounding
lines stay dim, softly blurred and a touch smaller as they glide up one after
another; sung lines leave through the top edge. In a pause in the singing, three
dots breathe and light one by one, then make way for the next line. For players
other than `Music`, a pause is a line with a note, lit while the singing waits.
From the start of a song, the lyrics show the wait before the first line, or the
first line itself. While the song is paused they keep their colors: a word being
sung finishes lighting, and nothing new starts.

While the lyrics show, the player takes `Cover on top`, whatever `Layout` is set
to, and goes back as they close.

Scroll with the pointer on the lyrics' side of the notch to move through them.
The notch stays open and every line turns sharp. Timed lyrics go back to the
line being sung after three seconds left alone. Hold Shift to go along the pages
from there instead.

For songs playing in `Music` or `Spotify`, the lyrics are the app's own: the
same lines, timed the same, with pauses in the singing where the app shows
them. `Spotify` fetches them as each song starts. `Music` does so by itself only
while its own lyrics are open, so Glance asks it to, whether they're open or
not. Glance then reads them from where the app keeps them on your Mac, and sends
nothing itself. A song the app has
no lyrics for shows `No Lyrics Available`, and so does one playing offline whose
lyrics the app hasn't fetched before. If the app fetches them later, they show
as soon as it has them.

Lyrics you write yourself in `Music`, in a song's info under `Custom Lyrics`,
show in place of Apple's, as they do in `Music`, and so do lyrics kept in a
song's file. The song can be from Apple Music or your own, downloaded or in
iCloud. These lyrics can't be timed, so scroll through them to read along.

When `Music`'s lyrics time each word, the line being sung starts dim and each
word lights as it's sung, sweeping across from its first letter, and lifts a
little. Lines change when `Music` changes them: the next line comes a moment
before it's sung, once the line before it has nearly finished. Lines sung at the
same time light together. A short word held for more than a second swells letter
by letter, settles back and glows until it ends.

Background vocals in those songs have a smaller row of their own, below their
line, or above it when they start first. In songs that say who sings each line,
the lines go to the other side when another singer takes over.

A long line, or two sung at the same time, moves up to use all the height there
is. If that isn't enough, it shrinks with its background vocals as it comes in,
only as much as it has to, and goes back to its size as it leaves. The very
longest lines are smaller from the start instead, in longer rows across the full
width, so their words stay as large as they can. The notch stays the same size.

For other players, lyrics come from [LRCLIB](https://lrclib.net), found as each
song starts so they're ready when you ask for them, and show only when a record
matches the song's title, artist and length.

After the last line, who wrote the song shows, when that's known. For a song in
your `Music` library, it's the `composer` in the song's info.

Closed lyrics stay out of VoiceOver and pointer navigation.
With Reduce Motion on, each line fades in where it rests rather than gliding
up, words light without lifting or swelling, and the dots in a pause in the
singing hold still.

<br>

## The tray

When the tray is empty, it shows a few files beside `Drop Files Here`, and under
it what else appears there with your current settings: copies, screenshots, or
both. A dark edge around the words keeps them readable on clear glass.

The tray keeps the files you drop on the notch, what you copy, and your
screenshots and screen recordings, newest first, as Finder shows files: each
item's icon, with the name Finder shows under it. Copied text shows as a page of
its first words, and a link as a web page's file, with where on the site it goes
under the site's name. Several files kept together show as a stack of the first
three. Open it with ⌥⇧2, or switch to it from the player. Dragging a file, or
anything else the tray takes, near the notch and holding it there a moment opens
it too, ready for the drop, without reaching the top edge.

<img src="../assets/screenshots/tray.png"
     width="450"
     alt="The open notch on the tray, showing its items as Finder does: a
     photo of the Big Sur coast, a note copied from Notes as a page of its
     words, a PDF, and a link to github.com with the site's icon, each with
     its name under it.">
<br>
<sub>The tray, with files dropped on it and a note and a link copied</sub>

| Action | Operation |
| --- | --- |
| Drag files onto the notch, onto `Keep in Tray` | Keeps them in the tray until you remove them |
| Drag files onto the notch, onto `AirDrop` | Sends them with AirDrop, without keeping them |
| Click an item | Selects it, as in Finder: a gray square behind its icon, and its name on your accent color, line by line |
| Command-click an item | Adds it to the selection, or takes it out, to drag, AirDrop or remove several together |
| Shift-click an item | Selects everything from the last item selected to it |
| Double-click an item | Pastes it where you're typing (with `Accessibility` allowed) |
| Drag an item out | Puts it there, with the others selected; files move or copy as they do in Finder |
| Swipe left or right with two fingers, or scroll a mouse's wheel | Scrolls the tray; after a swipe it glides on as your fingers lift, slowing to a stop |
| Right-click an item | Open, Open With, Show in Finder, Quick Look, Copy, Paste, Share (AirDrop is there), Keep, and Remove from Tray |
| Hold Option in an item's menu | Turns Paste into Paste and Match Style, for text without its style |
| Choose **Services > Send to Glance Tray** in Finder or any app | Keeps what's selected there in the tray, as a drop does |
| Choose **Share > Glance Tray** in Safari, Photos, Finder or any app | Keeps what's shared in the tray, as a drop does; a picture on a web page too |

Something dragged onto the notch from another app gets two places to go:
`Keep in Tray` and `AirDrop`. Each lights up only while the drag is over it.
To send items already in the tray, right-click them and choose Share, which has
AirDrop. Asking Siri something in the **Ask Siri** field of an item's menu keeps
the notch open while Siri's panel is up, so Siri can see the tray; it closes
when Siri's panel does, unless the pointer is on it.

Files stay where they are; the tray only points to them, and follows them if
they move. If a file is deleted, it leaves the tray too.

### What you copy

Text, links, pictures and files you copy show up in the tray, and stay for
30 minutes, 8 hours or 7 days, as set in **Settings > Tray**. Copies marked
private, copies from known password managers, and copies from another device
are skipped. Glance cannot recognize every password or other private text.
A password copied as ordinary text can still appear.
Copying something that's already there moves it to the front. What you copy
while the pointer is on the tray waits until it leaves, so nothing moves under
the pointer.

To keep a copy until you remove it, right-click it and choose Keep; a pin shows
before its name. Choose Don't Keep to let it go again, after the usual time from
then. To never keep what you copy in an app, add the app under
**Settings > Tray > Never keep copies from**.

### Screenshots and screen recordings

Each screenshot and screen recording joins the tray as soon as it's saved,
wherever you save them, and stays as long as copies do, or until you remove it
if you choose Keep. Glance needs to see the folder macOS saves them in, such as
Desktop: allow it with **Allow Access** in **Settings > Tray**, or in
**Settings > General > Permissions**. A screen recording joins as soon as you
stop it, before macOS saves it: the tray keeps a copy of its own, and the one
macOS saves later isn't added a second time. Turn this off with
**Settings > Tray > Keep screenshots and screen recordings**.

### Seeing everything

The tray grows wider with what's in it, from three items' width up to four
items, with the next one peeking in at its edge. Past that, swipe left or right
with two fingers, or scroll a mouse's wheel, to see the rest.

<br>

## Live Activities

When a track has no artwork, the detached music bubble shows a music note
instead of keeping the previous track's cover.

While something plays, the closed notch shows the cover on its left and a
waveform on its right, made and drawn as macOS draws its own in the menu bar:
six bars, bass at the left and treble at the right, each as tall as its part of
the sound, with the cover itself, blurred, showing through them. Dark covers are
lightened and very bright covers are dimmed to keep the waveform clear against
the black notch. While the music is paused, the bars settle into six still dots,
and a moment later the notch folds; when the app playing quits, it folds at
once, keeping the cover to the end. When something new starts playing, its name
and artist appear beside the notch for a moment, unless the music has stepped
aside for its app. With other live activities showing, they all fold into the
notch together first, the new song comes out with its cover and name, and then
they all come back as they were. Everything here comes and goes as on the
iPhone's Dynamic Island: the notch widens and folds, and what it shows rides in
and out with its ends, fading in out of a blur and away into one. A song that
comes out with its name brings its cover with it; otherwise, its cover turns in
where it is, as in [the player](#the-player). The notch and bubble widen
with a small bounce and fold without one. With Reduce Motion on, they do not
bounce, and what they show fades without a blur.

Closed or opened, the notch is only as wide as the wider side of a live
activity needs, the same on both sides, with nothing under the camera. Each
side sits at its own end, as far in from it as from the top and bottom, and on
the taller views, both ends alike. Any room to spare is beside the camera. The
notch widens or narrows as a timer or the stopwatch gains or loses a digit.

On macOS 27, the titles of the app's menus make room for the closed notch in the
menu bar, as they do for the camera. As it widens, or an activity goes in the
bubble beside it, they slide closer together, and any there's no more room for
on the left goes on to its right. As it narrows, they slide back. What's only
there for a moment, an announcement, a new song's name or the open notch, goes
over them. Move the pointer up to the titles, or open a menu from the keyboard,
and they go back to where macOS has them, so each menu opens under its title. If
one of them is under the notch, the notch folds until you're done. With no room
left before the icons on the right, a title stays under the notch until then.

What needs you opens the notch by itself; everything else, AirPods or their case
running low included, shows beside the camera and opens only when you hover over
it or click it. What needs you is a file someone asks to share over AirDrop, a
call coming in, a timer that's done, an alarm ringing, the Mac's battery running
low, `No song found.`, microphone access that's off or restricted, recognition
that's offline or failing, a shortcut that couldn't finish, and a recording
saved or not saved.

Right-click the notch or a circle beside it, or click it with Control held, for
the menu macOS gives its own live activities. **Hide Live Activity** keeps the one
you clicked out of the notch until it ends; the menu then has a **Show** for each
hidden one, such as **Show Timer**. **Menu Bar Settings…** opens that page of
System Settings. An alarm and a call you haven't answered can't be hidden.

Swipe the notch with two fingers, the way that closes it, to swipe away what it
shows, as on the iPhone. What only tells you how something went ends: an
announcement folds away, a timer that's ringing stops, and a result, such as
`No song found.`, a song found, a shortcut that's done or couldn't finish, or a
recording saved or not saved, goes for good. What's still going on is only put
away: a call coming in or an alarm ringing stays beside the camera, and the open
notch closes back to what shows there, an AirDrop request included. On the
closed notch, a live activity steps away for two seconds, then comes back while
it's still going. It comes back sooner when it changes: music with the next song
or when it plays again, a timer or the stopwatch when it's started, paused or
ended, and AirDrop with the next file. A call or a recording is something you're
doing rather than news, so it isn't swiped away: it stays beside the camera for
as long as it lasts.

Turn both off with `Now Playing` in **Settings > Live Activities**.

A live activity shows in the notch whatever app is in front, the app it comes
from included: a call while you're in its app, a timer or the stopwatch in
`Clock`, a voice memo in `Voice Memos` and a shortcut as it runs in `Shortcuts`.

With more than one display, what goes on for a while shows on every display's
notch: music, a timer or the stopwatch, an alarm, a call you're on, a voice
memo, and the screen being recorded or shared. So do a timer that's done and an
alarm ringing. What comes and goes shows only on the display in focus, the one
you're working on: the battery, a device connecting or running low, a Focus
change, the volume and the brightness, a call coming in, AirDrop, a song search,
a shortcut, and what came of a recording. It stays there until it's over, even
if you move to another display, and the next one shows where you are by then.
The volume and the brightness are the exception: changed again on another
display, they move there, as macOS's banner does. If that display has no notch,
or hides it in full screen, another display shows it.

### What the Mac announces

As the iPhone's Dynamic Island does, the closed notch widens for a few seconds,
as long as the iPhone shows AirPods arriving, to show what just happened, then
goes back to what it showed. What it shows fades in and out through a blur,
sliding under the notch as it folds:

| Moment | What shows |
| --- | --- |
| Plugging in a MacBook | `Charging`, and the battery's level beside a battery, yellow in Low Power Mode |
| A MacBook's battery at 20%, again at 10%, and when macOS warns that it's low | The notch grows taller: its level, as `10% Battery`, and a button with a battery in it. Click the button to turn on Low Power Mode: it turns yellow, and the words beside it say so. Click it again to turn it off |
| AirPods or Beats connecting | The AirPods or Beats themselves, turning, and their battery as a ring: the lower earbud's |
| A device's battery at 20%, and again at 10% | The device as it shows connecting, its ring red, with its level in numbers inside, for as long as the Mac's low battery shows. Extended, it says `Low Battery` with its name |
| The charging case's battery at 20%, again at 10%, and when macOS warns that it's low | The case on its own, closed and turning, its ring red, with its level in numbers inside. It extends as the earbuds do. It also takes priority when the earbuds connect while their case is at 20% or lower. The case doesn't count towards the earbuds' ring |
| Pressing the keys for the volume, the display's brightness or the keyboard's | The notch grows taller, with the speaker, the sun or the keyboard's light at the left end and a slider in 16 steps, as macOS's own banner shows it. While the sound plays through AirPods, Beats, a HomePod, a TV or a display, that shows in place of the speaker. Each press changes it in place, and it goes a second after the last one. Drag the slider, or click on it, to set the level there, as in macOS's banner: it stays while the pointer is on the slider. It comes at once, in place of whatever the notch shows. Before macOS 27.3, the slider shows the level but can't be dragged |
| A call coming in | The notch grows as tall as the Alarm: the caller and what the call is over, with a red button to decline and a green one to accept, in place of macOS's popup, or from macOS 27.3, of the call's banner and pill in the menu bar, which stay out of sight while the notch's buttons press them. FaceTime and phone callers show their initial in a purple to teal circle; other apps' show no picture. Swiped away, a gray handset stays beside the camera while it rings, with the caller's initial for FaceTime and phone calls |
| A phone call you place from your Mac | From macOS 27.3, from the moment you place it: a green phone beside the camera, with no time until they answer, in place of the call's pill in the menu bar, which stays out of sight, as does macOS's banner saying the call ended. Click it and the notch opens to who you're calling, or `Phone` when macOS doesn't say, with a red button to end the call. Without `Accessibility` and `Screen & System Audio Recording`, only macOS's pill can end it, so that stays in the menu bar and the notch has no red button. Once they answer, it's as on a call |
| On a call | A green phone and the call's time beside the camera, and on the other side a waveform of both voices, the other person's green from the left and yours orange from the right, each crossing the whole waveform and fading as it goes, yellow where they overlap, so quiet bars are yellow dots. With Reduce Motion on, each bar follows the voices without flickering on its own. Click it and the notch opens. What's beside the camera goes at once, and the open call comes in out of a blur. For FaceTime and phone calls it's laid out as the player: the caller's photo from Contacts in the top corner, or their initial in a circle when they have none, and beside it their name, with the call's time on the circle's bottom edge; under them, buttons for the sound output, video, which is off, muting your microphone, going to the call, and a red one to end it. For calls in other apps it's one row, as tall as the Alarm: the caller's name, a button for the sound output and, where Glance can press the app's own, a red one to end it. Click the caller to go to the call. If you mute your microphone from the notch, it's unmuted when the call ends. With music or anything else going on, whichever started first keeps its side by the camera as it is, and the other takes the notch's right side's place in a bubble off its end: the call as a pill as wide as its green phone and time need, the time as large as beside the camera, or a circle with its phone while it rings or goes out, music by its cover, dimmed while paused |

On macOS 27.3 and later, macOS itself draws the battery, AirPods, Beats, their
case, a Focus, the volume and the brightness in the notch, by the views its own
banners have, so they change when an update of macOS changes those. Glance draws
them on earlier versions, and where macOS has no banner, such as for a MacBook
that's plugged in and not charging.

Only the latest thing shows. Something new ends what was showing for a moment,
which doesn't come back after it: changing the volume ends a new song's name, and
a new song ends the volume. This also ends results, such as a song found or a
recording saved, unless you opened them yourself. A call coming in, an alarm or a
timer that's done stays until you answer or stop it, so it comes back after the
volume.

If what shows changes before it goes, as when a Focus is turned off just after
it came on, it changes in place rather than showing again afterward.

Nothing else is announced: not other makers' headphones and speakers, nor
keyboards, mice, trackpads or game controllers.
Their native banners stay visible, as do those of AirPods and Beats the notch
doesn't show, except on macOS 27.3, where Glance covers every banner it isn't
leaving to the menu bar (see [Live Activities](#live-activities-1)). For every
other device, Glance keeps macOS's banner under the menu bar out of sight, even
while the device's battery level or model is still being read, and the notch
shows the device once they're ready. On macOS 27.3,
macOS holds the banner in place as AirPods connect or they or their case run
low, so Glance covers it with pictures of what's behind it, taken one after
another from just before it appears until it's gone, while clicks go through
to whatever is underneath. These are still pictures, so macOS shows no screen
recording pill in the menu bar for them. This needs
`Screen & System Audio Recording`; without it, the banner shows beside the
notch.
With Reduce Motion, the device stays face-on at its final position from the
moment it appears.

The caller's name responds to hover and press without shifting. When its app
is available, the same source link is reachable from the keyboard. Its focus
ring stays outside the text when the call has no avatar.
The microphone button appears only when muting is available. Other call
controls remain reachable when it is unavailable.
The call's **Sound Output** menu opens beneath its button when used with the
mouse, keyboard or VoiceOver.

Glance knows of a FaceTime or phone call from macOS's own popup for it, and
reads the caller, the time and where its buttons are from that popup's picture,
so it needs `Screen & System Audio Recording`, which macOS asks for during your
first call, and `Accessibility`. Only that popup is ever read, only during a
call, and nothing is kept. Once the notch can offer the same, macOS's popup
moves out of sight, and with it every other notification until the call's over.
Without those permissions, or if the popup can't be read, the popup stays and
the notch shows the call without the caller or its buttons. The buttons click
macOS's own, so the popup shows and the pointer moves for an instant when you
press one.

Apps that tell macOS nothing, such as Zoom, WhatsApp, Microsoft Teams, Slack,
Telegram and Signal, show once the app uses the microphone: not while it rings,
by the app's name rather than the person's, and ended in the app. With
`Accessibility` allowed, Discord's calls show while they ring, with a button to
accept, and on the call, who it's with and Discord's own time, which keeps
counting while Discord is out of sight behind a full-screen app; the red button
leaves the call. For those apps, your half of the waveform needs `Microphone`,
which Glance asks for during that call and uses only during calls, and the
other half needs `Audio from apps`. Your half comes only from the microphone
the call itself records from, so AirPods never switch to their headset mode
for it; if Glance can't listen to that microphone, your bars stay as dots. An
app on a call is never turned down by the sound slider. Turn all this off with
`Calls` in **Settings > Live Activities**.
Batteries show green, or red at 20% and below. VoiceOver reads each one out.
Compact accessory percentages stay at least 10 points tall, and the Low Power
Mode instruction uses the notch's readable secondary text color.
While a change is pending, the capsule ignores additional presses. A failed
change keeps the actual mode visible and offers another try in the subtitle.
The Low Power Mode button needs power control, which the welcome tour asks for.
To set it up later, turn on `Power control` in
**Settings > General > Permissions**, choose **Continue**, and turn on Glance in
**System Settings > General > Login Items & Extensions**, which closes by itself
once you have. It needs an administrator's approval. The helper can change only
Low Power Mode, and only for a signed copy of Glance from the same developer.
After setup, the battery button turns the mode on and off directly, without
opening Battery settings or its policy menu. It changes the source currently
in use and keeps the other source's choice. The button waits for macOS to
confirm the change and stays available while the pointer is on the notch, so
you can use the same button again. Without power control, clicking the button
offers setup without changing the mode.
macOS's own banner at the top of the screen for a device connecting or running
low is hidden while the notch says the same. With `Accessibility` allowed, so
is its banner under the menu bar for AirPods connecting or running low, except
on macOS 27.3, and AirPods' own notification that they need charging is taken
away.
With `Accessibility` allowed, macOS's own Low Battery notification and banner
are taken away as it shows, since the notch says so. On macOS 27.3 the banner is
covered instead, as AirPods' is, which needs `Screen & System Audio Recording`.
Low Battery stays while the
pointer is on it, and with VoiceOver or Switch Control on, it stays until you
press its button or swipe it away.

Glance answers the keys for the volume and the display's brightness itself while
a notch is in sight, so macOS shows no banner for them. They take no permission:
see [Permissions](#permissions). The keys for the keyboard's brightness need
`Accessibility`. Each press is the step macOS takes. The keys
with Option, Command or Control held, and what Glance can't change, such as an
output with no volume of its own, stay with macOS. On macOS 27.3, its banner for
those is covered the same way while the notch shows the level. Glance reads
macOS's log to know when you press them, which needs an administrator account.
Dragging the slider needs no permission. Most MacBooks with Apple silicon have
no keys for the keyboard's brightness, so that shows only with another
keyboard's, or with keys set to be them. macOS shows the brightness's banner on
the MacBook's own display even while another display is in focus, so it's
covered there, while the level shows on the display in focus. macOS can show its
other banners on any display, and moves one as you go from one display to
another, so with more than one display, each is covered on all of them while
it's up.

With the notch open, it closes to show the level, then opens again right after
to what it showed: the player, the tray, or a live activity. Click the level
beside its slider to go back at once. Swipe up on it, press Escape or click
anywhere else, and the notch stays closed. It doesn't open again if you opened
it by hovering and the pointer has left it, or if what it showed has ended. With
a menu open from the notch, or while you drag something to it or it listens for
Siri, it stays open and the level doesn't show.

With a monitor in focus, the brightness keys change that monitor, where macOS
changes the MacBook's own display whichever is in focus. Glance sets it over the
monitor's cable, as its own buttons do (DDC/CI, which most monitors have on
unless it's turned off in their menu). Each press is a sixteenth, or a quarter of
that with Shift and Option held. A monitor that doesn't answer, Apple's own
monitors, and the keys with Option, Command or Control held are left to macOS. It
needs `Accessibility`, and Glance on. It works with `Menu Bar` chosen in
**Settings > Live Activities** too, though nothing shows as you press, as macOS
has no banner for such a monitor.

What's connected when Glance starts isn't announced. What reconnects as the Mac
wakes is announced only if macOS shows its own banner for it, and then in the
banner's place. With the pointer on the notch, an announcement stays, and with
`Hover` or `Hover or click` the notch opens once it's over. Clicked, or with the
pointer on it when **Open with** includes hovering, a device extends instead, as
tall as a timer: the device and its ring grow with the notch, and its name and
its level in numbers show. As the pointer leaves, or three seconds later when
clicked, it goes back beside the camera for a moment, then goes. With `Click`,
the pointer only swells the notch around it. Sliding down on it puts it away and
opens the notch at once. With the notch open, it closes to say what happened,
and opens again after, if the pointer is still on it. Turn these off with
`Battery`, `Devices`, `Calls` and `Volume and Brightness` in
**Settings > Live Activities**.

Timer, incoming-call and low-battery buttons respond as you press them. Drag
away before releasing to cancel. A new alert does not inherit an earlier click.

The keyboard controls only the activity currently open. A hidden player or a
preview does not respond to player commands. Controls that become
unavailable leave the Tab order, and previews never control a real activity.
VoiceOver lists the visible page's controls without the player, lyrics or
tray controls hidden behind it.
On compact music, activate **Open Player** to reach its playback controls.
In a call, Tab also reaches **Show in [app]** when the calling app can be opened.

The notch has no menu of its own. What an activity does once it shows, such as
pausing a timer, is on the activity itself.

### Timer and stopwatch

The timer and the stopwatch are Clock's: start them in the Clock app, in Control
Center or with Siri, and the notch shows them. Turn both off with `Clock` in
**Settings > Live Activities**.

A timer counts down beside the camera as the iPhone's Timer does, a ring
emptying beside the time left: in minutes from ten minutes up, then in minutes
and seconds, with a pause symbol before the time while it's paused. It goes by
the label it was given in Clock, if any. The stopwatch counts up beside its
symbol, whose hand goes round once a minute, its hundredths small after the
seconds, with the pause symbol while it's stopped.

With two activities going on, the one that started first keeps the left of the
notch, and the other moves out into a round bubble of its own off the notch's
right end, as the iPhone shows two activities at once: with music playing first,
the music shows its cover and the timer its ring in the bubble. The bubble shows
only the activity's icon, such as a call's phone. A timer that keeps the notch
shows its time beside its ring, in short units such as `3m` or `27s`, as the
iPhone's Clock does with two activities. A third waits its turn. As on the
iPhone, they take their turns in the order they started, whatever they are; one
that ends and starts again, such as music paused for a while, goes to the back.
There are two exceptions. A song search, which listens to the music, takes the
notch ahead of music, and the music shows in the bubble.
[App Control](#app-control) comes after everything else, so beside one other
it's always the one in the bubble. The order is kept when Glance opens again:
what was still going on takes its place back as it's found. While a new song's
name shows, the bubble runs back into the notch, and comes out again after it.
With Reduce Motion on, it fades in and out where it rests.

Hover over or click the notch while a timer has it, or click the timer's bubble,
and it opens to the timer, as tall as the iPhone's: pause or resume it, or
cancel it, with the round buttons left of the camera. The time is right of it,
and its name under the camera. Opened, the stopwatch shows its time alone, to
the hundredth: stop it, or start it over from 0:00 with **↻**, and it keeps
running. Once it's stopped, start it again or reset it.

With two activities showing, the pointer passing over them opens neither: the
notch or the bubble opens once the pointer stops on it, a little after the hover
delay. A click opens either if **Open with** includes it. Whichever you open,
the bubble first runs back into the notch, which folds to the camera, and then
the one you chose grows out of it; once the notch has closed, the bubble buds
off again. Shared covers, rings, call times and recording waveforms move only
when their compact and open positions are on the same side. An element that
switches sides fades in place, including a recording dot or cover opened from
the right-hand bubble. AirDrop's ring stays on the right and moves between its
positions. Other details fade in after opening and fade away before closing. The
stopped stopwatch shows a pause mark inside its dimmed ring, so its state stays
clear even when there is only room for the symbol. If Clock cannot perform a
command, Glance refreshes its state and stops the sequence. A failed Stop does
not continue into Reset or Restart.

With Reduce Motion on, Clock digits change without rolling and timer rings
update without sweeping. The stopwatch's hand stays still while its time
continues to update.

Reopening during a close reverses the same motion. With Reduce Motion on,
these changes use fades.

Its buttons work as Clock's own do, and what they do shows at once: Glance opens
Clock hidden, shows it for a moment behind every other window, and, if it wasn't
open, quits it half a minute after the last press. Without `Accessibility`,
they're dimmed, and pressing one asks for it (see [Permissions](#permissions)).

When a timer rings, the notch grows as tall as the iPhone's Timer to say so,
and rings with the timer's sound, as chosen in Clock, in place of macOS's own
alert, which it takes away. Click **Repeat** to start the same length again, or
**✕** to stop it; both leave the notch closed. Opening the notch stops it too.
Repeat keeps the timer's name and waits for Clock to confirm that it restarted.
While it waits, it shows **Restarting…** and keeps **✕** available to dismiss the
alert and cancel the remaining restart steps. A timer that Clock has already
started continues running. Repeated clicks don't start extra timers.
If Clock's old notification doesn't restart it, Glance tries Clock's timer
editor. If neither starts it, **Couldn't restart** stays beside the timer's
name, with **Repeat** available to try again and **✕** to stop it. No countdown
appears unless Clock has actually started the timer.
Left alone, it goes by itself after ten seconds and stops ringing, as **✕**
would, though not while the pointer is on it or after a repeat request is
waiting or has failed.

If **Repeat** needs `Accessibility` permission, the warning stays visible
until permission is available or you stop it.

Without `Accessibility`, macOS's own alert and chime show beside the notch, and
only that alert's buttons stop them: **Repeat** and **✕** ask for the permission
instead. Stopped or repeated in macOS's alert, the timer goes from the notch as
well.

On macOS 27.3, Glance covers Clock's own Live Activity in the menu bar with
what's behind it while the notch shows its timer or stopwatch, and the alert
that opens under it as a timer ends. Once a timer is done, stopping it in the
notch dismisses it in the menu bar too, and so does its going by itself. An
alarm's is never covered, nor is any in full screen, where the menu bar shows
only as you point at it. Covering it needs `Accessibility` and
`Screen & System Audio Recording`; without either, it shows in both places.

VoiceOver reads the timer as its name and the time left in words, and whether
it's paused, and the stopwatch as its time. It reads each, in the notch or a
bubble, as a button, which opens it, and the rung timer's **Repeat** and **✕**
as Repeat and Stop.

### Alarms

When Clock presents an identifiable ringing alarm, the notch grows by itself as
the iPhone's Dynamic Island does for an alarm: Clock's own alarm clock in its
orange, rocking on its feet as its bells shake, the time it rang above the
alarm's name, and **Snooze** and
**Stop** as round buttons at the right, when the alarm offers them. Click either
where it is, as with a finished timer. Glance does not invent actions that its
source cannot expose. Actions always target the alarm showing. While one is
pending, its button dims and the time gives way to `Snoozing…` or
`Stopping…`; a failed one shows `Not confirmed`, with the details under the
pointer, so you can retry or use Clock.

Swipe the notch closed to put the alert away.
The alarm keeps ringing and stays beside the camera, its clock and name in
orange. Opening the notch shows the alert again, with the keys reaching the
clock, which opens Clock, and the buttons.

This needs Accessibility permission. Glance does not read scheduled alarms or
invent a countdown after snoozing, and leaves Clock's native alert available.

### Music recognition

Start a song search from Control Center, Siri or another app, and the notch
shows it as the iPhone's Music Recognition does: beside the camera, Shazam's
mark at the left with light passing through it, and a waveform of what it hears
at the right. Glance listens along with a search of its own, once microphone
access is allowed, and uses ShazamKit to identify the song. ShazamKit sends an
audio signature to Shazam. It stays beside the camera until you click it, which
opens it to Shazam's mark on a blue disc, `Listening…`, the waveform, and
**Cancel** in blue. It never asks for the microphone for a search started
elsewhere, and with `Menu Bar` chosen, or Music Recognition set to `Menu Bar`
with `Custom`, searches stay macOS's own. Opened again later, it says
`Working on it…`, then `Still trying…`.

A copy of Glance built from source on a Mac without a paid Apple developer
account can't match songs, as ShazamKit needs that account. A song search
then shows listening for as long as macOS listens, then the song macOS found,
read from your Shazam library, where macOS saves it, or `No song found.` The
same goes for a search before microphone access is allowed.

When no song was found, the notch opens by itself to say `No song found.`, with
**Try Again**, for a few seconds, then the activity goes by itself, as a
canceled request does. With microphone access off or restricted, or recognition
offline or failing, it opens by itself to say so, and stays until **Done**.
A song found shows its cover, which opens it in Music, with its title and
artist, until **Done**. Beside the camera, the waveform fades into the cover.
With the notch open, listening fades out, the notch takes the song's size and
then the song fades in. Opening or closing the notch never starts a recognition
session by itself.

Recognition needs a network connection and ShazamKit authorization for this
build. If that authorization is missing, Glance explains that recognition is
unavailable in the build and offers **Done**.

### Running shortcuts

A shortcut started from the Shortcuts app, Terminal or another app shows in the
notch while it runs, as the iPhone shows a shortcut running: beside the camera,
the shortcut's own icon at the left and a ring in its color at the right,
filling from the top as Shortcuts reports how far the run has got. Until
Shortcuts reports anything, the ring is a dot at the top; beside the camera it
appears after a second, or as soon as the run moves. Open the activity to see
the icon laid flat at the left end, which opens Shortcuts, the shortcut's name
beside the camera, and at the right end the ring, with the square inside it:
**Stop**. With another activity beside it, the run's bubble shows its icon.

When the shortcut finishes, the ring turns white with a check and the activity
closes by itself a moment later; one you stopped closes the same way. A run that
couldn't finish opens the notch by itself, with an exclamation mark, and stays
until **Done**. The first time, macOS asks to let Glance control
`Shortcuts Events`, which gives each shortcut's icon and color. Without it, runs
show as a new shortcut does, in cyan with Shortcuts' layers.

A shortcut with no actions to count, such as one Spotlight runs for itself,
isn't shown. **Stop** stops a run as Shortcuts' own Stop does, and the activity
keeps showing that request until the run ends. Turning this activity off hides
it without interrupting a running shortcut. Shortcuts may ask for their own
permissions or input.

### Focus

A confirmed Focus change appears as the iPhone and Apple's MacBook Pro show it:
the Focus's symbol at the left end and `On` or `Off` at the right, both in the
Focus's color, or gray when it turned off. Click it, or hover over it when
**Behavior > Open with** includes hovering, and it extends: the symbol in a
circle beside the Focus's name. As the pointer leaves, or three seconds later
when clicked, it settles back, then goes. Apple's own Focuses keep their colors;
a Focus of your own takes your Mac's accent color. Glance reads macOS's own
Focus banner and what macOS records in its log as a Focus turns on or off, so a
change made from Control Center, where macOS shows no banner, shows too. Reading
the log needs an administrator account; without one, only changes macOS
announces show. Glance does not infer Focus from preferences or show a
persistent state that may be out of date. macOS keeps its own Focus controls.
With `Accessibility` allowed, macOS's own Focus banner under the menu bar stays
out of sight while the notch shows Focus changes; on macOS 27.3 Glance covers
it, which needs `Screen & System Audio Recording`.

### AirDrop

While a file comes in over AirDrop, the notch shows it as the iPhone does, from
when it starts coming until it's in: AirDrop's symbol in blue at its left end,
and a ring at its right, filling as the file comes in. After another activity, it
goes in a bubble of its own, showing the ring.

When someone nearby asks to share a file with you, the notch opens by itself to
the file's picture and who it's from, with two wide buttons under them:
**Decline** in gray and **Accept** in AirDrop's blue. Accepted, the file comes
in as above. macOS's own request stays where it is, so it can be answered there
too, even while the notch shows AirDrop: macOS's AirDrop Live Activity then
comes back for the request, and goes once it's answered. An incoming request
hasn't yet been tried with a real AirDrop, so if the notch's buttons don't
answer it, use macOS's. On macOS 27.3 and later, Glance learns of a file only
once it's accepted, so answer a request in macOS's own AirDrop Live Activity in
the menu bar; the file then shows in the notch.

If several files arrive together, the visible transfer stays until it ends;
the next accepted transfer then takes its place in arrival order. On macOS 27.3
and later, files coming in at the same time show as one, the ring counting all
of them.

Hover over or click the notch while AirDrop has it, or click its bubble, and it
opens to a picture of the file, who it's from, and the ring around a button:
click it to stop the transfer. On macOS 27.3 and later, which no longer tells
other apps who sent a file, it shows the file's kind and its name instead. If
cancellation is unavailable or the transfer is complete, the ring shows progress
without a stop button. Closing the system transfer window can make cancellation
unavailable until it is opened again. With Reduce Motion, the ring updates
without sweeping between positions.

A file you send shows the same way, once it's accepted, the ring filling as it
goes out. Opened, it says who it's going to while macOS's AirDrop window is
open, and otherwise the file's name. Outgoing progress is an estimate and
stays short of a full ring; check macOS's AirDrop window for the final result.
Turn both off with `AirDrop` in
**Settings > Live Activities**.

### Screen recording

While you record the screen with macOS's Screenshot (Shift-Command-5), the notch
shows it as the iPhone does: a red dot at its left end, pulsing faintly for as
long as it records. Before that, while macOS counts down to the recording, the
count shows in a ring, down to 0 as the ring empties, and then the ring shrinks
away as the red dot grows in its place. The countdown has nothing to open to,
so hovering or clicking keeps it in place. VoiceOver reads it as status, not as
a button, and its count stays current as the visible number changes. Recording
and memo labels also keep their elapsed times current in compact and expanded
views. Once you stop, it stays
beside the camera; click it and it opens with `Saving Recording…` under the
time and the ring around the button going round. It waits for as long as
macOS's thumbnail of the recording stays in the corner of the screen; then the
square in the ring grows into the recording's first picture, and the notch says
where it went, such as `Recording Saved to Desktop`. If you drag the thumbnail
into an app or onto the Trash, or delete it, and no file is saved, the square
fades away and the notch says `Recording Not Saved`. Saved or not, the notch
opens by itself to say so, for four seconds. With
**Settings > Tray > Keep screenshots and screen recordings** on, it doesn't
wait: the recording goes into the tray as soon as it stops, and the notch says
`Recording Saved to Tray`; macOS still saves its own copy where it saves
recordings. Click the picture to open the recording. Long folder names shorten
before the picture; VoiceOver reads the full destination. In a bubble, or
beside one, the countdown's number shows inside its ring.

Hover over or click the notch while the recording has it, or click its bubble,
and it opens to the red dot and the recording's time over `Screen Recording`,
the dot and time pulsing as the dot does beside the camera, and a button: click
it to stop the recording, as Command-Control-Escape does, so macOS shows its
thumbnail in the corner as with its own Stop button. If that doesn't stop it,
Glance presses macOS's own Stop a second later. Turn it off, with voice memos,
with `Recordings` in **Settings > Live Activities**.

Screen recordings are detected while Screenshot runs in the background as well
as while its controls are open. While the notch shows recordings, Glance hides
Screenshot's Live Activity in the menu bar, and macOS then shows the recording
nowhere but in the notch. Glance still sees it start and stop. The countdown
before a recording starts shows only while Screenshot's Live Activity is on.

If Accessibility access is lost, the activity keeps its last known recording
and says `Needs Accessibility`. The dimmed Stop button requests access when
pressed. Opening an already saved recording does not need that permission.
If its file is missing or unreadable, the preview says `Recording Unavailable`
and cannot be opened. If opening fails while the file is still available, the
preview says `Couldn’t Open Recording`; press it again to retry.
A newly shown error restarts the preview's four-second display interval.
When a thumbnail is unavailable, a video symbol identifies the saved file.
With Reduce Motion, the preview appears at its final size while the saving
indicator fades away.

### Screen sharing

While another app shares or captures the screen, such as on a call, macOS 27.3
shows a pill in the menu bar with a blue screen and person. The notch shows it
in its place: the same blue symbol at its left end, for as long as the app
shares. It shows a second after sharing starts and goes a moment after it
stops, so a capture that lasts only an instant doesn't show at all. Recording
your own screen with macOS's Screenshot shows only as a recording.

Hover over or click the notch while the share has it, or click its bubble, and
it opens to the symbol and the app's name in blue over `Currently Sharing`, and
the app's icon: click it to switch to that app. Any other app sharing the
screen, or using the camera or the microphone, has its icon beside it: click one
to see what it's doing, and click it again to switch to it. The notch is only as
wide as the app it shows needs. Like a call or a recording, a share isn't swiped
away: it stays until the share ends. Turn it off, with screen recordings and
voice memos, with `Recordings` in **Settings > Live Activities**.

While the notch shows shares, Glance has macOS give its pill no room in the menu
bar, so it doesn't come there at all, and a share shows only in the notch. That
needs no permission. A pill that's already there, as when you first open Glance
during a call, can't be taken away: Glance covers it with the menu bar as it
looks without it until the call or the share ends, and clicking there does
nothing. That needs no permission either, unless the menu bar has a background:
then it needs `Screen & System Audio Recording`, and without it the share shows
only in the pill.

### App control

While an app can control your Mac, or read your keyboard and mouse, macOS 27.4
says so in the menu bar. The notch shows it in its place, for as long as the app
can: a blue stack with a pointer at its left end, and the app's icon at its
right, the latest app's with several. Apps that already did as Glance opened
show too, once the welcome tour is over.

Hover over or click the notch while App Control has it, or click its bubble, and
it opens to the app's name in blue over what it can do, and the app's icon:
click it to switch to that app. A program that isn't an app, such as a script's,
has nothing to switch to. With several, each has its icon: click one to see what
it can do. After the apps in control now come the others on macOS's own list:
those that used another app, or the keyboard and mouse, since you logged in,
with what they used. They're listed only beside an app that's in control now.

App Control is always the last in line. While music, a timer, a call or anything
else has the notch, it's in the bubble, by its blue stack alone, and with two
others going on it waits its turn. An app that takes control meanwhile shows
over them for a few seconds, and opens the same way. With nothing else going on,
the player and the tray are a swipe sideways away, or a shortcut: see
[Opening and closing](#opening-and-closing).

Under `Custom` in **Settings > Live Activities**, set `App Control` to `Menu
Bar` to leave it to macOS, or to `Hide` to have neither show it, or say when an
app takes control.

### Voice Memos

While Voice Memos records, the notch shows it as the iPhone does: a red waveform
of the sound at its left end, the newest at the right, gliding left as it comes,
and the recording's time at its right end. Paused, both stand still until you
resume, and the time then carries on from where it stopped. The waveform comes
from the Mac's microphone, once you allow it; nothing is recorded or kept.

Hover over or click the notch while the recording has it, or click its bubble,
and it opens to the waveform, the time, and a button: click it to stop the
recording and keep it, as Voice Memos' **Done** does. The Stop button dims and
contracts while pressed without changing its hit area. With Reduce Motion,
it dims without contracting. After the bars recorded so far, gray dots stand
for what's still to come: they move along with the
waveform, and each turns red and rises to the sound as it reaches the recorded
bars. Closing, the gray future dots blur and fade away; only the recorded bars
move back beside the camera. It opens wide enough for the recorded bars to end beside the camera, as
the iPhone's do, and only the dots pass beneath it. Turn it off, with screen
recordings, with `Recordings` in **Settings > Live Activities**.

If Accessibility access is lost, Glance keeps the last known memo and shows
`Needs Accessibility`. It stops listening when Voice Memos releases the
microphone, without assuming the memo finished. Press Stop to request access.

<br>

## Menu bar

Glance's icon in the menu bar opens a menu:

| Item | Operation |
| --- | --- |
| `Glance` switch | Turns the notch off on every display, until it's turned back on |
| `Check for Updates…` | Opens **Settings > General > Software Update** and looks for a new version; reads `Update…`, with a dot, while a new version waits |
| `Rebuild` | Brings in what's new on Glance's branch on GitHub, then builds Glance again from its source and opens it as if it were new: its settings, caches and permissions are erased, and the tray goes to the Trash (builds made from source only) |
| `Try a Live Activity` | Opens a list of made-up activities beside it, to try one, or two side by side (builds made from source only; see [From source](#from-source)) |
| `Glance Settings…` | Opens Settings |
| `Quit Glance` | Closes the notch away, then quits Glance, as any other way of quitting it does but `Force Quit` |

The menu works from the keyboard too: the up and down arrows go from row to
row, the switch among them, **Return** or **Space** chooses the one lit, the
right arrow opens **Try a Live Activity**'s list, a letter goes to the next row
starting with it, and **Escape** closes it.
Unavailable actions are disabled for VoiceOver as well as the pointer.

<br>

## Settings

Visited pages keep their scroll position and control state while the window is
open. Choice pictures hold still and do not open playback menus; the large
shared preview carries the animation. Menu-bar items that do not fit in the
preview are hidden. Hidden pages stay out of the selected page's layout. The last page
is saved once navigation settles, and again when the window closes.

Settings opens on the page you last used. While it's open, the **View** menu has
**Back** (⌘[), **Forward** (⌘]), **Search** (⌘F) and every page, and
**Help > Glance Help** opens this manual.

The first time Glance opens, settings that have an equivalent on your Mac start
as your Mac has it: `Haptic feedback` follows **Force Click and haptic
feedback** in **System Settings > Trackpad**, and `Animated cover` starts off
when **Reduce motion** is on in **System Settings > Accessibility > Display**.
After that, they change only in Glance. An update keeps every setting as it was.

### General

General starts with its icon and what's in it, then a row for each page inside
it. Click a row to open its page in the same place; **Back** (⌘[) returns to
General. Scrolled past its header, General's name moves to the window's title.

| Page | Operation |
| --- | --- |
| `About` | Glance's icon and version; in a build made from source, when it was built and from where; and its copyright |
| `Software Update` | Looks for a new version as it opens. A new version shows with its size and **Update Now**, and the info button beside it shows what's new; while it downloads, a bar shows how much has come, and **Cancel** stops it. Under it, `Update automatically` looks for, downloads and installs new versions on its own. A red badge on its row means a new version waits |
| `Permissions` | Each permission, with why it's asked and a switch that's on while it's allowed: turning one on asks for it, and turning it off takes it back. macOS keeps control of `Music` and `Spotify` as one permission, so turning off either turns off both. Under them, `Open at login` starts Glance when you log in |

Opening lyrics in the preview makes room for a narrower lyrics column while
keeping the player readable. Closing lyrics restores the normal preview size.

The preview above the pages carries on as you switch between them. The player
and tray slide into place from their current positions, even when you switch
again before the previous change has finished.
Changing the layout or opening lyrics reshapes the notch while its background
keeps moving.

With the pointer over a setting in **Appearance**, **Player** or **Tray**, the
picture at the top shows what it does.

### Appearance

The player, the tray and every live activity that's open, or taller than the
notch, have the look set here, under black that fades away from the top down,
over the height of the open player. So a short live activity is black, a taller
one shows some of the glass, and the player shows all of it. Closed, the notch
is always black.

The Liquid Glass slider shows clear and filled glass symbols. The Blur slider
shows a sharp circle at one end and the same circle blurred at the other.

| Setting | Operation |
| --- | --- |
| `Use the same appearance on all displays` | One look for every display, or a separate one for each (with more than one display) |
| `Gradient glass` | Glass that is black at the top and turns evenly to glass toward the bottom of the open player, so what's shorter shows less of it. It has its own darkness and blur, which the `Liquid Glass` and `Blur` sliders show while it's on. Set to the same darkness and blur with it off, the glass looks as close to it as glass without the gradient can. Moving either slider turns it off, and turning it off brings back the look you set before. Turning it on or off, the glass turns smoothly from one look to the other, its edge along with its darkness and blur, and the sliders move with it. The notch stays black at the top on the way |
| `Liquid Glass` | From black on the left to clear glass on the right |
| `Blur` | How much the glass blurs what's behind it |

With **Reduce transparency** or **Increase contrast** on in
**System Settings > Accessibility > Display**, the notch is opaque and nothing
blurs around it, and with **Increase contrast** the cover's colors behind the
player are darker and hold still, so its words read on any cover, and a call's
green Accept button is darker, so its phone stands out. With **Reduce motion**
on, covers hold still, the colors behind the player move ten times slower, the
spotlight stays by the cover, and long titles end in an ellipsis instead of
scrolling.

VoiceOver identifies the Liquid Glass and Blur sliders by name. Only the
visible notch page exposes its controls, and the sound menu identifies the
selected output.

### Player

| Setting | Operation |
| --- | --- |
| `Layout` | `Cover on top` or `Cover on the side` |
| `Background` | `Tint`, `Spotlight`, or `None` behind the player (`None` at first). `Tint` tints the glass with the cover's colors, and the glass shows through them as it's set in **Settings > Appearance**: dark over black glass, see-through over clear glass, blurred over blurred glass, and fading from black with `Gradient glass`. `Spotlight` is a glow of the cover's colors that comes out of the cover and travels slowly round it, its colors turning, going behind the cover as it passes the camera; it holds still while paused. With more than one display and `Use the same appearance on all displays` off in **Settings > Appearance**, each display keeps its own, chosen with the `Display` menu above it |
| `Controls` | The two buttons beside the playback controls: drag one to a side, or click it to add or remove it. **Restore Defaults** brings back the first two |
| `Lyrics` | Whether clicking the waveform shows the words |
| `Tint progress bar` | Colors the progress bar with the accent color (off at first) |
| `Animated cover` | Plays an album's animated cover, when it has one (on at first, unless **Reduce motion** is on) |
| `Show app icon on cover` | Shows the playing app's icon on the cover (on at first) |
| `Show audio from` | Which apps' audio Glance shows; **Add App…** adds an app, and right-clicking one offers **Remove from List** |
| `Show new apps` | Whether apps that start playing are added turned on |

The background's colors keep turning and bending while music plays and while
it's paused, and a new song's cover fades in over the last one's colors. The
spotlight stays where it is meanwhile, carrying on round the cover.
Changing `Background` reshapes the same field of color between the full
background and the spotlight. Choosing `None` fades the light away.
`Spotlight` circles the cover, shrinking gently before it reaches the camera
and growing again as it passes. Pausing freezes the glow where it is. The
layout and background pictures play along while the page shows, each in its
own layout or background, and choosing another layout reshapes the background
pictures as it reshapes the preview above. They are single choices; their
pictured playback controls are decorative.

### Tray

| Setting | Operation |
| --- | --- |
| `Tray` | Turns the tray on or off, with its shortcut and its gestures |
| `Keep what you copy` | Keeps what you copy in the tray |
| `Keep screenshots and screen recordings` | Adds each one to the tray |
| `Keep them for` | `30 Minutes`, `8 Hours`, or `7 Days` |
| `When dragged out` | `Keep in Tray`, or `Remove from Tray` once something takes the item; ⌘Z brings it back for a minute |
| `Never keep copies from` | Apps whose copies the tray never keeps; **Add App…** adds an app, and **Remove** or right-clicking one takes it off |
| `Add from the Share menu` | Shows only while Glance Tray is off in the Share menu, with the way to turn it on |
| `Clear tray` | Removes everything in the tray; files stay where they are |

### Live Activities

The picture of the notch at the top of the page shows what's turned on, made up,
one after another: Now Playing, Battery, Devices, Calls, AirDrop, Recordings,
Clock, Alarms, Focus, Volume and Brightness, Music Recognition, Shortcuts, and
App Control. While nothing of yours is playing, it plays a song of its own, so
Now Playing shows too. Turning a switch on shows it at once. The notch and its
second bubble open separately, after the pointer rests on them or with the
chosen click. The cycle waits while an activity is open. Its sample controls do
not change real calls, recordings, timers, or sound routes. With Reduce Motion
on, the preview stays on what's playing. With `Custom` chosen, pointing at a
kind in the list shows only that kind in the picture, in the notch or the menu
bar, until you point at another. One that's hidden isn't in it.

`Show Live Activities in` chooses where they show. `Notch`, the first value,
shows every one beside the camera, and hides macOS's own in the menu bar, and
other apps' too once `Accessibility` is allowed. Clock's is covered while the
notch shows its timer or stopwatch, rather than turned off, as without it macOS
shows ringing alarms nowhere, not even as a notification. AirDrop's shows only
while a request someone sends you waits for an answer. `Menu Bar` shows none in
the notch, not even the song's, and leaves them all to macOS, in the menu bar or
as its own banners. Before macOS 27.3, whose menu bar has none of the Mac's own,
`Menu Bar` reads `Off`. `Custom` lists each kind, as in the table below, with
`Notch`, `Menu Bar` or `Hide` beside it, all `Notch` at first. Those set to
`Menu Bar` stay macOS's. Those set to `Hide` show nowhere and are never
announced: not in the notch, and macOS's own is kept out of sight as well.
Calls, Clock and Alarms can't be hidden, as they would go on ringing with
nothing there to answer or stop them, and with AirDrop hidden, a request someone
sends you still shows in the menu bar until you answer it. With `Recordings`
hidden, stop a screen recording with Command-Control-Escape. On macOS 27.3,
Glance covers macOS's banners for the kinds the notch shows and for those
hidden, and for anything else unless `Menu Bar` is chosen. Unless `Menu Bar` is
chosen, it also keeps macOS's pill with its orange microphone out of the menu
bar while an app uses the microphone. A camera in use still shows its pill. Each
choice takes effect at once, even for an activity already showing, which goes on
in the other place as it stands. Turning the notch off or quitting Glance gives
macOS back its own, unless Glance is only reopening after a rebuild or an
update. Glance never turns anything off in **System Settings > Menu Bar > Live
Activities**, and turns back on what earlier versions turned off there.

| Setting | Operation |
| --- | --- |
| `Show Live Activities in` | `Notch`, `Menu Bar` or `Custom`, as above |
| `Now Playing` | What's playing beside the camera while the notch is closed, its cover and a waveform, and a moment's announcement of what starts playing |
| `Calls` | Shows calls coming in and the call you're on, in place of macOS's popup, or its call banner and pill in the menu bar from macOS 27.3 |
| `Battery` | Shows the battery's level when you plug in, and warns at 20% and again at 10% (MacBooks only) |
| `Devices` | Shows AirPods and Beats as they connect |
| `AirDrop` | Shows files coming in and going out over AirDrop, as they go |
| `Recordings` | Shows the screen being recorded with macOS's Screenshot, until it's saved, and a voice memo being recorded, with its sound, each with a button to stop it; and the screen shared by another app, in place of macOS's pill in the menu bar |
| `Clock` | Shows Clock's timers counting down beside the camera, saying when one rings, and its stopwatch counting up. Start them in the Clock app, in Control Center or with Siri |
| `Alarms` | Shows identifiable ringing Clock alerts with their available actions |
| `Focus` | Announces confirmed Focus changes |
| `Volume and Brightness` | Shows the volume, the display's brightness and the keyboard's as you press their keys, in place of macOS's banners for them. The keyboard's needs `Accessibility`, and macOS 27.3 or later |
| `Music Recognition` | Enables recognition started from Glance's menu, and follows song searches started from Control Center, Siri or another app |
| `Shortcuts` | Shows shortcuts as they run, wherever you start them, with a button to stop each; turning this off does not interrupt them |
| `App Control` | Shows which app can control your Mac, or read your keyboard and mouse, for as long as it can, in place of macOS 27.4's notice in the menu bar |

### Behavior

| Setting | Operation |
| --- | --- |
| `Open with` | `Click` at first, `Hover`, or `Hover or click`; opened with a click, the player and the tray stay open until you click outside the notch, while a live activity goes back by itself three seconds after the pointer leaves it; opened by hovering, the notch closes as the pointer leaves it |
| `Hover delay` | How long the pointer rests on the notch before it opens |
| `Click and hold` | How long a click is held before it opens |
| `Haptic feedback` | A light tap as the pointer comes onto the notch or its bubble, as the player starts opening, or when another activity reaches the housing before expanding (at first, as **Force Click and haptic feedback** in **System Settings > Trackpad**); with Reduce Motion, the tap is immediate |
| `Gestures` | Two-finger swipes down to close, or up with `Natural scrolling` off, and left and right to change songs; three-finger swipes on the open notch and scrolling sideways with Shift held to go between tools; and the same drags on a display with Touch, two fingers sideways for the tools. Scrolling goes the way your Mac scrolls. Under it, each gesture, with what it does and how it's made |
| `Open the player` | The keyboard shortcut, ⌥⇧1 at first; click it and type another, or Control-click it to restore ⌥⇧1 |
| `Open the tray` | The tray's shortcut, ⌥⇧2 at first, changed the same way |

With the pointer over a gesture under `Gestures`, the picture at the top of the
page makes it, over and over, on a notch with your notch's look, playing the
welcome tour's song. `Change songs` slides from it to the songs before and
after it on its album, even offline, without changing what plays. `Go between tools`, listed
only with the tray on, turns to a made-up tray, the way your Mac scrolls. The
gesture stays in the picture once the pointer leaves, until you point at
another one or move the pointer onto the picture, which brings back the notch
to try. With Reduce Motion on, the picture stays on the notch.

### Displays

| Setting | Operation |
| --- | --- |
| `Show notch on external display` | Whether the display shown has a notch (external displays only; the Mac's own always has one) |
| `Hide in full screen` | In full-screen apps, on the display shown, folds the notch back to the camera with nothing beside it, and it still opens from there as usual. On a display with no camera, it hides at once, as the menu bar does, before the app comes into view |

With more than one display, choose one at the top of the page. Both switches
apply to that display. Each external display has one switch to show its notch;
there is no separate master switch. A new external display starts with
`Hide in full screen` on; an explicit choice for it is kept.

Some live activities show on every display, and others only on the one in focus:
see [Live Activities](#live-activities).

Turning on **Show notch on external display** slides the empty housing down
from the display edge before its Live Activities appear. Reduce Motion skips
the slide. Turning the switch off cancels any entry still in progress.

Changing the shared appearance updates existing notches in place. Choosing a
different display reshapes the same Settings preview, keeping its current page.

<br>

## Permissions

The welcome tour asks for a permission where it's first of use, and says why. In
**Settings > General > Permissions**, each has a switch, on while it's allowed.
Turning off `Power control` leaves Low Power Mode as it is.

Once control of Music or Spotify has been confirmed, Glance keeps the last
answer while that player is closed. It checks again when the player runs or
Glance comes forward. A player is never opened just to read its permission; only
asking for it may open it, out of sight, so macOS can ask.

macOS asks for each of these the first time Glance needs it. Where your version
of macOS doesn't ask for one you turn on, or for one a button you press needs,
its list opens in **System Settings** and closes by itself once Glance is allowed.
For `Accessibility` on macOS 27.4 that's **System & App Protection Override**:
click **+** under it, choose Glance, then **Override System Protections**, and
allow what macOS asks next. **Choose Apps** would only add Glance to the list,
with no access.
Review them in **Settings > General > Permissions**, or in
**System Settings > Privacy & Security**.

| Permission | Why |
| --- | --- |
| `Screen & System Audio Recording` (audio only) | The waveform, the colors behind the player pulsing on the beat, and the volume slider for apps other than `Music` and `Spotify`. Nothing is recorded or leaves your Mac |
| `Automation` for `Music` | The shuffle, repeat, favorite and volume controls, showing the song in its playlist when the cover is clicked, and a song's details, cover and lyrics as your library has them |
| `Automation` for `Spotify` | The shuffle, repeat and volume controls, reading the song link as a fallback when the cover is clicked, and showing Spotify's own lyrics for a song that was already playing when Glance opened |
| `Automation` for your browser | Switching to the tab that's playing when the cover is clicked (`Safari`, `Chrome`, `Brave`, `Edge` and `Vivaldi`) |
| `Automation` for `Shortcuts Events` | Showing each shortcut's own icon and color while it runs |
| `Power control` | One-time administrator approval for the signed helper that turns Low Power Mode on and off with the battery button. It does not change other power settings |
| `Accessibility` | Opening the current song in its source in `Spotify`; repeating one song there in an older Spotify, through its own Repeat command; pasting from the tray; pressing Clock's buttons for its timer and stopwatch; taking away macOS's own alert when a timer rings, to ring in its place, and its Low Battery notification; hiding macOS's own banners under the menu bar for AirPods, a low battery, Focus, the volume and the brightness; answering the keys for the keyboard's brightness, which the notch leaves to macOS's banner without it; finding macOS's own timer and stopwatch in the menu bar, to cover them while the notch shows them, and dismissing a timer that's done there; stopping a screen recording, with the keys that stop it or its stop button in the menu bar; finding macOS's pill in the menu bar for the screen shared by another app or the microphone in use; telling a paused voice memo from one that's done, and pressing Voice Memos' **Done**; and switching to the tab that's playing in other browsers |
| `Screen & System Audio Recording` (screen) | Reading macOS's popup for a FaceTime or phone call during one: the caller, the time, its waveform and where its buttons are; and, on macOS 27.3, covering macOS's banners under the menu bar for AirPods, a low battery, Focus, the volume and the brightness with what's behind them, for the few seconds they show, and, where the menu bar has a background, Clock's pill while the notch shows its timer or stopwatch, and the pill for the microphone or a shared screen, should macOS still show it. macOS also asks to let Glance skip its window picker. Nothing is recorded or leaves your Mac |
| `Microphone` | Your half of the waveform on calls in other apps, during those calls, and the waveform of a voice memo while Voice Memos records it |
| `Contacts` | The caller's photo during a FaceTime or phone call, asked for during your first one. Glance looks up only the name or number macOS's popup shows; if two of your contacts have that name, it tells them apart by the picture in the popup. From macOS 27.3, it also completes a name the call's banner cuts off, when only one contact's name starts that way. Without it, the caller shows their initial |
| `Files & Folders`, for the folder screenshots are saved in | Keeping screenshots and screen recordings in the tray |
| `Paste from Other Apps` (only if macOS asks) | Keeping what you copy in the tray |

The keys for the volume and the brightness take no permission. While a notch is
in sight, your keyboards send them to Glance as F16 to F20, so on a keyboard that
has those, they do the same. On the lock screen, over a full-screen app that hides
the notch, and once Glance quits, they're macOS's again, with its own banner. A
key another app has taken already stays that app's. With `Accessibility` allowed,
Glance hears the keys themselves instead.

<br>

## Updates

Glance looks for a new version once a day. With **Update automatically** on, it
downloads and installs it the next time Glance quits; otherwise it asks first.
To check now, open **Settings > General > Software Update**, or choose
**Check for Updates…** in the menu bar menu, which opens it.

While a new version waits, Glance's icon in the menu bar turns your accent
color, **Check for Updates…** reads **Update…** with a dot in the menu bar menu,
and **Software Update** has a red badge in **Settings > General**. Software
Update shows the new version, with its size and what's new: choose
**Update Now** to download and install it, and Glance opens again once it's in
place. The icon goes back to its own colors once it's installed.

Updates come from Glance's
[releases](https://github.com/imgaty/Glance/releases), and are installed only if
their signature matches the one built into Glance.

An update keeps your settings. The first time a new version opens, it brings
any setting an earlier version kept differently onto its own: a setting that's
gone is cleared away, a choice that's gone becomes the one that replaced it,
and a value it can't read goes back to its default.

<br>

## Troubleshooting

1. **macOS says Glance can't be opened.** It isn't notarized; see
   [Opening it the first time](#opening-it-the-first-time).

2. **The waveform doesn't move.** Glance needs the `Audio from apps` permission.
   Allow it in **Settings > General > Permissions**, or turn on Glance under
   **System Settings > Privacy & Security > Screen & System Audio Recording**,
   in **System Audio Recording Only**.

3. **Shuffle or repeat does nothing in Music or Spotify.** Glance needs to
   control that app: turn it on under
   **System Settings > Privacy & Security > Automation > Glance**.

4. **Repeat one doesn't work in Spotify.** Update Spotify or, to keep an older
   one, allow `Accessibility` in **Settings > General > Permissions**.

5. **A song has no lyrics.** In `Music` or `Spotify`, the app has none for it,
   or hasn't fetched them, as when the song started offline. Glance looks again
   when you show the lyrics later, so once the app has them, the notch does too.
   For other players, LRCLIB has no timed lyrics that match it. Glance shows
   none rather than another song's. If it says lyrics can't be reached, LRCLIB
   isn't answering: Glance keeps asking, and they show once it does.

6. **Nothing shows for an app.** It may be turned off in
   **Settings > Player > Apps**.

7. **There's no notch on an external display.** Turn on
   **Settings > Displays > Show notch on external display**.

8. **What I copy doesn't show up in the tray.** Turn on
   **Settings > Tray > Keep what you copy**. If macOS asked about pasting from
   other apps, allow Glance under
   **System Settings > Privacy & Security > Paste from Other Apps**.

9. **Double-clicking an item copies it but doesn't paste it.** Turn on
   `Accessibility` in **Settings > General > Permissions**.

10. **Send to Glance Tray isn't in the Services menu.** Turn it on under
    **System Settings > Keyboard > Keyboard Shortcuts > Services**. The
    Services menu offers it for selected text and files; for a picture on a web
    page, use the Share menu.

11. **Glance Tray isn't in the Share menu.** macOS adds a new app's
    Share extension turned off. Turn it on under
    **System Settings > General > Login Items & Extensions**, in Sharing, or
    from **Settings > Tray**, which shows the way while it's off.

12. **Three fingers on the notch move between desktops.** An update of macOS can
    keep Glance from holding that back. In
    **System Settings > Trackpad > More Gestures**, choose four fingers for
    `Swipe between spaces` and `Mission Control`, so macOS leaves three to the
    notch. Until then, hold Shift and scroll sideways, or press the shortcuts.

13. **Glance quit by itself.** If Glance stops answering for ten seconds, it
    quits rather than holding up the Mac, which can't be used while an app
    frozen with a menu open holds the pointer. Open it again from the
    Applications folder.

<br>

## Uninstalling

If Glance opens at login, turn that off first in **Settings > General**. If you
approved power control, turn off Glance under
**System Settings > General > Login Items & Extensions** to revoke the
helper's permission. Then quit Glance from its menu bar menu, and drag it from
Applications to the Trash.

Its settings and the tray stay behind in case you reinstall it. To remove
them, and its permissions, run:

```sh
defaults delete dev.vibe.Glance
```
```sh
rm -rf ~/Library/Application\ Support/dev.vibe.Glance
```
```sh
rm -rf ~/Library/Caches/dev.vibe.Glance
```
```sh
tccutil reset All dev.vibe.Glance
```

If macOS's AirDrop Live Activity still doesn't show in the menu bar once Glance
is gone, Glance didn't get to show it again before it was removed. To show it,
run:

```sh
defaults delete -g MenuBarDeniedLiveActivityBundleIDs
```

If macOS's pill for the microphone or a shared screen doesn't show in the menu
bar either, run:

```sh
defaults delete -g HostedSceneMetricsMinimalMaximumContentWidth
```
