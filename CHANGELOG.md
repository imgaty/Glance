# Changelog

`Created: 11 October 2026` | `Last updated: 1 January 2027`

<br>

## Release 0.3.0

`Released: not yet`

### Live Activities

- Added macOS's own menu for a live activity to the notch and its circles, with a
  right click or with Control held. It hides the live activity you click until
  that ends, shows the hidden ones again, and opens the menu bar's settings.
- Fixed the volume and the brightness showing only in macOS's banner, and not in
  the notch, until `Accessibility` was allowed. Glance now answers their keys with
  no permission.
- Changed the battery, headphones, their case and a Focus in the notch to macOS's
  own banners on macOS 27.3 and later, so they look and move as macOS's do, and
  change when macOS does. Low Power Mode's button is macOS's own too.
- Added an issue on Glance's GitHub page for anything of macOS's own that Glance
  can no longer reach, as after an update of macOS, with the error. It's sent
  only from the Mac of somebody who may write to the repository.
- Fixed the slider of the volume and the brightness in the notch staying in steps
  under the pointer. As in macOS's banner, it now turns into a line with a knob,
  and the knob into clear glass while you drag it.
- Changed the open notch to close for the volume and the brightness as you
  press their keys, show the level, and open again right after to what it
  showed. Click the level beside its slider to go back at once.
- Changed the keys for the volume, the display's brightness and the keyboard's
  to be answered by Glance while a notch is in sight, so macOS's banner no
  longer shows beside the notch, or a second time. The keyboard's needs
  `Accessibility`.
- Changed every permission you turn on to be asked for the same way on any
  version of macOS: with macOS's own question or, where it doesn't ask, with the
  permission's list open in **System Settings**, which closes by itself once
  Glance is allowed.
- Added room for the notch between the titles of the app's menus: on macOS 27,
  they slide aside as the closed notch widens, for the bubble beside it too, and
  back as it narrows, as far apart as macOS sets them. As the pointer comes up
  to them, they go back to their own places.
- Fixed stopping a recording, or controlling Clock's timer and stopwatch, doing
  nothing on macOS 27.4 without `Accessibility`. The list to allow Glance in now
  opens.
- Changed the bubble off the notch's end to show only the activity's icon: a
  call shows its phone, without the time. Opening either of the two folds both
  into the camera first, and then the one you chose grows out of it.
- Added the icons of every app sharing the screen, or using the camera or the
  microphone meanwhile, to the open screen share: click one to see what it's
  doing, and again to switch to it. A share now shows in one place, the notch or
  the menu bar, never both.
- Added `App Control`: while an app can control your Mac, or read your keyboard
  and mouse, the notch shows which, in place of macOS 27.4's notice in the menu
  bar, and opens to every app on macOS's list, with what each can do or used.
  Beside music, a call or anything else going on, it's in the bubble, and an app
  that takes control meanwhile shows over that for a few seconds.
- Added `Hide` for each kind of Live Activity, beside `Notch` and `Menu Bar`
  under `Custom`: nothing shows it or says so any more, macOS included. Calls,
  Clock and Alarms can't be hidden, as they would ring with nothing there to
  answer or stop them.
- Changed how much glass shows to go by how tall what's open is, with
  `Gradient glass` too: a short live activity is black, a taller one shows some
  of the glass, and the player shows all of it.
- Fixed the top of `App Control`'s name and icons being hidden as it opened on a
  display without a camera, and part of the volume, the brightness and a low
  battery as the notch was pulled down.
- Fixed **✕** on a finished timer seeming to stop it without `Accessibility`,
  while Clock's own alert went on ringing. It now asks for the permission, as
  Clock's other buttons do.
- Fixed the button to end a phone call placed from the Mac doing nothing without
  `Accessibility` and `Screen & System Audio Recording`, with macOS's own pill
  for the call hidden. The pill now stays in the menu bar, to end the call
  there, until the notch can.
- Fixed `App Control` offering to open a program that isn't an app, such as a
  script's.
- Fixed words such as `Pause` and `Stop` staying in English in many languages,
  and others, such as `Previous` and `Charging`, having another meaning in some.
  They're macOS's own now.
- Changed what `Accessibility` is said to be for in **Settings > General >
  Permissions**: the tray, the volume keys and the buttons of Live Activities.
  The gestures work without it.
- Changed `Menu Bar` in **Settings > Live Activities** to read `Off` before macOS
  27.3, whose menu bar has no Live Activities of the Mac's own.
- Changed a shared screen's row to be only as wide as the app it's turned to
  needs.
- Fixed the app icons in an open screen share and in `App Control` being smaller
  than the other live activities' pictures, and further from the notch's end
  than from its bottom. The screen share's icon in the bubble is centered, too.
- Changed macOS's microphone and screen-sharing pill to no longer come into the
  menu bar at all while the notch shows Live Activities, instead of being
  covered there. It needs no permission. One that's already there, as when you
  first open Glance during a call, stays covered until that call ends. A camera
  in use still shows its pill.
- Fixed a call that was already going on as Glance opened counting from then. It
  now shows the call's real length, within half a minute of opening.
- Fixed the waveform staying still, in music and on a call, after the welcome
  tour was skipped, as macOS was never asked to let Glance hear what plays. It
  now asks once there's something to hear, and the waveform moves as soon as you
  allow it.
- Fixed the waveform staying still until the next pause when the app playing had
  only just opened.
- Changed a call's sound button to show what the call plays on, such as AirPods,
  as the player's does.
- Changed the notch to show only the latest thing: something new ends what was
  showing for a moment, such as a new song's name when you change the volume,
  and it no longer comes back afterward. A call coming in, an alarm and a timer
  that's done still stay until you answer or stop them.
- Fixed the open notch's right side fading outward as it closed with a second
  live activity beside it. The one beside it now runs all the way back in, and
  comes out in one piece as you open the notch from it.
- Fixed the notch's end jumping in and out beside the camera as it closed with
  two live activities showing.
- Fixed a black square in the menu bar over the hidden microphone while part of
  the screen was being recorded.
- Fixed Glance quitting by itself when an app started using the microphone just
  as your displays were changing, such as when you plug one in.
- Changed AirPods, Beats or their case running low to show beside the camera,
  as they do connecting, and to extend with their name only when clicked or
  pointed at.
- Changed the notch to close as the pointer leaves it when it opened by
  hovering, whatever it shows.
- Changed a live activity opened with a click to go back beside the camera by
  itself three seconds after the pointer leaves it. Pointing at it again starts
  the three seconds over. The player and the tray still stay open after a click.
- Changed what comes and goes to show on one display only, with more than one:
  the battery, devices connecting, a Focus change, the volume and the
  brightness, a call coming in, AirDrop, song searches, shortcuts and where a
  recording was saved show on the display in focus, and stay there until
  they're over, even if you move to another. Music, timers, the stopwatch,
  alarms, calls, recordings and a shared screen still show on every display.
- Changed what needs you to open the notch by itself: `No song found.`,
  microphone access off or restricted, music recognition offline or failing, and
  a shortcut that couldn't finish.
- Changed swiping the notch away to end what only says how something went,
  such as `No song found.` or a recording saved, while a call, an AirDrop
  request or anything else still going on is only put away.
- Changed the screen recording's countdown to go down to 0 as its ring
  empties, then shrink away as the red dot grows in its place.
- Changed the light going round Shazam's blue disc to sweep clockwise, its
  tail trailing behind it.
- Changed an AirDrop request's **Decline** and **Accept** to wide buttons
  under the file and who it's from, in gray and in AirDrop's blue, in place of a
  cross and a check at the right end.
- Changed a Focus change or a device to extend straight out of the notch when
  clicked or pointed at, and a timer, alarm or call ringing to open at once,
  without first folding into the camera housing.
- Fixed a song found turning into `Recognize Music` over the closing notch
  when closed with its **✕**. It now fades away as it was.
- Fixed macOS's banner for a Focus change showing while trying a live activity
  in a build made from source.

- Added hiding macOS 27.3's microphone pill in the menu bar: unless you choose
  `Menu Bar`, Glance covers it with what's behind it while an app uses the
  microphone, as it does for a shared screen. In full screen, where the menu
  bar shows only as you point at it, the pill stays, and so does a camera's.
- Fixed macOS's own Live Activities coming back in the menu bar for a few
  seconds each time Glance was rebuilt or updated. They now stay hidden, and the
  microphone or screen-sharing pill, which only a running Glance can cover, is
  covered again as soon as the new copy starts.
- Fixed the covered microphone or screen-sharing pill opening its controls when
  clicked. A click there now does nothing.
