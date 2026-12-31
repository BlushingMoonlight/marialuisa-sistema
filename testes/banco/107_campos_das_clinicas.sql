-- Teste: os avisos das clínicas com o corpo exato que o RXSync manda (o rx_maria_evento_cliente do sql/135 de lá;
-- sql/102, DEC-297, trava 84). Os 8 tipos entram (202); sem o "contato", o canal "cliente" vale como o dono, e o
-- "contato" com outro valor ou outro canal sem ele não abrem nada; a etapa ("Em teste") e o plano ("Gestão") ficam no
-- caso pela lista fixa, e o que não está na lista fica fora; os dias, as datas e o link continuam; o whatsapp.voltou
-- fecha a queda. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; d jsonb; n integer; i integer;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-107', 'UTF8')), 'hex');
  tel text := '5511934' || '107' || '001';
  h text := encode(sha256('campos107a'::bytea), 'hex');
  h2 text := encode(sha256('campos107b'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS') || '-03:00';
  hoje text := to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD');
  base jsonb; ev jsonb;
  tipos text[] := ARRAY['onboarding.parado', 'teste.acabando', 'cliente.golive', 'whatsapp.caiu', 'cliente.cancelamento',
                        'cliente.parou', 'cobranca.atrasada', 'whatsapp.voltou'];
  dados jsonb[];
  arq text := E'# Conhecimento da Maria: RXSync\n\n## A marca\n- link oficial: https://rxsync.exemplo.com.br/contratar\n\n'
    || E'## As respostas\n### Uma pergunta inventada\n- id: R-001\n- resposta: Uma resposta inventada.\n';
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual; INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, fatos) VALUES ('rxsync', 'abc1234', arq, '{}', 1, '{"link_pagamento": "https://www.asaas.com/i/"}');
  UPDATE ml.touch_points SET ligado = true
   WHERE nome IN ('rxsync.tudo', 'rxsync.conhecimento', 'rxsync.onboarding', 'rxsync.teste_acabando', 'rxsync.whatsapp_caiu',
                  'rxsync.checkin', 'rxsync.retencao', 'rxsync.cobranca');
  -- O corpo como o rx_maria_evento_cliente monta: o canal "cliente", a origem toda nula, o e-mail, a hora com -03:00.
  base := jsonb_build_object('versao', 1, 'ocorrido_em', agora, 'ref_externa', 'CLI-T107-A',
    'pessoa', jsonb_build_object('nome', 'Dona Inventada Lima', 'telefone', tel, 'email', 'dona@exemplo.com.br'),
    'empresa', jsonb_build_object('nome', 'Clínica Inventada'),
    'origem', jsonb_build_object('canal', 'cliente', 'pagina', NULL, 'referrer', NULL, 'utm_source', NULL, 'utm_medium', NULL,
                                 'utm_campaign', NULL),
    'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'termos-2026-12-v11', 'marcado_em', agora));
  dados := ARRAY[
    jsonb_build_object('etapa', 'Em teste', 'dias_parado', 3),
    jsonb_build_object('termina_em', hoje, 'plano', 'Gestão'),
    jsonb_build_object('golive_em', hoje, 'plano', 'Essencial'),
    jsonb_build_object('caiu_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
    jsonb_build_object('motivo_escolhido', NULL),
    jsonb_build_object('dias_sem_uso', 9),
    jsonb_build_object('dias', 6, 'vencimento', '2026-12-10', 'link_pagamento', 'https://www.asaas.com/i/inventado'),
    jsonb_build_object('voltou_em', agora)];

  -- 1. Os 8 tipos entram com o corpo do RXSync.
  FOR i IN 1..8 LOOP
    ev := base || jsonb_build_object('evento_id', '7c7e1c2a-9d1f-4c55-8c1e-00000000010' || i, 'tipo', tipos[i], 'dados', dados[i]);
    r := ml.api_receber_evento(chave_rx, ev, 600, h);
    ASSERT (r->>'codigo')::int = 202, tipos[i] || ' não entrou: ' || r::text;
    -- O voltou fecha a queda; ele vai depois dos outros, para a queda já estar aberta.
    IF i = 7 THEN PERFORM ml.api_trabalhar_eventos(); END IF;
  END LOOP;
  -- 2. Os 7 casos abrem (sem o "contato", pelo canal "cliente"), e o voltou fecha a queda.
  SELECT count(*) INTO n FROM ml.api_eventos WHERE evento_id::text LIKE '7c7e1c2a-%' AND motivo = 'caso_aberto';
  ASSERT n = 7, 'casos abertos: ' || n || ' ' || (SELECT jsonb_agg(jsonb_build_array(tipo, motivo)) FROM ml.api_eventos)::text;
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '7c7e1c2a-9d1f-4c55-8c1e-000000000108') = 'caso_resolvido', 'o voltou';
  ASSERT (SELECT estado FROM ml.retomadas WHERE gatilho = 'whatsapp.caiu') = 'parada', 'a queda não fechou';
  -- 3. O detalhe: a etapa e o plano pela lista; os dias, as datas e o link como antes.
  d := (SELECT detalhe FROM ml.retomadas WHERE gatilho = 'onboarding.parado');
  ASSERT d->>'etapa' = 'em_teste' AND (d->>'dias_parado')::int = 3, 'onboarding: ' || d::text;
  d := (SELECT detalhe FROM ml.retomadas WHERE gatilho = 'teste.acabando');
  ASSERT d->>'plano' = 'gestao' AND d ? 'termina_em', 'teste acabando: ' || d::text;
  d := (SELECT detalhe FROM ml.retomadas WHERE gatilho = 'cliente.golive');
  ASSERT d->>'plano' = 'essencial' AND d ? 'golive_em', 'go-live: ' || d::text;
  d := (SELECT detalhe FROM ml.retomadas WHERE gatilho = 'cliente.parou');
  ASSERT (d->>'dias_sem_uso')::int = 9, 'parou: ' || d::text;
  d := (SELECT detalhe FROM ml.retomadas WHERE gatilho = 'cobranca.atrasada');
  ASSERT (d->>'dias')::int = 6 AND d->>'link_pagamento' = 'https://www.asaas.com/i/inventado' AND d->>'vencimento' = '2026-12-10', 'cobrança: ' || d::text;
  ASSERT (SELECT detalhe FROM ml.retomadas WHERE gatilho = 'cliente.cancelamento') = '{}'::jsonb, 'cancelamento';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE ref_externa = 'CLI-T107-A') = 1, 'a clínica virou mais de um contato';

  -- 4. A lista fixa: as outras etapas e os planos com e sem acento entram; o que não está nela, não (trava 84).
  ASSERT ml.detalhe_do_caso('onboarding.parado', '{"etapa": "Aguardando dados"}') = '{"etapa": "aguardando_dados"}', 'aguardando';
  ASSERT ml.detalhe_do_caso('onboarding.parado', '{"etapa": "Em implantação"}') = '{"etapa": "em_implantacao"}', 'implantação';
  ASSERT ml.detalhe_do_caso('onboarding.parado', '{"etapa": "Pago"}') = '{"etapa": "pago"}', 'pago';
  ASSERT ml.detalhe_do_caso('teste.acabando', '{"plano": "ENTERPRISE"}') = '{"plano": "enterprise"}', 'enterprise';
  ASSERT ml.detalhe_do_caso('teste.acabando', '{"plano": "GESTÃO"}') = '{"plano": "gestao"}', 'GESTÃO';
  ASSERT ml.detalhe_do_caso('onboarding.parado', '{"etapa": "EM IMPLANTAÇÃO"}') = '{"etapa": "em_implantacao"}', 'EM IMPLANTAÇÃO';
  ASSERT ml.detalhe_do_caso('teste.acabando', '{"plano": "gestao"}') = '{"plano": "gestao"}', 'gestao sem acento';
  ASSERT ml.detalhe_do_caso('onboarding.parado', '{"etapa": "Ativo", "plano": "Premium"}') = '{}', 'fora da lista entrou';
  ASSERT ml.detalhe_do_caso('onboarding.parado', '{"etapa": "ligue para 11 99999", "plano": "Gestão; ok"}') = '{}', 'texto livre entrou';
  ASSERT ml.detalhe_do_caso('cliente.cancelamento', '{"motivo_escolhido": "preco"}') = '{"motivo_escolhido": "preco"}', 'o motivo';

  -- 5. A porta do dono continua fechada: o "contato" com outro valor, ou outro canal sem ele, não abrem nada.
  ev := base || jsonb_build_object('evento_id', '7c7e1c2a-9d1f-4c55-8c1e-000000000201', 'tipo', 'cliente.parou', 'ref_externa', 'CLI-T107-B',
          'pessoa', jsonb_build_object('nome', 'Outra Inventada', 'telefone', '5511934' || '107' || '002'),
          'dados', jsonb_build_object('contato', 'assistente', 'dias_sem_uso', 8));
  r := ml.api_receber_evento(chave_rx, ev, 600, h2);
  ev := ev || jsonb_build_object('evento_id', '7c7e1c2a-9d1f-4c55-8c1e-000000000202', 'dados', jsonb_build_object('dias_sem_uso', 8),
          'origem', jsonb_build_object('canal', 'site'));
  r := ml.api_receber_evento(chave_rx, ev, 600, h2);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT count(*) FROM ml.api_eventos WHERE evento_id::text LIKE '7c7e1c2a-%-0000000002%' AND motivo = 'sem_dono') = 2,
    'a porta do dono: ' || (SELECT jsonb_agg(jsonb_build_array(evento_id, motivo)) FROM ml.api_eventos WHERE evento_id::text LIKE '%0000000002%')::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE ref_externa = 'CLI-T107-B'), 'a clínica B virou contato';
END
$t$;
ROLLBACK;
