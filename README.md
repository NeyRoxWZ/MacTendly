<div align="center">
  <img src="assets/media/mactendly.png" width="100" height="100" alt="Icône MacTendly">
  <h1>MacTendly</h1>
  <p>Analysez le stockage, repérez les fichiers inutiles et faites le point sur votre Mac.</p>
  <p><a href="https://github.com/NeyRoxWZ/MacTendly/releases/tag/v0.7.0"><strong>Télécharger MacTendly 0.7.0</strong></a> · <a href="#installation">Installation</a> · <a href="#compiler">Compiler</a> · <a href="#english">English</a></p>
  <p>Gratuit et open source · macOS 14 ou ultérieur · 19 langues</p>
  <img src="assets/media/mactendly.gif" width="1000" alt="Aperçu de MacTendly : Analyse intelligente, Nettoyage, Performances et Applications">
</div>

## Ce que vous pouvez faire

| Fonction | Ce que MacTendly vous montre |
| --- | --- |
| **Analyse intelligente** | Un aperçu du nettoyage, de la protection, des performances, des mises à jour et des doublons. |
| **Nettoyage et fichiers** | Les caches et fichiers temporaires, les gros fichiers, les doublons et la carte du stockage. |
| **Protection** | Les réglages de sécurité du Mac, les permissions des applications et une analyse à la demande avec ClamAV si vous l’activez. |
| **Applications et performances** | Les applications installées, leurs mises à jour disponibles, les éléments d’ouverture et les mesures de performance. |
| **Barre des menus** | L’état du Mac, dont le stockage, la mémoire et le réseau, dans un panneau facultatif. |

## Analyse et confidentialité

L’analyse vous laisse examiner les résultats et choisir les actions à appliquer. Avant un retrait, MacTendly revérifie le fichier et protège certains chemins système. Quand le rapport distingue les fichiers mis à la Corbeille de l’espace réellement libéré, fiez-vous à ce second chiffre pour connaître le gain immédiat.

MacTendly fonctionne sans compte, sans publicité et sans télémétrie. Les analyses de fichiers s’effectuent sur le Mac. Les recherches de mises à jour et le téléchargement de ClamAV ou de ses signatures utilisent le réseau. Les dossiers auxquels macOS refuse l’accès peuvent rester en dehors d’une analyse.

## Installation

1. Sur la [page de la version 0.7.0](https://github.com/NeyRoxWZ/MacTendly/releases/tag/v0.7.0), téléchargez `MacTendly-0.7.0.dmg`.
2. Ouvrez le fichier et glissez MacTendly dans **Applications**.
3. Lancez MacTendly depuis **Applications**.

Cette première version publique est une **préversion**. Le binaire contient les versions Apple Silicon et Intel. Les essais ont été effectués sur Apple Silicon. Le fonctionnement sur un Mac Intel reste à confirmer.

L’application est signée localement et sans notarisation Apple. Au premier lancement, macOS peut afficher un avertissement. [Explications d’Apple sur la vérification des apps](https://support.apple.com/fr-fr/102445).

L’empreinte SHA-256 du DMG est fournie sur la même page. Vous pouvez la comparer au résultat de cette commande depuis le dossier où le DMG a été téléchargé.

```bash
shasum -a 256 MacTendly-0.7.0.dmg
```

## Langues

MacTendly suit la langue du système. Vous pouvez aussi choisir la langue de l’application dans ses réglages et la rouvrir pour appliquer votre choix.

Français, anglais, allemand, espagnol, portugais du Brésil, italien, néerlandais, polonais, russe, ukrainien, turc, arabe, hindi, japonais, coréen, chinois simplifié, chinois traditionnel, indonésien et vietnamien.

## Compiler

Le projet utilise Swift et SwiftUI. Installez une version récente de Xcode. Cette version a été compilée avec Xcode 27.2.

```bash
swift test
scripts/build_app.sh
scripts/make_dmg.sh
```

L’application et le DMG sont générés dans `build/`.

## Signaler un problème

Ouvrez un [ticket GitHub](https://github.com/NeyRoxWZ/MacTendly/issues/new) avec votre version de macOS, votre type de Mac et les étapes pour reproduire le problème. Pensez à masquer les noms et chemins personnels avant de joindre une capture ou un journal.

## Licence

MacTendly est distribué sous [GPL-3.0](LICENSE). Les licences et crédits des dépendances et illustrations sont détaillés dans [Composants tiers](THIRD_PARTY_NOTICES.md).

## English

MacTendly is a free, open-source Mac utility for reviewing storage, finding duplicates, checking available app updates and reviewing macOS security settings. A scan shows what it found before you choose any cleanup actions. File scans run locally. Checking for updates and downloading the optional ClamAV engine or its signatures require a network connection.

1. Download `MacTendly-0.7.0.dmg` from the [release page](https://github.com/NeyRoxWZ/MacTendly/releases/tag/v0.7.0).
2. Open the disk image, drag MacTendly to **Applications**, and launch it from there.
3. Choose your language in MacTendly’s settings, or keep the macOS language. Reopen the app to apply a manual language change.

This is a **pre-release** for macOS 14 or later. It contains both Apple Silicon and Intel builds. It was tested on Apple Silicon. Testing on a physical Intel Mac is still pending. The app is locally signed and has not been notarized by Apple, so macOS may display a warning at first launch. [Apple’s explanation of app verification](https://support.apple.com/en-us/102445).

The release page includes the DMG’s SHA-256 checksum. The source code is licensed under [GPL-3.0](LICENSE), with [third-party notices](THIRD_PARTY_NOTICES.md) listed separately.
