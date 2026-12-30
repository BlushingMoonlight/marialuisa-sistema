-- Teste: quem apaga a conta no teste continua sendo lead (sql/349, DEC-610, travas 85, 163 e 171).
-- Dados inventados.
BEGIN;
-- Este aviso não vai mais ao Jean (DEC-626, teste 361): aqui ele volta a ir à fila, só para conferir o que ele diria e uma vez só.
CREATE OR REPLACE FUNCTION ml.aviso_so_informa(p_evento text, p_missao bigint, p_detalhe text) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT false';
\ir textos_publicados.psql
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false, ia_parada = false, numero_conferido_em = now();
DELETE FROM ml.numero_fora;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm', 'rxsync.crm_procurados', 'rxsync.ficha', 'rxsync.retomada', 'rxsync.estado', 'rxsync.textos_fixos', 'rxsync.retencao', 'rxsync.whatsapp_caiu', 'rxsync.conhecimento');
UPDATE ml.crm_estado SET contrato_novo = true, recusados = '{}', mostrado_em = now(), avisado_em = NULL WHERE id;
SELECT ml.missao_permanente('rxsync');
UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}', estado = 'em_andamento' WHERE id = ml.missao_permanente('rxsync');
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT encode(sha256(convert_to('crm349-' || p, 'UTF8')), 'hex') $$;
-- O p é a pessoa (o telefone); o p_cli, a clínica, quando não é a mesma.
CREATE FUNCTION pg_temp.evento(p_tipo text, p text, p_dados jsonb DEFAULT '{}', p_cli text DEFAULT NULL) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v uuid := gen_random_uuid(); r jsonb;
BEGIN
  r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', v, 'tipo', p_tipo, 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-349' || COALESCE(p_cli, p),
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
  r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', p_tipo, 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-349' || p,
    'pessoa', '{"nome": "Pessoa Inventada"}'::jsonb, 'origem', '{"canal": "cliente"}'::jsonb, 'dados', '{"em_teste": true}'::jsonb), 600, NULL);
  ASSERT (r->>'codigo')::int IN (200, 202), 'o aviso sem telefone foi recusado: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
END $$;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.como_chegou');
UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.textos_fixos';
-- O modelo como a RXSync publica no conhecimento dela, com o sim do Jean.
CREATE FUNCTION pg_temp.publica(p_aprovado text, p_texto text DEFAULT 'Oi {{primeiro_nome}}, bom dia, tudo bem? Aqui é a Maria, da RXSync / Vi que você testou a RXSync e preferiu encerrar a conta, sem problema nenhum / Se puder me contar, o que faltou pra você? Ajuda muito a gente a melhorar') RETURNS void LANGUAGE sql AS $$
  UPDATE ml.conhecimento SET arquivo = E'# Conhecimento inventado\n\n## Os modelos de mensagem\n\n### conta-apagada-no-teste\n- risco: médio\n- aprovado: ' || p_aprovado || E'\n- texto: ' || p_texto || E'\n\n### outro\n- aprovado: sim\n- texto: outro\n\n## Fim\n' WHERE marca = 'rxsync' AND atual $$;
SELECT pg_temp.publica('sim');
CREATE OR REPLACE FUNCTION ml.dentro_da_janela(p_janela jsonb, p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
-- A conta apagada, com o aviso ao Jean que a rodada devolve.
CREATE FUNCTION pg_temp.apaga(p text, p_cli text DEFAULT NULL, p_ha interval DEFAULT '0', p_tel boolean DEFAULT true, p_mais jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE r jsonb; v_corpo jsonb; v_diz boolean; v bigint := COALESCE((SELECT max(id) FROM ml.falhas_a_avisar), 0);
BEGIN
  v_corpo := jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', 'cliente.cancelamento', 'ocorrido_em', to_char((now() - p_ha) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-349' || COALESCE(p_cli, p),
    'pessoa', CASE WHEN p_tel THEN jsonb_build_object('nome', 'Paula Inventada', 'telefone', '55119342734' || p) ELSE '{"nome": null, "telefone": null}' END, 'empresa', jsonb_build_object('nome', CASE WHEN p_tel THEN 'Clínica Exemplo' END), 'origem', '{"canal": "cliente"}'::jsonb, 'consentimento', '{"whatsapp": true, "texto_versao": "termos-x"}'::jsonb, 'dados', '{"motivo_escolhido": null, "em_teste": true}'::jsonb || p_mais);
  r := ml.api_receber_evento_da_marca('rxsync', v_corpo, 600, CASE WHEN p_tel THEN pg_temp.h(p) END);
  ASSERT (r->>'codigo')::int IN (200, 202), 'o evento foi recusado: ' || r::text;
  -- Desde a DEC-626 este aviso não vai ao Jean, e a resposta diz isso, também a repetida; o que a chegada decidiu fica no banco.
  ASSERT (r->'corpo'->>'jean_avisado')::boolean IS FALSE, 'prometeu um aviso que não sai: ' || r::text;
  v_diz := (SELECT COALESCE(x.jean_avisado, false) FROM ml.api_eventos x WHERE x.evento_id = (v_corpo->>'evento_id')::uuid);
  ASSERT (ml.api_receber_evento_da_marca('rxsync', v_corpo, 600, CASE WHEN p_tel THEN pg_temp.h(p) END)->'corpo'->>'jean_avisado')::boolean IS FALSE, 'o repetido diz outra coisa';
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (ml.api_receber_evento_da_marca('rxsync', v_corpo, 600, CASE WHEN p_tel THEN pg_temp.h(p) END)->'corpo'->>'jean_avisado')::boolean IS FALSE, 'o repetido, depois, diz outra coisa';
  ASSERT v_diz = EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.id > v AND x.evento = 'conta_apagada'), 'disse ' || v_diz || ' e fez o contrário';
  -- O aviso fica gravado na fila do envio confirmado, uma vez.
  ASSERT (SELECT count(*) <= 1 FROM ml.falhas_a_avisar x WHERE x.id > v AND x.evento = 'conta_apagada'), 'dois avisos';
  RETURN (SELECT x.detalhe::jsonb FROM ml.falhas_a_avisar x WHERE x.id > v AND x.evento = 'conta_apagada');
