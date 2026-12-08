# Third-party notices

## Included with MacTendly

| Component | Author | License | Version | File | Purpose and changes |
|---|---|---|---|---|---|
| [Mole](https://github.com/tw93/Mole) | tw93 and contributors | GPL-3.0 ([license](LICENSE)) | commit `32460ce2784f` | `Sources/MacTendlyKit/Resources/rules-mole.json` | Cleanup rules converted to JSON by `scripts/import_mole_rules.py`. Each rule records its exact source. |
| [BinaryAlert](https://github.com/airbnb/binaryalert) | Airbnb | Apache-2.0 ([license](LICENSES/BinaryAlert-Apache-2.0.txt)) | commit `f979bcfc295a0ab4daa810ee224d4e96c3d45174` | `rules/macos.yara` (shipped in compressed form) | macOS YARA rules combined into one file. Removed `import` and `include` directives and omitted the generic Proton rule. |
| [EFF Large Wordlist](https://www.eff.org/dice) | Electronic Frontier Foundation | [CC BY](https://www.eff.org/copyright) | 7,776 words | `Sources/MacTendlyKit/Resources/eff_words.txt` | Used to generate passphrases. Dice-roll numbers were removed. |

## Downloaded on demand

| Component | Author | License | Version | Purpose |
|---|---|---|---|---|
| [ClamAV](https://www.clamav.net) | Cisco Systems | GPL-2.0 | 1.4.7 (LTS) | On-demand antivirus scanning. When enabled, MacTendly downloads the official package, verifies its SHA-256 checksum, and runs it as a separate program. Signature updates come from ClamAV’s servers. |

## Artwork

The illustrations and app icon are original assets generated with ChatGPT (OpenAI) for MacTendly.
The satin clay series follows the approved green laptop as its visual reference. The small sidebar
icons were created for MacTendly. Other interface symbols use Apple’s SF Symbols, which are limited
to Apple platforms.
