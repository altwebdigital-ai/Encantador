# Encantador - arquitetura

Contrato entre os arquivos. Quem escreve um modulo le este arquivo, o `Core.lua` e a spec
do proprio modulo em `docs/arq/`. Regras da casa: `docs/ROADMAP.md`.

## 1. Regras de codigo (valem pra todo arquivo)

1. Primeira linha util: `local ADDON, NS = ...` e `NS = NS or _G.EncantadorNS or {}` /
   `_G.EncantadorNS = NS`. Cada arquivo publica UMA tabela (`NS.Prices = {}`), nunca globais.
   Globais permitidas: quadros nomeados com prefixo `Encantador`, `EncantadorDB`,
   `EncantadorCharDB`, `SLASH_*`, `BINDING_*`.
2. Evento do jogo so por `NS.On(evento, fn)`; relogio so por `NS.After / NS.Ticker /
   NS.Debounce`; `SetScript` de clique/texto com `NS.Wrap(fn)`. Assim um erro nunca derruba
   outra parte (ele vai pro BugGrabber e pra `/enc erros`).
3. Opcoes e dados salvos: `NS.Defaults("secao", {...})` no topo do arquivo (conta) ou com
   `true` no fim (por personagem). Ler com `NS.DB().secao` / `NS.Char().secao`, sempre na
   hora de usar (nunca guardar a tabela num local no carregamento do arquivo).
4. Nada de `NS.DB()` no corpo do arquivo: so dentro de funcao, `NS.OnLoad` ou `NS.OnLogin`.
5. API do jogo que pode faltar ou mudar neste cliente: checar antes (`if C_X and C_X.Fn`),
   `pcall` em chamada que pode dar erro, e `NS.IsSecret(v)` antes de comparar ou usar como
   chave qualquer valor vindo de unidade, feitico, chat ou tooltip.
6. Acao protegida (lancar feitico, usar item, mirar, marcar, /who, convidar por macro) so
   acontece por clique ou tecla do jogador num botao seguro. Atributo de botao seguro so muda
   fora de combate (`NS.AfterCombat`). Nunca chamar funcao protegida a partir de relogio.
7. Item: `NS.ItemInfo(idOuLink)` (nil = ainda nao carregou; usar `NS.WhenItem`). Tipo de item
   por `classID` (2 arma, 4 armadura), nunca por texto traduzido.
8. Nome de jogador no Forever tem espaco ("Nome Sobrenome"). Comparar com `NS.SameName`.
9. Texto na tela em portugues com acento; ingles registrado no fim do proprio arquivo com
   `NS.Locale.Add({ ["pt"] = "en" })`; mostrar com `NS.T("texto %d", n)`. Mensagem que vai
   pra outro jogador: ingles por padrao e editavel.
10. Dinheiro sempre em cobre; mostrar com `NS.Money`. Taxa da AH: 5% (`NS.Prices.Net`).
11. Um clique, uma acao. Comprar, desencantar, encantar: sempre gesto do jogador.
12. Sem biblioteca externa (Ace etc.). `LibStub("LibAHTab-1-0", true)` so se existir.
13. Lua 5.1 do jogo: sem `goto`, sem `//`, sem inteiros de 64 bits; `unpack`, nao `table.unpack`.
    Os testes rodam em Lua 5.5, que e mais rigido: nunca atribuir a variavel de laco
    (`for id, v in pairs(t) do id = tonumber(id)` da erro; use `local n = tonumber(id)`).
14. Cada modulo com logica tem teste em `tests/t_<modulo>.lua` (mock em `tests/mock.lua`,
   que so o coordenador edita; o teste pode trocar globais depois do `dofile`).

## 2. Sinais internos (`NS.Emit` / `NS.Listen`)

| Sinal | Quando | Argumentos |
|---|---|---|
| `BOLSAS` | conteudo das bolsas mudou (junta rajadas) | - |
| `PRECOS` | preco de algum item mudou | itemID ou nil (varios) |
| `RECEITAS` | lista de receitas lida ou mudou | - |
| `PEDIDOS` | pedido/cliente criado, mudou ou saiu | chave do cliente ou nil |
| `FILA` | fila de desencantar mudou | - |
| `AH` | casa de leiloes abriu/fechou | `true` / `false` |
| `TROCA` | janela de troca abriu, mudou ou fechou | estado |
| `GRUPO` | grupo mudou | - |
| `OPCAO` | uma opcao mudou pela tela | secao, chave |
| `IDIOMA` | idioma trocado | "pt" / "en" |
| `TEMA` | tema trocado | chave |

## 3. Contratos ja fixados

### NS.Prices (Prices.lua)
- `Prices.Get(itemID)` -> `preco, fonte, idadeHoras` ou `nil`. Fonte: `"manual"`, `"scan"`
  (leitura propria da AH com menos de 24 h), `"mercador"`, `"auctionator"`, `"antigo"`
  (leitura propria velha), `"vendedor"` (material que o NPC vende, quando e o mais barato).
  Ordem: manual > scan < 24 h > Mercador > Auctionator > antigo.
- `Prices.Get` = quanto da pra VENDER (referencia). `Prices.Buy(itemID)` = quanto custa
  COMPRAR agora (menor preco listado); mesmos retornos. Material que o NPC vende nunca vale
  mais que o preco do NPC (`Prices.Vendor(itemID)`, lido ao abrir um vendedor).
- `Prices.Info(itemID)` -> `{ price, source, age, salesPerDay, quantity, stockDays }` ou nil
  (giro e estoque so quando o Mercador tem o item).
- `Prices.Net(cobre)` -> depois dos 5% da AH. `Prices.Record(itemID, precoUnitario)` grava
  leitura propria. `Prices.SetManual(itemID, cobre|nil)`. `Prices.Status()` -> linhas pra
  tela ("Mercador: dado de 6 h").

