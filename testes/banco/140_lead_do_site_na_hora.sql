-- Teste: o lead dos sites na hora (sql/140, DEC-350 a DEC-352, trava 109). Um lead inventado do chat do site vira
-- contato com o número e lead quente no CRM; a conversa abre já, e o Jean recebe um aviso só (o lead novo, sem o aviso
-- do começo da vez); o pedido de demonstração abre na hora, sem aviso do começo; o cadastro parado abre a vez meia hora
-- depois, escreve 2 vezes (a 2ª, 24 horas depois, no teste 201; DEC-433) e para quando a ficha é concluída; o lead sem reunião marcada não vira pergunta ao Jean. Dados
-- inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; l jsonb; x record; mp bigint; k1 bigint; k2 bigint; k3 bigint; v bigint; n integer;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-140', 'UTF8')), 'hex');
  tel1 text := '5511934' || '140' || '001'; tel2 text := '5511934' || '140' || '002'; tel3 text := '5511934' || '140' || '003';
  h1 text := encode(sha256('lead140a'::bytea), 'hex'); h2 text := encode(sha256('lead140b'::bytea), 'hex');
  h3 text := encode(sha256('lead140c'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  -- As entradas do site ligadas, como estão em produção desde 05/12 e 06/12 (o rxsync.retomada também).
  UPDATE ml.touch_points SET ligado = true
  WHERE nome IN ('rxsync.tudo', 'rxsync.chat', 'rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada');
  mp := ml.missao_permanente('rxsync');
  -- A janela de todos os dias e horas, para a vez poder sair no teste.
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;

  -- 1. O lead do chat do site: o contato com o número, o lead quente no CRM, a conversa aberta já.
  ev := jsonb_build_object('versao', 1, 'evento_id', '7a7e1c2a-9d1f-4c55-8c1e-000000140001', 'tipo', 'chat.iniciado',
          'ocorrido_em', agora, 'ref_externa', 'CHAT-140', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada do Chat', 'telefone', tel1),
          'origem', jsonb_build_object('canal', 'chat', 'pagina', '/'),
          'consentimento', jsonb_build_object('base_legal', 'pedido_do_titular', 'texto_versao', 'v1'),
          'dados', jsonb_build_object('duvida', 'A assistente manda lembrete?'));
  r := ml.api_receber_evento(chave_rx, ev, 400, h1);
  ASSERT r->>'codigo' = '202', 'o evento do chat: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1 AND marca = 'rxsync';
  ASSERT k1 IS NOT NULL, 'o lead do chat não virou contato';
  ASSERT (SELECT numero = tel1 AND pessoa_id IS NOT NULL FROM ml.contatos WHERE id = k1), 'o número não ficou no contato, ou a pessoa fora do CRM';
  ASSERT (SELECT r2.etapa = 'lead' AND ml.temperatura(r2.etapa, r2.ultima_resposta_em) = 'quente'
          FROM ml.relacoes r2 JOIN ml.contatos k ON k.pessoa_id = r2.pessoa_id WHERE k.id = k1 LIMIT 1),
         'o lead do chat não está quente no CRM';
  ASSERT (SELECT estado = 'ativa' FROM ml.retomadas WHERE contato_id = k1 AND gatilho = 'chat.iniciado'), 'a conversa do chat não abriu';
  ASSERT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c JOIN ml.retomadas rt ON rt.id = c.retomada_id WHERE rt.contato_id = k1),
         'o chat não foi ao 21 para responder';

  -- 2. Um aviso só ao Jean: o lead novo uma vez; confirmado, não volta (o 93 confirma depois do 30, trava 91).
  l := ml.leads_para_avisar();
  ASSERT jsonb_array_length(l) = 1 AND l->0->>'evento' = 'lead_novo', 'o aviso do lead: ' || l::text;
  PERFORM ml.leads_avisados(jsonb_build_array(l->0->>'lead_id'));
  UPDATE ml.leads_novos SET reservado_em = now() - interval '11 minutes';
  ASSERT jsonb_array_length(ml.leads_para_avisar()) = 0, 'o aviso do lead se repetiu';
  -- A vez da conversa não manda outro aviso ao Jean (o começo).
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'aviso' AND f.contato_id = k1), 'o chat mandou um segundo aviso';

  -- 3. O pedido de demonstração: a vez abre ativa, na hora, sem aviso do começo, e sai já.
  ev := jsonb_build_object('versao', 1, 'evento_id', '7a7e1c2a-9d1f-4c55-8c1e-000000140002', 'tipo', 'formulario.enviado',
          'ocorrido_em', agora, 'ref_externa', 'DEM-140', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada da Demonstração', 'telefone', tel2),
          'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/demonstracao.html'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora));
  r := ml.api_receber_evento(chave_rx, ev, 400, h2);
  ASSERT r->>'codigo' = '202', 'o evento da demonstração: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2 AND marca = 'rxsync';
  ASSERT (SELECT comeca_em <= now() AND proximo_em <= now() FROM ml.retomadas WHERE contato_id = k2),
         'a demonstração não abriu na hora';
  l := ml.leads_para_avisar();
  ASSERT jsonb_array_length(l) = 1 AND (l->0->>'detalhe')::jsonb->'vez'->>'gatilho' = 'formulario.enviado', 'o aviso do lead sem a vez: ' || l::text;
  PERFORM ml.leads_avisados(jsonb_build_array(l->0->>'lead_id'));
  n := 0;
  FOR x IN SELECT * FROM ml.retomadas_a_fazer(5) LOOP
    ASSERT NOT (x.acao = 'aviso' AND x.contato_id = k2), 'a demonstração mandou um segundo aviso';
    IF x.acao = 'contato' AND x.contato_id = k2 THEN n := n + 1; END IF;
  END LOOP;
  ASSERT n = 1, 'a vez da demonstração não saiu na hora';

  -- 4. O cadastro que parou no meio: a vez espera meia hora e escreve 2 vezes (DEC-433); o aviso do lead leva a vez, e o
  -- começo dela não avisa de novo.
  ev := jsonb_build_object('versao', 1, 'evento_id', '7a7e1c2a-9d1f-4c55-8c1e-000000140003', 'tipo', 'ficha.iniciada',
          'ocorrido_em', agora, 'ref_externa', 'CLI-140', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada do Cadastro', 'telefone', tel3),
          'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/contratar.html'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora));
  r := ml.api_receber_evento(chave_rx, ev, 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k3 FROM ml.contatos WHERE numero_hmac = h3 AND marca = 'rxsync';
  SELECT id INTO v FROM ml.retomadas WHERE contato_id = k3 AND gatilho = 'ficha.iniciada';
  ASSERT v IS NOT NULL, 'o cadastro parado não abriu a vez';
  ASSERT ml.vezes_do_caso('rxsync', 'ficha.iniciada') = 2, 'o cadastro parado não escreve 2 vezes';
  ASSERT (SELECT proximo_em BETWEEN now() + interval '29 minutes' AND now() + interval '31 minutes' FROM ml.retomadas WHERE id = v),
         'o cadastro parado não espera meia hora';
  l := ml.leads_para_avisar();
  ASSERT jsonb_array_length(l) = 1 AND (l->0->>'detalhe')::jsonb->'vez'->>'gatilho' = 'ficha.iniciada'
         AND ((l->0->>'detalhe')::jsonb->'vez'->>'vezes')::int = 2, 'o aviso do cadastro parado sem a vez: ' || l::text;
  PERFORM ml.leads_avisados(jsonb_build_array(l->0->>'lead_id'));
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.contato_id = k3), 'o cadastro parado saiu antes da meia hora';
  -- Passada a meia hora: sai a 1ª, e a 2ª espera 24 horas (o teste 201 segue até ela).
  UPDATE ml.retomadas SET evento_em = evento_em - interval '31 minutes', comeca_em = comeca_em - interval '31 minutes',
    proximo_em = proximo_em - interval '31 minutes' WHERE id = v;
  n := 0;
  FOR x IN SELECT * FROM ml.retomadas_a_fazer(5) LOOP
    ASSERT NOT (x.acao = 'aviso' AND x.contato_id = k3), 'o cadastro parado mandou um segundo aviso';
    IF x.acao = 'contato' AND x.contato_id = k3 THEN n := n + 1; END IF;
  END LOOP;
  ASSERT n = 1, 'o cadastro parado não saiu na meia hora';
  ASSERT (SELECT estado = 'ativa' AND passo = 1 FROM ml.retomadas WHERE id = v), 'o cadastro parado não espera a 2ª';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.contato_id = k3), 'a 2ª do cadastro parado saiu antes de 24 horas';

  -- 4b. Quem chegou pelo site e não respondeu não recebe retorno do CRM (DEC-183, DEC-351): com a base de 10 dias
  -- atrás, o que vence é só o fim, nunca um retorno; quem respondeu volta a ter o retorno de sempre (DEC-182).
  UPDATE ml.relacoes r SET retorno_base_em = now() - interval '10 days' FROM ml.contatos k
  WHERE k.pessoa_id = r.pessoa_id AND k.id IN (k1, k2, k3);
  PERFORM ml.agendar_retorno(r.id) FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id WHERE k.id IN (k1, k2, k3);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.acao = 'retorno' AND f.contato_id IN (k1, k2, k3)),
         'o lead do site sem resposta recebeu retorno do CRM: ' || (SELECT string_agg(k.id::text || '/' || r.etapa || '/' || COALESCE(r.retorno_em::text,'-') || '/' || r.retornos_feitos, ', ') FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id WHERE k.id IN (k1, k2, k3)) || ' k=' || k1 || ',' || k2 || ',' || k3;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'entrada', 'Quero saber mais.', 'recebida');
  ASSERT (SELECT ml.agendar_retorno(r.id) = ml.somar_dias_uteis(r.retorno_base_em, 2) FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
          WHERE k.id = k2 LIMIT 1), 'quem respondeu ficou sem o retorno de sempre';
  DELETE FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'entrada';

  -- 5. O lead sem reunião marcada há dias não vira pergunta ao Jean (DEC-352).
  UPDATE ml.relacoes SET atualizada_em = now() - interval '5 days' WHERE etapa = 'lead';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.perguntas_do_dia(date_trunc('week', now()) + interval '2 days 14 hours')),
         'o lead sem horário virou pergunta ao Jean';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.perguntas_crm WHERE tipo = 'horario_do_lead'), 'a pergunta horario_do_lead foi gravada';
END
$t$;
ROLLBACK;
