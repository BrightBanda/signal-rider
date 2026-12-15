#!/usr/bin/env python3
"""Scan the project's GDScript/scenes and write a compact structure map.

Usage:  python3 tools/codemap.py          (run from anywhere)
Output: graphify-out/codemap.md   (human/LLM readable)
        graphify-out/codemap.json (machine readable)

Covers: classes, extends, signals, emits, connects (best-effort type resolution),
class-to-class references, preload/load deps, scene -> script/instance links,
autoloads, main scene. Does NOT analyse logic inside functions.
"""
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCAN_DIRS = ["src", "editor", "tools"]
SKIP_PARTS = {"addons", ".godot", "node_modules"}

RE_CLASS = re.compile(r"^class_name\s+(\w+)", re.M)
RE_EXTENDS = re.compile(r"^extends\s+([\w\.\"/:]+)", re.M)
RE_SIGNAL = re.compile(r"^signal\s+(\w+)\s*(\([^)]*\))?", re.M)
RE_FUNC = re.compile(r"^(?:static\s+)?func\s+(\w+)", re.M)
RE_VAR_TYPED = re.compile(
    r"^\s*(?:@onready\s+|@export\s+)?(?:var|const)\s+(\w+)\s*(?::\s*(\w+)|:=\s*(\w+)\.new\(|=\s*(\w+)\.new\()", re.M)
RE_VAR_PATH = re.compile(r"^\s*@onready\s+var\s+(\w+)\s*(?::\s*(\w+))?\s*(?::?=)\s*(?:\$|get_node\()\"?([\w/%]+)", re.M)
RE_CONNECT = re.compile(r"([\w\.\$%]+?)\.(\w+)\.connect\(\s*([\w\.]+)")
RE_CONNECT_STR = re.compile(r"([\w\.\$%]+?)\.connect\(\s*\"(\w+)\"\s*,\s*([\w\.]+)")
RE_EMIT = re.compile(r"\b(\w+)\.emit\(")
RE_LOAD = re.compile(r"\b(?:preload|load)\(\s*\"(res://[^\"]+)\"")
RE_GROUP = re.compile(r"(?:add_to_group|get_nodes_in_group|is_in_group|call_group)\(\s*\"(\w+)\"")
RE_SCENE_EXT = re.compile(r"\[ext_resource[^\]]*type=\"(\w+)\"[^\]]*path=\"([^\"]+)\"[^\]]*id=\"([^\"]+)\"")
RE_SCENE_EXT2 = re.compile(r"\[ext_resource[^\]]*path=\"([^\"]+)\"[^\]]*type=\"(\w+)\"")


def files(suffix):
    for d in SCAN_DIRS:
        base = ROOT / d
        if not base.exists():
            continue
        for p in sorted(base.rglob(f"*{suffix}")):
            if not SKIP_PARTS & set(p.parts):
                yield p


def rel(p):
    return str(p.relative_to(ROOT))


def strip_comments(src):
    return "\n".join(l.split("#", 1)[0] if "#" in l and '"' not in l else l for l in src.splitlines())


