# Latitude 2 — Liquid Glass build spec

The owner chose this direction on 2026-12-04. The mockup is [finalists/05-glass.html](finalists/05-glass.html).

This file says what to change and where. It changes no code. Per the owner, the work waits until the main build is done.

## The idea

Use the native iOS 26 glass and nothing custom on top of it. Amber tints only the control in use. Everything else stays neutral, so the photo is the brightest thing on screen. The one exception, decided 2026-12-09, is the latitude band: amber also marks light that only this film loses, which the negative keeps (see [../latitude-band-spec.md](../latitude-band-spec.md)).

The app is close to this already. `glassEffect(.instrument)` is used on most controls, and `Color.amber` is the accent. Most of the work is consistency, light mode and states, not a new look.

## Tokens

| Role | Dark | Light | Existing name |
|---|---|---|---|
| Background | `#05070A` | `#E9EEF4` | `GalleryStyle.background` (`#0D0E11`, dark only) |
| Plate (solid surface) | `#1C2430` | `#FFFFFF` | `ControlStyle.plate` (`#15171C`), `GalleryStyle.plate` |
| Plate 2 | `#2A3442` | `#D5DDE7` | new: `ControlStyle.plateRaised` |
| Text | `#F4F7FB` | `#0B1220` | `.primary` |
| Muted text | `#AAB4C2` | `#4D5869` | `GalleryStyle.labelColour` (`#B9B8BD`) |
| Hairline | `#3A4656` | `#C2CCD8` | new: `ControlStyle.hairline` |
| Accent (lit glass, needle) | `#FFB057` | `#FFB057` | `Color.amber` — keep it |
| Accent deep (gradient end) | `#FF8F2B` | `#FF8F2B` | `Color.amberDeep` — keep it |
| Text on accent | `#1C1305` | `#1C1305` | `SettingsStyle.onAmber` — keep it |
| Accent as text | `#FFB057` | `#8F5300` | new: `Color.amberText` |
| Clip / refusal / red lens | system `.red` | system `.red` | `Color.red` — no new token (decided 2026-12-04) |

The mockup first used `#FFB340`. It now uses the shipped `#FFB057`, so the code keeps the amber it already has.

Glass tints, all in `ZoneColours.swift`:

- `Glass.instrument = .clear.tint(.black.opacity(0.4))` is the default for every control.
- `Glass.smoked = .clear.tint(.black.opacity(0.6))` stays for sheets over a bright photo.
- In light mode, use `.clear.tint(.white.opacity(0.35))`. This needs a light variant.
- A lit control uses `.regular.tint(.amber)`, the glass itself, not a fill under it.
- The quarter dial in `DialView.swift:195` uses `0.5` today. Change it to `Glass.instrument`, so there is one value.

### Contrast (WCAG 2.x, checked by `build.py`)

| Pair | Ratio |
|---|---|
| Text on background, dark | 18.8 |
| Muted text on plate, dark | 7.5 |
| Text on amber | 10.1 |
| Amber on background, dark | 11.1 |
| Text on background, light | 16.0 |
| Muted text on plate, light | 7.2 |
| Accent text on plate, light | 6.2 |

Amber glass on the light background is only 1.55:1. A lit control in light mode therefore also gets a 1.5 pt text-coloured edge, so the state does not depend on colour alone. The mockup draws this as `outline`.

## Type

- SF Pro at Dynamic Type sizes, with no custom font.
- Readings use SF Mono, with monospaced digits. `ControlStyle.valueText` already sets the small ƒ and K. Keep it.
- Titles use the large-title style. `GalleryStyle.title` is a fixed 34 bold today. Change it to `.largeTitle.bold()` so it scales.
- Labels use 11 pt semibold monospaced caps. This is `GalleryStyle.label`. Keep it, but make it scale relative to `.caption2`.

## Shape

- Corner radius is 22 for plates and sheets. Keys are circles or capsules.
- Hairlines are 1 pt. The Increase Contrast edge is 2 pt.
- Every target is at least 44×44 pt. `GlassSymbolButton` is already 44.
- The keys on the corner dial (Duo, and an iPhone turned sideways) are 51 pt apart, but their square frames overlap. Add `.contentShape(Circle())` to each key so taps go to the key under the finger.

## Per-file changes

