-- Teste: o diário de bordo e o teto de verba (sql/063; DEC-217, DEC-225, travas 62 e 65). A mensagem que chega e a que
-- sai entram no diário, sem o texto e com o apelido; o diário não se edita nem perde o que tem menos de 6 meses; o
-- opt-out e o esquece apagam a ligação do apelido; a resposta da IA entra com o custo em reais; o teto do mês corta,
-- avisa uma vez e volta quando o teto sobe; os totais por dia e por mês; a limpeza dos 6 meses. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; f record; ok boolean; v_ap text; d ml.diario;
  h1 text := encode(sha256('c69a'::bytea), 'hex'); h2 text := encode(sha256('c69b'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  r := ml.comando_criar_missao(jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste',
         'publico','clínicas','em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro','{"nicho": "clínicas"}'::jsonb), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Lago Um','numero','11 3456-' || '0991','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Lago Dois','numero','11 3456-' || '0992','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Boa tarde! Quem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);

  -- A abertura sai e a resposta chega: duas linhas, com o apelido e sem texto.
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'enviar';
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'enviar' ORDER BY id DESC LIMIT 1;
  v_ap := (SELECT apelido FROM ml.apelidos WHERE contato_id = f.contato_id);
  ASSERT d.resultado = 'enviada' AND d.missao_id = m AND d.apelido = v_ap AND v_ap ~ '^c-[0-9a-f]{8}$' AND d.para_quem = 'contato',
    'a linha do envio: ' || row_to_json(d)::text;
  PERFORM ml.receber_mensagem(h1, h1, false, 'Oi, quem fala?', 'texto', '{}');
  SELECT * INTO d FROM ml.diario WHERE operacao = 'receber' ORDER BY id DESC LIMIT 1;
  ASSERT d.resultado = 'recebida' AND d.apelido = (SELECT apelido FROM ml.apelidos WHERE contato_id = k), 'a linha da resposta';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.diario x WHERE row_to_json(x)::text ILIKE '%quem fala%'), 'o texto entrou no diário';

  -- Só de acréscimo.
  BEGIN UPDATE ml.diario SET resultado = 'ok' WHERE id = d.id; ok := false; EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'o diário foi editado';
  BEGIN DELETE FROM ml.diario WHERE id = d.id; ok := false; EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'o diário perdeu uma linha recente';
  BEGIN INSERT INTO ml.diario (papel, operacao, resultado, resumo) VALUES ('maria', 'chat', 'ok', 'um texto livre, com vírgula'); ok := false;
  EXCEPTION WHEN check_violation THEN ok := true; END;
  ASSERT ok, 'o resumo aceitou texto livre';

  -- O opt-out apaga a ligação do apelido, e o número bloqueado não ganha outro.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h1);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.apelidos WHERE contato_id = k), 'o apelido ficou depois do opt-out';
  ASSERT ml.apelido_do_contato(k) IS NULL, 'o bloqueado ganhou um apelido novo';
  -- O esquece também.
  ASSERT ml.apelido_do_contato(k2) IS NOT NULL, 'o segundo contato sem apelido';
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k2;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.apelidos WHERE contato_id = k2), 'o apelido ficou depois do esquece';

  -- A resposta da IA: o gasto de sempre e a linha com o custo em reais.
  r := ml.registrar_ia('maria', 'chat', 'claude-sonnet-5-5', 1000000, 100000, 0, 0::bigint, 'ok', NULL, NULL, NULL);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'chat' ORDER BY id DESC LIMIT 1;
  ASSERT d.empresa = 'anthropic' AND d.custo_usd = 3 AND d.custo_reais = 3 * 5.59 AND d.tokens_entrada = 1000000, 'a linha da IA: ' || row_to_json(d)::text;
  ASSERT (SELECT custo_usd FROM ml.uso_ia WHERE modelo = 'claude-sonnet-5-5' AND ciclo = ml.ciclo_de(now())) >= 3, 'o gasto de sempre não somou';
  -- Com o contato (o 21 passa), a linha leva a missão e o apelido; o contato esquecido fica sem apelido.
  PERFORM ml.registrar_ia('maria', 'chat', 'claude-sonnet-5-5', 0, 0, 0, 0::bigint, 'ok', NULL, k2, NULL);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'chat' ORDER BY id DESC LIMIT 1;
  ASSERT d.missao_id = m AND d.apelido IS NULL, 'a linha da IA com o contato: ' || row_to_json(d)::text;
  PERFORM ml.registrar_ia('maria', 'chat', 'gpt-6.2-sol', 1000000, 0, 0, 0::bigint, 'ok', NULL, NULL, NULL);
  ASSERT (SELECT empresa FROM ml.diario WHERE operacao = 'chat' ORDER BY id DESC LIMIT 1) = 'openai', 'a OpenAI';

  -- O teto do mês soma as duas empresas: com R$ 20, os R$ 27,95 de agora cortam, e o aviso sai uma vez.
  UPDATE ml.verba SET teto_mes_reais = 20;
  -- Só o 06 (true) recebe o avisar (DEC-422).
  r := ml.verba_livre(true);
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'teto_do_mes' AND (r->>'avisar')::boolean AND (r->>'gasto_mes')::numeric = 27.95,
    'o teto não cortou: ' || r::text;
  ASSERT NOT (ml.verba_livre(true)->>'avisar')::boolean, 'avisou duas vezes';
  ASSERT NOT ml.verba_livre_agora(), 'o 05 mandaria de novo com o teto cortando';
  ASSERT NOT ml.verba_livre_agora(), 'o 05 mandaria de novo com o teto cortando (2)';
  ASSERT (SELECT cortada FROM ml.verba) = 'mes', 'a marca do corte sumiu';
  ASSERT (SELECT count(*) FROM ml.diario WHERE operacao = 'teto' AND resultado = 'cortou') = 1, 'o 05 gravou o corte de novo';
  -- Sem a marca, a conta de agora segura do mesmo jeito (o teto baixou antes de o 06 marcar).
  UPDATE ml.verba SET cortada = NULL;
  ASSERT NOT ml.verba_livre_agora(), 'sem a marca, o 05 mandaria de novo';
  UPDATE ml.verba SET cortada = 'mes';
  -- O TRUNCATE também não passa.
  BEGIN TRUNCATE ml.diario; ok := false; EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'o diário aceitou o TRUNCATE';
  -- O teto do dia.
  UPDATE ml.verba SET teto_mes_reais = 150, teto_dia_reais = 10;
  ASSERT ml.verba_livre()->>'motivo' = 'teto_do_dia', 'o teto do dia não cortou';
  -- O Jean subiu o teto: volta uma vez.
  UPDATE ml.verba SET teto_dia_reais = NULL;
  ASSERT ml.verba_livre_agora(), 'não voltou';
  ASSERT (SELECT cortada FROM ml.verba) IS NULL, 'a marca ficou';
  ASSERT ml.verba_livre_agora(), 'a verba livre segurou o 05';
  ASSERT (SELECT count(*) FROM ml.diario WHERE operacao = 'teto' AND resultado = 'voltou') = 1, 'voltou duas vezes no diário';
  ASSERT (ml.verba_livre()->>'ok')::boolean, 'continuou cortada';

  -- Os totais. O 22 parado: um dia de 3 dias atrás, guardado, e uma linha de 2 dias atrás, que ainda não entrou.
  INSERT INTO ml.diario_dias (dia, papel, operacao, resultado, empresa, modelo, frente, missao_id, passos, contatos,
                              tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais)
  VALUES ((now() AT TIME ZONE 'America/Sao_Paulo')::date - 3, 'n8n', 'teto', 'cortou', '', '', '', 0, 1, 0, 0, 0, 0, 0, 0);
  INSERT INTO ml.diario (em, papel, operacao, resultado) VALUES (now() - interval '2 days', 'n8n', 'teto', 'teste');
  PERFORM ml.refazer_totais();
  ASSERT EXISTS (SELECT 1 FROM ml.diario_dias WHERE dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date - 2 AND resultado = 'teste'),
    'o dia em que o 22 ficou parado ficou de fora';
  ASSERT (SELECT sum(custo_reais) FROM ml.diario_dias WHERE dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date) = 27.95, 'os totais do dia';
  ASSERT (SELECT sum(passos) FROM ml.diario_meses WHERE papel = 'maria' AND operacao = 'chat') = 3, 'os totais do mês';

  -- A limpeza dos 6 meses: a linha antiga sai; a de hoje fica.
  INSERT INTO ml.diario (em, papel, operacao, resultado) VALUES (now() - interval '7 months', 'n8n', 'teto', 'cortou');
  r := ml.limpar_diario();
  ASSERT (r->>'linhas')::int = 1, 'a limpeza: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.diario WHERE operacao = 'chat'), 'a limpeza levou o que tem menos de 6 meses';
END
$t$;
ROLLBACK;