END $$;
-- O 61: o que ele põe na fila para a pessoa, e se chama a IA.
CREATE FUNCTION pg_temp.vez(p text) RETURNS integer LANGUAGE plpgsql AS $$
BEGIN
  -- A RXSync responde que a conta foi encerrada.
  PERFORM ml.retomadas_a_fazer(20); UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = 'encerrada' WHERE contato_id = pg_temp.k(p);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(20) x WHERE x.contato_id = pg_temp.k(p)), 'chamou a IA, ou avisou o Jean de novo: ' || p;
  RETURN (SELECT count(*) FROM ml.mensagens m WHERE m.contato_id = pg_temp.k(p) AND m.direcao = 'saida' AND m.iniciativa = 'retomada' AND m.estado = 'na_fila');
END $$;
CREATE FUNCTION pg_temp.cadastro(p text, p_aceita boolean DEFAULT true) RETURNS bigint LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.evento('ficha.concluida', p);
  UPDATE ml.contatos SET nome = 'Paula Inventada', estado = 'a_contatar' WHERE id = pg_temp.k(p);
  UPDATE ml.origens_do_contato SET em = now() - interval '3 hours', consentimento = p_aceita, utm = 'instagram cpc' WHERE contato_id = pg_temp.k(p);
  RETURN pg_temp.k(p);