def main():
    scripts = {}
    for p in files(".gd"):
        src = p.read_text(errors="replace")
        code = strip_comments(src)
        m = RE_CLASS.search(code)
        scripts[rel(p)] = {
            "class": m.group(1) if m else None,
            "extends": (RE_EXTENDS.search(code) or [None, None])[1],
            "lines": src.count("\n") + 1,
            "signals": [(s, a or "") for s, a in RE_SIGNAL.findall(code)],
            "funcs": RE_FUNC.findall(code),
            "code": code,
        }

    classes = {s["class"]: path for path, s in scripts.items() if s["class"]}
    # file stem -> path for scripts without class_name
    path_by_res = {"res://" + path: path for path in scripts}

    uses = defaultdict(set)      # path -> classes it mentions
    connects = []                # (script, emitter_expr, emitter_type, signal, handler)
    emits = defaultdict(list)    # path -> [signal names emitted]
    loads = defaultdict(set)
    groups = defaultdict(lambda: {"in": set(), "use": set()})

    class_re = re.compile(r"\b(" + "|".join(map(re.escape, classes)) + r")\b") if classes else None

    for path, s in scripts.items():
        code = s["code"]
        if class_re:
            for c in set(class_re.findall(code)):
                if c != s["class"]:
                    uses[path].add(c)
        # var name -> type
        vtypes = {}
        for name, t1, t2, t3 in RE_VAR_TYPED.findall(code):
            vtypes[name] = t1 or t2 or t3
        for name, t, _ in RE_VAR_PATH.findall(code):
            if t:
                vtypes[name] = t
        own_signals = {sig for sig, _ in s["signals"]}
        for em, sig, handler in RE_CONNECT.findall(code):
            base = em.split(".")[0]
            etype = vtypes.get(base) if base not in ("self",) else s["class"]
            if em in ("", ):
                etype = s["class"]
            connects.append((path, em, etype, sig, handler))
        for em, sig, handler in RE_CONNECT_STR.findall(code):
            etype = vtypes.get(em.split(".")[0])
            connects.append((path, em, etype, sig, handler))
        emits[path] = sorted({e for e in RE_EMIT.findall(code) if e in own_signals or True})
        for res in RE_LOAD.findall(code):
            loads[path].add(res)
        for g in RE_GROUP.findall(code):
            groups[g]["in" if "add_to_group" in code else "use"].add(path)

    # scenes
    scenes = {}
    for p in files(".tscn"):
        src = p.read_text(errors="replace")
        ext = {}
        for line in src.splitlines():
            if line.startswith("[ext_resource"):
                path = re.search(r'path="([^"]+)"', line)
                typ = re.search(r'type="(\w+)"', line)
                rid = re.search(r'id="([^"]+)"', line)
                if path and rid:
                    ext[rid.group(1)] = (typ.group(1) if typ else "?", path.group(1))
        script_paths = [pth for t, pth in ext.values() if t == "Script"]
        instances = [pth for t, pth in ext.values() if t == "PackedScene"]
        scenes[rel(p)] = {"scripts": script_paths, "instances": instances}
    # also scenes outside SCAN_DIRS root-level (none expected)

    proj = (ROOT / "project.godot").read_text(errors="replace")
    main_scene = (re.search(r'run/main_scene="([^"]+)"', proj) or [None, None])[1]
    autoloads = re.findall(r'^(\w+)="\*?(res://[^"]+)"', proj.split("[autoload]")[1].split("\n[")[0], re.M) if "[autoload]" in proj else []

    # ---- write markdown
    out = []
    w = out.append
    w("# Signal Rider code map\n")
    w("_Generated by `tools/codemap.py`. Rerun after code changes. Covers structure only, not function logic._\n")
    w(f"- Main scene: `{main_scene}`")
    w("- Autoloads: " + (", ".join(f"`{n}` → `{p}`" for n, p in autoloads) or "none") + "\n")

    def section(title, prefixes):
        rows = [(p, s) for p, s in scripts.items() if any(p.startswith(x) for x in prefixes)]
        if not rows:
            return
        w(f"## {title}\n")
        for p, s in rows:
            name = s["class"] or Path(p).stem
            w(f"### {name}  — `{p}` ({s['lines']}l, extends {s['extends']})")
            if s["signals"]:
                w("- signals: " + ", ".join(f"`{n}{a}`" for n, a in s["signals"]))
            dep = sorted(uses.get(p, []))
            if dep:
                w("- references: " + ", ".join(dep))
            if loads.get(p):
                w("- loads: " + ", ".join(f"`{x.replace('res://', '')}`" for x in sorted(loads[p])))
            w(f"- funcs: {len(s['funcs'])}")
            w("")

    section("Core", ["src/core/"])
    section("Player", ["src/player/"])
    section("World", ["src/world/", "src/tracks/"])
    section("UI", ["src/ui/"])
    section("Chart editor", ["editor/"])

    w("## Signal wiring (emitter → signal → handler in script)\n")
    w("Type resolution is best-effort; `?` means the emitter's type wasn't declared.\n")
    w("| script | emitter | signal | handler |")
    w("|---|---|---|---|")
    for path, em, et, sig, h in connects:
        if path.startswith("tools/"):
            continue
        w(f"| {Path(path).name} | {em}{f' ({et})' if et else ' (?)'} | {sig} | {h} |")
    w("")

    w("## Class dependency edges (A references B)\n")
    for path in sorted(uses):
        if path.startswith("tools/"):
            continue
        name = scripts[path]["class"] or Path(path).stem
        w(f"- {name} → {', '.join(sorted(uses[path]))}")
    w("")

    w("## Scenes\n")
    for sp, d in scenes.items():
        sc = ", ".join(Path(x).name for x in d["scripts"]) or "-"
        ins = ", ".join(Path(x).name for x in d["instances"]) or "-"
        w(f"- `{sp}`: scripts [{sc}] instances [{ins}]")
    w("")

    if groups:
        w("## Groups\n")
        for g, d in groups.items():
            w(f"- `{g}`: {', '.join(sorted(d['in'] | d['use']))}")
        w("")

    w("## Tests / tools\n")
    for p, s in scripts.items():
        if p.startswith("tools/"):
            w(f"- `{p}` ({s['lines']}l)")

    od = ROOT / "graphify-out"
    od.mkdir(exist_ok=True)
    (od / "codemap.md").write_text("\n".join(out))
    json_scripts = {p: {k: v for k, v in s.items() if k != "code"} for p, s in scripts.items()}
    (od / "codemap.json").write_text(json.dumps({
        "main_scene": main_scene, "autoloads": autoloads, "scripts": json_scripts,
        "connects": connects, "uses": {k: sorted(v) for k, v in uses.items()},
        "scenes": scenes}, indent=1))
    print(f"wrote {od/'codemap.md'} ({len(scripts)} scripts, {len(scenes)} scenes, {len(connects)} connects)")


if __name__ == "__main__":
    sys.exit(main())
