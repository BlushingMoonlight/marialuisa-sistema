-- Teste: os textos aprovados pelo Jean para os leads quentes da RXSync (sql/280; DEC-531; trava 163). O touch point nasce
-- construído e desligado, e desligado nada muda; ligado, cada momento manda o texto palavra por palavra, num balão, sem a
-- IA, uma vez; só a saudação, o nome e a data mudam; sem as boas-vindas e sem o aviso de conta parada em dobro; e tudo o que
-- segura a iniciativa dela segura os textos. Dados inventados.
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
-- O teste 1 do horário usa a função de verdade; os outros, a hora comercial fingida.
-- O calendário de verdade (o testar_banco.sh o deixa desligado nos outros testes).
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT ml.dia_sem_iniciativa_de_verdade(p_dia) $$;
DO $h$
BEGIN
  ASSERT ml.hora_do_texto_fixo('2026-12-23 09:00-03') AND ml.hora_do_texto_fixo('2026-12-23 17:59-03'), 'dia útil';
  ASSERT NOT ml.hora_do_texto_fixo('2026-12-23 07:59-03') AND NOT ml.hora_do_texto_fixo('2026-12-23 18:00-03'), 'fora das 8h às 18h';
  ASSERT NOT ml.hora_do_texto_fixo('2026-12-24 10:00-03') AND NOT ml.hora_do_texto_fixo('2026-12-25 10:00-03')
     AND NOT ml.hora_do_texto_fixo('2026-12-31 10:00-03') AND NOT ml.hora_do_texto_fixo('2027-01-01 10:00-03'), 'os quatro dias';
  ASSERT NOT ml.hora_do_texto_fixo('2026-12-26 10:00-03') AND NOT ml.hora_do_texto_fixo('2026-12-27 10:00-03'), 'fim de semana';
  ASSERT NOT ml.hora_do_texto_fixo('2027-04-21 10:00-03') AND ml.hora_do_texto_fixo('2026-12-28 10:00-03'), 'feriado e a volta';
END
$h$;
DO $n$
DECLARE x text;
BEGIN
  FOREACH x IN ARRAY ARRAY['Dr', 'Dr.', 'Doutor', 'Dra', 'Policlínica Inventada', 'Uniodonto', 'Podologia Inventada', 'Veterinária', 'Barbearia do Zé', 'Salão da Bia',
      'Não quero', 'Bom dia', 'Clínica Sorriso', 'OdontoVida', 'Sofia assistente virtual', 'Atendimento', '', 'Quem deixou o telefone no site da RXSync', 'A. Silva', 'João123'] LOOP
    ASSERT ml.nome_no_texto_fixo(x, NULL) = '', 'não é nome de gente: ' || x;
  END LOOP;
  ASSERT ml.nome_no_texto_fixo('Dr. José Inventado', NULL) = 'José' AND ml.nome_no_texto_fixo('DRA. ÉRICA', NULL) = 'Érica' AND ml.nome_no_texto_fixo('admilson', NULL) = 'Admilson'
     AND ml.nome_no_texto_fixo('Ana Inventada', 'outra empresa') = 'Ana' AND ml.nome_no_texto_fixo('Bela Forma', 'bela forma') = '', 'o nome de gente';
END
$n$;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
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

