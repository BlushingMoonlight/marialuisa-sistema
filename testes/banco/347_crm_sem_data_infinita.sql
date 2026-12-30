-- Teste: o texto aprovado que espera a vez vai ao CRM da RXSync com um dia de verdade, e a conta apagada no teste não recebe mais nada (sql/347, DEC-608, travas 163 e 171).
-- Dados inventados.
BEGIN;
\ir textos_publicados.psql
-- As regras de dia de verdade (o testar_banco.sh as troca nos outros testes): a parte 1 confere o dia com elas.
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT ml.dia_sem_iniciativa_de_verdade(p_dia)';
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false, ia_parada = false, numero_conferido_em = now();
DELETE FROM ml.numero_fora;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm', 'rxsync.crm_procurados', 'rxsync.ficha', 'rxsync.retomada', 'rxsync.estado', 'rxsync.textos_fixos', 'rxsync.retencao', 'rxsync.whatsapp_caiu', 'rxsync.conhecimento');
UPDATE ml.crm_estado SET contrato_novo = true, recusados = '{}', mostrado_em = now(), avisado_em = NULL WHERE id;
SELECT ml.missao_permanente('rxsync');
UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}', estado = 'em_andamento' WHERE id = ml.missao_permanente('rxsync');
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT encode(sha256(convert_to('crm347-' || p, 'UTF8')), 'hex') $$;
-- O p é a pessoa (o telefone); o p_cli, a clínica, quando não é a mesma.
CREATE FUNCTION pg_temp.evento(p_tipo text, p text, p_dados jsonb DEFAULT '{}', p_cli text DEFAULT NULL) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid := gen_random_uuid(); r jsonb;
BEGIN
  r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', v, 'tipo', p_tipo, 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-347' || COALESCE(p_cli, p),
    'pessoa', jsonb_build_object('nome', 'Pessoa Inventada', 'telefone', '55119342734' || p), 'origem', jsonb_build_object('canal', CASE WHEN p_tipo LIKE 'cliente.%' THEN 'cliente' ELSE 'ficha' END),
    'consentimento', '{"whatsapp": true}'::jsonb, 'dados', p_dados), 600, pg_temp.h(p));
  ASSERT (r->>'codigo')::int IN (200, 202), 'o evento foi recusado: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  RETURN (SELECT motivo FROM ml.api_eventos WHERE evento_id = v);
END $$;
CREATE FUNCTION pg_temp.k(p text) RETURNS bigint LANGUAGE sql AS $$ SELECT max(id) FROM ml.contatos WHERE numero_hmac = pg_temp.h(p) $$;
-- O tempo passa: a vez vence, e a pergunta à RXSync fica sem resposta.
CREATE FUNCTION pg_temp.passa() RETURNS void LANGUAGE sql AS $$
  UPDATE ml.retomadas SET evento_em = evento_em - interval '3 hours', comeca_em = comeca_em - interval '3 hours', proximo_em = proximo_em - interval '3 hours', texto_fixo_em = texto_fixo_em - interval '3 hours',
    texto_fixo_perguntado_em = texto_fixo_perguntado_em - interval '3 hours', criada_em = criada_em - interval '3 hours';
  UPDATE ml.situacoes_rxsync SET pedida_em = pedida_em - interval '20 minutes', consultada_em = consultada_em - interval '3 hours';
$$;
-- O que sairia ao contato, em 3 rodadas sem resposta da RXSync.
CREATE FUNCTION pg_temp.sairia(p text) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE n integer := 0;
BEGIN
  FOR i IN 1..3 LOOP
    PERFORM pg_temp.passa(); PERFORM ml.textos_fixos_a_enfileirar();
    n := n + (SELECT count(*) FROM ml.retomadas_a_fazer(20) x WHERE x.acao = 'contato' AND x.contato_id = pg_temp.k(p)) + (SELECT count(*) FROM ml.retornos_a_fazer(10) x WHERE x.acao = 'retorno' AND x.contato_id = pg_temp.k(p));
  END LOOP;
  RETURN n + (SELECT count(*) FROM ml.mensagens m WHERE m.contato_id = pg_temp.k(p) AND m.direcao = 'saida' AND m.estado = 'na_fila');
