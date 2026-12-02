-- Teste: a ordem do Jean na hora, o "pode" sem código, a ordem repetida, os sinais e o acerto da missão 1 (DEC-097 a DEC-099). Dados inventados.
BEGIN;
DO $t$
DECLARE
  hx text := encode(sha256(convert_to('ordem1', 'UTF8')), 'hex');
  amanha jsonb := jsonb_build_array(((extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int) % 7) + 1);
  r jsonb; m bigint; k bigint; p bigint; a bigint; b bigint; c bigint; f record; ids bigint[];
BEGIN
  PERFORM ml.marcar_numero(true);

  -- 1. Os sinais: dois-pontos, travessão, meia-risca, aspas angulares e reticências saem; a hora e o endereço ficam.
  ASSERT ml.limpar_sinais('Mando assim: Oi — voltei') = 'Mando assim, Oi, voltei', 'dois-pontos ou travessão: ' || ml.limpar_sinais('Mando assim: Oi — voltei');
  ASSERT ml.limpar_sinais('Bom dia – tudo bem') = 'Bom dia, tudo bem', 'meia-risca';
  ASSERT ml.limpar_sinais('Ele disse «sim»') = 'Ele disse "sim"', 'aspas angulares';
  ASSERT ml.limpar_sinais('Voltei… e então...') = 'Voltei. e então', 'reticências: ' || ml.limpar_sinais('Voltei… e então...');
  ASSERT ml.limpar_sinais('Às 08:00 em https://exemplo.invalid') = 'Às 08:00 em https://exemplo.invalid', 'mexeu na hora ou no endereço';
  ASSERT ml.limpar_sinais('Segue:') = 'Segue', 'dois-pontos no fim';
  ASSERT ml.limpar_sinais('Prazo de 10–15 dias') = 'Prazo de 10-15 dias', 'meia-risca entre números';
  ASSERT ml.limpar_sinais(E'Segue a lista:\nitem um') = E'Segue a lista\nitem um', 'vírgula sobrando no fim da linha: ' || ml.limpar_sinais(E'Segue a lista:\nitem um');
  ASSERT ml.limpar_sinais('Vou ver ...') = 'Vou ver', 'reticências com espaço (o ponto final da última frase sai, DEC-127)';
  ASSERT ml.limpar_sinais(NULL) IS NULL, 'texto vazio';

  -- A missão: a janela é só amanhã, então agora ela está fora da janela.
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', jsonb_build_object('dias', amanha, 'inicio', '08:00', 'fim', '18:00')),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Fulano Exemplo','numero','11 3456-7802','numero_hmac',hx,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  PERFORM ml.aprovar_lote((SELECT codigo FROM ml.lotes WHERE missao_id = m), 'aprovar');
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = k;

  -- 2. O recado do Jean sai na hora, fora da janela, mesmo com "aprovar antes" (ele já o confirmou).
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, o Jean mandou avisar: amanhã ele liga.');
  ASSERT (r->>'ok')::boolean, 'o recado foi recusado: ' || r::text;
  SELECT id INTO a FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint;
  ASSERT (SELECT liberado FROM ml.lotes WHERE id = (r->>'lote_id')::bigint), 'o recado nasceu esperando aprovação';
  ASSERT ml.sai_na_hora(a) AND (ml.liberar_envio(a)->>'liberar')::boolean, 'o recado esperou a janela';
  -- O texto sai limpo, e é o limpo que fica gravado.
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = a;
  ASSERT f.acao = 'enviar' AND f.texto = 'Oi, o Jean mandou avisar, amanhã ele liga', 'o recado não saiu limpo: ' || COALESCE(f.texto, '');
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = a) = f.texto, 'o texto gravado não é o limpo';
  PERFORM ml.marcar_enviada(a);
  -- O que o 17 conta: a ordem saiu.
  p := (SELECT max(id) FROM ml.comandos) - 1;
  ASSERT ml.envios_da_ordem(p)->'enviadas' = '["Fulano Exemplo"]' AND ml.envios_da_ordem(p)->'saindo' = '[]', 'envios da ordem: ' || ml.envios_da_ordem(p)::text;

  -- 3. O mesmo recado de novo, aos mesmos contatos, em 30 minutos: recusado (trava 35), dizendo que saiu.
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, o Jean mandou avisar: amanhã ele liga.');
  ASSERT r->>'motivo' = 'mensagem_repetida', 'o recado repetido entrou: ' || r::text;
  -- Ainda na fila (não saiu): recusado, mas dizendo que ainda vai sair, nunca "já mandei".
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Recado ainda na fila.');
  SELECT id INTO b FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint;
  ASSERT ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Recado ainda na fila.')->>'motivo' = 'mensagem_ja_na_fila', 'o recado na fila contou como mandado';
  ASSERT ml.ordem_repetida('criar_missao', jsonb_build_object('briefing', jsonb_build_object('origem', m), 'contatos', jsonb_build_array(jsonb_build_object('contato_id', k)), 'mensagem', 'Recado ainda na fila.')) = 'ja_na_fila', 'a ordem repetida não viu a fila';
  -- Duas do mesmo contato na rodada; a mais velha falhou: a mais nova espera, e a tentativa dela não conta.
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Segundo recado da rodada.');
  SELECT id INTO c FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint;
  ASSERT (SELECT array_agg(x.mensagem_id) FROM ml.fila_para_enviar(5, ARRAY['', '']) x) = ARRAY[b, c], 'a rodada não pegou as duas, na ordem';
  ASSERT ml.antes_de_mandar(b), 'a primeira não pôde sair';
  ASSERT NOT ml.antes_de_mandar(c), 'a segunda passou a primeira que falhou';
  ASSERT (SELECT tentou_em IS NULL AND enviando_em IS NULL FROM ml.mensagens WHERE id = c), 'a segunda não voltou para a frente da fila';
  ASSERT (SELECT tentativas FROM ml.mensagens WHERE id = c) = 0, 'a tentativa da que esperou contou';
  PERFORM ml.marcar_enviada(b);
  ASSERT ml.antes_de_mandar(c), 'a segunda não saiu depois da primeira';
  PERFORM ml.marcar_enviada(c);
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND lote_id IS NOT NULL AND texto LIKE 'Oi, o Jean mandou avisar%') = 1, 'o recado entrou duas vezes';
  -- Um recado diferente entra.
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Ele confirmou para sexta.');
  ASSERT (r->>'ok')::boolean, 'o recado novo foi recusado: ' || r::text;
  -- A rodada nova (iniciativa dela) continua esperando a janela.
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'retomada'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, voltei a falar com você.');
  SELECT id INTO b FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint;
  UPDATE ml.lotes SET liberado = true WHERE id = (r->>'lote_id')::bigint;
  ASSERT NOT ml.sai_na_hora(b) AND ml.liberar_envio(b)->>'motivo' = 'fora_do_horario', 'a rodada nova saiu fora da janela';
  UPDATE ml.mensagens SET estado = 'descartada' WHERE id = b;
  -- O recado sai também com a missão pausada ou com o parecer pronto (ordem do Jean, em qualquer missão aberta).
  PERFORM ml.encerrar_missao(m, 'pausar', false, NULL);
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Recado com a missão pausada.');
  SELECT id INTO a FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint;
  ASSERT (ml.liberar_envio(a)->>'liberar')::boolean, 'o recado ficou preso na missão pausada';
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = a AND x.acao = 'enviar'), 'a fila não pegou o recado da missão pausada';
  PERFORM ml.marcar_enviada(a);
  UPDATE ml.missoes SET estado = 'parecer_pronto' WHERE id = m;
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Fechei com outro, obrigado.');
  SELECT id INTO a FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint;
  ASSERT (ml.liberar_envio(a)->>'liberar')::boolean, 'o recado ficou preso no parecer pronto';
  -- Com o número fora, o 17 diz que ainda não saiu e por quê, nunca "estou mandando".
  p := (SELECT max(id) FROM ml.comandos) - 1;
  PERFORM ml.marcar_numero(false);
  ASSERT ml.envios_da_ordem(p)->'esperando' = '["Fulano Exemplo"]' AND ml.envios_da_ordem(p)->>'espera_motivo' = 'numero_fora', 'espera: ' || ml.envios_da_ordem(p)::text;
  PERFORM ml.marcar_numero(true);
  ASSERT ml.envios_da_ordem(p)->'saindo' = '["Fulano Exemplo"]', 'saindo: ' || ml.envios_da_ordem(p)::text;
  PERFORM ml.marcar_enviada(a);
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  -- O agradecimento (ordem do Jean ao encerrar) sai na hora.
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k;
  r := ml.comando_pausar_missao(m, 'encerrar', true, '{}', 'Obrigada pela ajuda.');
  SELECT id INTO c FROM ml.mensagens WHERE lote_id = (r->>'lote_agradecimento')::bigint;
  ASSERT ml.sai_na_hora(c) AND (ml.liberar_envio(c)->>'liberar')::boolean, 'o agradecimento esperou a janela';

  -- 4. O "pode" sem código: confirma a última ordem, uma vez, em 15 minutos.
  ASSERT ml.confirmar_ultima_ordem()->>'motivo' = 'nada_esperando', 'confirmou sem ordem';
  r := ml.criar_ordem_pendente('retomar_missao', '{"missao_id": 7}');
  r := ml.criar_ordem_pendente('retomar_missao', '{"missao_id": 8}');
  r := ml.confirmar_ultima_ordem();
  ASSERT (r->>'ok')::boolean AND r->'campos'->>'missao_id' = '8', 'não confirmou a última: ' || r::text;
  ASSERT ml.confirmar_ultima_ordem()->>'motivo' = 'ja_confirmada', 'o segundo "pode" rodou de novo';
  -- Liga e desliga, e liga de novo: cada ordem vale (a trava da repetida é só para mensagem).
  r := ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  ASSERT (ml.confirmar_ultima_ordem()->>'ok')::boolean, 'o primeiro desligar não rodou';
  r := ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  ASSERT (r->>'ok')::boolean AND (ml.confirmar_ultima_ordem()->>'ok')::boolean, 'o segundo desligar foi barrado como repetido';
  -- Outra mensagem do Jean descarta a que esperava: o "pode" depois dela não confirma nada.
  r := ml.criar_ordem_pendente('retomar_missao', '{"missao_id": 9}');
  ASSERT ml.descartar_pendentes() = 1, 'não descartou a que esperava';
  ASSERT ml.confirmar_ultima_ordem()->>'motivo' = 'nada_esperando', 'confirmou a ordem descartada';
  -- A ordem de recado que repete uma mensagem já enviada: não espera o "pode", e diz que saiu.
  r := ml.criar_ordem_pendente('criar_missao', jsonb_build_object('briefing', jsonb_build_object('origem', m, 'tipo_lote', 'recado'),
         'contatos', jsonb_build_array(jsonb_build_object('contato_id', k)), 'mensagem', 'Oi, o Jean mandou avisar, amanhã ele liga.'));
  ASSERT r->>'motivo' = 'repetida' AND r->>'situacao' = 'enviada', 'a ordem repetida voltou a esperar: ' || r::text;
  -- Passou dos 15 minutos: vencida.
  r := ml.criar_ordem_pendente('nao_responder', '{"acao": "incluir"}');
  UPDATE ml.ordens_pendentes SET expira_em = now() - interval '1 minute' WHERE id = (SELECT max(id) FROM ml.ordens_pendentes);
  ASSERT ml.confirmar_ultima_ordem()->>'motivo' = 'vencida', 'a ordem vencida rodou';

  -- 5. O acerto da missão 1: o recado repetido na fila sai como descartado; o primeiro fica.
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m, 'ZZZZ01', 'recado', true) RETURNING id INTO p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, criada_em)
  VALUES (k, hx, p, 'saida', 'Recado de teste', 'na_fila', now() - interval '2 minutes') RETURNING id INTO a;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m, 'ZZZZ02', 'recado', true) RETURNING id INTO p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (k, hx, p, 'saida', 'Recado de teste', 'na_fila') RETURNING id INTO b;
  ASSERT ml.descartar_repetidas() = 1, 'não descartou só uma';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = a) = 'na_fila' AND (SELECT motivo FROM ml.mensagens WHERE id = b) = 'repetida', 'descartou a errada';
END
$t$;
ROLLBACK;