- Fixed Clock's timer and stopwatch showing in macOS 27.3's menu bar while the
  notch shows them. Glance now covers them there. An alarm's stays, so one is
  never missed.
- Fixed a timer that's done staying at 0 in the menu bar after it was stopped in
  the notch, and ringing there rather than in the notch.
- Fixed a timer that's done showing as an alarm as well on macOS 27.3.
- Fixed macOS's own alert opening under the menu bar for a moment as a timer
  ended on macOS 27.3. Glance now covers its place from just before the end.
- Fixed the notch disappearing for a moment as it opened, when AirPods connected
  at the same time on macOS 27.3.
- Fixed the pointer staying hidden over an extended live activity. It now grows
  back as the activity opens, and shrinks into the notch again once it's closed.

- Removed the notch's right-click menu: right-clicking the notch, or holding a
  finger on it, no longer shows a menu, while each item in the tray keeps its
  own. What a live activity does is on the activity itself, song searches and
  shortcuts started from Control Center, Siri or the Shortcuts app still show
  in the notch, and in builds made from source **Try a Live Activity** moved
  to the menu bar menu.

- Added the volume, the display's brightness and the keyboard's to the notch on
  macOS 27.3 as you press their keys, as macOS's own banners show them: a symbol
  and a slider in 16 steps. Drag the slider to set the level, as in macOS's
  banner. They come in place of whatever the notch shows, and go a second after
  the last press, or once the pointer has left the slider. Turn them off with
  `Volume and Brightness` in **Settings > Live Activities**.
- Added the sound's output to the volume in the notch: AirPods, Beats, a HomePod,
  a TV or a display shows as itself in place of the speaker while the sound
  plays there, as in macOS's own banner.

- Added the brightness keys for the monitor in focus: they change the monitor
  you're working on rather than always the MacBook's own display, when it's one
  that takes its brightness over its cable, as most do. It needs
  `Accessibility`.

- Added calls through your iPhone as macOS 27.3 shows them, a banner under the
  menu bar and then a pill in it: the notch shows the call in their place,
  with Accept and Decline, and macOS's banner and pill stay out of sight. A
  name the banner cuts off is completed from your contacts, once Glance may
  read them.

- Fixed a call you place from your Mac showing in the menu bar rather than the
  notch. The notch now shows it from the moment you place it, with who you're
  calling and a red button to end it, and counts its time only once they
  answer. macOS's pill, and its banner saying the call ended, stay out of
  sight.

- Fixed macOS's banner for a call coming in sometimes staying under the menu
  bar, with the call missing from the notch, when macOS put the banner back as
  it opened.

- Changed music recognition's waveform to show what it hears as the player's
  waveform shows music, bass to treble, in Shazam's blue, and a song it finds
  to come in with its cover already loaded, the waveform fading into it. With
  the notch open, listening fades out, the notch takes the song's size and the
  song fades in, and closing it leaves the song beside the camera.

- Changed a new song beside other live activities to fold them all into the
  notch together, show the song's cover, name and artist in the notch, and
  then bring them all back as they were. Its cover now comes in with its name,
  rather than replacing the last one first.

- Changed `Background`, the song's colors behind the player, to sit in
  **Settings > Player** rather than **Settings > Appearance**, keeping the
  background you chose.

- Fixed the song's colors staying behind the tray as the notch turned to it,
  and coming back only after the player did. They now leave and come back
  with the player.

- Fixed an AirPods case running low showing macOS's banner under the menu bar
  rather than in the notch, when its level came in just after the earbuds
  connected, as it often does after the Mac wakes.

- Fixed macOS's banner under the menu bar coming back after the menu bar
  restarted, and showing for AirPods or Beats whose battery level or model
  wasn't read yet.

- Fixed macOS's banner under the menu bar showing beside the notch on macOS
  27.3 as AirPods connect, as macOS holds it in place there. Glance now covers
  it with a live picture of what's behind it, from just before it appears
  until it's gone, once `Screen & System Audio Recording` is allowed.

- Fixed more of macOS's banners under the menu bar showing beside the notch on
  macOS 27.3: AirPods or their case running low, a Focus turning on or off,
  and AirPods connecting just as the display woke. Glance now covers each the
  way it covers AirPods connecting, and the Mac's own Low Battery banner too.

- Fixed the banners Glance covers on macOS 27.3 still showing, as the cover's
  picture of what's behind a banner caught the banner too.

- Fixed macOS's screen recording pill showing in the menu bar each time Glance
  covered one of its banners on macOS 27.3, as when AirPods connect. The cover
  now shows still pictures of what's behind the banner, taken one after
  another, which bring up no pill.

- Fixed macOS's banner for AirPods connecting sometimes showing under the menu
  bar on macOS 27.3, when a banner for their listening mode came first and the
  Connected banner took its place.
- Fixed macOS's banner for the brightness showing on the MacBook's display on
  macOS 27.3 while another display was in focus. macOS shows it on the display
  whose brightness the keys change, so Glance now covers it there, whichever
  display shows the level in its notch.

- Changed Glance to cover all of macOS's banners under the menu bar on macOS
  27.3 unless you leave them to the menu bar, even those the notch has nothing
  for or that ask for something, like moving AirPods' sound to the Mac. Each is
  covered both under the Sound item and in the middle of the menu bar, so none
  shows for a moment before Glance finds it.

- Fixed macOS's banners staying covered on macOS 27.3 with `Menu Bar` chosen,
  so pressing the keys for the volume or the brightness showed nothing
  anywhere. Each now shows in the place chosen for it, with `Custom` too.

- Fixed live activities already under way when you choose `Notch` or `Menu Bar`
  and go back: a screen recording's and a voice memo's time began again at
  zero, an AirDrop being sent stayed in the notch as it was, a call showed in
  both places, and a song search or a shortcut begun in the meantime showed in
  neither.

- Fixed macOS's banners still showing under the menu bar on macOS 27.3: the
  sound's for seconds when its keys were pressed just as the last one left, the
  brightness's and a Focus's for as long as they were up, and others for a
  moment as they appeared. A press of a key for the sound or the brightness now
  waits up to a fifth of a second for its banner to be covered first.

- Fixed the light line at the top of a window turning dark where Glance covers
  one of macOS's banners.

- Fixed macOS's banners showing on macOS 27.3 with more than one display, when
  macOS put a banner on another display than the one Glance covered, or moved
  it there as you went from one display to the other. Each banner is now
  covered on every display for as long as it's up.
- Fixed the volume and the brightness staying on the display where you first
  changed them when you went on changing them on another display. They now move
  to the display in focus, as macOS's banner does.

- Fixed song searches started from Control Center or Siri: Control Center's
  showed in the notch as a shortcut, and Siri's showed nowhere. Glance now
  listens along with a search of its own, once microphone access is allowed,
  and shows them as music recognition, with the song it finds. Without that
  access, or in a copy of Glance that can't match songs, which said
  `Not available in this build`, it shows them listening for as long as macOS
  listens, then the song macOS found, from your Shazam library, or
  `No song found.` A song search takes the notch ahead of music,
  the music beside it in the bubble. With `Menu Bar` chosen, or Music
  Recognition set to `Menu Bar` with `Custom`, they stay macOS's own.

- Fixed a click in Glance's own Settings, or on its menu bar icon, leaving the
  notch open.

- Changed live activities to open only when you hover over or click them,
  unless they have nothing to show beside the camera, as Low Battery, a call
  coming in or an AirDrop request: a Focus change no longer extends by itself,
  music recognition no longer opens as it starts listening or finds nothing,
  and a screen recording no longer opens while it's being saved. Clicking a
  Focus change or a device arriving shows its extended view rather than opening
  the player.

- Fixed a Focus turned on or off from Control Center never showing in the
  notch: macOS shows no banner for a change made there. Glance now also reads
  what macOS records as a Focus changes, from anywhere, which needs an
  administrator account.

- Changed every live activity, closed and opened, to keep the same room at
  both ends and under what it shows, and above it too unless words stand under
  the camera, where they stay as high as they go. Pictures and buttons beside
  two lines of words end where the words do, and the notch is only as tall as
  that needs.

- Added shortcuts started anywhere to the notch, not only those run from its
  menu: from the Shortcuts app, Terminal or any other app, each with its name,
  its icon, a ring that fills as it runs, and a button to stop it.

- Added AirDrop requests to the notch: a file someone asks to share opens the
  notch by itself with its picture, who it's from, and **Decline** and
  **Accept**. macOS's own request stays and can be answered there too.

