-- Teste: a falha que pode ter deixado alguém para trás tem uma linha por nó, com o alarme dela; e o texto aprovado que já está na fila
-- não sai se alguém escreveu depois de ele entrar (sql/289; DEC-540; travas 125, 158, 163 e 165). Dados inventados.
BEGIN;
\ir textos_publicados.psql
DO $t$
DECLARE w text := '98 - API - Chat do site da AVX'; e text := 'NodeOperationError'; ia text := '98 - API - Chat do site da AVX (NodeOperationError) no nó Parar com alerta (IA)';
  ct text := '98 - API - Chat do site da AVX (NodeOperationError) no nó Parar com alerta (contato)'; x text;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  DELETE FROM ml.falhas; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; DELETE FROM ml.registro_tecnico; DELETE FROM ml.comandos;
  -- 1. O contato perdido com a falha da IA já aberta é uma falha nova, com o alarme dela; repetida, não.
  ASSERT (ml.registrar_falha(w, 'Parar com alerta (IA)', e)->>'nova')::boolean AND NOT (ml.registrar_falha(w, 'Parar com alerta (IA)', e)->>'nova')::boolean, 'a da IA';
  ASSERT (ml.registrar_falha(w, 'Parar com alerta (contato)', e)->>'nova')::boolean, 'o contato perdido ficou calado atrás da falha da IA';
  ASSERT NOT (ml.registrar_falha(w, 'Parar com alerta (contato)', e)->>'nova')::boolean, 'o contato avisou duas vezes';
  ASSERT (SELECT count(*) = 2 AND bool_and(vezes = 2) FROM ml.falhas WHERE resolvida_em IS NULL), 'as linhas';
  ASSERT ml.chave_da_falha(ia) <> ml.chave_da_falha(ct) AND ml.chave_da_falha(replace(ct, ') no nó', ') 3 vezes, no nó')) = ml.chave_da_falha(ct), 'a chave';
  ASSERT (SELECT array_agg(detalhe ORDER BY id) = ARRAY[ia, ct] FROM ml.falhas_a_avisar), 'a fila do aviso';
  ASSERT (SELECT count(*) = 2 FROM ml.alarmes WHERE voltou_em IS NULL) AND (SELECT count(*) = 2 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'os dois alarmes';
  -- A que continua, já avisada, não repete, e cada uma pela dela.
  ASSERT (ml.rota_do_aviso('falha_continua', replace(ct, ') no nó', ') 3 vezes, no nó'))->>'so_registro')::boolean, 'a que continua repetiu';
  -- 2. A volta da IA não fecha a do contato, nem o alarme dela.
  UPDATE ml.falhas SET ultima_em = now() - interval '2 hours', avisada_em = now();
  FOR i IN 1..3 LOOP PERFORM ml.marcar_sucesso(98::smallint, 'n-' || i, '["Registrar a mensagem","Perguntar à IA (06)","Gravar a resposta"]'); END LOOP;
  ASSERT (SELECT array_agg(v.detalhe) FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou') = ARRAY[ia], 'a volta da IA';
  ASSERT ml.como_fechou('falha_voltou', ia) = 'caminho' AND ml.como_fechou('falha_voltou', ct) IS NULL, 'a regra da outra';
  PERFORM ml.rota_do_aviso('falha_voltou', ia); PERFORM ml.desviar_tecnico('falha_voltou', ia);
  ASSERT (SELECT fechou = 'caminho' FROM ml.falhas_a_avisar WHERE evento = 'falha_voltou' AND detalhe = ia), 'a volta calada';
  ASSERT (SELECT array_agg(chave) FROM ml.alarmes WHERE voltou_em IS NULL) = ARRAY[ml.chave_da_falha(ct)] AND (SELECT array_agg(chave) FROM ml.registro_tecnico WHERE resolvido_em IS NULL) = ARRAY[ml.chave_da_falha(ct)], 'a volta da IA fechou a do contato';
  -- O contato que volta no mesmo dia não espera pela falha da IA que fechou: a conta é do nó.
  FOR i IN 4..6 LOOP PERFORM ml.marcar_sucesso(98::smallint, 'n-' || i, '["Registrar a mensagem","Gravar o contato"]'); END LOOP;
  ASSERT (SELECT array_agg(v.detalhe) FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou') = ARRAY[ct], 'a volta do contato';
  -- 3. A técnica segue uma por workflow e tipo, e a com efeito sem nó tem a linha dela.
  ASSERT (ml.registrar_falha('95 - API - Ficha do site da AVX', 'Recusar', e)->>'nova')::boolean AND NOT (ml.registrar_falha('95 - API - Ficha do site da AVX', 'Parar com alerta (e-mail)', e)->>'nova')::boolean, 'a técnica se separou';
  ASSERT (ml.registrar_falha('95 - API - Ficha do site da AVX', '', e)->>'nova')::boolean AND NOT (ml.registrar_falha('95 - API - Ficha do site da AVX', '', e)->>'nova')::boolean, 'a sem nó';
END
$t$;

-- 3b. As falhas em sequência viram um aviso só, com os workflows e o que ficou para trás (DEC-540, trava 167).
-- Desde a DEC-550, um aviso por rodada, que só conta com a confirmação: aqui, cada um é confirmado na hora.
CREATE FUNCTION pg_temp.avisos(p_em interval) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE r jsonb := '[]'; a record;
BEGIN
  LOOP SELECT * INTO a FROM ml.avisos_da_rodada(now() + p_em); IF a.evento IS NULL THEN RETURN r; END IF;
    r := r || jsonb_build_object('evento', a.evento, 'itens', substring(a.detalhe FROM 8)::jsonb - 0); PERFORM ml.falhas_avisadas(a.detalhe); END LOOP;
END $f$;
DO $t$
DECLARE r jsonb; i int := 0; x record; e text := 'NodeOperationError';
BEGIN
  DELETE FROM ml.falhas; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; DELETE FROM ml.registro_tecnico;
  -- Dez minutos de banco instável, uma falha por minuto, em 4 workflows; as técnicas no meio só entram no registro.
  FOR x IN SELECT * FROM (VALUES ('21 - Conversas - Responder', 'Ler o contexto'), ('21 - Conversas - Responder', 'Gravar a resposta'), ('20 - Conversas - Receber mensagem', 'Decidir'),
      ('22 - Conversas - Enviar', 'Pegar a fila'), ('21 - Conversas - Responder', 'Avisar o Jean'), ('98 - API - Chat do site da AVX', 'Parar com alerta (contato)'), ('98 - API - Chat do site da AVX', 'Parar com alerta (IA)'),
      ('20 - Conversas - Receber mensagem', 'Responder (21)'), ('22 - Conversas - Enviar', 'Conferir antes de mandar')) v(w, no) LOOP
    r := ml.registrar_falha(x.w, x.no, e); ASSERT (r->>'nova')::boolean AND (r->>'tratada')::boolean, 'fora da fila: ' || x.no;
    UPDATE ml.falhas_a_avisar SET criado_em = now() + make_interval(mins => i) WHERE id = (SELECT max(id) FROM ml.falhas_a_avisar);
    IF i < 8 THEN ASSERT pg_temp.avisos(make_interval(mins => i, secs => 59)) = '[]', 'avisou no meio da sequência, no minuto ' || i; END IF;
    i := i + 1;
  END LOOP;
  ASSERT (ml.registrar_falha('34 - Avisos - Vigiar as rotinas do GitHub', 'O nó', e)->>'tratada')::boolean AND (SELECT count(*) = 9 FROM ml.falhas_a_avisar), 'a técnica entrou no aviso';
  r := pg_temp.avisos('9 minutes 40 seconds');
  ASSERT jsonb_array_length(r) = 1 AND r->0->>'evento' = 'falha' AND (SELECT sum((q->>'n')::int) = 9 AND count(*) = 4 FROM jsonb_array_elements(r->0->'itens') q), 'não foi um aviso só: ' || r::text;
  ASSERT r->0->'itens'->0 = '{"e": ["aviso", "resposta"], "f": [""], "n": 3, "w": "21 - Conversas - Responder"}'::jsonb AND r->0->'itens'->3->'e' = '["lead", "resposta"]'::jsonb, 'os workflows e o que ficou: ' || r::text;
  ASSERT pg_temp.avisos('1 day') = '[]', 'avisou de novo';
  -- Cada uma continua com a linha, o alarme e o registro dela; repetida, não avisa.
  ASSERT (SELECT count(*) = 10 FROM ml.falhas WHERE resolvida_em IS NULL) AND (SELECT count(*) = 9 FROM ml.alarmes) AND (SELECT count(*) = 10 FROM ml.registro_tecnico), 'as linhas por nó';
  ASSERT NOT (ml.registrar_falha('22 - Conversas - Enviar', 'Pegar a fila', e)->>'nova')::boolean AND pg_temp.avisos('1 day') = '[]', 'a repetida avisou';
  -- A sequência que não para sai aos 10 minutos.
  INSERT INTO ml.falhas_a_avisar (evento, detalhe, criado_em) SELECT 'falha', '21 - Conversas - Responder (E' || g || ') no nó Decidir', now() + make_interval(mins => g) FROM generate_series(0, 10) g;
  ASSERT pg_temp.avisos('9 minutes 59 seconds') = '[]', 'antes dos 10 minutos';
  ASSERT jsonb_array_length(pg_temp.avisos('10 minutes')) = 1, 'não saiu aos 10 minutos';
  -- Uma sozinha: um aviso, em até 2 minutos, com o detalhe inteiro; a mesma posta duas vezes na fila conta uma.
  DELETE FROM ml.falhas_a_avisar; r := ml.registrar_falha('17 - Comandos - Ordens do Jean (WhatsApp)', '', e); ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar), 'a técnica do 17';
  PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e); PERFORM ml.rota_do_aviso('falha', '90 - API - Receber eventos (NodeOperationError) no nó Gravar o evento');
  ASSERT pg_temp.avisos('99 seconds') = '[]'; r := pg_temp.avisos('100 seconds');
  ASSERT r = '[{"evento": "falha", "itens": [{"d": "90 - API - Receber eventos (NodeOperationError) no nó Gravar o evento", "e": ["lead"], "f": [""], "n": 1, "w": "90 - API - Receber eventos"}]}]'::jsonb, 'a sozinha: ' || r::text;
  -- As que voltam também se juntam, com a regra de cada uma, separadas das novas.
  UPDATE ml.falhas SET ultima_em = now() - interval '25 hours', sucessos_seguidos = 1, avisada_em = now() WHERE workflow_nome ~ '^(21|22) ';
  i := 0;
  FOR x IN SELECT * FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' LOOP PERFORM ml.rota_do_aviso(x.evento, x.detalhe); i := i + 1; END LOOP;
  r := pg_temp.avisos('2 minutes');
  ASSERT i = 5 AND jsonb_array_length(r) = 1 AND r->0->>'evento' = 'falha_voltou' AND (SELECT sum((q->>'n')::int) = 5 AND bool_and(q->'f' = '["caminho"]') FROM jsonb_array_elements(r->0->'itens') q), 'as que voltaram: ' || r::text;
  ASSERT (SELECT count(*) = 5 FROM ml.alarmes WHERE voltou_em IS NULL), 'a volta fechou outros alarmes';
  -- Com o banco fora na hora da falha, o 01 manda direto: não espera na fila.
  DELETE FROM ml.falhas_a_avisar;
  ASSERT ml.rota_do_aviso('falha', '21 - Conversas - Responder (Erro e o banco não respondeu) no nó Decidir') = '{"canal": "email", "nos_dois": false, "so_registro": false}'::jsonb, 'a do banco fora';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar), 'a do banco fora esperou';
  -- Com o número dela fora, o aviso junto vai por e-mail na hora, e a volta não repete (DEC-626).
  UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; DELETE FROM ml.alarmes_guardados;
  ASSERT ml.rota_do_aviso('falha', 'juntas [{"w": "x"}]')->>'canal' = 'email', 'o número fora, o e-mail';
  ASSERT (SELECT count(*) = 0 FROM ml.alarmes_guardados) AND NOT ml.desviar_tecnico('falha', 'juntas [{"w": "x"}]'), 'o número fora';
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  -- O detalhe comprido entra cortado, e nada fica preso na fila.
  PERFORM ml.rota_do_aviso('falha', '90 - API - Receber eventos (NodeOperationError) no nó ' || repeat('x', 400));
  ASSERT EXISTS (SELECT 1 FROM ml.falhas_a_avisar WHERE dito_em IS NULL), 'o comprido não entrou';
  PERFORM pg_temp.avisos('1 day'); ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar WHERE dito_em IS NULL), 'ficou preso na fila';
  -- A do próprio 30 segue direta pelo 01.
  ASSERT NOT (ml.registrar_falha('30 - Avisos - Avisar o Jean', 'Montar o aviso', e)->>'tratada')::boolean, 'a do 30';
