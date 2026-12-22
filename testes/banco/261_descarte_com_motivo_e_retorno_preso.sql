-- Teste: o descarte com motivo e o retorno preso (sql/261, DEC-512, travas 52, 95 e 148). Dados inventados.
-- A retomada a quem só pediu a resposta volta feito falso, com o motivo; em parte, feito com quem ficou de fora; o
-- recado do Jean continua passando; o contato pausado e o segurado; o descarte sem motivo ganha a marca; a relação
-- presa no contato de uma missão encerrada passa ao contato ativo; e o retorno vencido que não pode sair avisa uma vez.
BEGIN;
DO $t$
DECLARE
  r jsonb; c record; mp bigint; mv bigint; mn bigint; ka bigint; kb bigint; kc bigint; kv bigint; kn bigint; pv bigint; ra bigint; rv bigint;
  m bigint; q integer; todo jsonb := '{"dias":[1,2,3,4,5,6,7]}';
  ha text := encode(sha256('descarte261a'::bytea), 'hex'); hb text := encode(sha256('descarte261b'::bytea), 'hex');
  hc text := encode(sha256('descarte261c'::bytea), 'hex'); hv text := encode(sha256('descarte261v'::bytea), 'hex');
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE marca = 'rxsync' AND nome <> 'rxsync.textos_fixos';
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = todo WHERE id = mp;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio, so_responder)
  VALUES (mp, 'pessoa', 'Pessoa Inventada A', '5511934' || '261' || '001', ha, 'site', 'Inventado', 'pedido do titular', 'interessado', 'rxsync', 2, true) RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Pessoa Inventada B', '5511934' || '261' || '002', hb, 'site', 'Inventado', 'consentimento', 'respondeu', 'rxsync', 2) RETURNING id INTO kb;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Pessoa Inventada C', '5511934' || '261' || '003', hc, 'site', 'Inventado', 'consentimento', 'respondeu', 'rxsync', 2) RETURNING id INTO kc;

  -- 1. O caso: a retomada aprovada a quem só pediu a resposta (trava 95). Não foi feito, e diz por quê.
  r := ml.comando_criar_missao(jsonb_build_object('origem', mp, 'tipo_lote', 'retomada'), jsonb_build_array(jsonb_build_object('contato_id', ka)), 'Uma retomada inventada.');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'contato_recusado', 'a mensagem descartada voltou como feito: ' || r::text;
  ASSERT r->'recusas'->0->>'motivo' = 'so_responder' AND (r->'recusas'->0->>'posicao')::int = 0 AND (r->'recusas'->0->>'contato_id')::bigint = ka, 'as recusas: ' || r::text;
  ASSERT r->>'explicacao' LIKE 'A pessoa só pediu uma resposta%', 'sem a explicação: ' || r::text;
  SELECT * INTO c FROM ml.comandos ORDER BY id DESC LIMIT 1;
  ASSERT NOT c.feito AND c.motivo = 'contato_recusado' AND c.recusas->0->>'motivo' = 'so_responder', 'o registro do comando: ' || row_to_json(c)::text;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'so_responder' FROM ml.mensagens WHERE contato_id = ka AND direcao = 'saida'), 'o descarte sem motivo';
  ASSERT ml.ler_conversa(ka)->'mensagens'->0->>'motivo' = 'so_responder', 'a "Ler conversa" não mostra o motivo';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = mp) = 'em_andamento', 'a missão de origem mudou';

  -- 2. A trava continua: a decisão do Jean (o recado) passa, como antes.
  r := ml.comando_criar_missao(jsonb_build_object('origem', mp, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', ka)), 'Um recado inventado.');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila')::int = 1, 'o recado do Jean não passou: ' || r::text;
  SELECT id INTO m FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint;
  ASSERT (ml.liberar_envio(m)->>'liberar')::boolean, 'o recado não sai: ' || ml.liberar_envio(m)::text;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = m;

  -- 3. Em parte: feito, com quem ficou de fora.
  r := ml.comando_criar_missao(jsonb_build_object('origem', mp, 'tipo_lote', 'retomada'),
    jsonb_build_array(jsonb_build_object('contato_id', kb), jsonb_build_object('contato_id', ka)), 'Outra retomada inventada.');
  ASSERT (r->>'ok')::boolean AND (r->>'parcial')::boolean AND (r->>'na_fila')::int = 1, 'o parcial: ' || r::text;
  ASSERT jsonb_array_length(r->'pulados') = 1 AND (r->'pulados'->0->>'posicao')::int = 1 AND r->'pulados'->0->>'motivo' = 'so_responder', 'quem ficou de fora: ' || r::text;
  ASSERT (SELECT feito AND recusas->0->>'motivo' = 'so_responder' FROM ml.comandos ORDER BY id DESC LIMIT 1), 'o registro do parcial';

  -- 4. O contato que recebe normalmente: tudo como antes. E o pausado, descartado pelo gatilho, também diz o motivo.
  r := ml.comando_criar_missao(jsonb_build_object('origem', mp, 'tipo_lote', 'retomada'), jsonb_build_array(jsonb_build_object('contato_id', kc)), 'Mais uma inventada.');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila')::int = 1 AND NOT r ? 'parcial' AND NOT r ? 'pulados', 'o caso de sempre mudou: ' || r::text;
  UPDATE ml.contatos SET pausado_em = now(), pausa = 'escalada' WHERE id = kc;
  r := ml.comando_criar_missao(jsonb_build_object('origem', mp, 'tipo_lote', 'retomada'), jsonb_build_array(jsonb_build_object('contato_id', kc)), 'Ao pausado, inventada.');
  ASSERT NOT (r->>'ok')::boolean AND r->'recusas'->0->>'motivo' = 'contato_pausado', 'o pausado: ' || r::text;

  -- 5. Uma missão nova a quem só pediu a resposta não fica aberta à toa. (O contato antigo inativo, o mesmo número.)
  UPDATE ml.contatos SET ativo = false WHERE id = ka;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_rxsync', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  r := ml.comando_criar_missao('{"objetivo": "Inventado", "publico": "Inventado", "em_nome_de": "RXSync", "aprovar_antes": false, "papel": "prospeccao",
      "negocio": "rxsync", "roteiro": {"nicho": "dentistas"}}'::jsonb,
    jsonb_build_array(jsonb_build_object('tipo', 'pessoa', 'nome', 'Pessoa Inventada A', 'numero', '5511934' || '261' || '001', 'numero_hmac', ha,
      'origem', 'indicacao_jean', 'origem_detalhe', 'Inventado', 'base_legal', 'Inventada')), 'Uma mensagem inventada.');
  ASSERT NOT (r->>'ok')::boolean AND r->'recusas'->0->>'motivo' = 'so_responder', 'a missão nova: ' || r::text;
  ASSERT (SELECT estado FROM ml.missoes WHERE id = (r->>'missao_id')::bigint) = 'encerrada', 'a missão sem ninguém ficou aberta';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint AND ativo), 'o número ficou preso na missão nova';
  UPDATE ml.contatos SET ativo = true WHERE id = ka;

  -- 6. Nenhum descarte sem motivo.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kb, hb, 'saida', 'Inventada.', 'na_fila') RETURNING id INTO m;
  UPDATE ml.mensagens SET estado = 'descartada' WHERE id = m;
  ASSERT (SELECT motivo FROM ml.mensagens WHERE id = m) = 'sem_motivo', 'o descarte ficou sem motivo';

  -- 7. A relação presa no contato de uma missão encerrada passa ao contato ativo, e o retorno volta a valer.
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes, encerrada_em)
  VALUES ('encerrada', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, todo, 1, false, now()) RETURNING id INTO mv;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, todo, 1, false) RETURNING id INTO mn;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mv, 'pessoa', 'Pessoa Inventada V', '5511934' || '261' || '004', hv, 'indicacao_jean', 'Inventado', 'Inventada', 'respondeu', false, 'rxsync', 4) RETURNING id, pessoa_id INTO kv, pv;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (mn, 'pessoa', 'Pessoa Inventada V', '5511934' || '261' || '004', hv, 'indicacao_jean', 'Inventado', 'Inventada', 'respondeu', 'rxsync', 4) RETURNING id INTO kn;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (kn, hv, 'entrada', 'Uma dúvida inventada.', 'recebida', now() - interval '10 days');
  UPDATE ml.relacoes SET contato_id = kv, etapa = 'interessado', aberta = true, retornos_feitos = 0, retorno_base_em = now() - interval '9 days',
    retorno_em = now() - interval '5 days' WHERE pessoa_id = pv AND tipo = 'venda_rxsync' RETURNING id INTO rv;
  ASSERT rv IS NOT NULL, 'sem a relação de teste';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rv), 'o teste não reproduz o retorno preso';
  -- O contato antigo protegido (os cinco estados): a relação não muda de contato e o retorno não sai; o segurado e o
  -- pausado avisam o Jean.
  FOR c IN SELECT * FROM (VALUES ('conversa_segurada', 'respondeu'), ('contato_pausado', 'respondeu'), (NULL, 'saiu'),
                                 (NULL, 'precisa_do_jean'), (NULL, 'quer_fechar')) v(motivo, estado) LOOP
    UPDATE ml.contatos SET estado = c.estado, segurada_em = CASE WHEN c.motivo = 'conversa_segurada' THEN now() END,
      pausado_em = CASE WHEN c.motivo = 'contato_pausado' THEN now() END, pausa = CASE WHEN c.motivo = 'contato_pausado' THEN 'escalada' END WHERE id = kv;
    -- Mudar o estado do contato pode mexer na relação (os gatilhos do CRM): ela volta ao retorno vencido do teste.
    UPDATE ml.relacoes SET contato_id = kv, etapa = 'interessado', aberta = true, fim = NULL, motivo_perda = NULL, retornos_parados = false, retornos_feitos = 0,
      retorno_em = now() - interval '5 days' WHERE id = rv;
    PERFORM ml.religar_relacoes();
    ASSERT (SELECT contato_id FROM ml.relacoes WHERE id = rv) = kv, 'religou a relação do contato protegido: ' || COALESCE(c.motivo, c.estado);
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rv), 'soltou o retorno do contato protegido: ' || COALESCE(c.motivo, c.estado);
    ASSERT ml.retorno_preso(rv) IS NOT DISTINCT FROM c.motivo, 'o aviso do protegido: ' || COALESCE(c.motivo, c.estado) || ' / ' || COALESCE(ml.retorno_preso(rv), 'nada');
  END LOOP;
  UPDATE ml.contatos SET estado = 'respondeu', segurada_em = NULL, pausado_em = NULL, pausa = NULL WHERE id = kv;
  UPDATE ml.relacoes SET contato_id = kv, etapa = 'interessado', aberta = true, retornos_feitos = 0, retorno_em = now() - interval '5 days' WHERE id = rv;
  q := ml.religar_relacoes();
  ASSERT q >= 1 AND (SELECT contato_id FROM ml.relacoes WHERE id = rv) = kn, 'a relação ficou no contato antigo';
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rv AND x.acao = 'retorno' AND x.contato_id = kn), 'o retorno continua preso';
  ASSERT ml.retorno_preso(rv) IS NULL, 'o retorno que pode sair conta como preso';
  ASSERT ml.religar_relacoes() = 0, 'religou de novo';

  -- 8. O retorno vencido de quem só pediu a resposta: preso, com o motivo, e avisado uma vez.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (ka, ha, 'entrada', 'Outra dúvida inventada.', 'recebida', now() - interval '9 days');
  UPDATE ml.relacoes SET contato_id = ka, etapa = 'lead', aberta = true, retornos_feitos = 0, retorno_em = now() - interval '6 days'
  WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = ka) AND tipo = 'venda_rxsync' RETURNING id INTO ra;
  ASSERT ra IS NOT NULL, 'sem a relação do contato A';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = ra), 'a trava 95 caiu';
  ASSERT (SELECT motivo FROM ml.retornos_presos() WHERE relacao_id = ra) = 'so_responder', 'o retorno preso sem o motivo';
  IF ml.dentro_da_janela(ml.janela_padrao(), now()) THEN
    ASSERT EXISTS (SELECT 1 FROM ml.retornos_presos_a_avisar() x WHERE x.contato_id = ka AND x.motivo = 'so_responder'), 'o Jean não foi avisado';
  ELSE
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_presos_a_avisar()), 'avisou fora da janela';
    UPDATE ml.relacoes SET preso_avisado_de = retorno_em WHERE id = ra;
  END IF;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_presos_a_avisar() x WHERE x.contato_id = ka), 'avisou duas vezes';
  -- Os outros motivos, e o que não é aviso: o parado pelo Jean e quem saiu.
  UPDATE ml.contatos SET pausado_em = now(), pausa = 'escalada' WHERE id = kn; ASSERT ml.retorno_preso(rv) = 'contato_pausado', 'o pausado';
  UPDATE ml.contatos SET segurada_em = now() WHERE id = kn; ASSERT ml.retorno_preso(rv) = 'conversa_segurada', 'a segurada';
  UPDATE ml.contatos SET pausado_em = NULL, pausa = NULL, segurada_em = NULL WHERE id = kn;
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = mn; ASSERT ml.retorno_preso(rv) = 'missao_pausada', 'a missão pausada';
  UPDATE ml.relacoes SET retornos_parados = true WHERE id = rv; ASSERT ml.retorno_preso(rv) IS NULL, 'o parado pelo Jean avisou';
END
$t$;
ROLLBACK;