- Added `Show Live Activities in` to **Settings > Live Activities**, with
  `Notch`, `Menu Bar` and `Custom`. `Notch` shows every Live Activity in the
  notch and hides macOS's own in the menu bar, other apps' included.
  `Menu Bar` shows none in the notch, not even the song's, and leaves them all
  to macOS. `Custom` lists each kind with `Notch` or `Menu Bar` beside it, and
  those set to `Menu Bar` stay macOS's.
  A change takes effect at once, even for an activity already showing.
  Clock's stays in the menu bar, as macOS shows ringing alarms nowhere without
  it. macOS's own AirDrop Live Activity shows only while a request someone
  sends you waits for an answer. Glance no longer turns off Live Activities in
  **System Settings > Menu Bar**, and turns back on those it turned off before.

- Fixed the other person going silent on a call with AirPods in: Glance
  switched the AirPods to their headset mode for the call's waveform. It now
  listens only to the microphone the call uses, and the sound slider no longer
  turns down an app that's on a call.

- Fixed the ring of a shortcut run from the notch's menu never filling.

- Fixed files coming in over AirDrop never showing in the notch on macOS 27.3.
  They now show from when the file starts coming until it's in, with its ring
  and **Stop**. Opened, the notch names the file rather than the sender, as
  macOS 27.3 no longer tells other apps who sent it.

- Fixed quitting Glance sometimes leaving System Settings open, and macOS's own
  Live Activities hidden while Glance wasn't running. Glance now gives them
  back to macOS as it quits.

- Changed a ringing Clock alarm to come in as the iPhone's does in the Dynamic
  Island, as tall as the notch's alerts: Clock's own alarm clock in its orange,
  rocking as its bells shake, the time above the alarm's name, and **Snooze**
  and **Stop** as round buttons. Swiped away, it stays beside the camera.

- Changed opening, closing and switching, the player and the tray included, to
  one spring with a slight overshoot. What the notch shows grows straight into
  its open view and closes straight back. Opening beside a bubble, closing back
  into it, and another activity taking the notch fold to the camera first. After
  closing, the notch comes back a little taller and settles.

- Changed what opens to come in once the notch has grown, sharp in about a
  quarter of a second, and to go at once as it closes. Bubbles sit a little
  further from the notch.

- Changed a timer sharing the notch with another activity to keep its time
  beside its ring, as `3m` or `27s`, as the iPhone's Clock does.

- Changed the Timer, the Stopwatch and a ringing alarm to the iPhone's own
  type and round buttons: the Timer's large light digits and medium name, its
  done alert's large name, and Clock's buttons at the iPhone's size.

- Changed music beside the camera to sit where the iPhone puts it: the cover
  and the waveform at the iPhone's size and distance from each end, the cover
  rounded as the iPhone rounds it.

- Changed Focus changes to show as the iPhone and Apple's MacBook Pro do: the
  Focus's symbol and `On` or `Off` in its color, extending with its name when
  you hover over or click it. Do Not Disturb is purple, Work teal, and each of
  Apple's Focuses keeps its color.

- Changed opened activities to the iPhone's own sizes for their round buttons,
  pictures and words, their words standing just under the camera, and each
  only as wide as what stands beside the camera needs. A screen recording's
  time stands beside the camera, centered on its row.

- Changed a time beside the camera to slide the notch wider a moment before it
  gains a digit, such as 59:59 to 1:00:00, rather than running under the camera.

- Changed music recognition to show as the iPhone's Music Recognition does:
  Shazam's mark and a waveform of what it hears beside the camera, opening, when
  clicked or started from Glance, to the mark on a blue disc, `Listening…` and
  a blue **Cancel**. When no song is found it says `No song found.` with
  **Try Again** when opened, then goes by itself, as a canceled request does.

- Changed shortcuts started from Glance to show as the iPhone shows a shortcut
  running: its own icon beside the camera with a ring in its color that fills
  as Shortcuts reports the run's progress, the icon laid flat when opened, and a
  white check before the run closes by itself.

- Added every word of alarms, music recognition, shortcuts and Focus in all 34
  languages.

- Changed the notch's menu to keep to the core: **Hide**, **Recognize Music**
  and **Run Shortcut**, the last two only while their Live Activities are on or
  a shortcut run is going. The Live Activities list and the timer and stopwatch
  controls were removed: those are on the activities themselves.

- Restored the menu bar menu as Control Center draws its menus, with the
  `Glance` switch at the top. Recognize Music and Run Shortcut moved to the
  notch's menu.

- Changed `Haptic feedback` to the trackpad's alignment tap when something drops
  onto AirDrop or the notch turns between the player and the tray, and to its
  plain tap everywhere else.

- Fixed the `Work`, `Gaming` and `Mindfulness` Focus changes never showing, and
  Focus symbols missing beside the camera.

- Restored the original tool gestures, hover feedback, tray opening and closing,
  lyrics resizing and detached bubble motion. Tool switching remains available
  during animation; Live Activities keep their current transitions.

- Restored the player's direct closing animation back to compact music and its
  detached bubble, without the extra collapse and expansion.

- Restored the player's direct opening spring and the original spring when
  switching between the tray and player. Other activity animations stay the same.

- Shortened alarm panels while leaving room for wrapped status and errors.

- Fixed native music restoration waiting behind failed hiding, and stale
  hiding commands running after the display or preference changed.

- Fixed alarm discovery on the menu bar, missing state changes in compact
  activities, and shortcuts losing their menu controls when their display was
  turned off.
- Fixed recognition repeatedly offering retry when this build lacks service
  authorization.

- Added ringing Clock alarms, Focus announcements, music recognition and
  shortcuts started from Glance, with native controls and settings for each
  activity. Existing system activities stay available.
- Added isolated cases for pending actions, missing permissions, unavailable
  sources, failures and completed results.

- Fixed native activities being hidden while nothing showed them, and Glance
  not restoring settings it had changed.

- Changed Sound to match Glance's own menu in the menu bar: the same spacing,
  its rows lit 7 points in from every edge in the same color with the same
  corners, and the same lines between its groups. Its slider fills in the
  accent color, and the speakers at its ends are gray, as macOS draws them.
- Fixed closing Sound taking focus away from another Glance window.

- Changed Sound to open as a popover: in macOS's own glass with an arrow,
  its corners rounded round its rows' as Glance's menu's are, centered under
  its button with the arrow pointing at it, as soon as the button is pressed. The button stays lit while Sound is open, and Sound
  fades as it closes. It takes the keys for its own rows and slider while the
  app you're using stays in front. Holding the button, dragging onto an output
  and letting go chooses it. Pressing the button again closes Sound.
- Fixed the arrow of Sound standing broken on the corner of its box when the
  button is at the edge of the screen. It now runs on into the corner.
- Fixed opening and closing Sound taking the focus from the app in front, which
  made that app's window flash when the button was pressed again and again.

- Shortened opening and closing, keeping a small bounce only as the notch
  expands. Moving between the tray and player now keeps the notch open,
  including when the pointer remains over the wider tray.

- Fixed a later timer ringing behind an earlier failed repeat, which could
  leave the earlier timer's name above the later timer's controls.

- Fixed Repeat failing to find Clock's timer editor. Pending repeats now show
  their progress, and failed repeats stay available
  with a message so they can be retried or stopped.

- Fixed Repeat briefly showing a countdown when Clock hadn't restarted the
  timer. Repeat now checks Clock's running state, retries through its editor
  when needed, and keeps the timer's name.

- Fixed compact recording countdowns and elapsed times keeping an old
  VoiceOver label as their visible clocks advanced. Expanded recording
  descriptions now keep their elapsed times current too.

- Fixed VoiceOver repeating scrolling song titles and artist names.

- Fixed an open Hide menu applying to a replacement activity or a different
  display. Later queued announcements now stay in place.

- Fixed long recording destination names overlapping the button that opens
  the saved file.

- Fixed the call's Sound Output menu relying on the pointer position to open.
  It now opens from its button for mouse, keyboard and accessibility actions.

- Fixed the recording countdown being announced as a button even though it
  has no controls to open.

- Added isolated previews for unavailable call controls and lyric loading and
  error states.

- Fixed the Hide command naming a different activity from the one it hid,
  and fixed Hide Music only closing the expanded player.

- Fixed hidden player, lyrics and tray controls remaining available to
  VoiceOver behind another activity.
  Closed music exposes one action to open the player.

- Fixed test activity controls requesting Clock permission or answering real
  timer alerts. Test calls now connect after answering a dismissed ringing
  alert, and test recordings keep their controls available.
- Fixed Shuffle and Repeat in the made-up player and kept its commands from
  reaching a real playing app.

