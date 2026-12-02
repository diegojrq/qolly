"""Gera Modules/ZoneRecipeDrops.lua: quem dropa cada receita e onde esses bichos nascem.

Fonte: CMaNGOS classic-db (https://github.com/cmangos/classic-db, GPL-3.0), o banco aberto
do mundo do WoW Classic 1.12 — o mesmo que o ForeverDB usa para os drops e spawns do Classic.
O script lê o dump completo (Full_DB/ClassicDB_*.sql.gz) e tira só o recorte das receitas que
estão em Modules/ZoneRecipesData.lua (rode tools/import_foreverdb_recipes.py antes):

  - drops: as tabelas de loot dos bichos (creature_loot_template, com as referências de
    reference_loot_template) com a chance de cada um;
  - bichos: nome (inglês), níveis e onde nascem (creature e creature_spawn_entry), em
    coordenadas do mundo; o Qolly converte para o mapa da zona em tempo de jogo, com o
    próprio cliente (C_Map).

Receita que cai de bicho demais (drop mundial) fica de fora, e só entram os spawns nos dois
continentes (masmorras não têm zona no mapa). É dado do Classic: pode diferir no Forever.

Uso: python tools/import_cmangos_recipe_drops.py "<ClassicDB_1_12_1_*.sql.gz ou .sql>"
"""
import gzip
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RECIPES = ROOT / "Modules" / "ZoneRecipesData.lua"
OUT = ROOT / "Modules" / "ZoneRecipeDrops.lua"

# Receita que cai de mais bichos que isto é drop mundial.
WORLD_DROP = 20
# Continentes (mapas do servidor): 0 Reinos do Leste, 1 Kalimdor.
CONTINENTS = (0, 1)
# Spawns a menos que isto (jardas) um do outro viram um ponto só.
GRID = 15

TABLES = ("creature", "creature_template", "creature_loot_template",
          "reference_loot_template", "creature_spawn_entry")
TUPLE = re.compile(r"\(((?:'(?:[^'\\]|\\.)*'|[^'()])*)\)")
FIELD = re.compile(r"'((?:[^'\\]|\\.)*)'|([^,]+)")


def rows(sql_lines):
    """[(tabela, [campos])] dos INSERT das tabelas que interessam."""
    wanted = {f"INSERT INTO `{t}` VALUES ": t for t in TABLES}
    for line in sql_lines:
        if not line.startswith("INSERT INTO `"):
            continue
        head = line[:line.index("VALUES ") + 7]
        table = wanted.get(head)
        if not table:
            continue
        for match in TUPLE.finditer(line, len(head)):
            fields = []
            for field in FIELD.finditer(match.group(1)):
                if field.group(1) is not None:
                    fields.append(re.sub(r"\\(.)", r"\1", field.group(1)))
                else:
                    fields.append(field.group(2).strip())
            yield table, fields


def recipe_items():
    text = RECIPES.read_text(encoding="utf-8")
    block = text[text.index("Qolly.RecipeData.recipes"):text.index("Qolly.RecipeData.vendors")]
    return {int(item) for item in re.findall(r"^\s*\[(\d+)\] = \{", block, re.M)}


def group_chances(entries):
    """entries: [(item, chance, group, ref, maxcount)] de uma tabela de loot.
    Devolve [(item ou ('ref', id), chance %, rolagens)] com a chance efetiva de cada linha:
    nos grupos, quem tem chance 0 divide igualmente o que sobra dos 100%."""
    out = []
    groups = defaultdict(list)
    for entry in entries:
        if entry[2] > 0:
            groups[entry[2]].append(entry)
        else:
            out.append(entry)
    for members in groups.values():
        explicit = sum(e[1] for e in members if e[1] > 0)
        zero = [e for e in members if e[1] == 0]
        share = max(0.0, 100.0 - explicit) / len(zero) if zero else 0
        for e in members:
            out.append((e[0], e[1] if e[1] > 0 else share, e[2], e[3], e[4]))
    result = []
    for item, chance, _group, ref, maxcount in out:
        if chance < 0:  # item de missão
            continue
        if ref:
            result.append((("ref", ref), chance, max(1, maxcount)))
        else:
            result.append((item, chance, 1))
    return result


