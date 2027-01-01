-- Teste: as clínicas do RXSync depois da ficha, do lado da Maria (sql/081; DEC-266; travas 73, 84, 85 e 87).
-- Desligado, nada muda; ligado (o touch point do caso e o rxsync.conhecimento), o evento do dono vira o caso, na clínica
-- que já existe ou na missão permanente; o número que não é do dono, nada (trava 84); o detalhe fica só com os campos
-- fixos; o ritmo de cada caso (o WhatsApp 2 vezes e o aviso; o check-in no 3º e no 30º dia, sem parar pela resposta);
-- a cobrança só com o texto aprovado e o link oficial, sem a IA (trava 85); o whatsapp.voltou fecha a queda; o contexto
-- leva o manual de clientes; a retomada do site continua igual. Dados inventados.
BEGIN;
-- O dia em que a CI roda não muda o resultado: o dia útil da cobrança (DEC-555) tem teste próprio, o 302,
-- e o feriado do check-in (DEC-545), o 293.
CREATE OR REPLACE FUNCTION ml.dia_util_da_cobranca(p_dia date) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
CREATE OR REPLACE FUNCTION ml.feriado_nacional(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
DO $t$
DECLARE
  r jsonb; x record; mp bigint; k bigint; k2 bigint; c_wa bigint; c_go bigint; c_co bigint; n integer;
  chave_rx text := encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex');
  tel text := '5511934561' || '981';
  tel2 text := '5511934561' || '982';
  h text := repeat('a', 64);
  h2 text := repeat('b', 64);
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  arq text := E'# Conhecimento da Maria: RXSync\n\n## A marca\n- link oficial: https://rxsync.exemplo.com.br/contratar\n'
    || E'- pagamento: https://pagamento.exemplo.com.br\n\n'
    || E'## As respostas\n### Quanto custa\n- id: R-001\n- resposta: {{preco:essencial.mensal}} por mês\n\n'
    || E'## Os modelos de mensagem\n### cobranca-atrasada\n- risco: alto\n'
    || E'- texto: Oi, {{primeiro_nome}}. A mensalidade de {{vencimento}} está em aberto. O link é {{link_pagamento}}\n- aprovado: sim\n';
  ev jsonb;
  fun text;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual; INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, fatos) VALUES ('rxsync', 'abc1234', arq, '{"essencial.mensal": 197}', 1, '{"link_pagamento": "https://www.asaas.com/i/"}');
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('clientes_rxsync', 'MANUAL DE CLIENTES INVENTADO', repeat('a', 40)),
    ('negocio_rxsync', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)), ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  ev := jsonb_build_object('versao', 1, 'evento_id', '1b7e1c2a-9d1f-4c55-8c1e-000000000201', 'tipo', 'whatsapp.caiu',
          'ocorrido_em', agora, 'ref_externa', 'CLI-201',
          'pessoa', jsonb_build_object('nome', 'Dona Inventada Souza', 'telefone', tel),
          'empresa', jsonb_build_object('nome', 'Clínica Inventada'),
          'dados', jsonb_build_object('contato', 'dono', 'caiu_em', agora, 'paciente', 'Paciente Inventado', 'observacao', 'texto livre'));

  -- 1. Desligado: fica só o id; nada abre.
  r := ml.api_receber_evento(chave_rx, ev, 400, h);
  ASSERT r->'codigo' = '202', 'recebido: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas) AND NOT EXISTS (SELECT 1 FROM ml.contatos WHERE origem = 'cliente'), 'desligado abriu';

  -- 2. O touch point ligado sem o conhecimento: o evento é guardado, mas o caso não abre.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.whatsapp_caiu');
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "1b7e1c2a-9d1f-4c55-8c1e-000000000202"}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '1b7e1c2a-9d1f-4c55-8c1e-000000000202') = 'caso_desligado', 'sem o conhecimento';

  -- 3. Ligado: o número que não é do dono não abre nada (trava 84).
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.conhecimento';
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '1b7e1c2a-9d1f-4c55-8c1e-000000000203',
         'dados', jsonb_build_object('contato', 'assistente', 'caiu_em', agora)), 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '1b7e1c2a-9d1f-4c55-8c1e-000000000203') = 'sem_dono', 'o número da assistente';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas), 'o número da assistente abriu';

  -- 4. O dono: o contato de cliente na permanente, o caso e o detalhe só com os campos fixos.
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "1b7e1c2a-9d1f-4c55-8c1e-000000000204"}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '1b7e1c2a-9d1f-4c55-8c1e-000000000204') = 'caso_aberto', 'o caso';
  SELECT id INTO k FROM ml.contatos WHERE origem = 'cliente';
  SELECT id INTO mp FROM ml.missoes WHERE permanente AND marca = 'rxsync';
  ASSERT (SELECT missao_id = mp AND papel_negocio = 2 AND numero_hmac = h AND ref_externa = 'CLI-201' AND base_legal LIKE 'execução do contrato%'
          FROM ml.contatos WHERE id = k), 'o contato do dono';
  SELECT id INTO c_wa FROM ml.retomadas WHERE contato_id = k AND gatilho = 'whatsapp.caiu';
  ASSERT (SELECT NOT (detalhe ? 'paciente') AND NOT (detalhe ? 'observacao') AND NOT (detalhe ? 'contato') AND detalhe ? 'caiu_em'
          FROM ml.retomadas WHERE id = c_wa), 'o detalhe: ' || (SELECT detalhe::text FROM ml.retomadas WHERE id = c_wa);
  ASSERT ml.abrir_retomada(k, 'whatsapp.caiu', now()) IS NULL, 'a retomada abriu um caso';

  -- 5. O ritmo do WhatsApp: na hora, sem aviso no começo; 1 hora depois, a 2ª vez e o aviso ao Jean.
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  SELECT array_agg(f.acao ORDER BY f.acao) AS acoes INTO x FROM ml.retomadas_a_fazer(5) f;
  ASSERT x.acoes = ARRAY['contato'], 'a 1ª vez: ' || COALESCE(x.acoes::text, 'nada');
  r := ml.contexto_da_retomada(c_wa);
  ASSERT (r->>'ok')::boolean AND r->>'papel' = 'prospeccao' AND (r->'retomada'->>'cliente')::boolean
         AND r->'retomada'->>'gatilho' = 'whatsapp.caiu' AND NOT (r->'retomada'->>'indicacao')::boolean, 'o contexto: ' || r::text;
  ASSERT strpos(r->>'manual', 'MANUAL DE CLIENTES') > 0 AND strpos(r->>'manual', 'MANUAL DE VENDAS') = 0, 'o manual de clientes';
  ASSERT strpos(r::text, 'Paciente') = 0, 'dado de paciente no contexto';
  UPDATE ml.retomadas SET proximo_em = now() - interval '1 minute' WHERE id = c_wa;
  SELECT array_agg(f.acao ORDER BY f.acao) AS acoes, max(f.detalhe) AS det INTO x FROM ml.retomadas_a_fazer(5) f;
  ASSERT x.acoes = ARRAY['aviso', 'contato'], 'a 2ª vez e o aviso: ' || COALESCE(x.acoes::text, 'nada');
  ASSERT (x.det::jsonb)->>'gatilho' = 'whatsapp.caiu' AND (x.det::jsonb)->>'final' = '1981' AND position(tel in x.det) = 0, 'o aviso: ' || x.det;
  ASSERT (SELECT estado = 'fim' AND passo = 2 FROM ml.retomadas WHERE id = c_wa), 'o fim da queda';

  -- 6. O whatsapp.voltou fecha a queda aberta.
  UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL, passo = 1 WHERE id = c_wa;
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '1b7e1c2a-9d1f-4c55-8c1e-000000000205', 'tipo', 'whatsapp.voltou',
         'dados', jsonb_build_object('voltou_em', agora)), 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT estado = 'parada' AND motivo = 'resolvido' FROM ml.retomadas WHERE id = c_wa), 'o voltou';

  -- 7. O check-in: começa no 3º dia do go-live; a resposta ao 3º não para o do 30º.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.checkin';
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '1b7e1c2a-9d1f-4c55-8c1e-000000000206', 'tipo', 'cliente.golive',
         'dados', jsonb_build_object('contato', 'dono', 'golive_em', agora, 'plano', 'gestao')), 400, h);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO c_go FROM ml.retomadas WHERE contato_id = k AND gatilho = 'cliente.golive';
  ASSERT (SELECT estado = 'esperando' AND comeca_em > now() + interval '2 days' FROM ml.retomadas WHERE id = c_go), 'o 3º dia';
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'o check-in saiu antes do 3º dia';
  UPDATE ml.retomadas SET evento_em = now() - interval '3 days', comeca_em = now() - interval '1 minute', proximo_em = now() - interval '1 minute' WHERE id = c_go;
  SELECT array_agg(f.acao) AS acoes INTO x FROM ml.retomadas_a_fazer(5) f;
  ASSERT x.acoes = ARRAY['contato'], 'o check-in do 3º dia, sem aviso: ' || COALESCE(x.acoes::text, 'nada');
  ASSERT (SELECT proximo_em > now() + interval '26 days' FROM ml.retomadas WHERE id = c_go), 'o do 30º dia';
  -- (tudo no mesmo instante da transação: a vez do 3º dia uma hora antes, a resposta meia hora antes)
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em)
  VALUES (k, h, 'entrada', 'texto', 'tudo certo por aqui', 'recebida', now() - interval '30 minutes');
  UPDATE ml.retomadas SET proximo_em = now() - interval '1 minute', ultima_vez_em = now() - interval '1 hour' WHERE id = c_go;
  SELECT array_agg(f.acao) AS acoes INTO x FROM ml.retomadas_a_fazer(5) f;
  ASSERT x.acoes = ARRAY['contato'], 'a resposta parou o 30º dia: ' || COALESCE(x.acoes::text, 'nada');
  ASSERT ml.retomada_vale(c_go), 'a vez do 30º dia não vale';

  -- 8. A cobrança: só o texto aprovado, com o link oficial, sem a IA, e o aviso ao Jean (trava 85).
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.cobranca';
  DELETE FROM ml.mensagens WHERE contato_id = k;
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '1b7e1c2a-9d1f-4c55-8c1e-000000000207', 'tipo', 'cobranca.atrasada',
         'dados', jsonb_build_object('contato', 'dono', 'dias', 5, 'vencimento', '2026-12-10', 'link_pagamento', 'https://www.asaas.com/i/abc123')), 400, h);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO c_co FROM ml.retomadas WHERE contato_id = k AND gatilho = 'cobranca.atrasada';
  ASSERT ml.texto_da_cobranca('rxsync', '{"vencimento": "2026-12-10", "link_pagamento": "https://www.asaas.com/i/abc123"}', 'Dona Inventada')
         = 'Oi. A mensalidade de 10/12 está em aberto. O link é https://www.asaas.com/i/abc123', 'o texto: ' || COALESCE(ml.texto_da_cobranca('rxsync', '{"vencimento": "2026-12-10", "link_pagamento": "https://www.asaas.com/i/abc123"}', 'Dona Inventada'), 'nada');
  ASSERT ml.texto_da_cobranca('rxsync', '{"vencimento": "2026-12-10", "link_pagamento": "https://golpe.exemplo.net/i/abc123"}', 'Ana') IS NULL, 'o link de fora';
  ASSERT NOT ml.retomada_vale(c_co), 'a cobrança vale para a IA';
  -- O dia seguinte (DEC-555), com a RXSync confirmando o atraso.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.estado';
  UPDATE ml.retomadas SET evento_em = now() - interval '1 day', comeca_em = now() - interval '1 minute', proximo_em = now() - interval '1 minute', estado_rxsync = 'seguir' WHERE id = c_co;
  INSERT INTO ml.situacoes_rxsync (contato_id, consultada_em, situacao, em_dia) VALUES (k, now(), 'no_ar', false)
  ON CONFLICT (contato_id) DO UPDATE SET consultada_em = now(), situacao = 'no_ar', em_dia = false;
  SELECT array_agg(f.acao) AS acoes, max(f.detalhe) AS det INTO x FROM ml.retomadas_a_fazer(5) f;
  ASSERT x.acoes = ARRAY['aviso'] AND (x.det::jsonb)->>'gatilho' = 'cobranca.atrasada' AND ((x.det::jsonb)->>'cobranca_saiu')::boolean,
         'a cobrança: ' || COALESCE(x.acoes::text, 'nada') || ' ' || COALESCE(x.det, '');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila' AND texto LIKE '%www.asaas.com/i/abc123%') = 1, 'na fila';
  -- Sem o modelo de alto risco: nada sai, e o aviso diz que não saiu.
  UPDATE ml.conhecimento SET arquivo = replace(arquivo, '- risco: alto', '- risco: baixo') WHERE marca = 'rxsync';
  ASSERT ml.texto_da_cobranca('rxsync', '{"vencimento": "2026-12-10", "link_pagamento": "https://www.asaas.com/i/abc123"}', 'Ana') IS NULL, 'o modelo sem o alto risco';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
  -- O evento sem o link não abre a cobrança.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '1b7e1c2a-9d1f-4c55-8c1e-000000000208', 'tipo', 'cobranca.atrasada',
         'pessoa', jsonb_build_object('nome', 'Dono Dois', 'telefone', tel2), 'ref_externa', 'CLI-202',
         'dados', jsonb_build_object('contato', 'dono', 'dias', 5, 'link_pagamento', 'javascript:alert(1)')), 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '1b7e1c2a-9d1f-4c55-8c1e-000000000208') = 'sem_link', 'sem o link';

  -- 9. A conversa com a clínica cliente usa o manual de clientes, não o de vendas.
  r := ml.conhecimento_da_conversa(k);
  ASSERT strpos(r->>'manual', 'MANUAL DE CLIENTES') > 0 AND strpos(r->>'manual', 'MANUAL DE VENDAS') = 0, 'o manual da conversa: ' || COALESCE(r->>'manual', 'nada');

  -- 9b. A ficha concluída não para os casos da clínica; o cancelamento avisa no começo e, quando ela responde, de novo.
  ASSERT ml.parar_retomada(k, 'concluiu') = 0, 'a ficha concluída parou um caso';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.retencao';
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '1b7e1c2a-9d1f-4c55-8c1e-000000000210', 'tipo', 'cliente.cancelamento',
         'dados', jsonb_build_object('contato', 'dono', 'motivo_escolhido', 'preco_alto')), 400, h);
  PERFORM ml.api_trabalhar_eventos();
  SELECT array_agg(f.acao) AS acoes INTO x FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'aviso';
  ASSERT x.acoes = ARRAY['aviso'], 'o aviso do cancelamento: ' || COALESCE(x.acoes::text, 'nada');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em)
  VALUES (k, h, 'entrada', 'texto', 'quero cancelar mesmo', 'recebida', now() + interval '1 second');
  SELECT array_agg(f.detalhe) AS d INTO x FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'aviso' AND (f.detalhe::jsonb)->>'respondeu' = 'true';
  ASSERT array_length(x.d, 1) = 1 AND (x.d[1]::jsonb)->>'gatilho' = 'cliente.cancelamento' AND strpos(x.d[1], 'cancelar mesmo') = 0,
         'o aviso da resposta: ' || COALESCE(x.d::text, 'nada');

  -- 10. O "pare" para os casos abertos; o evento velho não abre nada.
  INSERT INTO ml.bloqueios VALUES (h) ON CONFLICT DO NOTHING;
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND estado IN ('esperando', 'ativa')), 'o pare';
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '1b7e1c2a-9d1f-4c55-8c1e-000000000209', 'tipo', 'cliente.parou',
         'ocorrido_em', to_char((now() - interval '5 days') AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
         'pessoa', jsonb_build_object('nome', 'Dono Dois', 'telefone', tel2), 'dados', jsonb_build_object('contato', 'dono', 'dias_sem_uso', 14)), 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '1b7e1c2a-9d1f-4c55-8c1e-000000000209') = 'evento_velho', 'o evento velho';
END
$t$;
ROLLBACK;
