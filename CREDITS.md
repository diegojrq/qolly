# Créditos

Qolly é distribuído sob a GPL-3.0-or-later (veja LICENSE).

## Dados importados

- **GatherLite** (Wuild e colaboradores, GPL-3.0-or-later): as posições dos nós de erva
  e minério, os níveis de perícia e os nomes em português em `Modules/Gather/Data.lua`
  foram importados do banco dele por `tools/import_gatherlite.py`.
  https://github.com/Wuild/GatherLite
- **What's Training?** (Sveng, MIT): as magias do instrutor por nível e classe, os tomos
  de demônio do bruxo e os grupos de graus em `Modules/Training/Data.lua` foram importados
  dele por `tools/import_whatstraining.py`. A licença MIT pede que o aviso de copyright
  acompanhe os dados: o texto dela está em `licenses/WhatsTraining-MIT.txt`.
  https://www.curseforge.com/wow/addons/whats-training
- **ForeverDB** (ForeverDB.net, GPL-3.0 com um termo de atribuição pela seção 7(b)): as
  receitas de cada profissão (perícia exigida, receitas novas do Forever, reputação,
  Merchant's Favor, chance do drop), os vendedores de receitas (preço, estoque limitado)
  e onde eles ficam em `Modules/ZoneRecipesData.lua` foram importados dele por
  `tools/import_foreverdb_recipes.py`. O arquivo gerado mantém a linha de crédito
  "-- Data: ForeverDB.net (https://foreverdb.net)" que a licença pede.

  **Data from ForeverDB.net (https://foreverdb.net)**

- **CMaNGOS classic-db** (projeto CMaNGOS, GPL-3.0): quem dropa cada receita, a chance, o
  nível dos mobs e onde eles nascem em `Modules/ZoneRecipeDrops.lua` foram importados do
  banco dele (Full_DB) por `tools/import_cmangos_recipe_drops.py`. Também de lá vem o que
  cada bicho comum larga (itens, chance, quantidade, moedas e esfolamento), o preço no
  vendedor dos itens e onde os bichos se juntam, em `Modules/FarmData.lua`, por
  `tools/import_cmangos_farm.py`. É dado do WoW Classic 1.12: pode diferir no Forever.
  https://github.com/cmangos/classic-db
- **Wowhead** (WoW Forever): as missões das Escrituras do Artífice e os pontos de entrega
  (NPC, zona e coordenadas) em `Modules/WritsData.lua` foram coletados das páginas das
  missões e convertidos por `tools/import_writs.py`. https://www.wowhead.com/forever

## Addons incluídos

- **LootDex**, por **Urubudo** (GPL-3.0): o bestiário offline vem inteiro, com os dados,
  na pasta `Qolly_LootDex` (um addon à parte, que só carrega quando abre: `/qolly lootdex`).
  O crédito a Urubudo aparece na janela dele e nas opções do Qolly. Mudanças para o Qolly
  estão descritas no `Qolly_LootDex/NOTICE.txt`; o `LocalData.lua` do LootDex (dados
  privados, que ele mesmo diz não serem para redistribuir) ficou de fora. Os dados dele
  vêm do CMaNGOS classic-db e do WoW Forever Friends (GPL-3.0). Código-fonte e dados
  originais: https://github.com/renexe/wowloothelp

  As chances de drop medidas no Forever que o LootDex do Qolly mostra (em verde) estão em
  `Qolly_LootDex/Data/ForeverRates.lua`, gerado por `tools/import_foreverdb_droprates.py`
  a partir do **ForeverDB** (chefes, com o número de kills, e o drop principal de cada
  item) e das contagens da comunidade que o ForeverDB repassa sob GPL-3.0:
  **Drop Tables contributors, https://github.com/valcheffnet/DropTables** (CC BY-SA 4.0).

  **Data from ForeverDB.net (https://foreverdb.net)**

## Addons usados em tempo de jogo (nada deles é copiado nem distribuído com o Qolly)

- **GearQuest Forever** (Henrik8210): a página Melhorias e a linha de melhoria no tooltip usam
  os pesos de atributo dele para a build, lidos em jogo, se estiver ativo.
- **QuestMaster**: a página Melhorias usa a comparação de itens dele quando o GearQuest
  Forever não está ativo; a Caçada, os Itens de missão e as Missões concluídas leem o
  banco de missões dele, se estiver ativo.
- **Questie**: a Caçada põe botões de mira no rastreador dele, e as Missões concluídas
  leem dele a cadeia de uma missão quando o QuestMaster não está ativo e, em "Pegar antes
  de ir", o banco de missões, NPCs e zonas. As Receitas da zona somam dele os drops e vendedores
  que os dados do Qolly não têm (zonas e bichos novos do Forever) e os nomes dos NPCs em
  português.
- **DungeonJournal** (Exehn): o módulo Quests de masmorra lê os dados de quests,
  cadeias e locais dele, se estiver instalado.
- **GatherLite**: a Coleta pode usar o banco de nós da versão instalada.
