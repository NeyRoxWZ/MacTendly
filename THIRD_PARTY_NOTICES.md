# Composants tiers

## Inclus dans MacTendly

| Composant | Auteur | Licence | Version | Fichier | Rôle et adaptations |
|---|---|---|---|---|---|
| [Mole](https://github.com/tw93/Mole) | tw93 et contributeurs | GPL-3.0 ([LICENSE](LICENSE)) | commit `32460ce2784f` | `Sources/MacTendlyKit/Resources/rules-mole.json` | Règles de nettoyage, converties en JSON par `scripts/import_mole_rules.py`. La source exacte est notée dans chaque règle. |
| [BinaryAlert](https://github.com/airbnb/binaryalert) | Airbnb | Apache-2.0 ([texte](LICENSES/BinaryAlert-Apache-2.0.txt)) | commit `f979bcfc295a0ab4daa810ee224d4e96c3d45174` | `rules/macos.yara` (livré compressé) | Règles YARA pour macOS, réunies en un fichier ; `import` et `include` retirés ; règle Proton générique écartée. |
| [EFF Large Wordlist](https://www.eff.org/dice) | Electronic Frontier Foundation | [CC BY](https://www.eff.org/copyright) | 7 776 mots | `Sources/MacTendlyKit/Resources/eff_words.txt` | Phrases de passe. Numéros de dés retirés. |

## Téléchargé à la demande, non inclus

| Composant | Auteur | Licence | Version | Rôle |
|---|---|---|---|---|
| [ClamAV](https://www.clamav.net) | Cisco Systems | GPL-2.0 | 1.4.7 (LTS) | Antivirus. Paquet officiel téléchargé si l'utilisateur l'active, vérifié par empreinte SHA-256, lancé comme programme séparé. Les signatures viennent des serveurs de ClamAV. |

## Illustrations

Les illustrations fixes et l’icône de l’app sont des créations originales générées avec ChatGPT
(OpenAI) pour MacTendly. La série en argile satinée reprend l’ordinateur vert validé comme référence
de style. Les petites icônes de la barre latérale sont dessinées pour MacTendly.
Les autres symboles de l’interface utilisent les SF Symbols d’Apple, réservés à ses plateformes.
