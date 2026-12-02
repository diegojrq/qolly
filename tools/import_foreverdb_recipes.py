"""Gera Modules/ZoneRecipesData.lua a partir dos dados do ForeverDB.

O ForeverDB (ForeverDB.net, GPL-3.0 com um termo de atribuição, seção 7(b)) traz, para o
WoW Forever, as receitas de cada profissão (perícia exigida, item que ensina, se é nova
no Forever, reputação e Merchant's Favor), quem vende cada item (preço, estoque limitado)
e onde cada vendedor fica (mapa do jogo e coordenadas, visto no Forever ou não), além do
principal drop de cada item com a chance. Este script lê Data/Recipes.lua, Data/NPCs.lua
e Data/Items.lua e escreve só o recorte das receitas no formato do Qolly.

A licença do ForeverDB pede: manter a linha "-- Data: ForeverDB.net (https://foreverdb.net)"
no arquivo gerado e o crédito "Data from ForeverDB.net (https://foreverdb.net)" nos
créditos do Qolly (CREDITS.md).

Uso: python tools/import_foreverdb_recipes.py "<pasta do ForeverDB>"
"""
import re
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "Modules" / "ZoneRecipesData.lua"

# Profissão (como o ForeverDB escreve) -> linha de perícia do jogo.
SKILL_LINE = {
    "Alchemy": 171, "Blacksmithing": 164, "Enchanting": 333, "Engineering": 202,
    "Leatherworking": 165, "Tailoring": 197, "Cooking": 185, "First Aid": 129,
    "Fishing": 356, "Jewelcrafting": 755, "Mining": 186, "Herbalism": 182, "Skinning": 393,
}


# Leitor mínimo de tabelas Lua literais (números, strings, {}, [k]=, nome=) -----------

class Reader:
    def __init__(self, text, pos):
        self.text, self.pos = text, pos

    def skip(self):
        text = self.text
        while self.pos < len(text):
            if text[self.pos] in " \t\r\n,;":
                self.pos += 1
            elif text.startswith("--", self.pos):
                self.pos = text.index("\n", self.pos)
            else:
                break

    def value(self):
        self.skip()
        char = self.text[self.pos]
        if char == "{":
            return self.table()
        if char in "\"'":
            return self.string()
        match = re.compile(r"-?\d+(?:\.\d+)?|true|false|nil").match(self.text, self.pos)
        if not match:
            raise ValueError(f"valor inesperado em {self.pos}: {self.text[self.pos:self.pos + 40]!r}")
        self.pos = match.end()
        word = match.group(0)
        if word in ("true", "false"):
            return word == "true"
        if word == "nil":
            return None
        return float(word) if "." in word else int(word)

    def string(self):
        quote = self.text[self.pos]
        self.pos += 1
        out = []
        while True:
            char = self.text[self.pos]
            if char == "\\":
                nxt = self.text[self.pos + 1]
                if nxt.isdigit():
                    digits = re.compile(r"\d{1,3}").match(self.text, self.pos + 1).group(0)
                    out.append(chr(int(digits)))
                    self.pos += 1 + len(digits)
                    continue
                out.append({"n": "\n", "t": "\t"}.get(nxt, nxt))
                self.pos += 2
                continue
            if char == quote:
                self.pos += 1
                return "".join(out)
            out.append(char)
            self.pos += 1

    def table(self):
        self.pos += 1
        result, index = {}, 1
        while True:
            self.skip()
            if self.text[self.pos] == "}":
                self.pos += 1
                return result
            if self.text[self.pos] == "[":
                self.pos += 1
                key = self.value()
                self.skip()
                self.pos += 1  # ]
                self.skip()
                self.pos += 1  # =
                result[key] = self.value()
                continue
            match = re.compile(r"([A-Za-z_]\w*)\s*=(?!=)").match(self.text, self.pos)
            if match:
                self.pos = match.end()
                result[match.group(1)] = self.value()
                continue
            result[index] = self.value()
            index += 1


def table(text, name):
    match = re.search(r"^ns\." + name + r"\s*=\s*", text, re.M)
    if not match:
        raise SystemExit(f"tabela ns.{name} não encontrada")
    return Reader(text, match.end()).value()


def array(value):
    return [value[i] for i in range(1, len(value) + 1)] if isinstance(value, dict) else []


def lua_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def number(value):
    if isinstance(value, float):
        return f"{value:.1f}".rstrip("0").rstrip(".")
    return str(value)


