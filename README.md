<div align="center">
  <img src="assets/media/mactendly.png" width="100" alt="MacTendly">
  <h1>MacTendly</h1>
  <p>See what’s using space, find files you no longer need, and check the health of your Mac.</p>
  <p><a href="https://github.com/NeyRoxWZ/MacTendly/releases/latest"><strong>Download</strong></a> · <a href="https://neyroxwz.github.io/MacTendly/">Website and demo</a> · <a href="https://github.com/NeyRoxWZ/MacTendly">Source code</a></p>
  <p>Free and open source · macOS 14+ · GPL-3.0</p>
  <a href="https://neyroxwz.github.io/MacTendly/"><img src="assets/media/mactendly.gif" width="920" alt="Smart Scan and review in MacTendly"></a>
</div>

## What it does

| Feature | What MacTendly shows you |
| --- | --- |
| **Smart Scan** | A summary of cleanup opportunities, security settings, performance, available app updates, and duplicates. |
| **Cleanup and files** | Caches, temporary files, large files, duplicates, and a visual map of your storage. |
| **Protection** | macOS security settings, app permissions, and optional on-demand malware scanning with ClamAV. |
| **Applications and performance** | Installed apps, available updates, login items, and performance metrics. |
| **Menu bar** | An optional panel for checking storage, memory, and network activity. |

## Scans and privacy

Review your scan results and choose which cleanup actions to apply. Before removing a file, MacTendly checks it again and protects certain system paths. If the report lists files moved to the Trash separately from disk space reclaimed, use the reclaimed-space figure to see what’s available immediately.

MacTendly runs without an account, ads, or telemetry. File scans run locally on your Mac. Update checks and downloads of ClamAV or its signatures require a network connection. Folders that macOS restricts may be skipped during a scan.

## Installation

1. Download `MacTendly-0.8.1.dmg` from the [release page](https://github.com/NeyRoxWZ/MacTendly/releases/tag/v0.8.1).
2. Open the disk image and drag MacTendly into **Applications**.
3. Launch MacTendly from **Applications**.

The universal build supports Apple Silicon and Intel Macs running macOS 14 or later. It has been tested on Apple Silicon. Testing on a physical Intel Mac is still pending.

The app is locally signed and has not been notarized by Apple. macOS may display a warning on first launch. [Apple’s guide to app verification](https://support.apple.com/en-us/102445).

To verify the download, run this command in the folder containing the DMG and compare the result with the SHA-256 checksum on the release page.

```bash
shasum -a 256 MacTendly-0.8.1.dmg
```

### Homebrew (macOS)

The project’s Homebrew tap installs the macOS app.

```bash
brew tap neyroxwz/mactendly https://github.com/NeyRoxWZ/MacTendly
brew install --cask neyroxwz/mactendly/mactendly
```

## MacTendly updates

MacTendly checks GitHub for a new public release when you first launch the app and then daily while it’s running. You can also check manually in **Settings → About → Check for MacTendly Updates**.

Starting with 0.8.1, click **Install** to download, verify, and install the update from MacTendly. The app attempts to reopen the new version. If macOS asks you to confirm, follow its prompt in **System Settings → Privacy & Security**, then click **Relaunch Now** in MacTendly if needed. If you cancel or the new version fails to open, MacTendly restores the previous version.

If you’re using 0.8.0 or earlier, install 0.8.1 from the DMG once to enable in-app installation for future releases.

## Languages

MacTendly uses your macOS language by default. You can also choose a language in the app’s settings, then reopen MacTendly to apply the change.

Arabic, Brazilian Portuguese, Dutch, English, French, German, Hindi, Indonesian, Italian, Japanese, Korean, Polish, Russian, Simplified Chinese, Spanish, Traditional Chinese, Turkish, Ukrainian, and Vietnamese.

## Build from source

MacTendly is built with Swift and SwiftUI. Install a recent version of Xcode. Version 0.8.1 was built with Xcode 27.2.

```bash
swift test
scripts/build_app.sh
scripts/make_dmg.sh
```

The build scripts write the app and disk image to `build/`.

## Report a problem

[Open a GitHub issue](https://github.com/NeyRoxWZ/MacTendly/issues/new) with your macOS version, Mac model, and steps to reproduce the problem. Remove personal names and file paths from any screenshots or logs you attach.

## Other projects

[Traverse](https://github.com/NeyRoxWZ/traverse) · [FolderHop](https://github.com/NeyRoxWZ/FolderHop)

## License

MacTendly is distributed under the [GPL-3.0 license](LICENSE). See the [third-party notices](THIRD_PARTY_NOTICES.md) for dependency licenses and artwork credits.
