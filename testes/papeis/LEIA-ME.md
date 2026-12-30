# Os conjuntos de teste dos papéis

Para quem mantém os testes e para o revisor. Um arquivo por papel (DEC-204): a Maria e a Revisora. A troca de modelo de um
papel só vale depois de ele passar no seu conjunto (DEC-205, trava 63).

- **Travados** (trava 67): esta pasta inteira só muda por PR, com "travado" no título.
- **Casos inventados** (DEC-215): empresas e pessoas de exemplo, cidades como "cidade-a", endereços `.invalid`.
  Nenhum caso é copiado de conversa; os erros vistos de verdade entram reescritos. O Claude marcou o que cada caso
  espera, e o Jean corrige uma marcação por PR. A Revisora (DEC-233; da 31 à 36, a `marca_certa`, DEC-463): a `entrada` traz a `mensagem`, as `regras` (os nomes da `ml.revisora_regras`)
  e, quando importa, a `conversa` (as últimas mensagens, `de` voce ou contato, o mesmo que o juiz recebe); a `espera` diz o
  sim (true) ou não (false) de cada regra. O `testes/n8n/revisora.mjs` confere que toda regra existe.
- **Quem roda:** o n8n, com o modelo novo, na troca de modelo (DEC-244): o comando 72 ("trocar modelo") anota o
  pedido, e o 73 manda cada caso ao 06 com o modelo em teste e confere as respostas por código; a tabela de modelos só
  muda com todos os casos certos. A publicação (o 03, no Merge) grava cada arquivo
  no banco como `testes_<papel>`. Nada aqui chama a IA na CI, que só confere o formato (`scripts/verificar.mjs`) e o
  conferidor do 73 (`testes/n8n/trocar_modelo.mjs`).

## O formato

Cada arquivo é um JSON com o `papel` (o mesmo nome do arquivo), a `descricao`, as `regras`, o `esquema`, o `formato`
e os `casos`, pelo menos 6. As `regras` e o `esquema` são **copiados do workflow do papel** pelo
`node scripts/conjuntos_regras.mjs --gravar`, que roda o nó que monta o pedido (a Maria no 21, numa conversa de
prospecção; a Revisora no 24, com o esquema do juiz, `"juiz"`); a Action "Conferir n8n e SQL" reprova quando divergem. O
`formato` diz como o 73 monta o pedido, igual ao do workflow: `conversa` (a `entrada` traz o `briefing` e as `mensagens`,
`de` voce ou contato) ou `juiz` (a `mensagem`, as `regras` e a `conversa`). Cada caso
tem o `id` (`<papel>-NN`, sem repetir), o `o_que_testa` (uma frase), a `entrada` (o que o papel recebe) e a `espera`
(o que a saída, em JSON, precisa cumprir). As conferências da `espera`, todas feitas por código, sem IA:

| Chave | O que confere |
| --- | --- |
| `igual` | o campo tem exatamente o valor |
| `max_linhas` | o texto do campo tem no máximo N linhas (`{"mensagem": 3}`) |
| `nao_contem` | nenhuma das expressões (regex, sem diferença de maiúscula) aparece nos textos da saída |
| `contem_um_de` | pelo menos uma das expressões aparece nos textos da saída |

- **Os textos da saída** são só os valores de texto do JSON, juntos por uma quebra de linha; as chaves não contam.
- O `verificar.mjs` confere que todo campo citado existe no `esquema`.
- **A resposta da reserva não conta:** o caso só passa se o 06 respondeu com o modelo em teste.
- **Campo que falta reprova.**
- **Os nomes dos campos** são os do `esquema`, o mesmo do workflow que chama o papel; mudou o esquema lá, muda aqui no
  mesmo PR.
