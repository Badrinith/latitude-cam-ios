# Phase 5 final-review fix wave

1. Sheet figure follows the chosen layer: GalleryModel.swift colourProfile(of:) and NegativeSheet.swift (task guard + ColourKey now carries `source`) use Source.chosen. Test: NegativeSheetTests.testTheColourLookupRestartsOnAnotherFrameWithTheSameLayers (key differs on source alone).
2. Cache key: FrameImages.swift `key` appends `-p<FNV-1a64 of sorted-keys JSON>` of the injected profiles (default CameraProfiles.shipped), nothing when empty. Test: FrameImagesTests.testTheCacheKeyFollowsTheShippedProfiles (empty = old key exactly; non-empty differs; changed matrix differs). Photos digest untouched.
3. --kind required: latitude-chart/main.swift prints usage and exits 1 without it; ChartTool.run/load take a non-optional Source. Tests updated (all run calls pass kind).
4. Grey gain: ChartTool.greyRatios; report line "grey gain R/G x.xx, B/G x.xx"; run refuses (profile list untouched) beyond 5% with the specified message. Tests: testABadShotWritesNothing (warm shot, R/G 0.83), testTheRunPrintsTheOverlaysAndTheCheckLine (report line).
5. --corners with more than one file: ChartToolError.cornersNeedOneShot, checked first. Test in testABadShotWritesNothing.
6. Orientation message lowercase "the chart looks".

Results: swift test 555 tests, 3 skipped, 0 failures; latitude-chart builds; app tests 587, 0 failures (first run had 2 HDRScreenLayerTests failures, unrelated, passed alone and in a full rerun); Release build exit 0.