def main(path):
    items = recipe_items()
    opener = gzip.open if path.endswith(".gz") else open
    creatures, templates = [], {}
    loot, reference = defaultdict(list), defaultdict(list)
    spawn_entries = defaultdict(list)
    with opener(path, "rt", encoding="utf-8", errors="replace") as sql:
        for table, f in rows(sql):
            if table == "creature":
                creatures.append((int(f[0]), int(f[1]), int(f[2]), float(f[4]), float(f[5])))
            elif table == "creature_template":
                # Entry, Name, SubName, MinLevel, MaxLevel ... LootId (57.º campo)
                templates[int(f[0])] = (f[1], int(f[3]), int(f[4]), int(f[56]))
            elif table in ("creature_loot_template", "reference_loot_template"):
                entry, item, chance, group, mincount, maxcount = (
                    int(f[0]), int(f[1]), float(f[2]), int(f[3]), int(f[4]), int(f[5]))
                ref = -mincount if mincount < 0 else 0
                (loot if table == "creature_loot_template" else reference)[entry].append(
                    (item, chance, group, ref, maxcount))
            elif table == "creature_spawn_entry":
                spawn_entries[int(f[0])].append(int(f[1]))

    # Chance (%) de cada receita numa tabela de referência, com referências dentro de referências.
    ref_cache = {}

    def from_reference(ref, depth=0):
        if ref in ref_cache:
            return ref_cache[ref]
        found = {}
        if depth < 5:
            for what, chance, rolls in group_chances(reference.get(ref, [])):
                if isinstance(what, tuple):
                    for item, inner in from_reference(what[1], depth + 1).items():
                        found[item] = found.get(item, 0) + chance / 100 * inner * rolls
                elif what in items:
                    found[what] = found.get(what, 0) + chance
        ref_cache[ref] = found
        return found

    loot_chances = {}

    def from_loot(loot_id):
        if loot_id in loot_chances:
            return loot_chances[loot_id]
        found = {}
        for what, chance, rolls in group_chances(loot.get(loot_id, [])):
            if isinstance(what, tuple):
                for item, inner in from_reference(what[1]).items():
                    found[item] = found.get(item, 0) + chance / 100 * inner * rolls
            elif what in items:
                found[what] = found.get(what, 0) + chance
        loot_chances[loot_id] = found
        return found

    # Spawns por bicho (só nos continentes), num grid para juntar os pontos colados.
    spawns = defaultdict(set)
    for guid, entry, map_, x, y in creatures:
        if map_ not in CONTINENTS:
            continue
        for npc in ([entry] if entry else spawn_entries.get(guid, [])):
            spawns[npc].add((map_, round(x / GRID) * GRID, round(y / GRID) * GRID))

    # Receita -> [(bicho, chance)], só bichos que nascem em algum lugar do mundo.
    drops = defaultdict(list)
    for npc, (name, low, high, loot_id) in templates.items():
        if not loot_id or npc not in spawns:
            continue
        for item, chance in from_loot(loot_id).items():
            if chance > 0:
                drops[item].append((npc, min(100.0, chance)))
    world = {item for item, mobs in drops.items() if len(mobs) > WORLD_DROP}
    for item in world:
        del drops[item]
    mobs = sorted({npc for mobs in drops.values() for npc, _ in mobs})

    def lua_string(text):
        return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'

    out = [
        "-- Data: CMaNGOS classic-db (https://github.com/cmangos/classic-db), GPL-3.0. Classic 1.12 data: may differ in WoW Forever.",
        "-- Gerado por tools/import_cmangos_recipe_drops.py. Não edite à mão: rode o script de novo.",
        "-- drops: [item da receita] = { bicho, chance x100, bicho, chance x100, ... }",
        "-- mobs:  [bicho] = { nome (inglês), nível mín., nível máx., \"spawns\" }; spawns: \"m x y;...\"",
        "--        com m o continente (0 Reinos do Leste, 1 Kalimdor) e x, y coordenadas do mundo (jardas).",
        f"-- world: receitas de drop mundial (mais de {WORLD_DROP} bichos), sem lugar.",
        "local _, Qolly = ...",
        "",
        "Qolly.RecipeDrops = {}",
        "Qolly.RecipeDrops.drops = {",
    ]
    for item in sorted(drops):
        flat = ", ".join(f"{npc}, {round(chance * 100)}" for npc, chance in sorted(drops[item]))
        out.append(f"    [{item}] = {{ {flat} }},")
    out.append("}")
    out.append("Qolly.RecipeDrops.mobs = {")
    for npc in mobs:
        name, low, high, _ = templates[npc]
        points = ";".join(f"{m} {x} {y}" for m, x, y in sorted(spawns[npc]))
        out.append(f"    [{npc}] = {{ {lua_string(name)}, {low}, {high}, \"{points}\" }},")
    out.append("}")
    out.append("Qolly.RecipeDrops.world = { " + ", ".join(str(i) for i in sorted(world)) + " }")
    out.append("")
    OUT.write_text("\n".join(out), encoding="utf-8")
    print(f"ok: {OUT} ({len(drops)} receitas com drop, {len(mobs)} bichos, "
          f"{sum(len(spawns[n]) for n in mobs)} pontos, {len(world)} drops mundiais, "
          f"{OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main(sys.argv[1])
