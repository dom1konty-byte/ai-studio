#!/usr/bin/env python3
"""Скачать готовый файл сборки из GitHub Releases и положить его в чат сессии
(в ./downloads/, которая в .gitignore) — Дамир скачает файл прямо из переписки.
  python3 scripts/get_build.py <slug> [apk|ipa|exe|site]
Берёт САМЫЙ СВЕЖИЙ релиз проекта (тег начинается с <slug>), достаёт нужный файл,
качает через REST API (работает в облачной сессии). Печатает путь к файлу."""
import argparse, json, re, subprocess, sys
from pathlib import Path

for _s in (sys.stdout, sys.stderr):
    _s.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parent.parent

# какой файл искать по виду
PICK = {
    "apk": lambda n: n.lower().endswith(".apk"),
    "ipa": lambda n: n.lower().endswith(".ipa"),
    "exe": lambda n: n.lower().endswith(".exe"),
    "site": lambda n: n.lower().endswith((".zip", ".html")),
}


def gh(*a, binary=False):
    r = subprocess.run(["gh", *a], capture_output=True,
                       text=not binary, encoding=None if binary else "utf-8", errors=None if binary else "replace")
    if r.returncode:
        err = (r.stderr if binary else r.stderr) or b""
        sys.exit(f"Ошибка gh {' '.join(a[:3])}…: {(err.decode('utf-8','replace') if isinstance(err,bytes) else err).strip()[:300]}")
    return r.stdout


def repo():
    url = subprocess.run(["git", "remote", "get-url", "origin"], cwd=ROOT,
                         capture_output=True, text=True).stdout.strip()
    m = re.search(r"github\.com[/:]([^/]+)/([^/.]+?)(?:\.git)?$", url)
    if not m:
        sys.exit("Не понял owner/repo из git remote.")
    return f"{m.group(1)}/{m.group(2)}"


p = argparse.ArgumentParser()
p.add_argument("slug")
p.add_argument("kind", nargs="?", default="apk", choices=list(PICK))
a = p.parse_args()
rp = repo()
match = PICK[a.kind]

rels = json.loads(gh("api", f"repos/{rp}/releases", "--paginate"))
# релизы проекта: тег начинается со slug; самый свежий (API отдаёт по дате)
mine = [r for r in rels if r["tag_name"].startswith(a.slug) and not r.get("draft")]
if not mine:
    sys.exit(f"Нет релизов для {a.slug}. Сначала собери проект (его сборка создаёт релиз).")
# выбрать релиз, где есть нужный файл
rel = next((r for r in mine if any(match(x["name"]) for x in r["assets"])), None)
if not rel:
    sys.exit(f"В релизах {a.slug} нет файла вида «{a.kind}». Есть: " +
             ", ".join(sorted({x["name"] for r in mine for x in r["assets"]})))
asset = next(x for x in rel["assets"] if match(x["name"]))

out = ROOT / "downloads"
out.mkdir(exist_ok=True)
dest = out / asset["name"]
data = gh("api", f"repos/{rp}/releases/assets/{asset['id']}", "-H", "Accept: application/octet-stream", binary=True)
dest.write_bytes(data)
mb = len(data) / 1024 / 1024
print(f"Файл в чате: {dest}")
print(f"({asset['name']}, {mb:.1f} МБ, релиз {rel['tag_name']})")
print("Скажи Дамиру: файл приложен в чат — можно скачать прямо из переписки.")
