#!/usr/bin/env python3 -I
"""Importe les règles déclaratives de Mole (https://github.com/tw93/Mole, GPL-3.0).

Usage : scripts/import_mole_rules.py <chemin vers un clone de Mole>
Écrit Sources/MacTendlyKit/Resources/rules-mole.json.

Seuls les appels `safe_clean <chemins> "<description>"` à chemins fixes sous ~/ sont
repris. Les nettoyages procéduraux de Mole (commandes, vérifications de processus)
ne le sont pas : ils sont réécrits à la main dans rules.json ou dans les moteurs.
À relancer à chaque nouvelle version de Mole, puis relire le diff avant de commiter.
"""
import json
import re
import shlex
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sources/MacTendlyKit/Resources/rules-mole.json"

# Couvert par la règle générique user.caches (~/Library/Caches/* hors com.apple.*) ou par rules.json.
SKIP_PREFIXES = ("~/Library/Messages/", "~/Library/Preferences/", "~/Library/Mail/",
                 "~/Movies/", "~/Documents/", "~/Desktop/", "~/Pictures/", "~/Music/")  # données personnelles
AI_HINTS = re.compile(r"(?i)claude|lmstudio|lm studio|openai|chatgpt|cursor|ollama|huggingface")
BROWSERS = re.compile(r"(?i)safari|chrome|edge|arc |arc$|dia |brave|helium|yandex|opera|vivaldi|comet|orion|zen |firefox|qq browser|browseros|webkit")

FR_WORDS = [
    ("crash reports", "rapports de plantage"), ("temp files", "fichiers temporaires"),
    ("temporary files", "fichiers temporaires"), ("container cache", "cache du conteneur"),
    ("container logs", "journaux du conteneur"), ("code cache", "cache de code"),
    ("GPU cache", "cache GPU"), ("shader cache", "cache de shaders"), ("HTTP cache", "cache HTTP"),
    ("app cache", "cache d'application"), ("download cache", "cache de téléchargement"),
    ("thumbnails", "miniatures"), ("logs", "journaux"), ("cache", "cache"), ("old files", "anciens fichiers"),
]


def to_french(desc: str) -> str:
    for en, fr in FR_WORDS:
        if desc.lower().endswith(en.lower()):
            subject = desc[: -len(en)].strip()
            return f"{fr[0].upper()}{fr[1:]} — {subject}" if subject else fr.capitalize()
    return desc


def classify(file: str, path: str, desc: str) -> tuple[str, str]:
    if AI_HINTS.search(path + " " + desc):
        return "aiJunk", "aiCaches"
    if file == "dev.sh":
        return "devJunk", "packageManagers"
    if re.search(r"(?i)\blogs?\b|crash", desc):
        return "systemJunk", "userLogs"
    if BROWSERS.search(desc + " "):
        return "systemJunk", "browserCaches"
    if "/com.apple." in path or "Library/Suggestions" in path or "IdentityCaches" in path:
        return "systemJunk", "systemCaches"
    return "systemJunk", "appCaches"


def main() -> None:
    mole = Path(sys.argv[1]).resolve()
    commit = subprocess.run(["git", "-C", str(mole), "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
    grouped: dict[str, dict] = {}
    for sh in sorted((mole / "lib/clean").glob("*.sh")):
        for n, line in enumerate(sh.read_text(errors="replace").splitlines(), 1):
            s = line.strip()
            if not s.startswith("safe_clean "):
                continue
            s = re.split(r"\s(\|\||&&|;)\s", s)[0]
            try:
                toks = shlex.split(s[len("safe_clean "):])
            except ValueError:
                continue
            if len(toks) < 2 or any("$" in t for t in toks):
                continue
            desc, paths = toks[-1], toks[:-1]
            for p in paths:
                if not p.startswith("~/") or p.startswith(SKIP_PREFIXES):
                    continue
                if p.startswith("~/Library/Caches/") and not p.startswith("~/Library/Caches/com.apple.") \
                        and not AI_HINTS.search(p):
                    continue  # déjà couvert par user.caches
                if AI_HINTS.search(p) and p.startswith("~/Library/Caches/"):
                    continue  # couvert par ai.appCaches
                keep = p.endswith("/*")
                pattern = p[:-2] if keep else p
                category, group = classify(sh.name, p, desc)
                rid = "mole." + re.sub(r"[^a-z0-9]+", "-", desc.lower()).strip("-")
                r = grouped.setdefault(rid, dict(
                    id=rid, version=1, category=category, group=group,
                    title=dict(fr=to_french(desc), en=desc),
                    explanation=dict(fr="Fichiers temporaires recréés automatiquement par l'application ou le système.",
                                     en="Temporary files the app or the system recreates automatically."),
                    consequence=dict(fr="Aucune donnée perdue. L'élément concerné peut être un peu plus lent la prochaine fois.",
                                     en="No data is lost. The item may be a little slower next time."),
                    risk="safe", regenerable=True, mode="delete", preselect=True,
                    paths=[], keepContainer=keep, exclude=[],
                    source=f"Mole (tw93/Mole, GPL-3.0) lib/clean/{sh.name}:{n} @ {commit[:12]}",
                    verified="2026-12-06"))
                r.setdefault("_raw", []).append(p)
                r["keepContainer"] = r["keepContainer"] and keep
    for r in grouped.values():
        # Règle mixte : on garde les « /* » d'origine pour ne jamais supprimer un dossier conteneur.
        raw = r.pop("_raw")
        r["paths"] = list(dict.fromkeys(q[:-2] if r["keepContainer"] else q for q in raw))
    rules = sorted(grouped.values(), key=lambda r: r["id"])
    OUT.write_text(json.dumps({"schemaVersion": 2, "rules": rules}, ensure_ascii=False, indent=1) + "\n")
    print(f"{len(rules)} règles écrites dans {OUT.relative_to(ROOT)} (Mole {commit[:12]})")


if __name__ == "__main__":
    main()
