-- Dados inventados. Teste: como a pessoa chegou, o resumo, o CRM e a fonte sem perguntar (sql/216, DEC-455, trava 135):
-- os touch points continuam desligados e não construídos; desligado, o gatilho não grava e o CRM não mostra nada; ligado, a prospecção grava
-- "prospeccao" e a indicação do Jean e a de terceiro gravam "indicacao", sem perguntar e só a chave; a fonte que já
-- estava fica; o "pare", os "Números que ela não responde" e a missão do Jean ficam de fora; o CRM mostra as duas fontes lado a lado; o resumo do dia e o
-- da semana levam só os números de quem disse, e nada quando ninguém disse.
BEGIN;
DO $t$
DECLARE
  r jsonb; d jsonb; prx bigint; pavx bigint; msec bigint; morc bigint; p1 bigint;
  ka bigint; kb bigint; kc bigint; kd bigint; ke bigint; kf bigint; kg bigint; kh bigint; ki bigint;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('chegou216-' || i, 'UTF8')), 'hex') FROM generate_series(1, 9) i);
  sexta_1755 timestamptz := timestamp '2026-12-04 17:55' AT TIME ZONE 'America/Sao_Paulo';
  sexta_1000 timestamptz := timestamp '2026-12-04 10:00' AT TIME ZONE 'America/Sao_Paulo';
  segunda_1800 timestamptz := timestamp '2026-12-07 18:00' AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  -- 1. Os touch points continuam desligados e não construídos (faltam as Políticas e a Central).
  ASSERT (SELECT count(*) FROM ml.touch_points WHERE nome IN ('rxsync.como_chegou', 'avx.como_chegou') AND NOT ligado AND NOT construido) = 2,
    'os touch points não ficaram desligados e não construídos';
  prx := ml.missao_permanente('rxsync');
  pavx := ml.missao_permanente('avx');

  -- 2. Desligado: a prospecção não grava.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'empresa', 'Clínica Inventada Um', '5548988216001', h[1], 'pesquisa', 'teste', 'teste', 'rxsync', 4) RETURNING id INTO ka;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada), 'desligado gravou';
  -- Desligado, o CRM não mostra nada, nem o link de quem veio com utm.
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (h[8], 'Gabi Inventada Chegou', 'pessoa', 'teste', 's', 'b') RETURNING id INTO p1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio, pessoa_id)
  VALUES (prx, 'pessoa', 'Gabi Inventada Chegou', '5548988216008', h[8], 'site', 'teste', 'teste', 'rxsync', 2, p1) RETURNING id INTO kh;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, pagina, utm, consentimento, base_legal)
  VALUES (kh, 'rxsync', 'formulario.enviado', 'formulario', '/', 'utm_source=chatgpt.com', true, 'teste');
  ASSERT ml.como_chegou_no_crm(kh) IS NULL, 'desligado, o CRM mostrou o link';
  r := ml.ler_crm('', 'Gabi Inventada Chegou');
  ASSERT (r->>'ok')::boolean AND NOT (r->'pessoa' ? 'como_chegou'), 'desligado, a ler_crm mostrou o como_chegou: ' || r::text;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('rxsync.como_chegou', 'avx.como_chegou');

  -- 3. Ligado: a prospecção grava "prospeccao", a indicação do Jean grava "indicacao", sem perguntar.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'empresa', 'Clínica Inventada Dois', '5548988216002', h[2], 'pesquisa', 'teste', 'teste', 'rxsync', 4) RETURNING id INTO kb;
  ASSERT (SELECT fonte = 'prospeccao' AND como = 'sem_perguntar' AND marca = 'rxsync' FROM ml.fonte_declarada WHERE contato_id = kb),
    'a prospecção não gravou';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (pavx, 'pessoa', 'Dora Inventada', '5548988216003', h[3], 'indicacao_jean', 'teste', 'teste', 'avx', 3) RETURNING id INTO kc;
  ASSERT (SELECT fonte = 'indicacao' AND como = 'sem_perguntar' AND marca = 'avx' FROM ml.fonte_declarada WHERE contato_id = kc),
    'a indicação do Jean não gravou';
  -- A IA nunca pergunta a quem já tem a fonte.
  ASSERT ml.como_chegou_da_conversa(kc) IS NULL, 'perguntaria a quem foi indicado';

  -- 4. Na secretária: quem escreveu sem marca não grava; quando diz que alguém indicou, com o negócio, grava "indicacao"
  --    na marca do negócio, e nunca o nome de quem indicou.
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('secretaria', 'em_andamento', 'teste', 'teste', 'Jean', false) RETURNING id INTO msec;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (msec, 'pessoa', 'Edu Inventado', '5548988216004', h[4], 'procurou_o_jean', 'teste', 'teste') RETURNING id INTO kd;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = kd), 'gravou sem marca';
  UPDATE ml.contatos SET origem = 'indicacao_terceiro', origem_detalhe = 'indicado por Fulano Inventado', negocio_interesse = 'rxsync' WHERE id = kd;
  ASSERT (SELECT fonte = 'indicacao' AND como = 'sem_perguntar' AND marca = 'rxsync' FROM ml.fonte_declarada WHERE contato_id = kd),
    'a indicação de terceiro não gravou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada f WHERE to_jsonb(f)::text ILIKE '%fulano%'), 'gravou quem indicou';

  -- 5. A fonte que já estava fica (perguntada antes de virar indicação).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'pessoa', 'Fê Inventada', '5548988216005', h[5], 'procurou_o_jean', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO ke;
  INSERT INTO ml.fonte_declarada (contato_id, marca, como, perguntada_em) VALUES (ke, 'rxsync', 'perguntou', now());
  UPDATE ml.contatos SET origem = 'indicacao_terceiro' WHERE id = ke;
  ASSERT (SELECT como = 'perguntou' AND fonte IS NULL FROM ml.fonte_declarada WHERE contato_id = ke), 'trocou a fonte que estava';

  -- 6. Fora: o número que pediu para sair e a pesquisa do Jean (o orçamento, sem marca de negócio).
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h[6]);
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'empresa', 'Clínica Inventada Três', '5548988216006', h[6], 'pesquisa', 'teste', 'teste', 'rxsync', 4) RETURNING id INTO kf;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = kf), 'gravou de quem pediu para sair';
  -- E os "Números que ela não responde" (como o "pare").
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h[9], '6009');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (pavx, 'pessoa', 'Ivo Inventado', '5548988216009', h[9], 'indicacao_jean', 'teste', 'teste', 'avx', 3) RETURNING id INTO ki;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = ki), 'gravou de quem ela não responde';
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'Jean', false) RETURNING id INTO morc;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (morc, 'empresa', 'Fornecedor Inventado', '5548988216007', h[7], 'pesquisa', 'teste', 'teste') RETURNING id INTO kg;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = kg), 'gravou na pesquisa do Jean';

  -- 7. O CRM, ligado: as duas fontes lado a lado, em palavras.
  ka := kh;
  ASSERT (ml.como_chegou_no_crm(ka)->>'texto') = 'o link: ChatGPT (página inicial); ela disse: ainda não perguntada',
    'o CRM antes da pergunta: ' || COALESCE(ml.como_chegou_no_crm(ka)::text, 'nada');
  INSERT INTO ml.fonte_declarada (contato_id, marca, fonte, como, respondida_em) VALUES (ka, 'rxsync', 'indicacao', 'disse_sozinha', now());
  r := ml.ler_crm('', 'Gabi Inventada Chegou');
  ASSERT (r->>'ok')::boolean, 'o CRM não achou: ' || r::text;
  ASSERT r->'pessoa'->'como_chegou' = '[{"marca": "rxsync", "texto": "o link: ChatGPT (página inicial); ela disse: indicação"}]'::jsonb,
    'o CRM não mostrou as duas fontes: ' || COALESCE((r->'pessoa'->'como_chegou')::text, 'nada');
  ASSERT (ml.como_chegou_no_crm(kb)->>'texto') = 'o link: não diz; sem perguntar: prospecção', 'o CRM da prospecção';
  ASSERT ml.como_chegou_no_crm(kg) IS NULL, 'o CRM mostrou algo sem fonte nem link';

  -- 8. Os resumos: só quem disse (nunca o "sem perguntar"), por marca; nada quando ninguém disse.
  DELETE FROM ml.fonte_declarada;
  INSERT INTO ml.fonte_declarada (contato_id, marca, fonte, como, respondida_em)
  VALUES (ka, 'rxsync', 'chatgpt', 'perguntou', sexta_1000), (ke, 'rxsync', 'outra', 'disse_sozinha', sexta_1000),
         (kc, 'avx', 'indicacao', 'disse_sozinha', sexta_1000), (kb, 'rxsync', 'prospeccao', 'sem_perguntar', sexta_1000);
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('geral.resumo_dia', 'geral.resumo_semana');
  DELETE FROM ml.resumos;
  SELECT detalhe::jsonb INTO d FROM ml.resumos_a_mandar(sexta_1755) WHERE tipo = 'resumo_dia';
  ASSERT d->'como_chegou' = '{"avx": {"indicacao": 1}, "rxsync": {"chatgpt": 1, "outra": 1}}'::jsonb,
    'o resumo do dia: ' || COALESCE((d->'como_chegou')::text, 'nada');
  d := (SELECT dados FROM ml.resumos WHERE tipo = 'resumo_semana' AND dia = date '2026-12-04');
  ASSERT (d->'como_chegou'->'rxsync'->>'total')::int = 2 AND (d->'como_chegou'->'rxsync'->>'bate')::int = 1
     AND (d->'como_chegou'->'rxsync'->>'rever_lista')::boolean AND (d->'como_chegou'->'rxsync'->>'outra_por_cento')::int = 50,
    'o resumo da semana: ' || COALESCE((d->'como_chegou')::text, 'nada');
  ASSERT d::text NOT ILIKE '%Inventad%', 'o resumo levou nome';
  SELECT detalhe::jsonb INTO d FROM ml.resumos_a_mandar(segunda_1800) WHERE tipo = 'resumo_dia';
  ASSERT d IS NOT NULL AND NOT (d ? 'como_chegou'), 'o resumo sem ninguém levou o como_chegou: ' || COALESCE(d::text, 'nada');
END;
$t$;
ROLLBACK;
