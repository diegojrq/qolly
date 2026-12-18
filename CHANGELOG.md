# Changelog

## 0.27.0

- **Farm** (novo): página na aba Qolly da AH que diz o que farmar, como o Farm Ticker, mas com
  o scan da sua AH. "Bichos" lista os bichos pelo ouro que 100 kills rendem (moedas, o que
  eles largam, vendido na AH ou no vendedor, e o couro se você esfola); "Materiais" lista a
  matéria-prima que vale farmar, com preço, quanto tem à venda e o melhor bicho. Filtros:
  perto do seu nível, elites e masmorras, esfolar. Drop raro (menos de 10%) conta só uma
  parte, para o bicho que rende sempre ficar na frente do que depende de sorte. Clique marca
  o bicho no mapa. Drops do CMaNGOS classic-db (dado do Classic: no Forever pode mudar).
- **Melhorias na AH por build:** botão "Build" na página Melhorias (no druida: Feral, Urso,
  Equilíbrio, Restauração); em automático segue a do GearQuest Forever. "Só itens da build" esconde
  o que é de outra build. A lista agora vem ordenada pelo quanto o seu conjunto todo melhora,
  e não pelo preço. O tooltip do item usa a mesma build.
- **Melhorias:** o DPS da arma agora conta também com o jogo em português, e itens que o jogo ainda
  não tinha carregado não somem mais da lista.
- **Lutas** (novo, teste): ao fim de cada chefe o Qolly guarda o dano por pessoa e por magia
  (lido do medidor de dano do jogo). `/qolly lutas` lista; `/qolly lutas 1` mostra o ranking;
  `/qolly lutas 1 <nome>` mostra as magias da pessoa. `/qolly lutas salvar` guarda a última luta.
- **Círculo de maldições removido.** Para círculos de magias e itens, use o OPie.

## 0.26.0

- **Melhorias na AH:** o cálculo não roda mais sozinho depois do scan. Aparece uma pergunta
  ("Calcular" / "Agora não"); dá para fazer depois no botão Recalcular, na aba Melhorias.
- **Coleta:** acabou o "Ação bloqueada: Qolly chamou SetPassThroughButtons" no chat em
  combate. Os pinos de erva e minério no mapa-múndi não são redesenhados em combate:
  somem e voltam quando o combate acaba.
- **LootDex** (novo), por **Urubudo**: o bestiário offline do LootDex vem com o Qolly.
  Busque uma criatura e veja os drops (com chance e filtros), as quests e onde ela fica;
  o "Nearby" lista os bichos por perto. Abre com `/qolly lootdex` ou nas opções, e só
  carrega quando você abre. A chance de drop aparece em verde quando foi medida no
  Forever (ForeverDB.net e Drop Tables, com o número de kills no tooltip) e em cinza, com
  "~", quando é a do Classic; drops que só o Forever registra também entram. E o Qolly
  anota o que cai de cada mob que você saqueia (mesmo com o LootDex fechado): em azul, a
  chance que você viu, inclusive dos mobs novos do Forever, que nenhuma base tem. As janelas usam a moldura e as cores do Qolly.

- **Receitas da zona** (novo): aba no mapa com as receitas de profissão da zona aberta,
  separadas por vendedor e por mob que dropa, com coordenadas (e nível do mob). Clique
  marca no mapa; Shift+clique linka a receita. Cada receita mostra a perícia que pede;
  o tooltip mostra preço, estoque limitado, reputação, Merchant's Favor, chance de drop
  e se é receita nova do Forever. Filtros: só suas profissões e esconder as que você já
  sabe. Drop mundial fica de fora. Os dados vêm com o Qolly, sem precisar de outro addon
  ligado: receitas e vendedores do ForeverDB.net; drops, chance e onde os mobs nascem do
  CMaNGOS classic-db (dado do Classic). Com o Questie ligado, entram também os mobs e vendedores das zonas novas do Forever
  (Hyjal etc.), que o Classic não tem, e os nomes saem em português.

