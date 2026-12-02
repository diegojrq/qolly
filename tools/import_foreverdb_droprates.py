"""Gera Qolly_LootDex/Data/ForeverRates.lua: chances de drop medidas no WoW Forever.

O LootDex só traz chances do Classic (CMaNGOS). O ForeverDB (ForeverDB.net, GPL-3.0 com um
termo de atribuição, seção 7(b)) tem chances medidas no próprio Forever, que este script
junta, por criatura e item:

  - Data/Loot.lua: os chefes de masmorra e raide, com a chance medida sobre N kills saqueados
    (só as entradas "f", vistas no Forever, com o número de kills);
  - Data/LootCommunity.lua: contagens de drop de outros jogadores (Drop Tables contributors,
    CC BY-SA 4.0, que o ForeverDB repassa sob GPL-3.0), com o número de corpos abertos;
  - Data/Items.lua: o drop principal de cada item quando a chance é do Forever (não do Classic).

Os dois últimos dão o nome da criatura (em inglês), não o ID: o ID sai do catálogo do próprio
LootDex (Qolly_LootDex/Data/Creatures*.lua), pelo nome. Quando há mais de uma medição para o
mesmo par criatura/item, fica a com mais amostras.

A licença pede: manter a linha "-- Data: ForeverDB.net (https://foreverdb.net)" no arquivo
gerado e os créditos (CREDITS.md), incluindo "Drop Tables contributors,
https://github.com/valcheffnet/DropTables" pelas contagens da comunidade.

Uso: python tools/import_foreverdb_droprates.py "<pasta do ForeverDB>"
"""
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOOTDEX = ROOT / "Qolly_LootDex"
OUT = LOOTDEX / "Data" / "ForeverRates.lua"

# Fonte -> código no arquivo gerado.
BOSS, COMMUNITY, ITEM = "b", "c", "i"


def creature_ids():
    """nome (minúsculo) -> [IDs] do catálogo do LootDex."""
    names = defaultdict(list)
    pattern = re.compile(r'^t\[(\d+)\]=.*?\["name"\]="((?:[^"\\]|\\.)*)"', re.M)
    for path in sorted((LOOTDEX / "Data").glob("Creatures*.lua")):
        for npc, name in pattern.findall(path.read_text(encoding="utf-8")):
            names[name.replace('\\"', '"').lower()].append(int(npc))
    return names


def block(text, name):
    start = text.index(f"ns.{name} =") if f"ns.{name} =" in text else text.index(f"ns.{name}=")
    return text[start:]


def main(folder):
    data = Path(folder) / "Data"
    loot_text = (data / "Loot.lua").read_text(encoding="utf-8")
    community_text = (data / "LootCommunity.lua").read_text(encoding="utf-8")
    items_text = (data / "Items.lua").read_text(encoding="utf-8")
    header = loot_text.splitlines()[0]
    if not header.startswith("-- Data: ForeverDB.net"):
        raise SystemExit("cabeçalho de crédito do ForeverDB não encontrado")

    names = creature_ids()
    rates = defaultdict(dict)  # npc -> item -> (pct, amostras, fonte)
    unmatched = set()

    def offer(npc, item, pct, samples, source):
        if pct <= 0 or pct > 100:
            return
        current = rates[npc].get(item)
        if current is None or samples > current[1]:
            rates[npc][item] = (pct, samples, source)

    def by_name(name):
        ids = names.get(name.lower())
        if not ids:
            unmatched.add(name)
        return ids or []

    # Chefes: "item:pct:src[:h[:kills[:seen]]]"
    for npc, loot in re.findall(r'npc = (\d+), name = "(?:[^"\\]|\\.)*", loot = "([^"]*)"', loot_text):
        for entry in loot.split(";"):
            bits = entry.split(":")
            if len(bits) >= 5 and bits[2] == "f" and bits[4].isdigit() and int(bits[4]) > 0:
                offer(int(npc), int(bits[0]), float(bits[1]), int(bits[4]), BOSS)

    # Comunidade: [item]="criatura~chance (centésimos de %)~corpos;..."
    for item, sources in re.findall(r'^\[(\d+)\]="([^"]*)"', block(community_text, "lcItem"), re.M):
        for part in sources.split(";"):
            bits = part.split("~")
            if len(bits) == 3 and bits[1].isdigit() and bits[2].isdigit():
                for npc in by_name(bits[0]):
                    offer(npc, int(item), int(bits[1]) / 100, int(bits[2]), COMMUNITY)

    # Drop principal do item, quando a chance é do Forever: d<fonte>~<x10>~<classic>~<fontes>~<x100>
    for item, facts in re.findall(r'\[(\d+)\]="([^"]*)"', block(items_text, "items")):
        for part in facts.split("|"):
            if not part.startswith("d"):
                continue
            bits = part[1:].split("~")
            if len(bits) >= 5 and bits[2] == "0" and bits[4].isdigit() and int(bits[4]) > 0:
                for npc in by_name(bits[0]):
                    offer(npc, int(item), int(bits[4]) / 100, 0, ITEM)

    def pct(value):
        return f"{value:.2f}".rstrip("0").rstrip(".")

    out = [
        header,
        "-- Gerado por tools/import_foreverdb_droprates.py a partir do ForeverDB (GPL-3.0, com o termo de",
        "-- atribuição da seção 7(b)). Inclui contagens dos Drop Tables contributors",
        "-- (https://github.com/valcheffnet/DropTables, CC BY-SA 4.0, repassadas pelo ForeverDB sob GPL-3.0).",
        "-- Não edite à mão: rode o script de novo. Veja CREDITS.md do Qolly.",
        "-- [criatura] = { [item] = { chance %, amostras (kills/corpos; 0 = não informado), fonte } }",
        "-- fonte: \"b\" chefe (ForeverDB), \"c\" comunidade (Drop Tables), \"i\" drop principal do item (ForeverDB)",
        "local _, LD = ...",
        "",
        "LD.ForeverRates = {",
    ]
    total = 0
    for npc in sorted(rates):
        items = rates[npc]
        flat = ", ".join(f'[{item}] = {{ {pct(p)}, {n}, "{s}" }}' for item, (p, n, s) in sorted(items.items()))
        out.append(f"    [{npc}] = {{ {flat} }},")
        total += len(items)
    out.append("}")
    out.append("")
    OUT.write_text("\n".join(out), encoding="utf-8")
    print(f"ok: {OUT} ({len(rates)} criaturas, {total} chances; {len(unmatched)} nomes sem ID no LootDex)")


if __name__ == "__main__":
    main(sys.argv[1])
