"""Gera Modules/FarmData.lua: o que cada bicho comum larga, para a página Farm da AH.

Fonte: CMaNGOS classic-db (https://github.com/cmangos/classic-db, GPL-3.0), o banco aberto
do mundo do WoW Classic 1.12. É dado do Classic: pode diferir no Forever.

Para cada bicho normal ou elite (sem raros, chefes, vendedores e bichinhos) que nasce em
algum lugar:
  - nome (inglês), níveis, elite, quantos spawns e o ponto onde eles se juntam mais;
  - ouro médio que larga;
  - itens com chance de pelo menos MIN_CHANCE% (com as tabelas de referência), com a
    quantidade média; drop mundial (cada verde com chance minúscula) fica de fora;
  - o mesmo para o esfolamento.
E, para cada item que aparece: preço no vendedor, se vincula ao pegar e a classe.

O Qolly junta isso com os preços do scan da AH em tempo de jogo.

Uso: python tools/import_cmangos_farm.py "<ClassicDB_1_12_1_*.sql.gz ou .sql>"
"""
import gzip
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import import_cmangos_recipe_drops as recipe  # noqa: E402  (leitor dos INSERT do dump)

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Modules" / "FarmData.lua"

MIN_CHANCE = 1.0
CONTINENTS = (0, 1)
# Spawns dentro deste raio (jardas) contam como o mesmo lugar de farm.
CLUSTER = 120
# Tipos de criatura que não são farm: 8 bichinho, 12 mascote, 13 nuvem de gás, 11 totem.
SKIP_TYPES = {8, 11, 12, 13}

recipe.TABLES = ("creature", "creature_template", "creature_loot_template", "reference_loot_template",
                 "skinning_loot_template", "creature_spawn_entry", "item_template")


def effective(entries):
    """entries: [(item, chance, group, mincount, maxcount)].
    Devolve [(item ou ('ref', id), chance %, quantidade média)]: nos grupos, quem tem chance 0
    divide igualmente o que sobra dos 100%."""
    out, groups = [], defaultdict(list)
    for entry in entries:
        (groups[entry[2]] if entry[2] > 0 else out).append(entry)
    for members in groups.values():
        explicit = sum(e[1] for e in members if e[1] > 0)
        zero = [e for e in members if e[1] == 0]
        share = max(0.0, 100.0 - explicit) / len(zero) if zero else 0
        for e in members:
            out.append((e[0], e[1] if e[1] > 0 else share, e[2], e[3], e[4]))
    result = []
    for item, chance, _group, mincount, maxcount in out:
        if chance < 0:  # item de missão
            continue
        if mincount < 0:
            result.append((("ref", -mincount), chance, max(1, maxcount)))
        else:
            result.append((item, chance, (max(1, mincount) + max(1, maxcount, mincount)) / 2))
    return result


