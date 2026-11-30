"""Gera Modules/WritsData.lua a partir do escrituras_destinos.json.

O JSON vem do script de console coletar_escrituras.js, rodado na busca da Wowhead
(WoW Forever): uma entrada por escritura com a missão, o NPC de entrega e as
coordenadas dele. Uso:

    python -I tools/import_writs.py caminho/escrituras_destinos.json
"""
import json
import os
import sys

# Nome da zona na Wowhead (inglês) -> uiMapID do cliente. Zonas novas do Forever
# (Riverglades) ficam sem mapa: o Qolly mostra o nome e aprende o mapa no diário.
MAPS = {
    "Durotar": 1411, "Mulgore": 1412, "The Barrens": 1413, "Alterac Mountains": 1416,
    "Arathi Highlands": 1417, "Badlands": 1418, "Blasted Lands": 1419,
    "Tirisfal Glades": 1420, "Silverpine Forest": 1421, "Western Plaguelands": 1422,
    "Eastern Plaguelands": 1423, "Hillsbrad Foothills": 1424, "The Hinterlands": 1425,
    "Dun Morogh": 1426, "Searing Gorge": 1427, "Burning Steppes": 1428,
    "Elwynn Forest": 1429, "Deadwind Pass": 1430, "Duskwood": 1431, "Loch Modan": 1432,
    "Redridge Mountains": 1433, "Stranglethorn Vale": 1434, "Swamp of Sorrows": 1435,
    "Westfall": 1436, "Wetlands": 1437, "Teldrassil": 1438, "Darkshore": 1439,
    "Ashenvale": 1440, "Thousand Needles": 1441, "Stonetalon Mountains": 1442,
    "Desolace": 1443, "Feralas": 1444, "Dustwallow Marsh": 1445, "Tanaris": 1446,
    "Azshara": 1447, "Felwood": 1448, "Un'Goro Crater": 1449, "Moonglade": 1450,
    "Silithus": 1451, "Winterspring": 1452,
}


def lua_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main(source):
    entries = json.load(open(source, encoding="utf-8"))
    lines = []
    unknown = set()
    for entry in sorted(entries, key=lambda e: e["item"]):
        fields = ["q = %d" % entry["quest"]]
        if entry.get("rep"):
            fields.append("r = %d" % entry["rep"])
        if "x" in entry:
            zone = entry.get("zone")
            if zone in MAPS:
                fields.append("m = %d" % MAPS[zone])
            elif zone:
                unknown.add(zone)
                fields.append("z = " + lua_string(zone))
            fields.append("x = %g, y = %g" % (entry["x"], entry["y"]))
        if entry.get("npc"):
            fields.append("npc = " + lua_string(entry["npc"]))
        title = entry["title"].replace("Craftsman's Writ: ", "")
        lines.append("    [%d] = { %s }, -- %s" % (entry["item"], ", ".join(fields), title))

    out = os.path.join(os.path.dirname(__file__), "..", "Modules", "WritsData.lua")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Gerado por tools/import_writs.py: não edite à mão.\n")
        f.write("-- Escritura do Artífice (itemID) -> missão (q), rep (r), ponto de entrega: uiMapID (m) ou\n")
        f.write("-- nome da zona sem mapa conhecido (z), coordenadas 0-100 (x, y) e o NPC.\n")
        f.write("-- Fonte: Wowhead (WoW Forever). Sem x/y: a Wowhead não tem o NPC de entrega.\n")
        f.write("local _, Qolly = ...\n\n")
        f.write("Qolly.WritsData = {\n")
        f.write("\n".join(lines))
        f.write("\n}\n")
    print(len(lines), "escrituras ->", os.path.normpath(out))
    if unknown:
        print("zonas sem uiMapID:", ", ".join(sorted(unknown)))


if __name__ == "__main__":
    main(sys.argv[1])
