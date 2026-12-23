-- Teste: o teste de abertura (sql/281; DEC-532; trava 164). O touch point nasce construído e desligado; o go-live abre o texto
-- aprovado 15 minutos depois de conectar, uma vez, só com a RXSync confirmando; a conta com um número só recebe pelo outro
-- número da pessoa ou conta no resumo; e o "não respondeu", também o "não" sozinho, avisa o Jean na hora, uma vez. Dados inventados.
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
CREATE FUNCTION pg_temp.evento(p_n integer, p_tipo text, p_hmac text, p_nome text, p_ref text, p_dados jsonb DEFAULT '{}', p_ha interval DEFAULT '0', p_sem_tel boolean DEFAULT false) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE v jsonb; c jsonb; agora text := to_char((now() - p_ha) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
BEGIN
  c := jsonb_build_object('versao', 1, 'evento_id', '3b7e1c2a-9d1f-4c55-8c1e-' || lpad(p_n::text, 12, '0'), 'tipo', p_tipo, 'ocorrido_em', agora, 'ref_externa', p_ref,
    'pessoa', jsonb_build_object('nome', CASE WHEN NOT p_sem_tel THEN p_nome END, 'email', NULL, 'telefone', CASE WHEN NOT p_sem_tel THEN '5511934' || '572' || lpad((ascii(p_hmac))::text, 3, '0') END),
    'origem', jsonb_build_object('canal', CASE WHEN ml.caso_de_cliente(p_tipo) THEN 'cliente' ELSE 'ficha' END, 'pagina', '/teste'),
    'empresa', jsonb_build_object('nome', NULL), 'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora), 'dados', p_dados);
  v := ml.api_receber_evento(encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), c, 600, CASE WHEN NOT p_sem_tel THEN left(repeat(p_hmac, 64), 64) END);
  ASSERT (v->>'codigo')::int IN (200, 202), 'o evento não entrou: ' || v::text;
  PERFORM ml.api_trabalhar_eventos();
END
$f$;
-- A RXSync responde à pergunta da vez da pessoa; devolve a decisão.
CREATE FUNCTION pg_temp.rxsync(p_hmac text, p_ref text, p_etapa text, p_conectado boolean, p_mais jsonb DEFAULT '{}') RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v bigint;
BEGIN
  PERFORM ml.textos_fixos_a_enfileirar();
  v := (SELECT q.id FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = left(repeat(p_hmac, 64), 64) AND q.estado_rxsync = 'esperando');
  ASSERT v IS NOT NULL AND EXISTS (SELECT 1 FROM jsonb_array_elements(ml.estados_a_consultar()) j WHERE j->>'id' = v::text AND j->'corpo'->>'ref' = p_ref), 'não perguntou à RXSync por ' || p_ref;
  RETURN ml.estado_rxsync_resultado(v, 200, pg_temp.em_codigo(jsonb_build_object('tipo', 'clinica', 'ref', p_ref, 'etapa', p_etapa, 'whatsapp_conectado', p_conectado, 'cobranca', 'sem_cobranca', 'cancelamento_pedido', false) || p_mais));
END
$f$;
-- Os textos da pessoa, na ordem.
CREATE FUNCTION pg_temp.textos(p_hmac text) RETURNS text[] LANGUAGE sql AS $f$
  SELECT COALESCE(array_agg(m.texto ORDER BY m.id), '{}') FROM ml.mensagens m WHERE m.numero_hmac = left(repeat(p_hmac, 64), 64) AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'enviada') $f$;

-- A pessoa escreve; devolve o que o 21 mandaria ao Jean.
CREATE FUNCTION pg_temp.responde(p_contato bigint, p_texto text, p_depois interval) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE m bigint; v jsonb;
BEGIN
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) SELECT id, numero_hmac, 'entrada', p_texto, 'recebida', now() + p_depois FROM ml.contatos WHERE id = p_contato RETURNING id INTO m;
  v := ml.ajuda_na_rxsync(p_contato, m, CASE WHEN ml.travou_na_abertura(p_contato, m) THEN 'travou' ELSE '' END, CASE WHEN ml.travou_na_abertura(p_contato, m) THEN 'teste' ELSE '' END, '', '');
  RETURN v || jsonb_build_object('travou', ml.travou_na_abertura(p_contato, m));
