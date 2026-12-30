-- Teste: o mínimo de avisos ao Jean (sql/361, DEC-626; travas 76, 83, 155 e 167). O canal de cada alarme, a volta que só avisa se a queda foi avisada, o
-- que deixou de sair e o evento aviso.negocio, com a lista fechada e as 24 horas. Dados inventados.
BEGIN;
CREATE FUNCTION pg_temp.manda(p_id int, p_dados jsonb, p_marca text DEFAULT 'rxsync') RETURNS jsonb LANGUAGE sql AS $f$
  SELECT ml.api_receber_evento_da_marca(p_marca, jsonb_build_object('versao', 1, 'evento_id', '00000000-0000-4000-8000-' || lpad(p_id::text, 12, '0'), 'tipo', 'aviso.negocio',
    'ocorrido_em', '2026-12-30T12:00:00Z', 'dados', p_dados), 400, '');
$f$;
CREATE FUNCTION pg_temp.fila(p_evento text) RETURNS bigint LANGUAGE sql AS $f$ SELECT count(*) FROM ml.falhas_a_avisar WHERE evento = p_evento AND sem_aviso_em IS NULL $f$;
DO $t$
DECLARE r jsonb; d jsonb; x text; a text; i int;
BEGIN
  DELETE FROM ml.alarmes; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.registro_tecnico;
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;

  -- 1. O canal: nenhum evento em dois, e a lista de cada um.
  FOREACH x IN ARRAY ARRAY['numero_caiu', 'numero_fora', 'numero_voltou', 'fora_do_ar', 'banco_voltou', 'copia_com_problema', 'copia_em_dia'] LOOP
    ASSERT ml.canal_do_alarme(x, '') = 'email', x; END LOOP;
  FOREACH x IN ARRAY ARRAY['ia_parada', 'ia_reserva', 'teto_do_dia', 'teto_do_mes', 'chat_site_teto', 'falha_no_envio', 'envio_incerto', 'audio_sem_arquivo', 'mensagem_sem_numero', 'comandos_demais',
    'protecao_sem_aviso'] LOOP ASSERT ml.canal_do_alarme(x, '') = 'whatsapp', x; END LOOP;
  FOREACH x IN ARRAY ARRAY['agenda_sem_ler', 'textos_faltando', 'parecer_nao_saiu', 'acao_falhou', 'acao_voltou', 'troca_modelo', 'ia_claude_falhou'] LOOP
    ASSERT ml.canal_do_alarme(x, '') = 'registro', x; END LOOP;
  ASSERT ml.canal_do_alarme('falha', '21 - Conversas - Responder (Erro) no nó Decidir') = 'whatsapp' AND ml.canal_do_alarme('falha', '02 - Sistema - Limpeza (Erro) no nó Um') = 'registro'
    AND ml.canal_do_alarme('falha', '21 - Conversas - Responder (Erro e o banco não respondeu) no nó Decidir') = 'email', 'o canal da falha';

  -- 2. O técnico entra no registro, uma linha, e a volta fecha; nada na fila do Jean.
  FOR x, a IN SELECT * FROM (VALUES ('acao_falhou', 'acao_voltou'), ('agenda_sem_ler', 'agenda_voltou'), ('textos_faltando', 'textos_voltaram')) v LOOP
    ASSERT ml.por_na_fila(x, CASE WHEN x = 'acao_falhou' THEN 'backup' ELSE '3' END), x;
    ASSERT (SELECT count(*) = 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), x || ' fora do registro';
    ASSERT ml.por_na_fila(a, CASE WHEN a = 'acao_voltou' THEN 'backup' ELSE '' END), a;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), a || ' não fechou';
  END LOOP;
  ASSERT ml.por_na_fila('troca_modelo', 'troca 3 maria passou 9 de 9') AND ml.por_na_fila('carga_do_crm', '{"quem": "veio", "parada": true}'), 'passou pelo 30';
  ASSERT (SELECT count(*) = 2 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'a troca de modelo e a carga que não anda';
  PERFORM ml.por_na_fila('carga_do_crm', '{"quem": "veio", "foram": 3}'); ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE chave = 'carga_do_crm' AND resolvido_em IS NULL), 'a carga que terminou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar), 'o técnico foi ao Jean';

  -- 3. A volta só avisa se a queda começou a sair.
  PERFORM ml.por_na_fila('ia_parada', ''); PERFORM ml.por_na_fila('ia_destravou', '');
  ASSERT pg_temp.fila('ia_parada') = 0 AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar WHERE evento = 'ia_destravou'), 'a queda e a volta juntas avisaram';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.alarmes WHERE voltou_em IS NULL), 'o alarme ficou aberto';
  DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes;
  PERFORM ml.por_na_fila('ia_parada', ''); ASSERT (SELECT count(*) = 1 FROM ml.avisos_da_rodada()), 'a queda não saiu';
  PERFORM ml.por_na_fila('ia_destravou', ''); ASSERT pg_temp.fila('ia_destravou') = 1, 'a volta da queda avisada se calou';
  PERFORM ml.por_na_fila('numero_voltou', ''); ASSERT pg_temp.fila('numero_voltou') = 0, 'a volta sem queda avisou';

  -- 4. O que deixou de sair, e o que continua.
  FOREACH x IN ARRAY ARRAY['cobranca.atrasada', 'cliente.parou', 'onboarding.parado', 'teste.acabando', 'mini_teste.concluido'] LOOP
    ASSERT ml.aviso_so_informa('retomada', NULL, jsonb_build_object('gatilho', x)::text), x || ' saiu'; END LOOP;
  FOREACH x IN ARRAY ARRAY['cliente.cancelamento', 'whatsapp.caiu'] LOOP ASSERT NOT ml.aviso_so_informa('retomada', NULL, jsonb_build_object('gatilho', x)::text), x || ' se calou'; END LOOP;
  FOREACH x IN ARRAY ARRAY['carga_do_crm', 'conta_apagada', 'sem_receber'] LOOP ASSERT ml.aviso_so_informa(x, NULL, '{}'), x || ' saiu'; END LOOP;
  ASSERT ml.aviso_so_informa('fim_dos_retornos', NULL, '{"missao_encerrada": true}') AND NOT ml.aviso_so_informa('fim_dos_retornos', NULL, '{"preso": "contato_pausado"}'), 'o fim dos retornos';
  FOREACH x IN ARRAY ARRAY['quer_fechar', 'escaladas_esperando', 'missao_parada', 'parecer_pronto', 'lote_para_aprovar', 'lead_venceu', 'mesma_pessoa', 'arquivos_recebidos', 'protecao', 'aviso_negocio'] LOOP
    ASSERT NOT ml.aviso_so_informa(x, NULL, '{}'), x || ' se calou'; END LOOP;

  -- O mini teste fica anotado sem os dados e sem aviso, e não cala o cadastro da mesma pessoa; o cadastro cala o mini teste.
  DELETE FROM ml.leads_novos;
  ASSERT ml.anotar_lead_novo('rxsync', 'mini_teste', 'p361', 'Ana', '5500000000361', 'Clínica Inventada', 'site', 'Oi', true), 'o mini teste';
  ASSERT ml.leads_para_avisar() = '[]', 'o mini teste avisou'; ASSERT (SELECT nome IS NULL AND final IS NULL AND empresa IS NULL AND frase IS NULL FROM ml.leads_novos), 'o mini teste avisou ou guardou os dados';
  ASSERT ml.anotar_lead_novo('rxsync', 'cadastro', 'p361', 'Ana', '5500000000361', NULL, NULL, NULL, true), 'o cadastro não entrou'; ASSERT jsonb_array_length(ml.leads_para_avisar()) = 1, 'o cadastro depois do mini teste se calou';
  ASSERT NOT ml.anotar_lead_novo('rxsync', 'demonstracao', 'p361', 'Ana', '5500000000361', NULL, NULL, NULL, true), 'dois avisos da mesma pessoa';

  -- A ficha da AVX: a mensagem inteira e os campos vão no aviso, porque não há mais e-mail com ela; outra mensagem no mesmo dia avisa de novo, e a repetida sem mensagem, não.
  DELETE FROM ml.leads_novos;
  d := jsonb_build_object('ocorrido_em', now(), 'pessoa', '{"nome": "Bia", "telefone": "5500000000362"}'::jsonb, 'dados', jsonb_build_object('assunto', 'outro', 'mensagem', repeat('casa nova ', 250) || 'fim', 'campos', '{"area_m2": "120"}'::jsonb));
  ASSERT ml.anotar_lead_do_evento('avx', 'formulario.enviado', d, repeat('d', 64), true), 'a ficha'; ASSERT (SELECT frase LIKE '%fim area m2, 120' AND length(frase) > 2500 FROM ml.leads_novos), 'a mensagem foi cortada';
  ASSERT ml.anotar_lead_do_evento('avx', 'formulario.enviado', d || '{"dados": {"assunto": "outro", "mensagem": "mudei de ideia"}}', repeat('d', 64), true), 'a segunda mensagem se perdeu';
  ASSERT NOT ml.anotar_lead_do_evento('avx', 'formulario.enviado', d || '{"dados": {"assunto": "outro"}}', repeat('d', 64), true), 'a ficha sem mensagem repetiu';
  -- O telefone e o e-mail inteiros no aviso, com o "parar tudo" e com quem pediu para sair, e o porquê de ela não chamar; entregues, saem da fila.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.site', 'avx.tudo', 'avx.ficha');
  FOREACH x IN ARRAY ARRAY['parado', 'saiu', 'nao_responder', 'desligada', 'chama'] LOOP
    DELETE FROM ml.leads_novos; DELETE FROM ml.api_eventos; a := encode(sha256(convert_to('f361' || x, 'UTF8')), 'hex');
    UPDATE ml.estado_geral SET parado = (x = 'parado') WHERE id; UPDATE ml.touch_points SET ligado = (x <> 'desligada') WHERE nome = 'avx.ficha';
    IF x = 'saiu' THEN INSERT INTO ml.bloqueios (numero_hmac) VALUES (a); ELSIF x = 'nao_responder' THEN INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (a, '0361'); END IF;
    r := ml.site_avx_ficha(jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', 'formulario.enviado', 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'origem', '{"canal": "formulario"}'::jsonb,
      'pessoa', jsonb_build_object('nome', 'Bia', 'telefone', '5548934' || '000361', 'email', 'bia@exemplo.com'), 'consentimento', '{"base_legal": "pedido_do_titular"}'::jsonb, 'dados', '{"mensagem": "Quero a casa automatizada"}'::jsonb), 500, a);
    ASSERT (r->>'codigo')::int = 202, x || ': ' || r::text;
    IF x NOT IN ('parado', 'desligada') THEN ASSERT ml.leads_para_avisar() = '[]', x || ': avisou antes de saber se ela chama'; END IF;
    PERFORM ml.api_trabalhar_eventos(); r := ml.leads_para_avisar(); d := (r->0->>'detalhe')::jsonb;
    ASSERT d->>'telefone' = '5548934' || '000361' AND d->>'email' = 'bia@exemplo.com' AND d->>'frase' = 'Quero a casa automatizada', x || ', os dados: ' || r::text;
    ASSERT (d->>'ela_chama')::boolean = (x = 'chama') AND COALESCE(d->>'nao_chama', 'chama') = x, x || ', o que ela vai fazer: ' || r::text;
    PERFORM ml.leads_avisados(jsonb_build_array(r->0->'lead_id')); ASSERT (SELECT telefone IS NULL AND email IS NULL AND frase IS NULL FROM ml.leads_novos), x || ', os dados ficaram';
  END LOOP;
  UPDATE ml.estado_geral SET parado = false WHERE id; DELETE FROM ml.api_eventos; DELETE FROM ml.leads_novos;
  -- Passando de 10 na hora, as fichas seguintes vão juntas, cada uma inteira; em partes, se não couberem, e cada parte se confirma sozinha.
  PERFORM ml.anotar_lead_do_evento('avx', 'formulario.enviado', jsonb_build_object('ocorrido_em', now(), 'pessoa', jsonb_build_object('nome', 'Bia', 'telefone', '55489340003' || g), 'dados', '{"mensagem": "uma casa"}'::jsonb), encode(sha256(g::text::bytea), 'hex'), true) FROM generate_series(11, 24) g;
  r := ml.leads_para_avisar(); d := (r->10->>'detalhe')::jsonb; ASSERT jsonb_array_length(r) = 11 AND jsonb_array_length(d->'fichas') = 4 AND d->'fichas'->3->>'telefone' = '5548934' || '000324' AND d->'fichas'->3->>'frase' = 'uma casa', 'as fichas juntas: ' || r::text;
  PERFORM ml.leads_avisados(jsonb_build_array(r->10->'lead_id')); ASSERT (SELECT count(*) = 10 FROM ml.leads_novos WHERE avisado_em IS NULL AND telefone IS NOT NULL) AND (SELECT count(*) = 4 FROM ml.leads_novos WHERE avisado_em IS NOT NULL AND telefone IS NULL AND dados IS NULL), 'a confirmação do grupo';
  PERFORM ml.anotar_lead_do_evento('avx', 'formulario.enviado', jsonb_build_object('ocorrido_em', now(), 'pessoa', jsonb_build_object('nome', 'Bia', 'telefone', '55489340003' || g), 'dados', jsonb_build_object('mensagem', repeat('casa ', 800))), encode(sha256(g::text::bytea), 'hex'), true) FROM generate_series(31, 33) g;
  ASSERT ml.leads_para_avisar() = '[]', 'duas mensagens de fichas na mesma hora';
  UPDATE ml.leads_novos SET resumido_em = resumido_em - interval '61 minutes' WHERE resumido_em IS NOT NULL; r := ml.leads_para_avisar();
  ASSERT jsonb_array_length(r) = 3 AND (SELECT count(DISTINCT resumo_de) = 3 FROM ml.leads_novos WHERE avisado_em IS NULL AND resumo_de IS NOT NULL), 'as partes: ' || length(r::text);
  PERFORM ml.leads_avisados(jsonb_build_array(r->1->'lead_id')); ASSERT (SELECT count(*) = 2 FROM ml.leads_novos WHERE avisado_em IS NULL AND resumo_de IS NOT NULL AND telefone IS NOT NULL), 'uma parte confirmou a outra';
  -- A mesma ficha duas vezes na mesma hora é um aviso; uma hora depois, outro. O nome inteiro, a cidade e o assunto vão junto.
  DELETE FROM ml.leads_novos; d := jsonb_build_object('ocorrido_em', now(), 'pessoa', jsonb_build_object('nome', 'Bia Exemplo de Souza', 'telefone', '5548934' || '000361'), 'dados', '{"mensagem": "uma casa", "cidade": "Itajaí", "uf": "SC", "assunto": "outro"}'::jsonb);
  ASSERT ml.anotar_lead_do_evento('avx', 'formulario.enviado', d, repeat('d', 64), true) AND NOT ml.anotar_lead_do_evento('avx', 'formulario.enviado', d, repeat('d', 64), true), 'a ficha em dobro';
  ASSERT (SELECT count(*) = 1 AND min(dados->>'nome') = 'Bia Exemplo de Souza' AND min(dados->>'cidade') = 'Itajaí/SC' FROM ml.leads_novos), 'os dados da ficha';
  UPDATE ml.leads_novos SET recebido_em = now() - interval '61 minutes'; ASSERT ml.anotar_lead_do_evento('avx', 'formulario.enviado', d, repeat('d', 64), true), 'a mesma ficha uma hora depois se perdeu';
  -- As tentativas: 10 minutos, 30, 1 hora, depois de 3 em 3; na 14ª acaba, e o registro técnico conta.
  DELETE FROM ml.leads_novos; PERFORM ml.anotar_lead_do_evento('avx', 'formulario.enviado', d, repeat('d', 64), true);
  FOREACH i IN ARRAY ARRAY[0, 10, 30, 60, 180, 180, 180, 180, 180, 180, 180, 180, 180, 180] LOOP
    IF i > 0 THEN UPDATE ml.leads_novos SET reservado_em = now() - make_interval(mins => i - 1); ASSERT ml.leads_para_avisar() = '[]', 'cedo demais: ' || i; END IF;
    UPDATE ml.leads_novos SET reservado_em = now() - make_interval(mins => i + 1) WHERE reservado_em IS NOT NULL; ASSERT jsonb_array_length(ml.leads_para_avisar()) = 1, 'não tentou: ' || i;
  END LOOP;
  ASSERT (SELECT tentativas = 14 FROM ml.leads_novos), 'as tentativas'; UPDATE ml.leads_novos SET reservado_em = now() - interval '181 minutes';
  ASSERT ml.leads_para_avisar() = '[]', 'a 15ª'; ASSERT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE chave = 'ficha_sem_aviso' AND resolvido_em IS NULL AND vezes = 1 AND detalhe NOT LIKE '%Bia%'), 'a ficha sem aviso fora do registro';
  DELETE FROM ml.leads_novos;

  -- 5. O aviso.negocio: na chegada, uma vez, com os quatro campos; o de sempre do contrato.
  DELETE FROM ml.falhas_a_avisar;
  d := '{"aviso": "assistente_calada", "clinica": "CLI-361", "clinica_nome": "Clínica Inventada", "decidir": "Abra a clínica na Central e veja por que ela parou.", "outro": "ignorado"}';
  r := pg_temp.manda(1, d);
  ASSERT (r->>'codigo')::int = 202 AND (r->'corpo'->>'jean_avisado')::boolean, 'não entrou: ' || r::text;
  ASSERT (SELECT detalhe::jsonb = d - 'outro' FROM ml.falhas_a_avisar WHERE evento = 'aviso_negocio'), 'o detalhe da fila';
  ASSERT (SELECT estado = 'trabalhado' AND corpo IS NULL AND ref_externa IS NULL FROM ml.api_eventos WHERE tipo = 'aviso.negocio'), 'o evento guardou o texto';
  r := pg_temp.manda(1, d); ASSERT (r->>'codigo')::int = 200 AND (r->'corpo'->>'duplicado')::boolean AND (r->'corpo'->>'jean_avisado')::boolean, 'o reenvio: ' || r::text;
  ASSERT (pg_temp.manda(1, d || '{"decidir": "outro"}')->>'codigo')::int = 409, 'o mesmo id com outro texto';
  -- O mesmo aviso da mesma clínica, com outro id: não repete em 24 horas; outra clínica, outro aviso e o dia seguinte, sim.
  r := pg_temp.manda(2, d); ASSERT (r->>'codigo')::int = 202 AND (r->'corpo'->>'jean_avisado')::boolean, 'o repetido: ' || r::text; ASSERT pg_temp.fila('aviso_negocio') = 1, 'repetiu em 24 horas';
  -- A mesma clínica com outra causa avisa; o pedido urgente, sempre.
  PERFORM pg_temp.manda(12, d || '{"decidir": "Outra coisa parou."}'); ASSERT pg_temp.fila('aviso_negocio') = 2, 'outra causa se calou';
  PERFORM pg_temp.manda(12 + g, d || '{"aviso": "urgencia_nao_entregue"}') FROM generate_series(1, 2) g; ASSERT pg_temp.fila('aviso_negocio') = 4, 'o segundo pedido urgente se calou';
  DELETE FROM ml.falhas_a_avisar WHERE evento = 'aviso_negocio' AND (detalhe LIKE '%Outra coisa%' OR detalhe LIKE '%urgencia%');
  PERFORM pg_temp.manda(3, d || '{"clinica": "CLI-362"}'); PERFORM pg_temp.manda(4, d || '{"aviso": "cobranca_falhou"}'); ASSERT pg_temp.fila('aviso_negocio') = 3, 'outra clínica ou outro aviso se calou';
  UPDATE ml.avisos_do_negocio SET avisado_em = now() - interval '24 hours'; PERFORM pg_temp.manda(5, d); ASSERT pg_temp.fila('aviso_negocio') = 4, 'o dia seguinte se calou';
  -- Sem clínica, com os campos vazios ou sem eles.
  ASSERT (pg_temp.manda(6, '{"aviso": "ia_parada", "decidir": "Ponha crédito."}')->>'codigo')::int = 202 AND (pg_temp.manda(7, '{"aviso": "central_tentativa", "clinica": "", "clinica_nome": null, "decidir": "Foi você?"}')->>'codigo')::int = 202, 'sem clínica';
  -- Sem a clínica, cada problema avisa; e os três pedidos da clínica, com o ref_externa como a RXSync manda.
  DELETE FROM ml.falhas_a_avisar WHERE evento = 'aviso_negocio';
  PERFORM pg_temp.manda(20 + g, '{"aviso": "pagamento_sem_dono", "clinica": "", "clinica_nome": "", "decidir": "Veja no Asaas."}') FROM generate_series(1, 2) g; ASSERT pg_temp.fila('aviso_negocio') = 2, 'o segundo pagamento sem dono se calou';
  PERFORM pg_temp.manda(30 + g, '{"aviso": "cobranca_falhou", "clinica": "", "clinica_nome": "", "decidir": "Uma parte da cobrança falhou."}') FROM generate_series(1, 2) g; ASSERT pg_temp.fila('aviso_negocio') = 4, 'o segundo problema sem clínica se calou';
  DELETE FROM ml.falhas_a_avisar WHERE evento = 'aviso_negocio' AND detalhe LIKE '%cobranca_falhou%';
  FOREACH x IN ARRAY ARRAY['pedido_agenda', 'pedido_assinatura', 'teste_quer_pagar', 'central_tentativa'] LOOP
    r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', 'aviso.negocio', 'ocorrido_em', '2026-12-30T12:00:00-03:00',
      'ref_externa', CASE WHEN x = 'central_tentativa' THEN x ELSE 'CLI-361' END, 'dados', jsonb_build_object('aviso', x, 'clinica', CASE WHEN x = 'central_tentativa' THEN '' ELSE 'CLI-361' END, 'clinica_nome', '', 'decidir', CASE WHEN x = 'central_tentativa' THEN 'Foi você?' ELSE 'Fale com ela.' END)), 400, '');
    ASSERT (r->>'codigo')::int = 202, x || ': ' || r::text;
  END LOOP;
  ASSERT pg_temp.fila('aviso_negocio') = 5, 'os pedidos da clínica, ou a tentativa repetida: ' || pg_temp.fila('aviso_negocio');
  -- Fora da lista ou do formato: 400, com o campo, e nada na fila.
  FOR x, a IN SELECT * FROM (VALUES ('{"aviso": "outro", "decidir": "x"}', 'dados.aviso'), ('{"decidir": "x"}', 'dados.aviso'), ('{"aviso": "ia_parada"}', 'dados.decidir'), ('{"aviso": "ia_parada", "decidir": "  "}', 'dados.decidir'),
      ('{"aviso": "ia_parada", "decidir": "' || repeat('x', 201) || '"}', 'dados.decidir'), ('{"aviso": "ia_parada", "decidir": 3}', 'dados.decidir'), ('{"aviso": "ia_parada", "decidir": "x", "clinica": "a b"}', 'dados.clinica'),
      ('{"aviso": "ia_parada", "decidir": "x", "clinica_nome": {}}', 'dados.clinica_nome'), ('null', 'dados')) v LOOP
    r := pg_temp.manda(8, x::jsonb); ASSERT (r->>'codigo')::int = 400 AND r->'corpo'->>'campo' = a, x || ': ' || r::text;
  END LOOP;
  ASSERT pg_temp.fila('aviso_negocio') = 5 AND NOT EXISTS (SELECT 1 FROM ml.api_eventos WHERE evento_id = '00000000-0000-4000-8000-000000000008'), 'o recusado deixou rastro';
  -- A AVX não manda este tipo; a marca de teste só registra.
  ASSERT (pg_temp.manda(9, d, 'avx')->>'codigo')::int = 403 AND pg_temp.manda(10, d, 'teste') @> '{"codigo": 202, "corpo": {"jean_avisado": false}}', 'a marca'; ASSERT pg_temp.manda(10, d, 'teste') @> '{"codigo": 200, "corpo": {"jean_avisado": false}}', 'a marca de teste, repetida'; ASSERT pg_temp.fila('aviso_negocio') = 5, 'a marca de teste avisou o Jean';
  -- O telefone e o e-mail no texto não chegam ao aviso.
  PERFORM pg_temp.manda(11, '{"aviso": "contrato_novo", "clinica_nome": "Clínica pessoa@exemplo.com", "decidir": "Ligue 48 90000-0361."}');
  ASSERT (SELECT detalhe NOT LIKE '%exemplo.com%' AND detalhe NOT LIKE '%0361%' FROM ml.falhas_a_avisar WHERE evento = 'aviso_negocio' ORDER BY id DESC LIMIT 1), 'o texto não foi limpo';
  -- 6. A clínica que quer cancelar ou está sem o WhatsApp, e a quem ela não pode escrever: o Jean sabe, e o jean_avisado diz a verdade.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.conhecimento', 'rxsync.retencao', 'rxsync.whatsapp_caiu');
  DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.avisos_do_negocio; INSERT INTO ml.bloqueios (numero_hmac) VALUES (repeat('e', 64));
  FOREACH x IN ARRAY ARRAY['whatsapp.caiu', 'cliente.cancelamento'] LOOP FOREACH a IN ARRAY ARRAY['', 'e', 'f'] LOOP
    d := jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', x, 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-36' || length(a) || a, 'origem', '{"canal": "cliente"}'::jsonb,
      'empresa', '{"nome": "Clínica Inventada"}'::jsonb, 'pessoa', CASE WHEN a = '' THEN '{"telefone": null}'::jsonb ELSE ('{"nome": "Ana", "telefone": "55489340' || '00362"}')::jsonb END);
    r := ml.api_receber_evento_da_marca('rxsync', d, 500, repeat(a, 64));
    ASSERT (r->'corpo'->>'jean_avisado')::boolean = (a <> 'f'), x || ' ' || a || ': ' || r::text;
    ASSERT (SELECT count(*) = CASE WHEN a = 'f' THEN 0 ELSE 1 END FROM ml.falhas_a_avisar WHERE evento = 'aviso_negocio' AND detalhe::jsonb->>'clinica' = d->>'ref_externa' AND detalhe LIKE CASE x WHEN 'whatsapp.caiu' THEN '%whatsapp_caiu%' ELSE '%quer_cancelar%' END
      AND detalhe LIKE CASE a WHEN '' THEN '%não tenho o telefone%' ELSE '%pediu para eu não escrever%' END), x || ' ' || a || ', a fila';
    PERFORM ml.api_trabalhar_eventos(); r := ml.api_receber_evento_da_marca('rxsync', d, 500, repeat(a, 64));
    ASSERT (r->>'codigo')::int = 200 AND (r->'corpo'->>'jean_avisado')::boolean = (a <> 'f'), x || ' ' || a || ', o repetido: ' || r::text;
  END LOOP; END LOOP;
  ASSERT (SELECT count(*) = 4 FROM ml.falhas_a_avisar) AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = repeat('e', 64)), 'avisou duas vezes, ou escreveu a quem saiu';
  -- A queda, a volta e outra queda no mesmo dia: dois avisos, sem o telefone e com o de quem saiu; sem a volta, a segunda queda não repete.
  FOREACH a IN ARRAY ARRAY['', 'e'] LOOP DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.avisos_do_negocio;
    FOREACH x IN ARRAY ARRAY['whatsapp.caiu', 'whatsapp.caiu', 'whatsapp.voltou', 'whatsapp.caiu'] LOOP
      r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', x, 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-369', 'origem', '{"canal": "cliente"}'::jsonb,
        'empresa', '{"nome": "Clínica Inventada"}'::jsonb, 'pessoa', CASE WHEN a = '' THEN '{"telefone": null}'::jsonb ELSE ('{"nome": "Ana", "telefone": "55489340' || '00362"}')::jsonb END), 500, repeat(a, 64));
      ASSERT (r->>'codigo')::int = 202, x || ' ' || a || ': ' || r::text; PERFORM ml.api_trabalhar_eventos();
    END LOOP; ASSERT pg_temp.fila('aviso_negocio') = 2, 'queda, volta e queda ' || a || ': ' || pg_temp.fila('aviso_negocio');
  END LOOP;
  -- Desligada a função, nada foi avisado, e ela não diz que foi.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.whatsapp_caiu';
  r := ml.api_receber_evento_da_marca('rxsync', d || jsonb_build_object('evento_id', gen_random_uuid(), 'tipo', 'whatsapp.caiu', 'pessoa', '{}'::jsonb), 500, ''); ASSERT (r->'corpo'->>'jean_avisado')::boolean IS FALSE, 'desligada, prometeu: ' || r::text;
  -- Pelo WhatsApp, com o "parar tudo" também; com o número fora, por e-mail.
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT ml.rota_do_aviso('aviso_negocio', '{}') = '{"canal": "whatsapp", "nos_dois": false, "so_registro": false}'::jsonb AND ml.aviso_vai_agora('aviso_negocio', NULL), 'o canal do aviso';
  UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; ASSERT ml.rota_do_aviso('aviso_negocio', '{}')->>'canal' = 'email', 'o número fora';
END
$t$;
ROLLBACK;
