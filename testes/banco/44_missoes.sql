-- Teste: a prospecção de um negócio sem manual é recusada (DEC-164); a missão parada há 5 dias faz o Jean receber
-- "encerro?", que se repete a cada 5 dias enquanto ela continuar parada (DEC-165); e o lembrete por iniciativa dela sai
-- sozinho, mesmo na missão com "aprovar antes" (DEC-166). Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('miss' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 4) n;
DO $t$
DECLARE
  b jsonb := '{"objetivo":"camisetas","publico":"gráficas","em_nome_de":"a AVX","aprovar_antes":true,"janela":{"inicio":"00:00","fim":"23:59"}}';
  p jsonb;
  r jsonb; m bigint; k bigint; f record; qtos int; v_lemb bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('orcamento', 'Manual de teste.', repeat('a', 40));

  -- Um orçamento com "aprovar antes": o Jean libera o primeiro lote, e a primeira mensagem sai.
  r := ml.comando_criar_missao(b, jsonb_build_array(
    jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7881','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')),
    'Bom dia, vocês fazem camisetas?');
  ASSERT (r->>'ok')::boolean, 'missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  UPDATE ml.lotes SET liberado = true, decidido_em = now() WHERE missao_id = m;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, '{}') LOOP
    IF f.acao = 'enviar' THEN PERFORM ml.marcar_enviada(f.mensagem_id); END IF;
  END LOOP;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'contatado', 'a primeira não saiu';

  -- DEC-166: o lembrete por iniciativa dela, 2 dias e meio depois, sai sozinho, sem esperar o "pode" de um lote.
  UPDATE ml.mensagens SET enviada_em = now() - interval '60 hours', criada_em = now() - interval '60 hours' WHERE contato_id = k;
  ASSERT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar() q WHERE q.contato_id = k), 'o contato não entrou para o lembrete';
  r := ml.gravar_resposta(NULL, k, 'Oi, conseguiu ver?', NULL, NULL, NULL, NULL);
  ASSERT (r->>'ok')::boolean, 'o lembrete não entrou na fila: ' || r::text;
  SELECT id INTO v_lemb FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila';
  ASSERT (SELECT lote_id FROM ml.mensagens WHERE id = v_lemb) IS NULL, 'o lembrete entrou num lote';
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, '{}') q WHERE q.mensagem_id = v_lemb AND q.acao = 'enviar'), 'o lembrete esperou a aprovação';

  -- DEC-165: sem movimento há 5 dias, ela pergunta "encerro?" uma vez, com os dias parada.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = v_lemb;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_paradas() x WHERE x.missao_id = m), 'perguntou da missão com movimento';
  UPDATE ml.missoes SET criada_em = now() - interval '9 days' WHERE id = m;
  UPDATE ml.mensagens SET criada_em = now() - interval '6 days', enviada_em = now() - interval '6 days' WHERE contato_id = k;
  UPDATE ml.lotes SET criado_em = now() - interval '9 days', decidido_em = now() - interval '9 days' WHERE missao_id = m;
  UPDATE ml.comandos SET quando = now() - interval '9 days' WHERE missao_id = m;
  -- A mensagem que saiu hoje (a prospecção de ritmo lento, que ainda envia) é movimento: não pergunta.
  UPDATE ml.mensagens SET enviada_em = now() - interval '1 hour' WHERE id = v_lemb;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_paradas() x WHERE x.missao_id = m), 'perguntou da missão que ainda envia';
  UPDATE ml.mensagens SET enviada_em = now() - interval '6 days' WHERE id = v_lemb;
  -- Quase 5 dias: ainda não (a folga é de 5 minutos).
  UPDATE ml.mensagens SET criada_em = now() - interval '4 days 23 hours' WHERE contato_id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_paradas() x WHERE x.missao_id = m), 'perguntou antes dos 5 dias';
  UPDATE ml.mensagens SET criada_em = now() - interval '6 days' WHERE contato_id = k;
  SELECT count(*) INTO qtos FROM ml.missoes_paradas() x WHERE x.missao_id = m AND x.detalhe = '6';
  ASSERT qtos = 1, 'não perguntou da missão parada há 6 dias';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_paradas() x WHERE x.missao_id = m), 'perguntou duas vezes seguidas';
  -- No limite (5 dias menos a folga), diz 5 dias, nunca 4.
  UPDATE ml.missoes SET perguntou_encerrar_em = NULL WHERE id = m;
  UPDATE ml.mensagens SET criada_em = now() - interval '4 days 23 hours 57 minutes', enviada_em = now() - interval '4 days 23 hours 57 minutes' WHERE contato_id = k;
  ASSERT (SELECT x.detalhe FROM ml.missoes_paradas() x WHERE x.missao_id = m) = '5', 'disse menos de 5 dias';
  UPDATE ml.mensagens SET criada_em = now() - interval '6 days', enviada_em = now() - interval '6 days' WHERE contato_id = k;
  -- Continua parada: pergunta de novo 5 dias depois (a rodada que começa um pouco antes não pula).
  UPDATE ml.missoes SET perguntou_encerrar_em = now() - interval '4 days 23 hours 59 minutes' WHERE id = m;
  ASSERT EXISTS (SELECT 1 FROM ml.missoes_paradas() x WHERE x.missao_id = m), 'não perguntou de novo depois de 5 dias';
  -- Com um movimento novo (o contato escreveu), não pergunta.
  UPDATE ml.missoes SET perguntou_encerrar_em = now() - interval '6 days' WHERE id = m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, (SELECT x FROM h WHERE n=1), 'entrada', 'oi', 'recebida');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_paradas() x WHERE x.missao_id = m), 'perguntou da missão que voltou a ter movimento';
  -- A encerrada não entra.
  UPDATE ml.mensagens SET criada_em = now() - interval '6 days' WHERE contato_id = k;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() - interval '6 days' WHERE id = m;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_paradas() x WHERE x.missao_id = m), 'perguntou da missão encerrada';
  -- A secretária nunca entra.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_paradas() x JOIN ml.missoes mi ON mi.id = x.missao_id WHERE mi.papel = 'secretaria'), 'perguntou da secretária';

  -- DEC-164: sem o manual do negócio, a prospecção é recusada; com ele, abre.
  p := jsonb_build_object('papel','prospeccao','negocio','inventado','objetivo','Prospecção de arquitetos','publico','arquitetos',
         'em_nome_de','a Empresa Inventada','aprovar_antes',false,'janela','{"inicio":"00:00","fim":"23:59"}'::jsonb,
         'roteiro','{"nicho": "arquitetos"}'::jsonb);
  r := ml.comando_criar_missao(p, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Um','numero','11 3456-7891',
         'numero_hmac',(SELECT x FROM h WHERE n=4),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura. Se não quiser receber mais, é só me dizer.');
  ASSERT r->>'motivo' = 'sem_manual', 'a prospecção sem manual passou: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'criar_missao' AND motivo = 'sem_manual' AND NOT feito), 'a recusa não ficou anotada';
  PERFORM ml.publicar_manual('negocio_inventado', 'Manual de teste.', repeat('a', 40));
  r := ml.comando_criar_missao(p, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Um','numero','11 3456-7891',
         'numero_hmac',(SELECT x FROM h WHERE n=4),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura. Se não quiser receber mais, é só me dizer.');
  ASSERT (r->>'ok')::boolean, 'a prospecção com manual não abriu: ' || r::text;
END
$t$;
ROLLBACK;
