# Latitude band — feature spec

Status: designed and decided, 2026-12-09. Nothing is built. Code references are to `main` at `b047a3a`. Interactive mockup: [latitude-band.html](latitude-band.html).

## The idea

Every film can hold a certain range of light, from its deepest black with detail to its brightest white with detail. Photographers call this the film's **latitude**. The app is named after it.

The latitude band puts that range on the camera screen, next to the scene's own range. You see, before you press the lens, which parts of the picture this film will lose. Switch film and the band changes size. Turn the dial and the scene slides through it.

No camera app on the App Store shows this. Pro apps show the sensor's histogram, and film apps show nothing.

## Two limits, two colours

The band separates two kinds of loss that the app mixes today.

| Limit | What it means | Can you get it back? | Mark |
|---|---|---|---|
| **Sensor limit** | The sensor clipped. The light was never recorded. | No | System `.red`, as now |
| **Film limit** | This film prints it as pure white or black, but the negative holds it. | Yes: develop again with another film, or lower Whites | Amber |

This is Latitude's pitch made visible: **red is lost; amber is only lost in this print.**

Today `MeterView` draws its red line at the sensor limit (`LiveMeter.limit`, +2.4 stops). `ZebraPass` stripes in red every pixel that the *developed* picture shows at white. That is the film limit, so the zebra red and the meter red mean different things. This spec fixes that.

## What you see

### On the meter (always on, no setting)

The meter keeps its shape: one bar per stop on the picture's edge, brightest at the top.

- **The band.** An amber bracket runs along the meter's inner edge, from the film's black limit to its white limit. Its two ends are short horizontal amber lines, like the amber parallel in the app icon.
- **Bars inside the band** stay white, as now.
- **Bars outside the band but under the sensor limit** turn amber: lost in this print, kept in the negative.
- **Bars above the sensor limit** stay red, and the red dashed line stays.
- **The foot** of the meter changes from one figure to two short lines:
  - `11 st` is the scene's range: the 1st to 99th percentile of the frame, rounded to a whole stop.
  - `9 · Gold` means the chosen film holds 9 stops. The figure is amber when the scene is wider than the film, and white when the scene fits.
  - The red lost-percentage figure still shows when something passes the sensor limit. It takes priority over the two lines.

### On the picture (only while you adjust)

The zebra shows only while a finger is on the dial, or while you press and hold the meter, and for 1 second after. The rest of the time the picture is clean.

- Sensor-clipped pixels get red diagonal stripes at 40 %, as now.
- Pixels past the film's white limit get amber stripes at 40 %, running the other way.
- Pixels under the film's black limit get a sparse amber dot grid at 40 %. Stripes would hide shadow detail.

### When you turn the dial

The scene's bars slide through the fixed band, so you are placing the scene inside the film.

When the whole scene first fits inside the band, you feel one `.impact(.soft)`. It fires once per adjustment, not again until the scene leaves the band.

### When you change film

The band springs to its new size with the key-press spring, `spring(response: 0.28, dampingFraction: 0.72)`. With Reduce Motion it fades over 150 ms.

In the Film sheet, each stock's tile gets a thin bar showing that film's band against the current scene, so you can pick by fit. A stock that holds the whole scene gets the label `FITS` (muted caps, under the ISO).

### Push and pull

Push raises contrast by 8 % a step (`RenderGraph.swift:138`), so pushing narrows the band and pulling widens it. The band follows live while you change push.

### After the shot

On the negative screen, the frame's own histogram gets the same band for the film it was developed with. Under **Develop again**, a short row lists the stocks whose band holds this frame's whole range. That shows which films would bring back the amber parts.

## Accessibility