DO $t$
DECLARE v bigint; k bigint; r record; x record; sau text; dia text; lim text; mis bigint; i int;
BEGIN
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.textos_fixos'), 'nasce construído e desligado (trava 87)';
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo)
  VALUES ('rxsync', encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.ficha', 'rxsync.mini_teste', 'rxsync.demonstracao', 'rxsync.retomada', 'rxsync.onboarding', 'rxsync.teste_acabando', 'rxsync.conhecimento', 'rxsync.checkin', 'rxsync.whatsapp_caiu', 'rxsync.estado');
  mis := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = mis;
  sau := CASE WHEN extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo') < 12 THEN 'bom dia'
              WHEN extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo') < 18 THEN 'boa tarde' ELSE 'boa noite' END;

  -- 1. Desligado, nada muda: a vez é a de sempre, as boas-vindas abrem e nenhum texto sai.
  PERFORM pg_temp.evento(1, 'mini_teste.concluido', '1', NULL, 'mt-1');
  PERFORM pg_temp.evento(2, 'ficha.concluida', '2', 'Bia Inventada', 'CLI-2');
  ASSERT ml.textos_fixos_a_enfileirar() = 0, 'desligado, algo foi à fila';
  ASSERT (SELECT count(*) FROM ml.retomadas WHERE texto_fixo IS NULL AND proximo_em < 'infinity') = 2, 'desligado, as vezes mudaram';

  -- 2. Ligar não manda nada a quem já estava parado.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.textos_fixos';
  ASSERT ml.textos_fixos_a_enfileirar() = 0, 'ligar mandou texto a quem já esperava';

  -- 3. O mini teste: na hora, inteiro, num balão, sem passar pela IA e uma vez só.
  PERFORM pg_temp.evento(3, 'mini_teste.concluido', '3', NULL, 'mt-3');
  ASSERT (SELECT texto_fixo = 'mini_teste' AND proximo_em = 'infinity' FROM ml.retomadas ORDER BY id DESC LIMIT 1), 'a vez não foi marcada';
  -- A conversa da empresa com a frente parada espera, sem perder a vez (DEC-585: sem este caso, a trava podia sumir sem ninguém notar).
  -- Sem os gatilhos, que já pausariam a missão: aqui é a conferência de dentro.
  ALTER TABLE ml.missoes DISABLE TRIGGER USER; UPDATE ml.missoes SET da_empresa = true WHERE id = mis;
  ASSERT ml.textos_fixos_a_enfileirar() = 0 AND pg_temp.textos('3') = '{}', 'o texto entrou na fila com a frente parada';
  ASSERT (SELECT estado IN ('esperando', 'ativa') FROM ml.retomadas ORDER BY id DESC LIMIT 1), 'a frente parada acabou com a vez';
  UPDATE ml.missoes SET da_empresa = false WHERE id = mis; ALTER TABLE ml.missoes ENABLE TRIGGER USER;
  FOR i IN 1..3 LOOP PERFORM ml.textos_fixos_a_enfileirar(); END LOOP;
  ASSERT pg_temp.textos('3') = ARRAY['Oi, ' || sau || ', aqui é a Maria, da RXSync. Vi que você fez o teste no site, me conta como foi?'], 'o texto do mini teste: ' || pg_temp.textos('3')::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(50) f JOIN ml.retomadas q ON q.id = f.retomada_id WHERE f.acao = 'contato' AND q.texto_fixo IS NOT NULL), 'a vez marcada foi à IA';

  -- 4. O cadastro parado: meia hora depois, e só um texto.
  PERFORM pg_temp.evento(4, 'ficha.iniciada', '4', 'CAIO INVENTADO', 'CLI-4');
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('4') = '{}', 'o cadastro parado saiu antes da meia hora';
  ASSERT (ml.vez_no_lead((SELECT max(id) FROM ml.retomadas))->>'vezes') = '1', 'o aviso do lead promete mais de uma vez';
  UPDATE ml.retomadas SET texto_fixo_em = now() WHERE id = (SELECT max(id) FROM ml.retomadas);
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('4') = ARRAY['Oi Caio, ' || sau || ', aqui é a Maria, da RXSync. Vi que você começou o cadastro no nosso site e não chegou a terminar. Ficou alguma dúvida em que eu possa ajudar?'], 'o do cadastro: ' || pg_temp.textos('4')::text;

  -- 5. Quem termina o cadastro antes do texto não o recebe; no lugar das boas-vindas, a conta sem o WhatsApp, 1 hora depois,
  --    e só com a RXSync confirmando agora, pelo código da clínica (a pessoa tinha feito o mini teste antes).
  PERFORM pg_temp.evento(5, 'ficha.iniciada', '5', 'Davi Inventado', 'CLI-5');
  UPDATE ml.contatos SET ref_externa = 'mt-5' WHERE numero_hmac = repeat('5', 64);
  PERFORM pg_temp.evento(6, 'ficha.concluida', '5', 'Davi Inventado', 'CLI-5');
  UPDATE ml.retomadas SET texto_fixo_em = now() WHERE texto_fixo = 'cadastro_parado';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('5') = '{}', 'escreveu a quem concluiu, ou antes de 1 hora';
  SELECT q.* INTO r FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('5', 64) AND q.gatilho = 'ficha.concluida';
  ASSERT r.texto_fixo = 'conta_sem_whatsapp' AND r.texto_fixo_em > now() + interval '50 minutes', 'a hora do cadastro concluído';
  -- A RXSync avisa que ela não conectou: vale a vez nova, e só ela.
  PERFORM pg_temp.evento(7, 'onboarding.parado', '5', 'Clínica Sorriso Inventado', 'CLI-5', '{"etapa": "conectar_whatsapp", "dias_parado": 0}');
  UPDATE ml.contatos SET nome = 'Clínica Sorriso Inventado' WHERE numero_hmac = repeat('5', 64);
  ASSERT (SELECT count(*) FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('5', 64) AND q.estado IN ('esperando', 'ativa')) = 1, 'duas vezes abertas para a mesma conta';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('5') = '{}', 'saiu sem a RXSync confirmar';
  ASSERT pg_temp.rxsync('5', 'CLI-5', 'Em implantação', false) = 'seguir', 'a conta sem o WhatsApp';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('5') = ARRAY['Oi, ' || sau || ', aqui é a Maria, da RXSync. Sua conta tá pronta e falta conectar o WhatsApp da clínica. Quer que eu te passe o passo a passo por aqui?'], 'o da conta: ' || pg_temp.textos('5')::text;

  -- 6. O do 3º dia e outro aviso não repetem; quem parou antes de conectar segue como antes; quem conectou ou cancelou, nada.
  PERFORM pg_temp.evento(8, 'onboarding.parado', '5', 'Davi Inventado', 'CLI-5', '{"etapa": "Em teste", "dias_parado": 3}');
  PERFORM pg_temp.evento(9, 'onboarding.parado', '5', 'Davi Inventado', 'CLI-5', '{"etapa": "conectar_whatsapp", "dias_parado": 3}');
  ASSERT (SELECT count(*) FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('5', 64) AND q.gatilho = 'onboarding.parado') = 1, 'o aviso da conta parada abriu em dobro';
  PERFORM pg_temp.evento(10, 'onboarding.parado', '6', 'Eva Inventada', 'CLI-6', '{"etapa": "Aguardando dados", "dias_parado": 15}');
  ASSERT (SELECT texto_fixo IS NULL FROM ml.retomadas ORDER BY id DESC LIMIT 1), 'o contrato parado mudou';
  PERFORM pg_temp.evento(11, 'onboarding.parado', '7', 'Fabio Inventado', 'CLI-7', '{"etapa": "conectar_whatsapp", "dias_parado": 0}');
  ASSERT pg_temp.rxsync('7', 'CLI-7', 'No ar', true) = 'ja_voltou', 'já conectou';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('7') = '{}', 'pediu para conectar a quem já conectou';

  -- 7. O teste acabando, com a data em dia e mês; depois do dia, com o WhatsApp fora do ar, pago ou cancelado, não sai.
  dia := to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 2, 'YYYY-MM-DD'); lim := to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 2, 'DD/MM');
  PERFORM pg_temp.evento(12, 'teste.acabando', '8', 'Gil Inventado', 'CLI-8', jsonb_build_object('termina_em', dia));
  ASSERT pg_temp.rxsync('8', 'CLI-8', 'Em teste', true) = 'seguir', 'o teste em curso';
  ASSERT (SELECT proximo_em = 'infinity' FROM ml.retomadas ORDER BY id DESC LIMIT 1), 'a resposta da RXSync devolveu a vez à IA';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('8') = ARRAY['Oi Gil, ' || sau || ', aqui é a Maria, da RXSync. Seu teste vai até ' || lim || ' e nada é cobrado sozinho. Como foi a assistente com os pacientes até aqui?'], 'o do fim do teste: ' || pg_temp.textos('8')::text;
  PERFORM pg_temp.evento(13, 'teste.acabando', '9', 'Hugo Inventado', 'CLI-9', jsonb_build_object('termina_em', to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date - 1, 'YYYY-MM-DD')));
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('9') = '{}' AND (SELECT motivo FROM ml.retomadas ORDER BY id DESC LIMIT 1) = 'prazo', 'saiu depois do fim do teste';
  PERFORM pg_temp.evento(14, 'teste.acabando', 'a', 'Iara Inventada', 'CLI-A', jsonb_build_object('termina_em', dia));
  ASSERT pg_temp.rxsync('a', 'CLI-A', 'Em teste', false) = 'fora_do_ar', 'o WhatsApp fora do ar';
  PERFORM pg_temp.evento(15, 'teste.acabando', 'b', 'Joel Inventado', 'CLI-B', jsonb_build_object('termina_em', dia));
  ASSERT pg_temp.rxsync('b', 'CLI-B', 'Em teste', true, '{"cancelamento_pedido": true}') = 'ja_saiu', 'cancelou pela Central';
  -- O primeiro pagamento para o texto, também sem telefone; e, sem telefone, o número que ela tem é o da assistente.
  PERFORM pg_temp.evento(16, 'teste.acabando', '9e', 'Kelly Inventada', 'CLI-K', jsonb_build_object('termina_em', dia));
  PERFORM pg_temp.evento(17, 'cliente.pagou', '9e', 'Kelly Inventada', 'CLI-K', jsonb_build_object('pago_em', dia || 'T10:00:00-03:00', 'plano', NULL));
  ASSERT (SELECT q.motivo = 'resolvido' AND c.numero_da_assistente_em IS NULL FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.ref_clinica = 'CLI-K'), 'o pagamento não parou o texto';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('a') = '{}' AND pg_temp.textos('b') = '{}' AND pg_temp.textos('9e') = '{}', 'saiu fora do ar, cancelado ou pago';

  -- 7a. As 48 horas do caso não acabam com o texto do fim do teste antes do último dia; e um outro caso continua acabando.
  PERFORM pg_temp.evento(18, 'teste.acabando', '9f', 'Otto Inventado', 'CLI-O', jsonb_build_object('termina_em', to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date, 'YYYY-MM-DD')));
  UPDATE ml.retomadas SET evento_em = now() - interval '50 hours' WHERE texto_fixo_ref = 'CLI-O';
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado IN ('esperando', 'ativa') FROM ml.retomadas WHERE texto_fixo_ref = 'CLI-O'), 'acabou antes do fim do teste';
  UPDATE ml.retomadas SET detalhe = jsonb_build_object('termina_em', '2020-01-01') WHERE texto_fixo_ref = 'CLI-O';
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT motivo = 'prazo' FROM ml.retomadas WHERE texto_fixo_ref = 'CLI-O'), 'não acabou depois do fim do teste';
  -- Quem concluiu antes de ligar (o caso 2) tem as boas-vindas: o texto da conta não sai em dobro.
  PERFORM pg_temp.evento(19, 'onboarding.parado', '2', 'Bia Inventada', 'CLI-2', '{"etapa": "conectar_whatsapp", "dias_parado": 0}');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('2', 64) AND q.gatilho = 'onboarding.parado'), 'boas-vindas e texto da conta em dobro';

  -- 7b. O número da assistente: o aviso sem telefone para o que esperava, e nada mais abre para esse número.
  PERFORM pg_temp.evento(30, 'onboarding.parado', '0', 'Nina Inventada', 'CLI-N', '{"etapa": "conectar_whatsapp"}');
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, aberta)
  SELECT c.pessoa_id, ml.tipo_do_negocio('rxsync'), c.id, true FROM ml.contatos c WHERE c.ref_clinica = 'CLI-N'
  ON CONFLICT DO NOTHING;
  UPDATE ml.relacoes SET aberta = true, retornos_parados = false, contato_id = (SELECT id FROM ml.contatos WHERE ref_clinica = 'CLI-N') WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE ref_clinica = 'CLI-N');
  PERFORM pg_temp.evento(31, 'cliente.golive', '0', 'Nina Inventada', 'CLI-N', jsonb_build_object('golive_em', to_char(now(), 'YYYY-MM-DD'), 'conectado_em', '2026-12-22T10:00:00-03:00'), '0', true);
  ASSERT (SELECT c.numero_da_assistente_em IS NOT NULL AND q.motivo = 'resolvido' FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.ref_clinica = 'CLI-N'), 'o go-live sem telefone';
  ASSERT (SELECT bool_and(retornos_parados) FROM ml.relacoes WHERE contato_id = (SELECT id FROM ml.contatos WHERE ref_clinica = 'CLI-N')), 'os retornos ao número da assistente seguem';
  PERFORM pg_temp.evento(32, 'teste.acabando', '0', 'Nina Inventada', 'CLI-N', jsonb_build_object('termina_em', dia), '0', true);
  ASSERT (SELECT motivo FROM ml.api_eventos ORDER BY id DESC LIMIT 1) = 'so_numero_da_assistente', 'a conta com um número só';
  PERFORM pg_temp.evento(33, 'mini_teste.concluido', '0', NULL, 'mt-n');
  ASSERT (SELECT count(*) FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('0', 64)) = 1, 'abriu uma vez para o número da assistente';
  -- A pessoa que já conversa com ela por outro número recebe por ele.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, pessoa_id)
  SELECT missao_id, tipo, 'Nina Inventada', '5511934' || '572' || '999', repeat('c1', 32), origem, origem_detalhe, base_legal, 'respondeu', true, marca, papel_negocio, pessoa_id FROM ml.contatos WHERE ref_clinica = 'CLI-N' RETURNING id INTO k;
  UPDATE ml.contatos SET pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE ref_clinica = 'CLI-N') WHERE id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, repeat('c1', 32), 'entrada', 'oi', 'recebida', now() - interval '3 days');
  -- Ela tinha chegado antes por outra entrada: o código dela é outro, e a pergunta vai pelo da clínica.
  UPDATE ml.contatos SET ref_externa = 'mt-99' WHERE id = k;
  -- O Jean parou os retornos: o texto espera; a parada pelo número da assistente não conta como dele.
  UPDATE ml.relacoes SET parados_pela_assistente_em = NULL WHERE retornos_parados AND pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  PERFORM pg_temp.evento(34, 'teste.acabando', '0', 'Nina Inventada', 'CLI-N', jsonb_build_object('termina_em', dia), '0', true);
  ASSERT (SELECT contato_id = k AND texto_fixo = 'teste_acabando' AND texto_fixo_ref = 'CLI-N' FROM ml.retomadas ORDER BY id DESC LIMIT 1), 'o outro número da pessoa';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas ORDER BY id DESC LIMIT 1), 'passou por cima da parada do Jean';
  UPDATE ml.relacoes SET parados_pela_assistente_em = now() WHERE retornos_parados AND pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  ASSERT pg_temp.rxsync('c1', 'CLI-N', 'Em teste', true) = 'seguir', 'a pergunta pelo outro número';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT cardinality(pg_temp.textos('c1')) = 1, 'o texto não saiu pelo outro número';
  -- O pagamento, também sem telefone: tira o texto da fila, e o número da pessoa continua dela, com os retornos.
  UPDATE ml.contatos SET ref_externa = NULL WHERE id = k;
  PERFORM pg_temp.evento(36, 'teste.acabando', '0', 'Nina Inventada', 'CLI-N', jsonb_build_object('termina_em', dia), '0', true);
  UPDATE ml.relacoes SET contato_id = k, aberta = true, retornos_parados = false, parados_pela_assistente_em = NULL WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  PERFORM pg_temp.evento(37, 'cliente.pagou', '0', 'Nina Inventada', 'CLI-N', '{}', '0', true);
  ASSERT pg_temp.textos('c1') = '{}', 'pagou, e o texto ficou na fila';
  ASSERT (SELECT ref_externa IS NULL AND ref_clinica IS NULL AND numero_da_assistente_em IS NULL FROM ml.contatos WHERE id = k), 'o número da pessoa virou o da assistente';
  ASSERT (SELECT bool_and(NOT retornos_parados) FROM ml.relacoes WHERE contato_id = k), 'os retornos da pessoa pararam';
  DELETE FROM ml.retomadas WHERE contato_id = k;
  -- O aviso seguinte com o telefone diz que o número é da pessoa de novo.
  PERFORM pg_temp.evento(35, 'cliente.pagou', '0', 'Nina Inventada', 'CLI-N', '{}');
  ASSERT (SELECT bool_and(numero_da_assistente_em IS NULL) FROM ml.contatos WHERE numero_hmac = repeat('0', 64)), 'o número não voltou a ser da pessoa';
  ASSERT (SELECT count(*) = 0 FROM ml.relacoes WHERE parados_pela_assistente_em IS NOT NULL), 'a marca da parada ficou';

  -- 7c. O outro número é de outra pessoa no CRM (achado pelo e-mail): os retornos do número da assistente param, e não trocam.
  PERFORM pg_temp.evento(40, 'onboarding.parado', '7a', 'Rita Inventada', 'CLI-R', '{"etapa": "conectar_whatsapp"}');
  UPDATE ml.contatos SET email = 'rita280@exemplo.com' WHERE ref_clinica = 'CLI-R' RETURNING id INTO v;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, email)
  SELECT missao_id, tipo, 'Rita Inventada', '5511934' || '572' || '998', repeat('c2', 32), origem, origem_detalhe, base_legal, 'respondeu', true, marca, papel_negocio, email FROM ml.contatos WHERE id = v RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, repeat('c2', 32), 'entrada', 'oi', 'recebida', now() - interval '3 days');
  ASSERT (SELECT count(DISTINCT pessoa_id) FROM ml.contatos WHERE id IN (v, k)) = 2, 'são duas pessoas no CRM';
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, aberta) SELECT c.pessoa_id, ml.tipo_do_negocio('rxsync'), c.id, true FROM ml.contatos c WHERE c.id IN (v, k)
  ON CONFLICT (pessoa_id, tipo) DO UPDATE SET contato_id = EXCLUDED.contato_id, aberta = true, retornos_parados = false;
  PERFORM pg_temp.evento(41, 'teste.acabando', '7a', NULL, 'CLI-R', jsonb_build_object('termina_em', dia), '0', true);
  ASSERT (SELECT retornos_parados AND parados_pela_assistente_em IS NOT NULL AND contato_id = v FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = v)), 'os retornos seguem para o número da assistente';
  ASSERT (SELECT NOT retornos_parados AND contato_id = k FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k)), 'os da outra pessoa mudaram';
  ASSERT ml.outro_numero_da_pessoa('CLI-R') = k AND EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND texto_fixo = 'teste_acabando'), 'o outro número';
  -- A parada pelo número da assistente não segura o texto; a do Jean, a do "não" ou a do robô feitas depois seguram.
  UPDATE ml.relacoes SET retornos_parados = true, parados_pela_assistente_em = now(), parados_pelo_jean_em = now() WHERE contato_id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas WHERE contato_id = k), 'passou por cima da parada do Jean feita depois';
  UPDATE ml.relacoes SET parados_pelo_jean_em = NULL, parados_pelo_nao_em = now() WHERE contato_id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas WHERE contato_id = k), 'passou por cima do "não"';
  UPDATE ml.relacoes SET parados_pelo_nao_em = NULL, parados_por_robo_em = now() WHERE contato_id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas WHERE contato_id = k), 'passou por cima da parada pelo robô';
  UPDATE ml.relacoes SET parados_por_robo_em = NULL WHERE contato_id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT (SELECT estado_rxsync = 'esperando' FROM ml.retomadas WHERE contato_id = k), 'a parada pela assistente segurou o texto da pessoa';
  DELETE FROM ml.retomadas WHERE contato_id = k;
  -- O pedido num contato da conta vale para o outro número: em qualquer um dos dois.
  FOR i IN 1..2 LOOP
    UPDATE ml.contatos SET segurada_em = now() WHERE id = CASE i WHEN 1 THEN v ELSE k END;
    ASSERT ml.outro_numero_da_pessoa('CLI-R') IS NULL, 'a conversa segurada, ' || i;
    UPDATE ml.contatos SET segurada_em = NULL, pausado_em = CASE WHEN id = CASE i WHEN 1 THEN v ELSE k END THEN now() END WHERE id IN (v, k);
    ASSERT ml.outro_numero_da_pessoa('CLI-R') IS NULL, 'a conversa pausada, ' || i;
    UPDATE ml.contatos SET pausado_em = NULL, so_responder = (id = CASE i WHEN 1 THEN v ELSE k END) WHERE id IN (v, k);
    ASSERT ml.outro_numero_da_pessoa('CLI-R') IS NULL, 'quem só pediu a resposta, ' || i;
    UPDATE ml.contatos SET so_responder = false WHERE id IN (v, k);
    INSERT INTO ml.nao_responder (numero_hmac, final_numero) SELECT numero_hmac, '0000' FROM ml.contatos WHERE id = CASE i WHEN 1 THEN v ELSE k END;
    ASSERT ml.outro_numero_da_pessoa('CLI-R') IS NULL, 'o não responde, ' || i;
    DELETE FROM ml.nao_responder WHERE numero_hmac IN (SELECT numero_hmac FROM ml.contatos WHERE id IN (v, k));
    INSERT INTO ml.bloqueios (numero_hmac) SELECT numero_hmac FROM ml.contatos WHERE id = CASE i WHEN 1 THEN v ELSE k END;
    ASSERT ml.outro_numero_da_pessoa('CLI-R') IS NULL, 'o "pare", ' || i;
    DELETE FROM ml.bloqueios WHERE numero_hmac IN (SELECT numero_hmac FROM ml.contatos WHERE id IN (v, k));
  END LOOP;
  ASSERT ml.outro_numero_da_pessoa('CLI-R') = k, 'sem pedido nenhum, o outro número volta a valer';

  -- 8. O que segura: a resposta para; a conversa segurada, os retornos parados, a escalada aberta e a conversa de agora
  --    esperam; o "pare", o "não responde" e quem só pediu a resposta param.
  PERFORM pg_temp.evento(20, 'onboarding.parado', 'c', 'Lia Inventada', 'CLI-C', '{"etapa": "conectar_whatsapp"}');
  k := (SELECT id FROM ml.contatos WHERE numero_hmac = repeat('c', 64));
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c') = '{}', 'saiu com a conversa segurada';
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'perguntar', 'pergunta');
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c') = '{}', 'saiu com uma pergunta esperando o Jean';
  DELETE FROM ml.escaladas WHERE contato_id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, repeat('c', 64), 'entrada', 'já volto', 'recebida', now() - interval '20 minutes');
  UPDATE ml.retomadas SET evento_em = now() - interval '10 minutes' WHERE contato_id = k;
  UPDATE ml.contatos SET ref_clinica = 'CLI-C' WHERE id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c') = '{}', 'saiu no meio da conversa';
  -- A conta sem o WhatsApp espera 24 horas de silêncio (DEC-539).
  UPDATE ml.mensagens SET criada_em = now() - interval '23 hours' WHERE contato_id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c') = '{}' AND (SELECT count(*) = 0 FROM ml.retomadas WHERE contato_id = k AND estado_rxsync = 'esperando'), 'saiu antes de 24 horas de silêncio';
  UPDATE ml.mensagens SET criada_em = now() - interval '25 hours' WHERE contato_id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.rxsync('c', 'CLI-C', 'Em implantação', false) = 'seguir', 'depois do silêncio, a pergunta';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT cardinality(pg_temp.textos('c')) = 1, 'não saiu depois do silêncio';
  PERFORM pg_temp.evento(21, 'mini_teste.concluido', 'd', NULL, 'mt-d', '{}', '10 minutes');
  k := (SELECT id FROM ml.contatos WHERE numero_hmac = repeat('d', 64));
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat('d', 64), 'entrada', 'oi', 'recebida');
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('d') = '{}' AND (SELECT motivo FROM ml.retomadas WHERE contato_id = k) = 'respondeu', 'escreveu a quem já respondeu';
  PERFORM pg_temp.evento(22, 'mini_teste.concluido', 'e', NULL, 'mt-e');
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (repeat('e', 64));
  PERFORM pg_temp.evento(23, 'mini_teste.concluido', 'f', NULL, 'mt-f');
  UPDATE ml.contatos SET so_responder = true WHERE numero_hmac = repeat('f', 64);
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('e') = '{}' AND pg_temp.textos('f') = '{}', 'escreveu a quem saiu ou só pediu a resposta';

  -- 9. O 22 manda igual ao aprovado: a limpeza, o tom, a conferência de venda e a de saída não mudam nem seguram.
  FOR x IN SELECT * FROM ml.fila_para_enviar(50, '{}') LOOP
    ASSERT x.acao = 'enviar', 'o texto aprovado não saiu: ' || x.acao || ' ' || COALESCE(x.motivo, '');
  END LOOP;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida' AND estado = 'na_fila' AND iniciativa = 'retomada' AND parte_de IS NULL) = 5
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE parte_de IS NOT NULL), 'os cinco textos, cada um num balão';
  FOR x IN SELECT DISTINCT t FROM unnest(ARRAY['mini_teste', 'cadastro_parado', 'conta_sem_whatsapp', 'teste_acabando']) m,
             LATERAL (SELECT ml.montar_texto_fixo(m, 'Ana Inventada', NULL, '2026-12-30', now()) AS t) y LOOP
    ASSERT ml.limpar_tom(ml.limpar_sinais(x.t)) = x.t, 'a limpeza muda o texto aprovado: ' || x.t;
  END LOOP;
  -- A saudação com o nome troca pela hora do envio, e o nome fica.
  ASSERT ml.saudacao_da_hora('Oi Ana, bom dia, aqui é a Maria', '2026-12-23 15:00-03') = 'Oi Ana, boa tarde, aqui é a Maria', 'a saudação com o nome';
  ASSERT ml.saudacao_da_hora('Oi, tudo certo. Bom dia pra você', '2026-12-23 15:00-03') = 'Oi, tudo certo. Bom dia pra você', 'o meio do texto não muda';

  -- 10. Fora do horário, o que estava na fila volta a esperar; desligado, sai da fila e acaba.
  CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT false';
  UPDATE ml.mensagens SET tentou_em = NULL, enviando_em = NULL WHERE estado = 'na_fila';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('3') = '{}' AND (SELECT q.estado = 'ativa' AND q.passo = 0 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('3', 64)), 'não voltou a esperar o dia útil';
  CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT cardinality(pg_temp.textos('3')) = 1, 'não saiu no dia útil';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.textos_fixos';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('3') = '{}' AND (SELECT motivo FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('3', 64)) = 'desligada', 'desligado, o texto ficou na fila';
END
$t$;
ROLLBACK;