END $$;
DO $t$
DECLARE x record;
BEGIN
  -- 0. O primeiro dia em que o texto pode sair, com as regras de verdade: a hora de dentro fica; a noite, o domingo, o Natal e a virada do ano esperam.
  FOR x IN SELECT * FROM (VALUES ('2026-12-28 10:20-03', '2026-12-28 10:20-03'), ('2026-12-28 06:10-03', '2026-12-28 08:00-03'), ('2026-12-28 18:00-03', '2026-12-29 08:00-03'), ('2026-12-27 08:20-03', '2026-12-28 08:00-03'),
      ('2026-12-31 09:00-03', '2027-01-04 08:00-03'), ('2026-12-23 19:00-03', '2026-12-28 08:00-03'), ('2027-02-05 18:30-03', '2027-02-10 08:00-03')) v(de, ate) LOOP
    ASSERT ml.primeira_hora_do_texto(x.de::timestamptz) = x.ate::timestamptz, 'de ' || x.de || ' foi a ' || COALESCE(ml.primeira_hora_do_texto(x.de::timestamptz)::text, 'nada');
  END LOOP;
  ASSERT ml.primeira_hora_do_texto(NULL) IS NULL AND ml.primeira_hora_do_texto('infinity') IS NULL, 'inventou um dia';
