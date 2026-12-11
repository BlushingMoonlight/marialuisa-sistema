-- Teste: os ajustes antes de a primeira marca ligar (sql/095, DEC-285, travas 75, 91 e 92). O teto de 10 avisos de lead
-- por marca e por hora, com o resumo (um por hora, sem perder lead nenhum, com a reserva e a confirmação do grupo); um
-- aviso por pessoa (o lead leva a vez aberta, e o começo dela não avisa de novo; a vez aberta depois avisa como antes);
-- o "esquecer" limpa a fila do lead; a mesma pessoa em dois contatos da marca (a fila, os 7 dias, a vez aberta, o índice
-- único, sem pegar os casos das clínicas); e o estado da mensagem pedida que saiu da fila. Relógio relativo ao now() da
-- transação. Dados inventados.
BEGIN;
DO $t$
DECLARE
  a jsonb; d jsonb; r jsonb; x record; i integer; ids jsonb; v_res bigint; mp bigint; ka bigint; kb bigint; ret bigint; m bigint; p bigint;
  p2 bigint; p3 bigint; p4 bigint; m2 bigint; m3 bigint; m4 bigint; missao bigint; k bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-100', 'UTF8')), 'hex');
  tel1 text := '5511934' || '510' || '001'; tel2 text := '5511934' || '510' || '002'; tel3 text := '5511934' || '510' || '003';
  h1 text := encode(sha256('antes100a'::bytea), 'hex'); h2 text := encode(sha256('antes100b'::bytea), 'hex');
  h3 text := encode(sha256('antes100c'::bytea), 'hex'); h4 text := encode(sha256('antes100d'::bytea), 'hex');
  h5 text := encode(sha256('antes100e'::bytea), 'hex'); h6 text := encode(sha256('antes100f'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
  arq text := E'# Conhecimento da Maria: RXSync\n\n## A marca\n- link oficial: https://rxsync.exemplo.com.br/contratar\n\n'
    || E'## As respostas\n### Uma pergunta inventada\n- id: R-001\n- resposta: Uma resposta inventada.\n\n'
    || E'## Os modelos de mensagem\n### aviso-inventado\n- texto: Um aviso inventado para o teste.\n';
BEGIN
  -- ---------------------------------------------------------------------------------------------------------------
  -- 1. O teto: 12 leads da RXSync e 1 da AVX na mesma hora. 10 da RXSync e o da AVX avisam um por um; os 2 que passaram
  --    vão num resumo só, com o número do 11º, a contagem por entrada e quantos ela chama.
  -- ---------------------------------------------------------------------------------------------------------------
  FOR i IN 1..12 LOOP
    ASSERT ml.anotar_lead_novo('rxsync', CASE WHEN i % 2 = 0 THEN 'cadastro' ELSE 'demonstracao' END, 'pessoa-teto-' || i, 'Pessoa', NULL,
                               NULL, NULL, NULL, i = 12), 'o lead ' || i || ' não entrou';
  END LOOP;
  ASSERT ml.anotar_lead_novo('avx', 'formulario', 'pessoa-teto-avx', 'Morador', NULL, NULL, NULL, NULL, false), 'o lead da AVX não entrou';
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 12, 'os avisos: ' || jsonb_array_length(a) || ' ' || a::text;
  ASSERT (SELECT count(*) FROM jsonb_array_elements(a) e WHERE NOT ((e->>'detalhe')::jsonb ? 'resumo')) = 11, 'um por um: 10 da RXSync e 1 da AVX';
  SELECT e INTO d FROM jsonb_array_elements(a) e WHERE (e->>'detalhe')::jsonb ? 'resumo';
  v_res := (d->>'lead_id')::bigint;
  ASSERT v_res = (SELECT id FROM ml.leads_novos WHERE marca = 'rxsync' ORDER BY id OFFSET 10 LIMIT 1), 'o número do resumo é o do 11º';
  d := (d->>'detalhe')::jsonb;
  ASSERT d->>'marca' = 'RXSync' AND (d->>'n')::int = 2 AND (d->>'chama')::int = 1 AND (d->'entradas'->>'demonstracao')::int = 1
         AND (d->'entradas'->>'cadastro')::int = 1 AND NOT d ? 'nome', 'o resumo: ' || d::text;
  ASSERT (SELECT count(*) FROM ml.leads_novos WHERE resumo_de = v_res) = 2, 'o grupo do resumo';
  -- O 30 falhou no resumo: ele volta inteiro em 10 minutos, com o mesmo número; nenhum lead do grupo sai sozinho.
  ids := (SELECT jsonb_agg(e->>'lead_id') FROM jsonb_array_elements(a) e WHERE (e->>'lead_id')::bigint <> v_res);
  ASSERT ml.leads_avisados(ids) = 11, 'a confirmação dos um por um';
  ASSERT ml.leads_para_avisar() = '[]'::jsonb, 'avisou de novo o reservado';
  UPDATE ml.leads_novos SET reservado_em = now() - interval '11 minutes' WHERE resumo_de = v_res;
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 1 AND (a->0->>'lead_id')::bigint = v_res AND ((a->0->>'detalhe')::jsonb->>'n')::int = 2, 'o resumo não voltou: ' || a::text;
  ASSERT ml.leads_avisados(jsonb_build_array(v_res::text)) = 2, 'a confirmação do resumo confirma o grupo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE avisado_em IS NULL OR NOT aviso_saiu OR nome IS NOT NULL), 'os dados ficaram ou o aviso não marcou';
  -- Mais 3 na mesma hora: passaram do teto e já houve resumo na hora; esperam, registrados, sem aviso.
  FOR i IN 13..15 LOOP
    PERFORM ml.anotar_lead_novo('rxsync', 'cadastro', 'pessoa-teto-' || i, 'Pessoa', NULL, NULL, NULL, NULL, false);
  END LOOP;
  ASSERT ml.leads_para_avisar() = '[]'::jsonb, 'avisou antes de 1 hora do resumo';
  ASSERT (SELECT count(*) FROM ml.leads_novos WHERE marca = 'rxsync') = 15, 'um lead se perdeu';
  -- Uma hora depois do resumo, os 3 vão juntos noutro resumo.
  UPDATE ml.leads_novos SET resumido_em = resumido_em - interval '61 minutes' WHERE resumido_em IS NOT NULL;
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 1 AND ((a->0->>'detalhe')::jsonb->>'n')::int = 3 AND ((a->0->>'detalhe')::jsonb->'entradas'->>'cadastro')::int = 3,
    'o segundo resumo: ' || a::text;
  -- O resumo que não se confirma 5 vezes desiste, como o lead sozinho; o aviso não conta como saído.
  UPDATE ml.leads_novos SET tentativas = 5, reservado_em = now() - interval '11 minutes' WHERE resumo_de = (a->0->>'lead_id')::bigint;
  ASSERT ml.leads_para_avisar() = '[]'::jsonb, 'leu o resumo na 6ª vez';
  ASSERT (SELECT bool_and(avisado_em IS NOT NULL AND NOT aviso_saiu AND nome IS NULL) FROM ml.leads_novos WHERE resumo_de = (a->0->>'lead_id')::bigint),
    'o resumo não desistiu';
  -- A hora conta da chegada: os leads de 2 horas atrás não contam, e o próximo avisa sozinho.
  UPDATE ml.leads_novos SET recebido_em = now() - interval '2 hours';
  PERFORM ml.anotar_lead_novo('rxsync', 'chat', 'pessoa-teto-16', 'Pessoa', NULL, NULL, NULL, NULL, false);
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 1 AND NOT ((a->0->>'detalhe')::jsonb ? 'resumo'), 'o lead depois da hora: ' || a::text;
  PERFORM ml.leads_avisados(jsonb_build_array(a->0->>'lead_id'));
  DELETE FROM ml.leads_novos;  -- só os dados inventados deste teste

  -- ---------------------------------------------------------------------------------------------------------------
  -- 2. Um aviso por pessoa: o lead novo leva a vez aberta, e o começo dela não avisa de novo.
  -- ---------------------------------------------------------------------------------------------------------------
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.ficha', 'rxsync.mini_teste', 'rxsync.demonstracao', 'rxsync.retomada', 'rxsync.chat');
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.demonstracao');
  ev := jsonb_build_object('versao', 1, 'evento_id', '5b7e1c2a-9d1f-4c55-8c1e-000000001001', 'tipo', 'formulario.enviado',
          'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada', 'telefone', tel1),
          'origem', jsonb_build_object('canal', 'demonstracao', 'pagina', '/demonstracao/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora));
  r := ml.api_receber_evento(chave_rx, ev, 400, h1);
  ASSERT (r->>'codigo')::int = 202, 'o evento não entrou: ' || r::text;
  -- O 93: primeiro os eventos (a vez abre), depois os leads (o aviso leva a vez).
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO ret FROM ml.retomadas WHERE gatilho = 'formulario.enviado';
  -- Sem depender do relógio (DEC-383): o teste é o de fora da janela (o aviso sai na hora, a vez espera a janela). A
  -- janela das missões permanentes fica com todos os dias menos o de hoje, em Brasília; antes, dentro do horário
  -- comercial, a 1ª vez saía na mesma rodada e o teste caía.
  UPDATE ml.missoes SET janela = jsonb_build_object('dias', (SELECT jsonb_agg(g.n) FROM generate_series(1, 7) g(n)
                                                             WHERE g.n <> extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')))
  WHERE permanente OR id IN (SELECT k.missao_id FROM ml.contatos k JOIN ml.retomadas r ON r.contato_id = k.id);
  ASSERT ret IS NOT NULL, 'a vez não abriu';
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 1, 'o aviso do lead: ' || a::text;
  d := (a->0->>'detalhe')::jsonb;
  ASSERT d->'vez'->>'gatilho' = 'formulario.enviado' AND (d->'vez'->>'vezes')::int = 1 AND NOT (d->'vez'->>'espera')::boolean
         AND (d->>'ela_chama')::boolean, 'a vez no aviso do lead: ' || d::text;
  ASSERT (SELECT retomada_id FROM ml.leads_novos) = ret, 'a vez não ficou presa ao lead';
  -- O 61 roda antes da confirmação: o lead ainda na fila já leva a vez, e o começo não avisa.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'aviso' AND f.retomada_id = ret), 'avisou duas vezes a mesma pessoa';
  ASSERT (SELECT estado = 'ativa' AND avisada_em IS NOT NULL FROM ml.retomadas WHERE id = ret), 'a vez não começou';
  -- O 30 falhou: no reenvio, a vez continua no aviso (a avisada_em já marcada não a tira).
  UPDATE ml.leads_novos SET reservado_em = now() - interval '11 minutes';
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 1 AND (a->0->>'detalhe')::jsonb->'vez'->>'gatilho' = 'formulario.enviado', 'a vez sumiu no reenvio: ' || a::text;
  PERFORM ml.leads_avisados(jsonb_build_array(a->0->>'lead_id'));
  -- A outra pessoa: o lead dela já foi avisado (e a vez abriu depois, sem entrar nele): o começo avisa como antes.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5b7e1c2a-9d1f-4c55-8c1e-000000001002',
         'pessoa', jsonb_build_object('nome', 'Outra Inventada', 'telefone', tel2)), 400, h2);
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 1 AND NOT ((a->0->>'detalhe')::jsonb ? 'vez'), 'o lead sem vez: ' || a::text;
  PERFORM ml.leads_avisados(jsonb_build_array(a->0->>'lead_id'));
  PERFORM ml.api_trabalhar_eventos();
  SELECT r2.id INTO ret FROM ml.retomadas r2 JOIN ml.contatos k2 ON k2.id = r2.contato_id WHERE k2.numero_hmac = h2;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'aviso' AND f.retomada_id = ret) = 1, 'a vez aberta depois do lead não avisou';
  -- O lead que desistiu (o 30 nunca avisou) não segura o começo: a vez de uma terceira pessoa avisa.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5b7e1c2a-9d1f-4c55-8c1e-000000001003',
         'pessoa', jsonb_build_object('nome', 'Terceira Inventada', 'telefone', tel3)), 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  a := ml.leads_para_avisar();
  ASSERT ((a->0->>'detalhe')::jsonb ? 'vez'), 'a terceira sem a vez: ' || a::text;
  UPDATE ml.leads_novos SET avisado_em = now(), aviso_saiu = false WHERE id = (a->0->>'lead_id')::bigint;
  SELECT r2.id INTO ret FROM ml.retomadas r2 JOIN ml.contatos k2 ON k2.id = r2.contato_id WHERE k2.numero_hmac = h3;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'aviso' AND f.retomada_id = ret) = 1, 'o lead que desistiu segurou o começo';
  -- O lead que passou do teto não leva a vez (o resumo não diz quem é): o começo dela avisa como antes.
  FOR i IN 1..10 LOOP
    PERFORM ml.anotar_lead_novo('rxsync', 'cadastro', 'pessoa-cheia-' || i, 'Pessoa', NULL, NULL, NULL, NULL, false);
  END LOOP;
  PERFORM ml.leads_avisados((SELECT jsonb_agg(e->>'lead_id') FROM jsonb_array_elements(ml.leads_para_avisar()) e));
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5b7e1c2a-9d1f-4c55-8c1e-000000001004',
         'pessoa', jsonb_build_object('nome', 'Quarta Inventada', 'telefone', '5511934' || '510' || '004')), 400, h6);
  PERFORM ml.api_trabalhar_eventos();
  a := ml.leads_para_avisar();
  -- Já houve resumo na hora: o lead espera o próximo, sem a vez.
  ASSERT (SELECT ml.lead_passou_do_teto(id) AND avisado_em IS NULL AND retomada_id IS NULL FROM ml.leads_novos WHERE chave = ml.chave_do_lead('rxsync', h6)),
    'o lead do resumo levou a vez: ' || a::text;
  SELECT r2.id INTO ret FROM ml.retomadas r2 JOIN ml.contatos k2 ON k2.id = r2.contato_id WHERE k2.numero_hmac = h6;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'aviso' AND f.retomada_id = ret) = 1, 'a vez do lead do resumo não avisou';

  -- ---------------------------------------------------------------------------------------------------------------
  -- 3. O "esquecer" limpa a fila do lead: pelo negócio (o telefone e o código, mesmo sem contato) e pelo 54.
  -- ---------------------------------------------------------------------------------------------------------------
  DELETE FROM ml.leads_novos;
  PERFORM ml.anotar_lead_novo('rxsync', 'cadastro', h4, 'Quarta', NULL, NULL, NULL, NULL, false);
  PERFORM ml.anotar_lead_novo('rxsync', 'cadastro', 'CLI-1004', 'Quinta', NULL, NULL, NULL, NULL, false);
  PERFORM ml.anotar_lead_novo('avx', 'formulario', h4, 'Quarta', NULL, NULL, NULL, NULL, false);
  ASSERT ml.api_esquecer_pessoa('rxsync', NULL, h4) = 'nada_a_apagar', 'o esquecer sem contato';
  ASSERT ml.api_esquecer_pessoa('rxsync', 'CLI-1004', NULL) = 'nada_a_apagar', 'o esquecer pelo código';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE marca = 'rxsync'), 'o lead ficou na fila depois do pessoa.esquecer';
  ASSERT EXISTS (SELECT 1 FROM ml.leads_novos WHERE marca = 'avx'), 'o pessoa.esquecer da RXSync apagou o lead da AVX';
  -- Pelo 54: a pessoa sai da fila nas duas marcas.
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Quarta Inventada','numero','11 98765-' || '1004','numero_hmac',h4,
                          'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  k := (SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint AND numero_hmac = h4);
  PERFORM ml.anotar_lead_novo('rxsync', 'whatsapp', 'contato:' || k, 'Quarta', NULL, NULL, NULL, NULL, true);
  -- O código no negócio vale só na marca do contato: o mesmo código na AVX é outra pessoa, e o lead dela fica.
  UPDATE ml.contatos SET marca = 'rxsync', ref_externa = 'CLI-2000' WHERE id = k;
  PERFORM ml.anotar_lead_novo('rxsync', 'cadastro', 'CLI-2000', 'Quarta', NULL, NULL, NULL, NULL, false);
  PERFORM ml.anotar_lead_novo('avx', 'formulario', 'CLI-2000', 'Outra', NULL, NULL, NULL, NULL, false);
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k));
  ASSERT r->>'ok' = 'true', 'o pedido de esquecer: ' || r::text;
  r := ml.confirmar_ultima_ordem();
  r := ml.esquecer(r->'campos');
  ASSERT r->>'ok' = 'true', 'não esqueceu: ' || r::text;
  ASSERT (SELECT count(*) = 1 AND bool_and(chave = ml.chave_do_lead('avx', 'CLI-2000')) FROM ml.leads_novos),
    'o esquecer do 54: ' || (SELECT count(*) FROM ml.leads_novos) || ' linhas (o lead da pessoa ficou, ou o da outra pessoa com o mesmo código na AVX saiu)';
  DELETE FROM ml.leads_novos;

  -- ---------------------------------------------------------------------------------------------------------------
  -- 4. A mesma pessoa em dois contatos da marca: o número dentro da marca.
  -- ---------------------------------------------------------------------------------------------------------------
  UPDATE ml.retomadas SET estado = 'parada', motivo = 'desligada', acabou_em = now() WHERE estado IN ('esperando', 'ativa');
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Dupla Inventada', '5511934' || '510' || '009', h5, 'cliente', 'inventado', 'execução do contrato (teste)', 'respondeu', false, 'CLI-1009', 'rxsync', 2)
  RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Dupla Inventada', '5511934' || '510' || '009', h5, 'site', 'inventado', 'legítimo interesse (teste)', 'respondeu', true, NULL, 'rxsync', 2)
  RETURNING id INTO kb;
  -- A vez aberta num contato vale para o outro: nada novo abre.
  ret := ml.abrir_retomada(ka, 'formulario.enviado', now());
  ASSERT ret IS NOT NULL, 'a vez não abriu no primeiro contato';
  ASSERT ml.abrir_retomada(kb, 'mini_teste.concluido', now()) = ret, 'abriu outra vez para a mesma pessoa';
  ASSERT (SELECT count(*) FROM ml.retomadas WHERE estado IN ('esperando', 'ativa') AND contato_id IN (ka, kb)) = 1, 'duas vezes abertas da mesma pessoa';
  -- O contato esquecido não segura a vez: o outro contato ganha a dele.
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = ka;
  p := ml.abrir_retomada(kb, 'mini_teste.concluido', now());
  ASSERT p IS NOT NULL AND p <> ret, 'o contato esquecido segurou a vez do outro';
  DELETE FROM ml.retomadas WHERE id = p;
  UPDATE ml.contatos SET esquecido_em = NULL WHERE id = ka;
  -- O índice: no mesmo contato, nem as boas-vindas nem o chat abrem uma segunda vez do site; um caso da clínica abre.
  BEGIN
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (ka, 'rxsync', 'ficha.concluida', now(), now(), now());
    RAISE EXCEPTION 'as boas-vindas abriram junto';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) VALUES (ka, 'rxsync', 'chat.iniciado', now(), now(), now(), 'ativa');
    RAISE EXCEPTION 'o chat abriu junto';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (ka, 'rxsync', 'onboarding.parado', now(), now(), now());
  ASSERT (SELECT count(*) FROM ml.retomadas WHERE contato_id = ka AND estado IN ('esperando', 'ativa')) = 2, 'o caso da clínica não abriu ao lado';
  DELETE FROM ml.retomadas WHERE contato_id = ka AND gatilho = 'onboarding.parado';
  -- As boas-vindas: uma vez por pessoa na marca, também noutro contato.
  UPDATE ml.retomadas SET estado = 'parada', motivo = 'concluiu', acabou_em = now() WHERE id = ret;
  ASSERT ml.abrir_retomada(ka, 'ficha.concluida', now()) IS NOT NULL, 'as boas-vindas não abriram';
  UPDATE ml.retomadas SET estado = 'fim', motivo = 'tres_contatos', acabou_em = now() WHERE contato_id = ka AND gatilho = 'ficha.concluida';
  ASSERT ml.abrir_retomada(kb, 'ficha.concluida', now()) IS NULL, 'as boas-vindas abriram duas vezes para a mesma pessoa';
  -- O chat num contato para a vez aberta no outro.
  ret := ml.abrir_retomada(kb, 'mini_teste.concluido', now() - interval '2 hours');
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.chat';
  ASSERT ml.abrir_retomada(ka, 'chat.iniciado', now()) IS NOT NULL, 'o chat não abriu';
  ASSERT (SELECT estado = 'parada' FROM ml.retomadas WHERE id = ret), 'o chat não parou a vez do outro contato';
  UPDATE ml.retomadas SET estado = 'parada', motivo = 'desligada', acabou_em = now() WHERE estado IN ('esperando', 'ativa');
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.chat';
  -- O "nada na fila": a mensagem na fila do outro contato segura a vez e o 61.
  ret := ml.abrir_retomada(kb, 'formulario.enviado', now() - interval '2 hours');
  UPDATE ml.retomadas SET estado = 'ativa', avisada_em = now(), proximo_em = now() - interval '1 minute' WHERE id = ret;
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id IN (ka, kb);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado) VALUES (ka, h5, 'saida', 'texto', 'Uma mensagem inventada.', 'na_fila')
  RETURNING id INTO m;
  ASSERT ml.numero_tem_fila(kb), 'a fila do outro contato não contou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.retomada_id = ret AND f.acao = 'contato'), 'a vez saiu com a pessoa já na fila';
  UPDATE ml.retomadas SET passo = 1 WHERE id = ret;
  ASSERT NOT ml.retomada_vale(ret), 'a vez valeu com a pessoa já na fila';
  UPDATE ml.retomadas SET passo = 0 WHERE id = ret;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) f WHERE f.retomada_id = ret AND f.acao = 'contato') = 1, 'a vez não saiu com a fila livre';
  UPDATE ml.retomadas SET estado = 'parada', motivo = 'desligada', acabou_em = now() WHERE id = ret;
  -- A mensagem pedida: o mesmo modelo à mesma pessoa em 7 dias, por outro contato, é repetida; e a fila do outro contato
  -- segura a pedida.
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas) VALUES ('rxsync', 'abc1100', arq, '{}', 1);
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.mensagem_pedido', 'rxsync.conhecimento');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em) VALUES (kb, h5, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em) VALUES (ka, h5, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days');
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo, estado, recebida_em, acabou_em) VALUES ('rxsync', ka, 'aviso-inventado', 'enviada', now() - interval '2 days', now() - interval '2 days');
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5b7e1c2a-9d1f-4c55-8c1e-000000001010', 'tipo', 'mensagem.pedido',
         'ocorrido_em', agora, 'pessoa', jsonb_build_object('telefone', '5511934' || '510' || '009'), 'dados', jsonb_build_object('modelo', 'aviso-inventado')), 400, h5);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5b7e1c2a-9d1f-4c55-8c1e-000000001010') = 'repetida',
    'o mesmo modelo à mesma pessoa por outro contato: ' || (SELECT COALESCE(motivo, '(nada)') FROM ml.api_eventos WHERE evento_id = '5b7e1c2a-9d1f-4c55-8c1e-000000001010');
  -- A que foi descartada não conta: o pedido entra; e espera enquanto o outro contato tem mensagem na fila.
  UPDATE ml.mensagens_pedidas SET estado = 'descartada', motivo = 'saiu' WHERE contato_id = ka;
  UPDATE ml.mensagens SET estado = 'na_fila' WHERE id = m;
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5b7e1c2a-9d1f-4c55-8c1e-000000001011', 'tipo', 'mensagem.pedido',
         'ocorrido_em', agora, 'pessoa', jsonb_build_object('telefone', '5511934' || '510' || '009'), 'dados', jsonb_build_object('modelo', 'aviso-inventado')), 400, h5);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5b7e1c2a-9d1f-4c55-8c1e-000000001011') = 'mensagem_guardada', 'a descartada contou nos 7 dias';
  ASSERT (SELECT estado FROM ml.mensagens_pedidas WHERE contato_id = kb) = 'esperando', 'a pedida saiu com a pessoa já na fila';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m;
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado = 'na_fila' AND mensagem_id IS NOT NULL FROM ml.mensagens_pedidas WHERE contato_id = kb), 'a pedida não foi à fila com a pessoa livre';

  -- ---------------------------------------------------------------------------------------------------------------
  -- 5. A mensagem pedida conta o que aconteceu: enviada, descartada com o motivo, retida, apagada.
  -- ---------------------------------------------------------------------------------------------------------------
  SELECT id, mensagem_id INTO p, m FROM ml.mensagens_pedidas WHERE contato_id = kb;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado) VALUES (ka, h5, 'saida', 'texto', 'Outra inventada.', 'na_fila') RETURNING id INTO m2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado) VALUES (ka, h5, 'saida', 'texto', 'Mais uma inventada.', 'na_fila') RETURNING id INTO m3;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado) VALUES (ka, h5, 'saida', 'texto', 'A última inventada.', 'na_fila') RETURNING id INTO m4;
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo, estado, mensagem_id) VALUES ('rxsync', ka, 'modelo-b', 'na_fila', m2) RETURNING id INTO p2;
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo, estado, mensagem_id) VALUES ('rxsync', ka, 'modelo-c', 'na_fila', m3) RETURNING id INTO p3;
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo, estado, mensagem_id) VALUES ('rxsync', ka, 'modelo-d', 'na_fila', m4) RETURNING id INTO p4;
  -- Ainda na fila: nada muda.
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT bool_and(estado = 'na_fila') FROM ml.mensagens_pedidas WHERE id IN (p, p2, p3, p4)), 'mudou o que ainda está na fila';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m OR parte_de = m;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'iniciativa_velha' WHERE id = m2;
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'saida_retida' WHERE id = m3;
  DELETE FROM ml.mensagens WHERE id = m4;
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado = 'enviada' AND motivo IS NULL FROM ml.mensagens_pedidas WHERE id = p), 'a enviada: ' || (SELECT estado FROM ml.mensagens_pedidas WHERE id = p);
  ASSERT (SELECT estado = 'descartada' AND motivo = 'iniciativa_velha' FROM ml.mensagens_pedidas WHERE id = p2), 'a descartada';
  ASSERT (SELECT estado = 'retida' AND motivo = 'saida_retida' FROM ml.mensagens_pedidas WHERE id = p3), 'a retida';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'apagada' FROM ml.mensagens_pedidas WHERE id = p4), 'a apagada';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens_pedidas WHERE estado = 'na_fila'), 'ficou pedido na fila sem mensagem na fila';
END
$t$;
ROLLBACK;