- **Mirar com som**: o botão de mira (no rastreador do Questie e no aviso da Caçada) toca
  um som quando o clique acha o bicho procurado. Objetivo com vários bichos (ex.: os Cardo de
  Gelo) mira num vivo por perto, e cada clique começa por um nome diferente: clique de novo para
  ir ao próximo bicho (funciona em combate).

- **Números de dano** (novo, seção própria nas opções): o dano no mob aparece perto da
  placa dele, em vez de atrás. Na prévia você arrasta o número normal e o crítico para onde
  quiser; tamanho, subida (ou descida) e tempo na tela de cada um são ajustáveis. Crítico
  com pulo e tremida; cor pela escola do feitiço. Os números do jogo são escondidos (voltam
  ao desligar). Usa a fonte de dano do jogo, a que o FontMagic troca.

- **Melhoria na prática**: o tooltip de equipamento ganhou a linha "Na troca", com o que muda
  de verdade trocando pelo equipado: cada atributo, um por linha, e o que ele vira para a sua classe e nível
  (ex.: "−10 Intelecto (−150 mana, ~−0,17% crítico mágico) · +5 Poder mágico"). O % da
  melhoria continua sendo o placar de peça contra peça, não o seu dano total.

- **Melhorias só com armas da sua classe**: machado de duas mãos, marreta e outras armas que
  a sua classe não aprende não aparecem mais nas melhorias nem no tooltip.

- **Melhorias na AH mais leves**: abrir a AH não recalcula mais as melhorias, o que deixava
  o jogo lento. O cálculo roda no fim do Scan da AH ou no novo botão Recalcular; se o
  equipamento ou o nível mudou, a página avisa.

