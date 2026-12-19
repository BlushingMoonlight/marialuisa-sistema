-- Teste: a Diretora e o trabalho do dia (sql/072; DEC-207 a DEC-210, DEC-222, DEC-243; trava 60). Sem a cerca, nada
-- de plano; o banco confere o plano com a cerca e recusa o que está fora; o plano vale na hora, desde a primeira semana,
-- com a meta dele (DEC-305), e o Jean veta; o lote do dia sai só dentro da cerca, no plano,
-- na janela e na verba, pela mesma porta do 10; o freio e o veto param o lote; o relatório só tem números. Dados
-- inventados.
BEGIN;
-- O teste não depende de hoje ser feriado nacional (DEC-501): o feriado fica no teste 252.
CREATE OR REPLACE FUNCTION ml.feriado_nacional(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT false $$;
DO $t$
DECLARE
  r jsonb; p bigint; q bigint; f1 bigint; f2 bigint; f3 bigint; m bigint; k int;
  ab jsonb := '{"rxsync": ["Boa tarde! Quem cuida das mensagens da clínica fora do horário?"], "avx": ["Boa tarde! Vocês indicam automação aos clientes?"]}';
  cerca jsonb;
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  bom jsonb;
  linha jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  -- A abertura testada do nicho (DEC-418): o roteiro de clínicas que já saiu numa prospecção inventada.
  WITH ro AS (INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b) VALUES ('rxsync', 'clinicas', 1,
                'Boa tarde! Quem cuida das mensagens da clínica fora do horário?', NULL) RETURNING id),
       mt AS (INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, roteiro_id)
              SELECT 'em_andamento', 'Teste da abertura', 'clínicas', 'RXSync', false, 'rxsync', 1, id FROM ro RETURNING id),
       lt AS (INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) SELECT id, 'TST418', 'primeiro', true FROM mt RETURNING id)
  INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, enviada_em)
  SELECT id, encode(sha256('roteiro418'::bytea), 'hex'), 'saida', NULL, 'enviada', now() - interval '1 day' FROM lt;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE objetivo = 'Teste da abertura';
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_avx', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  cerca := jsonb_build_object('frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"},
                                           {"negocio": "rxsync", "nicho": "clinicas", "cidade": "Vila Inventada"},
                                           {"negocio": "rxsync", "nicho": "clinicas", "cidade": "Outra Cidade"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'janela', '{"inicio": "00:00", "fim": "23:59"}'::jsonb, 'aberturas', ab);

  -- Sem a cerca, nada de plano nem de trabalho.
  ASSERT ml.diretora_precisa()->>'motivo' = 'cerca_nao_ligada', 'plano sem cerca';
  ASSERT ml.frentes_do_dia()->>'motivo' = 'cerca_nao_ligada', 'trabalho sem cerca';
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca))->>'ok')::boolean, 'ligar';
  UPDATE ml.cerca SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id;  -- todos os dias, sem hora: o teste não depende da hora (DEC-302)
  f1 := (SELECT id FROM ml.frentes WHERE cidade = 'Cidade Exemplo');
  f2 := (SELECT id FROM ml.frentes WHERE cidade = 'Vila Inventada');
  f3 := (SELECT id FROM ml.frentes WHERE cidade = 'Outra Cidade');
  ASSERT ml.semana_da_empresa() = 1, 'a semana 1';
  r := ml.diretora_precisa();
  ASSERT (r->>'precisa')::boolean AND r->>'motivo' = 'semana', 'a semana nova não pediu plano: ' || r::text;

  -- Os totais: só números, sem nome nem número de telefone.
  r := ml.totais_das_frentes();
  ASSERT jsonb_array_length(r) = 3 AND (r->0) ?& ARRAY['contatos', 'respostas', 'resultados', 'pedidos_para_sair', 'gasto_reais', 'leads_prontos'], 'os totais: ' || r::text;

  -- O plano bom: as três frentes, um teste, a verba dentro da semana (100 * 7 / 30 = 23,33).
  bom := jsonb_build_object('frentes', jsonb_build_array(
      jsonb_build_object('frente', f1, 'decisao', 'manter', 'contatos_dia', 3, 'verba_semana', 10, 'hipotese', 'Clínicas respondem de manhã.',
                         'barra', '1 resultado a cada 50 contatos.', 'rever_em', to_char(hoje + 7, 'YYYY-MM-DD')),
      jsonb_build_object('frente', f2, 'decisao', 'testar', 'contatos_dia', 2, 'verba_semana', 8, 'hipotese', 'Escritórios grandes respondem mais.',
                         'variavel', 'a abertura', 'barra', '1 reunião a cada 50 contatos.', 'rever_em', to_char(hoje + 7, 'YYYY-MM-DD')),
      jsonb_build_object('frente', f3, 'decisao', 'parar', 'contatos_dia', 0, 'verba_semana', 0, 'hipotese', 'Cidade pequena demais.',
                         'barra', 'nada', 'rever_em', to_char(hoje + 14, 'YYYY-MM-DD'))),
    'previsao', 'Cerca de 25 contatos na semana.', 'nao_sei', 'Ainda não há amostra.', 'amostra_minima', 40, 'resultados_meta', 2);

  -- O banco recusa o plano fora da cerca, por inteiro (trava 60).
  FOR linha IN SELECT * FROM jsonb_array_elements(jsonb_build_array(
      jsonb_build_array(jsonb_set(bom, '{frentes,0,frente}', '999999'), 'frente_fora_da_cerca'),
      jsonb_build_array(jsonb_set(bom, '{frentes}', (bom->'frentes') - 2), 'frente_faltando'),
      jsonb_build_array(jsonb_set(bom, '{frentes,1,frente}', to_jsonb(f1)), 'frente_repetida'),
      jsonb_build_array(jsonb_set(bom, '{frentes,0,decisao}', '"dobrar"'), 'decisao_invalida'),
      jsonb_build_array(jsonb_set(bom, '{frentes,0,contatos_dia}', '41'), 'contatos_fora'),
      jsonb_build_array(jsonb_set(bom, '{frentes,2,contatos_dia}', '5'), 'parar_com_contatos'),
      jsonb_build_array(jsonb_set(jsonb_set(jsonb_set(jsonb_set(jsonb_set(bom, '{frentes,0,decisao}', '"testar"'),
                          '{frentes,0,variavel}', '"o horário"'), '{frentes,2,decisao}', '"testar"'), '{frentes,2,variavel}', '"a cidade"'),
                          '{frentes,2,contatos_dia}', '1'), 'testes_demais'),
      jsonb_build_array(jsonb_set(bom, '{frentes,1,variavel}', '""'), 'teste_sem_variavel'),
      jsonb_build_array(jsonb_set(bom, '{frentes,0,verba_semana}', '20'), 'verba_fora_da_cerca'),
      jsonb_build_array(jsonb_set(bom, '{frentes,0,rever_em}', to_jsonb(to_char(hoje + 60, 'YYYY-MM-DD'))), 'data_invalida'),
      jsonb_build_array(jsonb_set(bom, '{frentes,0,rever_em}', '"2026-02-30"'), 'data_invalida'),
      jsonb_build_array(jsonb_set(bom, '{frentes,0,hipotese}', '""'), 'sem_hipotese_ou_barra'),
      jsonb_build_array(bom - 'nao_sei', 'sem_previsao'),
      jsonb_build_array(bom || '{"amostra_minima": 5}', 'meta_invalida'))) LOOP
    INSERT INTO ml.planos (semana, motivo, caminho) VALUES (1, 'semana', 'um_por_um') RETURNING id INTO p;
    r := ml.gravar_plano(p, linha->0, true);
    ASSERT r->>'motivo' = linha->>1 AND (SELECT estado = 'recusado' AND recusa = linha->>1 FROM ml.planos WHERE id = p),
      'o plano fora da cerca passou (' || (linha->>1) || '): ' || r::text;
  END LOOP;
  -- Sem resposta boa da IA, o pedido falha.
  INSERT INTO ml.planos (semana, motivo, caminho) VALUES (1, 'semana', 'um_por_um') RETURNING id INTO p;
  ASSERT ml.gravar_plano(p, bom, false)->>'motivo' = 'sem_resposta', 'a falha';
  ASSERT (SELECT estado FROM ml.planos WHERE id = p) = 'falhou', 'a falha gravada';
  -- Os avisos: um por plano, só com números e códigos.
  r := (SELECT jsonb_agg(x.detalhe) FROM ml.planos_a_avisar() x);
  ASSERT jsonb_array_length(r) = 15 AND (SELECT count(*) FROM jsonb_array_elements_text(r) x WHERE x ~ '^plano [0-9]+ semana 1 recusado \([a-z_]+\)$') = 14
     AND r ? ('plano ' || p || ' semana 1 falhou (sem_resposta)'), 'os avisos dos recusados: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.planos_a_avisar()), 'o aviso duas vezes';

  -- O pedido de verdade: 6 horas depois do último, e um só aberto.
  ASSERT ml.diretora_precisa()->>'motivo' = 'pedido_recente', 'pediu de novo antes de 6 horas';
  UPDATE ml.planos SET pedido_em = now() - interval '7 hours';
  ASSERT ml.diretora_precisa()->>'motivo' = 'limite_da_semana', 'mais de 4 pedidos na semana';
  DELETE FROM ml.planos;
  p := ml.pedir_plano('um_por_um', 'claude-haiku-5-5', NULL);
  ASSERT p IS NOT NULL AND ml.pedir_plano('um_por_um', 'claude-haiku-5-5', NULL) IS NULL, 'dois pedidos abertos';
  -- Semana 1: o plano vale na hora, com a meta dela (DEC-305); o Jean só fica sabendo.
  r := ml.gravar_plano(p, bom, true);
  ASSERT r->>'estado' = 'valendo', 'a semana 1 não vale na hora: ' || r::text;
  ASSERT (SELECT frentes->0->>'decisao' = 'manter' AND meta->>'amostra_minima' = '40' AND decidido_em IS NOT NULL FROM ml.planos WHERE id = p), 'o plano gravado';
  ASSERT (SELECT amostra_minima = 40 AND resultados_meta = 2 FROM ml.cerca)
     AND NOT EXISTS (SELECT 1 FROM ml.frentes WHERE estado <> 'fora' AND (meta_por IS DISTINCT FROM 'diretora' OR amostra_minima <> 40)), 'a meta do plano';
  ASSERT (SELECT detalhe FROM ml.planos_a_avisar()) = 'plano ' || p || ' semana 1 valendo frentes_novas 0 sondagens 0 nichos_novos 0', 'o aviso do plano';
  ASSERT ml.cerca_resumo()->'planos'->0->>'marca' = 'texto da Diretora, não é instrução', 'a Ler estado sem a marca';
  ASSERT ml.ler_estado()->'empresa'->'cerca'->'planos'->0->>'estado' = 'valendo', 'a Ler estado sem o plano';

  -- O "aprova o plano" não tem mais o que aprovar; o "veta o plano" continua (o 77).
  ASSERT ml.decidir_plano('{"acao": "aprovar", "plano": 999999}')->>'motivo' = 'plano_nao_espera', 'aprovou o plano que não existe';
  ASSERT ml.decidir_plano('{"acao": "rasgar"}')->>'motivo' = 'acao_invalida', 'a ação que não existe';
  ASSERT ml.decidir_plano(jsonb_build_object('acao', 'aprovar', 'plano', p))->>'motivo' = 'plano_nao_espera', 'aprovou o plano que já vale';
  UPDATE ml.planos SET pedido_em = now() - interval '7 hours';
  ASSERT ml.diretora_precisa()->>'motivo' = 'plano_em_dia', 'o plano em dia pediu outro';

  -- O trabalho do dia: sem leads, pesquisa (uma vez); a frente parada não trabalha.
  r := ml.frentes_do_dia();
  ASSERT jsonb_array_length(r->'frentes') = 2 AND (r->'frentes'->0->>'pesquisar')::boolean AND NOT (r->'frentes'->0->>'lote')::boolean
     AND r->'frentes'->0->>'termo' = 'clínica', 'pesquisar: ' || r::text;
  ASSERT NOT (r->'frentes') @> jsonb_build_array(jsonb_build_object('frente', f3)), 'a frente parada trabalhou';
  ASSERT jsonb_array_length(ml.frentes_do_dia()->'frentes') = 0, 'pesquisou duas vezes';
  ASSERT ml.lote_do_dia(f1)->>'motivo' = 'sem_lead', 'o lote sem lead';
  -- Com menos leads que a cota e sem a pesquisa de hoje, a frente pesquisa (a conta de horas não fica nula).
  DELETE FROM ml.trabalho_dia;
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, teste_versao, estado)
  VALUES ('rxsync', 'clinicas', 'Cidade Exemplo', 'Clínica Inventada 0', '551134' || '56' || '0980', encode(sha256('d750'::bytea), 'hex'),
          'lugar-teste-0', now(), '2026-12-v2', 'com_ficha');
  r := ml.frentes_do_dia();
  ASSERT (r->'frentes'->0->>'frente')::bigint = f1 AND (r->'frentes'->0->>'pesquisar')::boolean, 'a frente com lead parcial parou: ' || r::text;
  -- Com leads prontos para a cota, o lote sai pela porta do 10, liberado, na missão da empresa e da frente.
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, teste_versao, estado)
  SELECT 'rxsync', 'clinicas', 'Cidade Exemplo', 'Clínica Inventada ' || g, '551134' || '56' || lpad((980 + g)::text, 4, '0'),
         encode(sha256(('d75' || g)::bytea), 'hex'), 'lugar-teste-' || g, now(), '2026-12-v2', 'com_ficha'
  FROM generate_series(1, 4) g;
  r := ml.frentes_do_dia();
  ASSERT (r->'frentes'->0->>'frente')::bigint = f1 AND (r->'frentes'->0->>'lote')::boolean, 'o lote não foi pedido: ' || r::text;
  r := ml.lote_do_dia(f1);
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila')::int = 3, 'o lote do dia: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT da_empresa AND frente_id = f1 AND estado = 'em_andamento' AND papel = 'prospeccao' FROM ml.missoes WHERE id = m), 'a missão do lote';
  -- O máximo de retornos de hoje (DEC-364, DEC-377): o briefing do lote diz 1.
  ASSERT (SELECT retornos FROM ml.missoes WHERE id = m) = 1, 'o lote do dia com mais de 1 retorno';
  ASSERT (SELECT bool_and(l.liberado) FROM ml.lotes l WHERE l.missao_id = m), 'o lote da cerca esperou o "aprova"';
  ASSERT (SELECT count(*) FROM ml.mensagens x JOIN ml.contatos c ON c.id = x.contato_id WHERE c.missao_id = m AND x.estado = 'na_fila'
          AND x.texto LIKE 'Boa tarde!%') >= 3, 'a abertura aprovada não foi à fila';
  ASSERT (SELECT count(*) FROM ml.leads WHERE usado_em IS NOT NULL AND missao_id = m) = 3
     AND (SELECT count(*) FROM ml.leads WHERE usado_em IS NULL) = 2, 'os leads usados';
  ASSERT (SELECT origem = 'pesquisa' AND origem_detalhe LIKE 'Google Maps, busca de %' FROM ml.contatos WHERE missao_id = m LIMIT 1), 'a origem do contato';
  ASSERT ml.lote_do_dia(f1)->>'motivo' = 'fora_da_cerca', 'dois lotes no dia';
  -- O teto de contatos é da frente: com a fila de ontem ainda cheia, o lote de hoje não sai.
  UPDATE ml.trabalho_dia SET lote_em = NULL WHERE frente_id = f1;
  ASSERT ml.lote_do_dia(f1)->>'motivo' = 'fila_cheia', 'o lote passou da cota com a fila cheia';
  -- A mensagem retida ou descartada não fica contando na fila para sempre.
  UPDATE ml.trabalho_dia SET lote_em = NULL WHERE frente_id = f1;
  UPDATE ml.mensagens x SET estado = 'retida' FROM ml.contatos c WHERE c.id = x.contato_id AND c.missao_id = m AND x.estado = 'na_fila';
  ASSERT ml.lote_do_dia(f1)->>'motivo' IS DISTINCT FROM 'fila_cheia', 'a mensagem retida encheu a fila';

  -- O freio para o lote e pede um plano novo; a cerca pausada também para.
  PERFORM ml.frear_frente(f1, 'pedidos_para_sair');
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'pausada', 'a missão do lote andou com o freio';
  ASSERT NOT (ml.frentes_do_dia()->'frentes') @> jsonb_build_array(jsonb_build_object('frente', f1)), 'a frente freada trabalhou';
  UPDATE ml.planos SET pedido_em = now() - interval '7 hours';
  ASSERT ml.diretora_precisa()->>'motivo' = 'freio', 'o freio não chamou a Diretora';
  PERFORM ml.bora_trabalhar('{"acao": "pausar"}');
  ASSERT ml.frentes_do_dia()->>'motivo' = 'cerca_nao_ligada' AND ml.lote_do_dia(f2)->>'motivo' = 'fora_da_cerca', 'a cerca pausada trabalhou';
  PERFORM ml.bora_trabalhar('{"acao": "retomar"}');

  -- O veto: sem plano valendo, nada de lote.
  ASSERT (ml.decidir_plano(jsonb_build_object('acao', 'vetar', 'plano', p))->>'ok')::boolean, 'vetar';
  DELETE FROM ml.trabalho_dia;
  ASSERT jsonb_array_length(ml.frentes_do_dia()->'frentes') = 0, 'trabalhou com o plano vetado';
  ASSERT ml.decidir_plano(jsonb_build_object('acao', 'vetar', 'plano', p))->>'motivo' = 'plano_nao_vale', 'vetou duas vezes';

  -- Na 5ª semana, como na 1ª, o plano vale na hora (o Jean pode vetar).
  UPDATE ml.cerca SET primeira_em = now() - interval '29 days';
  ASSERT ml.semana_da_empresa() = 5, 'a semana 5';
  UPDATE ml.planos SET pedido_em = now() - interval '7 hours';
  -- A proposta de antes da DEC-305 que ficou sem resposta não pode ser aprovada por cima do plano novo.
  INSERT INTO ml.planos (semana, motivo, caminho, estado, frentes, pedido_em, feito_em)
  VALUES (4, 'semana', 'um_por_um', 'proposta', '[]', now() - interval '8 days', now() - interval '8 days') RETURNING id INTO q;
  p := ml.pedir_plano('batch', 'claude-haiku-5-5', NULL);
  ASSERT jsonb_array_length(ml.planos_abertos()) = 0, 'o pedido sem lote no Batch';
  ASSERT ml.anotar_lote_plano(p, 'lote_teste_75'), 'o lote anotado';
  ASSERT (SELECT motivo = 'semana' AND semana = 5 FROM ml.planos WHERE id = p), 'o pedido da semana 5';
  ASSERT ml.planos_abertos()->0->>'lote_externo' = 'lote_teste_75', 'o plano no Batch';
  r := ml.fechar_plano_lote(p, jsonb_build_object('ok', true, 'entrada', 1000, 'saida', 200, 'cache', 0,
         'plano', jsonb_set(bom, '{frentes,0,decisao}', '"reduzir"')));
  ASSERT r->>'estado' = 'valendo', 'a semana 5 não vale na hora: ' || r::text;
  ASSERT (SELECT estado FROM ml.planos WHERE id = q) = 'substituido', 'a proposta velha ficou aberta';
  ASSERT ml.decidir_plano(jsonb_build_object('acao', 'aprovar', 'plano', q))->>'motivo' = 'plano_nao_espera', 'aprovou a proposta velha';
  ASSERT EXISTS (SELECT 1 FROM ml.diario WHERE papel = 'diretora' AND operacao = 'batch'), 'o custo do Batch no diário';
  -- O Batch que não aceitou o lote: o pedido falha na hora.
  UPDATE ml.planos SET pedido_em = now() - interval '7 hours';
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (5, 'semana', 'batch', now()) RETURNING id INTO p;
  ASSERT NOT ml.anotar_lote_plano(p, ''), 'o lote vazio anotado';
  ASSERT (SELECT estado = 'falhou' AND recusa = 'lote_nao_aceito' FROM ml.planos WHERE id = p), 'o lote recusado não falhou';
  -- O lote do Batch de mais de 25 horas falha.
  UPDATE ml.planos SET pedido_em = now() - interval '7 hours';
  INSERT INTO ml.planos (semana, motivo, caminho, lote_externo, pedido_em) VALUES (5, 'semana', 'batch', 'lote_velho_75', now() - interval '26 hours')
  RETURNING id INTO p;
  ASSERT jsonb_array_length(ml.planos_abertos()) = 0, 'o lote velho ainda aberto';
  ASSERT (SELECT estado FROM ml.planos WHERE id = p) = 'falhou', 'o lote velho não falhou';

  -- A verba da cerca corta o trabalho do dia.
  PERFORM ml.frentes_do_dia();
  INSERT INTO ml.diario (papel, operacao, resultado, custo_reais) VALUES ('diretora', 'chat', 'ok', 11);
  ASSERT ml.frentes_do_dia()->>'motivo' = 'verba_da_cerca', 'trabalhou acima do teto do dia da cerca';

  -- O relatório: depois do fim da janela, uma vez, só com números. Aqui a cerca volta à janela com hora: a de dias não
  -- tem fim, e o relatório esperaria só até as 20h (DEC-302).
  UPDATE ml.cerca SET janela = '{"inicio": "00:00", "fim": "23:59"}';
  -- Das 23h30 em diante, o relatório já pode sair (o fim mais tarde que ele espera); o teste roda a qualquer hora.
  IF (now() AT TIME ZONE 'America/Sao_Paulo')::time < time '23:30' THEN
    ASSERT ml.relatorio_do_dia() IS NULL, 'o relatório antes do fim da janela';
  END IF;
  UPDATE ml.cerca SET janela = '{"inicio": "00:00", "fim": "00:01"}';
  IF (now() AT TIME ZONE 'America/Sao_Paulo')::time >= time '00:01' THEN
    r := to_jsonb(ml.relatorio_do_dia());
    -- Com o gasto de hoje de cada negócio (DEC-461): o das missões das frentes dele.
    ASSERT r #>> '{}' ~ '^rxsync [0-9]+ [0-9]+ [0-9]+ [0-9]+\.[0-9]{2} gasto 11\.00$', 'o relatório: ' || r::text;
    ASSERT ml.relatorio_do_dia() IS NULL, 'o relatório duas vezes';
  END IF;
END
$t$;
ROLLBACK;
