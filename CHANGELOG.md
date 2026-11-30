# Changelog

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