END $t$;
DO $t$
DECLARE t text; c jsonb; p bigint; k bigint; rel bigint; msg bigint; hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  -- 1. O cadastro começa, a RXSync já a conhece, e ela conclui: o fato vai com um dia, e não com "infinity".
  t := pg_temp.evento('ficha.iniciada', '01'); ASSERT t = 'retomada_aberta', 'o cadastro começado não abriu a vez: ' || COALESCE(t, 'nada');
  INSERT INTO ml.crm_pessoas (numero_hmac, contato_id, quem, estado, lead, versao, dono) VALUES (pg_temp.h('01'), pg_temp.k('01'), 'veio', 'registrada', 'LEAD-347001', 1, 'maria') RETURNING id INTO p;
  DELETE FROM ml.crm_fila;
  ASSERT pg_temp.evento('ficha.concluida', '01') = 'boas_vindas_abertas', 'o cadastro concluído não abriu a vez';
  ASSERT (SELECT proximo_em = 'infinity' AND texto_fixo = 'conta_sem_whatsapp' FROM ml.retomadas WHERE contato_id = pg_temp.k('01') AND gatilho = 'ficha.concluida'), 'o teste não montou o texto que espera a vez';
  c := ml.crm_corpo((SELECT id FROM ml.crm_fila WHERE pessoa_id = p AND estado = 'pendente' ORDER BY id LIMIT 1));
  ASSERT c->'dados'->>'o_que' = 'retorno_marcado' AND c->'dados'->'proxima'->>'em' ~ '^\d{4}-\d{2}-\d{2}$' AND ml.hora_do_texto_fixo(((c->'dados'->'proxima'->>'em')::date + time '12:00') AT TIME ZONE 'America/Sao_Paulo')
    AND (c->'dados'->'proxima'->>'em')::date = (ml.primeira_hora_do_texto(now() + interval '1 hour') AT TIME ZONE 'America/Sao_Paulo')::date, 'a RXSync recusaria: ' || COALESCE(c::text, 'vazio');
  UPDATE ml.retomadas SET texto_fixo_em = '2027-12-26 08:20-03' WHERE contato_id = pg_temp.k('01'); ASSERT ml.crm_proxima(p)->>'em' = '2027-12-27', 'o domingo não virou segunda: ' || ml.crm_proxima(p)::text;
  UPDATE ml.retomadas SET texto_fixo_em = '2027-12-31 09:00-03' WHERE contato_id = pg_temp.k('01'); ASSERT ml.crm_proxima(p)->>'em' = '2028-01-03', 'a virada do ano: ' || ml.crm_proxima(p)::text;
  UPDATE ml.retomadas SET texto_fixo_em = NULL WHERE contato_id = pg_temp.k('01'); ASSERT ml.crm_proxima(p) IS NULL, 'sem o dia, inventou um: ' || ml.crm_proxima(p)::text;

  -- Daqui em diante, o que importa é o que entra na fila, e não o dia: qualquer hora vale, para o teste não depender do dia em que roda.
  CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
  CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
  -- 2. A conta apagada no teste, com a RXSync muda: nada sai, com o texto aprovado e, sem ele, com as boas-vindas da IA.
  ASSERT pg_temp.evento('ficha.concluida', '02') = 'boas_vindas_abertas', 'a 02 não abriu';
  ASSERT pg_temp.evento('cliente.cancelamento', '02', '{"em_teste": true}') = 'em_teste', 'o cancelamento no teste';
  ASSERT (SELECT bool_and(estado = 'parada' AND motivo = 'resolvido') FROM ml.retomadas WHERE contato_id = pg_temp.k('02')) AND pg_temp.sairia('02') = 0, 'sairia algo a quem apagou a conta';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.textos_fixos';
  PERFORM pg_temp.evento('ficha.concluida', '03'); PERFORM pg_temp.evento('ficha.concluida', '04');
  -- O controle: sem o cancelamento, e com a RXSync muda, as boas-vindas saem depois de 15 minutos (DEC-530).
  PERFORM pg_temp.evento('cliente.cancelamento', '03', '{"em_teste": true}');
  ASSERT pg_temp.sairia('03') = 0, 'as boas-vindas sairiam a quem apagou a conta'; ASSERT (SELECT passo > 0 FROM ml.retomadas WHERE contato_id = pg_temp.k('04')), 'o teste não vê uma vez que sai';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.textos_fixos';

  -- 3. O que já estava na fila e os retornos da venda; a data que o Jean marcou e a outra clínica ficam.
  PERFORM pg_temp.evento('ficha.concluida', '05'); PERFORM pg_temp.evento('ficha.concluida', '06'); k := pg_temp.k('05');
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, ultima_resposta_em, aberta, retorno_em, retorno_base_em) SELECT pessoa_id, 'venda_rxsync', 'lead', id, now(), true, now(), now() - interval '9 days' FROM ml.contatos WHERE id = k AND pessoa_id IS NOT NULL RETURNING id INTO rel;
  IF rel IS NULL THEN
    INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal) VALUES (pg_temp.h('05'), 'Pessoa Inventada', 'pessoa', 'site', 'inventado', 'teste') ON CONFLICT DO NOTHING;
    UPDATE ml.contatos SET pessoa_id = (SELECT id FROM ml.pessoas WHERE numero_hmac = pg_temp.h('05')) WHERE id = k;
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, ultima_resposta_em, aberta, retorno_em, retorno_base_em) SELECT pessoa_id, 'venda_rxsync', 'lead', id, now(), true, now(), now() - interval '9 days' FROM ml.contatos WHERE id = k RETURNING id INTO rel;
  END IF;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) VALUES (k, pg_temp.h('05'), 'saida', 'Uma retomada inventada', 'na_fila', 'retomada') RETURNING id INTO msg;
  PERFORM pg_temp.evento('cliente.cancelamento', '05', '{"em_teste": true}');
  ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = msg) AND (SELECT retornos_parados AND retorno_em IS NULL FROM ml.relacoes WHERE id = rel) AND pg_temp.sairia('05') = 0, 'a fila ou o retorno ficou';
  ASSERT (SELECT estado IN ('esperando', 'ativa') FROM ml.retomadas WHERE contato_id = pg_temp.k('06')), 'parou outra clínica';
  UPDATE ml.relacoes SET retornos_parados = false, retorno_marcado_em = now() + interval '3 days', retorno_marcado_no = now(), retorno_em = now() + interval '3 days' WHERE id = rel;
  PERFORM ml.parar_pela_conta_apagada('CLI-34705'); ASSERT (SELECT NOT retornos_parados FROM ml.relacoes WHERE id = rel), 'parou a data que o Jean marcou';
  -- O cancelamento de quem já pagava segue como antes: não para nada aqui.
  PERFORM pg_temp.evento('cliente.cancelamento', '06', '{"em_teste": false}'); ASSERT (SELECT motivo IS DISTINCT FROM 'resolvido' OR texto_fixo IS NOT NULL FROM ml.retomadas WHERE contato_id = pg_temp.k('06') AND gatilho = 'ficha.concluida'), 'mudou o cancelamento de cliente';

  -- 4. O fato que a RXSync tinha recusado por isto volta à fila, uma vez (o SQL já rodou neste banco: a marca dele sai para o teste).
  UPDATE ml.crm_estado SET recusados_devolvidos_em = NULL WHERE id;
  UPDATE ml.crm_fila SET estado = 'erro', corpo = NULL, ultimo_codigo = 400, terminada_em = '2026-12-27 07:21-03' WHERE pessoa_id = p;