END $$;
UPDATE ml.estado_geral SET conta_apagada_desde = now() - interval '1 day';
DO $t$
DECLARE k bigint; r bigint; d jsonb; a record; c jsonb; m bigint; v_txt text;
BEGIN
  -- 1. O aviso ao Jean, na hora, e a pergunta, uma vez só, com o texto fixo.
  k := pg_temp.cadastro('01'); d := pg_temp.apaga('01');
  ASSERT d->>'nome' = 'Paula Inventada' AND d->>'empresa' = 'Clínica Exemplo' AND d->>'final' = '3401' AND d->>'origem' = 'Instagram' AND (d->>'minutos')::int BETWEEN 179 AND 181 AND d->>'ate_onde' = 'cadastro' AND (d->>'pergunta')::boolean AND NOT d ? 'porque', 'o aviso: ' || COALESCE(d::text, 'nenhum');
  ASSERT ml.conta_apagada_em_palavras(k) LIKE 'apagou a conta no teste em __/__; continua sendo lead; a pergunta do motivo sai sozinha%', 'a leitura antes: ' || COALESCE(ml.conta_apagada_em_palavras(k), 'nada');
  -- A RXSync põe quem apagou a conta em Perdidos: não segura a pergunta.
  UPDATE ml.crm_pessoas SET etapa_codigo = 'perdido', estado = 'registrada', lead = 'LEAD-349001' WHERE numero_hmac = pg_temp.h('01');
  IF NOT FOUND THEN INSERT INTO ml.crm_pessoas (numero_hmac, contato_id, quem, estado, lead, versao, dono, etapa_codigo) VALUES (pg_temp.h('01'), k, 'veio', 'registrada', 'LEAD-349001', 1, 'maria', 'perdido'); END IF;
  ASSERT pg_temp.vez('01') = 3, 'a pergunta não entrou na fila';
  SELECT string_agg(x.texto, ' / ' ORDER BY x.id), min(x.id) INTO v_txt, m FROM ml.mensagens x WHERE x.contato_id = k AND x.iniciativa = 'retomada' AND x.estado = 'na_fila';
  ASSERT ml.saudacao_da_hora(v_txt, '2026-12-28 09:00-03') = 'Oi Paula, bom dia, tudo bem? Aqui é a Maria, da RXSync / Vi que você testou a RXSync e preferiu encerrar a conta, sem problema nenhum / Se puder me contar, o que faltou pra você? Ajuda muito a gente a melhorar', 'o texto: ' || v_txt;
  ASSERT ml.texto_da_conta_apagada('Paula Inventada', NULL, '2026-12-28 14:00-03') LIKE 'Oi Paula, boa tarde, tudo bem?%' AND ml.texto_da_conta_apagada('Clínica Exemplo', NULL, '2026-12-28 09:00-03') LIKE 'Oi, bom dia, tudo bem?%', 'a saudação ou o nome';
  -- O 22 a manda como está: nenhuma conferência a segura nem muda.
  ASSERT ml.conferir_situacao(m) IN ('ok', 'esperar') AND EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = m AND f.acao = 'enviar' AND ml.saudacao_da_hora(f.texto, '2026-12-28 09:00-03') = 'Oi Paula, bom dia, tudo bem? Aqui é a Maria, da RXSync'), 'o 22 segurou: ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.mensagens WHERE id = m);
  ASSERT ml.reservar_envio(m), 'a reserva segurou: ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.mensagens WHERE id = m);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
  ASSERT ml.conta_apagada_em_palavras(k) LIKE '%a pergunta do motivo já saiu em __/__, não repetir', 'a leitura depois: ' || ml.conta_apagada_em_palavras(k);
  ASSERT pg_temp.vez('01') = 0, 'perguntou duas vezes';
  -- Sem o texto aprovado, ou com um marcador sobrando: nada sai, a vez espera, e ela sai quando ele chega.
  PERFORM pg_temp.publica('não'); k := pg_temp.cadastro('02'); d := pg_temp.apaga('02');
  ASSERT d->>'porque' = 'sem_texto' AND NOT (d->>'pergunta')::boolean AND pg_temp.vez('02') = 0 AND ml.conta_apagada_em_palavras(k) LIKE '%espera o texto aprovado da RXSync', 'sem o texto aprovado: ' || d::text;
  PERFORM pg_temp.publica('sim', 'Oi {{outro}}'); ASSERT ml.texto_da_conta_apagada('Paula', NULL, now()) IS NULL AND pg_temp.vez('02') = 0, 'saiu com marcador';
  PERFORM pg_temp.publica('sim'); ASSERT pg_temp.vez('02') = 3, 'o texto chegou, e a pergunta não saiu';
  k := pg_temp.k('01');
  -- Meses depois, com outra conta apagada: só o aviso.
  UPDATE ml.retomadas SET evento_em = evento_em - interval '4 months', acabou_em = acabou_em - interval '4 months', ultima_vez_em = ultima_vez_em - interval '4 months' WHERE contato_id = k;
  d := pg_temp.apaga('01'); ASSERT d->>'porque' = 'ja_perguntou' AND NOT (d->>'pergunta')::boolean AND pg_temp.vez('01') = 0, 'perguntou de novo: ' || d::text;

  -- 2. Quem não recebe a pergunta: o Jean é avisado, com o porquê.
  FOR a IN SELECT * FROM (VALUES ('11', 'sem_aceite'), ('12', 'saiu'), ('13', 'saiu'), ('14', 'com_o_jean'), ('15', 'com_o_jean'), ('16', 'numero_da_assistente'), ('17', 'com_o_jean')) v(p, porque) LOOP
    k := pg_temp.cadastro(a.p, a.p <> '11');
    CASE a.p WHEN '11' THEN NULL; WHEN '12' THEN UPDATE ml.contatos SET estado = 'saiu' WHERE id = k;
      WHEN '13' THEN INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (pg_temp.h('13'), '0013');
      WHEN '14' THEN UPDATE ml.contatos SET segurada_em = now() WHERE id = k; WHEN '15' THEN UPDATE ml.contatos SET pausado_em = now() WHERE id = k;
      WHEN '16' THEN PERFORM pg_temp.sem_telefone('whatsapp.caiu', '16'); ASSERT ml.numero_e_da_assistente(pg_temp.h('16')), 'o teste não montou a assistente';
      -- Pediu para apagar os dados: a escalada de LGPD espera o Jean.
      ELSE PERFORM ml.escalar_pedido_de_dados(k, NULL); END CASE;
    d := pg_temp.apaga(a.p, NULL, '0', a.p <> '16'); ASSERT d->>'porque' = a.porque AND NOT (d->>'pergunta')::boolean, a.p || ' ' || a.porque || ': ' || COALESCE(d::text, 'sem aviso');
    ASSERT a.p = '16' OR ml.conta_apagada_em_palavras(k) LIKE '%a pergunta do motivo não saiu', 'a leitura diz que a pergunta sai: ' || a.p;
    ASSERT pg_temp.vez(a.p) = 0, 'perguntou a quem não devia: ' || a.p;
  END LOOP;
  -- Esquecido: nada sobra para perguntar.
  k := pg_temp.cadastro('18'); PERFORM pg_temp.apaga('18'); PERFORM ml.api_esquecer_pessoa('rxsync', 'CLI-34918', pg_temp.h('18'));
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(20) x WHERE x.contato_id = k) AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila'), 'perguntou a quem foi esquecido';
  -- O que muda entre a conta apagada e a vez: o aceite, a conversa com o Jean e a conta nova.
  FOR a IN SELECT * FROM (VALUES ('21'), ('22'), ('23')) v(p) LOOP
    k := pg_temp.cadastro(a.p); d := pg_temp.apaga(a.p); ASSERT (d->>'pergunta')::boolean, 'não abriu ' || a.p;
    IF a.p = '21' THEN UPDATE ml.origens_do_contato SET consentimento = false WHERE contato_id = k; ELSIF a.p = '22' THEN UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
    ELSE UPDATE ml.retomadas SET evento_em = evento_em - interval '1 hour' WHERE contato_id = k AND detalhe ? 'em_teste'; PERFORM pg_temp.evento('ficha.concluida', '23', '{}', '83');
      ASSERT ml.conta_apagada_em_palavras(k) IS NULL, 'a conta nova ainda aparece como apagada'; END IF;
    PERFORM pg_temp.vez(a.p); ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila' AND texto LIKE '%encerrar a conta%'), 'perguntou mesmo assim: ' || a.p;
  END LOOP;

  -- 3. De antes da publicação, ou de mais de 2 dias: nem aviso, nem pergunta. Desligada a retenção, também não.
  k := pg_temp.cadastro('31'); UPDATE ml.estado_geral SET conta_apagada_desde = now() - interval '1 hour';
  ASSERT pg_temp.apaga('31', NULL, '2 hours') IS NULL AND pg_temp.vez('31') = 0 AND NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND detalhe ? 'em_teste'), 'o caso de antes da publicação disparou';
  UPDATE ml.estado_geral SET conta_apagada_desde = now() - interval '10 days'; ASSERT pg_temp.apaga('31', NULL, '3 days') IS NULL AND pg_temp.vez('31') = 0, 'o de 3 dias atrás disparou'; UPDATE ml.estado_geral SET conta_apagada_desde = now() - interval '1 hour';
  k := pg_temp.cadastro('32'); UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.retencao'; ASSERT pg_temp.apaga('32') IS NULL AND pg_temp.vez('32') = 0, 'saiu com a retenção desligada'; UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.retencao';
  UPDATE ml.estado_geral SET conta_apagada_desde = NULL; k := pg_temp.cadastro('33'); ASSERT pg_temp.apaga('33') IS NULL, 'sem a data da publicação, disparou'; UPDATE ml.estado_geral SET conta_apagada_desde = now() - interval '1 day';

  -- 4. Quem responde segue como lead, e os retornos voltam; o "não" não os devolve.
  r := pg_temp.volta('41'); PERFORM pg_temp.escreve('41', 'Faltou integrar com a minha agenda', 'respondeu');
  ASSERT (SELECT aberta AND NOT retornos_parados AND parados_pela_conta_em IS NULL AND retorno_em > now() FROM ml.relacoes WHERE id = r), 'a resposta não devolveu os retornos';
  r := pg_temp.volta('42'); PERFORM pg_temp.escreve('42', 'Não tenho interesse', 'sem_interesse'); ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = r), 'o não devolveu os retornos';
  r := pg_temp.volta('43'); INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (pg_temp.k('43'), pg_temp.h('43'), 'entrada', 'Mensagem ainda não lida', 'recebida');
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = pg_temp.k('43'); ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = r), 'a mudança do estado, sem resposta, devolveu os retornos';

  -- 5. O que o Projeto lê, e o aviso antes do recado.
  k := pg_temp.cadastro('51'); PERFORM pg_temp.apaga('51');
  ASSERT (SELECT x->>'conta_apagada' LIKE 'apagou a conta no teste em%' FROM jsonb_array_elements(ml.ler_estado()->'missoes') mi, jsonb_array_elements(mi->'contatos') x WHERE (x->>'contato_id')::bigint = k), 'a Ler estado não diz';
  INSERT INTO ml.leads_novos (marca, entrada, chave) VALUES ('rxsync', 'cadastro', ml.chave_do_lead('rxsync', pg_temp.h('51')));
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.ler_estado_resumo()->'leads_novos') x WHERE x->>'conta_apagada' LIKE 'apagou a conta no teste em%'), 'os leads novos não dizem';
  r := pg_temp.volta('52'); ASSERT (SELECT ml.relacao_no_resumo(x)->>'conta_apagada' LIKE 'apagou a conta no teste em%' FROM ml.relacoes x WHERE id = r), 'a lista da Ler CRM não diz';
  UPDATE ml.pessoas SET nome = 'Quiteria Exemplo' WHERE id = (SELECT pessoa_id FROM ml.relacoes WHERE id = r);
  ASSERT ml.ler_crm(NULL, 'Quiteria Exemplo')->'pessoa'->>'conta_apagada' LIKE 'apagou a conta no teste em%', 'a pessoa na Ler CRM não diz';
  c := jsonb_build_array(jsonb_build_object('contato_id', k));
  d := ml.criar_missao_ou_agendar('{"tipo_lote": "recado"}', c, 'Oi, aqui é a Maria (inventado)');
  ASSERT d->>'motivo' = 'conta_apagada' AND d->>'explicacao' LIKE '%apagou a conta no teste em%pedir de novo' AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k AND x.lote_id IS NOT NULL), 'o recado saiu sem o aviso: ' || d::text;
  d := ml.criar_missao_ou_agendar('{"tipo_lote": "recado"}', c, 'Oi, aqui é a Maria (inventado)'); ASSERT (d->>'ok')::boolean, 'pedido de novo, não saiu: ' || d::text;
  UPDATE ml.comandos SET quando = quando - interval '31 minutes' WHERE motivo = 'conta_apagada';
  ASSERT ml.guardar_ordem('criar_missao', jsonb_build_object('briefing', '{"tipo_lote": "recado"}'::jsonb, 'contatos', jsonb_build_array(jsonb_build_object('numero', '5511934273451'))), 'manda um oi')->>'motivo' = 'conta_apagada', 'o "pode" veio sem o aviso';
  ASSERT ml.guardar_ordem('criar_missao', jsonb_build_object('briefing', '{"tipo_lote": "recado"}'::jsonb, 'contatos', jsonb_build_array(jsonb_build_object('numero', '5511934273451'))), 'manda um oi')->>'motivo' IS DISTINCT FROM 'conta_apagada', 'pedido de novo, ainda recusa';
  -- O recado que o Jean marcou antes a quem apagou a conta sai na hora dele, sem o aviso e sem a pergunta, também com a pessoa em Perdidos na RXSync.
  FOR a IN SELECT * FROM (VALUES ('54', true), ('55', false)) v(p, antes) LOOP
    k := pg_temp.cadastro(a.p); UPDATE ml.contatos SET ativo = true WHERE id = k;
    IF a.antes THEN UPDATE ml.estado_geral SET conta_apagada_desde = now() + interval '1 hour'; END IF;
    INSERT INTO ml.recados_agendados (contato_id, texto, quando) VALUES (k, 'Oi, bom dia, aqui é a Maria, da RXSync (inventado)', now() - interval '1 minute');
    d := pg_temp.apaga(a.p); ASSERT CASE WHEN a.antes THEN d IS NULL ELSE d->>'porque' = 'com_o_jean' END, 'o caso ' || a.p || ': ' || COALESCE(d::text, 'nada');
    UPDATE ml.crm_pessoas SET etapa_codigo = 'perdido' WHERE numero_hmac = pg_temp.h(a.p);
    IF NOT FOUND THEN INSERT INTO ml.crm_pessoas (numero_hmac, contato_id, quem, estado, lead, versao, dono, etapa_codigo) VALUES (pg_temp.h(a.p), k, 'veio', 'registrada', 'LEAD-3490' || a.p, 1, 'maria', 'perdido'); END IF;
    ASSERT ml.crm_segura(k), 'o teste não pôs a pessoa em Perdidos';
    PERFORM ml.soltar_agendados();
    ASSERT (SELECT estado = 'na_fila' FROM ml.recados_agendados WHERE contato_id = k), 'o recado marcado não saiu: ' || (SELECT estado || ' ' || COALESCE(motivo, espera, '') FROM ml.recados_agendados WHERE contato_id = k);
    SELECT x.id INTO m FROM ml.mensagens x JOIN ml.recados_agendados g ON g.lote_id = x.lote_id WHERE g.contato_id = k AND x.parte_de IS NULL;
    ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(20, ARRAY['', '']) f WHERE f.mensagem_id = m AND f.acao = 'enviar') AND ml.reservar_envio(m), 'o recado marcado ficou preso na fila';
    ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k AND x.iniciativa = 'retomada' AND x.estado = 'na_fila'), 'a pergunta foi junto do recado';
    UPDATE ml.estado_geral SET conta_apagada_desde = now() - interval '1 day';
  END LOOP;
  -- Quem já escreveu depois, e quem nunca apagou: sem aviso.
  UPDATE ml.comandos SET quando = quando - interval '31 minutes' WHERE motivo = 'conta_apagada'; PERFORM pg_temp.escreve('41', 'Oi', 'respondeu'); k := pg_temp.cadastro('53');
  ASSERT ml.avisar_da_conta_apagada('{}', jsonb_build_array(jsonb_build_object('contato_id', pg_temp.k('41')), jsonb_build_object('contato_id', k))) IS NULL, 'avisou à toa';

  -- 6. A versão nova da RXSync (a DEC-504 de lá): o evento conta a saída, e o retrato diz a coluna e se é para perguntar.
  UPDATE ml.api_eventos SET recebido_em = recebido_em - interval '2 minutes';
  k := pg_temp.cadastro('61', false); d := pg_temp.apaga('61', NULL, '0', true, jsonb_build_object('saida', 'apagou_conta', 'chegou_ate', 'whatsapp', 'criou_em', to_char((now() - interval '5 days') AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS') || '-03:00',
    'origem_detalhe', 'instagram', 'aceitou_whatsapp', true, 'avisar_jean', true, 'pode_perguntar', true, 'campo_novo', 'x'));
  ASSERT (d->>'pergunta')::boolean AND d->>'ate_onde' = 'whatsapp' AND (d->>'minutos')::int BETWEEN 7199 AND 7201, 'o evento novo: ' || d::text;
  DELETE FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('61');
  INSERT INTO ml.crm_pessoas (numero_hmac, contato_id, quem, estado, lead, versao, dono) VALUES (pg_temp.h('61'), k, 'veio', 'registrada', 'LEAD-349061', 1, 'maria') RETURNING id INTO r;
  c := '{"lead": "LEAD-349061", "relacao": "lead", "etapa_codigo": "perdido", "quadro": "leads", "coluna": "saiu_teste", "dono": "maria", "saida": {"codigo": "apagou_conta", "ate_onde": "whatsapp", "perguntar": false}}';
  ASSERT ml.crm_guardar_retrato(r, c || '{"versao": 2}') = 'guardado' AND NOT ml.crm_segura(k) AND pg_temp.vez('61') = 0, 'perguntou sem a RXSync dizer';
  ASSERT ml.crm_guardar_retrato(r, c || '{"versao": 3, "acao": "voltar_a_falar", "acao_id": 7, "saida": {"codigo": "apagou_conta", "perguntar": true}}') = 'guardado' AND pg_temp.vez('61') = 3, 'a RXSync disse, e não perguntou';
  -- Respondeu: em Conversa, com a etapa ainda em perdido, a iniciativa dela anda; em Perdidos, em Clientes > Saíram (a versão de hoje) ou com o Jean, não.
  FOR a IN SELECT * FROM (VALUES ('leads', 'conversa', 'maria', false), ('leads', 'saiu_teste', 'maria', false), ('leads', 'perdido', 'maria', true), ('clientes', 'saiu', 'maria', true), (NULL, NULL, 'maria', true), ('leads', 'conversa', 'jean', true)) v(quadro, coluna, dono, segura) LOOP
    UPDATE ml.retomadas SET ultima_vez_em = now() - interval '2 days' WHERE contato_id = k AND detalhe ? 'em_teste';
    UPDATE ml.crm_pessoas SET quadro = a.quadro, coluna = a.coluna, dono = a.dono, etapa_codigo = 'perdido', acao_id = 9 WHERE id = r;
    ASSERT ml.crm_segura(k) = a.segura, 'o CRM: ' || a::text;
  END LOOP;
  k := pg_temp.cadastro('62'); d := pg_temp.apaga('62', NULL, '0', true, '{"aceitou_whatsapp": false}'); ASSERT d->>'porque' = 'sem_aceite', 'o não da RXSync: ' || d::text;
  k := pg_temp.cadastro('63'); d := pg_temp.apaga('63', NULL, '0', true, '{"aceitou_whatsapp": true, "pode_perguntar": false}'); ASSERT d->>'porque' = 'rxsync_nao' AND pg_temp.vez('63') = 0, 'a RXSync disse que não pode: ' || d::text;
  k := pg_temp.cadastro('64'); ASSERT pg_temp.apaga('64', NULL, '0', true, '{"avisar_jean": false}') IS NULL AND pg_temp.vez('64') = 0, 'avisou da clínica nossa';
  k := pg_temp.cadastro('65'); ASSERT pg_temp.apaga('65', NULL, '0', true, '{"saida": "teste_acabou"}') IS NULL AND pg_temp.vez('65') = 0, 'o teste que acabou virou conta apagada';
  -- 7. Quem nunca tinha conversado e responde à pergunta: a venda nasce, e o teste apagado não para os retornos dela.
  k := pg_temp.cadastro('66'); PERFORM pg_temp.apaga('66'); PERFORM pg_temp.escreve('66', 'Faltou a minha agenda, quero ver de novo', 'lead');
  UPDATE ml.crm_pessoas SET relacao = 'lead', teste_fim = current_date + 4 WHERE numero_hmac = pg_temp.h('66'); SELECT x.id INTO r FROM ml.relacoes x WHERE x.contato_id = k AND x.tipo = 'venda_rxsync';
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r; PERFORM ml.parar_pela_situacao(); ASSERT (SELECT aberta AND NOT retornos_parados FROM ml.relacoes WHERE id = r), 'a venda nova nasceu parada';

  -- 8. A pessoa com dois números: o que há num vale para o outro, e a pergunta sai uma vez só.
  UPDATE ml.api_eventos SET recebido_em = recebido_em - interval '2 minutes';
  FOR a IN SELECT * FROM (VALUES ('71', '81', 'segurada', 'com_o_jean'), ('72', '82', 'recado', 'com_o_jean'), ('73', '83', 'pausada', 'com_o_jean'), ('74', '84', 'escalada', 'com_o_jean'), ('75', '85', 'saiu', 'saiu'), ('76', '86', 'lista', 'saiu'),
      ('77', '87', 'enviada', 'ja_perguntou'), ('78', '88', 'na_fila', 'a_caminho'), ('79', '89', 'aberta', 'a_caminho'), ('90', '91', 'descartada', 'nao_saiu')) v(p, q, caso, porque) LOOP
    k := pg_temp.cadastro(a.p); m := pg_temp.cadastro(a.q); INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal) VALUES (pg_temp.h(a.p), 'Paula Inventada', 'pessoa', 'site', 'inventada', 'inventada') ON CONFLICT (numero_hmac) DO UPDATE SET nome = EXCLUDED.nome RETURNING id INTO r; UPDATE ml.contatos SET pessoa_id = r WHERE id IN (k, m);
    IF a.caso = 'segurada' THEN UPDATE ml.contatos SET segurada_em = now() WHERE id = m; ELSIF a.caso = 'recado' THEN INSERT INTO ml.recados_agendados (contato_id, texto, quando) VALUES (m, 'Recado inventado', now() + interval '1 day');
    ELSIF a.caso = 'pausada' THEN UPDATE ml.contatos SET pausado_em = now() WHERE id = m; ELSIF a.caso = 'escalada' THEN INSERT INTO ml.escaladas (contato_id, saida, tipo, estado) VALUES (m, 'escalar', 'lgpd', 'esperando');
    ELSIF a.caso = 'saiu' THEN UPDATE ml.contatos SET estado = 'saiu' WHERE id = m; ELSIF a.caso = 'lista' THEN INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (pg_temp.h(a.q), '0086');
    ELSE
      ASSERT (pg_temp.apaga(a.q)->>'pergunta')::boolean, 'a primeira não abriu: ' || a.caso;
      IF a.caso <> 'aberta' THEN ASSERT pg_temp.vez(a.q) = 3, 'a primeira não saiu: ' || a.caso; END IF;
      IF a.caso = 'enviada' THEN UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = m AND estado = 'na_fila'; ELSIF a.caso = 'descartada' THEN UPDATE ml.mensagens SET estado = 'descartada', motivo = 'teste' WHERE contato_id = m AND estado = 'na_fila'; END IF;
    END IF;
    d := pg_temp.apaga(a.p); ASSERT d->>'porque' = a.porque AND NOT (d->>'pergunta')::boolean, a.caso || ': ' || COALESCE(d::text, 'sem aviso');
    ASSERT pg_temp.vez(a.p) = 0, 'perguntou no outro número: ' || a.caso;
    IF a.caso = 'aberta' THEN ASSERT pg_temp.vez(a.q) = 3 AND pg_temp.vez(a.p) = 0, 'a vez aberta não saiu uma vez só'; END IF;
    UPDATE ml.api_eventos SET recebido_em = recebido_em - interval '2 minutes';
  END LOOP;
  -- O mesmo que muda depois de a vez abrir, no outro número.
  k := pg_temp.cadastro('92'); m := pg_temp.cadastro('93');
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal) VALUES (pg_temp.h('92'), 'Paula Inventada', 'pessoa', 'site', 'inventada', 'inventada') ON CONFLICT (numero_hmac) DO UPDATE SET nome = EXCLUDED.nome RETURNING id INTO r; UPDATE ml.contatos SET pessoa_id = r WHERE id IN (k, m);
  ASSERT (pg_temp.apaga('92')->>'pergunta')::boolean, 'a 92 não abriu'; UPDATE ml.contatos SET segurada_em = now() WHERE id = m; ASSERT pg_temp.vez('92') = 0, 'saiu com a conversa segurada no outro número';

  -- 9. O aviso só diz o que o banco sabe.
  k := pg_temp.cadastro('94'); DELETE FROM ml.origens_do_contato WHERE contato_id = k; d := pg_temp.apaga('94'); ASSERT d->>'porque' = 'sem_cadastro' AND NOT d ? 'minutos' AND NOT d ? 'ate_onde', 'sem cadastro: ' || d::text;
  -- Duas contas: a antiga de 4 meses e a nova de 20 minutos. O tempo e o ponto só com o que a RXSync diz.
  k := pg_temp.cadastro('95'); UPDATE ml.origens_do_contato SET em = now() - interval '4 months' WHERE contato_id = k; PERFORM pg_temp.evento('ficha.concluida', '95', '{}', '195'); UPDATE ml.origens_do_contato SET em = now() - interval '20 minutes', consentimento = true WHERE contato_id = k AND em = now();
  INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, whatsapp) VALUES (k, now(), now(), true) ON CONFLICT (contato_id) DO UPDATE SET whatsapp = true;
  d := pg_temp.apaga('95', '195'); ASSERT (d->>'pergunta')::boolean AND NOT d ? 'minutos' AND NOT d ? 'ate_onde', 'a conta de 20 minutos: ' || d::text;
  -- E a velha, apagada depois da nova: não há outra conta de pé, e a pergunta já está a caminho.
  d := pg_temp.apaga('95'); ASSERT d->>'porque' = 'a_caminho', 'a nova e depois a velha: ' || d::text;
  UPDATE ml.situacoes_rxsync SET whatsapp = NULL WHERE contato_id = k; ASSERT pg_temp.vez('95') = 3, 'a pergunta das duas contas não saiu'; UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
  d := pg_temp.apaga('95'); ASSERT d->>'porque' = 'ja_perguntou', 'as duas apagadas, com a pergunta enviada: ' || d::text;
  -- Com a conta nova de pé, a velha apagada diz que ela voltou.
  k := pg_temp.cadastro('96'); PERFORM pg_temp.evento('ficha.concluida', '96', '{}', '196'); UPDATE ml.origens_do_contato SET em = now() - interval '1 hour', consentimento = true WHERE contato_id = k AND em = now(); d := pg_temp.apaga('96'); ASSERT d->>'porque' = 'voltou', 'a conta nova está de pé: ' || d::text;
  UPDATE ml.api_eventos SET recebido_em = recebido_em - interval '2 minutes';
  -- O tempo da única conta conta do cadastro concluído, e não do começado.
  k := pg_temp.cadastro('97'); INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal, em) VALUES (k, 'rxsync', 'ficha.iniciada', true, 'inventada', now() - interval '9 days');
  d := pg_temp.apaga('97'); ASSERT (d->>'minutos')::int BETWEEN 179 AND 181, 'o tempo da conta: ' || d::text;

  -- 10. O "não" com outras palavras, ou a irritação, com a IA marcando só "respondeu": os retornos continuam parados. O que faltou, dito, devolve.
  FOR a IN SELECT * FROM (VALUES ('Não, obrigada', true), ('Não gostei', true), ('Que saco, não enche', true), ('nao', true), ('Me deixa em paz', true), ('Não consegui ligar a minha agenda', false), ('Faltou integrar com o meu sistema', false), ('Não achei onde mudar o horário', false),
      ('Não', true), ('não quero mais', true), ('Não quero nada, obrigado', true), ('não, me manda o link', false), ('não me mandaram o código do WhatsApp', false), ('minha agenda encheu e não tive tempo de testar', false),
      ('não quero perder a minha agenda atual, tem como trazer?', false), ('Não gostei só do valor, tem plano menor?', false), ('desisti porque não achei onde ligar a agenda', false), ('não vai dar hoje, pode ser amanhã?', false), ('Que saco essa agenda, vocês resolvem?', false)) v(texto, parado) LOOP
    r := pg_temp.volta('98'); PERFORM pg_temp.escreve('98', a.texto, 'respondeu');
    ASSERT (SELECT retornos_parados = a.parado FROM ml.relacoes WHERE id = r), a.texto || ': os retornos ' || CASE WHEN a.parado THEN 'voltaram' ELSE 'não voltaram' END;
    DELETE FROM ml.api_eventos; DELETE FROM ml.retomadas WHERE contato_id = pg_temp.k('98'); DELETE FROM ml.mensagens WHERE contato_id = pg_temp.k('98'); DELETE FROM ml.relacoes WHERE id = r; UPDATE ml.contatos SET estado = 'a_contatar', conta_apagada_ref = NULL WHERE id = pg_temp.k('98');
  END LOOP;
  -- 11. A retenção desligada entre a chegada e a rodada, e a falha no meio: o aviso prometido sai mesmo assim, uma vez.
  DELETE FROM ml.api_eventos; k := pg_temp.cadastro('48');
  d := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', 'cliente.cancelamento', 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-34948',
    'pessoa', jsonb_build_object('nome', 'Paula Inventada', 'telefone', '5511934273448'), 'dados', '{"em_teste": true}'::jsonb), 600, pg_temp.h('48')); ASSERT (d->'corpo'->>'jean_avisado')::boolean IS FALSE, 'prometeu';
  DELETE FROM ml.falhas_a_avisar WHERE evento = 'conta_apagada'; UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.retencao'; PERFORM ml.api_trabalhar_eventos(); UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.retencao';
  ASSERT (SELECT count(*) = 1 AND min(detalhe::jsonb->>'porque') = 'desligada' FROM ml.falhas_a_avisar WHERE evento = 'conta_apagada') AND pg_temp.vez('48') = 0, 'desligou no meio';
  -- Quem nunca tinha conversado: a venda nasce com o "não" e já nasce parada; se depois disser o que faltou, os retornos vêm.
  DELETE FROM ml.api_eventos; k := pg_temp.cadastro('99'); PERFORM pg_temp.apaga('99'); PERFORM pg_temp.escreve('99', 'Não gostei', 'respondeu'); SELECT x.id INTO r FROM ml.relacoes x WHERE x.contato_id = k AND x.tipo = 'venda_rxsync';
  ASSERT (SELECT aberta AND retornos_parados AND parados_pela_conta_em IS NOT NULL AND retorno_em IS NULL FROM ml.relacoes WHERE id = r), 'a venda nova nasceu com retorno depois do não';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), criada_em = now() - interval '1 hour' WHERE contato_id = k; UPDATE ml.relacoes SET parados_pela_conta_em = now() - interval '1 hour' WHERE id = r; UPDATE ml.mensagens SET estado = 'recebida', enviada_em = NULL WHERE contato_id = k AND direcao = 'entrada'; UPDATE ml.mensagens SET enviada_em = now() - interval '30 minutes' WHERE contato_id = k AND direcao = 'saida';
  PERFORM pg_temp.escreve('99', 'Faltou integrar com a minha agenda', 'respondeu'); ASSERT (SELECT NOT retornos_parados FROM ml.relacoes WHERE id = r), 'o que faltou, dito depois, não devolveu';
  CREATE OR REPLACE FUNCTION ml.conta_apagada_no_teste(e ml.api_eventos) RETURNS jsonb LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''falha inventada''; END';
  DELETE FROM ml.api_eventos; k := pg_temp.cadastro('49'); d := pg_temp.apaga('49'); ASSERT d->>'porque' = 'falhou' AND d->>'final' = '3449', 'a falha calou o aviso: ' || COALESCE(d::text, 'nenhum');
END $t$;
ROLLBACK;