END
$t$;

CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
-- A janela padrão aberta o dia todo: o teste não pode depender da hora em que a CI roda.
CREATE OR REPLACE FUNCTION ml.janela_padrao() RETURNS jsonb LANGUAGE sql IMMUTABLE AS $j$ SELECT '{"dias":[1,2,3,4,5,6,7]}'::jsonb $j$;
CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT COALESCE(current_setting(''teste.fechado'', true), '''') <> ''sim''';
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$ SELECT encode(sha256(convert_to('fila289-' || p, 'UTF8')), 'hex') $f$;
CREATE SEQUENCE pg_temp.n289;
CREATE FUNCTION pg_temp.evento(p_tipo text, p text, p_dados jsonb DEFAULT '{}', p_ha interval DEFAULT '0') RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v jsonb; v_id text := '3b7e1c2a-9d1f-4c55-8c1e-' || lpad(nextval('pg_temp.n289')::text, 12, '0'); agora text := to_char((now() - p_ha) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
BEGIN
  v := ml.api_receber_evento(encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), jsonb_build_object('versao', 1, 'evento_id', v_id, 'tipo', p_tipo, 'ocorrido_em', agora, 'ref_externa', 'CLI-289-' || p,
    'pessoa', jsonb_build_object('nome', 'Ana Inventada', 'email', NULL, 'telefone', '5511934573' || lpad(ascii(p)::text, 3, '0')),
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
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Ana Inventada', '5511934573' || lpad(ascii(p)::text, 3, '0'), pg_temp.h(p), 'site', 'Inventado', 'Inventada', 'lead', 'rxsync', 2, 'rxsync') RETURNING id INTO k;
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
-- Põe na fila o texto da vez aberta da pessoa, com a RXSync confirmando se ele pede; devolve a mensagem.
CREATE FUNCTION pg_temp.na_fila(k bigint) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v bigint; v_ref text; v_momento text;
BEGIN
  IF pg_temp.pergunta(k) THEN
    SELECT id, texto_fixo_ref, texto_fixo INTO v, v_ref, v_momento FROM ml.retomadas WHERE contato_id = k AND estado_rxsync = 'esperando';
    PERFORM ml.estado_rxsync_resultado(v, 200, jsonb_build_object('tipo', 'clinica', 'ref', v_ref, 'relacao', 'lead', 'etapa_codigo', 'teste', 'teste_fim', '2099-01-01', 'whatsapp_conectado', v_momento !~ '^conta', 'cobranca', 'sem_cobranca', 'cancelamento_pedido', false));
    PERFORM ml.textos_fixos_a_enfileirar();
  END IF;
  RETURN (SELECT m.id FROM ml.mensagens m JOIN ml.retomadas r ON r.texto_fixo_mensagem = m.id WHERE m.contato_id = k AND m.estado = 'na_fila');
END
$f$;
CREATE FUNCTION pg_temp.enviada(m bigint) RETURNS void LANGUAGE sql AS $f$ UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m $f$;
CREATE FUNCTION pg_temp.vez(k bigint) RETURNS text LANGUAGE sql AS $f$ SELECT COALESCE((SELECT texto_fixo || ' ' || estado || COALESCE(' ' || motivo, '') FROM ml.retomadas WHERE contato_id = k AND texto_fixo IS NOT NULL ORDER BY id DESC LIMIT 1), '') $f$;
DO $t$
DECLARE k bigint; m bigint; m2 bigint; x text; v_ok boolean;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.conhecimento', 'rxsync.estado', 'rxsync.ficha', 'rxsync.mini_teste', 'rxsync.retomada', 'rxsync.onboarding', 'rxsync.chat');
  UPDATE ml.touch_points SET ligado = true, mudado_em = now() - interval '60 days' WHERE nome IN ('rxsync.textos_fixos', 'rxsync.retornos_fixos');
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = ml.missao_permanente('rxsync');

  -- 4. Ninguém escreveu: o texto sai, e a resposta a quem escreve não passa por esta conferência.
  k := pg_temp.pessoa('a'); PERFORM pg_temp.evento('ficha.concluida', 'a'); PERFORM pg_temp.passa(k, '25 hours');
  m := pg_temp.na_fila(k); ASSERT m IS NOT NULL AND ml.reservar_envio(m), 'o texto sem ninguém ter escrito não saiu';
  PERFORM pg_temp.enviada(m); m2 := pg_temp.fala(k, 'entrada', 'Quero sim', '0');
  m2 := ml.enfileirar_resposta(k, 'Vou te mandar o passo a passo', 'texto'); PERFORM pg_temp.fala(k, 'entrada', 'E quanto tempo leva?', '0');
  ASSERT ml.reservar_envio(m2), 'a resposta a quem escreveu foi segurada';

  -- 5. A conta sem o WhatsApp: a pessoa, ou alguém daqui pelo aparelho, escreve com o texto na fila. Não sai, a vez não se perde, e o
  -- texto sai depois de 24 horas.
  FOREACH x IN ARRAY ARRAY['b', 'c'] LOOP
    k := pg_temp.pessoa(x); PERFORM pg_temp.evento('ficha.concluida', x); PERFORM pg_temp.passa(k, '25 hours');
    m := pg_temp.na_fila(k); ASSERT (ml.liberar_envio(m)->>'liberar')::boolean, 'nem chegou à hora de sair: ' || x;
    PERFORM pg_temp.fala(k, CASE x WHEN 'b' THEN 'entrada' ELSE 'saida' END, 'Tô mexendo nisso agora', '0');
    ASSERT NOT ml.reservar_envio(m), 'saiu por cima da conversa'; ASSERT (SELECT estado = 'descartada' AND motivo = 'escreveram_antes' FROM ml.mensagens WHERE id = m), 'o texto saiu por cima da conversa: ' || x;
    ASSERT pg_temp.vez(k) = 'conta_sem_whatsapp ativa' AND (SELECT passo = 0 AND texto_fixo_mensagem IS NULL FROM ml.retomadas WHERE contato_id = k AND texto_fixo IS NOT NULL), 'a vez se perdeu: ' || pg_temp.vez(k);
    PERFORM pg_temp.passa(k, '23 hours'); ASSERT pg_temp.na_fila(k) IS NULL, 'não esperou as 24 horas: ' || x;
    PERFORM pg_temp.passa(k, '1 hour'); m := pg_temp.na_fila(k); ASSERT m IS NOT NULL AND ml.reservar_envio(m), 'morreu calado: ' || x || ' ' || pg_temp.vez(k);
    PERFORM pg_temp.enviada(m); PERFORM ml.textos_fixos_a_enfileirar();
    -- O 3º dia: a resposta da pessoa encerra; a mensagem daqui faz esperar 24 horas.
    PERFORM pg_temp.passa(k, '73 hours'); m := pg_temp.na_fila(k); ASSERT m IS NOT NULL, 'o 3º dia não foi à fila: ' || pg_temp.vez(k);
    PERFORM pg_temp.fala(k, CASE x WHEN 'b' THEN 'entrada' ELSE 'saida' END, 'Já vou ver', '0'); ASSERT NOT ml.reservar_envio(m), 'o 3º dia saiu: ' || x;
    PERFORM pg_temp.passa(k, '2 hours'); ASSERT pg_temp.na_fila(k) IS NULL AND pg_temp.vez(k) = CASE x WHEN 'b' THEN 'conta_3_dia parada respondeu' ELSE 'conta_3_dia ativa' END, 'o 3º dia: ' || pg_temp.vez(k);
    IF x = 'c' THEN PERFORM pg_temp.passa(k, '22 hours'); m := pg_temp.na_fila(k); ASSERT m IS NOT NULL AND ml.reservar_envio(m), 'o 3º dia morreu calado: ' || pg_temp.vez(k); END IF;
  END LOOP;

  -- 6. Por outro número da mesma pessoa também conta.
  k := pg_temp.pessoa('d'); PERFORM pg_temp.evento('ficha.concluida', 'd'); PERFORM pg_temp.passa(k, '25 hours'); m := pg_temp.na_fila(k);
  m2 := pg_temp.pessoa('e'); UPDATE ml.contatos SET pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k) WHERE id = m2; UPDATE ml.mensagens SET criada_em = now() - interval '5 days', enviada_em = CASE direcao WHEN 'saida' THEN now() - interval '5 days' END WHERE contato_id = m2 AND id < (SELECT max(id) FROM ml.mensagens WHERE contato_id = m2);
  PERFORM pg_temp.fala(m2, 'entrada', 'Sou eu, do outro número', '0'); ASSERT NOT ml.reservar_envio(m), 'saiu por cima da conversa'; ASSERT pg_temp.vez(k) = 'conta_sem_whatsapp ativa', 'o outro número: ' || pg_temp.vez(k);

  -- 7. A dúvida no chat do site abre com o texto na fila: ela vem primeiro, e a vez da conta volta depois.
  k := pg_temp.pessoa('f'); PERFORM pg_temp.evento('ficha.concluida', 'f'); PERFORM pg_temp.passa(k, '25 hours'); m := pg_temp.na_fila(k);
  UPDATE ml.mensagens SET criada_em = now() - interval '1 minute' WHERE id = m;
  PERFORM pg_temp.evento('chat.iniciado', 'f', '{"duvida":"Como conecto?"}'); ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND gatilho = 'chat.iniciado'), 'o chat não abriu';
  ASSERT NOT ml.reservar_envio(m), 'saiu por cima da conversa'; ASSERT (SELECT estado = 'parada' AND motivo = 'respondeu' AND passo = 0 FROM ml.retomadas WHERE contato_id = k AND texto_fixo IS NOT NULL), 'o texto passou na frente do chat';
  UPDATE ml.retomadas SET estado = 'fim', motivo = 'tres_contatos', passo = 1, acabou_em = now() WHERE contato_id = k AND gatilho = 'chat.iniciado';
  PERFORM ml.textos_fixos_a_enfileirar(); ASSERT (SELECT estado = 'ativa' FROM ml.retomadas WHERE contato_id = k AND texto_fixo IS NOT NULL), 'a vez da conta não voltou depois do chat';

  -- 8. Os outros textos: a resposta da pessoa encerra; a mensagem daqui, ou o "ok, obrigado" ao link, espera 1 hora de silêncio.
  FOREACH x IN ARRAY ARRAY['g', 'h', 'i', 'j', 'l', 'm', 'n'] LOOP
    k := pg_temp.pessoa(x);
    IF x IN ('g', 'h', 'n') THEN
      m := pg_temp.fala(k, 'saida', 'O link é rxsync.com.br/contratar', '0'); PERFORM ml.textos_fixos_a_enfileirar(); PERFORM pg_temp.passa(k, '25 hours');
    ELSE
      PERFORM pg_temp.passa(k, '8 days'); PERFORM pg_temp.evento(CASE WHEN x IN ('i', 'j') THEN 'mini_teste.concluido' ELSE 'ficha.iniciada' END, x); PERFORM pg_temp.passa(k, '25 hours');
    END IF;
    m := pg_temp.na_fila(k); ASSERT m IS NOT NULL, 'não foi à fila: ' || x || ' ' || pg_temp.vez(k);
    v_ok := x IN ('g', 'i', 'l');  -- a pessoa respondeu de verdade
    PERFORM pg_temp.fala(k, CASE WHEN v_ok OR x = 'n' THEN 'entrada' ELSE 'saida' END, CASE x WHEN 'n' THEN 'ok, obrigado' ELSE 'Consegui não, travou no e-mail' END, '0');
    ASSERT NOT ml.reservar_envio(m), 'saiu por cima: ' || x;
    ASSERT pg_temp.na_fila(k) IS NULL, 'voltou na mesma hora: ' || x;
    PERFORM pg_temp.passa(k, '61 minutes'); m := pg_temp.na_fila(k);
    IF v_ok THEN ASSERT m IS NULL AND pg_temp.vez(k) ~ 'parada respondeu$', 'a resposta não encerrou: ' || x || ' ' || pg_temp.vez(k);
    ELSE ASSERT m IS NOT NULL AND ml.reservar_envio(m), 'morreu calado: ' || x || ' ' || pg_temp.vez(k); END IF;
  END LOOP;

  -- 9. O que já começou a sair não é conferido de novo.
  k := pg_temp.pessoa('o'); PERFORM pg_temp.evento('ficha.concluida', 'o'); PERFORM pg_temp.passa(k, '25 hours'); m := pg_temp.na_fila(k);
  ASSERT ml.reservar_envio(m), 'não reservou'; PERFORM pg_temp.fala(k, 'entrada', 'Oi', '0');
  ASSERT ml.texto_fixo_ainda_vale(m) AND (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = m) AND pg_temp.vez(k) = 'conta_sem_whatsapp fim tres_contatos', 'mexeu no que já estava saindo';
END
$t$;
ROLLBACK;
