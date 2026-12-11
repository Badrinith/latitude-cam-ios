# Latitude 2: UX alternates for the viewfinder, the film menu and the controls

Date: 2026-12-11
Status: proposal for the design pass. Nothing here is built. No Swift was changed.
Board: `design/latitude-2-alternates.html` (15 phone frames at 440 × 956 pt, drawn to scale)
Read first: `docs/superpowers/specs/2026-11-29-latitude-2-design.md` §12 and §14, `docs/research/2026-11-07-device-layouts.md`, `2026-11-07-camera-app-ui-landscape.md`, `2026-11-29-pro-camera-apps.md`, and the code as it stood this morning: `CameraLayout.swift`, `CameraScreen.swift`, `LensPicker.swift`, `FilmSheet.swift`, `MeterView.swift`, `DialView.swift`, `Keycap.swift`, `CameraControlButton.swift`.

All coordinates are for an iPhone 18 Pro Max upright: 440 × 956 pt, safe top 62, home bar 34 (nothing touchable below y 922). y grows downward.

Marks: **[fact]** read from the code or the spec. **[model]** my assumption, to be checked on a phone. **[owner]** needs the owner's decision because it changes agreed behaviour.

---

## 1. Principles

1. **Eyes up, thumbs down.** On a 6.9-inch phone the top third can be read but not reached. Put what is read there (status) and what is touched in the bottom third. A control at the top needs a second hand or a shifted grip, and a shifted grip at the moment of exposure is camera shake.
2. **Thumb zones are arcs about the thumb's pivot, not rows.** Model **[model]**: the right thumb pivots about 106 pt above the bottom edge, just outside the right edge (474, 850). Easy reach is 120 to 300 pt from it, stretch to 390, and inside 120 is cramped (the thumb has to fold). The release and the control turned most belong in the easy band. Rare and destructive controls belong outside it, which also protects them from accidents.
3. **Lanes: no control grows into space another control owns.** The screen is cut into bands. Each band belongs to one control family. A control may change inside its band and nowhere else. A sheet covers whole bands, never part of one. This makes a clash like the lens wheel over the dial impossible, rather than fixed for one screen size.
4. **Glanceable means one place per fact.** Each value is shown once, where the eye already is when it matters: exposure values on the keys that set them, the film beside the frame count, lost highlights at the meter's foot. A value shown twice has to be kept in step twice and read twice.
5. **Fewer modes, and every mode visible.** A mode error is doing the right gesture in the wrong mode. The screen has four modes today: the lit key, Pro on or off, the film under a swipe, and auto or held. Prefer a mode that lasts only while a finger is down (press and slide). Where a mode must last, show it at the point of action and at the point of reading.
6. **Haptics describe the mechanism, not the event.** A tick is a stop, a firmer tick is a full stop, a wall is the end, a bump is a lock, a snap is the shutter. The same grammar on every control, so a new control needs no learning. All of it comes from model events through `MechanismHaptics` **[fact]**.
7. **The Camera Control is a second dial, and its screen space is not ours.** Its slide should always turn whatever the on-screen dial would turn. The system draws its overlay on the screen beside the button, on the right edge about 208 to 311 pt above the bottom (y 645 to 748) **[model, from the hands-on measurement in the device-layouts research; iPhone 18 Pro Max assumed equal]**. Nothing that is read while the button is in use may sit there.
8. **VoiceOver uses the same model with the modes removed.** Every key is an adjustable element with a name and a value. Swiping up or down on a key changes that key, with no need to light it first.
9. **Left hand: mirror position, never order.** A hand setting exists **[fact]**. It should swap which side things are on. It must not reverse a scale, the key order or the lens order, because those are learnt as sequences.
10. **The picture is the product.** It is never cropped, stretched or covered by anything touchable **[fact, owner's rule]**. The one renderer is the app's promise, so any menu that changes the look should leave the live picture in view and let it be the preview.

## 2. The current screen: critique

What is there **[fact]**: a top row at y 62 to 114 (settings, the film and status key, Pro), reset under Pro on the picture's corner, the picture at y 118 to 705, the meter 34 pt wide on its left edge, the film rail and the readout on its foot, a row at y 709 to 761 with the last frame at the left and the lens wheel at the right, and a 205 pt half dial centred on the bottom edge with five 58 × 44 keys on a 131 pt circle and a 66 pt release 68 pt above the edge. Every tool key is 52 pt.

What works, and should be kept:

- One dial and five keys. It matches the Camera Control one to one, and it is the app's character.
- The meter. No other app plots the scene against the film's latitude. The colour is never the only signal (hatch, dashed limit) **[fact]**.
- Keys that click as the finger lands, walls at the ends of a ladder, AUTO shown on the key when the phone refuses.
- The film sheet's fit bars, and its swatches developed from the live scene.

What does not:

| # | Finding | Why it matters |
|---|---|---|
| 1 | **The top row is out of one-handed reach.** Settings, film and Pro are 760 pt or more from the thumb's pivot. | Film has a second home on the rail. Pro does not, and Pro is the switch that shows and hides the dial, so the mode switch is as far as possible from the thing it switches. |
| 2 | **The lens wheel opens into the dial.** 176 × 60 pt, growing leftward from x 428 at y 705 to 765. The ring's rim crosses that band from x 157 to 283, and its touch collar reaches 12 pt further. | Known, and being fixed. The cause is structural: a control that grows into unowned space. Principle 3. |
| 3 | **The lens key sits in the Camera Control's overlay zone** (x 376 to 428, y 709 to 761). | With Pro off the button's slide is the zoom **[fact]**, so the overlay and the lens key show the same thing in the same place. Apple's guidance is to keep that area clear and not to duplicate the overlay. |
| 4 | **The release is 68 pt above the bottom edge and 66 pt wide.** The outer keys' feet are at y 921. | The thumb has to curl under the phone's balance point. Apple's own release sits about 120 pt up. The release is also smaller than a tool key looks, since all keys are 52 pt: there is no size hierarchy. |
| 5 | **Film is in three places:** the top key and its sheet, the rail, and a sideways swipe across the picture. | Three paths to one action. The swipe makes the whole picture a film control, so a stray sideways brush previews another film, and lifting loads it **[fact]**. |
| 6 | **The rail and the readout lie on the picture's foot**, and reset floats on its corner. | The owner asked for nothing to float over the picture. The readout also repeats what the keys could show (principle 4). |
| 7 | **The front camera is a stop on the lens wheel**, before the ultra wide **[fact]**. | It is not a focal length. Turning one detent too far turns the camera on the photographer. |
| 8 | **Pro off moves the screen.** The dial leaves and the rail glides down into its room **[fact]**. | Positions learnt in one mode are wrong in the other. |
| 9 | **The dial is modal and the mode is only on the key.** | The lit key says which ladder the ring carries, and the chip says the value while turning, but the eye is on the picture. Turning ISO while meaning shutter is the classic error of a shared dial. |

## 3. Area one: the viewfinder

All three give the lens a full-width lane of its own (principle 3).

### V1. Lanes

*Today's three zones, with the lane rule added. The smallest change.*

- Top row unchanged: settings 52, film and status key, Pro 52, at y 62 to 114.
- Picture unchanged: y 118 to 705.
- **Lens lane**, y 707 to 751, full width: last frame (44) at the left, camera flip (40 drawn in a 44 touch), then an **always-open lens strip**, five 44 pt chips on one knurled capsule (220 × 38), and reset at the right end. The strip never opens or closes, so it cannot grow.
- Dial: 192 pt (from 205), so the ring's top is at y 764 and its 12 pt collar stops at 752, one point under the lane.
- The readout leaves the picture: each key shows its own value over its name. The film rail stays on the picture's foot, as today.
- **Trades:** fixes findings 2, 6 (half), 7. Leaves 1, 3 (half), 4, 5, 8. The release stays 68 pt up.
- **Wins when:** the clash must be gone this week and nothing should be re-learnt.

### V2. Eyes up, thumbs down (recommended)

*No top row. Everything touchable is in the bottom 300 pt.*

- **Status in the Dynamic Island's ears**, y 22 to 44, not touchable. Left ear: the film's band dot, name and frame ("● HARVEST 200 · 12"). Right ear: what is saved ("RAW+J · 12MP"). 10.5 pt monospaced, semibold. Notices take the left ear in amber ("SAVING 2", "NEW ROLL"), refusals in red.
- **Picture** at the safe edge: y 62 to 649.
- **Meter** on the picture's left edge as today: x 12 to 46, y 110 to 422.
- **Lens lane**, y 653 to 697: settings (40 in a 44 touch, x 12 to 56), camera flip (x 60 to 104), the lens strip (x 110 to 330), reset (x 336 to 380, shown with Pro), Pro (x 384 to 428).
- **Shoulders**, y 705 to 757, in the corners the ring leaves free: last frame at the left (x 12 to 64), the film key at the right (x 376 to 428).
- **Dial** from y 712 (section 5, C1).
- The film key and Pro are in the overlay zone of principle 7 on purpose: neither is read while the Camera Control is in use. The meter, the ring's crown and the value are well clear of it.
- **Trades:** the status loses its tap target and shrinks from a 52 pt key to a line of small type. Settings sits in the thumb's deck, which it does not need (it is at the far end, in the stretch band, which suits it). At the accessibility text sizes the ears cannot grow: fall back to V1's top row at AX1 and above.
- **Wins when:** the phone is used with one hand. It also fixes findings 1, 3, 4, 6 and 8 together, because removing the 56 pt top row is what lets the dial rise.

### V3. Gutter

*The picture gives up width so that nothing at all lies on it.*

- Picture 392 × 523 at x 48 to 440, y 62 to 585. An 11% narrower picture.
- **Meter in the gutter**, x 7 to 41, y 70 to 577: the full height of the picture, with a stop scale, never on the picture.
- The 64 pt of height freed gives film its own lane: lens lane y 593 to 637, **film lane** y 645 to 689 (the rail, with neighbours, swiped along), a library key on the right shoulder. Dial from y 701.
- Status in the ears, as V2.
- **Trades:** a smaller picture on the largest iPhone, which costs most exactly where the app is shown off. The gutter is on the left for a right hand and moves with the hand setting.
- **Wins when:** the meter is treated as the main instrument and the picture as the confirmation. It is the only one of the three that keeps the owner's rule with no exception.

## 4. Area two: the film menu

21 stocks in five families **[fact]**. Today: the film key opens a full sheet with family chips, 64 pt rows with a live swatch and a fit bar, the 12 / 48 MP switch, and "Use for this roll" **[fact]**. In all three alternates the viewfinder itself develops in the stock under the finger, and the meter's amber bracket springs to that stock's latitude. The earlier ten selectors (`design/film-selectors.html`) concluded that only a two-tier control still works at twenty stocks and that it should reuse the control already there; F3 follows that.

### F1. Film tray

*A tray the height of the deck. The picture is the swatch.*

- Rises from the film key over the deck only: y 649 to 956 (307 pt). The whole picture stays live above it.
- Family chips, y 668 to 700: six 60 × 32 capsules in 44 pt touches (All 21, Neg 8, Cine 2, Slide 4, B&W 5, Inst 2).
- Carousel, y 716 to 848: cartridges 104 × 132 at a 116 pt pitch, three in view and a fourth peeking. Each has a 92 × 68 swatch of the live scene in that stock, the family band, the name, the fit bar and FITS or the stops over. The centred cartridge has the amber rim, and it is the one the viewfinder shows. One tick per cartridge, a firmer one crossing a family.
- Foot, y 862 to 914: the 12 / 48 MP switch (132 × 52) and one **Load** key (264 × 52, amber). The key states its consequence under its name: "STARTS A NEW ROLL · 12 FRAMES KEPT", or nothing when the roll is empty. No alert after the press.
- A chip on the picture's foot says what is roll and what is preview: "Roll: Harvest 200 · previewing Tide 100".
- Dismiss: drag down, tap the picture, or Load. Dismissing without Load restores the roll's film.
- **Trades:** three cartridges at once. The eight negatives need a scroll, and there is no whole-library view.
- **Wins when:** choosing by eye, which is most of the time.

### F2. Fit shelf

*Today's list, sorted by the question only Latitude can answer.*

- A tall sheet, y 236 to 956. A 174 pt strip of live picture stays above it.
- Header: "Film" and a two-way switch, BY FIT or BY FAMILY (192 × 36).
- The roll's film pinned first, ticked. Then three sections from the live meter: HOLDS THIS SCENE, CLIPS HIGHLIGHTS, CLIPS SHADOWS, each with its count, widest latitude first. Rows 64 pt, as today.
- Tapping a row previews it in the strip of picture above. The foot bar is the same as F1's.
- **Trades:** rows move when the light changes, so a film is never where it was. That defeats muscle memory, which is why the family order stays one tap away. It covers two thirds of the picture.
- **Wins when:** the light is hard and the choice is technical. Its best form is as a filter inside another design, which is how the pick uses it.

### F3. Film on the ring (recommended, with F1 behind it)

*Film is the sixth key.*

- The film key (52 × 52, right shoulder) shows the family band and a short name ("HARV 200"). Tap it: it lights amber like any key, the five exposure keys dim to 38%, and the ring carries the 21 stocks, 25° apart, the name under the index in amber.
- A thin colour arc inside the band marks each family. Crossing a family is a firmer double tick. Passing the roll's own film is a soft bump, so it can be found again without looking.
- The picture develops in each stock as it passes. Nothing is loaded by turning.
- **Roll rule [owner]:** if the roll has frames and another film is under the index, the left ear reads "TIDE 100 · NEW ROLL" in amber and a chip on the picture's foot says "starts a new roll at the next frame". The roll changes only if a frame is actually taken. Turn back, or light another key and turn back later, and nothing has happened. Today the sheet asks first with a dialog; this replaces the dialog with a standing notice and makes the commitment the shot itself. An empty roll just changes.
- While lit, the film key's second line reads LIBRARY. **A second tap opens the tray (F1).**
- Camera Control: with the film key lit, the slide steps through the stocks, as it steps any lit key's ladder.
- **Trades:** no overview, and only the current stock's fit is on screen (on the meter). One ring holds about 21 stops comfortably; a larger library needs the family tier first.
- **Wins when:** switching between a few known stocks with the eye on the picture.

## 5. Area three: the controls

### C1. Horseshoe (recommended)

*The dial the app has, lifted into reach.*

- **Ring:** 180 pt (scale 0.92; the floor in `CameraLayout.scale` is 0.9 **[fact]**), centred at (220, 892), 64 pt above the bottom edge, so it wraps past half. Its top is at y 712; the collar ends at 700, three points under the lens lane. Band 38 pt. Turned by a drag along the band, a flick coasts, as today.
- **Keys:** five 52 × 44 capsules on a 108 pt circle, 34° apart: (120, 852), (160, 802), (220, 784), (280, 802), (320, 852). Each shows its value (12.5 pt bold monospaced) over its name (7 pt). The lowest key's foot is at y 874, 48 pt above the home bar line (today 921).
- **Release:** the lens in the hub, 76 pt (from 66) in a socket of 90, centred at (220, 858), 98 pt above the bottom edge (today 68). Rest to lock, press to shoot, unchanged.
- **Press and slide (new):** put a finger on a key and slide outward onto the ring without lifting. The key lights as the finger lands, and the ring turns from where the finger crosses onto it. One movement in place of a tap, a lift and a drag. A plain tap still lights the key.
- **Long press a key (0.4 s):** that key back to A, with a double tick. Reset in the lane still clears all five.
- **Lens:** the always-open strip in the lane. A tap picks a lens; a drag along the strip steps through them with a tick each, firmer on 1×. The front camera is its own key.
- **Pro off:** the ring and the five keys sink the 3 pt wall depth and fade over 0.25 s. The release, the lane and both shoulders do not move. The Camera Control's slide becomes the zoom, as today **[fact]**.
- **Trades:** a slightly smaller ring. Still one lit key at a time, so finding 9 is reduced (press and slide makes the common case modeless), not removed.
- **Wins when:** the dial stays, which is the decision already taken.

### C2. Corner dial

*The open Duo's quarter ring, used upright.*

- A 290 pt ring about the holding hand's bottom corner (452, 940), band 46, index at 45°. Its sweep is concentric with the thumb's own arc. The lens strip is shortened to the left of the ring (x 106 to 286), so the two cannot meet; its chips narrow to 36 pt, under the 44 pt rule.
- Five 48 × 44 keys on a 190 pt circle, 15.9° apart. The release (72 pt) at (388, 876).
- The freed left corner reads the lit key's value at 46 pt, with the other four values under it: the value is read where the hand is not.
- Shoulders become a row at the left: last frame, film, Pro.
- **Trades:** it needs the hand setting (built, for wide screens **[fact]**). The release falls in the cramped zone, 90 pt from the pivot. The ring's upper end reaches the right edge at y 650 to 750, inside the Camera Control's overlay zone, though there the overlay and the ring would be showing the same ladder. Asymmetric, so it reads as less of an instrument.
- **Wins when:** strict one-handed use outranks symmetry, and for one behaviour across the Duo and the phone. `DialShape.quarter` and `Hand` already exist.

### C3. Slide keys

*No ring. Each key is its own control.*

- **Key row**, y 709 to 765: five 76 × 56 keys at an 84 pt pitch, value at 15 pt over the name.
- **Hold a key and slide sideways.** The key's ladder runs through the lens lane (y 653 to 694) as a knurled tape, the same band the lens strip uses, 84 pt per full stop, the value in amber over an index. Lift, and the lane shows the lenses again. One lane, one tenant at a time.
- The value changes only while a finger is down. There is no lit key, so there is no wrong key.
- **Release:** 92 pt at (220, 850), 106 pt up, with the last frame and the film key either side (56 pt each).
- No Pro switch: every key shows A until it is set. Long press returns it to A.
- **Trades:** it gives up the dial, the app's signature and a decision already taken, and the tape is closer to what other pro apps do. The lens strip is hidden while a key is held. The Camera Control needs a "last key touched" rule, since no key stays lit.
- **Wins when:** speed and freedom from mode errors outrank character. The Camera Control's own slide is linear, so it maps onto the tape exactly.

## 6. Recommendation: V2 + C1, with F3 in front of F1

**Eyes up, thumbs down; the horseshoe dial; film as the sixth key, with the tray behind a second tap.** F2's sort joins the tray as its first chip ("Fits 7"). C3's best idea joins the dial as press and slide.

Why this combination:

1. **It is one move, not three.** Removing the 56 pt top row is what lets the dial rise 64 pt, which is what lifts the release to 98 pt and the keys clear of the home bar. Status in the ears is what lets the top row go. Film on a shoulder is what lets the rail and the picture swipe go.
2. **Clashes become impossible, not just absent.** Deck bands: lens lane 653 to 697, shoulders and ring from 701, nothing under 922. The lens strip is always open. The tray covers the deck exactly. Nothing touchable is on the picture except the meter's press for zebra.
3. **It keeps every decision already made:** one glass dial, five keys, the lens release in the hub, amber, the keycap, the meter, the Camera Control turning the lit key. The layout work is new slot positions in `CameraLayout`, a sixth ladder and an island-ear status view. No control is thrown away.
4. **Film gets one door with two depths.** Turn for the film you know, tap again to browse. Today's three paths become one key, in reach, that behaves like the other five.
5. **It removes modes.** Press and slide makes the commonest adjustment modeless. Pro off stops moving the screen. The front camera stops being a lens. The roll no longer ends by a dialog but by a shot.

### 6.1 Geometry of the pick (440 × 956, right hand)

| Element | Rect or centre | Size |
|---|---|---|
| Ears (status) | y 22 to 44; left x 22 to 152, right x 288 to 418 | 10.5 pt type, not touchable |
| Picture | 0, 62 | 440 × 587 |
| Meter | 12, 110 | 34 × 312 |
| Callout (value while turning, notices) | centred, y 607 to 637 | 30 high, not touchable |
| Lane: settings, flip, lens strip, reset, Pro | centres x 34, 82, 220, 358, 406; y 675 | 40 drawn in 44; strip 220 × 38 |
| Last frame | 12, 705 | 52 × 52 |
| Film key | 376, 705 | 52 × 52 |
| Ring | centre (220, 892) | R 180, band 38 |
| Keys | (120, 852) (160, 802) (220, 784) (280, 802) (320, 852) | 52 × 44 |
| Release | centre (220, 858) | 76, socket 90 |
| Film tray | 0, 649 | 440 × 307 |

Checked by arithmetic, not on a device: the shoulder keys' nearest corners are 206 pt from the ring's centre (ring plus collar is 192); the release clears the crown key by 14 pt and the side keys by 10 pt (its socket by 3); every touch target is 44 pt or more. These must still pass `CameraLayout`'s tests and be re-derived for the 402 pt and smaller phones, where the lane may have to drop the flip key into Settings' place and the ring will meet the picture's foot as it does now.

### 6.2 Reach, honestly

By the model in principle 2, the release, the ring's crown, the aperture, focus and white balance keys, the lens strip, the film key and Pro are in the easy band. Shutter speed and ISO (the two left keys) are in the stretch band, and press and slide shortens that reach because the turn then happens at the crown. The last frame, settings and flip are outside it, which is acceptable for all three. The hand setting mirrors the shoulders, the lane's ends and the meter's side. It does not mirror the key order, the lens order or the direction of any scale. The Camera Control stays on the right edge for both hands.

### 6.3 States, feel and motion

| Control | States | Haptic | Motion |
|---|---|---|---|
| Exposure key | rest, lit, AUTO (phone refused), HELD | click as the finger lands; double tick on long press to A | sinks 3 pt; the ring's ladder cross-fades in 0.18 s |
| Ring | turning, coasting, at a wall | tick each third stop, firmer at full stops, a wall at the ends **[fact]** | follows the finger; a spring settles it on a stop |
| Lens strip | chip lit; drag | tick per lens, firmer on 1× | the amber chip slides, 0.2 s |
| Film key | rest, lit (LIBRARY), pending new roll, refused | tick per stock, double tick at a family, soft bump on the roll's film | the picture cross-fades stock to stock in 0.12 s; the meter's bracket springs |
| Tray | closed, open, loading | tick per cartridge; a rigid thud on Load | grows out of the film key, 0.35 s spring; drag down to dismiss |
| Release | rest, locked, exposing, refused (red, says why) | bump at the lock, snap at the shot **[fact]** | unchanged |
| Pro | on, off | click | ring and keys sink and fade, 0.25 s; nothing else moves |

Reduce Motion: cross-fades only, no springs, no coasting. Reduce Transparency: solid plates. Increase Contrast: white rims. All as §14 of the spec **[fact]**.

### 6.4 Camera Control

- Pro on: the slide turns the lit key's ladder, film included when the film key is lit. Pro off: the zoom. Both as today **[fact]**, plus film.
- Press shoots, as today.
- Worth a prototype **[model]**: registering one system control per key, so the system's own switcher (double light press, then slide) chooses the key and the lit key follows it. I have not checked whether the current single-picker approach in `CameraControlButton` was chosen over this for a reason.

### 6.5 VoiceOver and text size

- Order: status (one element: "Harvest 200, frame 12, saving RAW and JPEG, 12 megapixels"), picture, meter (its sentence exists **[fact]**), lenses, film, the five keys, release, last frame, Pro, reset, settings.
- Each exposure key is adjustable: swipe up or down changes that key's value directly. The ring is hidden from VoiceOver, since the keys do its work.
- Film key: adjustable through the stocks, value "Tide 100, slide, starts a new roll at the next frame". Actions: "Open film library", "Back to the roll's film".
- Changes to the ears are spoken as announcements, since they are not focused when they change.
- Two-finger double tap (Magic Tap) shoots.
- Keys keep a fixed size, with the Large Content Viewer for their text, as today **[fact]**. At AX1 and above the ears cannot grow, so the screen falls back to V1's status row.

## 7. Decisions needed, and what I did not verify

For the owner **[owner]**:

1. **A roll ends at the next frame, not at the load.** This replaces the confirmation dialog. It is the one behaviour change in the pick.
2. **The sideways swipe across the picture goes**, and so does the rail. If the swipe is loved, keep it as a setting, off by default.
3. **Status cannot be tapped.** Today the status key opens the film sheet. In the pick the film key does.
4. **Reset stays as a key** (in the lane) and gains a per-key long press. If the lane is too full on a 402 pt phone, reset becomes a long press on Pro.
5. **The dial stays.** If hallway tests still show wrong-key turns after press and slide, C3 is the design to prototype next.

Not verified:

- The thumb model and the Camera Control's overlay zone are estimates from the research, not measurements on an iPhone 18 Pro Max. Both decide where the film key and Pro may sit. Measure before building.
- The lens list (0.5, 1, 2, 4, 8) and the film names on the board are placeholders.
- Whether the picture swipe confirms before ending a roll today. I read that lifting loads the film; I did not trace `CaptureModel.load` from that path.
- Nothing was run on a device or in the simulator. The board is drawn, not screenshotted, and the geometry was checked by arithmetic only.
- Small phones, the folded and open Duo and landscape are not redrawn. The pick's rules (lanes, ears, film as a key) carry over; the numbers do not.
