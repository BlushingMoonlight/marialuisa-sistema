-- Teste: quem conversou com ela e criou a conta também recebe os textos da conta sem o WhatsApp (sql/288; DEC-539; travas 97, 163 e
-- 165): só depois de 24 horas sem mensagem de nenhum dos lados, dentro do prazo e com a RXSync confirmando; o que segura e o que
-- para; e a trava 97 igual para todo o resto. Desligado, nada muda, e ligar não manda nada a quem já criou a conta. Dados inventados.
BEGIN;
\ir textos_publicados.psql
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
-- O fim de semana do caso 8, no calendário de verdade: de sexta à noite até a manhã de segunda, nenhum texto pode sair.
DO $t$
BEGIN
  ASSERT NOT ml.hora_do_texto_fixo('2027-03-05 20:00-03') AND NOT ml.hora_do_texto_fixo('2027-03-06 20:00-03') AND NOT ml.hora_do_texto_fixo('2027-03-07 20:00-03')
     AND NOT ml.hora_do_texto_fixo('2027-03-08 07:59-03') AND ml.hora_do_texto_fixo('2027-03-08 08:00-03'), 'o fim de semana';
END
$t$;
-- A janela padrão aberta o dia todo: o teste não pode depender da hora em que a CI roda.
CREATE OR REPLACE FUNCTION ml.janela_padrao() RETURNS jsonb LANGUAGE sql IMMUTABLE AS $j$ SELECT '{"dias":[1,2,3,4,5,6,7]}'::jsonb $j$;
CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT COALESCE(current_setting(''teste.fechado'', true), '''') <> ''sim''';
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$ SELECT encode(sha256(convert_to('conta288-' || p, 'UTF8')), 'hex') $f$;
CREATE SEQUENCE pg_temp.n288;
CREATE FUNCTION pg_temp.evento(p_tipo text, p text, p_dados jsonb DEFAULT '{}', p_ha interval DEFAULT '0') RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v jsonb; v_id text := '3b7e1c2a-9d1f-4c55-8c1e-' || lpad(nextval('pg_temp.n288')::text, 12, '0'); agora text := to_char((now() - p_ha) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
BEGIN
  v := ml.api_receber_evento(encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), jsonb_build_object('versao', 1, 'evento_id', v_id, 'tipo', p_tipo, 'ocorrido_em', agora, 'ref_externa', 'CLI-288-' || p,
    'pessoa', jsonb_build_object('nome', 'Ana Inventada', 'email', NULL, 'telefone', '5511934572' || lpad(ascii(p)::text, 3, '0')),
    'origem', jsonb_build_object('canal', CASE WHEN ml.caso_de_cliente(p_tipo) THEN 'cliente' ELSE 'ficha' END, 'pagina', '/teste'),
    'empresa', jsonb_build_object('nome', NULL), 'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora), 'dados', p_dados), 600, pg_temp.h(p));
  ASSERT (v->>'codigo')::int IN (200, 202), 'o evento não entrou: ' || v::text;
  PERFORM ml.api_trabalhar_eventos();
  RETURN (SELECT motivo FROM ml.api_eventos WHERE evento_id = v_id::uuid);
END
$f$;
-- Quem conversou com ela há 1 hora, na conversa da RXSync.
CREATE FUNCTION pg_temp.pessoa(p text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE k bigint;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio, negocio_interesse)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Ana Inventada', '5511934572' || lpad(ascii(p)::text, 3, '0'), pg_temp.h(p), 'site', 'Inventado', 'Inventada', 'lead', 'rxsync', 2, 'rxsync') RETURNING id INTO k;
  PERFORM pg_temp.fala(k, 'entrada', 'Queria testar', '65 minutes'); PERFORM pg_temp.fala(k, 'saida', 'É só criar a conta', '61 minutes');
  RETURN k;
END
$f$;
CREATE FUNCTION pg_temp.fala(k bigint, p_direcao text, p_texto text, p_ha interval DEFAULT '61 minutes') RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em)
  SELECT id, numero_hmac, p_direcao, p_texto, CASE p_direcao WHEN 'entrada' THEN 'recebida' ELSE 'enviada' END, now() - p_ha, CASE p_direcao WHEN 'saida' THEN now() - p_ha END FROM ml.contatos WHERE id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.passa(k bigint, p interval) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  UPDATE ml.mensagens SET criada_em = criada_em - p, enviada_em = enviada_em - p WHERE contato_id = k;
  UPDATE ml.retomadas SET evento_em = evento_em - p, comeca_em = comeca_em - p, texto_fixo_em = texto_fixo_em - p, criada_em = criada_em - p, texto_fixo_perguntado_em = texto_fixo_perguntado_em - p,
    detalhe = CASE WHEN detalhe ? 'base' THEN detalhe || jsonb_build_object('base', (detalhe->>'base')::timestamptz - p) ELSE detalhe END WHERE contato_id = k;
END
$f$;
-- O 93 e o 61 rodam; devolve se a RXSync foi perguntada pela pessoa.
CREATE FUNCTION pg_temp.pergunta(k bigint) RETURNS boolean LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM ml.textos_fixos_a_enfileirar(); PERFORM ml.retomadas_a_fazer(20); PERFORM ml.textos_fixos_a_enfileirar();
  RETURN EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND estado_rxsync = 'esperando' AND estado IN ('esperando', 'ativa'));
END
$f$;
-- A RXSync responde, e o texto sai; devolve o texto.
CREATE FUNCTION pg_temp.confirma(k bigint, p_conectado boolean) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v bigint; v_ref text; m ml.mensagens;
BEGIN
  SELECT id, texto_fixo_ref INTO v, v_ref FROM ml.retomadas WHERE contato_id = k AND estado_rxsync = 'esperando';
  PERFORM ml.estado_rxsync_resultado(v, 200, jsonb_build_object('tipo', 'clinica', 'ref', v_ref, 'relacao', 'lead', 'etapa_codigo', 'teste', 'teste_fim', '2099-01-01', 'whatsapp_conectado', p_conectado, 'cobranca', 'sem_cobranca', 'cancelamento_pedido', false));
  PERFORM ml.textos_fixos_a_enfileirar();
  SELECT * INTO m FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila';
  IF NOT FOUND THEN RETURN ''; END IF;
  ASSERT (ml.liberar_envio(m.id)->>'liberar')::boolean, 'o envio não saiu';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m.id;
  PERFORM ml.textos_fixos_a_enfileirar();
  RETURN m.texto;
END
$f$;
CREATE FUNCTION pg_temp.vez(k bigint) RETURNS text LANGUAGE sql AS $f$ SELECT COALESCE((SELECT texto_fixo || ' ' || estado || COALESCE(' ' || motivo, '') FROM ml.retomadas WHERE contato_id = k AND texto_fixo IS NOT NULL ORDER BY id DESC LIMIT 1), '') $f$;
DO $t$
DECLARE k bigint; m bigint; x text; v_msg bigint;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.conhecimento', 'rxsync.estado', 'rxsync.ficha', 'rxsync.mini_teste', 'rxsync.retomada', 'rxsync.onboarding', 'rxsync.chat');
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = ml.missao_permanente('rxsync');

  -- 1. Desligado, a trava 97 é a de antes; ligar não abre nada para quem já criou a conta.
  k := pg_temp.pessoa('a');
  ASSERT pg_temp.evento('ficha.concluida', 'a') = 'ja_em_conversa' AND NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k), 'desligado, abriu';
  UPDATE ml.touch_points SET ligado = true, mudado_em = now() - interval '60 days' WHERE nome IN ('rxsync.textos_fixos', 'rxsync.retornos_fixos');
  PERFORM pg_temp.passa(k, '1 day');
  ASSERT NOT pg_temp.pergunta(k) AND NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k), 'ligar abriu para quem já tinha criado a conta';

  -- 2. O caso comum: conversou, criou a conta, avisou, e 24 horas depois da última mensagem recebe o texto, uma vez.
  k := pg_temp.pessoa('b');
  ASSERT pg_temp.evento('ficha.concluida', 'b') = 'ja_em_conversa' AND pg_temp.vez(k) = 'conta_sem_whatsapp esperando', 'a vez não abriu: ' || pg_temp.vez(k);
  PERFORM pg_temp.passa(k, '2 hours'); ASSERT NOT pg_temp.pergunta(k), 'no meio da conversa';
  PERFORM pg_temp.fala(k, 'entrada', 'Criei a conta', '10 minutes'); PERFORM pg_temp.fala(k, 'saida', 'Boa, me conta como foi', '5 minutes');
  ASSERT NOT pg_temp.pergunta(k) AND pg_temp.vez(k) = 'conta_sem_whatsapp ativa', 'a conversa antes do texto perdeu a vez: ' || pg_temp.vez(k);
  PERFORM pg_temp.passa(k, '23 hours'); ASSERT NOT pg_temp.pergunta(k), 'saiu antes de 24 horas da última mensagem dela';
  PERFORM pg_temp.passa(k, '1 hour'); ASSERT pg_temp.pergunta(k), 'depois de 24 horas, não perguntou à RXSync: ' || pg_temp.vez(k);
  ASSERT pg_temp.confirma(k, false) LIKE 'Oi Ana, %Sua conta tá pronta e falta conectar o WhatsApp da clínica.%', 'o texto da conta';
  ASSERT pg_temp.vez(k) = 'conta_3_dia ativa' AND (SELECT texto_fixo_em = now() + interval '3 days' FROM ml.retomadas WHERE contato_id = k AND texto_fixo = 'conta_3_dia'), 'o 3º dia não conta do 1º texto';
  -- O 3º dia também espera 24 horas da mensagem dela; depois do 1º texto, a palavra da pessoa é resposta, e para.
  PERFORM pg_temp.passa(k, '49 hours'); UPDATE ml.retomadas SET texto_fixo_em = now() WHERE contato_id = k AND estado = 'ativa';
  m := pg_temp.fala(k, 'saida', 'Um recado inventado', '3 hours'); ASSERT NOT pg_temp.pergunta(k), 'o 3º dia no meio da conversa';
  DELETE FROM ml.mensagens WHERE id = m; ASSERT pg_temp.pergunta(k), 'o 3º dia não perguntou';
  PERFORM pg_temp.fala(k, 'entrada', 'Quero sim', '25 hours');
  PERFORM pg_temp.pergunta(k); PERFORM ml.estados_a_consultar();
  ASSERT pg_temp.confirma(k, false) = '' AND pg_temp.vez(k) = 'conta_3_dia parada respondeu', 'a resposta não parou: ' || pg_temp.vez(k);
  ASSERT pg_temp.evento('ficha.concluida', 'b') IS NOT NULL AND (SELECT count(*) = 1 FROM ml.retomadas WHERE contato_id = k AND gatilho = 'ficha.concluida'), 'abriu duas vezes';

  -- 3. Conectou nesse tempo: nada. O prazo passou esperando: nada.
  k := pg_temp.pessoa('c'); PERFORM pg_temp.evento('ficha.concluida', 'c'); PERFORM pg_temp.passa(k, '25 hours');
  ASSERT pg_temp.pergunta(k) AND pg_temp.confirma(k, true) = '' AND pg_temp.vez(k) = 'conta_sem_whatsapp parada resolvido', 'quem conectou recebeu';
  k := pg_temp.pessoa('d'); PERFORM pg_temp.evento('ficha.concluida', 'd'); PERFORM pg_temp.passa(k, '119 hours'); PERFORM pg_temp.fala(k, 'entrada', 'Ainda vou ver', '1 hour'); PERFORM pg_temp.pergunta(k);
  PERFORM pg_temp.passa(k, '24 hours'); ASSERT NOT pg_temp.pergunta(k) AND pg_temp.vez(k) ~ '^conta_sem_whatsapp (fim|parada)', 'passou do prazo e seguiu: ' || pg_temp.vez(k);

  -- 4. O que segura: a conversa segurada, a pergunta ao Jean, a ajuda sem resposta, quem quer uma pessoa e a promessa.
  k := pg_temp.pessoa('e'); PERFORM pg_temp.evento('ficha.concluida', 'e'); PERFORM pg_temp.passa(k, '25 hours');
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k; ASSERT NOT pg_temp.pergunta(k), 'a conversa segurada'; UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
  UPDATE ml.contatos SET pausado_em = now() WHERE id = k; ASSERT NOT pg_temp.pergunta(k), 'a conversa pausada, com uma pessoa'; UPDATE ml.contatos SET pausado_em = NULL WHERE id = k;
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k; ASSERT NOT pg_temp.pergunta(k), 'quem precisa do Jean'; UPDATE ml.contatos SET estado = 'lead' WHERE id = k;
  SELECT id INTO v_msg FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida';
  INSERT INTO ml.ajudas_avisadas (contato_id, passo, sinal, mensagem_id) VALUES (k, 'whatsapp', 'travou', v_msg); ASSERT NOT pg_temp.pergunta(k), 'a ajuda sem resposta';
  UPDATE ml.ajudas_avisadas SET sinal = 'quer_pessoa', mensagem_id = v_msg - 1 WHERE contato_id = k; ASSERT NOT pg_temp.pergunta(k), 'quem quer uma pessoa, só com a resposta da Maria';
  DELETE FROM ml.ajudas_avisadas WHERE contato_id = k;
  INSERT INTO ml.promessas (contato_id, tipo, prometido, prometida_em, prazo_em) VALUES (k, 'retorno', 'Vou ver com a equipe', now(), now()); ASSERT NOT pg_temp.pergunta(k), 'a promessa aberta';
  UPDATE ml.promessas SET fechada_em = now(), fechada_por = 'jean' WHERE contato_id = k;
  INSERT INTO ml.ajudas_avisadas (contato_id, passo, sinal, mensagem_id) VALUES (k, 'whatsapp', 'travou', v_msg - 1);
  ASSERT pg_temp.pergunta(k), 'com tudo resolvido, não seguiu: ' || pg_temp.vez(k);
  -- O que para: o não, a data combinada e o número da assistente.
  FOREACH x IN ARRAY ARRAY['f', 'g', 'h'] LOOP
    k := pg_temp.pessoa(x); PERFORM pg_temp.evento('ficha.concluida', x); PERFORM pg_temp.passa(k, '25 hours');
    IF x = 'f' THEN UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k;
    ELSIF x = 'g' THEN
      INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, volta_em) SELECT pessoa_id, 'venda_rxsync', 'lead', k, current_date + 5 FROM ml.contatos WHERE id = k
      ON CONFLICT (pessoa_id, tipo) DO UPDATE SET volta_em = current_date + 5;
    ELSE UPDATE ml.contatos SET numero_da_assistente_em = now() WHERE id = k; END IF;
    ASSERT NOT pg_temp.pergunta(k) AND pg_temp.vez(k) ~ 'parada', 'não parou: ' || x || ' ' || pg_temp.vez(k);
  END LOOP;

  -- 5. Para todo o resto, a trava 97 é a mesma: as outras entradas, o evento de mais de 72 horas e a missão do Jean.
  k := pg_temp.pessoa('i');
  ASSERT pg_temp.evento('mini_teste.concluido', 'i') = 'ja_em_conversa' AND pg_temp.evento('ficha.iniciada', 'i') = 'ja_em_conversa' AND NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k), 'outra entrada abriu';
  PERFORM pg_temp.evento('ficha.concluida', 'i', '{}', '80 hours'); ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k), 'o evento atrasado abriu';
  k := pg_temp.pessoa('j');
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, '{"dias":[1,2,3,4,5,6,7]}', 1, false) RETURNING id INTO m;
  UPDATE ml.contatos SET missao_id = m WHERE id = k;
  ASSERT pg_temp.evento('ficha.concluida', 'j') = 'ja_em_conversa' AND NOT EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos c ON c.id = r.contato_id WHERE c.numero_hmac = pg_temp.h('j')), 'a missão do Jean abriu';

  -- 6. O aviso da RXSync de que falta conectar também espera a conversa; o das outras etapas, não abre, como antes.
  k := pg_temp.pessoa('k'); PERFORM pg_temp.fala(k, 'entrada', 'Já criei', '1 minute');
  PERFORM pg_temp.evento('onboarding.parado', 'k', '{"etapa":"Aguardando dados","dias_parado":3}', '10 minutes'); ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k), 'outra etapa abriu';
  PERFORM pg_temp.evento('onboarding.parado', 'k', '{"etapa":"conectar_whatsapp"}', '10 minutes'); ASSERT pg_temp.vez(k) ~ '^conta_sem_whatsapp (esperando|ativa)', 'o aviso de conectar não abriu: ' || pg_temp.vez(k);
  ASSERT NOT pg_temp.pergunta(k), 'o aviso de conectar no meio da conversa'; PERFORM pg_temp.passa(k, '25 hours');
  ASSERT pg_temp.pergunta(k) AND pg_temp.confirma(k, false) LIKE '%Sua conta tá pronta%', 'o aviso de conectar, depois do silêncio';

  -- 7. A dúvida no chat do site é respondida primeiro, e a vez da conta volta depois dela.
  k := pg_temp.pessoa('l'); PERFORM pg_temp.evento('ficha.concluida', 'l');
  ASSERT pg_temp.evento('chat.iniciado', 'l', '{"duvida":"Como conecto?"}') = 'chat_aberto', 'o chat não abriu';
  PERFORM ml.textos_fixos_a_enfileirar(); ASSERT (SELECT estado IN ('esperando', 'ativa') FROM ml.retomadas WHERE contato_id = k AND gatilho = 'chat.iniciado') AND pg_temp.vez(k) = 'conta_sem_whatsapp parada respondeu', 'a vez da conta passou na frente do chat';
  UPDATE ml.retomadas SET estado = 'fim', motivo = 'tres_contatos', passo = 1, acabou_em = now() WHERE contato_id = k AND gatilho = 'chat.iniciado';
  PERFORM ml.textos_fixos_a_enfileirar(); ASSERT pg_temp.vez(k) = 'conta_sem_whatsapp ativa', 'a vez da conta não voltou';

  -- 8. A conta criada na sexta às 19h e a última mensagem às 20h: passa o fim de semana, e o texto sai na segunda às 8h, 61 horas depois
  -- do cadastro. Os seguintes contam da segunda: quinta e a outra segunda, um de cada vez.
  k := pg_temp.pessoa('m'); PERFORM pg_temp.evento('ficha.concluida', 'm'); PERFORM pg_temp.passa(k, '1 hour'); PERFORM pg_temp.fala(k, 'entrada', 'Criei, amanhã eu mexo', '0');
  PERFORM set_config('teste.fechado', 'sim', true);
  FOREACH x IN ARRAY ARRAY['24 hours', '24 hours', '11 hours'] LOOP
    PERFORM pg_temp.passa(k, x::interval);
    ASSERT NOT pg_temp.pergunta(k) AND pg_temp.vez(k) !~ 'prazo', 'no fim de semana, saiu ou perdeu a vez: ' || pg_temp.vez(k);
  END LOOP;
  PERFORM set_config('teste.fechado', '', true); PERFORM pg_temp.passa(k, '1 hour');
  ASSERT pg_temp.pergunta(k) AND pg_temp.confirma(k, false) LIKE '%Sua conta tá pronta%', 'não saiu na segunda: ' || pg_temp.vez(k);
  PERFORM pg_temp.passa(k, '71 hours'); ASSERT NOT pg_temp.pergunta(k), 'o 3º dia antes da hora';
  PERFORM pg_temp.passa(k, '1 hour'); ASSERT pg_temp.pergunta(k) AND pg_temp.confirma(k, false) LIKE '%fotos das páginas%', 'o 3º dia';
  ASSERT (SELECT texto_fixo_em = now() + interval '4 days' FROM ml.retomadas WHERE contato_id = k AND texto_fixo = 'conta_7_dia'), 'o 7º dia não conta do 1º texto';
  PERFORM pg_temp.passa(k, '95 hours'); ASSERT NOT pg_temp.pergunta(k), 'o 7º dia antes da hora';
  PERFORM pg_temp.passa(k, '1 hour'); ASSERT pg_temp.pergunta(k) AND pg_temp.confirma(k, false) LIKE '%Se não for a hora%', 'o 7º dia';

  -- 9. Desligar para tudo.
  k := (SELECT id FROM ml.contatos WHERE numero_hmac = pg_temp.h('l'));
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.textos_fixos'; PERFORM ml.textos_fixos_a_enfileirar(); PERFORM pg_temp.passa(k, '25 hours');
  ASSERT NOT pg_temp.pergunta(k) AND pg_temp.vez(k) = 'conta_sem_whatsapp parada desligada', 'desligado, seguiu: ' || pg_temp.vez(k);
END
$t$;
ROLLBACK;
