-- Teste: o "criar missão" e o "aprovar lote" (travas 1, 2, 7, 9, 18, 21, 24 e 28). Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('num' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 20) n;
DO $t$
DECLARE
  b jsonb := '{"objetivo":"camisetas","publico":"gráficas","em_nome_de":"a AVX","aprovar_antes":true}';
  r jsonb; m bigint;
BEGIN
  -- Briefing incompleto.
  r := ml.criar_missao('{"objetivo":"x"}', jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7890',
        'numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público',
        'horario_atendimento','{"inicio":"08:00","fim":"18:00"}')));
  ASSERT r->>'motivo' = 'briefing_incompleto', 'briefing incompleto passou: ' || r::text;
  -- Sem origem ou base legal.
  r := ml.criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7890',
        'numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','',
        'horario_atendimento','{"inicio":"08:00"}')));
  ASSERT r->'recusas'->0->>'motivo' = 'sem_origem_ou_base_legal', 'sem base legal passou: ' || r::text;
  -- Origem de conversa não existe na lista.
  r := ml.criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7890',
        'numero_hmac',(SELECT x FROM h WHERE n=1),'origem','conversa','origem_detalhe','x','base_legal','y','horario_atendimento','{}')));
  ASSERT r->'recusas'->0->>'motivo' = 'sem_origem_ou_base_legal', 'origem "conversa" passou';
  -- Sem horário e sem janela.
  r := ml.criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7890',
        'numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')));
  ASSERT r->'recusas'->0->>'motivo' = 'sem_horario', 'sem horário passou: ' || r::text;
  -- Janela que não vale (null em JSON, {}) conta como sem janela (trava 2).
  r := ml.criar_missao(b || '{"janela":null}', jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7890',
        'numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público','horario_atendimento',null)));
  ASSERT r->'recusas'->0->>'motivo' = 'sem_horario', 'janela null passou: ' || r::text;
  r := ml.criar_missao(b || '{"janela":{}}', jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7890',
        'numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')));
  ASSERT r->>'motivo' = 'janela_invalida', 'janela vazia passou: ' || r::text;
  r := ml.criar_missao(b || '{"janela":{"dias":[1],"inicio":"29:00"}}', jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7890',
        'numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')));
  ASSERT r->>'motivo' = 'janela_invalida', 'hora 29:00 passou: ' || r::text;
  r := ml.criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7890',
        'numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público','horario_atendimento','{}'::jsonb)));
  ASSERT r->'recusas'->0->>'motivo' = 'horario_invalido', 'horário vazio passou: ' || r::text;
  ASSERT NOT ml.dentro_da_janela('null'::jsonb, now()) AND NOT ml.dentro_da_janela('{}'::jsonb, now()), 'janela que não vale deixou sair';
  -- Número que só apareceu no texto de uma conversa (travas 9 e 24); por indicação do Jean, entra.
  PERFORM ml.anotar_citados(ARRAY[(SELECT x FROM h WHERE n=2)]);
  r := ml.criar_missao(b || '{"janela":{"inicio":"09:00","fim":"18:00"}}', jsonb_build_array(jsonb_build_object('tipo','empresa','nome','B',
        'numero','11 3456-7891','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')));
  ASSERT r->'recusas'->0->>'motivo' = 'numero_de_conversa', 'número de conversa passou: ' || r::text;
  -- Grupo com convite vindo de conversa (não há essa origem) e grupo pela pesquisa.
  r := ml.criar_missao(b || '{"janela":{"inicio":"00:00","fim":"23:59"}}', jsonb_build_array(jsonb_build_object('tipo','grupo','nome','G','numero','120363000000000000@g.us',
        'numero_hmac',(SELECT x FROM h WHERE n=3),'origem','pesquisa','origem_detalhe','convite','base_legal','x')));
  ASSERT r->'recusas'->0->>'motivo' = 'grupo_sem_convite_valido', 'grupo sem convite válido passou: ' || r::text;
  -- Bloqueado e na lista dos que ela não responde.
  INSERT INTO ml.bloqueios VALUES ((SELECT x FROM h WHERE n=4));
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES ((SELECT x FROM h WHERE n=5), '0005');
  r := ml.criar_missao(b || '{"janela":{"inicio":"00:00","fim":"23:59"}}', jsonb_build_array(
        jsonb_build_object('tipo','empresa','nome','C','numero','11 3456-7894','numero_hmac',(SELECT x FROM h WHERE n=4),'origem','pesquisa','origem_detalhe','s','base_legal','b'),
        jsonb_build_object('tipo','empresa','nome','D','numero','11 3456-7895','numero_hmac',(SELECT x FROM h WHERE n=5),'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  ASSERT r->'recusas'->0->>'motivo' = 'bloqueado' AND r->'recusas'->1->>'motivo' = 'nao_responder', 'bloqueado ou lista passou: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes), 'missão criada mesmo com recusa';
  -- A certa: com "aprovar antes", nasce aguardando e com o lote não liberado.
  r := ml.criar_missao(b || '{"janela":{"inicio":"00:00","fim":"23:59"}}', jsonb_build_array(
        jsonb_build_object('tipo','empresa','nome','E','numero','11 3456-7896','numero_hmac',(SELECT x FROM h WHERE n=6),'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'missão certa recusada: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'aguardando', 'não nasceu aguardando';
  ASSERT NOT (SELECT liberado FROM ml.lotes WHERE id = (r->>'lote_id')::bigint), 'lote nasceu liberado com aprovar antes';
  -- Já em missão ativa.
  r := ml.criar_missao(b || '{"janela":{"inicio":"00:00","fim":"23:59"}}', jsonb_build_array(
        jsonb_build_object('tipo','empresa','nome','E','numero','11 3456-7896','numero_hmac',(SELECT x FROM h WHERE n=6),'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  ASSERT r->'recusas'->0->>'motivo' = 'ja_em_missao_ativa', 'número em duas missões ativas';
  -- Aprovar lote, pelo número (DEC-170): o lote que não existe não libera; o que espera libera e a missão anda.
  r := ml.aprovar_lote(0, 'aprovar');
  ASSERT r->>'motivo' = 'lote_invalido', 'um lote que não existe liberou';
  r := ml.aprovar_lote((SELECT id FROM ml.lotes WHERE missao_id = m), 'aprovar');
  ASSERT (r->>'ok')::boolean AND (SELECT liberado FROM ml.lotes WHERE missao_id = m), 'o lote que esperava não liberou';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'em_andamento', 'missão não andou';
  -- O lote já decidido não é decidido de novo.
  r := ml.aprovar_lote((SELECT id FROM ml.lotes WHERE missao_id = m), 'aprovar');
  ASSERT r->>'motivo' = 'lote_invalido', 'o lote foi aprovado duas vezes';
  -- O resultado de cada comando fica em ml.comandos, com o motivo fixo.
  ASSERT (SELECT count(*) FROM ml.comandos WHERE NOT feito) >= 7 AND (SELECT count(*) FROM ml.comandos WHERE feito) = 2, 'comandos não anotados';
END
$t$;
ROLLBACK;