- Changed activity closing and switching, and opening beside another activity,
  to fold smoothly to the camera housing, then expand with a small bounce into
  the open or inline view.
  Only the expansion bounces. The contents and detached bubble follow the same
  motion. Hover and click feedback do not add a separate rebound.
  Returning to the inline activity has a much smaller rebound than opening.
  Hover keeps the compact footprint fixed.
  Releasing a held click or swipe during opening keeps the final size steady.
  Fixed a downward bulge and a detached activity stepping sideways at the start
  of the collapse.
  With `Haptic feedback` on, opening gives one tap, at the housing when it folds
  there first.
  Canceling before the housing prevents the tap; automatic updates stay silent.
  Removed an extra pulse and pause at the housing that made the movement stutter.
  This includes detached activities and announcements.
  New input replaces an unfinished transition, and routine time
  and progress updates keep their place. Reduce Motion skips the housing excursion.
  Controls become available as their content appears. Hover keeps its intended
  target during a fold, and detached activities return after leaving full screen.
  Releasing a hold early cancels its pending opening, including during a fold.
  Entering full screen folds directly to the housing without briefly widening.

- Added pressed feedback to timer, incoming-call and low-battery alert
  buttons. Dragging away cancels the click, and a new alert cannot inherit it.

- Fixed keyboard commands reaching controls in activities that were hidden
  behind the opened one. Unavailable controls no longer keep keyboard focus.

- Added calls, with incoming-call controls, elapsed time, a voice waveform,
  sound output selection and controls for supported calling apps.
  The caller's source app is reachable from the keyboard in each call layout;
  unavailable source links are omitted.
  Hovering and pressing the caller gives feedback without moving the name.
  The keyboard focus ring stays clear of caller text when there is no avatar.
- Added Clock timers and the stopwatch, with their time beside the camera
  and controls in the opened notch. A ringing timer stops after ten seconds
  unless the pointer is on it. Repeat keeps the warning visible when
  Accessibility permission is unavailable.
  A stopped stopwatch shows a pause mark inside its dimmed ring.
  Clock commands stop when an earlier step fails instead of continuing with
  the next action.
- Added AirDrop progress for incoming and accepted outgoing files, with a
  preview and a button to stop the transfer when cancellation is available.
  Completed transfers and those without a reachable control show progress alone.
  Incoming transfers keep their arrival order as progress changes.
  Switching to the next visible transfer uses the same housing transition;
  progress on the current transfer stays in place.
  Outgoing progress no longer claims success before macOS confirms delivery.
  With Reduce Motion, the progress ring updates without sweeping.
- Added screen recordings and Voice Memos, with elapsed time and a stop
  button. A saved screen recording opens from its preview and joins the tray.
  Hiding native Live Activities no longer disables screen recording's native
  indicator and Stop button. If Glance previously turned Screenshot off,
  it restores that setting; settings Glance did not change stay unchanged.
  Losing Accessibility access keeps the last known recording visible and
  explains the missing permission instead of claiming it finished.
  Saved previews explain missing files and failed opening, with retry when
  the file is still available.
  A new error gets time to be read, and an older preview cannot dismiss a
  more recent saved recording.
  A saved recording without a thumbnail shows a video symbol.
  With Reduce Motion, the saved preview appears at its final size while the
  saving indicator fades away.
  The Voice Memos Stop button dims and contracts while pressed, keeping its
  hit area fixed. Reduce Motion keeps the dimming without contraction.
- Changed a stopped screen recording to wait for as long as macOS's thumbnail
  of it stays in the corner of the screen, and to say `Recording Not Saved`
  when the thumbnail is dragged into an app or onto the Trash, or deleted,
  and no file is saved. Saved or not, the notch opens by itself to say so.
- Changed the notch's stop button for a screen recording to stop it as
  Command-Control-Escape does, so macOS shows its thumbnail in the corner, as
  with its own Stop button, rather than saving it straight away.
- Added screen sharing: while another app shares the screen, such as on a
  call, the notch shows macOS's blue symbol in place of its pill in the menu
  bar, which Glance covers with what's behind it. Opening it names the app
  over `Currently Sharing`, with its icon to switch to it. A capture that
  lasts only an instant doesn't show, and a share stays when swiped away.
- Fixed recording the screen with Shift-Command-5 also showing as screen
  sharing on macOS 27.3. It now shows only as a recording.
- Added charging and low-battery announcements on MacBooks. The low-battery
  alert includes a Low Power Mode button, using power control approved once
  in the welcome tour or in **Settings > General > Permissions**.
  Its instruction has stronger contrast, and compact accessory percentages
  stay at least 10 points tall.
  The Low Power Mode button explains pending and failed changes and permits
  retry without showing a mode that macOS has not enabled.
- Added connection and low-battery announcements for supported AirPods and
  Beats, showing their model turning beside a battery ring. Earbud charging
  cases have their own low-battery alert.
  Native device banners stay visible when the connected-device report is
  empty or does not match the device named by the banner.
  They also stay until the matching model and battery level are ready to show.
  Reduce Motion keeps the device still as it arrives, as well as afterward.
- Added two activities at once: the first stays beside the camera and the
  second appears in a bubble. Opening either shows its own controls, and
  another activity waits its turn.
  The notch's **Live Activities** menu opens any ongoing activity, including
  those waiting behind the first two, without changing their order.
  An announcement waiting behind an open page no longer blocks that menu or
  keyboard navigation between activities.
- Added swiping an activity away until it changes, and **Hide** in the notch's
  menu. Calls and recordings stay when swiped away.
- Added **Settings > Live Activities** to choose what appears, including
  `Hide native Live Activities` and the option to hide Clock's timer in the
  menu bar.
- Changed activities to share the notch's opening and closing motion. Reduce
  Motion uses fades. Clock digits change without rolling, timer rings update
  without sweeping, and the stopwatch's decorative hand stays still.
- Fixed a timer's digits turning from thin to bold, a call's time changing color
  and AirDrop's ring changing shape partway through the notch opening or
  closing. What shows beside the camera now goes at once as the notch opens and
  comes back out of a blur as it closes.
- Fixed the notch stopping for a moment about every second during a Discord
  call, which made opening and closing beside a bubble jump: the bubble showed
  up or was gone at once, rather than stretching out of the notch's end and
  back.

### Player

- Changed a new song's cover to turn in: the last cover turns over on its
  upright axis, as a card does, and the new one is on its back, clearing out of
  a blur and a brief light. The next song turns one way, and one gone back to
  from Glance turns the other. The title, artist and times change at once, and
  the waveform takes on the new cover's colors as it turns. A new song announced
  beside the closed notch still comes out with its cover and name. With Reduce
  Motion on, covers fade, as before.
- Changed an animated cover to keep playing as the song changes: it turns over
  while it plays, and an album shown before comes round already playing. A new
  album's animated cover still fades in once it's found.
- Changed the buttons beside the player's own to two shades of gray, with the
  star in one: hollow, and filled in once the song is saved.
- Added the star's swell and glow, as when a song is saved, when the song
  changes to one that's already a favorite in `Music` while the player shows.

- Fixed a music note showing between two songs when the new song's cover came
  after its title. The last cover now stays until the new one comes, for up to
  two seconds.

- Fixed the cover looking doubled as the player opened: the small cover beside
  the camera and the large one faded into each other as both grew. It now
  grows as one picture.

- Fixed the cover being thrown off its path as the player opened or closed with
  the pointer on it. It now lifts under the pointer only once it has landed.

- Fixed the light behind the player going out as the song changed, and the
  spotlight starting its way round the cover over. It now stays where it is
  while the new cover's colors blend into it.

- Fixed the progress bar moving in small jumps, twice a second. It now moves
  smoothly.

- Fixed Glance quitting by itself when you pressed a player button in the few
  seconds after it had lost what's playing on your Mac. It now finds it again.

- Fixed the progress bar sometimes jumping back and then forward again as a
  song was paused, or ahead and back as it was played again. It now stays
  where the song is.

- Changed the Sound button's speaker, with the laptop speakers chosen, to show
  what the volume slider in Sound is set to, whatever the Mac's own volume. Its
  three waves always show, and more of them light up the louder it is, as in the
  menu bar. It shows muted when the Mac is muted or turned all the way down.

- Fixed the volume slider in Sound taking too long to change `Music` or
  `Spotify`: each move waited behind Glance's other requests to the app.
  A fast drag could also leave `Music` short of where it ended, such as below
  full after a drag to the end. Glance now checks the app kept the last volume
  and sends it again if not.

- Fixed the cover beside the camera looking soft, and shimmering as the notch
  swelled under the pointer. It's now drawn at the size it shows.

