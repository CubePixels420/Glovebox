#!/usr/bin/env python3
"""Checks the workshop, writes workshop/index.txt and download/Glovebox-new-test.zip.
Run it after changing anything in workshop/, then commit everything it changed.

  python3 tools/publish.py          write the files
  python3 tools/publish.py --check  only check the mods
"""
import hashlib, os, re, sys, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHOP = os.path.join(ROOT, "workshop")
KINDS = {".gd", ".txt", ".cfg", ".md", ".glb", ".png", ".jpg", ".ogg", ".wav", ".json"}
MOST = 25 * 1024 * 1024

def fail(text):
    sys.exit("Problem: " + text)

def info(path):
    out = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if "=" in line:
                k, v = line.rstrip("\r\n").split("=", 1)
                out[k.strip()] = v.strip().replace("\t", " ")
    return out

def files(folder):
    for base, dirs, names in os.walk(folder):
        dirs.sort()
        for n in sorted(names):
            p = os.path.join(base, n)
            rel = os.path.relpath(p, folder).replace(os.sep, "/")
            if not re.fullmatch(r"[A-Za-z0-9._ /-]+", rel) or ".." in rel:
                fail("rename %s, using only letters, numbers, dots, dashes and spaces" % rel)
            if os.path.splitext(n)[1].lower() not in KINDS:
                fail("%s: this kind of file isn't allowed in a mod" % rel)
            if os.path.getsize(p) > MOST:
                fail("%s is over 25 MB" % rel)
            yield rel, p

def row(kind, owner, rel, p):
    with open(p, "rb") as f:
        return "\t".join([kind, owner, rel, hashlib.sha256(f.read()).hexdigest(), str(os.path.getsize(p))])

def main():
    core = os.path.join(SHOP, "core")
    # Nobody gets a new loader when only one of the two is raised.
    said = re.search(r'const VERSION := "([0-9.]+)"', open(os.path.join(core, "glovebox", "loader.gd"), encoding="utf-8").read())
    if not said or said.group(1) != info(os.path.join(core, "core.txt"))["version"]:
        fail("The version in core/core.txt and VERSION in core/glovebox/loader.gd have to be the same.")
    out = ["glovebox-workshop\t1", "core\t" + info(os.path.join(core, "core.txt"))["version"]]
    packed = []
    for rel, p in files(core):
        if rel != "core.txt":
            out.append(row("corefile", "core", rel, p)); packed.append((rel, p))
    mods = os.path.join(SHOP, "mods")
    for m in sorted(os.listdir(mods)):
        folder = os.path.join(mods, m)
        if not os.path.isdir(folder):
            continue
        if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", m):
            fail("mod folder %s: use small letters, numbers and dashes" % m)
        for need in ("mod.gd", "mod.txt"):
            if not os.path.exists(os.path.join(folder, need)):
                fail("%s has no %s" % (m, need))
        i = info(os.path.join(folder, "mod.txt"))
        for k in ("name", "version", "author", "about"):
            if not i.get(k):
                fail("%s/mod.txt has no %s=" % (m, k))
        if not re.fullmatch(r"\d+(\.\d+){1,2}", i["version"]):
            fail("%s: write the version like 1.0" % m)
        out.append("\t".join(["mod", m, i["version"], i["name"], i["author"], i["about"]]))
        if i.get("part") == "yes":
            out.append("part\t" + m)
        for rel, p in files(folder):
            out.append(row("file", m, rel, p)); packed.append(("glovebox/mods/%s/%s" % (m, rel), p))
    with open(os.path.join(ROOT, "CHANGELOG.md"), encoding="utf-8") as f:
        title = ""
        for line in f:
            if line.startswith("## "):
                title = line[3:].strip()
            elif line.startswith("- ") and title:
                out.append("\t".join(["change", title, line[2:].strip().replace("`", "")]))
    print("%d mods are fine" % sum(1 for x in out if x.startswith("mod\t")))
    if "--check" in sys.argv:
        return
    with open(os.path.join(SHOP, "index.txt"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    with zipfile.ZipFile(os.path.join(ROOT, "download", "Glovebox-new-test.zip"), "w", zipfile.ZIP_DEFLATED) as z:
        for rel, p in packed:
            e = zipfile.ZipInfo(rel, (2026, 1, 1, 0, 0, 0)); e.compress_type = zipfile.ZIP_DEFLATED; e.external_attr = 0o644 << 16
            with open(p, "rb") as f:
                z.writestr(e, f.read())

main()