| File | Change |
|---|---|
| `ControlStyle.swift` | Add the new colours above as light/dark pairs. Keep `pressDepth` 3 and `wall` 3. Keep `PressedDepth`, but drive it with the key-press spring below. |
| `ZoneColours.swift` | Add a light variant of `Glass.instrument` and a `Glass.lit` (amber tint). Remove the one-off 0.5 tint. |
| `Keycap.swift`, `KeyView.swift` | The lit key uses `Glass.lit` and text in `onAmber`. Draw the state mark (AUTO / HELD / FIXED / CARD) as a small caps label inside the key, under the value: muted text, or `onAmber` text when the key is lit. In light mode a lit key gets the 1.5 pt edge. Add `contentShape(Circle())`. |
| `DialView.swift` | One glass ring with knurl ticks. The amber needle is the only tint. Third stops are short ticks, full stops long ticks with a label. Use `Glass.instrument` on the quarter dial. |
| `LensView` (release) | Glass disc. At rest it is neutral. When locked, it shows the amber horizon (see States). While the shot runs, it has an amber ring. When refused, it has a red ring for 0.6 s, with the warning haptic. |
| `CameraScreen.swift:418` (status pill) | Keep the glass. Muted text. The lock glyph is amber when on. |
| `FilmSheet.swift` | The sheet grows out of the key you touched (`glassEffectID` with a namespace). Stock swatches on 22-radius plates. The selected stock gets a 2 pt amber edge plus a check glyph. |
| `EditorControls.swift` (`GlassKey`, `ToolSlider`, `CurvePlate`) | Group chips are glass capsules, at least 44 pt high. The active group is lit amber. The slider is a hairline track with an amber fill from the zero point and a glass thumb. `CurvePlate` uses a solid plate, not glass, so the curve reads clearly. |
| `GradeWheelView` | Glass disc, an amber puck, and a reset by double-tap. The value appears in SF Mono under the wheel. |
| `RecipesSheet`, `StockStrip`, `RecipeNotice` | Plates, not glass, for lists. The notice card is a glass plate with an amber leading bar. |
| `GalleryScreen.swift` (`GalleryStyle`) | Make every colour a light/dark pair from the table. Thumbnails sit straight on the background. Glass is used only for the top and bottom bars. |
| `SettingsScreen.swift` (`SettingsStyle`) | Keep `lit()` (the amber gradient). Toggles use the system style with `.tint(.amber)`. Section plates use the plate colour. |
| Export sheet, negative sheet | Glass sheet. Each layer (Sensor RAW, ProRAW 48 MP, Depth, HDR gain map, Recipe) is a row on a plate with a toggle. The primary button uses `lit()`. |
| `FirstRunScreen` (splash, tour) | A full-bleed photo with one glass card. The page dots are glass. The current dot is amber. |
| App icon | A lens seen front-on: a knurled barrel with a focus scale and an amber index mark, around a glass sphere that shows only parallels (no meridians). One amber parallel below the equator is the horizon, for both meanings of the name: lines of latitude and a film's exposure latitude. Dark keeps the amber at full strength on black. Tinted and Clear are their own drawings, not filters. Below 60 pt the parallels, scale and highlight drop out, leaving barrel, rim and the amber line. The source is `icons/05-glass.svg`; the variants are generated by `latitude_icon()` in `build.py`. |

## States

| State | Look |
|---|---|
| AUTO | Muted `AUTO` mark under the value |
| HELD | `HELD` mark plus a small lock glyph |
| FIXED | `FIXED` mark, value in muted text, no needle |
| CARD | `CARD` mark, the value comes from the recipe card |
| Locked | The lens shows the amber horizon from the app icon: a thin amber parallel across its lower half, with a soft amber glow. The status-pill lock is amber. `.impact(.soft)` on rest. |
| Refused | Toast in a glass plate with a red leading bar, the red lens ring and a warning haptic |
| Clipping | Red zebra stripes in the clip colour, at 40 % |

## Motion

| What | Spec | Feel |
|---|---|---|
| Key press | `spring(response: 0.28, dampingFraction: 0.72)` | The glass flexes and settles |
| Dial flick | `decelerationRate 0.985`, snaps to the nearest third stop | Light, quick coast |
| Sheet | `.smooth(duration: 0.35)` with a glass morph from the key | The glass grows out of what you touched |
| Tilt depth | Layers move 2 / 4 / 6 / 9 pt for readings / status / dial / lens | Always on, with no setting. Reduce Motion still turns it off. |

## Haptics (from `MechanismHaptics`)

| Event | Haptic |
|---|---|
| Third stop | `.selection` |
| Full stop | `.impact(.light)` |
| End of travel | `.impact(.medium)` |
| Key lights | `.impact(.light, intensity: 0.6)` |
| Lens rest · lock | `.impact(.soft)` |
| Shot | `.impact(.rigid)` |
| Refused | `.notification(.warning)` |

## Accessibility

- **Reduce Transparency.** Every glass surface becomes a solid plate. `ControlStyle.plate` already does this. Extend it to light mode with `#FFFFFF`. Readings stay in the text colour.
- **Increase Contrast.** Every control gets a 2 pt edge in the text colour.
- **Reduce Motion.** Turn tilt depth off. Sheets fade in over 150 ms instead of morphing out of the key.
- **Dynamic Type.** Readings scale up to AX3; at AX3 the readout wraps to two rows. Above AX3, the keys hide and the dial shows only the lit key, as one large amber plate above the lens. In lists, at AX3 and above, a row's value moves under its label.
- **VoiceOver.** Each key reads its name, its value and its mark, for example "Speed, 1/125, held". The strings:

| Element | Spoken |
|---|---|
| Speed key | "Speed, 1/125. Selected. Adjustable." |
| ISO key on automatic | "ISO, 640, automatic. Adjustable." |
| A held key | "Speed, 1/125, held." |
| Aperture on a fixed lens | "Aperture, ƒ1.8, fixed." |
| Dial | "Shutter speed, 1/125. Adjustable. Swipe up or down to change it." |
| Lens | "Release. Rest to lock exposure and focus, press to take the picture." |
| Lens when locked | "Release. Exposure and focus locked." |
| Lost-highlights badge | "Frame 4. Lost highlights." |

## Decisions (owner, 2026-12-04)

1. **The viewfinder stays dark.** The camera screen and its controls always use the dark tokens. Only the sheets, editor, gallery and settings follow the system appearance.
2. **Clip, refusal and the red lens use the system `.red`.** There is no new red token.
3. **Tilt depth is always on.** There is no setting for it. Reduce Motion still turns it off, because the accessibility rule above takes priority.
