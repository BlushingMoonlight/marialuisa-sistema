-- Teste: o cadastro parado e a missão encerrada (sql/201, DEC-433 a DEC-435, travas 52, 109 e 111). Dados inventados.
-- O cadastro começado no site e não terminado abre a vez meia hora depois, escreve a 2ª 24 horas depois da 1ª e para;
-- na prospecção, a missão encerrada não tem retorno nenhum, nem o combinado com quem tem a conversa aberta, e a relação
-- chega ao fim; os avisos que diziam só "um contato" recebem quem é pelo número do contato ou da escalada.
BEGIN;
DO $t$
DECLARE
  x record; mp bigint; m bigint; k bigint; k2 bigint; p bigint; rel bigint; v bigint; e bigint; n integer; r jsonb; ev jsonb;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-201', 'UTF8')), 'hex');
  tel text := '5511934' || '201' || '001';
  h text := encode(sha256('cadastro201a'::bytea), 'hex'); h2 text := encode(sha256('cadastro201b'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  todo_dia jsonb := '{"dias":[1,2,3,4,5,6,7]}';
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.ficha', 'rxsync.retomada');
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;

  -- 1. O cadastro que parou no meio: a vez abre meia hora depois e escreve 2 vezes (DEC-433).
  ev := jsonb_build_object('versao', 1, 'evento_id', '7a7e1c2a-9d1f-4c55-8c1e-000000201001', 'tipo', 'ficha.iniciada',
          'ocorrido_em', agora, 'ref_externa', 'CLI-201', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada do Cadastro', 'telefone', tel),
          'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/contratar.html'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora));
  r := ml.api_receber_evento(chave_rx, ev, 400, h);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = h AND marca = 'rxsync';
  SELECT id INTO v FROM ml.retomadas WHERE contato_id = k AND gatilho = 'ficha.iniciada';
  ASSERT v IS NOT NULL, 'o cadastro parado não abriu a vez';
  ASSERT ml.vezes_do_caso('rxsync', 'ficha.iniciada') = 2, 'o cadastro parado não escreve 2 vezes';
  ASSERT (SELECT comeca_em BETWEEN now() + interval '29 minutes' AND now() + interval '31 minutes' FROM ml.retomadas WHERE id = v),
         'o cadastro parado não espera meia hora';
  PERFORM ml.leads_avisados(jsonb_build_array(l->>'lead_id')) FROM jsonb_array_elements(ml.leads_para_avisar()) l;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.contato_id = k AND f.acao = 'contato'), 'saiu antes da meia hora';

  -- 2. Passada a meia hora: a 1ª sai, e a 2ª fica para 24 horas depois.
  UPDATE ml.retomadas SET evento_em = evento_em - interval '31 minutes', comeca_em = comeca_em - interval '31 minutes',
    proximo_em = proximo_em - interval '31 minutes' WHERE id = v;
  n := 0;
  FOR x IN SELECT * FROM ml.retomadas_a_fazer(5) LOOP
    IF x.acao = 'contato' AND x.contato_id = k THEN n := n + 1; END IF;
  END LOOP;
  UPDATE ml.retomadas SET detalhe = detalhe - 'escrevendo' WHERE detalhe ? 'escrevendo'; -- A IA escreveu: a marca sai, como na ml.gravar_retomada (sql/393).
  ASSERT n = 1, 'a 1ª do cadastro parado não saiu na meia hora';
  ASSERT (SELECT passo = 1 AND estado = 'ativa' AND proximo_em BETWEEN now() + interval '1439 minutes' AND now() + interval '1441 minutes'
          FROM ml.retomadas WHERE id = v), 'a 2ª não ficou para 24 horas: ' || (SELECT row_to_json(rt)::text FROM ml.retomadas rt WHERE id = v);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.contato_id = k AND f.acao = 'contato'), 'a 2ª saiu antes de 24 horas';

  -- 3. Passadas as 24 horas, sem resposta: a 2ª sai, e depois nada mais.
  UPDATE ml.retomadas SET proximo_em = now() - interval '1 minute', ultima_vez_em = now() - interval '1441 minutes' WHERE id = v;
  n := 0;
  FOR x IN SELECT * FROM ml.retomadas_a_fazer(5) LOOP
    IF x.acao = 'contato' AND x.contato_id = k THEN n := n + 1; END IF;
  END LOOP;
  UPDATE ml.retomadas SET detalhe = detalhe - 'escrevendo' WHERE detalhe ? 'escrevendo'; -- A IA escreveu: a marca sai, como na ml.gravar_retomada (sql/393).
  ASSERT n = 1, 'a 2ª do cadastro parado não saiu em 24 horas';
  ASSERT (SELECT estado = 'fim' AND passo = 2 FROM ml.retomadas WHERE id = v), 'o cadastro parado vai escrever uma 3ª vez';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.contato_id = k AND f.acao = 'contato'), 'saiu uma 3ª vez';

  -- 4. As outras entradas do site seguem como antes: o formulário segue nas 2 vezes de sempre, sem o gatilho das 24 horas.
  ASSERT ml.vezes_do_caso('rxsync', 'formulario.enviado') = 2 AND ml.vezes_do_caso('rxsync', 'ficha.concluida') = 1, 'as outras vezes mudaram';

  -- 5. A prospecção encerrada não tem retorno (DEC-434): com a missão em andamento, o retorno combinado com quem
  -- respondeu; encerrada, nenhum, e a relação chega ao fim; quem escrever tem a resposta (não mexe na entrada).
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela, retornos)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false, todo_dia, 1) RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'empresa', 'Empresa Inventada 201', '5548944201001', h2, 'pesquisa', 'Inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'contatado', true)
  RETURNING id, pessoa_id INTO k2, p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'Uma resposta inventada.', 'recebida', now() - interval '3 days');
  SELECT id INTO rel FROM ml.relacoes WHERE pessoa_id = p AND tipo = 'venda_rxsync';
  IF rel IS NULL THEN
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) VALUES (p, 'venda_rxsync', 'interessado', k2) RETURNING id INTO rel;
  ELSE
    UPDATE ml.relacoes SET etapa = 'interessado', contato_id = k2 WHERE id = rel;
  END IF;
  UPDATE ml.relacoes SET aberta = true WHERE id = rel;
  ASSERT ml.retornos_maximos(rel) = 3, 'a missão em andamento perdeu o retorno: ' || ml.retornos_maximos(rel);
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m;
  ASSERT ml.retornos_maximos(rel) = 0, 'a missão encerrada ainda tem retorno';
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '10 days' WHERE id = rel;
  PERFORM ml.agendar_retorno(rel);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.acao = 'retorno' AND f.contato_id = k2),
         'a missão encerrada mandou o retorno';
  -- A relação chega ao fim (trava 52): nada fica aberto para sempre.
  PERFORM ml.fim_dos_retornos(f.relacao_id) FROM ml.retornos_a_fazer(10) f WHERE f.acao = 'fim' AND f.contato_id = k2;
  ASSERT NOT (SELECT aberta FROM ml.relacoes WHERE id = rel), 'a relação da missão encerrada ficou aberta';
  -- Fora da prospecção, nada muda: a missão permanente do site segue como antes.
  ASSERT (SELECT estado FROM ml.missoes WHERE id = mp) <> 'encerrada', 'a missão permanente encerrou';

  -- 6. Quem é, nos avisos que diziam só "um contato" (DEC-435): pelo número do contato ou da escalada, o nome, o negócio e
  -- o final do número; sem o número, nada (não chuta); a escalada pelo texto fixo do 72.
  r := ml.contexto_do_aviso('teto_de_respostas', m::text, jsonb_build_object('contato', k2)::text);
  ASSERT r->>'nome' = 'Empresa Inventada 201' AND r->>'marca' = 'RXSync' AND r->>'final' = '1001', 'o teto: ' || COALESCE(r::text, 'nulo');
  ASSERT position('5548944201001' in r::text) = 0, 'o número inteiro no contexto';
  ASSERT ml.contexto_do_aviso('teto_de_respostas', m::text, '') IS NULL, 'o teto sem o contato chutou';
  ASSERT ml.contexto_do_aviso('fim_dos_retornos', m::text, '{"nome":"Empresa"}') IS NULL, 'o fim dos retornos chutou pelo nome';
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k2, 'escalar', 'preco') RETURNING id INTO e;
  r := ml.contexto_do_aviso('escalada', m::text, 'escalada ' || e || ' Empresa (preco)');
  ASSERT r->>'nome' = 'Empresa Inventada 201' AND r->>'marca' = 'RXSync' AND (r->>'conhecida')::boolean, 'a escalada: ' || COALESCE(r::text, 'nulo');
  ASSERT ml.contexto_do_aviso('escalada', m::text, 'um contato sem número') IS NULL, 'a escalada sem número chutou';
  -- A mensagem depois do parecer leva o contato (a ml.receber_mensagem não devolve nesse ramo).
  UPDATE ml.missoes SET estado = 'parecer_pronto' WHERE id = m;
  r := ml.receber_e_atender(h2, h2, false, 'Uma mensagem inventada.', 'texto', '{}', NULL, NULL);
  ASSERT r->>'aviso' = 'mensagem_depois_do_parecer' AND (r->>'contato_do_aviso')::bigint = k2, 'o parecer sem o contato: ' || r::text;
  -- O caminho antigo (pelo final e pelo nome) não ganha o nome do banco: o detalhe já trazia.
  r := ml.contexto_do_aviso('lead_novo', '', jsonb_build_object('marca', 'RXSync', 'nome', 'Pessoa', 'final', '1001')::text);
  ASSERT r IS NULL OR NOT (r ? 'nome'), 'o caminho antigo ganhou o nome';
END
$t$;
ROLLBACK;
