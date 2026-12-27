# Encantador - Changelog

## 0.1.8 (menos cliques para reencantar)

- Encantar o próprio item: repetir o mesmo encantamento na mesma peça não
  pergunta mais "Substituir?". A pergunta fica para quando você perderia um
  encantamento diferente.
- O Encantador responde a pergunta "substituir o encantamento?" que o jogo faz
  ao reencantar pela profissão. Se o jogo recusar a resposta, ele não insiste:
  deixa a pergunta na tela (tecla Espaço confirma) e tira a dele, para nunca
  haver duas.
- A receita clicada na janela de Encantamento do jogo passa a ser a escolhida na
  página Encantar, e a clicada na página abre na janela do jogo. Se o jogo não
  deixar trocar a dele e o encanto não sair, a mensagem diz qual está lá.
- Enquanto o jogo espera a sua resposta, a tela diz isso em vez de
  "encantando...".

## 0.1.7 (tenho a receita?)

- Pedido no chat: a linha de aviso e o cartão na tela dizem se você tem a
  receita. Se pedirem algo que você não tem, aparece uma linha só para você
  (Opções > "Avisar pedido sem receita"); nada é respondido ao jogador.
- `/enc chat`: conta os sussurros e as mensagens de guilda que chegaram e
  quantos apareceram no chat, e lista os que não apareceram. Só lê, não guarda.

## 0.1.6 (o chat é do jogador)

- Mensagens automáticas não disputam mais o limite de mensagens do jogo com o
  que você digita (sussurro, guilda, grupo): saem mais devagar, esperam 2 s
  depois de cada mensagem sua e param 10 s se o jogo reclamar do ritmo.
- O aviso "jogador não encontrado" aparece sempre que o sussurro foi seu. Antes
  podia ser escondido junto com o da checagem do addon.
- O destaque de pedidos não encosta mais em sussurros, só no chat público.

## 0.1.5 (troca sem informação repetida)

- Troca: com o destaque no meio da tela, a barra ao lado e o painel embaixo da
  janela de troca não aparecem mais (mostravam a mesma coisa). O destaque
  ganhou um rodapé com "Avisar o que falta", "usar meus materiais" e "Outros",
  que traz a barra completa quando você precisar de outro encantamento.
- Troca: o encantamento que você escolher na lista de Encantos (botão
  "Outros") ou na página Encantar vai direto para o destaque do meio, marcado
  como "escolhido", pronto para o clique.
- Troca: letras maiores e mais escuras no destaque; a barra e o painel da troca
  ficam por cima da lista de missões (o texto dela atravessava o painel).

## 0.1.4 (primeiros prints do jogo)

- Botões com ícone: ícone e texto centrados pelo que se vê, com mais folga do
  enfeite das pontas. Botões de dentro das listas todos no mesmo estilo liso.
- Mensagens > Comandos !: a linha de cadastro ficou "Palavra, responde,
  Meu preço", com uma lista para escolher o encantamento.
- Opções: o botão "Mais opções" não abria (erro no clique). Corrigido, com
  teste que clica de verdade.
- Opções > Preços digitados: a caixa mostrava o preço automático como se fosse
  seu e parecia impossível apagar. Agora o automático fica ao lado, só para
  ler; a caixa guarda apenas o seu preço e tem um x para tirar.
- Tema Noite com cores novas: azul-noite com dourado no lugar do marrom. O
  seletor aberto não fica mais vinho, só acende a borda.
- Anúncio de fábrica novo: "LFW Enchanter! Your mats, tips welcome. Whisper me
  the enchant you need." com o link do livro.

## 0.1.3

- Tour: na primeira vez, um passeio curto por tudo que o add-on faz, no mesmo
  cartão das dicas (Próximo, Voltar, Pular). O botão Tour, no alto da janela,
  mostra de novo quando quiser.
- Confirmar sozinho ficou só com o que é de encantar (substituir o
  encantamento e encantar prende o item).
- Cabeçalho: um botão só para os convites ("Convite automático"); em pausa, o
  clique retoma. A pausa continua em Opções > Geral.

