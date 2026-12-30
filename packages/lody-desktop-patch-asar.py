#!/usr/bin/env python3
import json
import os
import sys
from pathlib import Path

root = Path(sys.argv[1])

TRANSLATIONS = {
    "zh_CN": "有可用更新：{{version}}",
    "zh_Hant": "有可用更新：{{version}}",
    "ru": "Доступно обновление: {{version}}",
    "ko": "사용 가능한 업데이트: {{version}}",
    "ja": "アップデートがあります: {{version}}",
    "fr": "Mise à jour disponible : {{version}}",
    "es": "Actualización disponible: {{version}}",
}


def read(path):
    return path.read_text(encoding="utf-8")


def replace_once(path, old, new):
    text = read(path)
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"expected one match in {path}, got {count}: {old[:100]!r}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def find_one(paths, needle):
    matches = [p for p in paths if needle in read(p)]
    if len(matches) != 1:
        raise SystemExit(f"expected one file containing {needle[:80]!r}, got {len(matches)}")
    return matches[0]


main = find_one(
    (root / "out" / "main").rglob("*.js"),
    "electronUpdater.autoUpdater.autoDownload = true;",
)
replace_once(
    main,
    "electronUpdater.autoUpdater.autoDownload = true;",
    "electronUpdater.autoUpdater.autoDownload = false;",
)
replace_once(
    main,
    """    electronUpdater.autoUpdater.on("update-available", (payload2) => {
      const record2 = readObject(payload2);
      const version2 = readNonEmptyString(record2?.version);
      this.downloadedFile = void 0;
      this.setState({
        phase: "downloading",""",
    """    electronUpdater.autoUpdater.on("update-available", (payload2) => {
      const record2 = readObject(payload2);
      const version2 = readNonEmptyString(record2?.version);
      this.downloadedFile = void 0;
      this.setState({
        phase: "available",""",
)

assets = root / "out" / "renderer" / "assets"
about = find_one(assets.glob("*.js"), "function Gs({phase:s,percent:n,t}){")
replace_once(
    about,
    "function Gs({phase:s,percent:n,t}){",
    "function Gs({phase:s,percent:n,availableVersion:o,t}){",
)
replace_once(
    about,
    "function en({phase:s,percent:n,t}){",
    "function en({phase:s,percent:n,availableVersion:o,t}){",
)
replace_once(
    about,
    'return s==="disabled"?e.jsx("span",{className:"x1q1nnnm x1m1qpvi x1a5vy3z",children:t("settings.about.updaterDisabled")}):null}',
    'if(s==="available")return e.jsx("span",{className:"x1q1nnnm x1m1qpvi x1a5vy3z",children:t("settings.about.updateAvailable","Update available: {{version}}",{version:o??""})});return s==="disabled"?e.jsx("span",{className:"x1q1nnnm x1m1qpvi x1a5vy3z",children:t("settings.about.updaterDisabled")}):null}',
)
replace_once(
    about,
    'return s==="disabled"?e.jsx("span",{className:"x3nfvp2 x6s0dn4 x11o8khz x1emfb93 xss6m8b x1k55dmi",children:t("settings.about.updaterDisabled")}):null}',
    'if(s==="available")return e.jsx("span",{className:"x3nfvp2 x6s0dn4 x11o8khz x1emfb93 xss6m8b x1k55dmi",children:t("settings.about.updateAvailable","Update available: {{version}}",{version:o??""})});return s==="disabled"?e.jsx("span",{className:"x3nfvp2 x6s0dn4 x11o8khz x1emfb93 xss6m8b x1k55dmi",children:t("settings.about.updaterDisabled")}):null}',
)
replace_once(
    about,
    "e.jsx(Gs,{phase:A,percent:g.percent,t:s})",
    "e.jsx(Gs,{phase:A,percent:g.percent,availableVersion:g.availableVersion,t:s})",
)
replace_once(
    about,
    "e.jsx(en,{phase:o,percent:t.percent,t:s})",
    "e.jsx(en,{phase:o,percent:t.percent,availableVersion:t.availableVersion,t:s})",
)

patched_locales = 0
for path in sorted(assets.glob("*.js")):
    text = read(path)
    if '"settings.about.upToDate":' not in text:
        continue
    lang = next((code for code in TRANSLATIONS if path.name.startswith(code + "-")), None)
    value = TRANSLATIONS.get(lang, "Update available: {{version}}")
    old = '"settings.about.upToDate":'
    new = '"settings.about.updateAvailable":' + json.dumps(value, ensure_ascii=False) + "," + old
    replace_once(path, old, new)
    patched_locales += 1

if patched_locales == 0:
    raise SystemExit("no translation bundles were patched")

print(f"patched {main.name} and {about.name}, {patched_locales} locale bundles")