END $t$;
\ir ../../sql/347_crm_sem_data_infinita.sql
DO $t$ BEGIN ASSERT (SELECT bool_and(estado = 'pendente' AND tentativas = 0 AND ultimo_codigo IS NULL) FROM ml.crm_fila WHERE pessoa_id = (SELECT id FROM ml.crm_pessoas WHERE lead = 'LEAD-347001')), 'o recusado não voltou';
  UPDATE ml.crm_fila SET estado = 'erro', corpo = NULL, ultimo_codigo = 400, terminada_em = now() WHERE pessoa_id = (SELECT id FROM ml.crm_pessoas WHERE lead = 'LEAD-347001'); END $t$;
-- De novo: o 400 de depois da aplicação fica como está.
\ir ../../sql/347_crm_sem_data_infinita.sql
DO $t$ BEGIN ASSERT (SELECT bool_and(estado = 'erro') FROM ml.crm_fila WHERE pessoa_id = (SELECT id FROM ml.crm_pessoas WHERE lead = 'LEAD-347001')), 'rodar de novo devolveu um 400 novo'; END $t$;

-- 5. Quem apagou a conta no teste e volta: a conta nova e o interesse escrito devolvem os retornos; a saída e a parada do Jean, não.
CREATE FUNCTION pg_temp.volta(p text, p_jean boolean DEFAULT false) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint; r bigint;
BEGIN
  PERFORM pg_temp.evento('ficha.iniciada', p); k := pg_temp.k(p);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, pg_temp.h(p), 'saida', 'Oi (inventado)', 'enviada', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, pg_temp.h(p), 'entrada', 'Oi, me conta mais', 'recebida');
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k;
  SELECT x.id INTO r FROM ml.relacoes x JOIN ml.contatos c ON c.pessoa_id = x.pessoa_id WHERE c.id = k AND x.tipo = 'venda_rxsync';
  ASSERT (SELECT aberta AND NOT retornos_parados AND retorno_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'o teste não montou a venda ' || p;
  PERFORM pg_temp.evento('cliente.cancelamento', p, '{"em_teste": true}');
  ASSERT (SELECT aberta AND retornos_parados AND parados_pela_conta_em IS NOT NULL AND retorno_em IS NULL FROM ml.relacoes WHERE id = r), 'a conta apagada não parou, ou parou sem o motivo: ' || p;
  IF p_jean THEN UPDATE ml.relacoes SET retornos_parados = true, parados_pelo_jean_em = now() WHERE id = r; END IF;
  -- 35 dias depois.
  UPDATE ml.mensagens SET criada_em = criada_em - interval '35 days', enviada_em = enviada_em - interval '35 days' WHERE contato_id = k;
  UPDATE ml.retomadas SET evento_em = evento_em - interval '35 days', criada_em = criada_em - interval '35 days', acabou_em = acabou_em - interval '35 days' WHERE contato_id = k;
  UPDATE ml.relacoes SET parados_pela_conta_em = parados_pela_conta_em - interval '35 days', retorno_base_em = retorno_base_em - interval '35 days', ultima_conversa_em = ultima_conversa_em - interval '35 days',
    ultima_resposta_em = ultima_resposta_em - interval '35 days', parados_pelo_jean_em = parados_pelo_jean_em - interval '34 days' WHERE id = r;
  RETURN r;
END $$;
-- O texto aprovado, com a RXSync confirmando: entra na fila?
CREATE FUNCTION pg_temp.texto(p text) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
  UPDATE ml.retomadas SET evento_em = evento_em - interval '3 hours', texto_fixo_em = texto_fixo_em - interval '3 hours', estado_rxsync = 'seguir', texto_fixo_perguntado_em = now() WHERE contato_id = pg_temp.k(p) AND estado IN ('esperando', 'ativa');
  PERFORM ml.textos_fixos_a_enfileirar();
  RETURN EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = pg_temp.k(p) AND m.direcao = 'saida' AND m.estado = 'na_fila' AND m.iniciativa = 'retomada');
