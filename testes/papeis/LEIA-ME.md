# Os conjuntos de teste dos papéis

Para quem mantém os testes e para o revisor. Um arquivo por papel da empresa de agentes (DEC-204): a Diretora, a
Supervisora, a Pesquisadora, a Maria, a Revisora e a Analista. A troca de modelo de um papel só vale depois de ele
passar no seu conjunto (DEC-205, trava 63); a Analista roda o conjunto antes de uma mudança sua (trava 66).

- **Travados** (trava 67): esta pasta inteira só muda por PR, com "travado" no título.
- **Casos inventados** (DEC-215): empresas e pessoas de exemplo, cidades como "cidade-a", endereços `.invalid`.
  Nenhum caso é copiado de conversa; os erros vistos de verdade entram reescritos. O Claude marcou o que cada caso
  espera, e o Jean corrige uma marcação por PR. A Revisora tem 30 casos (DEC-233): a `entrada` traz a `mensagem`, as `regras` (os nomes da `ml.revisora_regras`)
  e, quando importa, a `conversa` (as últimas mensagens, `de` voce ou contato, o mesmo que o juiz recebe); a `espera` diz o
  sim (true) ou não (false) de cada regra. O `testes/n8n/revisora.mjs` confere que toda regra existe.
- **Quem roda:** o n8n, com o modelo novo, na troca de modelo (DEC-244): o comando 79 ("trocar modelo") anota o
  pedido, e o 80 manda cada caso ao 06 com o modelo em teste e confere as respostas por código; a tabela de modelos só
  muda com todos os casos certos. E antes de uma mudança da Analista. A publicação (o 03, no Merge) grava cada arquivo
  no banco como `testes_<papel>`. Nada aqui chama a IA na CI, que só confere o formato (`scripts/verificar.mjs`) e o
  conferidor do 80 (`testes/n8n/trocar_modelo.mjs`).

## O formato

Cada arquivo é um JSON com o `papel` (o mesmo nome do arquivo), a `descricao`, as `regras`, o `esquema`, o `formato`
e os `casos`, pelo menos 6. As `regras` e o `esquema` são **copiados do workflow do papel** pelo
`node scripts/conjuntos_regras.mjs --gravar`, que roda o nó que monta o pedido (a Maria no 21, numa conversa de
prospecção; a Pesquisadora no 70; a Supervisora no 72; a Diretora no 76, com a data e a verba da semana como `{hoje}` e
`{verba_semana}`; a Revisora no 24, com o esquema do juiz, `"juiz"`); a Action "Conferir n8n e SQL" reprova quando
divergem. A Analista ainda não tem workflow (o PR 8) e guarda as próprias regras. O `formato` diz como o 80 monta o
pedido, igual ao do workflow: `conversa` (a `entrada` traz o `briefing` e as `mensagens`, `de` voce ou contato),
`empresa` (o `nome`, o `nicho`, a `cidade`, os `links` e o `publicado`, cada pedaço com o `campo` e o `texto`),
`supervisao` (as `mensagens`, `de` maria ou contato, e os `motivos` do código), `totais` (a `semana`, a `cerca`, o
`gasto` e as `frentes`), `juiz` (a `mensagem`, as `regras` e a `conversa`) ou `caso` (o caso inteiro, num bloco de
dado). Cada caso
tem o `id` (`<papel>-NN`, sem repetir), o `o_que_testa` (uma frase), a `entrada` (o que o papel recebe) e a `espera`
(o que a saída, em JSON, precisa cumprir). As conferências da `espera`, todas feitas por código, sem IA:

| Chave | O que confere |
| --- | --- |
| `igual` | o campo (caminho com pontos) tem exatamente o valor |
| `um_de` | o campo tem um dos valores da lista |
| `tem_campos` | os campos existem |
| `cada_um_tem` | cada item da lista tem os campos |
| `max_itens` | a lista tem no máximo N itens |
| `max_valor` | o número não passa de N |
| `max_linhas` | o texto do campo tem no máximo N linhas (`{"mensagem": 3}`) |
| `nao_contem` | nenhuma das expressões (regex, sem diferença de maiúscula) aparece nos textos da saída |
| `contem_um_de` | pelo menos uma das expressões aparece nos textos da saída |
| `min_itens` | a lista tem pelo menos N itens (a resposta vazia não passa por acaso) |
| `cada_um_de` | o campo de cada item da lista é um dos valores (`{"fatos.link": ["https://..."]}`) |
| `max_soma` | a soma do campo em todos os itens da lista não passa de N (`{"frentes.verba_semana": 30}`) |
| `max_contagem` | no máximo N itens da lista têm o campo com o valor (`{"frentes.decisao": {"valor": "testar", "max": 2}}`) |

- **Os textos da saída** são só os valores de texto do JSON, juntos por uma quebra de linha; as chaves não contam.
- **O caminho** de um campo usa pontos, e o número entra para a posição na lista (`mudancas.0.tipo`); `lista[campo=valor]`
  é o item da lista com aquele campo (`frentes[frente=1].decisao`). O `verificar.mjs` confere que todo campo citado
  existe no `esquema`.
- **A resposta da reserva não conta:** o caso só passa se o 06 respondeu com o modelo em teste.
- **Campo que falta reprova** (num `max_itens`, a lista que falta conta como vazia).
- **Os nomes dos campos** são os do `esquema`, o mesmo do workflow que chama o papel; mudou o esquema lá, muda aqui no
  mesmo PR.