def main(folder):
    data = Path(folder) / "Data"
    recipes_text = (data / "Recipes.lua").read_text(encoding="utf-8")
    npcs_text = (data / "NPCs.lua").read_text(encoding="utf-8")
    items_text = (data / "Items.lua").read_text(encoding="utf-8")
    header = recipes_text.splitlines()[0]
    if not header.startswith("-- Data: ForeverDB.net"):
        raise SystemExit("cabeçalho de crédito do ForeverDB não encontrado")

    recipes = table(recipes_text, "recipes")
    info = table(recipes_text, "recipeInfo")
    npcs = table(npcs_text, "npcs")
    sold = table(npcs_text, "sold")
    items = table(items_text, "items")

    # item da receita -> { linha de perícia, perícia, magia, nova, reputação, favor }
    by_item = {}
    for profession, entries in recipes.items():
        line = SKILL_LINE.get(profession)
        if not line:
            continue
        for entry in array(entries):
            fields = array(entry)
            learned = fields[9] if len(fields) > 9 else ""
            if not (isinstance(learned, str) and learned.startswith("i")):
                continue
            item = int(learned[1:])
            spell, skill = fields[0], fields[2]
            extra = info.get(spell, {}) if isinstance(info.get(spell), dict) else {}
            if item in by_item:
                continue
            by_item[item] = {
                "line": line, "skill": skill, "spell": spell,
                "new": 1 if len(fields) > 11 and fields[11] == 1 else 0,
                "rep": extra.get("rp"), "fav": extra.get("fav"),
            }

    # vendedores de cada item: { npc, preço, limitado }
    vendors, used_npcs = {}, set()
    for item in by_item:
        row = array(sold.get(item, {}))
        list_ = []
        for i in range(0, len(row) - 3, 4):
            npc, price, _stack, limited = row[i:i + 4]
            if npc in npcs:
                list_.append((npc, price, limited))
                used_npcs.add(npc)
        if list_:
            vendors[item] = list_

    # principal drop do item: número de fontes e chance (x10 = décimos de %); Classic ou Forever
    drops = {}
    for item in by_item:
        facts = items.get(item)
        if not isinstance(facts, str):
            continue
        for part in facts.split("|"):
            if part.startswith("d"):
                bits = part[1:].split("~")
                if len(bits) >= 4:
                    chance = int(bits[1]) if bits[1].isdigit() else 0
                    sources = int(bits[3]) if bits[3].isdigit() else 0
                    classic = bits[2] == "1"
                    drops[item] = (sources, chance, 1 if classic else 0)

    out = [
        header,
        "-- Gerado por tools/import_foreverdb_recipes.py a partir do ForeverDB (GPL-3.0, com o termo de",
        "-- atribuição da seção 7(b): veja CREDITS.md). Não edite à mão: rode o script de novo.",
        "-- recipes: [item] = { linha de perícia, perícia exigida, magia, nova no Forever (1), facção da",
        "--          reputação ou 0, Merchant's Favor ou 0, fontes do drop, chance do drop x10, drop Classic (1) }",
        "-- vendors: [item] = { npc, preço em cobre, estoque limitado (1), npc, ... }",
        "-- npcs:    [npc] = { nome, mapa do jogo, x, y, lado (\"A\", \"H\" ou \"\"), visto no Forever (1) }",
        "local _, Qolly = ...",
        "",
        "Qolly.RecipeData = {}",
        "Qolly.RecipeData.recipes = {",
    ]
    for item in sorted(by_item):
        r = by_item[item]
        sources, chance, classic = drops.get(item, (0, 0, 0))
        out.append(f"    [{item}] = {{ {r['line']}, {r['skill']}, {r['spell']}, {r['new']}, {r['rep'] or 0}, "
                   f"{r['fav'] or 0}, {sources}, {chance}, {classic} }},")
    out.append("}")
    out.append("Qolly.RecipeData.vendors = {")
    for item in sorted(vendors):
        flat = ", ".join(f"{npc}, {price}, {1 if limited else 0}" for npc, price, limited in vendors[item])
        out.append(f"    [{item}] = {{ {flat} }},")
    out.append("}")
    out.append("Qolly.RecipeData.npcs = {")
    for npc in sorted(used_npcs):
        row = array(npcs[npc])
        name, _title, map_, x, y = row[0], row[1], row[2], row[3], row[4]
        side = row[5] if len(row) > 5 and isinstance(row[5], str) else ""
        seen = 1 if len(row) > 6 and row[6] == 1 else 0
        out.append(f"    [{npc}] = {{ {lua_string(name)}, {map_}, {number(x)}, {number(y)}, {lua_string(side)}, {seen} }},")
    out.append("}")
    out.append("")

    OUT.write_text("\n".join(out), encoding="utf-8")
    print(f"ok: {OUT} ({len(by_item)} receitas, {len(vendors)} com vendedor, {len(used_npcs)} vendedores)")


if __name__ == "__main__":
    main(sys.argv[1])