- **VoiceOver** reads the meter as: "Scene spans 11 stops. Gold 200 holds 9. 2 stops of highlights are outside the film and kept in the negative." When something passes the sensor limit, it adds: "3 percent is lost." When the scene fits, it says: "Gold 200 holds the whole scene."
- **Colour alone never carries meaning.** Amber bars also get a 1 pt diagonal hatch, and the foot spells out the numbers.
- **Increase Contrast** draws the band's end lines 2 pt thick, in the text colour.
- **Reduce Motion**: no spring on the band; it fades instead.

## Engineering

### 1. The film's range — `LatitudeKit`

Add `FilmStock.latitude(strength:push:whites:) -> ClosedRange<Double>`. It returns the range in stops from mid grey.

- Compute it with a pure Swift copy of the develop shader's stages 4 and 6 (`Develop.metal`, from line 114 and line 183), plus the print fade.
- Run a luminance wedge from −10 to +6 stops in 1/16-stop steps.
- The black limit is the first input whose output is at least 0.02. The white limit is the last whose output is at most 0.98.
- Cache it per stock, keyed on strength, push and whites. It is about 256 evaluations, far too few to need the GPU.

Tests:
- Every stock gives `black < 0 < white`.
- The slide stocks are narrower than Neutral 200.
- Push +1 narrows the range and pull −1 widens it.
- The shader agrees: render a wedge through `RenderGraph` with three stocks, and check each limit is within ¼ stop of the Swift one. `RenderGraphTests` already renders through the pipeline.

### 2. The scene's range — `Meter.swift`

Add `MeterReading.span(coverage: 0.98) -> ClosedRange<Double>?`: the stops at the 1st and 99th percentile of `bins`. Return nil when the reading is empty.

Test it with synthetic bins: one stop, a wide range, and an empty reading.

### 3. The meter — `MeterView.swift`

- Draw the band, the amber bars and the two-line foot.
- Hatch the amber bars.
- Pass in the band, which is already computed for the current film. The view does no film maths.
- Update `MeterView.words` for VoiceOver, with tests for the three wordings.

### 4. The zebra — `Zebra.swift`

- Bind the linear frame as a second input texture.
- Red: luminance in the linear frame is at or above `LiveMeter.limit`.
- Amber stripes: the developed value is at least 0.98 and the pixel is not sensor-clipped.
- Amber dots: developed luminance is at most 0.02.
- Draw the zebra only while the dial is turning or the meter is held, plus 1 s. `CameraScreen` already knows when the dial is touched.

### 5. Film sheet tiles, negative screen

- Each tile shows a thin band against the scene, and `FITS` when the band holds the scene.
- The negative screen shows the band on its histogram and the "holds this frame" row.
- Both reuse 1–3.

### Cost

- The meter already reads every few frames. The band adds one cached lookup and one percentile pass over 56 bins.
- The zebra adds one texture read per pixel, and only while you adjust.

## Build order

1. Steps 1 and 2 with their tests. They are pure logic and need no UI.
2. Step 3, the meter. The idea already works with only this.
3. Step 4, the zebra fix and its amber stripes.
4. The haptic when the scene fits, and push and pull following live.
5. Step 5: Film sheet tiles and the negative screen.

## Decisions (owner, 2026-12-09)

1. **Amber for film-lost — decided 2026-12-09: amber.** This is the one exception to the Liquid Glass rule that amber tints only the control in use. It is the icon's horizon and the app's name. The amber bars keep their hatch, so the meaning never rests on colour alone.
2. **Zebra only while you adjust — decided 2026-12-09: yes.** The stripes show while a finger is on the dial or the meter is held, and for 1 s after. Today they are on whenever the manual controls show (`CameraScreen.swift:201`); that line changes.
3. **The `FITS` label — decided 2026-12-09: keep it.** A tile whose film holds the whole scene shows `FITS` in muted caps under the ISO, beside its range bar.

## Not in this spec

- Any change to exposure automation. The band informs you, and it never moves exposure on its own.
- Per-channel limits. The band uses luminance, so a saturated red can clip in one channel inside the band. The red sensor zebra already catches that case.
