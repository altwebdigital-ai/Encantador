# Encantador - quadro

Um addon so para encantar e desencantar no WoW Forever. Junta, reescrito do zero, o que
fazem o Enchanting4Ever, o ProEnchanters e o DisenchanterPlus, e soma a compra de item
barato para desencantar com os precos do Mercador.

Fases: Esperando -> Proximo -> Fazendo -> Revisao -> Testar no jogo -> Pronto.
Nada aqui foi testado no jogo ate o Azr testar.

## Pedidos do Azr (com a fala)

| # | Pedido | Fala (25/12/2026) | Fase |
|---|---|---|---|
| 1 | Lista de compra de itens baratissimos que dao muito gold desencantando, integrada ao Mercador | "lista de compra integrada com o mercador de itens baratissimos que dao muito gold disencantando" | Fazendo |
| 2 | Todas as funcoes do Enchanting4Ever e do ProEnchanters num addon so, sem um sobrescrever o outro | "quero todas funcionalidades do enchanting4ever e pro enchanter sem subscrever um ao outro... unificar em um so addon melhorado" | Fazendo |
| 3 | Funcoes do DisenchanterPlus tambem | "tem um addon na minha lista tbm chamada disenchating plus" | Fazendo |
| 4 | A compra para desencantar e uma aba na AH no estilo Auctionator | "aba estilo auctionator viu?" | Fazendo |
| 5 | Interface organizada, qualidade de vida, a prova de erros | "algo foda e funcional a prova de erros", "espero excelencia e a prova de erros", "bugs" | Fazendo |
| 6 | Apagar os tres addons antigos | "quero deletar esses addons" | Esperando: so depois do teste no jogo, com o sim dele |

## Regras da casa

- Reescrita do zero a partir de `docs/spec/` (comportamento, nunca codigo). Enchanting4Ever e
  "All rights reserved": so o conceito. Referencia e conceito, nunca copia.
- Um clique, uma acao: nada compra, desencanta, sussurra em massa ou convida sem regra que o
  jogador ligou. Comprar e desencantar sao sempre clique ou tecla do jogador.
- Estimativa e rotulada como estimativa, com a idade do dado e a fonte na tela.
- Numero de jogo so com fonte (tooltip do jogo, tabela citada) ou medido nos desencantes dele.
- Interface em PT com troca para EN; mensagens para clientes em ingles por padrao (editaveis).
- Toda mudanca: linha no CHANGELOG, versao no Core.lua e no .toc, commit (autor Azr).
- Antes de commit: `python tools/luacheck.py`, `tools/escapes.py`, `tools/globals.py` e
  `python -I tests/run.py .`; depois revisao independente.
- Um dono por arquivo. Core.lua, .toc, tests/mock.lua e o CHANGELOG sao do coordenador.
- Arquivo novo pede reinicio completo do jogo; edicao so `/reload`.