- Fixed the closed player showing a disc for a moment before it folded when
  the app playing quit. It now folds at once when that app quits, keeping the
  cover to the end; a pause still waits a moment.

- Fixed the gap between the artist and the progress bar with
  `Cover on the side`, which was half the gap with `Cover on top`. The cover on
  the side is a little larger, so the controls still end level with its bottom
  edge.

- Fixed the explicit-content badge disappearing from long titles with
  Reduce Motion enabled.

- Added hover feedback and help labels to player buttons. Disabled buttons
  ignore hover and press feedback, and Reduce Motion keeps press feedback still.

- Fixed the detached music bubble keeping the previous cover when the next
  track had no artwork.

- Fixed player keyboard commands remaining active behind another activity or
  inside a preview. Only the visible, enabled player responds.

- Fixed unknown-length streams showing a misleading remaining time. Their
  timeline stays unavailable until the playing app supplies a duration.

- Rebuilt Sound as an independent dropdown with native glass, concentric rounded
  corners and no arrow. It opens at the click or below the button from the
  keyboard, with system opening and closing transitions and animated resizing.
  Newly connected outputs fade in and become clear as the list expands. The
  selected output follows the Mac's accent color and lightens while pressed.
  Its volume slider is white in dark appearance and uses the accent color in
  light appearance, with matching speaker heights
  and divider widths. Sound Settings stays compact, with the same highlight as
  the outputs. The slider stays visible but disabled while idle; calls show
  outputs alone.
- Changed the speaker button's waves to follow the current volume without
  shifting the speaker.
- Added Spotify DJ's current artwork and controls, including `Spotify DJ` in
  **Settings > Player**. Shuffle and repeat follow what Spotify makes
  available for the current audio.
- Fixed Shuffle and Repeat in the player turning back off at every press with
  `Spotify`. Each press now changes them in Spotify itself.
- Fixed Repeat in the player leaving `Spotify` on one song when turned off. It
  now steps through off, all and one as Spotify's own Repeat button does.
- Fixed `Spotify DJ`'s button in the player closing Spotify and opening it
  again. It now goes on to what the DJ says next and the songs that come with
  it, and Spotify stays as it is.
- Fixed next doing nothing while Spotify's DJ talks. By the button, a swipe or
  the keyboard, it now skips the DJ's words and goes on to the song.
- Fixed clicking the cover opening a stale source. It goes to the current
  browser tab, Spotify source or Music song where supported, with a visible
  hover and press response.
- Rebuilt the waveform with the cover's colors, settling into dots while
  paused. Fixed uneven readings and slow movement when playback resumes. The
  bars follow fresh audio in order, with independent rounded ends, and delayed
  readings no longer disturb the background's beat. Reduce Motion holds the
  bars still while playing and shows dots while paused.
- Fixed the waveform's bars standing taller than the menu bar's own waveform on
  the same song. Each bar now rises as high, and moves as smoothly, as the menu
  bar's does.
- Changed the background behind the player to three slowly turning copies of the
  cover, softly blurred and warped, that pulse with the whole of the music: the
  bass swells them and the treble deepens their colors. They keep moving while
  the music is paused, and a new cover fades in over the last. `Spotlight` moves
  in the cover's colors and holds still while paused, and the progress bar
  shares the background's colors.
- Changed paused covers to shrink and dim with the background. Player buttons
  use native symbol transitions as their state changes.
- Changed play, pause, back and forward to move as the buttons in macOS's own
  Now Playing activity do, as they're pressed and as the song plays and pauses.
- Fixed the cover's corners jumping as the player changed between `Cover on top`
  and `Cover on the side`. They now change along with the cover's size.
- Changed new installs to start with `Background` set to `None`,
  `Tint progress bar` off and `Show app icon on cover` on. Existing choices
  stay as they were. Removed `Fullscreen`, replacing it with `Tint`.
- Fixed what you change in a song's info in `Music`, such as its composer, not
  showing. Your library now comes first for a song's name, artist, album,
  composer, length, cover and lyrics, and Apple Music fills in what it leaves
  empty.
- Fixed background reads reopening Music or Spotify after they were quit,
  and improved Music favorites and volume control for other apps.
- Renamed `Replace glass` to `Tint`, as the cover's colors now tint the glass
  rather than take its place. The choice stays as it was.
- Fixed `Tint` putting solid black behind the cover's colors, which
  showed before the colors as the notch opened. The colors now tint the glass
  as it's set in **Settings > Appearance**: dark over black glass, see-through
  over clear glass, blurred over blurred glass, and fading from black with
  `Gradient glass`. They come in with the player as it opens.
- Fixed `Tint` leaving bare glass at the notch's ends while it changed
  between `Cover on top` and `Cover on the side`. The colors now reach the
  ends all the way, in the notch and in Settings' picture of it.
- Fixed `Tint` ending inside the glass as the notch widened for the tray,
  leaving bare glass at its ends. The colors now cover the glass as it widens
  and narrows back.
- Fixed `Tint` showing a hard edge inside the notch as it opened, where the
  colors ended. They now reach the notch's edges all the way.
- Fixed a Focus, the battery or a device that changed again while the notch
  showed it waiting to show again afterward, as when a Focus was turned on and
  off quickly. What shows now changes in place.
- Changed the app's icon on the cover to grow and shrink with the cover,
  keeping the same size beside it in every layout: larger with
  `Cover on the side`, smaller with `Cover on top`.
- Fixed Glance keeping the processor busy for as long as the player showed a
  song playing or Settings was open, even behind other windows. What moves in
  them looks the same.
- Fixed Glance reading the menu bar every second, all day, for alarms,
  recordings and macOS's own Live Activities. It now reads it when something
  there changes, and uses much less power while nothing is going on.
- Fixed Glance holding on to Settings' and the welcome tour's pictures after
  their windows were closed.
- Fixed Settings' pictures of the desktop showing the old wallpaper after it was
  changed, until Glance was opened again.
- Fixed the player flashing pale for a moment as the notch turned from it to the
  tray.

### Lyrics

- Changed the lyrics of a song in `Music` to be asked for as it starts: Glance
  has `Music` fetch them, whether or not its own lyrics are open.
- Changed the lyrics of songs playing in `Music` or `Spotify` to the app's own:
  the same lines, timed the same, with pauses in the singing where the app
  shows them, read from what the app keeps on your Mac, so nothing is sent for
  them. A song the app has no lyrics for, such as one played offline whose
  lyrics it never fetched, shows `No Lyrics Available`.
- Added word-by-word lyrics for songs in `Music` that time each word: the words
  light as they're sung, sweeping across each word, and lift a little. Lines
  change when `Music` changes them, the next coming a moment before it's sung
  once the line before it has nearly finished.
- Added a side for each singer, for songs in `Music` that say who sings each
  line: when another singer takes over, the lines go to the other side.
- Added background vocals in a smaller row of their own, for songs in `Music`
  that time each word. They sit below their line, or above it when they start
  first.
- Added a swell and a glow to short words held for more than a second. Each
  letter grows and settles back by itself, and the word glows until it ends.
- Added scrolling through the lyrics with the pointer on their side of the open
  notch, which stays open. Every line is sharp while you scroll, and timed
  lyrics go back to the line being sung after three seconds left alone.
- Added lines sung at the same time showing together, each lighting as it's
  sung.
- Changed lyrics to slightly larger type.
- Changed lyrics to keep closer time with the song, reading where the player is
  more precisely and as soon as the notch opens.
- Changed the player to `Cover on top` while the lyrics show, whatever `Layout`
  is set to.
- Changed lyrics to keep their colors while the song is paused. A word being
  sung finishes lighting, and nothing new starts.
- Fixed long lines being cut off at the bottom of the notch, most often with
  background vocals under them or with another line sung at the same time. They
  now use all the height there is and, if that isn't enough, shrink as they come
  in, going back to their size as they leave. The very longest are set in longer
  rows instead, across the full width, so their words stay larger.
- Fixed lines giving way to the next before their last word had lit all the way.
- Fixed lyrics you write yourself in `Music` not showing for a song from Apple
  Music. They now come first, as they do in `Music`, whether the song is
  downloaded or in iCloud.
- Fixed songs in `Spotify` showing no lyrics until Glance was allowed to control
  it. They now show without that permission.
- Fixed songs in `Spotify` without lyrics taking six seconds to show that none
  are available. It now shows in about a second and a half, once `Spotify`
  knows the song has none.
- Fixed lyrics that `Music` or `Spotify` fetched late never showing once the
  notch had shown that none were available. They now show as soon as the app
  has them, until the song changes.