END
$f$;
DO $t$
DECLARE k bigint; o bigint; v jsonb; sau text; hoje text := to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'); agora text := to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS') || '-03:00'; x text; d jsonb;
BEGIN
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.teste_abertura'), 'nasce construído e desligado (trava 87)';
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.conhecimento', 'rxsync.checkin', 'rxsync.whatsapp_caiu', 'rxsync.estado');
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = ml.missao_permanente('rxsync');
  sau := CASE WHEN extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo') < 12 THEN 'bom dia' WHEN extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo') < 18 THEN 'boa tarde' ELSE 'boa noite' END;
  d := jsonb_build_object('golive_em', hoje, 'conectado_em', agora);

  -- 1. Desligado, o go-live só abre o check-in; ligar não manda nada a quem já conectou.
  PERFORM pg_temp.evento(1, 'cliente.golive', '1', 'Ana Inventada', 'CLI-1', d);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.teste_abertura';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT (SELECT count(*) = 0 FROM ml.retomadas WHERE gatilho = 'teste.abertura') AND (SELECT count(*) = 1 FROM ml.retomadas WHERE gatilho = 'cliente.golive'), 'desligado, algo mudou';

  -- 2. Ligado, sem o rxsync.textos_fixos: 15 minutos depois, com a RXSync confirmando, o texto inteiro, uma vez; o check-in fica.
  PERFORM pg_temp.evento(2, 'cliente.golive', '2', 'BIA INVENTADA', 'CLI-2', d);
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = repeat('2', 64);
  ASSERT (SELECT count(*) = 2 FROM ml.retomadas WHERE contato_id = k), 'o check-in ou a abertura faltou';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT (SELECT estado_rxsync IS NULL AND texto_fixo_em > now() + interval '10 minutes' FROM ml.retomadas WHERE contato_id = k AND gatilho = 'teste.abertura'), 'saiu antes dos 15 minutos';
  UPDATE ml.retomadas SET texto_fixo_em = now() WHERE gatilho = 'teste.abertura';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(20) f JOIN ml.retomadas r ON r.id = f.retomada_id WHERE r.gatilho = 'teste.abertura'), 'a vez foi à IA ou avisou o Jean do começo';
  ASSERT pg_temp.rxsync('2', 'CLI-2', 'Em teste', true) = 'seguir', 'a confirmação';
  PERFORM ml.textos_fixos_a_enfileirar(); PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('2') = ARRAY['Oi Bia, ' || sau || ', aqui é a Maria, da RXSync. A assistente já tá no ar. Manda um oi pro WhatsApp da clínica de um celular que não seja da equipe e me conta, ela respondeu?'], 'o texto: ' || pg_temp.textos('2')::text;
  FOR x IN SELECT f.acao || COALESCE(' ' || f.motivo, '') FROM ml.fila_para_enviar(20, '{}') f LOOP ASSERT x = 'enviar', 'o 22 não mandou: ' || x; END LOOP;
  ASSERT (SELECT bool_and(ml.limpar_tom(ml.limpar_sinais(texto)) = texto) FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida'), 'a limpeza muda o texto';
  PERFORM pg_temp.evento(3, 'cliente.golive', '2', 'Bia Inventada', 'CLI-2', d);
  ASSERT (SELECT count(*) = 1 FROM ml.retomadas WHERE contato_id = k AND gatilho = 'teste.abertura'), 'abriu duas vezes';

  -- 3. A resposta: o "não" sozinho e o "não respondeu" travam; "não testei", o "sim" e a frase comum, não. Um aviso só.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), tentou_em = NULL WHERE contato_id = k AND direcao = 'saida';
  FOREACH x IN ARRAY ARRAY['sim, respondeu', 'respondeu rapidinho', 'ainda não testei', 'não consegui testar ainda', 'não tive tempo', 'quanto custa?', 'não é minha a clínica', 'A paciente não respondeu a mensagem que eu mandei ontem', 'minha sócia ainda não me respondeu', 'num instante eu testo', 'você não respondeu minha pergunta'] LOOP
    ASSERT NOT (pg_temp.responde(k, x, '1 minute')->>'travou')::boolean, 'não travou: ' || x;
  END LOOP;
  DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada'; DELETE FROM ml.ajudas_avisadas;
  FOREACH x IN ARRAY ARRAY['não', 'Não...', 'ainda não', 'nada', 'não respondeu', 'mandei e ela não respondeu', 'ficou sem resposta', 'naum', 'n', 'nn', 'não obtive resposta', 'ela tá muda', 'num respondeu', 'a assistente não respondeu', 'mandei como paciente e a assistente não respondeu',
      'mandei do celular da minha esposa e não respondeu', 'pedi pra uma paciente mandar e não respondeu', 'a secretária mandou do dela, sem resposta', 'usei o número da minha sócia, ela não respondeu', 'ninguém respondeu'] LOOP
    v := pg_temp.responde(k, x, '2 minutes');
    ASSERT (v->>'travou')::boolean AND (v->>'avisar')::boolean AND (v->>'detalhe')::jsonb->>'passo' = 'teste' AND (v->>'detalhe')::jsonb->>'sinal' = 'travou', 'devia avisar: ' || x || ' ' || v::text;
    IF x <> 'ninguém respondeu' THEN DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada'; DELETE FROM ml.ajudas_avisadas; END IF;
  END LOOP;
  ASSERT NOT (pg_temp.responde(k, 'não respondeu nada', '3 minutes')->>'avisar')::boolean, 'dois avisos do mesmo assunto';
  -- Depois de ela perguntar outra coisa, o "não" sozinho já não responde ao texto; "não respondeu" ainda.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em) VALUES (k, repeat('2', 64), 'saida', 'O celular é da equipe?', 'enviada', now() + interval '4 minutes', now() + interval '4 minutes');
  ASSERT NOT (pg_temp.responde(k, 'não', '5 minutes')->>'travou')::boolean AND (pg_temp.responde(k, 'mandei de outro e não respondeu', '6 minutes')->>'travou')::boolean, 'o "não" a outra pergunta';
  ASSERT NOT (pg_temp.responde(k, 'não', '4 days')->>'travou')::boolean, 'dias depois';

  -- 4. O WhatsApp fora do ar, e a queda com o texto na fila: nada sai.
  PERFORM pg_temp.evento(4, 'cliente.golive', '3', 'Caio Inventado', 'CLI-3', d);
  PERFORM pg_temp.evento(5, 'cliente.golive', '4', 'Davi Inventado', 'CLI-4', d);
  UPDATE ml.retomadas SET texto_fixo_em = now() WHERE gatilho = 'teste.abertura';
  ASSERT pg_temp.rxsync('3', 'CLI-3', 'Em teste', false) = 'fora_do_ar' AND pg_temp.rxsync('4', 'CLI-4', 'Em teste', true) = 'seguir', 'a confirmação dos dois';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('3') = '{}' AND cardinality(pg_temp.textos('4')) = 1, 'o fora do ar';
  PERFORM pg_temp.evento(6, 'whatsapp.caiu', '4', 'Davi Inventado', 'CLI-4', jsonb_build_object('caiu_em', agora));
  ASSERT pg_temp.textos('4') = '{}', 'caiu, e o texto ficou na fila';
  -- O go-live de ontem não diz "já tá no ar" hoje.
  PERFORM pg_temp.evento(7, 'cliente.golive', '5', 'Eva Inventada', 'CLI-5', jsonb_build_object('golive_em', hoje, 'conectado_em', to_char((now() - interval '30 hours') AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS') || '-03:00'));
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos c ON c.id = r.contato_id WHERE c.numero_hmac = repeat('5', 64) AND r.gatilho = 'teste.abertura'), 'o go-live velho abriu';

  -- 5. Sem telefone: só pelo outro número em que a pessoa já conversa; senão, conta no resumo do dia, sem nome.
  PERFORM pg_temp.evento(8, 'cliente.golive', '6', 'Fabio Inventado', 'CLI-6', d);
  DELETE FROM ml.retomadas WHERE texto_fixo_ref = 'CLI-6' OR contato_id = (SELECT id FROM ml.contatos WHERE ref_clinica = 'CLI-6');
  PERFORM pg_temp.evento(9, 'cliente.golive', '6', NULL, 'CLI-6', d, '0', true);
  ASSERT (SELECT motivo FROM ml.api_eventos ORDER BY id DESC LIMIT 1) = 'so_numero_da_assistente' AND NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE texto_fixo_ref = 'CLI-6'), 'abriu para o número da assistente';
  ASSERT (SELECT (m->>'so_assistente')::int FROM jsonb_array_elements(ml.resumo_do_dia((now() AT TIME ZONE 'America/Sao_Paulo')::date)->'marcas') m WHERE m->>'marca' = 'rxsync') = 1, 'a conta do resumo';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  SELECT missao_id, tipo, 'Fabio Inventado', '5511934' || '572' || '997', repeat('c3', 32), origem, origem_detalhe, base_legal, 'respondeu', true, marca, papel_negocio FROM ml.contatos WHERE ref_clinica = 'CLI-6' RETURNING id INTO o;
  UPDATE ml.contatos SET pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE ref_clinica = 'CLI-6') WHERE id = o;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (o, repeat('c3', 32), 'entrada', 'oi', 'recebida', now() - interval '2 days');
  PERFORM pg_temp.evento(10, 'cliente.golive', '6', NULL, 'CLI-6', d, '0', true);
  ASSERT (SELECT array_agg(gatilho) = '{teste.abertura}' AND max(texto_fixo_ref) = 'CLI-6' FROM ml.retomadas WHERE contato_id = o), 'o outro número da pessoa';
  UPDATE ml.retomadas SET texto_fixo_em = now() WHERE contato_id = o;
  ASSERT pg_temp.rxsync('c3', 'CLI-6', 'No ar', true) = 'seguir', 'a pergunta pelo código da clínica';
  -- O outro número que é contato da prospecção: vira cliente e recebe; com a frente parada, conta no resumo, sem esperar à toa.
  DELETE FROM ml.retomadas WHERE contato_id = o; UPDATE ml.contatos SET papel_negocio = 4 WHERE id = o;
  PERFORM pg_temp.evento(11, 'cliente.golive', '6', NULL, 'CLI-6', d, '0', true);
  ASSERT (SELECT papel_negocio = 2 FROM ml.contatos WHERE id = o) AND EXISTS (SELECT 1 FROM ml.passagens_de_papel WHERE contato_id = o AND de = 4 AND para = 2), 'continuou como prospecção';
  UPDATE ml.retomadas SET texto_fixo_em = now() WHERE contato_id = o;
  ASSERT pg_temp.rxsync('c3', 'CLI-6', 'No ar', true) = 'seguir', 'a RXSync não foi perguntada pelo contato da prospecção';
  UPDATE ml.missoes SET da_empresa = true, frente_id = NULL WHERE id = ml.missao_permanente('rxsync');
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c3') = '{}' AND ml.outro_numero_da_pessoa('CLI-6') IS NULL, 'a frente parada';
  UPDATE ml.missoes SET da_empresa = false WHERE id = ml.missao_permanente('rxsync');
  -- 6. Desligado com a vez aberta: não sai.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.teste_abertura';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c3') = '{}' AND (SELECT motivo = 'desligada' FROM ml.retomadas WHERE contato_id = o), 'saiu desligado';
END
$t$;
ROLLBACK;
