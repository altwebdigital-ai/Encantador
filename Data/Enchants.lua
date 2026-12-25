-- Encantador - semente do catalogo de encantamentos (fatos que a janela ao vivo
-- pode nao dar: nome em ingles num cliente de outro idioma e skill exigida).
--
-- ORIGEM: so entra aqui o que o coordenador exportar do cliente do proprio
-- jogador (o Prof grava tudo que a janela de Encantamento lista em
-- catalogo.recipes; /enc catalogo mostra quantos). NUNCA preencher com dados de
-- outro addon: as licencas deles nao deixam.
--
-- Vazia e um estado normal: o addon trabalha so com o que leu ao vivo.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Enchants = {}
NS.Enchants = Enchants

-- [spellID] = { en = "Enchant ...", skill = 1..300, reagents = { { id = itemID, count = n }, ... } }
local SEED = {}

-- So leitura: quem chama nao muda a tabela.
function Enchants.Seed()
    return SEED
end