- Fixed lyrics without times scrolling a little each time the notch opened.
- Fixed lyrics jumping to the next line in an eighth of a second. The lines now
  glide over about half a second, each below the line that was sung setting
  off a moment after the one above it, and the line being sung grows a touch as
  it lights.
- Changed the dots in a pause in the singing to breathe together, light one by
  one through the pause, swell before the singing starts again, then shrink and
  fade as the next line comes.
- Changed a pause in the singing, for players other than `Music`, to a line of
  its own with a note, in place among the lines and lit while the singing
  waits, without breathing.
- Changed sung lines to stay above the current line, softly blurred as they
  scroll away, with spacing that follows the type. Reduce Motion uses fades.
- Changed lyrics to load as each song starts, with shorter waits and retries
  when the service is unavailable. Pausing keeps the current line in place.
- Added keyboard navigation between lyric lines and Space or Return to play
  from the selected line.
- Changed the end of a song's lyrics to show only who wrote it, without naming
  where the lyrics and credits came from.
- Fixed lyrics showing nothing at the start of a song. The wait before the
  first line now shows from 0:00, and with no wait, the first line is sharp
  until it's sung.
- Fixed the lyrics staying behind as the notch turned to the tray, with the
  player going right, toward the tray. The player and its lyrics now slide
  away together, under the camera.

### Opening and displays

- Fixed Glance quitting as the Mac woke after its battery had run out.
- Added actions for the Shortcuts app: `Open Player`, `Open Tray`, and
  `Keep in Tray`, which keeps the files it's given.
- Fixed the notch fading away under the lock screen while its unseen sides
  still shrank the pointer. As the screen locks, the notch now folds into the
  camera housing, above the lock screen, where it still swells under the
  pointer and shrinks it, but a click opens nothing. On a display without a
  camera, it goes up out of sight. Unlocked, it comes back as it was.
- Fixed the notch on a display without a camera going up out of sight as the
  screen locked, fading as it went. It now folds to rest and stays in sight
  above the lock screen, as on the MacBook.
- Fixed the volume and the brightness not showing in the notch on the lock
  screen. Pressed while the screen is locked, they now come out of the notch at
  rest as they do unlocked, and it folds back as they go.

- Changed the notch to no longer open with a swipe of two fingers, or as a
  finger drags it down, nor stretch down after them. Swiping the other way still
  closes it, or swipes its live activity away.

- Fixed `Haptic feedback` giving no tap as the pointer came onto the notch. It
  now taps once as the notch or its bubble swells under the pointer, whether
  hovering opens it or not.

- Fixed a device, its case or a Focus extending under the pointer with
  **Open with** set to `Click`. Every live activity now follows the setting:
  with `Click`, the pointer only swells the notch.

- Changed what the closed notch shows to stay where it is as the notch swells
  and leans toward the pointer: only the black follows it, and the cover and
  the waveform hold still.
- Fixed the cover, the waveform and a bubble's symbol shaking by a hair as the
  pointer moved along the notch.
- Fixed the notch sliding away with the desktop while moving to another one, or
  to a full-screen app, and coming back with the next. It stays at the top of
  the screen.
- Fixed the notch sliding away with the desktop again on a display where a
  full-screen app had hidden it.
- Fixed Glance quitting at times as you unplug a monitor.

- Fixed a click on the notch opening the player while the song was paused and
  no longer showed in the notch. It now opens the tray, with the player a swipe
  away, or the player with the tray off.

- Fixed a click on the notch opening nothing, and a click elsewhere no longer
  closing it, after Sound was pressed again while it was still fading out.
  It lasted until Glance quit.

- Fixed a click just beside the open notch leaving it open. A click anywhere
  but the notch, or the bubble beside it, now closes it.

- Changed a new install to open the notch with a click. Opened with a click,
  the notch stays open with the pointer away, until you click outside it, press
  Escape (with `Accessibility` allowed) or swipe it closed; opened by hovering,
  it closes as the pointer leaves. Hover is still a choice in **Settings >
  Behavior > Open with**, and an install that never changed it keeps `Hover or
  click`.
- Changed the closed notch and its bubble to swell a little under the pointer
  and lean toward it, the nearer end reaching out. Pressing gives back the
  width before it opens. Nothing happens any more as the pointer only comes
  near.
- Added the pointer shrinking into the closed notch the moment it touches it,
  as the notch swells, and growing back out of the notch's edge the moment it
  leaves, faster the less it had shrunk. It's the arrow as it shows on your
  screen, at the pointer size set in
  **System Settings > Accessibility > Display**. The part of it on the notch is
  hidden under it, so moved fast it slides under the notch as it shrinks, and
  it's gone at once when flung up against the top of the screen under the
  notch. The notch no longer swells before the pointer touches it.
- Fixed the pointer shrinking as Glance came on, while the notch was still
  sliding in and couldn't be seen. It now shrinks into the notch where it's
  drawn, as it slides in and widens.
- Added a soft shadow under the open notch, and a slight blur to what's behind
  its edge, around the top corners too, which fades out with the shadow. Right
  at the edge, what's behind also bends, drawn in as if through thick glass. The
  cards of the welcome tour and the installer have the same.
- Added touch on supported MacBook displays and Sidecar: tap to open, drag to
  open or close, swipe to change songs or move through the tray, and touch
  and hold for menus.
- Changed gestures to stretch the notch with the movement and settle into
  place when released. **Settings > Behavior > Gestures** controls them.
- Changed opening, closing and page changes to share one motion and consistent
  corners. Reduce Motion removes bounce, blur and extra movement.
- Changed every display to use the notch style, with a separate switch for
  each external display. The Dynamic Island display style was removed.
- Changed `Hide in full screen` to fold back to the camera on a notched
  display and hide with the menu bar on other displays. New external displays
  start with it enabled; existing choices are preserved.
- Fixed the notch showing over an app going full screen on a display without
  a camera, as macOS slid to it, and only then going. It now goes at once, as
  the menu bar does, before the app comes into view.
- Changed quitting or turning Glance off to close the notch before it leaves.
- Changed swipes and scrolling between the player and the tray, and those that
  change songs, to go the way your Mac scrolls, natural or not, with a
  trackpad or a mouse. Three fingers go as `Natural scrolling` is set for the
  trackpad.
- Changed sideways swipes on the open notch to go along one row of pages: the
  live activity you opened, then the player, then the tray. However many are
  going on, the player is always one swipe away, and a swipe the other way goes
  back to the one you opened. Two fingers sideways
  no longer change the song behind a live activity's own view, and the pages
  turn with the tray off too.
- Changed the notch to open no player while nothing plays: with no song and no
  live activity, it opens to the tray, or stays closed with the tray off.
- Fixed the notch doing nothing under the pointer or a click with no song, no
  live activity and the tray off. It now swells and leans toward the pointer
  and gives under a click, as it always does, without opening.
- Fixed three fingers, and Shift with a scroll, going the wrong way along the
  open notch's pages, so that on a call the tray seemed to come first from the
  left. They now go the way the tray's own row scrolls: the call's view on the
  left, the player next and the tray on the right.
- Changed three fingers on the notch to work without `Accessibility`, or any
  other permission: neither the welcome tour nor Settings asks for it any more.
- Changed three fingers on the notch to be left to macOS, should an update of it
  keep Glance from having them, so the desktops never slide along with the
  notch's pages. Two fingers, clicks and shortcuts work as before.
- Fixed three fingers on the notch doing nothing, or sliding the desktops, with
  your hand at the side of the trackpad, where the fingers lie one under the
  other.
- Fixed the notch letting what's behind it through as it opened and closed, with
  `Liquid Glass` all the way to black. It's now black from the start.

### Tray

- Changed **Clear** in **Settings > Tray** to a red button, as it removes
  everything in the tray, and dropped the ellipsis from its name.
- Added `When dragged out` in **Settings > Tray**, to keep an item or remove
  it after another app takes it.
- Fixed the tray's row stopping dead as two fingers lifted off the trackpad,
  instead of gliding on and slowing to a stop.
- Fixed the tray's row stopping under your fingers as one more touched the
  trackpad, and not moving at all when you slid slowly or started a little up
  or down. A slow swipe now closes the notch or changes songs too.
- Changed three fingers going toward the tray's end, where there's no page to
  go on to, to scroll its row as two do.
- Fixed `Keep in Tray` showing as chosen as soon as something was dragged onto
  the notch, and staying so after the drag left it. `Keep in Tray` and
  `AirDrop` now light up only while the drag is over them.
