-- Teste: os retornos aprovados em 1, 3 e 7 dias (sql/282; DEC-533; trava 165). Desligado, nada muda, e ligar não manda nada a quem
-- já recebeu o link; os textos, palavra por palavra; o que para (a resposta, a conta criada, a data combinada, o não) e o que não
-- para (o "ok, obrigado" ao link, a resposta automática); o 7º dia é o último, também no CRM; e o retorno que cai porque a
-- situação o desmente (sql/279) volta no máximo 2 vezes e depois espera o Jean, que manda também depois do 7º dia; e a prospecção
-- pausada não manda. Dados inventados.
BEGIN;
\ir textos_publicados.psql
-- A resposta da RXSync em código (DEC-578), pelo apelido de cada caso.
CREATE FUNCTION pg_temp.em_codigo(r jsonb) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT (r - 'etapa') || CASE r->>'etapa'
    WHEN 'Em teste' THEN '{"relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2099-01-01"}' WHEN 'Teste encerrado' THEN '{"relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2020-01-01"}'
    WHEN 'No ar' THEN '{"relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01"}' WHEN 'Em implantação' THEN '{"relacao": "lead", "etapa_codigo": "fechando"}'
    WHEN 'Aguardando dados' THEN '{"relacao": "lead", "etapa_codigo": "chegou"}' WHEN 'Suspensa' THEN '{"relacao": "cliente", "etapa_codigo": "suspensa"}' WHEN 'Congelada' THEN '{"relacao": "cliente", "etapa_codigo": "congelada"}'
    WHEN 'Cancelada' THEN '{"relacao": "lead", "etapa_codigo": "perdido"}' WHEN 'Dados apagados' THEN '{"relacao": "lead", "etapa_codigo": "perdido"}'
    ELSE '{"relacao": "lead", "etapa_codigo": "codigo_novo"}' END::jsonb || (r - 'etapa') $f$;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
-- A janela padrão aberta o dia todo: o teste não pode depender da hora em que a CI roda.
CREATE OR REPLACE FUNCTION ml.janela_padrao() RETURNS jsonb LANGUAGE sql IMMUTABLE AS $j$ SELECT '{"dias":[1,2,3,4,5,6,7]}'::jsonb $j$;
CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$ SELECT encode(sha256(convert_to('ret282-' || p, 'UTF8')), 'hex') $f$;
-- Uma pessoa que já conversa com ela, com a relação do CRM em lead.
CREATE FUNCTION pg_temp.pessoa(p text, p_nome text, p_link boolean DEFAULT true) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE k bigint; v_p bigint;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio, negocio_interesse)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', p_nome, '5511934572' || lpad(ascii(p)::text, 3, '0'), pg_temp.h(p), 'site', 'Inventado', 'Inventada', 'lead', 'rxsync', 2, 'rxsync') RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, pg_temp.h(p), 'entrada', 'Queria testar', 'recebida', now() - interval '2 hours');
  SELECT pessoa_id INTO v_p FROM ml.contatos WHERE id = k;
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, aberta, retorno_base_em) VALUES (v_p, 'venda_rxsync', 'lead', k, true, now())
  ON CONFLICT (pessoa_id, tipo) DO UPDATE SET etapa = 'lead', contato_id = k, aberta = true;
  IF p_link THEN PERFORM pg_temp.link(k); END IF;
  RETURN k;
END
$f$;
CREATE FUNCTION pg_temp.link(k bigint) RETURNS void LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em)
  SELECT id, numero_hmac, 'saida', 'É só criar a conta por aqui: https://rxsync.com.br/contratar', 'enviada', now() - interval '90 minutes', now() - interval '90 minutes' FROM ml.contatos WHERE id = k $f$;
CREATE FUNCTION pg_temp.escreve(k bigint, p_texto text, p_automatica text DEFAULT NULL) RETURNS void LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, automatica)
  SELECT id, numero_hmac, 'entrada', p_texto, 'recebida', now() - interval '70 minutes', p_automatica FROM ml.contatos WHERE id = k $f$;
