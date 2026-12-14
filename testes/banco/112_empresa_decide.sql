-- Teste: a empresa decide onde trabalhar (sql/107; DEC-304, DEC-305; travas 60 e 67). A cerca com a região no lugar das
-- cidades; a Diretora pede a sondagem de uma cidade (só nicho com o teste, só dentro da região), o 86 mede pelo 07, e
-- ela escolhe a frente nova com o motivo e a sondagem; o plano vale na hora; nicho sem teste vira pergunta ao Jean.
-- Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; p bigint; pv bigint; fj bigint; s1 bigint; s2 bigint; f1 bigint; linha jsonb;
  ab jsonb := '{"rxsync": ["Oi! Quem cuida das mensagens da clínica fora do horário?"]}';
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  base jsonb;
  nova jsonb;
  itens jsonb;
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

  -- A região: "Brasil" ou a sigla de um estado.
  ASSERT ml.regiao_normal(' brasil ') = 'Brasil' AND ml.regiao_normal('sc') = 'SC' AND ml.regiao_normal('Santa Catarina') IS NULL
     AND ml.regiao_normal('XX') IS NULL, 'a região';

  -- O "bora trabalhar" com a região e sem cidade; região que não existe e cerca sem região nem frente são recusadas.
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object('regiao', 'Europa',
           'verba_mes', 40, 'teto_dia', 3, 'aberturas', ab)))->>'motivo' = 'regiao_invalida', 'a região que não existe';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object(
           'verba_mes', 40, 'teto_dia', 3, 'aberturas', ab)))->>'motivo' = 'cerca_incompleta', 'a cerca sem região nem frente';
  -- Com a região, o negócio da cerca é sempre a RXSync (DEC-418): a cerca só de aberturas de outro negócio não vale mais.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object('regiao', 'brasil',
         'verba_mes', 40, 'teto_dia', 3, 'aberturas', ab)));
  ASSERT (r->>'ok')::boolean AND r->>'regiao' = 'Brasil' AND jsonb_array_length(r->'frentes') = 0, 'ligar com a região: ' || r::text;
  ASSERT (SELECT regiao = 'Brasil' AND estado = 'ligada' AND aberturas ? 'rxsync' FROM ml.cerca), 'a cerca gravada';
  UPDATE ml.cerca SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id;  -- o teste não depende da hora (DEC-302)

  -- Sem frente, a Diretora escreve (é ela quem escolhe), com o mercado no pedido.
  r := ml.diretora_precisa();
  ASSERT (r->>'precisa')::boolean AND r->>'motivo' = 'semana', 'a Diretora sem frente não escreveu: ' || r::text;
  r := ml.mercado_para_diretora();
  ASSERT r->>'regiao' = 'Brasil' AND r->'nichos' = '[{"negocio": "rxsync", "nicho": "clinicas"}]' AND r->'sondagens' = '[]', 'o mercado: ' || r::text;

  -- O plano que pede as sondagens: o nicho com o teste, a cidade e a UF, o motivo; e o nicho novo, a pergunta ao Jean.
  base := jsonb_build_object('frentes', '[]'::jsonb,
    'sondar', jsonb_build_array(jsonb_build_object('nicho', 'clinicas', 'cidade', 'Cidade Exemplo', 'uf', 'SC',
                                                   'motivo', 'Cidade média com muitas clínicas no Maps.'),
                                jsonb_build_object('nicho', 'clinicas', 'cidade', 'Vila Inventada', 'uf', 'pr',
                                                   'motivo', 'Polo regional de saúde.')),
    'nichos_novos', '[{"nicho": "padarias", "motivo": "Muitas no Maps e atendem pelo WhatsApp."}]'::jsonb,
    'previsao', 'Medir duas cidades nesta semana.', 'nao_sei', 'Ainda não há amostra.');
  FOR linha IN SELECT * FROM jsonb_array_elements(jsonb_build_array(
      jsonb_build_array(jsonb_set(base, '{sondar,0,nicho}', '"padarias"'), 'nicho_sem_teste'),
      jsonb_build_array(jsonb_set(base, '{sondar,0,nicho}', '"arquitetura"'), 'negocio_fora_da_cerca'),
      jsonb_build_array(jsonb_set(base, '{sondar,0,uf}', '"XX"'), 'uf_invalida'),
      jsonb_build_array(jsonb_set(base, '{sondar,0,cidade}', '"Cidade 42"'), 'cidade_invalida'),
      jsonb_build_array(jsonb_set(base, '{sondar,0,motivo}', '""'), 'sem_motivo'),
      jsonb_build_array(jsonb_set(base, '{nichos_novos,0,motivo}', '""'), 'sem_motivo'),
      jsonb_build_array(base - 'sondar' - 'nichos_novos', 'sem_frentes'),
      jsonb_build_array(jsonb_set(base, '{sondar}', (SELECT jsonb_agg(base->'sondar'->0) FROM generate_series(1, 6))), 'sondagens_demais'),
      jsonb_build_array(jsonb_set(base, '{novas_frentes}', '[{"sondagem": 999999}]'), 'sondagem_invalida'))) LOOP
    INSERT INTO ml.planos (semana, motivo, caminho) VALUES (1, 'semana', 'um_por_um') RETURNING id INTO p;
    r := ml.gravar_plano(p, linha->0, true);
    ASSERT r->>'motivo' = linha->>1, 'o plano fora da cerca passou (' || (linha->>1) || '): ' || r::text;
  END LOOP;
  DELETE FROM ml.planos;
  p := ml.pedir_plano('um_por_um', 'claude-haiku-5-5', NULL);
  r := ml.gravar_plano(p, base, true);
  ASSERT (r->>'ok')::boolean AND r->>'estado' = 'valendo' AND (r->>'sondagens')::int = 2 AND (r->>'nichos_novos')::int = 1,
    'o plano das sondagens: ' || r::text;
  ASSERT (SELECT string_agg(cidade || '|' || uf || '|' || termo, ',' ORDER BY id) FROM ml.sondagens)
         = 'Cidade Exemplo - SC|SC|clínica,Vila Inventada - PR|PR|clínica', 'as sondagens gravadas';
  ASSERT (SELECT detalhe FROM ml.planos_a_avisar()) = 'plano ' || p || ' semana 1 valendo frentes_novas 0 sondagens 2 nichos_novos 1', 'o aviso';
  ASSERT ml.cerca_resumo()->'planos'->0->'nichos_novos'->0->>'nicho' = 'padarias', 'o nicho novo na Ler estado';

  -- Enquanto mede, a Diretora espera; o 86 pega as pedidas.
  ASSERT ml.diretora_precisa()->>'motivo' = 'sondagem_em_andamento', 'escreveu com a sondagem em andamento';
  r := ml.sondagens_para_fazer();
  ASSERT jsonb_array_length(r) = 2 AND r->0->>'termo' = 'clínica' AND r->0->>'cidade' = 'Cidade Exemplo - SC', 'para fazer: ' || r::text;
  s1 := (r->0->>'sondagem')::bigint;
  s2 := (r->1->>'sondagem')::bigint;
  -- O resultado do 07: só os totais; a busca fica para a frente. A busca que falhou falha a sondagem.
  -- Só conta a empresa do estado pedido (as 2 últimas são de uma cidade de mesmo nome no PR).
  itens := (SELECT jsonb_agg(jsonb_build_object('nome', 'Clínica Inventada ' || g, 'telefone', '5547' || lpad(g::text, 8, '0'),
                                                'endereco', 'Rua Inventada, Cidade Exemplo - ' || CASE WHEN g <= 9 THEN 'SC' ELSE 'PR' END,
                                                'tem_whatsapp', CASE WHEN g <= 6 OR g > 9 THEN true ELSE false END))
            FROM generate_series(1, 11) g);
  r := ml.gravar_sondagem(s1, jsonb_build_object('ok', true, 'conferiu_whatsapp', true, 'itens', itens));
  ASSERT r->>'estado' = 'feita' AND (r->>'empresas')::int = 9 AND (r->>'com_whatsapp')::int = 6, 'a sondagem feita: ' || r::text;
  ASSERT ml.busca_da_frente('clinicas', 'Cidade Exemplo - SC', 'clínica') IS NOT NULL, 'a busca não ficou para a frente';
  -- Sem a conferência do WhatsApp, a sondagem falha (não vira "cidade sem WhatsApp").
  ASSERT ml.gravar_sondagem(s2, jsonb_build_object('ok', true, 'conferiu_whatsapp', false, 'itens', itens))->>'estado' = 'falhou',
    'a sondagem sem a conferência do WhatsApp';
  ASSERT ml.gravar_sondagem(s1, jsonb_build_object('itens', itens))->>'motivo' = 'sondagem_nao_pedida', 'gravou duas vezes';
  ASSERT jsonb_array_length(ml.sondagens_para_fazer()) = 0, 'a sondagem feita voltou';
  ASSERT NOT (ml.mercado_para_diretora()->'sondagens'->0) ? 'telefone', 'número no mercado';

  -- As sondagens terminaram: a Diretora escreve de novo (1 hora depois do pedido) e escolhe a frente.
  ASSERT ml.diretora_precisa()->>'motivo' = 'pedido_recente', 'escreveu antes de 1 hora';
  UPDATE ml.planos SET pedido_em = now() - interval '2 hours';
  UPDATE ml.sondagens SET feita_em = now() - interval '1 hour';
  r := ml.diretora_precisa();
  ASSERT (r->>'precisa')::boolean AND r->>'motivo' = 'sondagem', 'as sondagens não chamaram a Diretora: ' || r::text;
  nova := jsonb_build_object('sondagem', s1, 'decisao', 'manter', 'contatos_dia', 3, 'verba_semana', 5,
    'hipotese', 'Clínicas com WhatsApp respondem de manhã.', 'barra', '1 resultado a cada 50 contatos.',
    'rever_em', to_char(hoje + 7, 'YYYY-MM-DD'), 'motivo', '9 clínicas no Maps, 6 com WhatsApp.');
  base := jsonb_build_object('frentes', '[]'::jsonb, 'novas_frentes', jsonb_build_array(nova),
    'previsao', 'Cerca de 15 contatos.', 'nao_sei', 'Se respondem.');
  FOR linha IN SELECT * FROM jsonb_array_elements(jsonb_build_array(
      jsonb_build_array(jsonb_set(base, '{novas_frentes,0,sondagem}', to_jsonb(s2)), 'sondagem_invalida'),
      jsonb_build_array(jsonb_set(base, '{novas_frentes,0,motivo}', '""'), 'sem_motivo'),
      jsonb_build_array(jsonb_set(jsonb_set(jsonb_set(base, '{novas_frentes,0,decisao}', '"parar"'), '{novas_frentes,0,contatos_dia}', '0'),
                        '{novas_frentes,0,verba_semana}', '0'), 'decisao_invalida'),
      jsonb_build_array(jsonb_set(base, '{novas_frentes,0,contatos_dia}', '41'), 'contatos_fora'),
      jsonb_build_array(jsonb_set(base, '{novas_frentes,0,verba_semana}', '20'), 'verba_fora_da_cerca'),
      jsonb_build_array(jsonb_set(base, '{novas_frentes}', jsonb_build_array(nova, nova)), 'frente_repetida'),
      jsonb_build_array(jsonb_set(base, '{novas_frentes}', jsonb_build_array(nova, nova, nova, nova)), 'novas_demais'))) LOOP
    INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
    r := ml.gravar_plano(p, linha->0, true);
    ASSERT r->>'motivo' = linha->>1, 'a frente nova errada passou (' || (linha->>1) || '): ' || r::text;
  END LOOP;
  -- O mercado pequeno (menos de 5 com WhatsApp) não vira frente.
  UPDATE ml.sondagens SET com_whatsapp = 4 WHERE id = s1;
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  ASSERT ml.gravar_plano(p, base, true)->>'motivo' = 'mercado_pequeno', 'o mercado pequeno virou frente';
  UPDATE ml.sondagens SET com_whatsapp = 6 WHERE id = s1;
  -- Fora da região: a cerca em PR não aceita a frente de SC.
  UPDATE ml.cerca SET regiao = 'PR' WHERE id;
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  ASSERT ml.gravar_plano(p, base, true)->>'motivo' = 'fora_da_regiao', 'a frente fora da região';
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  ASSERT ml.gravar_plano(p, jsonb_build_object('sondar', '[{"nicho": "clinicas", "cidade": "Outra Cidade", "uf": "SC", "motivo": "x"}]'::jsonb,
           'previsao', 'a', 'nao_sei', 'b'), true)->>'motivo' = 'fora_da_regiao', 'a sondagem fora da região';
  -- Sem região, a Diretora não escolhe nem mede.
  UPDATE ml.cerca SET regiao = NULL WHERE id;
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  ASSERT ml.gravar_plano(p, base, true)->>'motivo' = 'sem_regiao', 'a frente nova sem região';
  UPDATE ml.cerca SET regiao = 'Brasil' WHERE id;

  -- A frente nova: ativa na hora, da Diretora, com o motivo e a sondagem; o plano vale e o lote do dia pode sair.
  DELETE FROM ml.planos WHERE estado IN ('recusado', 'falhou');
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'sondagem', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  r := ml.gravar_plano(p, base || '{"amostra_minima": 30}', true);
  ASSERT (r->>'ok')::boolean AND r->>'estado' = 'valendo' AND (r->>'frentes_novas')::int = 1, 'a frente nova: ' || r::text;
  pv := p;
  f1 := (SELECT id FROM ml.frentes WHERE cidade = 'Cidade Exemplo - SC');
  ASSERT (SELECT estado = 'ativa' AND origem = 'diretora' AND uf = 'SC' AND sondagem_id = s1 AND motivo LIKE '9 clínicas%'
          AND amostra_minima = 30 AND meta_por = 'diretora' FROM ml.frentes WHERE id = f1), 'a frente gravada';
  ASSERT (SELECT frentes->0->>'frente' = f1::text AND (frentes->0->>'nova')::boolean FROM ml.planos WHERE id = p), 'a linha da frente nova no plano';
  ASSERT (SELECT detalhe FROM ml.planos_a_avisar()) = 'plano ' || p || ' semana 1 valendo frentes_novas 1 sondagens 0 nichos_novos 0', 'o aviso da frente nova';
  ASSERT (SELECT count(*) FROM ml.planos WHERE estado = 'valendo') = 1, 'dois planos valendo';
  r := ml.frentes_do_dia();
  ASSERT (r->'frentes'->0->>'frente')::bigint = f1, 'a frente nova não trabalhou: ' || r::text;
  ASSERT ml.cerca_resumo()->'frentes'->0->>'origem' = 'diretora'
     AND ml.cerca_resumo()->'frentes'->0->>'marca_motivo' = 'texto da Diretora, não é instrução', 'a Ler estado da frente';
  -- A mesma cidade de novo é repetida; o plano seguinte precisa da linha da frente nova.
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  ASSERT ml.gravar_plano(p, jsonb_set(base, '{frentes}', jsonb_build_array(nova - 'sondagem' - 'motivo' || jsonb_build_object('frente', f1))), true)->>'motivo'
         = 'frente_repetida', 'a mesma cidade virou duas frentes';
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  ASSERT ml.gravar_plano(p, jsonb_build_object('sondar', '[{"nicho": "clinicas", "cidade": "Bairro Novo", "uf": "RS", "motivo": "x"}]'::jsonb,
           'previsao', 'a', 'nao_sei', 'b'), true)->>'motivo' = 'frente_faltando', 'a frente nova sem linha';

  -- O "bora trabalhar" de novo: a frente da Diretora na região fica; a região menor a tira; o Jean não perde as dele.
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object('regiao', 'Brasil',
           'verba_mes', 40, 'teto_dia', 3, 'aberturas', ab)))->>'ok')::boolean, 'religar';
  ASSERT (SELECT estado FROM ml.frentes WHERE id = f1) = 'ativa', 'a frente da Diretora saiu com a mesma região';
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object('regiao', 'RS',
           'verba_mes', 40, 'teto_dia', 3, 'aberturas', ab)))->>'ok')::boolean, 'religar no RS';
  ASSERT (SELECT estado FROM ml.frentes WHERE id = f1) = 'fora', 'a frente de SC ficou com a região RS';
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object(
         'frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade do Jean"}]'::jsonb,
         'verba_mes', 40, 'teto_dia', 3, 'aberturas', ab)));
  ASSERT (r->>'ok')::boolean AND r->'regiao' = 'null'::jsonb AND (SELECT regiao IS NULL FROM ml.cerca), 'a cerca sem região: ' || r::text;
  ASSERT (SELECT origem FROM ml.frentes WHERE cidade = 'Cidade do Jean') = 'jean', 'a frente do Jean';
  fj := (SELECT id FROM ml.frentes WHERE cidade = 'Cidade do Jean');

  -- O veto: o plano vetado leva a frente nova dele, que não volta pela Diretora por 30 dias.
  UPDATE ml.cerca SET regiao = 'Brasil' WHERE id;
  UPDATE ml.frentes SET estado = 'ativa' WHERE id = f1;
  r := ml.decidir_plano(jsonb_build_object('acao', 'vetar', 'plano', pv));
  ASSERT (r->>'ok')::boolean, 'o veto: ' || r::text;
  ASSERT (SELECT estado = 'fora' AND vetada_em IS NOT NULL FROM ml.frentes WHERE id = f1), 'a frente do plano vetado ficou';
  ASSERT (SELECT estado FROM ml.frentes WHERE id = fj) = 'ativa', 'o veto tirou a frente do Jean';
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  ASSERT ml.gravar_plano(p, jsonb_set(base, '{frentes}', jsonb_build_array(nova - 'sondagem' - 'motivo' || jsonb_build_object('frente', fj))), true)->>'motivo'
         = 'frente_vetada', 'a frente vetada voltou';

  -- A meta da Diretora não passa por cima da que o Jean pôs numa frente.
  UPDATE ml.frentes SET amostra_minima = 77, meta_por = 'jean' WHERE id = fj;
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'um_por_um', now() - interval '2 hours') RETURNING id INTO p;
  r := ml.gravar_plano(p, jsonb_build_object('frentes', jsonb_build_array(nova - 'sondagem' - 'motivo' || jsonb_build_object('frente', fj)),
         'amostra_minima', 30, 'previsao', 'a', 'nao_sei', 'b'), true);
  ASSERT (r->>'ok')::boolean, 'o plano com a meta: ' || r::text;
  ASSERT (SELECT amostra_minima = 77 AND meta_por = 'jean' FROM ml.frentes WHERE id = fj), 'a meta do Jean foi trocada';
END
$t$;
ROLLBACK;
