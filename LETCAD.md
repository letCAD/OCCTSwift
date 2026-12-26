# letCAD's copy of OCCTSwift

[letCAD](https://github.com/letCAD) is built on [OCCTSwift](https://github.com/SecondMouseAU/OCCTSwift). This fork keeps the version it uses, 4.0.2, and the OpenCascade download that goes with it, in one place that stays put. It isn't developed here: report problems with OCCTSwift to the original project.

```swift
.package(url: "https://github.com/letCAD/OCCTSwift.git", exact: "4.0.2-letcad.2")
```

## What differs from OCCTSwift 4.0.2

Changed on 2026-12-23, on the `letcad` branch:

- `Package.swift` downloads `OCCT.xcframework.zip` from this repository's [release](https://github.com/letCAD/OCCTSwift/releases/tag/kernel-8.0.2-c2). It is the original file, with the same checksum.
- This file, and the note at the top of the README.

Added on 2026-12-26, in `4.0.2-letcad.2`, so it also builds on Linux with Swift 6.2 or later:

- `Package.swift` downloads `OCCT-linux.artifactbundle.zip` from the same release on Linux: OpenCascade for x86_64 and arm64, built by [Scripts/build-occt-linux.sh](Scripts/build-occt-linux.sh) from the same version, patches and options.
- `Sources/OCCTBridge/linux` has a `.cpp` for each `.mm`, which includes it, because SwiftPM doesn't compile Objective-C++ on Linux.
- `OCCTBridge.h` includes Foundation on Apple systems only, and `OCCTPlatform` uses Foundation and Dispatch on Linux.

Nothing changes on Apple systems, and no OpenCascade code was changed. The `main` branch is the original's, as it was when the fork was made.

## Licence and source

OCCTSwift is under the [LGPL 2.1](LICENSE), and OpenCascade under the LGPL 2.1 with an [exception](OCCT_LGPL_EXCEPTION.md). The copyright stays with their authors.

`OCCT.xcframework.zip` was built by the OCCTSwift project from OpenCascade `V8_0_2` with the patches in [Scripts/patches](Scripts/patches), using [Scripts/build-occt.sh](Scripts/build-occt.sh). The OpenCascade source is beside it in the release, as `OCCT-V8_0_2-source.tar.gz`.
