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
- **Quem roda:** o n8n, com o modelo novo, na troca de modelo (DEC-241): o comando 79 ("trocar modelo") anota o
  pedido, e o 80 manda cada caso ao 06 com o modelo em teste e confere as respostas por código; a tabela de modelos só
  muda com todos os casos certos. E antes de uma mudança da Analista. A publicação (o 03, no Merge) grava cada arquivo
  no banco como `testes_<papel>`. Nada aqui chama a IA na CI, que só confere o formato (`scripts/verificar.mjs`) e o
  conferidor do 80 (`testes/n8n/trocar_modelo.mjs`).

## O formato

Cada arquivo é um JSON com o `papel` (o mesmo nome do arquivo), a `descricao`, as `regras` (a instrução que o 80
manda ao modelo, a mesma do workflow que chama o papel), o `esquema` (o JSON Schema da resposta, o mesmo do workflow;
na Revisora, `"juiz"`, e o 80 usa o esquema e as regras do juiz, como o 24) e os `casos`, pelo menos 6. Cada caso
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
