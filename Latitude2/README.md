# Latitude 2

iPhone camera app (iOS 26+). `project.yml` is the source; the Xcode project is generated and git-ignored.
It links the local package `Packages/LatitudeKit` and compiles two files from the old app by path
(`ExposureResolver.swift`, `DeviceApertureCapability.swift`).

## Generate the project
From the repository root:

    xcodegen generate --spec Latitude2/project.yml

## Run the tests (iPhone Duo simulator)

    mkdir -p Latitude2/build
    xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 \
      -destination "id=9A7E1FBC-82AC-44B1-A123-160B209203FD" -derivedDataPath Latitude2/build

## Run on a simulator
Build with the same `-derivedDataPath`, then:

    xcrun simctl install booted Latitude2/build/Build/Products/Debug-iphonesimulator/Latitude2.app
    SIMCTL_CHILD_LAT2_FEED=synthetic xcrun simctl launch booted com.latitude.cam.two

`LAT2_FEED=synthetic` (DEBUG builds only) will make the app use a synthetic camera feed instead of
the device camera; it is read by a later task and does nothing yet.