def main(path):
    opener = gzip.open if path.endswith(".gz") else open
    creatures, templates, items = [], {}, {}
    tables = {name: defaultdict(list) for name in
              ("creature_loot_template", "reference_loot_template", "skinning_loot_template")}
    spawn_entries = defaultdict(list)
    with opener(path, "rt", encoding="utf-8", errors="replace") as sql:
        for table, f in recipe.rows(sql):
            if table == "creature":
                creatures.append((int(f[0]), int(f[1]), int(f[2]), float(f[4]), float(f[5])))
            elif table == "creature_template":
                templates[int(f[0])] = {
                    "name": f[1], "low": int(f[3]), "high": int(f[4]), "type": int(f[12]),
                    "npcflags": int(f[16]), "rank": int(f[33]),
                    "gold": (int(f[54]) + int(f[55])) / 2, "loot": int(f[56]), "skin": int(f[58]),
                }
            elif table in tables:
                tables[table][int(f[0])].append(
                    (int(f[1]), float(f[2]), int(f[3]), int(f[4]), int(f[5])))
            elif table == "creature_spawn_entry":
                spawn_entries[int(f[0])].append(int(f[1]))
            elif table == "item_template":
                # entry, class, subclass, name, displayid, Quality, Flags, BuyCount, BuyPrice,
                # SellPrice ... bonding (campo 105)
                items[int(f[0])] = {"class": int(f[1]), "quality": int(f[5]), "sell": int(f[9]),
                                    "bop": 1 if int(f[105]) == 1 else 0}

    reference = tables["reference_loot_template"]
    ref_cache = {}

    def from_reference(ref, depth=0):
        """{item: (chance %, quantidade média)} de uma referência."""
        if ref in ref_cache:
            return ref_cache[ref]
        found = {}
        if depth < 5:
            for what, chance, count in effective(reference.get(ref, [])):
                inner_items = (from_reference(what[1], depth + 1) if isinstance(what, tuple)
                               else {what: (100.0, count)})
                rolls = count if isinstance(what, tuple) else 1
                for item, (inner, qty) in inner_items.items():
                    add(found, item, chance / 100 * inner * rolls, qty)
        ref_cache[ref] = found
        return found

    def add(found, item, chance, qty):
        old_chance, old_qty = found.get(item, (0, 0))
        total = old_chance + chance
        found[item] = (total, (old_chance * old_qty + chance * qty) / total if total else qty)

    def from_table(table, loot_id):
        found = {}
        for what, chance, count in effective(table.get(loot_id, [])):
            if isinstance(what, tuple):
                for item, (inner, qty) in from_reference(what[1]).items():
                    add(found, item, chance / 100 * inner * count, qty)
            else:
                add(found, what, chance, count)
        return {item: (min(100.0, c), q) for item, (c, q) in found.items()
                if c >= MIN_CHANCE and item in items}

    spawns = defaultdict(list)
    for guid, entry, map_, x, y in creatures:
        for npc in ([entry] if entry else spawn_entries.get(guid, [])):
            spawns[npc].append((map_, x, y))

    def best_spot(points):
        """O spawn com mais vizinhos a até CLUSTER jardas, e quantos são."""
        best, best_count = None, -1
        sample = points if len(points) <= 400 else points[::len(points) // 400]
        for m, x, y in sample:
            count = sum(1 for m2, x2, y2 in points
                        if m2 == m and (x2 - x) ** 2 + (y2 - y) ** 2 <= CLUSTER ** 2)
            if count > best_count:
                best, best_count = (m, x, y), count
        return best, best_count

    mobs, used = [], set()
    for npc, t in sorted(templates.items()):
        if t["rank"] not in (0, 1) or t["npcflags"] or t["type"] in SKIP_TYPES or npc not in spawns:
            continue
        loot = from_table(tables["creature_loot_template"], t["loot"]) if t["loot"] else {}
        skin = from_table(tables["skinning_loot_template"], t["skin"]) if t["skin"] else {}
        if not loot and not skin and t["gold"] <= 0:
            continue
        world = [p for p in spawns[npc] if p[0] in CONTINENTS]
        if world:
            (m, x, y), near = best_spot(world)
            place = f"{m} {round(x)} {round(y)}"
        else:
            place, near = "", 0
        used.update(loot)
        used.update(skin)
        mobs.append((npc, t, loot, skin, len(spawns[npc]), near, place))

    def lua_string(text):
        return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'

    def flat(found):
        return ", ".join(f"{item}, {round(chance * 10)}, {round(qty * 10)}"
                         for item, (chance, qty) in sorted(found.items()))

    out = [
        "-- Data: CMaNGOS classic-db (https://github.com/cmangos/classic-db), GPL-3.0. Classic 1.12 data: may differ in WoW Forever.",
        "-- Gerado por tools/import_cmangos_farm.py. Não edite à mão: rode o script de novo.",
        "-- mobs:  [bicho] = { nome (inglês), nível mín., nível máx., elite (0/1), cobre médio,",
        "--          spawns, spawns no melhor lugar, \"m x y\" do melhor lugar (vazio: só em masmorra),",
        "--          { item, chance x10, quantidade x10, ... }, { esfolar: item, chance x10, qtd x10, ... } }",
        "--        m é o continente (0 Reinos do Leste, 1 Kalimdor); x, y em coordenadas do mundo.",
        "-- items: [item] = { preço no vendedor (cobre), vincula ao pegar (0/1), classe, qualidade }",
        "local _, Qolly = ...",
        "",
        "Qolly.FarmData = {}",
        "Qolly.FarmData.mobs = {",
    ]
    for npc, t, loot, skin, total, near, place in mobs:
        out.append(f"    [{npc}] = {{ {lua_string(t['name'])}, {t['low']}, {t['high']}, {t['rank']}, "
                   f"{round(t['gold'])}, {total}, {near}, \"{place}\", {{ {flat(loot)} }}, {{ {flat(skin)} }} }},")
    out.append("}")
    out.append("Qolly.FarmData.items = {")
    for item in sorted(used):
        i = items[item]
        out.append(f"    [{item}] = {{ {i['sell']}, {i['bop']}, {i['class']}, {i['quality']} }},")
    out.append("}")
    out.append("")
    OUT.write_text("\n".join(out), encoding="utf-8")
    print(f"ok: {OUT} ({len(mobs)} bichos, {len(used)} itens, {OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main(sys.argv[1])
