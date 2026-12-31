#!/usr/bin/env python3
"""Packs Glovebox and all of its mods into one mod for the TLD mod loader (github.com/TLDModding/tld-mod-loader).

    python3 tools/pack.py            -> out/CubePixels420-Glovebox.zip and out/fingerprints.txt
    python3 tools/pack.py --put      the same, and puts them on the branch "tldworkshop", where the link in TLDWORKSHOP.md points

The branch only ever holds the newest one, so the repository doesn't grow by 20 MB with every version.

Every script gets a line that says who made it, and every model says it in its own data. The files in workshop/ stay as they are.
"""
import hashlib, json, os, re, struct, subprocess, sys, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHOP = os.path.join(ROOT, "workshop")
OUT = os.path.join(ROOT, "out")
LEFT_OUT = ["hose-mod"]     # the TLD Workshop's rules don't allow it. share.gd has the same list
ID = "CubePixels420-Glovebox"
HOME = "https://github.com/CubePixels420/Glovebox"
MADE = "Glovebox for The Long Drive, made by CubePixels420. " + HOME
# Models that have something of somebody else in them. Their maker has to stay named.
OTHERS = {"fast-parts/wheels.glb": " The NT03 rim is from Enkei Nt03+m Wheels by flathat3d, sketchfab.com/flathat3d, CC BY 4.0."}

MAIN = '''extends Node
# Starts Glovebox. If Glovebox's own app has put it in the game too, that one stays and this one does nothing.

var _own := false

func _init() -> void:
	_own = not ProjectSettings.has_setting("autoload/Glovebox")
	if not _own:
		return
	ProjectSettings.set_setting("glovebox/packed", true)
	# With an older Glovebox folder still in the game's folder, those files would win over the ones in this zip. Mounted once more
	# like this, the zip's own files win. It only holds Glovebox's files, so nothing of the game or of other mods is touched.
	var m: Variant = ModLoaderStore.mod_data.get("CubePixels420-Glovebox")
	if m and str(m.zip_path) != "":
		ProjectSettings.load_resource_pack(str(m.zip_path), true)

func _ready() -> void:
	if not _own or get_tree().root.has_node(^"Glovebox"):
		print("[Glovebox] The Glovebox app has already put it in the game, so the one from the mod loader stays off.")
		return
	var g: Node = (load("res://glovebox/loader.gd") as GDScript).new()
	g.name = "Glovebox"
	get_tree().root.add_child.call_deferred(g)
'''


def version():
    v = re.search(r'const VERSION := "([\d.]+)"', open(os.path.join(SHOP, "core/glovebox/loader.gd"), encoding="utf-8").read()).group(1)
    return v if v.count(".") == 2 else v + ".0"


def model(b, name):
    """The maker goes in the model's own header, and once more on its last mesh."""
    assert b[:4] == b"glTF", name
    n = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + n])
    j["asset"]["copyright"] = MADE + OTHERS.get(name, "")
    if j.get("meshes") and name not in OTHERS:
        e = j["meshes"][-1].setdefault("extras", {})
        if isinstance(e, dict):
            e["made_by"] = "CubePixels420"
    t = json.dumps(j, separators=(",", ":"), ensure_ascii=False).encode()
    t += b" " * (-len(t) % 4)
    rest = b[20 + n:]
    return b"glTF" + struct.pack("<II", 2, 20 + len(t) + len(rest)) + struct.pack("<I", len(t)) + b"JSON" + t + rest


def files():
    core = os.path.join(SHOP, "core/glovebox")
    for f in sorted(os.listdir(core)):
        if f != "README.txt":
            yield "glovebox/" + f, os.path.join(core, f), f
    mods = os.path.join(SHOP, "mods")
    for d, ds, fs in os.walk(mods):
        ds[:] = sorted(x for x in ds if d != mods or x not in LEFT_OUT)
        for f in sorted(fs):
            p = os.path.join(d, f)
            r = os.path.relpath(p, mods).replace(os.sep, "/")
            yield "glovebox/mods/" + r, p, r


def main():
    os.makedirs(OUT, exist_ok=True)
    v = version()
    got = {
        "glovebox/packed.txt": ("Glovebox runs inside another mod loader, from this file. It keeps its log, music and saved cars in user://glovebox.\nmods=%s\n"
                                % ",".join(sorted(set(os.listdir(os.path.join(SHOP, "mods"))) - set(LEFT_OUT)))).encode(),
        "mods-unpacked/%s/mod_main.gd" % ID: ("# " + MADE + "\n" + MAIN).encode(),
        "mods-unpacked/%s/manifest.json" % ID: json.dumps({
            "name": "Glovebox", "namespace": "CubePixels420", "version_number": v,
            "description": "A menu with cars, a helicopter, a plane, police, trailers, maps, parts and more, made for multiplayer. Everyone in the game needs it.",
            "website_url": HOME, "dependencies": [],
            "extra": {"godot": {"authors": ["CubePixels420"], "compatible_mod_loader_version": ["1.0.0"], "compatible_game_version": ["2026.12.31"]}},
        }, indent="\t").encode() + b"\n",
    }
    credits = [MADE, ""]
    for to, p, r in files():
        b = open(p, "rb").read()
        if r.endswith(".gd"):
            b = ("# " + MADE + "\n").encode() + b
        elif r.endswith(".glb"):
            b = model(b, r)
        elif r.endswith("/mod.txt"):
            credits += [r[:-8] + ": " + l[8:] for l in b.decode().splitlines() if l.startswith("credits=")]
        got[to] = b
    got["glovebox/CREDITS.txt"] = ("\n".join(credits) + "\nwindow-banner: the fonts and their license are in mods/window-banner/CREDITS.txt\n").encode()
    zp = os.path.join(OUT, ID + ".zip")
    with zipfile.ZipFile(zp, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for n in sorted(got):
            i = zipfile.ZipInfo(n, (2000, 1, 1, 0, 0, 0))    # the same files always give the same zip
            i.compress_type = zipfile.ZIP_STORED if n.endswith((".png", ".jpg", ".ogg")) else zipfile.ZIP_DEFLATED
            z.writestr(i, got[n])
    with open(os.path.join(OUT, "fingerprints.txt"), "w", newline="\n") as f:
        f.write("%s %s\n%s\n\n" % (ID, v, MADE))
        f.write("%s  %s.zip\n" % (hashlib.sha256(open(zp, "rb").read()).hexdigest(), ID))
        for n in sorted(got):
            f.write("%s  %s\n" % (hashlib.sha256(got[n]).hexdigest(), n))
    print("%s %s, %d files, %.1f MB" % (ID, v, len(got), os.path.getsize(zp) / 1e6))


def put():
    git = lambda *a, **k: subprocess.run(["git", "-C", ROOT, *a], check=True, capture_output=True, text=True, **k).stdout.strip()
    rows = "".join("100644 blob %s\t%s\n" % (git("hash-object", "-w", os.path.join(OUT, f)), f) for f in sorted([ID + ".zip", "fingerprints.txt"]))
    c = git("commit-tree", git("mktree", input=rows), "-m", "Glovebox %s for the TLD mod loader" % version())
    git("push", "-f", "origin", c + ":refs/heads/tldworkshop")
    print("on the branch tldworkshop:", c[:10])


if __name__ == "__main__":
    main()
    if "--put" in sys.argv:
        put()
