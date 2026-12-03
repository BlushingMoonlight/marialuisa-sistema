-- Teste: os comandos 10 e 12 com a mensagem do lote na fila e as recusas que o Projeto lê (DEC-080). Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('cmd' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 10) n;
DO $t$
DECLARE
  b jsonb := '{"objetivo":"camisetas","publico":"gráficas","em_nome_de":"a AVX","aprovar_antes":true,"janela":{"inicio":"00:00","fim":"23:59"}}';
  c jsonb;
  r jsonb; m bigint; k1 bigint; k2 bigint;
BEGIN
  c := jsonb_build_array(
    jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7801','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público'),
    jsonb_build_object('tipo','empresa','nome','B','numero','11 3456-7802','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','site','base_legal','contato público'));
  -- Sem a mensagem do lote: recusa e não cria nada.
  r := ml.comando_criar_missao(b, c, '  ');
  ASSERT r->>'motivo' = 'sem_mensagem', 'sem mensagem passou: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes), 'missão criada sem mensagem';
  r := ml.comando_criar_missao(b, c, repeat('a', 4001));
  ASSERT r->>'motivo' = 'mensagem_longa', 'mensagem longa passou: ' || r::text;
  -- Briefing que não é objeto.
  r := ml.comando_criar_missao('"x"', c, 'Oi');
  ASSERT r->>'motivo' = 'briefing_incompleto', 'briefing de texto passou: ' || r::text;
  -- Recusa de contato: a posição e o motivo ficam no comando, sem o dado, e a "Ler estado" mostra.
  INSERT INTO ml.bloqueios VALUES ((SELECT x FROM h WHERE n=2));
  r := ml.comando_criar_missao(b, c, 'Bom dia, tudo bem?');
  ASSERT r->>'motivo' = 'contato_recusado', 'contato bloqueado passou: ' || r::text;
  ASSERT (SELECT recusas FROM ml.comandos ORDER BY id DESC LIMIT 1) = '[{"posicao": 1, "motivo": "bloqueado"}]'::jsonb, 'recusas não anotadas';
  ASSERT ml.ler_estado()->'ultimos_comandos'->0->'recusas'->0->>'motivo' = 'bloqueado', 'a Ler estado não mostra as recusas';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens), 'mensagem na fila sem missão';
  DELETE FROM ml.bloqueios;
  -- A certa: a mensagem entra na fila para os dois, presa até o "aprovar lote" (trava 7).
  r := ml.comando_criar_missao(b, c, 'Bom dia, tudo bem?');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila')::int = 2, 'fila do primeiro lote: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila' AND direcao = 'saida' AND lote_id = (r->>'lote_id')::bigint) = 2, 'mensagens fora da fila';
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  ASSERT (ml.liberar_envio((SELECT min(id) FROM ml.mensagens)))->>'motivo' = 'lote_nao_liberado', 'saiu antes do aprovar lote';
  -- A "Ler estado" nunca traz o texto das mensagens, e traz o lote que espera a aprovação, pelo número (DEC-170).
  ASSERT ml.ler_estado()->'missoes'->0->'lotes_esperando'->0->>'lote_id' = (SELECT id FROM ml.lotes WHERE missao_id = m)::text,
    'o lote que espera não apareceu na Ler estado';
  ASSERT position('Bom dia, tudo bem?' IN ml.ler_estado()::text) = 0, 'o texto da mensagem apareceu na Ler estado';
  PERFORM ml.aprovar_lote((SELECT id FROM ml.lotes WHERE missao_id = m), 'aprovar');
  SELECT min(id) INTO k1 FROM ml.contatos WHERE missao_id = m;
  SELECT max(id) INTO k2 FROM ml.contatos WHERE missao_id = m;
  -- O recado a um contato: só ele recebe.
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k1)), 'Um recado');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila')::int = 1, 'recado: ' || r::text;
  ASSERT (SELECT contato_id FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint) = k1, 'recado foi a outro contato';
  -- O mesmo lote não enfileira duas vezes.
  ASSERT ml.enfileirar_lote((r->>'lote_id')::bigint, 'de novo', ARRAY[k1, k2]) = 0, 'o lote enfileirou duas vezes';
  -- Encerrar agradecendo sem texto: recusa e a missão continua.
  UPDATE ml.contatos SET estado = 'respondeu' WHERE missao_id = m;
  r := ml.comando_pausar_missao(m, 'encerrar', true, '{}', '');
  ASSERT r->>'motivo' = 'sem_mensagem' AND (SELECT estado FROM ml.missoes WHERE id = m) <> 'encerrada', 'encerrou sem o texto do agradecimento';
  -- Com o texto: agradece a quem respondeu, menos o escolhido.
  r := ml.comando_pausar_missao(m, 'encerrar', true, ARRAY[k2], 'Obrigada pela resposta');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila')::int = 1, 'agradecimento: ' || r::text;
  ASSERT (SELECT contato_id FROM ml.mensagens WHERE lote_id = (r->>'lote_agradecimento')::bigint) = k1, 'agradeceu ao escolhido';
  -- O campo que não vale é anotado como recusa.
  r := ml.recusar_comando('parar_tudo', NULL, 'ligado_invalido');
  ASSERT r->>'motivo' = 'ligado_invalido' AND (SELECT motivo FROM ml.comandos ORDER BY id DESC LIMIT 1) = 'ligado_invalido', 'recusa não anotada';
END
$t$;
ROLLBACK;
