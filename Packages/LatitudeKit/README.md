# LatitudeKit

The render core of the camera and photo-editing app. It decodes a RAW file, develops it on the GPU
with a recipe (film stock, grain, exposure), and writes a full-size Display P3 file. It has no screens.

## Run the tests

    swift test --package-path Packages/LatitudeKit 2>&1 | tail -25

A test that needs a RAW file is skipped, not failed, when the file is missing.

## RAW fixtures

The tests read three DNG files from `Packages/LatitudeKit/Tests/Fixtures/`:

- `sensor.dng`: a plain RAW shot on the owner's phone
- `proraw.dng`: an Apple ProRAW shot on the same phone
- `sensor-turned.dng`: a RAW shot with the phone turned on its side

They are git-ignored because of their size. Ask the owner for the three files and copy them into that folder.
Never commit them.

## Develop a file on the Mac

    swift run --package-path Packages/LatitudeKit latitude-develop <in.dng> <out.heic|out.jpg> \
        [--exposure <stops>] [--grain <0-1>] [--proraw]

The output format follows the file name: `.heic` or `.heif` gives 10-bit HEIF, `.jpg` or `.jpeg` gives JPEG.
`--exposure` takes -3 to 3 stops. `--grain` takes 0 to 1. `--proraw` develops the input as the ProRAW layer.
The tool prints the pixel size and the seconds taken. Take timings from a release build,
`swift run -c release --package-path Packages/LatitudeKit latitude-develop ...`: a debug build is about ten times slower. On any error it prints one line to standard error
and exits with 1.
