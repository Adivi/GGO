#!/usr/bin/env python3
"""Genera GGO.rbxlx (place file di Roblox Studio) a partire dagli script in src/.

Uso (dalla radice del repository):
    python3 tools/build_place.py

Cosa contiene il file:
  - tutti gli script di src/ nei servizi giusti (ReplicatedStorage, ServerScriptService,
    StarterPlayer > StarterPlayerScripts); i file .server.lua diventano Script, .client.lua
    LocalScript e .lua ModuleScript;
  - Players.CharacterAutoLoads = false (le spawn le gestisce MatchManager);
  - una mappa di prova SEGNAPOSTO: piano di 1000x1000 stud, coperture sparse (muri e casse)
    e una piattaforma lobby con il suo punto di spawn lontano dalla mappa. Sostituiscila con
    la tua città quando è pronta: cancella la cartella TestMap e la piattaforma Lobby.

Ogni volta che modifichi gli script in src/, rilancia questo comando per rigenerare il file.
In alternativa puoi usare Rojo con default.project.json (rojo build -o GGO.rbxlx).
"""
import os
import random
import sys
from xml.sax.saxutils import escape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src")
OUT = os.path.join(ROOT, "GGO.rbxlx")

_counter = 0


def ref():
    global _counter
    _counter += 1
    return f"RBX{_counter:032X}"


def vec3(name, x, y, z):
    return f'<Vector3 name="{name}"><X>{x}</X><Y>{y}</Y><Z>{z}</Z></Vector3>'


def cframe(x, y, z, rot90=False):
    r = (0, 0, 1, 0, 1, 0, -1, 0, 0) if rot90 else (1, 0, 0, 0, 1, 0, 0, 0, 1)
    names = ("R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22")
    rot = "".join(f"<{n}>{v}</{n}>" for n, v in zip(names, r))
    return f'<CoordinateFrame name="CFrame"><X>{x}</X><Y>{y}</Y><Z>{z}</Z>{rot}</CoordinateFrame>'


def item(cls, name, props, children, indent):
    t = "\t" * indent
    out = [f'{t}<Item class="{cls}" referent="{ref()}">', f"{t}\t<Properties>"]
    out.append(f'{t}\t\t<string name="Name">{escape(name)}</string>')
    out += [f"{t}\t\t{p}" for p in props]
    out.append(f"{t}\t</Properties>")
    out += children
    out.append(f"{t}</Item>")
    return "\n".join(out)


def lua_item(path, indent):
    base = os.path.basename(path)
    if base.endswith(".server.lua"):
        cls, name = "Script", base[: -len(".server.lua")]
    elif base.endswith(".client.lua"):
        cls, name = "LocalScript", base[: -len(".client.lua")]
    else:
        cls, name = "ModuleScript", base[: -len(".lua")]

    with open(path, encoding="utf-8") as f:
        source = f.read()
    if "]]>" in source:
        sys.exit(f"{base}: contiene ']]>' e non può stare in un blocco CDATA")

    props = []
    if cls != "ModuleScript":
        props.append('<bool name="Disabled">false</bool>')
    props.append(f'<ProtectedString name="Source"><![CDATA[{source}]]></ProtectedString>')
    return item(cls, name, props, [], indent)


def scripts_in(*parts, indent):
    folder = os.path.join(SRC, *parts)
    if not os.path.isdir(folder):
        return []
    return [lua_item(os.path.join(folder, f), indent) for f in sorted(os.listdir(folder)) if f.endswith(".lua")]


def part(cls, name, size, pos, brick_color, indent, rot90=False, extra=()):
    x, y, z = pos
    props = [
        '<bool name="Anchored">true</bool>',
        f'<int name="BrickColor">{brick_color}</int>',
        cframe(x, y, z, rot90),
        # alcune versioni di Studio leggono "size", altre "Size": le scriviamo entrambe
        vec3("size", *size),
        vec3("Size", *size),
    ]
    props += list(extra)
    return item(cls, name, props, [], indent)


def test_map(indent):
    rng = random.Random(7)  # seed fisso: la mappa di prova è sempre la stessa
    children = []
    for i in range(1, 71):
        while True:
            x, z = rng.uniform(-380, 380), rng.uniform(-380, 380)
            if x * x + z * z <= 380 * 380:
                break
        if rng.random() < 0.5:
            size = (round(rng.uniform(18, 40), 1), 8, 3)
            name, rot = f"Wall{i}", rng.random() < 0.5
        else:
            size = (round(rng.uniform(8, 14), 1), round(rng.uniform(5, 8), 1), round(rng.uniform(8, 14), 1))
            name, rot = f"Crate{i}", False
        children.append(
            part("Part", name, size, (round(x, 1), size[1] / 2, round(z, 1)), rng.choice((199, 194, 26)), indent + 1, rot)
        )
    return item("Folder", "TestMap", [], children, indent)


def build():
    ind = 1
    workspace_children = [
        part("Part", "Baseplate", (1000, 1, 1000), (0, -0.5, 0), 199, ind + 1),
        test_map(ind + 1),
        # lobby lontana dalla mappa, così lo spawn in partita non finisce mai sulla piattaforma
        part("Part", "LobbyPlatform", (80, 2, 80), (1000, 50, 0), 194, ind + 1),
        part(
            "SpawnLocation",
            "LobbySpawn",
            (12, 1, 12),
            (1000, 51.5, 0),
            23,
            ind + 1,
            extra=(
                '<bool name="Neutral">true</bool>',
                '<int name="Duration">0</int>',
                '<bool name="AllowTeamChangeOnTouch">false</bool>',
            ),
        ),
    ]

    services = [
        item("Workspace", "Workspace", [], workspace_children, ind),
        item("Players", "Players", ['<bool name="CharacterAutoLoads">false</bool>'], [], ind),
        item("ReplicatedStorage", "ReplicatedStorage", [], scripts_in("ReplicatedStorage", indent=ind + 1), ind),
        item("ServerScriptService", "ServerScriptService", [], scripts_in("ServerScriptService", indent=ind + 1), ind),
        item(
            "StarterPlayer",
            "StarterPlayer",
            [],
            [
                item(
                    "StarterPlayerScripts",
                    "StarterPlayerScripts",
                    [],
                    scripts_in("StarterPlayer", "StarterPlayerScripts", indent=ind + 2),
                    ind + 1,
                )
            ],
            ind,
        ),
    ]

    header = (
        '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">\n'
        '\t<Meta name="ExplicitAutoJoints">true</Meta>\n'
        "\t<External>null</External>\n"
        "\t<External>nil</External>\n"
    )
    return header + "\n".join(services) + "\n</roblox>\n"


if __name__ == "__main__":
    xml = build()
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(xml)
    print(f"Scritto {OUT} ({len(xml) // 1024} KB, {_counter} oggetti)")
