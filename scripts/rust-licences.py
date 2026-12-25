#!/usr/bin/env python3
"""The licences of the Rust crates the game's library is made of, as one
text for a build to carry (scripts/build-release.sh, flake.nix).

    cargo metadata --format-version 1 --locked --filter-platform TARGET \\
        | scripts/rust-licences.py polot-godot > Rust-crates.txt

Reads what cargo knows (no other tool: cargo-about and cargo-license are not
always at hand) and lists every crate that `polot-godot` depends on to be
built into it, each with its version, licence and home, then the licence
texts found in the crates' own sources, each text once with the crates it
came with. Crates that are only used while building (build scripts and
tests) are left out: nothing of them is in the library. Macro crates are
in: what they write is.

Fails if there is nothing to list or a crate names no licence at all, so
that a build does not go out with an empty notice.
"""
import hashlib
import json
import os
import re
import sys

TEXT = re.compile(r"^(licen[sc]e|copying|copyright|notice|unlicense|authors)([-._].*)?$", re.I)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    root_name = sys.argv[1]
    meta = json.load(sys.stdin)
    packages = {p["id"]: p for p in meta["packages"]}
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    roots = [p["id"] for p in meta["packages"] if p["name"] == root_name and p["source"] is None]
    if len(roots) != 1:
        print(f"rust-licences: no crate of this workspace is called {root_name}", file=sys.stderr)
        return 1

    # Everything reached through ordinary dependencies.
    seen = set()
    todo = [roots[0]]
    while todo:
        at = todo.pop()
        if at in seen:
            continue
        seen.add(at)
        for dep in nodes[at]["deps"]:
            if any(kind["kind"] is None for kind in dep["dep_kinds"]):
                todo.append(dep["pkg"])
    # Not this project's own crates: those are under its own licence.
    crates = sorted((packages[i] for i in seen if packages[i]["source"] is not None),
                    key=lambda p: (p["name"].lower(), p["version"]))
    if not crates:
        print("rust-licences: cargo names no crates: nothing to list", file=sys.stderr)
        return 1

    texts = {}  # hash -> [text, [crate, ...]]
    without_text = []
    nameless = []
    for p in crates:
        label = f'{p["name"]} {p["version"]}'
        folder = os.path.dirname(p["manifest_path"])
        files = []
        if p.get("license_file"):
            files.append(os.path.join(folder, p["license_file"]))
        try:
            for name in sorted(os.listdir(folder)):
                path = os.path.join(folder, name)
                if TEXT.match(name) and os.path.isfile(path) and path not in files:
                    files.append(path)
        except OSError:
            pass
        found = False
        for path in files:
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    text = f.read().replace("\r\n", "\n").strip()
            except OSError:
                continue
            if not text:
                continue
            found = True
            key = hashlib.sha256(" ".join(text.split()).encode()).hexdigest()
            texts.setdefault(key, [text, []])[1].append(f"{label} ({os.path.basename(path)})")
        if not found:
            without_text.append(label)
        if not p.get("license") and not found:
            nameless.append(label)
    if nameless:
        print("rust-licences: these crates name no licence and bring no licence text: "
              + ", ".join(nameless), file=sys.stderr)
        return 1

    out = sys.stdout
    out.write(f"The Rust crates built into POLOT's library ({root_name}), {len(crates)} of them,\n"
              "as cargo lists them, with the licence each names.\n\n"
              "The Rust standard library is in it too: (c) The Rust Project\n"
              "contributors, MIT or Apache-2.0 (https://www.rust-lang.org/policies/licenses);\n"
              "both texts are below, with the crates that share them.\n\n")
    width = max(len(f'{p["name"]} {p["version"]}') for p in crates)
    for p in crates:
        label = f'{p["name"]} {p["version"]}'
        out.write(f'{label.ljust(width)}  {p.get("license") or "see its licence text below"}\n')
        home = p.get("repository") or p.get("homepage")
        if home:
            out.write(f'{"".ljust(width)}  {home}\n')
        authors = [a for a in p.get("authors") or [] if a]
        if authors:
            out.write(f'{"".ljust(width)}  by {", ".join(authors)}\n')
    if without_text:
        out.write("\nWithout a licence text in their own source (the licence named above holds):\n  "
                  + "\n  ".join(without_text) + "\n")
    out.write("\n\nThe licence texts the crates come with\n")
    for text, owners in sorted(texts.values(), key=lambda t: (-len(t[1]), t[1][0])):
        out.write("\n" + "=" * 78 + "\n")
        out.write("From:\n")
        for owner in owners:
            out.write(f"  {owner}\n")
        out.write("-" * 78 + "\n" + text + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
