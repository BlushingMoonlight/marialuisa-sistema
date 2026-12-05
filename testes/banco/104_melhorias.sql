-- Teste: as melhorias que ela pede (sql/099; DEC-291; seção 3.13 de negocios.md; travas 29 e 86). Desligado, nada
-- abre, nada sai e o resumo não muda; ligado, a retida e a escalada que se repetem 3 vezes em 7 dias na marca abrem um
-- pedido (o interessado quente e a marca de teste não), o técnico aberto há um dia ou com 3 avisos abre o dele, o texto
-- da Issue segue o modelo fixo sem dado de terceiro, a volta do 85 guarda a Issue (também no registro técnico), o sinal
-- que cresce pede comentário e o que some fecha; o PR de risco alto vira a ordem que espera o "pode" (uma vez por dia,
-- nunca por cima de outra ordem do Jean), o "pode" grava o ok, e o resumo do dia leva as melhorias. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; o jsonb; m bigint; mt bigint; k bigint; kt bigint; reg bigint; mel bigint; n integer;
  agora timestamptz := now();
BEGIN
  -- 1. Os dados: uma conversa da RXSync com 3 respostas seguradas pelo mesmo motivo e 3 paradas da Supervisora pelo mesmo
  --    tipo, 3 interessados quentes, a marca de teste com 3 retidas e um problema técnico aberto há 2 dias.
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes, marca)
  VALUES ('secretaria', 'em_andamento', 'teste', 'teste', 'Jean', false, 'rxsync') RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes, marca)
  VALUES ('secretaria', 'em_andamento', 'teste', 'teste', 'Jean', false, 'teste') RETURNING id INTO mt;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca)
  VALUES (m, 'pessoa', 'Pessoa Inventada', '5511934560' || '981', repeat('a', 64), 'pesquisa', 'teste', 'teste', true, 'rxsync') RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca)
  VALUES (mt, 'pessoa', 'Outra Inventada', '5511934560' || '982', repeat('b', 64), 'pesquisa', 'teste', 'teste', true, 'teste') RETURNING id INTO kt;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo, criada_em)
  SELECT k, repeat('a', 64), 'saida', 'texto inventado da Pessoa Inventada', 'retida', 'nome_fora_do_dado', agora - (g || ' hours')::interval
  FROM generate_series(1, 3) g;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo, criada_em)
  SELECT k, repeat('a', 64), 'saida', 'texto inventado', 'retida', 'parte_retida', agora - (g || ' hours')::interval FROM generate_series(1, 3) g;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo, criada_em)
  SELECT kt, repeat('b', 64), 'saida', 'texto inventado', 'retida', 'preco_fora_da_tabela', agora - (g || ' hours')::interval FROM generate_series(1, 3) g;
  INSERT INTO ml.escaladas (contato_id, saida, tipo, frase_pessoa, criada_em)
  SELECT k, 'pausar', 'preco', 'quanto custa o inventado', agora - (g || ' hours')::interval FROM generate_series(1, 3) g;
  INSERT INTO ml.escaladas (contato_id, saida, tipo, frase_pessoa, criada_em)
  SELECT k, 'pausar', 'interessado_quente', 'quero o inventado', agora - (g || ' hours')::interval FROM generate_series(1, 3) g;
  INSERT INTO ml.registro_tecnico (chave, evento, detalhe, vezes, primeira_em, ultima_em)
  VALUES ('falha:22 - Conversas - Enviar (rede)', 'falha', '22 - Conversas - Enviar (rede)', 1, agora - interval '2 days', agora) RETURNING id INTO reg;

  -- 2. Desligado: nada abre, nada sai e o resumo do dia não leva as melhorias.
  -- Construído no sql/100 (DEC-294), desligado até o Jean ligar.
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'geral.melhorias'), 'o touch point';
  ASSERT ml.ver_melhorias(agora) = 0 AND NOT EXISTS (SELECT 1 FROM ml.melhorias), 'desligado abriu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.melhorias_a_criar()), 'desligado criou';
  ASSERT ml.pedir_ok_do_jean(500, 'Um PR inventado', agora)->>'motivo' = 'desligado', 'desligado pediu o ok';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'ok_do_jean'), 'desligado criou a ordem';

  -- 3. Ligado (o teste o dá por construído): os três sinais abrem; a parte retida, o interessado quente e a marca de teste não.
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome = 'geral.melhorias';
  ASSERT ml.ver_melhorias(agora) = 3, 'os três pedidos: ' || (SELECT jsonb_agg(to_jsonb(x)) FROM ml.melhorias x)::text;
  ASSERT (SELECT count(*) = 1 FROM ml.melhorias WHERE sinal = 'retida' AND marca = 'rxsync' AND assunto = 'nome_fora_do_dado' AND vezes = 3 AND risco = 'baixo'), 'a retida';
  ASSERT (SELECT count(*) = 1 FROM ml.melhorias WHERE sinal = 'escalada' AND marca = 'rxsync' AND assunto = 'preco' AND risco = 'alto'), 'a escalada';
  ASSERT (SELECT count(*) = 1 FROM ml.melhorias WHERE sinal = 'tecnico' AND marca IS NULL AND registro_id = reg AND risco = 'baixo'), 'o técnico';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.melhorias WHERE assunto IN ('parte_retida', 'interessado_quente') OR marca = 'teste'), 'abriu o que não devia';
  -- Rodar de novo no mesmo dia não abre outro.
  ASSERT ml.ver_melhorias(agora) = 0 AND (SELECT count(*) FROM ml.melhorias) = 3, 'abriu de novo';

  -- 4. O texto da Issue: o modelo fixo, as etiquetas e nada de conversa, nome nem número.
  SELECT id INTO mel FROM ml.melhorias WHERE sinal = 'retida';
  r := ml.texto_da_melhoria(mel);
  ASSERT r->>'titulo' = 'Pedido da Maria: retidas por nome fora do dado (RXSync)', 'o título: ' || (r->>'titulo');
  ASSERT strpos(r->>'corpo', '## O que eu vi') > 0 AND strpos(r->>'corpo', '## A prova') > 0
     AND strpos(r->>'corpo', '## O que proponho') > 0 AND strpos(r->>'corpo', '## O risco') > 0, 'o modelo fixo';
  ASSERT strpos(r->>'corpo', 'nunca uma ordem') > 0, 'o aviso de que é fato a conferir';
  ASSERT r->'etiquetas' = '["pedido da Maria", "risco baixo"]'::jsonb, 'as etiquetas: ' || (r->'etiquetas')::text;
  ASSERT (SELECT bool_and(strpos(t.titulo || t.corpo, 'Inventad') = 0 AND strpos(t.titulo || t.corpo, '5511') = 0
                          AND strpos(t.titulo || t.corpo, 'quanto custa') = 0) FROM ml.melhorias_a_criar() t), 'dado de terceiro na Issue';
  ASSERT ml.texto_da_melhoria((SELECT id FROM ml.melhorias WHERE sinal = 'tecnico'))->'etiquetas' = '["registro técnico", "risco baixo"]'::jsonb, 'a etiqueta do técnico';
  ASSERT ml.texto_da_melhoria((SELECT id FROM ml.melhorias WHERE sinal = 'escalada'))->'etiquetas' = '["pedido da Maria", "risco alto"]'::jsonb, 'a etiqueta da escalada';

  -- 5. A volta do 85: criar guarda a Issue (e no registro técnico); o sinal que cresce pede comentário; comentar zera.
  ASSERT (SELECT count(*) = 3 AND bool_and(acao = 'criar') FROM ml.melhorias_a_criar()), 'os três a criar';
  ASSERT NOT ml.melhoria_criada(mel, 0), 'a Issue zero valeu';
  ASSERT ml.melhoria_criada(mel, 301) AND NOT ml.melhoria_criada(mel, 302), 'a Issue valeu duas vezes';
  ASSERT ml.melhoria_criada((SELECT id FROM ml.melhorias WHERE sinal = 'tecnico'), 303), 'a Issue do técnico';
  ASSERT (SELECT issue = 303 FROM ml.registro_tecnico WHERE id = reg), 'o registro técnico sem a Issue';
  r := ml.melhorias_do_dia((now() AT TIME ZONE 'America/Sao_Paulo')::date);
  ASSERT r->'pedi' = '[301]'::jsonb AND (r->>'tecnicos')::int = 1, 'as Issues de hoje no resumo: ' || r::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo, criada_em)
  VALUES (k, repeat('a', 64), 'saida', 'texto inventado', 'retida', 'nome_fora_do_dado', agora - interval '30 minutes');
  PERFORM ml.ver_melhorias(agora);
  ASSERT (SELECT comentar AND vezes = 4 FROM ml.melhorias WHERE id = mel), 'o sinal cresceu e não pediu comentário';
  ASSERT (SELECT acao = 'comentar' AND issue = 301 AND corpo LIKE '%4 vezes%' FROM ml.melhorias_a_criar() WHERE id = mel), 'o comentário';
  ASSERT ml.melhoria_comentada(mel), 'o comentário não saiu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.melhorias_a_criar() WHERE id = mel), 'o comentário não zerou';

  -- 6. Fecha o que sumiu: o técnico resolvido; a retida 8 dias depois, sem o sinal. A fechada sai depois de 90 dias.
  UPDATE ml.registro_tecnico SET resolvido_em = agora WHERE id = reg;
  PERFORM ml.ver_melhorias(agora);
  ASSERT (SELECT estado = 'fechada' FROM ml.melhorias WHERE sinal = 'tecnico'), 'o técnico resolvido não fechou';
  PERFORM ml.ver_melhorias(agora + interval '8 days');
  ASSERT (SELECT estado = 'fechada' FROM ml.melhorias WHERE id = mel), 'a retida sem o sinal não fechou';
  PERFORM ml.ver_melhorias(agora + interval '100 days');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.melhorias WHERE id = mel), 'a fechada velha ficou';

  -- 7. O ok do Jean (trava 29): o PR de risco alto vira a ordem que espera o "pode"; o "pode" grava o ok.
  r := ml.pedir_ok_do_jean(500, 'Um PR inventado <com> marcação', agora);
  ASSERT (r->>'ok')::boolean AND r->>'texto' LIKE 'Abri o PR 500 (Um PR inventado com marcação). É de risco alto%', 'o pedido: ' || r::text;
  ASSERT ml.pedir_ok_do_jean(500, 'Um PR inventado', agora)->>'motivo' = 'ja_perguntou_hoje', 'perguntou duas vezes no dia';
  o := ml.confirmar_ultima_ordem();
  ASSERT (o->>'ok')::boolean AND o->>'comando' = 'ok_do_jean' AND o->'campos'->>'pr' = '500', 'a ordem: ' || o::text;
  ASSERT (ml.dar_ok_do_jean(o->'campos')->>'ok')::boolean, 'o ok não gravou';
  ASSERT ml.dar_ok_do_jean(o->'campos')->>'motivo' = 'ja_tem_ok', 'o ok valeu duas vezes';
  ASSERT ml.dar_ok_do_jean('{"pr": "999"}')->>'motivo' = 'pr_invalido', 'o ok de um PR que não espera';
  ASSERT ml.dar_ok_do_jean('{"pr": "1; drop"}')->>'motivo' = 'pr_invalido', 'o pr fora do formato';
  ASSERT ml.pedir_ok_do_jean(500, 'Um PR inventado', agora + interval '1 day')->>'motivo' = 'ja_tem_ok', 'perguntou depois do ok';
  ASSERT (SELECT array_agg(pr) = ARRAY[500] FROM ml.oks_a_marcar()), 'o ok a marcar';
  ASSERT ml.ok_marcado(500), 'a etiqueta não marcou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.oks_a_marcar()), 'o ok marcado continua a marcar';
  -- Uma ordem do Jean esperando não é descartada pelo pedido: ela pergunta na próxima volta.
  r := ml.criar_ordem_pendente('desligar_parar_tudo', '{}'::jsonb);
  ASSERT ml.pedir_ok_do_jean(501, 'Outro PR inventado', agora)->>'motivo' = 'ordem_esperando', 'passou por cima da ordem do Jean';
  ASSERT (SELECT count(*) = 1 FROM ml.ordens_pendentes WHERE comando = 'desligar_parar_tudo' AND usada_em IS NULL AND NOT descartada), 'a ordem do Jean sumiu';
  ASSERT ml.pedir_ok_do_jean(0, 'x', agora)->>'motivo' = 'pr_invalido', 'o PR zero';

  -- 8. O resumo do dia: com o geral.melhorias ligado, leva as melhorias; só números (as Issues de hoje saíram com a
  --    limpeza dos 90 dias; o 501, que ela ainda não perguntou, já espera o Jean).
  r := ml.melhorias_do_dia((agora AT TIME ZONE 'America/Sao_Paulo')::date);
  ASSERT r->'pedi' = '[]'::jsonb AND (r->>'tecnicos')::int = 0 AND r->'esperam' = '[501]'::jsonb AND r->'liberados' = '[500]'::jsonb,
    'as melhorias do dia: ' || r::text;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.resumo_dia';
  SELECT count(*) INTO n FROM ml.resumos_a_mandar(timestamp '2026-12-07 18:00' AT TIME ZONE 'America/Sao_Paulo') x
  WHERE x.tipo = 'resumo_dia' AND (x.detalhe::jsonb) ? 'melhorias';
  ASSERT n = 1, 'o resumo do dia sem as melhorias';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.melhorias';
  SELECT count(*) INTO n FROM ml.resumos_a_mandar(timestamp '2026-12-08 18:00' AT TIME ZONE 'America/Sao_Paulo') x
  WHERE x.tipo = 'resumo_dia' AND NOT (x.detalhe::jsonb) ? 'melhorias';
  ASSERT n = 1, 'desligado, o resumo levou as melhorias';
END
$t$;
ROLLBACK;