END $$;
CREATE FUNCTION pg_temp.escreve(p text, p_texto text, p_estado text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE e bigint;
BEGIN
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (pg_temp.k(p), pg_temp.h(p), 'entrada', p_texto, 'recebida') RETURNING id INTO e;
  RETURN ml.gravar_resposta(e, pg_temp.k(p), 'Claro, te explico.', '', '', '', p_estado);
END $$;
DO $t$
DECLARE r bigint; j jsonb;
BEGIN
  -- (a) A conta nova, com outro código e o mesmo telefone: os retornos voltam, sem sair na hora, e o texto entra na fila.
  r := pg_temp.volta('11'); PERFORM pg_temp.evento('ficha.concluida', '11', '{}', '91');
  ASSERT (SELECT NOT retornos_parados AND parados_pela_conta_em IS NULL AND retorno_em > now() + interval '1 day' FROM ml.relacoes WHERE id = r), 'a conta nova não devolveu os retornos: ' || (SELECT row_to_json(x)::text FROM ml.relacoes x WHERE id = r);
  ASSERT pg_temp.texto('11'), 'o texto da conta nova ficou calado';
  -- O cadastro concluído que aconteceu antes da parada e chegou atrasado não é conta nova.
  r := pg_temp.volta('12'); PERFORM ml.soltar_a_conta_apagada(pg_temp.h('12'), now() - interval '36 days', 'teste'); ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = r), 'um evento de antes da parada soltou';
  -- (b) A pessoa escreve com interesse, com o contato já em lead: os retornos voltam, e a oportunidade chega a um fim. O "não" não solta (DEC-610).
  j := pg_temp.escreve('12', 'Não, obrigada', 'sem_interesse'); ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = r), 'o não soltou';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = pg_temp.k('12') AND estado = 'na_fila';
  j := pg_temp.escreve('12', 'Quero testar de novo', 'lead'); ASSERT (j->>'ok')::boolean AND (SELECT aberta AND NOT retornos_parados AND parados_pela_conta_em IS NULL AND retorno_em > now() FROM ml.relacoes WHERE id = r), 'o interesse não devolveu os retornos: ' || j::text;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = pg_temp.k('12') AND estado = 'na_fila';
  UPDATE ml.relacoes SET retornos_feitos = 3, retorno_em = now() - interval '1 minute' WHERE id = r; ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(0) x WHERE x.relacao_id = r AND x.acao = 'fim'), 'a oportunidade ficou sem fim';
  -- O lead marcado sem a pessoa ter escrito depois da parada não solta.
  r := pg_temp.volta('13'); PERFORM ml.parar_pelo_nao(pg_temp.k('13'), 'lead'); ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = r), 'soltou sem a pessoa escrever';
  -- A data que ela pede vale.
  UPDATE ml.relacoes SET volta_em = current_date + 20 WHERE id = r; ASSERT (SELECT NOT retornos_parados AND parados_pela_conta_em IS NULL FROM ml.relacoes WHERE id = r), 'a data escolhida ficou parada';
  -- Quem pediu para sair: nem com a conta nova, nem com o interesse.
  r := pg_temp.volta('14'); PERFORM ml.registrar_saida(pg_temp.h('14'), NULL);
  PERFORM pg_temp.evento('ficha.concluida', '14', '{}', '94'); PERFORM ml.soltar_a_conta_apagada(pg_temp.h('14'), now(), 'teste'); PERFORM ml.parar_pelo_nao(pg_temp.k('14'), 'lead');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes x JOIN ml.contatos c ON c.pessoa_id = x.pessoa_id WHERE c.numero_hmac = pg_temp.h('14') AND NOT x.retornos_parados) AND NOT pg_temp.texto('14'), 'soltou quem pediu para sair';
  -- A mesma coisa com a ficha do CRM ainda de pé e sem a marca do "não": só a saída, ou a lista do não responder, segura.
  r := pg_temp.volta('15'); UPDATE ml.contatos SET estado = 'saiu' WHERE id = pg_temp.k('15'); UPDATE ml.relacoes SET parados_pelo_nao_em = NULL WHERE id = r;
  ASSERT ml.soltar_a_conta_apagada(pg_temp.h('15'), now(), 'teste') = 0 AND COALESCE((SELECT retornos_parados FROM ml.relacoes WHERE id = r), true), 'soltou o contato que saiu';
  r := pg_temp.volta('18'); INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (pg_temp.h('18'), '0018');
  ASSERT ml.soltar_a_conta_apagada(pg_temp.h('18'), now(), 'teste') = 0 AND (SELECT retornos_parados FROM ml.relacoes WHERE id = r), 'soltou quem está na lista do não responder';
  -- A parada do Jean fica, com a conta nova e com o interesse; o "não" também.
  r := pg_temp.volta('16', true); PERFORM pg_temp.evento('ficha.concluida', '16', '{}', '96'); PERFORM pg_temp.escreve('16', 'Quero testar de novo', 'lead');
  ASSERT (SELECT retornos_parados AND parados_pelo_jean_em IS NOT NULL FROM ml.relacoes WHERE id = r) AND NOT pg_temp.texto('16'), 'soltou o que o Jean parou';
  r := pg_temp.volta('17'); UPDATE ml.relacoes SET parados_pelo_nao_em = now() WHERE id = r; PERFORM ml.soltar_a_conta_apagada(pg_temp.h('17'), now(), 'teste');
  ASSERT (SELECT retornos_parados AND parados_pelo_nao_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'a conta nova desfez o não';
END $t$;

-- 6. O aviso sem telefone, depois da conta apagada: o número passou a ser o da assistente da clínica, e nenhuma das três solturas o alcança.
CREATE FUNCTION pg_temp.sem_telefone(p_tipo text, p text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE r jsonb;
BEGIN
  r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', p_tipo, 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-347' || p,
    'pessoa', '{"nome": "Pessoa Inventada"}'::jsonb, 'origem', '{"canal": "cliente"}'::jsonb, 'dados', '{"em_teste": true}'::jsonb), 600, NULL);
  ASSERT (r->>'codigo')::int IN (200, 202), 'o aviso sem telefone foi recusado: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