- Added saved screen recordings alongside screenshots.
- Added screen recordings to the tray as soon as they stop, while
  `Keep screenshots and screen recordings` is on: the notch says
  `Recording Saved to Tray` without waiting for macOS, which still saves its
  own copy where it saves recordings.
- Changed the tray's height, glass and text contrast to follow its contents
  and appearance settings. Scrolling past its end with Shift returns to the
  player.
- Changed the tray's items to the sizes Finder's icon view has at first: larger
  icons and names, four items across before the row goes on. A picture or a
  document shows its contents with Finder's own edge, corners and shadow. A
  selected item has Finder's gray square behind its icon, and its name on your
  accent color, line by line.
- Changed the rest of the tray's items to Finder's look too: copied text is the
  page a text file of it would be, a link is a web page's file, several files
  kept together are stacked as on the desktop, and aliases, files with their own
  icon and files of an unknown kind look as they do in Finder. Files go by the
  name Finder shows, without an extension it hides, and each of a group's files
  is dragged out as itself.
- Changed links in the tray to no longer fetch their site's icon, so the tray
  needs no internet.
- Changed the ends of a tray with more than fits to fade out softly.
- Changed the empty tray to a few files, as macOS draws them, beside
  `Drop Files Here` in white and what else shows up there in gray, in the middle
  of the notch.
- Fixed the empty tray cutting off the message about allowing Glance to paste
  from other apps.
- Fixed the notch closing as soon as Siri was asked something in the
  **Ask Siri** field of an item's menu, before Siri could see the tray. It now
  stays open while Siri's panel is up, and Siri can read what's in it.
- Fixed items scrolled out of sight past the tray's edges still taking clicks
  and drags from beside the notch. An item cut off at an edge now answers only
  where it shows.
- Clarified clipboard privacy: Glance skips copies marked private and copies
  from known password managers.

### Settings

- Rebuilt the welcome tour as lessons at the notch itself: a card under it says
  what to do, and the tour goes on once you've done it, whether with a swipe, a
  click or a shortcut. It asks for each permission where it's first of use, and
  says why. New are a page to choose between the notch and the menu bar for Live
  Activities, and one that asks for the folder screenshots are saved in, so they
  reach the tray.
- Changed the welcome to fold into a drop that flies into the notch and
  splashes, and each lesson's card to pour out of it and back.
- Added trying Live Activities in the welcome tour: they open, their buttons
  work on what the tour made up, and from macOS 27.3 **Use menu bar** has macOS
  itself show them. The song shows in macOS's own player, its waveform moving
  without a sound, and in the menu bar all the others look and move just as
  macOS's own do, and open to the same cards, even once a macOS update changes
  those. A call and a voice memo have macOS's camera or microphone sign there,
  as a real one has. A call's card turns the camera on, and **…** opens the same
  menu there. Clicking a symbol on the tour's card shows that one and keeps it
  there, in the notch or the menu bar, until you click it again. One you stop or
  close comes back two seconds later. Your own stay hidden on every display
  until the tour is over, but for what rings.
- Added an arrow to the welcome tour's cards that goes back a step.
- Fixed the corners and the outline that showed, and the jumps, as the welcome
  and the tour's cards flowed into the notch and out of it.
- Fixed the welcome tour sliding away with the desktop as you go to another: it
  stays where it is on the display, as the notch does.
- Fixed the welcome freezing on its way into the notch as you go to another
  desktop meanwhile.
- Changed the welcome tour's swipes to count with the pointer anywhere on the
  display, not only over the notch.
- Changed the welcome tour's buttons to say **Allow** where macOS asks next, with
  a wheel beside it until you answer, and macOS's questions to show on the
  display the tour is on.
- Changed the welcome tour to need each permission it asks for: if you turn one
  down, **Allow** asks again. **Skip** goes past one step at a time, but not past
  a permission.
- Added power control to what the welcome tour asks for on a MacBook, so the low
  battery's button can turn on Low Power Mode. **Allow** opens
  **System Settings > General > Login Items & Extensions**, which closes by
  itself once Glance is turned on there, also when it's opened from
  **Settings > General > Permissions**.
- Changed the tick after a step of the welcome tour to show for a second,
  whatever the step.
- Changed the order of the welcome tour: the player comes first, then the tray,
  Live Activities and the battery, and finding the photo you dropped comes right
  after dropping it.
- Changed the pictures on the welcome tour's cards to go on as one scene: the
  notch stays in sight, and the pointer, the fingers and the keys come and go
  round it, where each picture started over before.
- Changed the waveforms in the welcome tour to look and move as the notch's own
  does with a song, so they never stop to start over.
- Fixed the pills the welcome tour shows in the menu bar lighting up wider than
  they are as you press them.
- Fixed the welcome tour cutting from one step to the next instead of fading.
- Added moving Glance to Applications by itself: opened from anywhere else, it
  offers to at the notch, where you drag its icon up to **Applications**.
- Changed releases from a disk image to a zip.
- Changed the player's controls in **Settings > Player** to a row each on the
  page: drag one to a side of the player in the picture, or click it to add or
  remove it. **Restore Defaults** brings back the first two.
- Changed the picture at the top of **Settings > Appearance**, **Player** and
  **Tray** to show what the setting under the pointer does.
- Added the folder screenshots are saved in to
  **Settings > General > Permissions** and **Settings > Tray**, as Glance has to
  see it to keep them.
- Changed the name of the `Opening` page to `Behavior`.
- Changed **Settings > General > About** to be laid out as macOS's own About:
  a larger icon over Glance's name and version, then when it was built and
  from where, its date written out, in a build made from source. Added the
  copyright at the end.
- Changed Settings to remember the last page and keep visited pages ready.
  Added **View** menu navigation and **Help > Glance Help**.
- Added interactive previews for Live Activities, the tray and new audio.
  The shared preview keeps its state as pages, displays and appearance change.
  The layout and background pictures in **Settings > Player** play along while
  the page shows, each in its own layout or background, and a new layout
  reshapes them as it reshapes the preview. The welcome tour's stay still.
- Changed permission review to grouped forms with visible actions and status.
  Confirmed Music and Spotify permission stays remembered while those apps
  are closed, and power control can be removed without changing its mode.
- Updated display controls, appearance sliders, app lists and search, and
  renamed the Music page to Player.
- Changed the `Liquid Glass` slider to run from black on the left to clear
  glass on the right. A look already chosen stays as it was.
- Added `Gradient glass` to **Settings > Appearance**: glass that is black at
  the top and turns evenly to glass toward the bottom, with its own darkness
  and blur, which the `Liquid Glass` and `Blur` sliders show while it's on.
  Set to the same darkness and blur with it off, the glass looks as close to
  it as glass without the gradient can. Moving either slider turns it off, and
  turning it off brings back the look set before. Turning it on or off, the
  glass turns smoothly from one look to the other, its edge along with its
  darkness and blur, and the sliders move with it. The notch stays black at
  the top on the way.
- Removed `Match system Liquid Glass` and `Use artwork colors` from
  **Settings > Appearance**. The notch always keeps its own glass, and the
  player always takes the cover's colors.
- Added each gesture under `Gestures` in **Settings > Behavior**, with what it
  does and how it's made. With the pointer over one, the picture at the top of
  the page makes it on a notch with your notch's look: changing songs slides
  to the songs before and after the welcome tour's song on its album, even
  offline, without changing what plays, and going between tools turns to a
  made-up tray the way your Mac scrolls.
- Added the picture at the top of **Settings > Live Activities** showing only
  the kind the pointer is over, with `Custom` chosen.
- Fixed **Settings > Behavior** stuttering while the pointer moved over the
  picture at its top.
- Fixed the gestures' picture in **Settings > Behavior** stalling as the
  pointer went from one gesture to the next, and coming in without its cover
  or with the song changing partway. It's ready as the page opens, and every
  gesture plays on the welcome tour's song.
- Changed new installs to start with your Mac's own settings:
  `Haptic feedback` as **Force Click and haptic feedback** is set in
  **System Settings > Trackpad**, and `Animated cover` off while
  **Reduce motion** is on. Updates keep every setting as it was.
- Added bringing every setting from an earlier version or beta onto what this
  version has, once, the first time it opens: a setting that's gone is cleared
  away, a choice that's gone becomes the one that replaced it, so `Fullscreen`
  becomes `Tint`, and a value Glance can't read goes back to its
  default. Every choice Glance still has stays as it was.
- Changed `Rebuild` in the menu bar to bring in what's new on Glance's branch
  on GitHub before it builds. It stops with the reason if this copy can't
  simply move forward to it.
- Changed `Rebuild` in the menu bar to take seconds after a small change, not a
  minute and a half, by building again only what changed.
