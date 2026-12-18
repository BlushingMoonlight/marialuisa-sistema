-- Teste: a leitura do painel de TV e a entrada da TV (sql/092; DEC-282; travas 70 e 94). Desligada sem o
-- geral.painel; o código só como SHA-256, 1 por minuto, 3 por hora e 10 por dia, um novo anula o de antes, 5 erros o
-- anulam, vence em 10 minutos e vale uma vez; a entrada encerra o aparelho de antes; a lembrança muda a cada uso, a de
-- antes vale 2 minutos e depois encerra o aparelho; a sessão vencida não lê; a leitura devolve só números; o PUBLIC e o
-- ml_leitura não executam a porta. O relógio é o da transação (o now() não anda): nada depende da hora. Dados
-- inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; c text; s1 jsonb; s2 jsonb; s3 jsonb; v jsonb; m bigint; k bigint;
  tel text := '5511934' || '563' || '972';
  h text := repeat('e', 64);
  sha text;
BEGIN
  -- 1. Desligado (construído desde o sql/103, DEC-298, e nunca ligado por PR): tudo responde "desligado", e nada grava.
  ASSERT (SELECT NOT ligado FROM ml.touch_points WHERE nome = 'geral.painel'), 'o touch point não nasceu desligado';
  ASSERT ml.painel_pedido('codigo', NULL)->>'motivo' = 'desligado', 'pediu o código desligado';
  ASSERT ml.painel_pedido('ler', repeat('a', 64))->>'motivo' = 'desligado', 'leu desligado';
  ASSERT ml.painel_pedido('entrar', repeat('a', 64))->>'motivo' = 'desligado'
     AND ml.painel_pedido('renovar', repeat('a', 64))->>'motivo' = 'desligado', 'entrou ou renovou desligado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.painel_codigos) AND NOT EXISTS (SELECT 1 FROM ml.painel_aparelhos), 'gravou desligado';
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.painel';
  -- O "parar tudo" não apaga a TV: ela só mostra.
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT ml.painel_pedido('ler', repeat('a', 64))->>'motivo' = 'nao_confere', 'o parar tudo apagou a TV';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  DELETE FROM ml.painel_codigos; DELETE FROM ml.painel_sessoes; DELETE FROM ml.painel_aparelhos;

  -- 2. O código: 6 dígitos, só o SHA-256 no banco, 1 por minuto.
  r := ml.painel_pedido('codigo', NULL);
  c := r->>'codigo';
  ASSERT (r->>'ok')::boolean AND c ~ '^[0-9]{6}$', 'o código: ' || r::text;
  ASSERT (SELECT hash = ml.painel_sha(c) AND vence_em = now() + interval '10 minutes' FROM ml.painel_codigos), 'o código não ficou como SHA-256';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.painel_codigos WHERE hash = c), 'o código ficou em texto';
  ASSERT ml.painel_pedido('codigo', NULL)->>'motivo' = 'espere', 'dois códigos no mesmo minuto';
  -- 3 por hora: o primeiro foi há 2 minutos; o segundo sai e anula o primeiro; o terceiro na mesma hora espera.
  UPDATE ml.painel_codigos SET criado_em = now() - interval '2 minutes';
  r := ml.painel_pedido('codigo', NULL);
  ASSERT (r->>'ok')::boolean AND (SELECT count(*) FROM ml.painel_codigos WHERE NOT anulado AND usado_em IS NULL) = 1, 'o código novo não anulou o de antes';
  ASSERT ml.painel_pedido('entrar', ml.painel_sha(c))->>'motivo' = 'nao_confere', 'entrou com o código anulado';
  c := r->>'codigo';
  UPDATE ml.painel_codigos SET criado_em = now() - interval '2 minutes' WHERE criado_em = now();
  INSERT INTO ml.painel_codigos (hash, vence_em, anulado, criado_em) VALUES (repeat('1', 64), now(), true, now() - interval '3 minutes');
  ASSERT ml.painel_pedido('codigo', NULL)->>'motivo' = 'espere', 'o 4º código na hora';
  DELETE FROM ml.painel_codigos WHERE hash = repeat('1', 64);
  -- 10 por dia.
  INSERT INTO ml.painel_codigos (hash, vence_em, anulado, criado_em)
  SELECT repeat('2', 64), now(), true, now() - make_interval(hours => g) FROM generate_series(2, 9) g;
  ASSERT ml.painel_pedido('codigo', NULL)->>'motivo' = 'espere', 'o 11º código no dia';
  DELETE FROM ml.painel_codigos WHERE hash = repeat('2', 64);

  -- 3. Entrar: o hash de fora do formato não chega nem conta; 4 erros não anulam (o código anulado, acima, já contou 1
  -- no código de agora), o 5º anula.
  ASSERT ml.painel_pedido('entrar', c)->>'motivo' = 'nao_confere', 'aceitou o código sem o SHA-256';
  FOR i IN 1..3 LOOP
    ASSERT ml.painel_pedido('entrar', ml.painel_sha('000000' || i))->>'motivo' = 'nao_confere', 'o código errado entrou';
  END LOOP;
  s1 := ml.painel_pedido('entrar', ml.painel_sha(c));
  ASSERT (s1->>'ok')::boolean AND s1->>'sessao' ~ '^[0-9a-f]{64}$' AND s1->>'lembranca' ~ '^[0-9a-f]{64}$', 'a entrada: ' || s1::text;
  ASSERT ml.painel_pedido('entrar', ml.painel_sha(c))->>'motivo' = 'nao_confere', 'o código valeu duas vezes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.painel_sessoes WHERE hash = s1->>'sessao')
     AND NOT EXISTS (SELECT 1 FROM ml.painel_aparelhos WHERE hash = s1->>'lembranca'), 'a sessão ou a lembrança ficou em texto';
  -- O 5º erro anula: um código novo, 5 erros, e o certo já não entra.
  UPDATE ml.painel_codigos SET criado_em = now() - interval '1 day 1 hour';
  r := ml.painel_pedido('codigo', NULL);
  FOR i IN 1..5 LOOP PERFORM ml.painel_pedido('entrar', ml.painel_sha('99999' || i)); END LOOP;
  ASSERT ml.painel_pedido('entrar', ml.painel_sha(r->>'codigo'))->>'motivo' = 'nao_confere', 'entrou depois de 5 erros';
  -- O código vencido não entra.
  UPDATE ml.painel_codigos SET criado_em = now() - interval '1 day 1 hour';
  r := ml.painel_pedido('codigo', NULL);
  UPDATE ml.painel_codigos SET vence_em = now() - interval '1 second' WHERE hash = ml.painel_sha(r->>'codigo');
  ASSERT ml.painel_pedido('entrar', ml.painel_sha(r->>'codigo'))->>'motivo' = 'nao_confere', 'entrou com o código vencido';

  -- 4. Ler: só com a sessão; só números (trava 70).
  m := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca, papel_negocio)
  VALUES (m, 'pessoa', 'Nome Inventado Painel TV', tel, h, 'site', 'teste', 'teste', true, 'rxsync', 2) RETURNING id INTO k;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (k, 'rxsync', 'ficha.iniciada', true, 'teste');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado) VALUES (k, h, 'entrada', 'texto', 'texto secreto inventado TV', 'recebida');
  INSERT INTO ml.diario (papel, operacao, resultado, apelido) VALUES ('maria', 'chat', 'ok', 'c-0000b001');
  ASSERT ml.painel_pedido('ler', ml.painel_sha('nada'))->>'motivo' = 'nao_confere', 'leu sem sessão';
  r := ml.painel_pedido('ler', ml.painel_sha(s1->>'sessao'));
  ASSERT (r->>'ok')::boolean, 'não leu: ' || r::text;
  v := r->'numeros';
  ASSERT (v->'empresa'->'papeis'->'maria'->>'ultima_hora')::int >= 1, 'a última hora: ' || (v->'empresa')::text;
  ASSERT (SELECT (x->>'leads_30_dias')::int >= 1 FROM jsonb_array_elements(v->'marcas') x WHERE x->>'marca' = 'rxsync'), 'o lead';
  ASSERT jsonb_typeof(v->'esperam'->'lotes') = 'number' AND jsonb_typeof(v->'verba'->'gasto_mes') = 'number', 'o que espera e a verba';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'marcas') x WHERE x->>'marca' IN ('teste', 'jean')), 'a marca de teste ou a do Jean';
  -- Todo valor é número, menos a hora, o estado da cerca, o nome curto de cada marca e os tipos das listas fixas (o que
  -- cada papel faz agora, os nós e as operações das passagens, o estado da frente, quem pôs a meta e a data; DEC-289), os
  -- estados do andamento e as horas dele (DEC-447); o nicho e a cidade da frente, da cerca do Jean, ficam de fora da conta.
  v := jsonb_set(v, '{frentes}', (SELECT COALESCE(jsonb_agg(x - 'nicho' - 'cidade'), '[]') FROM jsonb_array_elements(v->'frentes') x));
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_path_query(v, 'strict $.**') x
                     WHERE jsonb_typeof(x) = 'string' AND x NOT IN (v->'em', v->'empresa'->'cerca')
                       AND x #>> '{}' NOT IN ('rxsync', 'avx')
                       AND x #>> '{}' NOT IN ('escrevendo_o_plano', 'decidindo_uma_excecao', 'buscando_na_internet', 'montando_uma_ficha',
                             'descartando_um_contato', 'lendo_uma_resposta', 'escrevendo_uma_mensagem', 'conferindo_uma_mensagem',
                             'segurando_uma_mensagem', 'medindo_as_frentes', 'parado_no_teto', 'esperando',
                             'diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista', 'n8n', 'jean', 'internet', 'contatos',
                             'chat', 'batch', 'busca', 'receber', 'enviar', 'descartar', 'reter', 'teto', 'revisar', 'transcrever',
                             'pedir', 'entregar', 'avisar', 'decidir', 'ativa', 'freada', 'partida',
                             'sem_cerca', 'ligada', 'pausada', 'parar_tudo', 'dentro', 'fora', 'pedido', 'proposta', 'valendo',
                             'vetado', 'recusado', 'substituido', 'falhou', 'um_por_um', 'ia_mes', 'ia_dia', 'cerca_mes', 'cerca_dia')
                       AND x #>> '{}' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                       AND x #>> '{}' !~ '^([0-9]{4}-[0-9]{2}-[0-9]{2}T)?[0-9]{2}:[0-9]{2}$'), 'um texto na TV: ' || v::text;
  ASSERT position('Inventado' IN v::text) = 0 AND position('secreto' IN v::text) = 0 AND position(tel IN v::text) = 0
     AND position('c-0000b001' IN v::text) = 0, 'nome, texto, número ou apelido na TV';

  -- 5. Renovar: a lembrança muda; a de antes vale 2 minutos e, depois, encerra o aparelho.
  s2 := ml.painel_pedido('renovar', ml.painel_sha(s1->>'lembranca'));
  ASSERT (s2->>'ok')::boolean AND s2->>'lembranca' <> s1->>'lembranca', 'a lembrança não mudou';
  ASSERT ml.painel_pedido('ler', ml.painel_sha(s1->>'sessao'))->>'motivo' = 'nao_confere', 'a sessão de antes ainda lê';
  ASSERT (ml.painel_pedido('ler', ml.painel_sha(s2->>'sessao'))->>'ok')::boolean, 'a sessão nova não lê';
  s3 := ml.painel_pedido('renovar', ml.painel_sha(s1->>'lembranca'));
  ASSERT (s3->>'ok')::boolean, 'a lembrança de antes não valeu nos 2 minutos';
  UPDATE ml.painel_aparelhos SET usado_em = now() - interval '3 minutes' WHERE encerrado_em IS NULL;
  ASSERT ml.painel_pedido('renovar', ml.painel_sha(s2->>'lembranca'))->>'motivo' = 'nao_confere', 'a lembrança velha não encerrou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.painel_aparelhos WHERE encerrado_em IS NULL), 'o aparelho ficou';
  ASSERT ml.painel_pedido('renovar', ml.painel_sha(s3->>'lembranca'))->>'motivo' = 'nao_confere', 'o aparelho encerrado renovou';

  -- 6. Um aparelho por vez e a sessão vencida.
  UPDATE ml.painel_codigos SET criado_em = now() - interval '1 day 1 hour';
  r := ml.painel_pedido('codigo', NULL);
  s1 := ml.painel_pedido('entrar', ml.painel_sha(r->>'codigo'));
  UPDATE ml.painel_codigos SET criado_em = now() - interval '1 day 1 hour';
  r := ml.painel_pedido('codigo', NULL);
  s2 := ml.painel_pedido('entrar', ml.painel_sha(r->>'codigo'));
  ASSERT (SELECT vence_em = now() + interval '90 days' FROM ml.painel_aparelhos WHERE encerrado_em IS NULL), 'o aparelho não vence em 90 dias';
  ASSERT ml.painel_pedido('renovar', ml.painel_sha(s1->>'lembranca'))->>'motivo' = 'nao_confere', 'o aparelho de antes renovou';
  ASSERT ml.painel_pedido('ler', ml.painel_sha(s1->>'sessao'))->>'motivo' = 'nao_confere', 'o aparelho de antes leu';
  UPDATE ml.painel_sessoes SET vence_em = now() - interval '1 second' WHERE hash = ml.painel_sha(s2->>'sessao');
  ASSERT ml.painel_pedido('ler', ml.painel_sha(s2->>'sessao'))->>'motivo' = 'nao_confere', 'a sessão vencida leu';
  -- A lembrança de 30 dias sem uso não renova.
  UPDATE ml.painel_aparelhos SET usado_em = now() - interval '30 days 1 minute' WHERE encerrado_em IS NULL;
  ASSERT ml.painel_pedido('renovar', ml.painel_sha(s2->>'lembranca'))->>'motivo' = 'nao_confere', 'renovou com 30 dias sem uso';
  -- Os 90 dias no máximo, mesmo com uso.
  UPDATE ml.painel_aparelhos SET usado_em = now(), vence_em = now() - interval '1 second' WHERE encerrado_em IS NULL;
  ASSERT ml.painel_pedido('renovar', ml.painel_sha(s2->>'lembranca'))->>'motivo' = 'nao_confere', 'renovou depois dos 90 dias';
  ASSERT (SELECT vence_em FROM ml.painel_aparelhos ORDER BY id DESC LIMIT 1) IS NOT NULL, 'sem o fim do aparelho';
  ASSERT ml.painel_pedido('xyz', repeat('a', 64))->>'motivo' = 'nao_confere', 'a ação desconhecida';

  -- 7. Só a porta: o PUBLIC e o ml_leitura não a executam.
  ASSERT NOT has_function_privilege('public', 'ml.painel_pedido(text, text)', 'EXECUTE'), 'o PUBLIC executa a porta';
  ASSERT NOT has_function_privilege('public', 'ml.painel_numeros()', 'EXECUTE'), 'o PUBLIC executa os números';
  ASSERT NOT has_function_privilege('ml_leitura', 'ml.painel_pedido(text, text)', 'EXECUTE'), 'o ml_leitura executa a porta';
END
$t$;
ROLLBACK;
