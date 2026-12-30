-- Teste: o lead novo do site, de ponta a ponta, sem nenhuma mensagem do Jean (sql/140 e sql/134, DEC-350 e DEC-346).
-- Uma clínica inventada pede a demonstração no site da RXSync: entra no CRM com o número, quente, a vez abre na hora, o
-- Jean recebe um aviso só (o do lead novo, com a vez), a primeira mensagem dela sai na mesma rodada, escrita pelo 21,
-- sem o "vou confirmar"; a pessoa responde, a resposta seguinte vai
-- à fila com o link do teste grátis e sai, sem lote esperando o Jean, sem ordem pendente e sem nada dele. Também: a
-- mensagem retida vai ao Jean com o motivo e o "pode", e a ordem "soltar_mensagem" fica pendente; o comando a solta e
-- ela sai como está; o recado do Jean com preço sai sem a conferência; a conversa segurada volta pelo "soltar_conversa",
-- sem pausar a missão; a pessoa que responde no meio dos balões não recebe nada em dobro. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; x record; f record; k bigint; ret bigint; e bigint; s bigint; v bigint; l bigint; a1 bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-133', 'UTF8')), 'hex');
  tel text := '5511934' || '133' || '001';
  h text := encode(sha256('lead133-1'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos 133');
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_rxsync', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('prospeccao', 'MANUAL DE PROSPECÇÃO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.demonstracao', 'rxsync.retomada');
  ev := jsonb_build_object('versao', 1, 'evento_id', '1337e1c2-9d1f-4c55-8c1e-000000000001', 'tipo', 'formulario.enviado',
          'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Clínica Inventada 133', 'telefone', tel),
          'origem', jsonb_build_object('canal', 'demonstracao', 'pagina', '/demonstracao/'),
          'dados', jsonb_build_object('mensagem', 'Quero conhecer o sistema'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora));

  -- 1. O lead entra no CRM com o número, quente, e a vez abre na hora (DEC-350).
  r := ml.api_receber_evento(chave_rx, ev, 400, h);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = h AND marca = 'rxsync';
  ASSERT k IS NOT NULL AND (SELECT numero = tel AND origem = 'site' AND ativo FROM ml.contatos WHERE id = k), 'o lead não entrou no CRM com o número';
  SELECT id INTO ret FROM ml.retomadas WHERE contato_id = k;
  ASSERT (SELECT passo = 0 AND comeca_em <= now() AND proximo_em <= now() FROM ml.retomadas WHERE id = ret), 'a vez não abriu na hora';
  ASSERT EXISTS (SELECT 1 FROM ml.relacoes rl JOIN ml.contatos c ON c.pessoa_id = rl.pessoa_id WHERE c.id = k AND rl.etapa = 'lead'), 'o lead não está no CRM';
  -- O teste roda a qualquer hora: a missão do lead e o contato sem a janela do dia.
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = k;
  UPDATE ml.missoes SET janela = NULL WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);

  -- 2. O aviso ao Jean é um só, o do lead novo, com a vez junto; a primeira mensagem sai na mesma rodada, sem outro aviso.
  SELECT count(*) AS n, min(e2->>'detalhe') AS d, min(e2->>'lead_id') AS lid INTO x FROM jsonb_array_elements(ml.leads_para_avisar()) e2 WHERE e2->>'evento' = 'lead_novo';
  ASSERT x.n = 1 AND (x.d::jsonb)->'vez'->>'gatilho' = 'formulario.enviado' AND NOT (x.d LIKE '%' || tel || '%'), 'o aviso do lead: ' || COALESCE(x.d, 'nada');
  PERFORM ml.leads_avisados(jsonb_build_array(x.lid));
  SELECT count(*) FILTER (WHERE q.acao = 'contato' AND q.contato_id = k) AS c, count(*) FILTER (WHERE q.acao = 'aviso' AND q.contato_id = k) AS a
  INTO x FROM ml.retomadas_a_fazer(5) q;
  ASSERT x.c = 1 AND x.a = 0, 'a primeira vez do lead: ' || x.c || ' contato(s), ' || x.a || ' aviso(s)';
  r := ml.contexto_da_retomada(ret);
  ASSERT (r->>'ok')::boolean, 'o contexto: ' || r::text;
  r := ml.gravar_retomada(ret, 'Oi, aqui é a Maria, da RXSync. Vi que vocês pediram para conhecer o sistema. Como vocês marcam as consultas hoje?', 'respondeu');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila') IS NOT NULL, 'a primeira não entrou na fila: ' || r::text;
  a1 := (r->>'na_fila')::bigint;
  UPDATE ml.mensagens SET tentou_em = NULL, sai_depois_de = NULL WHERE contato_id = k AND estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) q WHERE q.contato_id = k;
  ASSERT f.acao = 'enviar' AND f.mensagem_id = a1, 'a primeira não saiu: ' || COALESCE(f.acao, '(nada)') || ' ' || COALESCE(f.motivo, '');
  PERFORM ml.marcar_enviada(a1, NULL, NULL);
  -- Os balões que vierem saem; o teste quer a conversa inteira enviada antes da resposta.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '3 minutes' WHERE contato_id = k AND direcao = 'saida';

  -- 4. A pessoa responde; o 21 responde na hora, com o link do teste grátis, e a resposta sai sem o Jean.
  e := (ml.receber_mensagem(h, h, false, 'Hoje é tudo no caderno. Quanto custa e como faço para testar?', 'texto', '{}')->>'mensagem_id')::bigint;
  ASSERT (ml.quem_responde(e)->>'responder')::boolean, 'a IA não responde: ' || ml.quem_responde(e)::text;
  r := ml.gravar_resposta(e, k, 'Dá pra testar 7 dias grátis, sem cartão. Os planos e o teste estão aqui: https://rxsync.com.br/contratar.html', '', NULL, NULL, 'respondeu');
  s := (r->>'na_fila')::bigint;
  ASSERT s IS NOT NULL, 'a resposta não foi para a fila: ' || r::text;
  UPDATE ml.mensagens SET tentou_em = NULL, sai_depois_de = NULL WHERE contato_id = k AND estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) q WHERE q.contato_id = k;
  ASSERT f.acao = 'enviar' AND f.mensagem_id = s AND f.texto LIKE '%https://rxsync.com.br/contratar.html%',
    'o link do teste não saiu: ' || COALESCE(f.acao, '(nada)') || ' ' || COALESCE(f.motivo, '');
  PERFORM ml.marcar_enviada(s, NULL, NULL);
  -- Nenhuma mensagem do Jean, nenhum lote esperando, nenhuma ordem pendente.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id WHERE c.numero_hmac = h AND m.lote_id IS NOT NULL),
    'houve lote nesta conversa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE usada_em IS NULL AND NOT descartada), 'ficou uma ordem esperando o Jean';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'retida'), 'algo ficou retido';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) <> 'precisa_do_jean', 'a conversa ficou esperando o Jean';

  -- 5. A retida vai ao Jean com o motivo e o "pode"; a ordem soltar_mensagem fica pendente; o comando a solta e ela sai.
  e := (ml.receber_mensagem(h, h, false, 'E tem algum desconto?', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(e, k, 'São 30 dias grátis pra você', '', NULL, NULL, 'respondeu');
  v := (r->>'na_fila')::bigint;
  UPDATE ml.mensagens SET tentou_em = NULL, sai_depois_de = NULL WHERE contato_id = k AND estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) q WHERE q.mensagem_id = v;
  ASSERT f.acao = 'retida' AND f.motivo LIKE '%me responda pode', 'a retida sem o pode: ' || COALESCE(f.acao, '(nada)') || ' ' || COALESCE(f.motivo, '');
  ASSERT f.motivo LIKE '%São 30 dias grátis pra você%', 'a retida sem o texto: ' || f.motivo;
  ASSERT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'soltar_mensagem' AND (campos->>'mensagem_id')::bigint = v
                   AND usada_em IS NULL AND NOT descartada), 'a ordem soltar_mensagem não ficou pendente';
  r := ml.comando_ajustar_missao((SELECT missao_id FROM ml.contatos WHERE id = k), 'soltar_mensagem', ARRAY[v], '');
  ASSERT (r->>'ok')::boolean, 'o soltar_mensagem: ' || r::text;
  ASSERT (SELECT estado = 'na_fila' AND liberada_pelo_jean FROM ml.mensagens WHERE id = v), 'a mensagem não foi solta';
  UPDATE ml.mensagens SET tentou_em = NULL, sai_depois_de = NULL WHERE id = v;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) q WHERE q.mensagem_id = v;
  ASSERT f.acao = 'enviar', 'a solta não saiu: ' || COALESCE(f.acao, '(nada)') || ' ' || COALESCE(f.motivo, '');
  PERFORM ml.marcar_enviada(v, NULL, NULL);
  -- A ordem da mensagem que já saiu não conta mais (não segura a próxima).
  PERFORM ml.esperar_o_pode('aprovar_lote', jsonb_build_object('lote_id', 0, 'decisao', 'aprovar'));
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'soltar_mensagem' AND usada_em IS NULL AND NOT descartada),
    'a ordem velha ficou pendente';

  -- 6. O recado do Jean com preço sai como ele mandou, sem a conferência de venda.
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES ((SELECT missao_id FROM ml.contatos WHERE id = k), 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  VALUES (k, h, l, 'saida', 'Pra vocês faço o primeiro mês por R$ 1 e o resto pela tabela', 'texto', 'na_fila') RETURNING id INTO v;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) q WHERE q.mensagem_id = v;
  ASSERT f.acao = 'enviar', 'o recado do Jean foi retido: ' || COALESCE(f.acao, '(nada)') || ' ' || COALESCE(f.motivo, '');
  PERFORM ml.marcar_enviada(v, NULL, NULL);

  -- 7. A conversa segurada volta pelo "soltar_conversa", sem pausar a missão.
  r := ml.segurar_conversa(k::text);
  ASSERT (r->>'ok')::boolean AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'não segurou: ' || r::text;
  r := ml.comando_ajustar_missao((SELECT missao_id FROM ml.contatos WHERE id = k), 'soltar_conversa', ARRAY[k], '');
  ASSERT (r->>'ok')::boolean AND (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k), 'o soltar_conversa: ' || r::text;
  ASSERT (SELECT estado FROM ml.missoes WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k)) = 'em_andamento', 'a missão parou';
  -- A mensagem segurada não sai pelo "soltar_mensagem" (a conversa é que se solta).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, motivo)
  VALUES (k, h, 'saida', 'Uma resposta inventada', 'texto', 'retida', 'segurada') RETURNING id INTO v;
  ASSERT (ml.soltar_mensagem((SELECT missao_id FROM ml.contatos WHERE id = k), v)->>'motivo') = 'conversa_segurada', 'soltou a segurada';
  DELETE FROM ml.mensagens WHERE id = v;
  -- O envio incerto não se solta (poderia sair duas vezes), e o aviso dele não oferece o "pode".
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, motivo)
  VALUES (k, h, 'saida', 'Outra resposta inventada', 'texto', 'retida', 'envio_incerto') RETURNING id INTO v;
  ASSERT (ml.soltar_mensagem((SELECT missao_id FROM ml.contatos WHERE id = k), v)->>'motivo') = 'nao_sai_assim', 'soltou o envio incerto';
  ASSERT ml.nao_se_solta('envio_incerto') AND ml.nao_se_solta('se_diz_humana') AND NOT ml.nao_se_solta('cita_o_jean') AND NOT ml.nao_se_solta('parte_retida'), 'a lista do que não se solta';
  DELETE FROM ml.mensagens WHERE id = v;
  -- A retida em mais de um balão (as outras partes ficam como parte_retida): o "pode" vale, e solta as partes juntas.
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, motivo)
  VALUES (k, h, 'saida', 'A cabeça inventada', 'texto', 'retida', 'cita_o_jean') RETURNING id INTO v;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, motivo, parte_de)
  VALUES (k, h, 'saida', 'A parte inventada', 'texto', 'retida', 'parte_retida', v);
  ASSERT ml.aviso_da_retida(v, 'cita_o_jean') LIKE '%me responda pode', 'a retida em balões sem o pode: ' || ml.aviso_da_retida(v, 'cita_o_jean');
  r := ml.soltar_mensagem((SELECT missao_id FROM ml.contatos WHERE id = k), v);
  ASSERT (r->>'ok')::boolean AND (r->>'soltas')::int = 2, 'a retida em balões não soltou: ' || r::text;
  DELETE FROM ml.mensagens WHERE id = v OR parte_de = v;
  -- A conversa andou (revisor do #204): o contato escreve depois da retida; a resposta nova a substitui, o "pode" dela sai
  -- e nada velho se solta depois.
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, motivo, criada_em)
  VALUES (k, h, 'saida', 'A resposta velha inventada', 'texto', 'retida', 'cita_o_jean', now() - interval '10 minutes') RETURNING id INTO v;
  PERFORM ml.esperar_o_pode('soltar_mensagem', jsonb_build_object('mensagem_id', v));
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (k, h, 'entrada', 'Uma pergunta nova inventada', 'texto', 'recebida', now() - interval '1 minute');
  PERFORM ml.tirar_respostas_na_fila(k);
  ASSERT (SELECT estado = 'descartada' AND motivo = 'substituida' FROM ml.mensagens WHERE id = v), 'a retida velha não foi substituída';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'soltar_mensagem' AND usada_em IS NULL AND NOT descartada),
    'o "pode" da retida velha ficou pendente';
  -- E, se ainda estiver retida, o soltar recusa: a conversa andou.
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'cita_o_jean' WHERE id = v;
  r := ml.soltar_mensagem((SELECT missao_id FROM ml.contatos WHERE id = k), v);
  ASSERT r->>'motivo' = 'conversa_andou' AND (SELECT estado FROM ml.mensagens WHERE id = v) = 'descartada', 'soltou a retida velha: ' || r::text;
  DELETE FROM ml.mensagens WHERE id = v OR (contato_id = k AND texto = 'Uma pergunta nova inventada');
  -- O "pode" vale para o último aviso: a ordem nova troca a antiga.
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL;
  PERFORM ml.esperar_o_pode('soltar_mensagem', jsonb_build_object('mensagem_id', -1));
  PERFORM ml.esperar_o_pode('soltar_mensagem', jsonb_build_object('mensagem_id', -2));
  ASSERT (SELECT count(*) FROM ml.ordens_pendentes WHERE comando = 'soltar_mensagem' AND usada_em IS NULL AND NOT descartada) = 1
     AND EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'soltar_mensagem' AND campos->>'mensagem_id' = '-2' AND usada_em IS NULL AND NOT descartada),
    'o pode não ficou com o último aviso';
  UPDATE ml.ordens_pendentes SET descartada = true WHERE comando = 'soltar_mensagem' AND usada_em IS NULL;

  -- 8. A resposta no meio dos balões: o resto sai da fila, e nada sai em dobro.
  -- A pessoa escreve de novo: a mensagem de antes, o recado do Jean já respondeu (DEC-544).
  e := (ml.receber_mensagem(h, h, false, 'Combinado, e agora?', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(e, k, E'Combinado então.\nQuer que eu te mande o passo a passo do teste?', '', NULL, NULL, 'respondeu');
  s := (r->>'na_fila')::bigint;
  UPDATE ml.mensagens SET tentou_em = NULL, sai_depois_de = NULL WHERE contato_id = k AND estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) q WHERE q.mensagem_id = s;
  ASSERT f.acao = 'enviar', 'a resposta nova não saiu';
  PERFORM ml.marcar_enviada(s, NULL, NULL);
  UPDATE ml.mensagens SET enviada_em = now() - interval '1 minute' WHERE id = s;
  e := (ml.receber_mensagem(h, h, false, 'Pode mandar', 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET criada_em = now() - interval '30 seconds' WHERE id = e;
  UPDATE ml.mensagens SET tentou_em = NULL, sai_depois_de = NULL WHERE contato_id = k AND estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) q WHERE q.contato_id = k AND q.acao IN ('enviar', 'reescrever')),
    'o resto saiu depois da resposta dela';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila' AND parte_de = s), 'o balão ficou na fila';
END
$t$;
ROLLBACK;