- Changed `Rebuild` in the menu bar to start Glance over, with the welcome tour.
  Its settings, caches and permissions are erased, and the tray goes to the
  Trash.
- Fixed `Rebuild` leaving some permissions allowed, so the welcome tour didn't
  ask for them.
- Changed the Live Activities page's icon in the sidebar to macOS's own Live
  Activities icon, a clock on blue.
- Added Glance's icon in the menu bar turning your accent color while a new
  version waits, with `Check for Updates…` reading `Update…`, with a dot in
  the menu bar menu, and a red badge on `Software Update` in
  **Settings > General**, until it's installed.
- Changed **Settings > General** to start with its icon and what's in it, then
  a row for each page inside it, `About`, `Software Update` and `Permissions`,
  which opens in the same place, with **Back** returning to General.
- Added `Software Update` in **Settings > General**, where updates are found,
  downloaded and installed in place of a separate window: the new version with
  its size, what's new and **Update Now**, a bar while it downloads with
  **Cancel**, and `Update automatically` under it. It looks again each time it
  opens, and `Check for Updates…` in the menu bar menu opens it.
- Changed `Permissions` in **Settings > General** to a page with a switch for
  each permission, on while it's allowed: turning one on asks for it, and
  turning it off takes it back. `Open at login` moved there.
- Fixed `Control Spotify` staying off in **Settings > General > Permissions**
  and in the welcome tour while Spotify was open, even when it was allowed, and
  turning it on doing nothing.
- Fixed Spotify coming forward as macOS asks whether Glance may control it, and
  the question showing on Spotify's display. Spotify now stays where it is. If
  it wasn't open, it opens with no window until you click it in the Dock, even
  when you had left it in full screen.
- Fixed **Allow** for `Spotify` or `Music` sometimes opening the app and then
  the `Automation` list of **System Settings** in place of macOS's question,
  which took a second click. Glance now asks again until the app, still opening,
  can answer, and the list stays closed meanwhile.
- Fixed nothing opening as Glance asked for `Accessibility` on macOS 27.4, which
  no longer shows a question for it. **System Settings** opens where Glance can
  be allowed, and closes by itself once done.
- Fixed `Repeat` in the player asking for `Accessibility` with nothing showing
  on macOS 27.4, for a `Spotify` that needs it. The list to allow Glance in now
  opens.
- Fixed Glance staying closed after **Quit & Reopen**, which macOS offers as
  `Screen Recording` is allowed, when System Settings was closed straight after.
  Glance now opens again by itself.
- Fixed the Sound icon in the picture of the menu bar in Settings following the
  playing app's volume. It now follows the Mac's own, as the real one does.
- Fixed the pictures for `Cover on the side` and for each `Background` in
  **Settings > Player** showing a dark bar down their left side while the
  cover was on the side.
- Fixed the layout and background pictures in **Settings > Player** and the
  welcome tour leaving room for a second line under names that fit on one.
- Changed the description at the top of **Settings > Player** to say the
  player controls what's playing in almost any app, from songs and podcasts to
  a video in your browser.

### Accessibility and languages

- Added all 36 languages supported by macOS, with local digits and mirrored
  layouts in Arabic and Hebrew. Playback progress stays left to right.
- Added keyboard navigation to player controls, Live Activities and the menu
  bar menu, with visible focus and selected-state announcements.
- Improved VoiceOver labels, permission and slider access, disabled states
  and the visibility of text over light covers and glass. Decorative
  pictures and hidden pages no longer expose playback actions.
- Fixed VoiceOver stopping on unnamed pictures in the open notch, such as the
  cover, and on the playing app's icon, which does what the cover does. The
  cover now comes first, named as its tooltip is, the song's title and artist
  read as text, and the progress bar reads as a slider with the time.
- Extended Reduce Motion throughout the notch, settings and welcome tour,
  and kept artwork colors readable with Increase Contrast.
- Added a layered app icon for macOS appearance styles: a square glass frame
  whose corners are shaped like those of macOS's own icons, with a notch at its
  top and a panel inside it that goes from dark at the top to light at the
  bottom. The gap around the panel is as wide as the frame. The welcome tour,
  About window and menu bar use the same logo without its tile.

<br>

## Release 0.2.0

`Released: 16 October 2026`

### Tray

- Added the tray: files dropped on the notch, and what you copy, newest first.
- Added clipboard history, kept for 30 minutes, 8 hours or 7 days, never
  keeping passwords.
- Added screenshots to the tray, as soon as each is saved.
- Added AirDrop beside the tray while something's dragged onto the notch.
- Added link previews to the tray, with each site's icon, fetched from the
  site's home page rather than the link itself.
- Added selecting items as Finder does: a click, ⌘-click for more, and
  Shift-click for a run.
- Added Quick Look and Share, with AirDrop in it, to each item's menu in the
  tray.
- Added the tray fitting its items on the player's padding, growing wider with
  what's in it from three items up to six with the next one peeking in, then
  scrolling, with two fingers or a mouse's wheel.
- Added a page of its first words for copied text, and where a link goes under
  its site's name, so no two items look alike.
- Added ⌘Z to bring back what was removed from the tray, for a minute.
- Added holding what's copied while the pointer is on the tray, so the row never
  moves under it.
- Added Keep to an item's menu, so a copy or screenshot stays until removed,
  marked with a pin.
- Added Open With to an item's menu, listing the apps that open it.
- Added Paste and Match Style to an item's menu, with Option held, to paste
  text without its style.
- Added typing an item's name to select it, as in Finder.
- Added a list in Settings of apps whose copies the tray never keeps.
- Added Glance Tray to the Services menu, in Finder and every other app.
- Added Glance Tray to the Share menu, for pictures, links, text and
  files from Safari, Photos, Finder and every other app that shares.
- Added a Tray page to Settings, and a step for the tray to the welcome tour.

### Opening

- Added ⌥⇧1 to open and close the player from any app, ahead of the app's
  own shortcuts.
- Added ⌥⇧2 to open and close the tray the same way.
- Added three fingers on the open notch, or Shift and a scroll, to switch
  between the player and the tray, either way round.
- Added opening the tray when something is dragged near the notch and held
  there a moment.
- Added keyboard shortcut settings in **Settings > Opening** to change them.
- Added the keyboard to the notch opened with a shortcut, or after a click in
  the tray: Escape, the arrows, Space and Return, and ⌘C, ⌘A, ⌘Delete and ⌘Z
  on the tray.

### Accessibility

- Made the notch opaque while Increase Contrast is on, with the player on
  plain black.
- Made covers and their colors hold still, and long titles stop scrolling,
  while Reduce Motion is on.
- Added names for VoiceOver and Voice Control to the player's buttons and
  progress bar, and actions to the tray's items.
- Dimmed clear glass by a third, so the player's times and buttons read over
  light windows.
- Made a new song's name, in the cover's color, light enough to read on the
  black notch.
- Dimmed the glass further on the tray, so the items' names read over light
  windows.
- Made the tray's items fade in and out, and the player and the tray swap with
  a fade, while Reduce Motion is on.

### Additional

- Added Undo, Redo, Delete, Zoom, Bring All to Front and Services to the menu
  bar, and moved Close to a File menu.
- Added two scenes to the welcome tour's pictures: the player turning between
  its two layouts until you choose one, and a photo dragged to the notch and
  dropped in the tray.

<br>

## Release 0.1.0

`Released: 11 October 2026`

### Player

- Added Now Playing in the notch, with customizable controls.
- Added two layouts, `Cover on top` and `Cover on the side`, and four
  backgrounds behind the player: `Replace glass`, `Fullscreen`, `Spotlight`, and
  `None`.
- Added Liquid Glass with adjustable darkness and blur, or the style set in
  System Settings, tinted by the cover or by the Mac's accent color.
- Added animated album covers from Apple Music, for songs playing in any app.

### Live Activities

- Added the cover and a waveform around the closed notch while something plays.
- Added a short announcement when something starts playing.

### Lyrics

- Added timed lyrics from LRCLIB beside the player.

### Opening

- Added opening by hover, click, or either, each with an optional delay.
- Added two-finger swipes to open and close the notch and to change songs.
- Added an optional haptic tap when the notch opens.

### Displays

- Added a notch or a Dynamic Island on displays without one.
- Added settings for where the notch shows, and for hiding it in full screen.
- Made the notch stay over the camera while swiping between desktops and
  full-screen apps.

### Additional

- Added a Settings window.
- Added a welcome tour on first launch.
- Added `Check for Updates…` and automatic updates from Glance's GitHub
  releases, through Sparkle.