-- O tempo passa para a pessoa: o que já aconteceu fica mais velho, também a hora marcada do próximo.
CREATE FUNCTION pg_temp.passa(k bigint, p interval) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  UPDATE ml.mensagens SET criada_em = criada_em - p, enviada_em = enviada_em - p WHERE contato_id = k;
  UPDATE ml.retomadas SET evento_em = evento_em - p, comeca_em = comeca_em - p, texto_fixo_em = texto_fixo_em - p, criada_em = criada_em - p, ultima_vez_em = ultima_vez_em - p,
    texto_fixo_perguntado_em = texto_fixo_perguntado_em - p, detalhe = CASE WHEN detalhe ? 'base' THEN detalhe || jsonb_build_object('base', (detalhe->>'base')::timestamptz - p) ELSE detalhe END WHERE contato_id = k;
  UPDATE ml.relacoes SET retorno_em = retorno_em - p, retorno_base_em = retorno_base_em - p, ultimo_retorno_em = ultimo_retorno_em - p WHERE contato_id = k;
  UPDATE ml.situacoes_rxsync SET pedida_em = pedida_em - p, consultada_em = consultada_em - p WHERE contato_id = k;
END
$f$;
-- Roda o minuto e manda o que foi à fila; devolve o último texto novo, ou vazio.
CREATE FUNCTION pg_temp.minuto(k bigint) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE m ml.mensagens;
BEGIN
  PERFORM ml.textos_fixos_a_enfileirar();
  PERFORM ml.retomadas_a_fazer(20);
  SELECT * INTO m FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila';
  IF NOT FOUND THEN RETURN ''; END IF;
  ASSERT (ml.liberar_envio(m.id)->>'liberar')::boolean, 'o envio não saiu: ' || ml.liberar_envio(m.id)::text;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m.id;
  PERFORM ml.textos_fixos_a_enfileirar();
  RETURN m.texto;
END
$f$;
CREATE FUNCTION pg_temp.aberta(k bigint) RETURNS text LANGUAGE sql AS $f$ SELECT COALESCE(string_agg(texto_fixo, ','), '') FROM ml.retomadas WHERE contato_id = k AND gatilho = 'texto.retorno' AND estado IN ('esperando', 'ativa') $f$;
CREATE FUNCTION pg_temp.fim(k bigint) RETURNS text LANGUAGE sql AS $f$ SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.retomadas WHERE contato_id = k AND gatilho = 'texto.retorno' ORDER BY id DESC LIMIT 1 $f$;
CREATE FUNCTION pg_temp.confirma(k bigint, p_etapa text, p_conectado boolean) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v bigint;
BEGIN
  PERFORM ml.textos_fixos_a_enfileirar();
  SELECT id INTO v FROM ml.retomadas WHERE contato_id = k AND estado_rxsync = 'esperando';
  ASSERT v IS NOT NULL AND EXISTS (SELECT 1 FROM jsonb_array_elements(ml.estados_a_consultar()) j WHERE j->>'id' = v::text), 'não perguntou à RXSync';
  RETURN ml.estado_rxsync_resultado(v, 200, pg_temp.em_codigo(jsonb_build_object('tipo', 'clinica', 'ref', 'CLI-282', 'etapa', p_etapa, 'whatsapp_conectado', p_conectado, 'cobranca', 'sem_cobranca', 'cancelamento_pedido', false)));
END
$f$;
-- O retorno marcado vence, e o 22 o tira da fila porque a situação o desmente.
CREATE FUNCTION pg_temp.cai(k bigint, p_rel bigint) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE n bigint;
BEGIN
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = p_rel;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo, retorno) SELECT id, numero_hmac, 'saida', 'Um retorno inventado', 'descartada', 'situacao_desmente', true FROM ml.contatos WHERE id = k RETURNING id INTO n;
  PERFORM ml.devolver_a_vez(n);
END
$f$;
DO $t$
DECLARE v_p bigint; v_em timestamptz; k bigint; k2 bigint; rel bigint; v text; x text; sau text; i integer; n integer;
  c1 text := 'Conseguiu criar a conta do teste? Se travou em alguma parte, me fala que eu te ajudo';
  c3 text := 'O teste é de 7 dias, sem cartão, e só começa a contar quando a assistente entra no ar. Quer que eu te mande o link de novo?';
  a3 text := 'Se a agenda de vocês é no papel, dá pra mandar as fotos das páginas respondendo o e-mail da conta criada e a equipe lança. O que falta pra você conectar o WhatsApp?';
  c7 text := 'Se não for a hora, sem problema. Quando quiser continuar é só me chamar por aqui';