### NS.DE (DE/Value.lua) e NS.Learn (DE/Learn.lua)
- `DE.CanDisenchant(info)` -> `bool, motivo`.
- `DE.Table(quality, classID, ilvl)` -> `{ { id, chance(0..1), min, max }, ... }` ou nil.
- `DE.Expected(info)` -> `{ value, net, yields = { { id, chance, min, max, avg, price, source,
  age } }, priced, total, samples }` ou nil. `info` = `NS.ItemInfo` ou `{ quality, classID, ilvl }`.
- `DE.Verdict(info, opts)` -> `{ best = "de"|"ah"|"vendor", de, ah, vendor, ahWeak, value,
  profit, expected }`; `opts.bound` (preso a alma: sem AH), `opts.cost` (pago pelo item).
- `DE.SuffixOf(link)`, `DE.YieldText(yield)`.
- `Learn.Record(info, loot)` (`loot = { [matID] = qtd }`); `Learn.Yields(quality, classID,
  ilvl)` -> `yields, meta, amostras` (tabela misturada com o que o jogador ja viu; cada
  yield tem `avg` = media por desencante); `Learn.Samples(...)`, `Learn.Item(itemID)`,
  `Learn.Total()`, `Learn.Reset()`. Sinal `APRENDEU`.
- Estes cinco arquivos (Data/Mats, Data/DETable, Prices, DE/Learn, DE/Value) JA ESTAO
  ESCRITOS e testados (`tests/t_de.lua`). Leia o codigo antes de usar.

### NS.Kit (UI/Kit.lua)
Pecas de tela. Lista na spec `docs/arq/60-ui.md`. Nenhuma tela desenha quadro cru: usa o Kit.

## 4. Arquivos e donos

Ordem de carga no `.toc`. Dono = quem pode editar.

| Arquivo | Tabela | Papel |
|---|---|---|
| Core.lua | NS | nucleo (coordenador) |
| Data/Mats.lua | NS.Mats | materiais de encantamento: ids, familia, nivel, conversoes |
| Data/DETable.lua | NS.DETable | tabelas de desencantar (Classic), com fonte |
| Data/Vocab.lua | NS.Vocab | vocabulario de chat: slots, atributos, girias, palavras de pedido |
| Prices.lua | NS.Prices | precos |
| Bags.lua | NS.Bags | indice das bolsas, contagens, sinal BOLSAS |
| Prof.lua | NS.Prof | profissao: skill, receitas lidas ao vivo, materiais por receita |
| DE/Value.lua | NS.DE | valor esperado e veredito |
| DE/Learn.lua | NS.Learn | aprende com os desencantes reais |
| DE/Guard.lua | NS.Guard | o que nunca desencantar (regras, listas, conjuntos) |
| DE/Queue.lua | NS.Queue | fila de desencantar e botao seguro |
| AH/Scan.lua | NS.Scan | busca de itens pra desencantar e compra por clique |
| AH/Shop.lua | NS.Shop | lista de compras de material (Mercador / Auctionator) |
| Enchant/Apply.lua | NS.Apply | aplicar encantamento (item proprio, troca, em massa) |
| Svc/Match.lua | NS.Match | texto do cliente -> receitas |
| Svc/Chat.lua | NS.Chat | ouvir canais, achar pedidos, filtros |
| Svc/Orders.lua | NS.Orders | clientes e pedidos |
| Svc/Msg.lua | NS.Msg | modelos de mensagem, variaveis, fila de envio |
| Svc/Group.lua | NS.Group | convite, grupo, boas-vindas |
| Svc/Trade.lua | NS.Trade | janela de troca |
| Svc/Ledger.lua | NS.Ledger | pagamentos, gorjetas, historico, numeros |
| Svc/Ads.lua | NS.Ads | anuncios |
| Svc/Mage.lua | NS.Mage | servicos de mago |
| UI/Kit.lua | NS.Kit | pecas de tela |
| UI/*.lua | NS.UI.* | telas (uma por arquivo) |

A lista final de telas e a divisao fina de cada modulo ficam em `docs/arq/`.

## Atualização (specs unificadas)

A lista de arquivos, as seções de dados salvos, os sinais e o grafo de
dependências valem como estão em `docs/arq/00-visao.md`; o contrato de cada
módulo está em `docs/arq/10..60` e `kit.md`. Onde este arquivo e `docs/arq`
discordarem, vale `docs/arq`. Em especial:

- Sinais: `APRENDIZADO` (não `APRENDEU`), `COMPRAS_DE` (não `COMPROU`), e os
  demais de `00-visao.md` seção 3. Quem escuta recebe o nome do sinal primeiro.
- `DE.Verdict(info, cost)`, `Learn.Stats`, `Learn.Purge`; fontes de preço
  `"aux"` e `"convertido"`.
- Nomes de jogador: comparar com `People.Key` / `People.Same` (o
  `NS.SameName` do Core não casa "Ana" com "Ana Maria").
- Listas semeadas: lista que o jogador pode apagar tem padrão `{}` e é
  preenchida uma vez por código (chave `seeded`), senão `NS.Defaults` devolve
  as entradas apagadas.
- Saída de texto: `NS.Print` / `NS.Write`; `NS.Sink` é o gancho do ChatTab.
- `NS.Confirm` é uma fila: uma pergunta por vez; caixa fechada sem resposta
  vale "Não".
- Janela que contém botão seguro não abre nem fecha em combate: barra de
  troca e popups não têm botão seguro.
- Regras comuns dos construtores: `docs/arq/BRIEF-CONSTRUTOR.md`.
