# AZOTH — Relatório: correspondências Tarot × Cabala em três baralhos

Versão 1.0.0 · 16/11/2026 · Implementação da especificação “AZOTH — Integração Tarot × Cabala em três baralhos”.

## 1. O que foi implementado

| Item | Situação |
|---|---|
| Registros de correspondência separados por baralho (`correspondencias_thoth.json`, `correspondencias_visconti_sforza.json`, `correspondencias_grand_etteilla.json`) | Feito. Os dados originais dos baralhos não foram alterados. |
| Seção “Correspondências Cabalísticas” no detalhe da carta (Thoth, Visconti-Sforza, Grand Etteilla) | Feito. Não aparece nos outros baralhos. |
| Botão que abre a Árvore da Vida destacando o caminho ou a sefirá | Feito, apenas quando há `tree_path_id` ou `sephirah_id` validado. |
| Retorno à carta sem perder baralho, carta e estado | Feito (“‹ Voltar à carta” na Árvore). |
| Validador de referências | Feito no app (`azCorrValida`): só mostra caminho cuja letra confere com o desenho da Árvore e sefirá que existe nela. |
| Testes automatizados | `testes_correspondencias.cjs` — 312 verificações, todas aprovadas. |

## 2. Regras aplicadas por baralho

**Tarot de Thoth (sistema `crowley_thoth`, sem mistura com `golden_dawn`)**
- 22 trunfos: letra hebraica, nome da letra, caminho (11–32) e atribuição astrológica/elemental. Títulos originais preservados (Adjustment, Lust, Art, The Aeon, The Universe).
- Exceção de Crowley aplicada: **O Imperador = Tzaddi (צ), caminho 28**; **A Estrela = He (ה), caminho 15**. Os signos ficam com as cartas (Imperador = Áries, Estrela = Aquário).
- 40 numeradas: Ás a 10 → Kether a Malkuth, com elemento e mundo do naipe (Paus/Fogo/Atziluth, Copas/Água/Briah, Espadas/Ar/Yetzirah, Discos/Terra/Assiah) e decanato (ordem caldeia a partir de Marte no 1º decanato de Áries). Nenhuma letra-caminho é atribuída às numeradas.
- 16 figuras: Cavaleiro, Rainha, Príncipe e Princesa preservados, com elemento composto (ex.: “Fogo de Água”) e sefirá do posto (Chokmah, Binah, Tiphereth, Malkuth). Sem letra-caminho.

**Visconti-Sforza (camada opt-in “Comparação Hermética (moderna)”)**
- Etiqueta de situação histórica em todas as cartas: 4 posições **reconstruídas** (O Diabo, A Torre, 3 de Espadas, Cavaleiro de Moedas) e 74 **a conferir no exemplar**.
- Numeradas (40): sefirá por valor, rotulada como “correspondência comparativa moderna”, nunca como original.
- Trunfos (22) e corte (16): **sem mapeamento**. A interface explica o motivo e não mostra botões.

**Grand Etteilla**
- Numeração e nomes originais 1–78 preservados como chave (`E1`…`E78`). As cartas 1–22 não foram convertidas em trunfos herméticos.
- Todas as 78 exibem “Correspondência cabalística não estabelecida”, sem letras hebraicas e sem botões.

## 3. Contagem por baralho

| Baralho | Registros | Com correspondência conferida | Pendentes | Sem correspondência |
|---|---|---|---|---|
| Thoth | 78 | 78 (22 caminhos, 40 sefirot, 16 corte) | 0 | 0 |
| Visconti-Sforza | 78 | 40 (comparativas modernas) | 0 | 38 |
| Grand Etteilla | 78 | 0 | 0 | 78 |

## 4. Fontes e grau de confiança

- **Thoth:** Aleister Crowley, *The Book of Thoth* (1944) e *Liber 777* (1909). As atribuições foram conferidas contra a tabela de referência do sistema de Crowley e por consistência interna (22 letras distintas, decanatos na ordem caldeia, títulos das cartas). **Recomenda-se revisão humana na edição impressa antes da publicação final**: o status “conferida” indica conferência contra a tabela de referência, não leitura da edição impressa.
- **Visconti-Sforza:** convenção hermética moderna (Golden Dawn, fim do séc. XIX) para Ás–10 → sefirot, marcada como posterior ao baralho. A lista das 4 cartas perdidas refere-se ao conjunto Pierpont Morgan–Bergamo.
- **Grand Etteilla:** nenhuma tabela de equivalência documentada foi fornecida ou encontrada; nada foi inferido.

## 5. Pendências para revisão humana

1. Thoth: conferir as 78 atribuições na edição impressa de *The Book of Thoth* e registrar página/edição.
2. Thoth: atribuições zodiacais das 16 figuras da corte (ficaram nulas).
3. Visconti-Sforza: confirmar, por exemplar (Morgan Library, Accademia Carrara, Coleção Colleoni), a situação das 74 posições marcadas “a conferir”.
4. Visconti-Sforza: decidir se haverá uma tabela comparativa aprovada para os trunfos (hoje desativada).
5. Grand Etteilla: se desejado, fornecer uma tabela de equivalência documentada (fonte, escola e critério) para ativar “Comparações modernas”.

## 6. Como executar os testes

```
node testes_correspondencias.cjs
```
O script lê os três JSON da mesma pasta e verifica: 78 registros sem duplicatas por baralho; 22/40/16 no Thoth; Imperador/Tzaddi e Estrela/He; numeradas → sefirá por valor; nenhuma correspondência do Visconti apresentada como original; numeração do Etteilla preservada e nenhuma correspondência inventada; caminhos e sefirot existentes na Árvore; toda correspondência conferida com fonte.