BEGIN
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.retornos_fixos'), 'nasce construído e desligado (trava 87)';
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = ml.missao_permanente('rxsync');
  sau := CASE WHEN extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo') < 12 THEN 'bom dia' WHEN extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo') < 18 THEN 'boa tarde' ELSE 'boa noite' END;
  sau := ', ' || sau || ', aqui é a Maria, da RXSync. ';
  -- Nenhum texto afirma nada da clínica que a situação possa desmentir, e a limpeza não muda nenhum.
  FOREACH v IN ARRAY ARRAY['link_1_dia', 'link_3_dia', 'link_7_dia', 'conta_3_dia', 'conta_7_dia'] LOOP
    x := ml.montar_texto_fixo(v, 'Ana', NULL, NULL, now());
    ASSERT ml.afirma_da_clinica(x) = '{}' AND ml.limpar_tom(ml.limpar_sinais(x)) = x, 'o texto ' || v;
    ASSERT ml.touch_point_do_texto(v) = 'rxsync.retornos_fixos', 'o touch point de ' || v;
  END LOOP;

  -- 1. Desligado, nada; ligar não manda nada a quem já recebeu o link, e o retorno do CRM dela fica como estava.
  k := pg_temp.pessoa('a', 'Ana Inventada');
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k), 'desligado, abriu';
  UPDATE ml.touch_points SET ligado = true, mudado_em = now() - interval '1 minute' WHERE nome = 'rxsync.retornos_fixos';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k), 'ligar mandou a quem já estava parado';
  UPDATE ml.touch_points SET mudado_em = now() - interval '60 days' WHERE nome = 'rxsync.retornos_fixos';
  UPDATE ml.mensagens SET criada_em = criada_em - interval '3 days', enviada_em = enviada_em - interval '3 days' WHERE contato_id = k;

  -- 2. O link: o "ok, obrigado" e a resposta automática não param; 1, 3 e 7 dias, palavra por palavra, e nada depois.
  k := pg_temp.pessoa('b', 'BIA INVENTADA');
  SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k;
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.aberta(k) = 'link_1_dia', 'a vez do 1º dia';
  -- Nunca os dois: o do CRM fica para depois do texto. No fim da semana ele já cai longe, e não precisa ser empurrado.
  ASSERT (SELECT retorno_em >= (SELECT q.texto_fixo_em FROM ml.retomadas q WHERE q.contato_id = k AND q.estado IN ('esperando', 'ativa')) + interval '2 days' FROM ml.relacoes WHERE id = rel), 'o retorno do CRM não esperou';
  PERFORM pg_temp.escreve(k, 'Ok, obrigada!'); PERFORM pg_temp.escreve(k, 'No momento não estamos, retornaremos', 'texto');
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.aberta(k) = 'link_1_dia', 'a cortesia parou o retorno: ' || pg_temp.fim(k);
  PERFORM pg_temp.passa(k, '21 hours'); ASSERT pg_temp.minuto(k) = '', 'saiu antes de 1 dia';
  PERFORM pg_temp.passa(k, '2 hours');
  ASSERT pg_temp.minuto(k) = 'Oi Bia' || sau || c1, 'o texto do 1º dia';
  ASSERT pg_temp.aberta(k) = 'link_3_dia' AND (SELECT retorno_em >= (SELECT q.texto_fixo_em FROM ml.retomadas q WHERE q.contato_id = k AND q.estado IN ('esperando', 'ativa')) + interval '2 days' FROM ml.relacoes WHERE id = rel), 'depois do 1º dia';
  PERFORM pg_temp.passa(k, '47 hours'); ASSERT pg_temp.minuto(k) = '', 'saiu antes do 3º dia';
  PERFORM pg_temp.passa(k, '2 hours');
  ASSERT pg_temp.minuto(k) = 'Oi Bia' || sau || c3, 'o texto do 3º dia';
  PERFORM pg_temp.passa(k, '95 hours'); ASSERT pg_temp.minuto(k) = '' AND pg_temp.aberta(k) = 'link_7_dia', 'saiu antes do 7º dia';
  PERFORM pg_temp.passa(k, '2 hours');
  ASSERT pg_temp.minuto(k) = 'Oi Bia' || sau || c7, 'o texto do 7º dia';
  -- O 7º é o último: nenhum retorno do CRM, e a relação só fecha.
  FOR i IN 1..12 LOOP
    PERFORM pg_temp.passa(k, '1 day');
    ASSERT pg_temp.minuto(k) = '' AND pg_temp.aberta(k) = '', 'voltou depois do 7º dia';
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel AND f.acao <> 'fim'), 'o CRM voltou depois do 7º dia';
    PERFORM ml.fim_dos_retornos(rel);
  END LOOP;
  ASSERT (SELECT NOT aberta AND fim = 'sem_resposta' AND etapa = 'perdido' FROM ml.relacoes WHERE id = rel), 'a relação não fechou';
  -- A pessoa volta e recebe o link outra vez: a sequência não recomeça.
  PERFORM pg_temp.escreve(k, 'Me manda o link de novo?'); PERFORM pg_temp.link(k); UPDATE ml.mensagens SET enviada_em = now() - interval '61 minutes' WHERE id = (SELECT max(id) FROM ml.mensagens WHERE contato_id = k);
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.aberta(k) = '', 'a sequência recomeçou';

  -- 3. O que para: a resposta, a conta criada, a data combinada, o não; e desligar.
  k := pg_temp.pessoa('c', 'Caio Inventado'); PERFORM pg_temp.minuto(k); PERFORM pg_temp.passa(k, '1 day');
  PERFORM pg_temp.escreve(k, 'Travei na parte do e-mail'); ASSERT pg_temp.minuto(k) = '' AND pg_temp.fim(k) = 'parada respondeu', 'a resposta não parou';
  -- Parou sem mandar nada: um link novo, depois da resposta, abre outra vez.
  UPDATE ml.mensagens SET enviada_em = now() - interval '61 minutes' WHERE id = (SELECT id FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida');
  PERFORM pg_temp.minuto(k); ASSERT pg_temp.aberta(k) = 'link_1_dia', 'o link novo não abriu';
  k := pg_temp.pessoa('d', 'Davi Inventado'); PERFORM pg_temp.minuto(k); PERFORM pg_temp.passa(k, '1 day');
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal) VALUES (k, 'rxsync', 'ficha.concluida', 'ficha', true, 'Inventada');
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.fim(k) = 'parada resolvido', 'a conta criada não parou';
  k := pg_temp.pessoa('e', 'Eva Inventada'); PERFORM pg_temp.minuto(k); PERFORM pg_temp.passa(k, '1 day');
  UPDATE ml.relacoes SET volta_em = current_date + 20 WHERE contato_id = k;
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.fim(k) = 'parada resolvido', 'a data combinada não parou';
  -- A data que o Jean marcou (DEC-569) vale igual: o que esperava a vez para, o que já estava na fila sai dela, nada abre antes dela, e o
  -- retorno do CRM fica na data dele.
  k := pg_temp.pessoa('w', 'Mila Inventada'); PERFORM pg_temp.minuto(k);
  SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k;
  ASSERT pg_temp.aberta(k) = 'link_1_dia' AND (ml.marcar_o_retorno(rel, (current_date + 14)::text)->>'ok')::boolean, 'a data do Jean não foi aceita';
  v_em := (SELECT retorno_em FROM ml.relacoes WHERE id = rel);
  ASSERT v_em > now() + interval '12 days' AND ml.para_o_retorno_fixo(k, 'link_1_dia') = 'resolvido' AND ml.para_o_retorno_fixo(k, 'conta_3_dia') = 'resolvido', 'a data do Jean não conta como combinada';
  UPDATE ml.retomadas SET texto_fixo_em = now() - interval '1 minute' WHERE contato_id = k;
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.fim(k) = 'parada resolvido', 'o retorno aprovado saiu antes da data do Jean: ' || pg_temp.fim(k);
  PERFORM pg_temp.link(k); PERFORM pg_temp.minuto(k);
  ASSERT pg_temp.aberta(k) = '' AND (SELECT retorno_em = v_em FROM ml.relacoes WHERE id = rel), 'o link novo abriu, ou a data do Jean mudou';
  k := pg_temp.pessoa('x', 'Nino Inventado'); PERFORM pg_temp.minuto(k); SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k;
  UPDATE ml.retomadas SET texto_fixo_em = now() - interval '1 minute' WHERE contato_id = k; PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila'), 'o 1º texto não foi à fila';
  UPDATE ml.mensagens SET enviando_em = now() WHERE contato_id = k AND estado = 'na_fila';
  ASSERT ml.marcar_o_retorno(rel, (current_date + 14)::text)->>'motivo' = 'ja_saindo', 'mudou o que já está saindo';
  UPDATE ml.mensagens SET enviando_em = NULL WHERE contato_id = k AND estado = 'na_fila';
  v := ml.marcar_o_retorno(rel, (current_date + 14)::text)::text;
  ASSERT (v::jsonb->>'ok')::boolean AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila'), 'o texto da fila ficou: ' || v;
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.aberta(k) = '', 'o seguinte abriu antes da data do Jean';
  k := pg_temp.pessoa('f', 'Fabi Inventada'); PERFORM pg_temp.minuto(k);
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k; PERFORM pg_temp.passa(k, '1 day');
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.fim(k) = 'parada sem_interesse', 'o não não parou: ' || pg_temp.fim(k);
  k := pg_temp.pessoa('g', 'Gil Inventado'); PERFORM pg_temp.minuto(k); PERFORM pg_temp.passa(k, '1 day');
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k; ASSERT pg_temp.minuto(k) = '' AND pg_temp.aberta(k) = 'link_1_dia', 'quem espera o Jean recebeu, ou perdeu a vez';
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k; UPDATE ml.estado_geral SET retornos_pausados = true WHERE id;
  ASSERT pg_temp.minuto(k) = '', 'saiu com os retornos pausados';
  UPDATE ml.estado_geral SET retornos_pausados = false WHERE id;
  UPDATE ml.relacoes SET retornos_parados = true, parados_pelo_jean_em = now() WHERE contato_id = k; ASSERT pg_temp.minuto(k) = '', 'saiu com os retornos parados pelo Jean';
  UPDATE ml.relacoes SET retornos_parados = false, parados_pelo_jean_em = NULL WHERE contato_id = k;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.retornos_fixos'; PERFORM pg_temp.minuto(k);
  ASSERT pg_temp.fim(k) = 'parada desligada', 'desligado, continuou';
  UPDATE ml.touch_points SET ligado = true, mudado_em = now() - interval '60 days' WHERE nome = 'rxsync.retornos_fixos';
  -- Quem só pediu a resposta (trava 95), quem nunca escreveu e o link que está na fila não abrem.
  k := pg_temp.pessoa('h', 'Hugo Inventado'); UPDATE ml.contatos SET so_responder = true WHERE id = k; PERFORM pg_temp.minuto(k); ASSERT pg_temp.aberta(k) = '', 'o "só responder" abriu';
  k := pg_temp.pessoa('i', 'Ivo Inventado'); DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada'; PERFORM pg_temp.minuto(k); ASSERT pg_temp.aberta(k) = '', 'quem nunca escreveu abriu';

  -- 4. A conta sem o WhatsApp: o 3º e o 7º dia só com a RXSync confirmando; a do link não abre.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.textos_fixos', 'rxsync.estado', 'rxsync.conhecimento', 'rxsync.onboarding');
  k := pg_temp.pessoa('j', 'Jana Inventada', false);
  UPDATE ml.contatos SET ref_clinica = 'CLI-282' WHERE id = k; UPDATE ml.mensagens SET criada_em = criada_em - interval '1 day' WHERE contato_id = k;
  PERFORM set_config('ml.ref_da_clinica', 'CLI-282', true);
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe) VALUES (k, 'rxsync', 'onboarding.parado', now() - interval '50 minutes', now(), now(), '{"etapa":"conectar_whatsapp"}');
  PERFORM set_config('ml.ref_da_clinica', '', true);
  ASSERT pg_temp.confirma(k, 'Em teste', false) = 'seguir' AND pg_temp.minuto(k) LIKE 'Oi Jana%Sua conta tá pronta%', 'o 1º texto da conta';
  ASSERT pg_temp.aberta(k) = 'conta_3_dia', 'o 3º dia da conta não abriu: ' || pg_temp.aberta(k);
  PERFORM pg_temp.passa(k, '73 hours'); ASSERT pg_temp.confirma(k, 'Em teste', false) = 'seguir', 'a pergunta do 3º dia';
  ASSERT pg_temp.minuto(k) = 'Oi Jana' || sau || a3, 'o texto do 3º dia da conta';
  PERFORM pg_temp.passa(k, '97 hours'); ASSERT pg_temp.confirma(k, 'Em teste', false) = 'seguir', 'a pergunta do 7º dia';
  ASSERT pg_temp.minuto(k) = 'Oi Jana' || sau || c7 AND pg_temp.aberta(k) = '', 'o 7º dia da conta';
  -- Depois dele, o aviso de que ela continua parada não abre nada, nem o contrário muda para o contrato pago.
  FOREACH v IN ARRAY ARRAY['{"etapa":"conectar_whatsapp"}', '{"etapa":"em_teste","dias_parado":20}'] LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe) VALUES (k, 'rxsync', 'onboarding.parado', now(), now(), now(), v::jsonb);
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND estado IN ('esperando', 'ativa')), 'voltou depois do 7º dia: ' || v;
  END LOOP;
  -- Conectou: o 3º dia não sai.
  k2 := pg_temp.pessoa('k', 'Kika Inventada', false); UPDATE ml.contatos SET ref_clinica = 'CLI-282' WHERE id = k2; UPDATE ml.contatos SET ref_clinica = NULL WHERE id = k;
  UPDATE ml.mensagens SET criada_em = criada_em - interval '1 day' WHERE contato_id = k2;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, texto_fixo_ref, detalhe)
  VALUES (k2, 'rxsync', 'texto.retorno', now(), now(), 'infinity', 'ativa', 'conta_3_dia', now(), 'CLI-282', jsonb_build_object('de', 'conta', 'base', now()));
  ASSERT pg_temp.confirma(k2, 'Em teste', true) = 'ja_voltou' AND pg_temp.fim(k2) = 'parada resolvido' AND pg_temp.minuto(k2) = '', 'quem conectou recebeu';
  ASSERT ml.resolve_o_texto('conta_7_dia', 'cliente.golive') AND ml.resolve_o_texto('link_1_dia', 'onboarding.parado') AND NOT ml.resolve_o_texto('conta_3_dia', 'onboarding.parado'), 'os avisos que resolvem';

  -- 5. O retorno do CRM que cai porque a situação o desmente: volta 2 vezes; na 3ª, espera o Jean, avisado na hora e uma vez só, e
  -- nunca vira perdido nem feito (vale também desligado).
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.retornos_fixos', 'rxsync.estado');
  CREATE OR REPLACE FUNCTION ml.dentro_da_janela(p_janela jsonb, p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
  k := pg_temp.pessoa('l', 'Lia Inventada', false); SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k;
  UPDATE ml.relacoes SET etapa = 'agora_nao', volta_em = current_date - 1, aberta = true WHERE id = rel;
  PERFORM pg_temp.cai(k, rel); PERFORM pg_temp.cai(k, rel);
  ASSERT (SELECT retornos_feitos = 0 AND retorno_em > now() AND retorno_quedas = 2 FROM ml.relacoes WHERE id = rel), 'as duas primeiras quedas';
  -- A palavra da pessoa zera a conta.
  UPDATE ml.mensagens SET criada_em = criada_em - interval '1 day' WHERE contato_id = k; UPDATE ml.relacoes SET ultima_resposta_em = now() - interval '1 day' WHERE id = rel;
  ASSERT (SELECT retorno_quedas = 0 FROM ml.relacoes WHERE id = rel), 'a resposta não zerou';
  FOR i IN 1..3 LOOP PERFORM pg_temp.cai(k, rel); END LOOP;
  ASSERT (SELECT retornos_feitos = 0 AND retorno_em IS NULL AND aberta AND etapa = 'agora_nao' AND retorno_espera_jean_em IS NOT NULL FROM ml.relacoes WHERE id = rel), 'a 3ª queda não esperou o Jean';
  ASSERT (SELECT array_agg(a.motivo) = '{situacao_desmente}' FROM ml.retornos_presos_a_avisar() a WHERE a.contato_id = k), 'o Jean não foi avisado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_presos_a_avisar() a WHERE a.contato_id = k), 'avisou duas vezes';
  ASSERT NOT ml.aviso_so_informa('fim_dos_retornos', NULL, jsonb_build_object('contato', k, 'preso', 'situacao_desmente')::text)
     AND ml.aviso_so_informa('fim_dos_retornos', NULL, jsonb_build_object('contato', k, 'preso', 'retomada_desmentida')::text), 'o que sai e o que só informa';
  -- Um mês parado, com a conta das datas refeita todo dia: nada sai, nada fecha.
  FOR i IN 1..30 LOOP
    PERFORM pg_temp.passa(k, '1 day'); PERFORM ml.ajustar_acompanhamento(rel);
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel) AND NOT EXISTS (SELECT 1 FROM ml.retornos_presos_a_avisar() a WHERE a.contato_id = k), 'andou sem o Jean no dia ' || i;
    PERFORM ml.fim_dos_retornos(rel);
  END LOOP;
  ASSERT (SELECT aberta AND etapa = 'agora_nao' AND fim IS NULL FROM ml.relacoes WHERE id = rel), 'virou perdido sem a pessoa ter recebido nada';
  -- O Jean dá uma data: a conta recomeça, o retorno vence nela, sai, e só então a relação chega ao fim de sempre.
  SELECT pessoa_id INTO v_p FROM ml.contatos WHERE id = k;
  ASSERT (ml.comando_atualizar_crm(jsonb_build_object('acao', 'etapa', 'etapa', 'agora_nao', 'data', to_char(current_date + 3, 'YYYY-MM-DD'), 'pessoa_id', v_p::text, 'negocio', 'rxsync'))->>'ok')::boolean, 'o comando do Jean';
  ASSERT (SELECT retorno_quedas = 0 AND retorno_espera_jean_em IS NULL AND retorno_em > now() + interval '1 day' FROM ml.relacoes WHERE id = rel), 'a data do Jean não soltou';
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel;
  ASSERT (SELECT array_agg(f.acao) = '{retorno}' FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel), 'o retorno na data do Jean';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno, enviada_em) VALUES (k, pg_temp.h('l'), 'saida', 'Um retorno inventado', 'enviada', true, now());
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel;
  ASSERT (SELECT array_agg(f.acao) = '{fim}' FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel) AND (ml.fim_dos_retornos(rel)->>'ok')::boolean, 'o fim';
  ASSERT (SELECT etapa = 'perdido' AND motivo_perda = 'sem_resposta' FROM ml.relacoes WHERE id = rel), 'o fim de sempre, só depois do retorno que saiu';
  -- "Volta os retornos" também solta, sem mandar nada na hora.
  k := pg_temp.pessoa('m', 'Malu Inventada', false); SELECT id, pessoa_id INTO rel, v_p FROM ml.relacoes WHERE contato_id = k;
  FOR i IN 1..3 LOOP PERFORM pg_temp.cai(k, rel); END LOOP;
  PERFORM ml.comando_atualizar_crm(jsonb_build_object('acao', 'voltar_retornos', 'pessoa_id', v_p::text, 'negocio', 'rxsync'));
  ASSERT (SELECT retorno_quedas = 0 AND retorno_espera_jean_em IS NULL AND retorno_em > now() + interval '20 hours' FROM ml.relacoes WHERE id = rel), 'o "voltar" não soltou';
  k := pg_temp.pessoa('n', 'Nina Inventada', false);
  -- A retomada da IA também.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, ultima_vez_em) VALUES (k, 'rxsync', 'cliente.golive', now() - interval '4 days', now(), now(), 'ativa', 1, now() - interval '1 minute');
  FOR i IN 1..3 LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo, iniciativa, criada_em) VALUES (k, pg_temp.h('n'), 'saida', 'Uma retomada inventada', 'descartada', 'situacao_desmente', 'retomada', now()) RETURNING id INTO n;
    PERFORM ml.devolver_a_vez(n);
    ASSERT (SELECT passo = CASE WHEN i = 3 THEN 1 ELSE 0 END FROM ml.retomadas WHERE contato_id = k AND gatilho = 'cliente.golive'), 'a queda da retomada ' || i;
    UPDATE ml.retomadas SET passo = 1, ultima_vez_em = now() - interval '1 minute' WHERE contato_id = k AND gatilho = 'cliente.golive';
  END LOOP;
  ASSERT (SELECT array_agg(a.motivo) = '{retomada_desmentida}' FROM ml.retornos_presos_a_avisar() a WHERE a.contato_id = k)
     AND NOT EXISTS (SELECT 1 FROM ml.retornos_presos_a_avisar() a WHERE a.contato_id = k), 'a retomada que acabou não foi dita uma vez só';

  -- 6. Depois do 7º dia, a data ou a ordem do Jean vale mais que o encerramento.
  UPDATE ml.touch_points SET ligado = true, mudado_em = now() - interval '60 days' WHERE nome = 'rxsync.retornos_fixos';
  FOR i IN 1..3 LOOP
    k := pg_temp.pessoa(chr(ascii('o') + i), 'Olga Inventada', false); SELECT id, pessoa_id INTO rel, v_p FROM ml.relacoes WHERE contato_id = k;
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, detalhe)
    VALUES (k, 'rxsync', 'texto.retorno', now() - interval '90 minutes', now(), 'infinity', 'ativa', 'link_7_dia', now(), jsonb_build_object('de', 'link', 'base', now() - interval '7 days'));
    ASSERT pg_temp.minuto(k) LIKE '%' || c7, 'o 7º texto';
    ASSERT (SELECT retornos_feitos = 1 FROM ml.relacoes WHERE id = rel), 'sem ordem do Jean, encerra';
    PERFORM pg_temp.passa(k, '1 day');
    PERFORM ml.comando_atualizar_crm(CASE i WHEN 1 THEN jsonb_build_object('acao', 'etapa', 'etapa', 'agora_nao', 'data', to_char(current_date + 9, 'YYYY-MM-DD'))
      WHEN 2 THEN jsonb_build_object('acao', 'etapa', 'etapa', 'lead') ELSE jsonb_build_object('acao', 'voltar_retornos') END || jsonb_build_object('pessoa_id', v_p::text, 'negocio', 'rxsync'));
    SELECT retorno_em INTO v_em FROM ml.relacoes WHERE id = rel;
    PERFORM ml.textos_fixos_a_enfileirar(); PERFORM ml.textos_fixos_a_enfileirar();
    ASSERT (SELECT aberta AND retornos_feitos = 0 AND retorno_em = v_em AND retorno_em > now() + interval '20 hours' FROM ml.relacoes WHERE id = rel), 'a ordem do Jean foi apagada: ' || i;
    IF i = 1 THEN
      -- A data chega e passa: o retorno combinado continua valendo.
      UPDATE ml.relacoes SET volta_em = current_date - 1, retorno_em = now() - interval '1 minute' WHERE id = rel; PERFORM ml.textos_fixos_a_enfileirar();
      ASSERT (SELECT array_agg(f.acao) = '{retorno}' FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel), 'o retorno na data combinada não vale';
    END IF;
  END LOOP;

  -- A data velha, de antes do 7º texto, não segura: nenhum retorno do CRM sai depois dele.
  k := pg_temp.pessoa('s', 'Sara Inventada', false); SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k;
  UPDATE ml.relacoes SET volta_em = current_date - 10 WHERE id = rel;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, detalhe)
  VALUES (k, 'rxsync', 'texto.retorno', now() - interval '90 minutes', now(), 'infinity', 'ativa', 'link_7_dia', now(), jsonb_build_object('de', 'link', 'base', now() - interval '7 days'));
  ASSERT pg_temp.minuto(k) LIKE '%' || c7, 'o 7º texto da data velha';
  ASSERT (SELECT retornos_feitos = 1 FROM ml.relacoes WHERE id = rel), 'a data velha segurou o encerramento';
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel;
  ASSERT (SELECT array_agg(f.acao) = '{fim}' FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel), 'o CRM voltou depois do 7º dia pela data velha';

  -- 7. A prospecção pausada: a vez abre de verdade, vence, e nada sai; com o prazo passado, acaba sem mandar.
  k := pg_temp.pessoa('v', 'Vera Inventada', false);
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, '{"dias":[1,2,3,4,5,6,7]}', 1, false) RETURNING id INTO n;
  UPDATE ml.contatos SET missao_id = n, papel_negocio = 4 WHERE id = k; PERFORM pg_temp.link(k);
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.aberta(k) = 'link_1_dia', 'a vez da prospecção não abriu';
  PERFORM pg_temp.passa(k, '1 day'); UPDATE ml.missoes SET estado = 'pausada' WHERE id = n;
  FOR i IN 1..3 LOOP
    ASSERT pg_temp.minuto(k) = '' AND pg_temp.aberta(k) = 'link_1_dia' AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila'), 'a prospecção pausada mandou, ou perdeu a vez';
    PERFORM pg_temp.passa(k, '1 day');
  END LOOP;
  PERFORM pg_temp.passa(k, '9 days');
  ASSERT pg_temp.minuto(k) = '' AND pg_temp.fim(k) = 'fim prazo', 'o prazo não acabou com ela: ' || pg_temp.fim(k);

  -- A RXSync trocou o link do teste (DEC-633): o novo abre a vez, o de antes ainda abre, e o parecido, não.
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, textos, fatos) SELECT marca, 'abc6330', arquivo, precos, respostas, textos, fatos || '{"link_teste": "https://novo.exemplo.com.br/comecar"}'
    FROM ml.conhecimento WHERE marca = 'rxsync' ORDER BY id DESC LIMIT 1;
  FOR x, v, i IN SELECT * FROM (VALUES ('t1', 'https://novo.exemplo.com.br/comecar', 1), ('t2', 'https://rxsync.com.br/contratar.html', 1), ('t3', 'https://novo.exemplo.com.br/comecar-depois', 0)) z LOOP
    k := pg_temp.pessoa(x, 'Pessoa Inventada', false);
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em) SELECT id, numero_hmac, 'saida', 'É por aqui: ' || v, 'enviada', now(), now() FROM ml.contatos WHERE id = k;
    PERFORM ml.textos_fixos_a_enfileirar();
    ASSERT pg_temp.aberta(k) = CASE i WHEN 1 THEN 'link_1_dia' ELSE '' END, 'a vez com o link ' || v || ': ' || pg_temp.aberta(k);
  END LOOP;
END
$t$;
ROLLBACK;