END $$;
DO $t$
DECLARE r bigint; a record; j jsonb;
BEGIN
  FOR a IN SELECT * FROM (VALUES ('whatsapp.caiu', 'conta', '21'), ('whatsapp.caiu', 'interesse', '22'), ('whatsapp.caiu', 'data', '23'),
      ('cliente.cancelamento', 'conta', '24'), ('cliente.cancelamento', 'interesse', '25'), ('cliente.cancelamento', 'data', '26')) v(aviso, solta, p) LOOP
    r := pg_temp.volta(a.p); PERFORM pg_temp.sem_telefone(a.aviso, a.p);
    ASSERT (SELECT numero_da_assistente_em IS NOT NULL FROM ml.contatos WHERE id = pg_temp.k(a.p)) AND (SELECT parados_pela_assistente_em IS NULL AND parados_pela_conta_em IS NOT NULL FROM ml.relacoes WHERE id = r),
      'o teste não montou o número da assistente: ' || a::text;
    IF a.solta = 'conta' THEN PERFORM pg_temp.evento('ficha.concluida', a.p, '{}', '8' || right(a.p, 1));
    ELSIF a.solta = 'interesse' THEN PERFORM pg_temp.escreve(a.p, 'Quero testar de novo', 'lead');
    ELSE UPDATE ml.relacoes SET volta_em = current_date + 20 WHERE id = r; END IF;
    ASSERT (SELECT retornos_parados AND parados_pela_conta_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'soltou no número da assistente: ' || a::text;
  END LOOP;
  -- O número volta a ser da pessoa (o aviso com o telefone): a conta nova solta.
  PERFORM pg_temp.evento('whatsapp.voltou', '21'); PERFORM pg_temp.evento('ficha.concluida', '21', '{}', '71');
  ASSERT (SELECT NOT retornos_parados FROM ml.relacoes WHERE contato_id = pg_temp.k('21')), 'o número que voltou a ser da pessoa continuou calado';

  -- 7. A falha ao soltar não desfaz a rodada dos eventos nem a gravação da resposta.
  r := pg_temp.volta('27'); PERFORM pg_temp.volta('28');
  CREATE OR REPLACE FUNCTION ml.soltar_a_conta_apagada(p_hmac text, p_quando timestamptz, p_porque text) RETURNS integer LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''falha inventada''; END';
  ASSERT pg_temp.evento('ficha.concluida', '27', '{}', '77') = 'boas_vindas_abertas', 'a falha desfez a rodada dos eventos';
  j := pg_temp.escreve('28', 'Quero testar de novo', 'lead');
  ASSERT (j->>'ok')::boolean AND EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = pg_temp.k('28') AND direcao = 'saida' AND estado = 'na_fila'), 'a falha desfez a gravação da resposta: ' || j::text;
END $t$;
ROLLBACK;
