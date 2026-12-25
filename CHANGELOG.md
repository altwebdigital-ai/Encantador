# Encantador - Changelog

## 0.1.0 (em construção, NÃO TESTADO NO JOGO)

Primeira versão. Um add-on só para encantar e desencantar, no lugar de
Enchanting4Ever, ProEnchanters e DisenchanterPlus (reescrito do zero a partir
do comportamento deles; nenhum código ou texto copiado).

Pronto e testado fora do jogo:
- Núcleo: eventos, relógios, dados salvos com conserto automático, idioma
  PT/EN, captura de erros (`/enc erros`).
- Materiais de encantamento e tabela de desencantar (fonte: WoW Classic; o
  Forever usa o nível do item). O add-on aprende com os seus desencantes e
  corrige a tabela aos poucos.
- Preços com fonte e idade: manual > sua leitura da AH > Mercador >
  Auctionator > leitura antiga; preço de vendedor como teto.
- Conta do desencante: valor esperado, valor líquido (taxa de 5% da AH) e
  melhor uso do item (desencantar, AH ou vendedor).
- Motor da aba "Desencantar" da casa de leilões: procura armas e armaduras
  baratas que rendem mais em material do que custam; compra só com dois
  cliques seus (conferir, depois comprar), sempre o mesmo leilão pelo mesmo
  preço.

Em construção: fila de desencantar com botão seguro, receitas e materiais,
atendimento (pedidos no chat, ordens, troca, pagamentos), janela unificada.
