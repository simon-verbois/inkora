<a id="readme-top"></a>

<div align="center">
  <a href="https://simon-verbois.github.io/inkora/">
    <img src="assets/branding/inkora-app-icon.svg" alt="Inkora logo" width="80" height="80">
  </a>
  <h1>Inkora</h1>
  <p>Your Komga library, wherever you read: manga, comics, webtoons and ebooks on your phone or tablet.</p>
  <p>
    <a href="#getting-started"><strong>Get started</strong></a>
    · <a href="https://simon-verbois.github.io/inkora/">Website</a>
    · <a href="https://github.com/simon-verbois/inkora/issues">Report an issue</a>
  </p>
</div>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
</p>

<details>
  <summary>Table of contents</summary>

- [About the project](#about-the-project)
- [Getting started](#getting-started)
- [Usage](#usage)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)
- [Support the project](#support-the-project)
- [Contact](#contact)
- [Acknowledgments](#acknowledgments)

</details>

## About the project

[![Inkora Home with current reads above the library, ready to resume in one tap](docs/screenshots/phone-home.png)](https://simon-verbois.github.io/inkora/)

Inkora connects to your own [Komga](https://komga.org/) server. Find your next
read, pick up where you left off and download a few volumes before you leave to
keep reading without a connection. Inkora does not include books or host a
server.

Inkora is in active development. Android is the currently tested platform; iOS
support is under development and has not yet been validated on a native build.
This page presents the development version, so some features may arrive in a
later APK.

- **Pick up where you left off.** Home gathers your current reads, what is next
  and what is new, and your progress syncs with Komga when you reconnect.
- **Find your next read.** Browse libraries, collections and reading lists,
  filter by format, status, author or genre, and save the searches you reuse.
- **Take the next volumes with you.** Download a series, the unfinished volumes
  or the next two or three, within your storage and Wi-Fi limits.
- **Read your way.** Page through manga and comics, scroll webtoons, or read an
  EPUB or PDF, with reading direction, image scaling and gestures you control.
- **Make it yours.** A light and a dark theme with a liquid glass look you can
  switch off, per-library reading defaults, a tablet layout and twelve interface
  languages.

### Built with

- [Flutter](https://flutter.dev/) and [Dart](https://dart.dev/)
- [Riverpod](https://riverpod.dev/) and [Drift](https://drift.simonbinder.eu/)
  for state and local storage
- [Readium](https://readium.org/) for EPUB and [PDFium](https://pdfium.googlesource.com/pdfium/)
  through [pdfrx](https://pub.dev/packages/pdfrx) for PDF

## Getting started

### Prerequisites

- A reachable [Komga](https://komga.org/) server and an account with access to
  its books.
- An Android phone or tablet to install the APK.
- To build from source: the pinned toolchain recorded in
  [toolchain.lock.json](toolchain.lock.json) (Flutter 3.50.4 / Dart 3.14.4,
  JDK 21 and Android SDK 37) and Python 3 for the version-aware build wrapper.

### Installation

Most people only need the APK: [download it from the releases page](https://github.com/simon-verbois/inkora/releases)
and install it on your device.

To build it yourself:

```sh
git clone https://github.com/simon-verbois/inkora.git
cd inkora
flutter pub get --enforce-lockfile

# Supply the paths to your installed SDKs.
INKORA_FLUTTER_ROOT=/path/to/flutter \
INKORA_JAVA_HOME=/path/to/jdk \
INKORA_ANDROID_HOME=/path/to/android-sdk \
scripts/build.sh apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. Local
builds use a development signing key unless a distribution keystore is
configured. iOS builds require macOS and Xcode; native iOS verification is still
pending.

On first launch, enter your `http://` or `https://` server address (including
its port and subpath if applicable), sign in with a Komga API key or your
username and password, then follow the guided setup. When it finishes, Home
shows your libraries and you can open a book.

## Usage

Open a book from Home or a library and start reading. Each section below shows
one part of the app.

### Find your next read

Narrow things down by format, reading status, author or genre, and save searches
such as unread manga or books already downloaded. Open a book to see its
synopsis and publication details, or explore an author's other work. Choose
which libraries appear for each server in **Settings → Servers and account**.

<p>
  <img src="docs/screenshots/phone-filters.png" width="260" alt="Catalogue filters for unread, in-progress and downloaded books, with saved searches">
  <img src="docs/screenshots/phone-ebook.png" width="260" alt="An ebook's synopsis, author and publication details beside its Read book action">
</p>

### Take the next volumes with you

Download a whole series, just the unfinished volumes, or keep the next two or
three ready to read; Inkora refills that selection as you read while the app is
open. Manage the queue, set a storage limit and choose Wi-Fi-only downloads. You
can also have finished volumes removed from your device after at least 24 hours,
while keeping your reading progress.

<p>
  <img src="docs/screenshots/phone-batch-download.png" width="280" alt="Series download choices, including the next two or three volumes and optional removal of finished books">
</p>

### Read your way

Choose your reading direction and page layout, tune image scaling and
sharpening, and adjust EPUB fonts and spacing. Page thumbnails, bookmarks and
notes help you find your place again, and finishing a volume lets you continue to
the next one. Adjust gesture areas, follow your device's light or dark theme,
and set how many covers fit across the screen in portrait and landscape. On an
older device, **Settings → Appearance** can turn the glass effects off.

<p>
  <img src="docs/screenshots/phone-appearance.png" width="260" alt="Appearance settings with the system, light and dark themes and the glass effects switch">
  <img src="docs/screenshots/phone-gestures.png" width="260" alt="Custom gesture settings with a preview of the reading area and adjustable edge zones">
</p>

### Give your library room

On a tablet, series information sits beside the volumes so you can read the
synopsis and choose your next book in the same view.

<p>
  <img src="docs/screenshots/tablet-series.png" width="900" alt="Tablet view with series synopsis and publication details beside a grid of volumes">
</p>

*Screens show the development app in English with fictional books and original
sample covers. They are rendered by Flutter, rather than photographed on a
device.*

The interface is available in Czech, Dutch, English, French, German, Greek,
Hungarian, Italian, Polish, Portuguese, Romanian and Spanish. You can export
settings and bookmarks to a file and preview them before importing; credentials,
books and reading progress stay out of that file.

HTTP is supported for self-hosted servers, but it sends credentials and reading
data without encryption. Prefer HTTPS, especially outside a trusted local
network. Server credentials are kept in platform secure storage, and downloads,
local reading positions and pending progress updates remain scoped to their
server account.

[VERSION](VERSION) supplies the Android version, and [CHANGELOG.md](CHANGELOG.md)
records changes; both can be read offline from **Settings → About Inkora**. To
preview and host the presentation website locally, see [the Pages guide](docs/PAGES.md).

## Roadmap

See [open issues](https://github.com/simon-verbois/inkora/issues) and
[CHANGELOG.md](CHANGELOG.md). Native iOS validation and official F-Droid
inclusion are still pending; the [F-Droid packaging notes](fdroid/README.md)
describe the build recipe and remaining gates.

## Contributing

Found a bug or have an idea? [Open an issue](https://github.com/simon-verbois/inkora/issues)
with the app version, your platform and the steps to reproduce it. To propose a
change, fork the repository, make it on a branch and open a pull request that
describes it. Please add tests for new behavior and note user-visible changes
under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md).

Before opening a pull request, run:

```sh
flutter analyze
flutter test
```

## License

Distributed under the [MIT License](LICENSE). Third-party components retain
their own licenses; see [NOTICE](NOTICE), the app's license screen,
[PDF notices](assets/licenses/pdfium-notices.txt),
[EPUB notices](assets/licenses/readium-sdk.txt), [font notices](assets/fonts/OFL.txt)
and [icon notices](assets/icons/LICENSE.txt).

## Support the project

If Inkora is useful to you, you can
[buy me a coffee](https://buymeacoffee.com/simonverbois).
Reporting issues, sharing the project and contributing also help.

<a href="https://buymeacoffee.com/simonverbois"><img src="assets/branding/buy-me-a-coffee.png" width="178" height="50" alt="Support the project on Buy Me a Coffee"></a>

## Contact

[Simon Verbois](https://github.com/simon-verbois) ·
[Project issues](https://github.com/simon-verbois/inkora/issues)

## Acknowledgments

- [Komga](https://komga.org/), the media server Inkora connects to.
- [Readium](https://readium.org/) and [PDFium](https://pdfium.googlesource.com/pdfium/)
  for EPUB and PDF reading.
- [Best-README-Template](https://github.com/othneildrew/Best-README-Template) for the README structure.

<p align="right"><a href="#readme-top">Back to top</a></p>

---

This project is developed with assistance from agentic AI. It is experimental
and may contain errors; please review the code and report any issues you find.
