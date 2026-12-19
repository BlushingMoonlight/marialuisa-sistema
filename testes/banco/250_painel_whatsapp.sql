-- Dados inventados. Teste do sql/250 (DEC-499; o fluxo da DEC-495, docs/fluxo/painel-whatsapp.md; travas 70 e 87): o
-- geral.painel_whatsapp nasce construído e desligado; desligado, a ml.painel_whatsapp não devolve número nenhum; pela
-- lista fixa, a ordem que espera o "pode" e a pergunta com opções que ainda vale passam na frente (e pela IA, não);
-- ligado, devolve a mesma leitura da TV (a ml.painel_numeros), sem gravar nada; e a porta continua fechada ao PUBLIC.
BEGIN;
DO $t$
DECLARE r jsonb; antes bigint;
BEGIN
  -- 1. Nasce construído e desligado (trava 87).
  ASSERT (SELECT NOT ligado AND construido FROM ml.touch_points WHERE nome = 'geral.painel_whatsapp'), 'o geral.painel_whatsapp não nasceu desligado e construído';
  r := ml.painel_whatsapp(true);
  ASSERT r = '{"ok": false, "motivo": "desligado"}'::jsonb, 'desligado, pela lista: ' || r::text;
  r := ml.painel_whatsapp(false);
  ASSERT r = '{"ok": false, "motivo": "desligado"}'::jsonb, 'desligado, pela IA: ' || r::text;

  -- 2. Ligado: os números da TV, os mesmos da porta, e nada gravado.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.painel_whatsapp';
  SELECT count(*) INTO antes FROM ml.conversa_jean;
  r := ml.painel_whatsapp(true);
  ASSERT (r->>'ok')::boolean, 'ligado, não leu: ' || r::text;
  ASSERT (r->'numeros') - 'em' = ml.painel_numeros() - 'em', 'os números não são os da porta da TV';
  ASSERT r->'numeros' ? 'esperam' AND r->'numeros' ? 'andamento' AND r->'numeros' ? 'marcas' AND r->'numeros' ? 'frentes' AND r->'numeros' ? 'verba',
    'faltou um bloco da TV: ' || (r->'numeros')::text;
  ASSERT (SELECT count(*) FROM ml.conversa_jean) = antes, 'a leitura gravou algo';
  -- O "parar tudo" segura o que sai para fora; isto só vai ao Jean, e continua lendo.
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT (ml.painel_whatsapp(true)->>'ok')::boolean, 'o parar tudo segurou o resumo ao Jean';
  UPDATE ml.estado_geral SET parado = false WHERE id;

  -- 3. A conversa pendente vem antes da lista fixa, e só dela.
  INSERT INTO ml.ordens_pendentes (comando, campos, expira_em) VALUES ('aprovar_lote', '{}'::jsonb, now() + interval '15 minutes');
  r := ml.painel_whatsapp(true);
  ASSERT r = '{"ok": false, "motivo": "conversa_pendente"}'::jsonb, 'a ordem que espera o pode não passou na frente: ' || r::text;
  ASSERT (ml.painel_whatsapp(false)->>'ok')::boolean, 'pela IA, a conversa pendente não conta (o 17 já a descartou)';
  UPDATE ml.ordens_pendentes SET descartada = true;
  ASSERT (ml.painel_whatsapp(true)->>'ok')::boolean, 'a ordem descartada ainda segurou o resumo';
  INSERT INTO ml.perguntas_de_ordem (opcoes) VALUES (ARRAY['pausar_missao', 'encerrar_missao']);
  ASSERT ml.painel_whatsapp(true)->>'motivo' = 'conversa_pendente', 'a pergunta com opções não passou na frente';
  UPDATE ml.perguntas_de_ordem SET criada_em = now() - interval '16 minutes';
  ASSERT (ml.painel_whatsapp(true)->>'ok')::boolean, 'a pergunta vencida ainda segurou o resumo';

  -- 4. A porta da TV e a do resumo, fechadas ao PUBLIC; o ml_painel não ganha o resumo.
  ASSERT NOT has_function_privilege('public', 'ml.painel_whatsapp(boolean)', 'EXECUTE'), 'o resumo abriu ao PUBLIC';
  ASSERT NOT has_function_privilege('public', 'ml.painel_numeros()', 'EXECUTE'), 'a porta da TV abriu ao PUBLIC';
  ASSERT has_function_privilege('ml_n8n', 'ml.painel_numeros()', 'EXECUTE'), 'a credencial do 17 não executa a porta';
  ASSERT NOT has_function_privilege('ml_painel', 'ml.painel_whatsapp(boolean)', 'EXECUTE'), 'o ml_painel ganhou o resumo';
END
$t$;
ROLLBACK;
