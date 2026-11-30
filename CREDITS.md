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

- **Wowhead** (WoW Forever): as missões das Escrituras do Artífice e os pontos de entrega
  (NPC, zona e coordenadas) em `Modules/WritsData.lua` foram coletados das páginas das
  missões e convertidos por `tools/import_writs.py`. https://www.wowhead.com/forever

## Addons usados em tempo de jogo (nada deles é copiado nem distribuído com o Qolly)

- **GearQuest Forever** (Henrik8210): a página Melhorias e a linha de melhoria no tooltip usam
  a pontuação de atributos dele (classe, spec e nível), se estiver ativo.
- **QuestMaster**: a página Melhorias usa a comparação de itens dele quando o GearQuest
  Forever não está ativo; a Caçada, os Itens de missão e as Missões concluídas leem o
  banco de missões dele, se estiver ativo.
- **Questie**: a Caçada põe botões de mira no rastreador dele, e as Missões concluídas
  leem dele a cadeia de uma missão quando o QuestMaster não está ativo.
- **DungeonJournal** (Exehn): o módulo Quests de masmorra lê os dados de quests,
  cadeias e locais dele, se estiver instalado.
- **GatherLite**: a Coleta pode usar o banco de nós da versão instalada.
