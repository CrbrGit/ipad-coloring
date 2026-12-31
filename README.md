# Colouring

A colouring app for iPad (iPadOS 26 or later), in English and French. No ads, no purchases, no tracking. It turns illustrations, prints and photos into drawings and tells how difficult each one is. The pictures come from a library on GitHub; what was loaded once also works offline.

- Colour by numbers or freely, also pages of colouring books
- Hundreds of free pictures, a drawing of the day, and drawings made from your own photos on the iPad
- Hints, zoom, reference picture, undo, autosave
- Gallery with a replay of each finished drawing, to share as a picture or a film, and milestones
- Backup file, the same as that of the web version

| ![A page to colour by numbers](docs/page.jpg) | ![A finished drawing](docs/finished.jpg) |
|---|---|

> **Status:** new. It passes its automated tests: the core on a Mac, the app in the simulator of an iPad Air 3 with iPadOS 26.5, by numbers and freely, own photos, restart, both languages and orientations. Not tried yet: a real iPad, its speed and memory, a real picture library over the internet, VoiceOver, and the system's windows for choosing photos, sharing and backup files.

It does what the [web version](https://github.com/CrbrGit/ipad-coloring-web) does. Its sisters are a jigsaw puzzle [for iPad](https://github.com/CrbrGit/ipad-jigsaw) and [for the web](https://github.com/CrbrGit/ipad-jigsaw-web).

## Layout

| Path | Contents |
|---|---|
| `Packages/ColoringCore` | Rules, file formats, drawing of the page, and the way from a photo to a drawing, in plain Swift without screens |
| `App` | The iPad app: SwiftUI screens, the page as a `UIView` |
| `AppTests`, `UITests` | Tests in the simulator |
| `shared` | Translations |
| `scripts` | Build, checks and tools |

The formats and rules are those of the web version, described in its [docs/SPEC.md](https://github.com/CrbrGit/ipad-coloring-web/blob/main/docs/SPEC.md). The way from a photo to a drawing is a translation of its `treatment.js`; a copy of that file is part of the tests, which compare the results of both.

## Building

Needs a Mac with Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

    scripts/build.sh sim     # build, then check privacy and translations
    scripts/build.sh test    # unit and UI tests in the simulator
    scripts/build.sh ipa     # unsigned build/Coloring.ipa for AltStore or SideStore

`scripts/mac.sh '<command>'` syncs the project to a remote Mac and runs a command there.
The tests of the rules and the drawing need only the Swift toolchain: `swift test --package-path Packages/ColoringCore`.

## Pictures

The app itself contains none. They come from [ipad-coloring-pictures](https://github.com/CrbrGit/ipad-coloring-pictures). The address is fixed in `project.yml`, so that only a new version of the app can change it. Debug builds have none: they never use the network and offer only the player's own photos.

The app looks for new pictures when it is opened. It keeps all small ones and the drawings likely to be opened next, and simply goes on without when there is no connection. It takes no file larger than expected and follows no redirects.

## Adding a language

Add it to the files in `shared` and to `CFBundleLocalizations` in `project.yml`.

## Picture credits

Author, source and licence of a picture come from the library and are shown in the app before colouring starts, under "About this picture". The pictures used by the tests and shown above are CC0; their authors and sources are in [catalog.json](Packages/ColoringCore/Tests/ColoringCoreTests/Resources/library/catalog.json).

## Licence

The code is under the [MIT licence](LICENSE). Pictures are not part of it: each keeps its own licence, shown in the app.