## 0.1.2

- Confirmar sozinho (a função do AutoNod, reescrita aqui): responde "substituir
  o encantamento?" e "isto vai prender o item" por você; Shift não confirma. Na
  janela de Encantamento, onde o jogo só aceita tecla, basta apertar Espaço.
  Opções em Troca > Confirmar sozinho. Com o AutoNod ligado, fica com ele.
- Destaque da troca: quando o cliente põe o item, um quadro aceso aparece no
  meio da tela com o encantamento pedido; um clique encanta. Lugar, tamanho,
  brilho, som e quantidade de botões ajustáveis em Opções > Troca.
- Ícone próprio do add-on (cristal encantado com neon).

## 0.1.1 (depois do primeiro teste no jogo)

- Botões: texto e ícone sempre dentro da placa, uma medida só para todos;
  filtros em grade, do mesmo tamanho; cabeçalho todo no mesmo estilo.
- Tooltip em qualquer item: preço na AH, da pilha inteira e do vendedor. Novo
  caminho para as dicas de addons de bolsa. `/enc tooltip` diz o que houve.
- Faixa embaixo da janela de Encantamento do jogo: custo da receita clicada, o
  seu preço, pôr no pedido, lista de compras, mandar materiais e desencantar.
- Ícones dos encantamentos: a peça encantada num espaço como o da bolsa, com
  neon na cor do efeito e um selo do efeito.
- Opções: o essencial à vista e o ajuste fino em "Mais opções".
- Preço próprio para cada encantamento em Mensagens > Comandos !.

## 0.1.0 (NÃO TESTADO NO JOGO)

Primeira versão. Um add-on só para encantar e desencantar, no lugar de
Enchanting4Ever, ProEnchanters e DisenchanterPlus (reescrito do zero a partir
do comportamento deles; nenhum código ou texto copiado).

### Desencantar
- Aba "Desencantar" embaixo da janela da casa de leilões, ao lado das outras:
  procura armas e armaduras baratas que rendem mais em material do que custam.
  Compra só com dois cliques seus (conferir, depois comprar), sempre o mesmo
  leilão pelo mesmo preço, com limite de gasto por sessão.
- Fila das bolsas com botão seguro: a peça é conferida de novo a cada clique.
  Proteções para peça vestida, de conjunto, vinculada, cara na AH ou marcada
  por você; "Pular", "Nunca" e "Guardar peça".
- Tooltip: no que o item vira, valor esperado e melhor uso (desencantar, AH ou
  vendedor), com a fonte e a idade do preço.
- O add-on aprende com os seus desencantes e corrige a tabela aos poucos.

### Encantar
- Coluna de receitas com busca, favoritas e materiais; aplicar nos próprios
  itens, converter essências e fabricar os itens do ofício.
- Lista de compras de materiais por pedido, favorita ou lista salva.

### Atendimento
- Lê os pedidos do chat, reconhece o encantamento e avisa num cartão.
- Pedidos com materiais que faltam, convite, sussurros editáveis, anúncios e
  comandos automáticos; barra na janela de troca; portais e comida de mago.
- Comandos por sussurro: `!fiery`, `!crusader`, `!15 agi`... respondem os
  materiais com link, um por linha, e o seu preço no fim. Vale para tudo que
  você aprendeu, cada encantamento com o seu preço, e dá para criar palavras suas
  (Mensagens > Comandos !). Os mais procurados que você sabe já vêm na lista. Desligado até você ligar.
- Pagamentos, gorjetas, gold por hora, melhores clientes e histórico.

### Geral
- Preços: manual > sua leitura da AH > Mercador > Auctionator > leitura antiga.
- Interface em português ou inglês, tema livro ou noite, letra de 70% a 160%
  (110% de fábrica) e dois tipos de letra.
- Traz os seus dados dos três add-ons antigos (receitas, preços, listas,
  pagamentos), uma vez e só quando você pede.
- `/enc` abre a janela; `/enc erros` mostra os erros capturados.