- **Círculo de maldições** (novo, bruxo): uma tecla só (Teclas > Qolly > "Maldição:
  círculo", por exemplo Alt+1). Segurando, abre um círculo em volta do mouse com as
  maldições que você conhece; aponte para uma e solte a tecla para lançar no alvo. A fatia
  apontada cresce e o nome aparece no meio; soltar no X do meio cancela. Funciona em
  combate. Agonia e Destruição (Ruínas no Forever) ficam de fora, porque não dividem o
  espaço com as maldições; as que o Forever tem com outro ID (Elementos) vêm do grimório. Nas opções,
  "Posicionar o círculo" deixa arrastar o círculo para um lugar fixo da tela (com
  "Abrir no mouse" desligado, ele abre sempre ali, e a fatia segue a direção em que o
  mouse anda depois de apertar).

- **Pegar antes de ir** (novo, na aba Missões concluídas do mapa): abrindo o mapa numa
  zona (Azshara, por exemplo), aparecem as missões que você pode pegar agora **fora** dela
  e que mandam para lá: objetivo na zona, entrega na zona ou missão da zona. Ficam
  agrupadas pela zona de quem dá ("em Orgrimmar", "em Feralas"...), com o nível e o
  motivo; o mouse mostra o NPC e as coordenadas, e clicar marca no mapa onde pegar.
  Só as que você já pode pegar (raça, classe, pré-requisito, reputação), sem as cinzas e
  sem as que estão no diário; as que liberam em até 2 níveis aparecem em cinza. Usa o
  banco do Questie; sem ele, a seção não aparece. Opção no painel.

## 0.25.0

- **Caçada** (novo): missão de achar um bicho ("PROCURA-SE: Califa Escorpicada") ganha
  um aviso com o botão **Mirar** (/targetexact nele; também tem atalho em Teclas > Qolly).
  Quando a placa de nome dele aparece: som, aviso no meio da tela e caveira. Os
  procurados vêm do banco do QuestMaster; `/qolly cacar <nome>` põe um à mão.
  No rastreador do Questie, cada objetivo de matar (ou de item que cai de bicho) ganha
  um botãozinho de mira à direita do nome; `/qolly cacar questie` liga/desliga.
- **Brilho na erva** (novo): chegando perto de uma erva, um brilho pulsante na cor da
  sua perícia aparece em cima dela, com o nome (e o nível pedido, se faltar). Usa o alvo
  de interação do jogo (até ~25 jardas); desligar devolve as configurações. Minérios
  também, se ligar. `/qolly coleta brilho` e `/qolly coleta brilho minerio`.
- **Escrituras** (novo): página no painel Qolly da AH com todas as Escrituras do Artífice
  à venda e quanto custa a reputação de cada uma: escritura + item pedido (o da AH ou,
  se algum personagem seu sabe a receita, o custo dos mats) - Bolsa de Moedas, por 100
  de rep. Aprende ao entregar: a rep que cada uma dá, onde foi entregue, se já foi feita
  hoje (pelo ID da missão) e quanto a Bolsa de Moedas paga ao abrir. Destaca as que você
  tem na bolsa e mostra quanto daria vender a escritura em vez de entregar.
  `/qolly escrituras` lista as 5 mais baratas.
- **Escrituras, plano de compra**: lê sua reputação na facção de suprimentos do seu lado
  e monta o plano até a meta (próximo nível ou Honrado): da rep mais barata para a mais
  cara, sempre com as que dão lucro, sem as já feitas hoje. Mostra o gasto na AH e o custo
  líquido, marca as do plano na lista e o botão "Lista de compras" (ou
  `/qolly escrituras compras`) manda para o chat o que comprar, agrupado pelo local de
  entrega já visto.
- **Escrituras, rota**: lê no diário o ponto de entrega (zona e coordenadas) de cada
  escritura aceita e guarda. `/qolly escrituras rota` lista as do diário agrupadas por
  zona, avisando as que ainda não têm o item. A página e a lista de compras usam o ponto.
- **Escrituras, pontos de entrega**: o Qolly já sabe onde entregar 134 das 150
  escrituras (zona, coordenadas e NPC) antes de você comprar. A coluna Hoje, o tooltip,
  a lista de compras e a rota usam esse ponto. "Já feita hoje" vale para todas, mesmo as
  que você nunca entregou. A rep de cada escritura (75, 125 ou 200) também vem da tabela,
  e a Bolsa de Moedas que ainda não foi aberta é estimada pela média das de mesma rep (a
  bolsa cresce com o nível da escritura).
- **Escrituras**: a compra na AH não fica mais carregando com o Qolly ligado. A página
  pedia de novo ao servidor os mesmos itens a cada redesenho e redesenhava a cada item
  carregado pela AH; agora pede cada item uma vez e calcula o custo uma vez por scan.

- **Bônus de XP**: buff empilhado conta cada stack (Descansado com 2 stacks = +2%), e o
  tooltip mostra "x2" (sem contar duas vezes quando o texto já traz o total). A barraca
  só aparece no tooltip enquanto o Descanso Melhorado estiver ativo.
  Enquanto ele durar, a barra mostra "barraca 59 min" ao lado do descanso. O bônus fica no canto esquerdo da barra de XP e o "entregar" no
  direito.
- **Comida no aviso de buffs**: ícone fixo de comida. O Qolly só aprende comida e bebida
  (antes podia "aprender" um item de missão usado na hora) e esquece o item errado.
- **Sem os outros addons**: o Qolly funciona sem Questie, QuestMaster, DungeonJournal e
  GearQuest; as partes que dependem deles ficam quietas. A Caçada ganhou seção nas
  opções, e "Botões de mira no rastreador do Questie" aparece em cinza ("precisa do
  Questie") quando ele não está ativo.
- **Marcar no mapa**: o alfinete fica logo abaixo do ponto, sem cobrir o "!" de quem dá
  a missão (Quests de masmorra e Missões concluídas). O chat continua dizendo a
  coordenada exata.
- **Diagnóstico**: quando o jogo mostra "A ação falhou devido a um AddOn", o log do Qolly
  registra qual addon e qual função foram bloqueados. Se for o Qolly, avisa no chat.
- **Aviso de buffs**: não dá mais erro quando o jogo esconde os buffs por um momento
  ("Auras cannot be accessed when secret"); o aviso só espera.
- **Missões concluídas, cadeia da missão**: com uma missão aberta no diário do mapa, o
  topo da aba mostra a cadeia dela: os pré-requisitos (do mais antigo), a própria missão e
  as seguintes, cada uma como feita, no diário, falta ou depois. Quando basta uma entre
  várias, aparece "(ou outra)". Usa o QuestMaster ou, sem ele, o Questie.
- **Quests de masmorra**: clicar numa quest marca no mapa e já abre o mapa-múndi na
  zona da marcação. Quando falta cadeia, o tooltip começa pelo primeiro passo que você
  não fez ("Comece por", onde pegar, nível) e marca ele na lista da cadeia; o NPC da quest
  final fica como "No fim, entregar".
- **Aviso de buffs, visual novo**: o que acabou tem moldura vermelha pulsando; o que está
  acabando, moldura amarela com a contagem no ícone (vermelha nos últimos 30 s). Os que
  faltam vêm primeiro, separados dos que estão acabando, e o título diz quantos de cada.
  O aviso passa a avisar 3 minutos antes de acabar (antes, 1 minuto).
- **Descansado no aviso de buffs**: com o Saco de Dormir Aconchegante na bolsa (ou como
  brinquedo), falta do Descansado entra no aviso e o botão usa o saco. Opção no painel.
- **Buffs (bruxo)**: Sacrifício Demoníaco entra no aviso. Vale o buff de qualquer demônio
  sacrificado (Sombra Abrasante da súcubo, etc.); o botão lança o Sacrifício.
- **Missões concluídas** (novo): aba lateral no mapa e `/qolly concluidas`. Lista as
  missões que o personagem já fez, por zona, com busca por nome ou ID. Seguindo o mapa,
  mostra só a zona aberta, quantas dela você fez e, se quiser, as que faltam; clicar numa
  que falta marca no mapa onde pegar. Nomes e zonas vêm do QuestMaster.
- **Recargas** (novo): guarda, por personagem, quando a Transmutação (Arcanita e as que
  dividem a recarga com ela), o Tecido-lunar e Ferro em Ouro / Mithril em Verag liberam.
  Resumo no login e aviso no chat quando uma libera, inclusive a de outro personagem
  seu. `/qolly recargas` lista tudo.
- **Mirar (caçada e rastreador do Questie)**: prefere bicho vivo. Mira primeiro por uma
  placa de nome viva com o nome; sem placa, o mais perto com o nome, sem ficar num
  cadáver. O bicho mirado ganha uma caveira. Objetivo que nasce de um cadáver
  (Espírito Guinchador, em Feralas) mira no bicho certo, o Guinchador do Vale, vivo ou morto.
- **Oportunidades, revenda**: só entra item com patamar de preço estável que hoje está
  a 80% dele ou menos (os dois últimos dias no patamar, sem tendência de queda, 4 dias de
  histórico). Mercado caindo dia após dia não aparece mais como pechincha. O tooltip mostra
  os preços de cada dia e se uma queda antiga já voltou ao patamar.
- **Melhorias com o GearQuest Forever**: a página Melhorias da AH e a linha de melhoria no
  tooltip funcionam com o GearQuest Forever (pontuação pela sua classe, spec e nível), sem
  precisar do QuestMaster. Com os dois ativos, vale o GearQuest.
- **Profissões, receitas na AH**: coluna "Receita na AH" com o preço e quantos itens de
  receita (Receita:, Padrão:...) estavam à venda no último scan, para as receitas que
  você não tem; a conta diz em quantos crafts ela se paga. Clicar no cabeçalho de Lucro,
  % ou Receita na AH ordena a lista por ele; botão direito busca a receita na AH.
  Com a profissão no máximo, "Sobem skill" não esconde mais as cinzas (uma receita
  recém-aprendida, como a Arcanita no 300, sumia da lista).
- **Profissões**: campo de busca na página da AH. Acha a receita pelo nome dela, do item
  que ela faz ou de um mat; buscando, "Sobem skill" não esconde as cinzas.
- **XP para entregar** (novo): o XP das missões completas no diário aparece pintado em
  dourado na barra de experiência, com o texto "entregar X XP | lvl N + %" em cima.
  O mouse lista as missões, da que dá mais XP. `/qolly entregar` resume no chat.
- **Profissões na janela da profissão**: aba lateral do Qolly com a mesma lista de custo,
  venda e lucro da AH, já na profissão aberta (alquimia, culinária, primeiros socorros...).
  Filtro "Só as que eu tenho" no lugar de "Mostrar não aprendidas". O log não registra
  mais cada releitura das receitas, só quando algo muda.
- **Profissões, histórico** (alquimia e culinária): a cada scan da AH guarda, por
  receita, o custo dos mats, o preço de venda e quantos estavam à venda, inclusive das
  receitas não aprendidas. A conta mostra o lucro médio, mínimo e máximo e como a venda e
  a oferta mudaram; o mouse na receita lista os últimos scans. `/qolly craft historico`.

## 0.24.0

- **Profissões** (novo): página no painel Qolly da AH com as receitas de cada profissão
  sua: custo dos mats, venda (sem os 5% da AH), lucro e %, ordenadas pelo lucro. O
  filtro "Sobem skill" esconde as cinzas, para upar ganhando ou gastando o mínimo; a cor
  do nome é a da janela da profissão. Clique mostra a conta mat por mat; botão direito
  busca o item na AH. Mats só de vendedor entram com preço estimado.
- **Essências** (novo): página no painel Qolly da AH com o lucro de quebrar 1 Maior em 3
  Inferiores e de juntar 3 Inferiores em 1 Maior, para cada tipo de essência, já sem os
  5% da AH. Mostra a conta passo a passo, até quanto compensa pagar, quantas na AH estão
  abaixo disso e o histórico das margens. Os preços vêm do scan e das buscas normais na
  AH (botão "Atualizar preços"). `/qolly essencias` resume no chat.
- **Essências, operações**: compras de essência na AH são registradas sozinhas e as
  vendas vêm do correio; a página mostra o gasto, o recebido, o que falta vender e o
  resultado. `/qolly essencias compra 6 eterna maior 2g50s80c` registra uma compra à mão.

## 0.23.0

- **Quests de masmorra** (novo): aba lateral na janela do DungeonJournal e
  `/qolly masmorras`. Lista as quests das masmorras do seu nível, em que passo da
  cadeia você está e marca no mapa onde pegar o próximo passo. Precisa do DungeonJournal.
- **Casa de leilão**: as páginas do Qolly (Melhorias, Vendas, Oportunidades) agora ficam
  num painel ao lado da AH, com abas laterais. Funciona com interfaces que remontam a AH
  (EllesmereUI, ElvUI).
- **Oportunidades**: a análise depois do scan roda em partes e não trava mais o jogo;
  nomes de itens aparecem assim que o jogo os carrega.
- **Gear Score**: fórmula própria (item level ajustado pela qualidade, com peso por slot).
- **Bônus de XP**: o "Descansado" da fogueira atualiza enquanto cresce; o tempo mostra
  horas e minutos; mede quanto descanso a Barraca de Acampamento deu.

## 0.22.0

- **Treino** (novo): aba lateral no grimório com o que aprender no instrutor agora e nos
  próximos níveis, e os tomos de demônio do bruxo, agrupados por demônio.
- **Oportunidades** (novo): revenda, desencanto, vendedor e essências com lucro, a partir
  do scan da AH.
- **Buffs**: Vínculo Anímico do bruxo; bônus de XP da comida.
- **Aggro**: o indicador de alcance fica à direita da placa, longe do ícone de elite e do
  nível.
