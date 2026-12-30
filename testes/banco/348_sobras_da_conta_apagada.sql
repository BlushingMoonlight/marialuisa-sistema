-- Teste: as sobras da conta apagada no teste (sql/348, DEC-609, travas 52, 157 e 163).
-- Dados inventados.
BEGIN;
\ir textos_publicados.psql
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false, ia_parada = false, numero_conferido_em = now();
DELETE FROM ml.numero_fora;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm', 'rxsync.crm_procurados', 'rxsync.ficha', 'rxsync.retomada', 'rxsync.estado', 'rxsync.textos_fixos', 'rxsync.retencao', 'rxsync.whatsapp_caiu', 'rxsync.conhecimento');
UPDATE ml.crm_estado SET contrato_novo = true, recusados = '{}', mostrado_em = now(), avisado_em = NULL WHERE id;
SELECT ml.missao_permanente('rxsync');
UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}', estado = 'em_andamento' WHERE id = ml.missao_permanente('rxsync');
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT encode(sha256(convert_to('crm348-' || p, 'UTF8')), 'hex') $$;
-- O p é a pessoa (o telefone); o p_cli, a clínica, quando não é a mesma.
CREATE FUNCTION pg_temp.evento(p_tipo text, p text, p_dados jsonb DEFAULT '{}', p_cli text DEFAULT NULL) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid := gen_random_uuid(); r jsonb;
BEGIN
  r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', v, 'tipo', p_tipo, 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-348' || COALESCE(p_cli, p),
    'pessoa', jsonb_build_object('nome', 'Pessoa Inventada', 'telefone', '55119342734' || p), 'origem', jsonb_build_object('canal', CASE WHEN p_tipo LIKE 'cliente.%' THEN 'cliente' ELSE 'ficha' END),
    'consentimento', '{"whatsapp": true}'::jsonb, 'dados', p_dados), 600, pg_temp.h(p));
  ASSERT (r->>'codigo')::int IN (200, 202), 'o evento foi recusado: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  RETURN (SELECT motivo FROM ml.api_eventos WHERE evento_id = v);
END $$;
CREATE FUNCTION pg_temp.k(p text) RETURNS bigint LANGUAGE sql AS $$ SELECT max(id) FROM ml.contatos WHERE numero_hmac = pg_temp.h(p) $$;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
-- A venda de quem apagou a conta no teste há 35 dias.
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
CREATE FUNCTION pg_temp.escreve(p text, p_texto text, p_estado text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE e bigint;
BEGIN
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (pg_temp.k(p), pg_temp.h(p), 'entrada', p_texto, 'recebida') RETURNING id INTO e;
  RETURN ml.gravar_resposta(e, pg_temp.k(p), 'Claro, te explico.', '', '', '', p_estado);
END $$;
CREATE FUNCTION pg_temp.sem_telefone(p_tipo text, p text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE r jsonb;
BEGIN
  r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', p_tipo, 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-348' || p,
    'pessoa', '{"nome": "Pessoa Inventada"}'::jsonb, 'origem', '{"canal": "cliente"}'::jsonb, 'dados', '{"em_teste": true}'::jsonb), 600, NULL);
  ASSERT (r->>'codigo')::int IN (200, 202), 'o aviso sem telefone foi recusado: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
END $$;
CREATE FUNCTION pg_temp.fecha(r bigint) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE v boolean; j jsonb;
BEGIN
  v := EXISTS (SELECT 1 FROM ml.retornos_a_fazer(0) x WHERE x.relacao_id = r AND x.acao = 'fim'); j := ml.fim_dos_retornos(r);
  ASSERT v = (j->>'ok')::boolean AND j->>'aviso' IS NULL, 'a lista e o fim não concordam, ou avisou o Jean: ' || j::text; RETURN v;
END $$;
DO $t$
DECLARE r bigint; a record; k bigint; n integer; b boolean; j jsonb;
BEGIN
  -- 1. O número que passou a ser o da assistente: nenhum caminho solta os retornos ali.
  FOR a IN SELECT * FROM (VALUES ('nao', '31'), ('robo', '32'), ('data', '33'), ('jean', '34')) v(solta, p) LOOP
    r := pg_temp.volta(a.p, a.solta = 'jean'); k := pg_temp.k(a.p);
    IF a.solta <> 'jean' THEN PERFORM ml.soltar_a_conta_apagada(pg_temp.h(a.p), now(), 'teste'); END IF;
    IF a.solta IN ('nao', 'data') THEN PERFORM ml.parar_pelo_nao(k, 'sem_interesse');
    ELSIF a.solta = 'robo' THEN UPDATE ml.contatos SET so_robo_em = now() WHERE id = k; UPDATE ml.relacoes SET retornos_parados = true, parados_por_robo_em = now() WHERE id = r; END IF;
    PERFORM pg_temp.sem_telefone('whatsapp.caiu', a.p);
    ASSERT (SELECT retornos_parados AND parados_pela_assistente_em IS NULL FROM ml.relacoes WHERE id = r) AND ml.numero_e_da_assistente(pg_temp.h(a.p)), 'o teste não montou ' || a.solta;
    IF a.solta = 'nao' THEN PERFORM pg_temp.escreve(a.p, 'Mudei de ideia, quero testar', 'lead');
    ELSIF a.solta = 'robo' THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, pg_temp.h(a.p), 'entrada', 'Sou eu mesma', 'recebida'); PERFORM ml.desmarcar_so_robo(k, true);
      ASSERT (SELECT so_robo_em IS NULL AND parados_por_robo_em IS NULL FROM ml.contatos c, ml.relacoes x WHERE c.id = k AND x.id = r), 'o robô não saiu';
    ELSIF a.solta = 'data' THEN PERFORM ml.reabrir_pelo_pedido(k, current_date + 20);
    ELSE UPDATE ml.relacoes SET retornos_parados = false, parados_pelo_jean_em = NULL, parados_por_robo_em = NULL WHERE id = r; END IF;
    ASSERT (SELECT retornos_parados AND parados_pela_assistente_em IS NOT NULL FROM ml.relacoes WHERE id = r)
      AND EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = r AND texto LIKE 'Os retornos seguem parados%'), 'soltou no número da assistente: ' || a.solta;
    -- O número volta a ser da pessoa: os retornos voltam, com um dia que ainda vem.
    UPDATE ml.relacoes SET retorno_base_em = now() - interval '40 days' WHERE id = r AND a.solta = 'nao';
    PERFORM pg_temp.evento('whatsapp.voltou', a.p);
    ASSERT (SELECT NOT retornos_parados AND parados_pela_assistente_em IS NULL AND retorno_em > now() FROM ml.relacoes WHERE id = r), 'o número voltou, e os retornos não: ' || a.solta || (SELECT row_to_json(x)::text FROM ml.relacoes x WHERE id = r);
  END LOOP;
  -- Sem a marca no número, o "não" desfeito solta como antes; e a parada do Jean fica quando o número volta.
  r := pg_temp.volta('35'); PERFORM ml.soltar_a_conta_apagada(pg_temp.h('35'), now(), 'teste'); PERFORM ml.parar_pelo_nao(pg_temp.k('35'), 'sem_interesse'); PERFORM pg_temp.escreve('35', 'Mudei de ideia, quero testar', 'lead');
  ASSERT (SELECT NOT retornos_parados AND parados_pelo_nao_em IS NULL FROM ml.relacoes WHERE id = r), 'o "não" desfeito deixou de soltar';
  r := pg_temp.volta('36', true); PERFORM pg_temp.sem_telefone('whatsapp.caiu', '36'); UPDATE ml.relacoes SET parados_pela_assistente_em = now(), parados_pela_conta_em = NULL WHERE id = r; PERFORM pg_temp.evento('whatsapp.voltou', '36');
  ASSERT (SELECT retornos_parados AND parados_pela_assistente_em IS NULL FROM ml.relacoes WHERE id = r), 'o número voltou e desfez a parada do Jean';

  -- 2. Apagou a conta e não voltou: perdido, sem resposta, sem mensagem. Antes dos 30 dias, não.
  r := pg_temp.volta('41'); k := pg_temp.k('41'); SELECT count(*) INTO n FROM ml.mensagens WHERE direcao = 'saida';
  UPDATE ml.relacoes SET parados_pela_conta_em = now() - interval '29 days' WHERE id = r; ASSERT NOT pg_temp.fecha(r), 'fechou antes dos 30 dias';
  UPDATE ml.relacoes SET parados_pela_conta_em = now() - interval '31 days', ultima_conversa_em = now() - interval '5 days' WHERE id = r; ASSERT NOT pg_temp.fecha(r), 'fechou com conversa de 5 dias atrás';
  UPDATE ml.relacoes SET ultima_conversa_em = now() - interval '35 days' WHERE id = r; ASSERT pg_temp.fecha(r), 'a oportunidade de quem apagou a conta não fechou';
  ASSERT (SELECT NOT aberta AND etapa = 'perdido' AND motivo_perda = 'sem_resposta' AND fim = 'sem_resposta' AND etapa_por = 'ela' FROM ml.relacoes WHERE id = r)
    AND n = (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida') AND EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = r AND texto LIKE '%apagou a conta no teste e não voltou'), 'o fim saiu errado';
  ASSERT NOT pg_temp.fecha(r), 'fechou duas vezes';
  -- Volta a escrever: o "oi" reabre e devolve os retornos (DEC-610).
  j := pg_temp.escreve('41', 'Oi', 'respondeu'); ASSERT (SELECT aberta AND etapa = 'lead' AND fim IS NULL AND motivo_perda IS NULL AND NOT retornos_parados AND retorno_em > now() FROM ml.relacoes WHERE id = r), 'o "oi" não reabriu';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila'; ASSERT NOT pg_temp.fecha(r), 'reabriu e fechou no mesmo dia';
  -- A conta nova depois do fim: a marca sai, sem dizer que os retornos voltaram; quando ela escreve, eles voltam.
  r := pg_temp.volta('42'); ASSERT pg_temp.fecha(r), 'a 42 não fechou'; PERFORM pg_temp.evento('ficha.concluida', '42', '{}', '82');
  ASSERT (SELECT NOT aberta AND parados_pela_conta_em IS NULL AND NOT retornos_parados FROM ml.relacoes WHERE id = r) AND NOT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = r AND texto LIKE 'Os retornos voltaram%'), 'a conta nova depois do fim';
  j := pg_temp.escreve('42', 'Oi, criei outra', 'respondeu'); ASSERT (SELECT aberta AND NOT retornos_parados AND retorno_em > now() FROM ml.relacoes WHERE id = r), 'voltou com a conta nova e ficou calada';
  -- O teste já tinha parado os retornos antes de a conta sair, e a RXSync ainda guarda o fim do teste: fecha também.
  r := pg_temp.volta('43'); k := pg_temp.k('43');
  UPDATE ml.relacoes SET parados_pela_conta_em = NULL WHERE id = r; INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) SELECT pessoa_id, id, 'ela', 'retorno', 'Os retornos pararam: o teste começou, ou já é cliente' FROM ml.relacoes WHERE id = r;
  UPDATE ml.crm_pessoas SET relacao = 'lead', dono = 'maria', teste_fim = current_date - 20 WHERE numero_hmac = pg_temp.h('43'); ASSERT FOUND, 'a 43 não está no CRM';
  PERFORM pg_temp.evento('cliente.cancelamento', '43', '{"em_teste": true}'); ASSERT (SELECT parados_pela_conta_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'a parada pelo teste não ganhou o motivo';
  UPDATE ml.relacoes SET parados_pela_conta_em = now() - interval '31 days' WHERE id = r;
  UPDATE ml.retomadas SET estado = 'parada', motivo = 'resolvido', acabou_em = now() WHERE contato_id = k AND estado IN ('esperando', 'ativa');
  UPDATE ml.crm_pessoas SET teste_fim = current_date + 3, cliente_id = 'CLI-348OUTRA' WHERE contato_id = k; ASSERT NOT pg_temp.fecha(r), 'fechou quem está em outro teste';
  UPDATE ml.crm_pessoas SET teste_fim = current_date - 20, cliente_id = 'CLI-34843', relacao = 'cliente' WHERE contato_id = k; ASSERT NOT pg_temp.fecha(r), 'fechou um cliente';
  UPDATE ml.crm_pessoas SET relacao = 'lead' WHERE contato_id = k;
  INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao) VALUES (k, now(), now(), 'em_teste') ON CONFLICT (contato_id) DO UPDATE SET consultada_em = now(), situacao = 'em_teste'; ASSERT NOT pg_temp.fecha(r), 'fechou quem a RXSync diz agora que testa';
  UPDATE ml.situacoes_rxsync SET consultada_em = now() - interval '40 days' WHERE contato_id = k; ASSERT pg_temp.fecha(r), 'o teste que acabou segurou o fim';
  -- A parada sem marca de outro motivo, e a que o Jean pediu, não viram "conta apagada".
  FOR a IN SELECT * FROM (VALUES ('44', NULL), ('45', 'O Jean pediu: os retornos param')) v(p, texto) LOOP
    r := pg_temp.volta(a.p); UPDATE ml.relacoes SET parados_pela_conta_em = NULL WHERE id = r; DELETE FROM ml.atividades WHERE relacao_id = r AND tipo = 'retorno';
    IF a.texto IS NOT NULL THEN INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) SELECT x.pessoa_id, x.id, v.quem, v.tipo, v.texto FROM ml.relacoes x, (VALUES (1, 'ela', 'retorno', 'Os retornos pararam: o teste começou, ou já é cliente'), (2, 'jean', 'jean_contou', a.texto)) v(o, quem, tipo, texto) WHERE x.id = r ORDER BY v.o; END IF;
    PERFORM pg_temp.evento('cliente.cancelamento', a.p, '{"em_teste": true}'); ASSERT (SELECT retornos_parados AND parados_pela_conta_em IS NULL FROM ml.relacoes WHERE id = r), 'marcou uma parada que não era do teste: ' || a.p;
  END LOOP;
  -- O que o Jean parou ou pegou para si, a data marcada, a conversa segurada, a que espera por ele, a missão pausada e a mensagem na fila ficam.
  r := pg_temp.volta('46'); k := pg_temp.k('46');
  FOREACH a.p IN ARRAY ARRAY['jean', 'data do Jean', 'data da pessoa', 'segurada', 'pausada', 'espera', 'saiu', 'dono', 'missão', 'fila', 'reunião'] LOOP
    BEGIN
      CASE a.p WHEN 'jean' THEN UPDATE ml.relacoes SET parados_pelo_jean_em = now() WHERE id = r;
        WHEN 'data do Jean' THEN UPDATE ml.relacoes SET retorno_marcado_em = now() + interval '9 days', retorno_marcado_no = now() WHERE id = r;
        WHEN 'data da pessoa' THEN INSERT INTO ml.retornos_pedidos (contato_id, entrada_id, pedido_em, para_em, com_hora) SELECT k, max(id), now(), now() + interval '9 days', false FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada';
        WHEN 'segurada' THEN UPDATE ml.contatos SET segurada_em = now() WHERE id = k; WHEN 'pausada' THEN UPDATE ml.contatos SET pausado_em = now() WHERE id = k;
        WHEN 'espera' THEN UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k; WHEN 'saiu' THEN UPDATE ml.contatos SET estado = 'saiu' WHERE id = k;
        WHEN 'dono' THEN UPDATE ml.crm_pessoas SET dono = 'jean', acao = 'responder', acao_id = 9, precisa_jean = 'outro' WHERE numero_hmac = pg_temp.h('46');
        WHEN 'missão' THEN UPDATE ml.missoes SET estado = 'pausada' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
        WHEN 'fila' THEN INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, pg_temp.h('46'), 'saida', 'Oi (inventado)', 'na_fila');
        ELSE UPDATE ml.relacoes SET etapa = 'reuniao_feita' WHERE id = r; END CASE;
      b := ml.fim_da_conta_apagada(r); RAISE EXCEPTION USING ERRCODE = 'ML348';
    EXCEPTION WHEN SQLSTATE 'ML348' THEN ASSERT NOT b, 'fecharia: ' || a.p; END;
  END LOOP;
  ASSERT ml.fim_da_conta_apagada(r), 'o controle não fecharia';

  -- 3. A conta velha apagada depois da nova não troca o código, não para a nova, e a nova, apagada depois, é achada.
  r := pg_temp.volta('51'); k := pg_temp.k('51'); PERFORM pg_temp.evento('ficha.concluida', '51', '{}', '91'); ASSERT (SELECT ref_clinica = 'CLI-34891' FROM ml.contatos WHERE id = k), 'a conta nova não entrou';
  PERFORM pg_temp.evento('cliente.cancelamento', '51', '{"em_teste": true}'); ASSERT (SELECT ref_clinica = 'CLI-34891' FROM ml.contatos WHERE id = k) AND (SELECT NOT retornos_parados FROM ml.relacoes WHERE id = r), 'a conta velha tomou o lugar da nova';
  PERFORM pg_temp.evento('cliente.cancelamento', '51', '{"em_teste": true}', '91'); ASSERT (SELECT retornos_parados AND parados_pela_conta_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'a conta nova apagada não foi achada';
  -- Quem não tinha código ganha o do aviso; e o cancelamento de quem pagava segue como antes, porque a pergunta dele é sobre aquela clínica.
  UPDATE ml.contatos SET ref_clinica = NULL WHERE id = k; PERFORM pg_temp.evento('cliente.cancelamento', '51', '{"em_teste": true}'); ASSERT (SELECT ref_clinica = 'CLI-34851' FROM ml.contatos WHERE id = k), 'o primeiro código não entrou';
  PERFORM pg_temp.evento('cliente.cancelamento', '51', '{"em_teste": false}', '91'); ASSERT (SELECT ref_clinica = 'CLI-34891' FROM ml.contatos WHERE id = k), 'o cancelamento de quem pagava mudou';

  UPDATE ml.api_eventos SET recebido_em = recebido_em - interval '2 minutes';
  -- 4. Quem apagou a conta e volta não é parado de novo pelo teste nem pela situação da conta apagada, e a oportunidade chega a um fim.
  FOR a IN SELECT * FROM (VALUES ('61', 'passado', current_date - 20, NULL), ('62', 'futuro', current_date + 5, NULL), ('63', 'com o código', current_date + 5, 'CLI-34863'), ('64', 'encerrada', NULL, NULL), ('65', 'em_teste', NULL, NULL)) v(p, caso, fim, cli) LOOP
    r := pg_temp.volta(a.p); k := pg_temp.k(a.p); PERFORM pg_temp.escreve(a.p, 'Quero testar de novo', 'lead');
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
    UPDATE ml.crm_pessoas SET relacao = 'lead', teste_fim = a.fim, cliente_id = a.cli WHERE numero_hmac = pg_temp.h(a.p); ASSERT FOUND, 'fora do CRM: ' || a.p;
    INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao) VALUES (k, now(), now(), CASE WHEN a.caso IN ('encerrada', 'em_teste') THEN a.caso END) ON CONFLICT (contato_id) DO UPDATE SET consultada_em = now(), situacao = EXCLUDED.situacao;
    UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r; ASSERT (SELECT NOT retornos_parados FROM ml.relacoes WHERE id = r), 'não voltou: ' || a.caso;
    PERFORM ml.parar_pela_situacao(); ASSERT (SELECT NOT retornos_parados FROM ml.relacoes WHERE id = r), 'quem voltou foi parado de novo: ' || a.caso;
    UPDATE ml.relacoes SET retornos_feitos = 3 WHERE id = r; ASSERT pg_temp.fecha(r), 'a oportunidade de quem voltou não fecha: ' || a.caso;
  END LOOP;
  UPDATE ml.api_eventos SET recebido_em = recebido_em - interval '2 minutes';
  -- Dois números da mesma pessoa, com o código num deles: a relação está no outro, sem código, e a situação "encerrada" também não a para.
  r := pg_temp.volta('69'); k := pg_temp.k('69'); PERFORM pg_temp.escreve('69', 'Quero testar de novo', 'lead'); UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, pessoa_id)
  SELECT missao_id, tipo, nome, '5511934273470', pg_temp.h('70'), origem, origem_detalhe, base_legal, 'lead', true, marca, papel_negocio, pessoa_id FROM ml.contatos WHERE id = k;
  UPDATE ml.contatos SET pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k) WHERE id = pg_temp.k('70');
  UPDATE ml.relacoes SET contato_id = pg_temp.k('70'), retorno_em = now() - interval '1 minute' WHERE id = r; ASSERT ml.codigo_na_rxsync(pg_temp.k('70')) = 'CLI-34869' AND (SELECT NOT retornos_parados FROM ml.relacoes WHERE id = r), 'o teste não montou os dois números';
  INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao) VALUES (pg_temp.k('70'), now(), now(), 'encerrada') ON CONFLICT (contato_id) DO UPDATE SET consultada_em = now(), situacao = 'encerrada';
  PERFORM ml.parar_pela_situacao(); ASSERT (SELECT NOT retornos_parados FROM ml.relacoes WHERE id = r), 'o outro número da pessoa parou quem voltou';
  -- O teste de outra conta, e a situação de outra conta, param como antes.
  FOR a IN SELECT * FROM (VALUES ('66', 'teste'), ('67', 'encerrada'), ('68', 'sem o código no CRM')) v(p, caso) LOOP
    r := pg_temp.volta(a.p); k := pg_temp.k(a.p); PERFORM pg_temp.evento('ficha.concluida', a.p, '{}', '7' || a.p);
    UPDATE ml.crm_pessoas SET relacao = 'lead', teste_fim = CASE WHEN a.caso <> 'encerrada' THEN current_date + 5 END, cliente_id = CASE WHEN a.caso = 'teste' THEN 'CLI-3487' || a.p END WHERE numero_hmac = pg_temp.h(a.p);
    IF a.caso = 'encerrada' THEN INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao) VALUES (k, now(), now(), 'encerrada') ON CONFLICT (contato_id) DO UPDATE SET consultada_em = now(), situacao = 'encerrada'; END IF;
    UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r; PERFORM ml.parar_pela_situacao(); ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = r), 'a outra conta não parou: ' || a.caso;
  END LOOP;
  UPDATE ml.api_eventos SET recebido_em = recebido_em - interval '2 minutes';
  -- 5. O recado que o Jean marcou segura o fim dos 30 dias.
  r := pg_temp.volta('71'); INSERT INTO ml.recados_agendados (contato_id, texto, quando) VALUES (pg_temp.k('71'), 'Recado inventado', now() + interval '1 day'); ASSERT NOT pg_temp.fecha(r), 'fechou com o recado do Jean marcado';
  UPDATE ml.recados_agendados SET estado = 'enviado', acabou_em = now(), texto = NULL WHERE contato_id = pg_temp.k('71'); ASSERT pg_temp.fecha(r), 'o recado que já saiu segurou o fim';
  -- 6. O "voltar retornos" no número da assistente diz o motivo; no número da pessoa, volta.
  r := pg_temp.volta('72', true); UPDATE ml.pessoas SET nome = 'Zuleica Exemplo' WHERE id = (SELECT pessoa_id FROM ml.relacoes WHERE id = r); PERFORM pg_temp.sem_telefone('whatsapp.caiu', '72');
  j := ml.comando_atualizar_crm('{"acao": "voltar_retornos", "pessoa": "Zuleica Exemplo"}'); ASSERT NOT (j->>'ok')::boolean AND j->>'motivo' = 'numero_da_assistente' AND (SELECT retornos_parados FROM ml.relacoes WHERE id = r), 'o Jean não soube: ' || j::text;
  PERFORM pg_temp.evento('whatsapp.voltou', '72'); j := ml.comando_atualizar_crm('{"acao": "voltar_retornos", "pessoa": "Zuleica Exemplo"}'); ASSERT (j->>'ok')::boolean AND (SELECT NOT retornos_parados FROM ml.relacoes WHERE id = r), 'no número da pessoa não voltou: ' || j::text;
  -- 7. A conta velha apagada não para o texto da conta nova; a nova apagada, sim.
  r := pg_temp.volta('73'); k := pg_temp.k('73'); PERFORM pg_temp.evento('ficha.concluida', '73', '{}', '773');
  ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND gatilho = 'ficha.concluida' AND texto_fixo = 'conta_sem_whatsapp' AND estado IN ('esperando', 'ativa')), 'o teste não abriu a vez da conta nova';
  PERFORM pg_temp.evento('cliente.cancelamento', '73', '{"em_teste": true}'); ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND gatilho = 'ficha.concluida' AND estado IN ('esperando', 'ativa')), 'a conta velha parou o texto da nova';
  PERFORM pg_temp.evento('cliente.cancelamento', '73', '{"em_teste": true}', '773'); ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND gatilho = 'ficha.concluida' AND estado IN ('esperando', 'ativa')), 'a conta nova apagada não parou o texto';
END $t$;
ROLLBACK;
