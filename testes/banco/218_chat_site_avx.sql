-- Dados inventados. Teste: o chat do site da AVX e o mordomo da demonstração (sql/218, DEC-456, DEC-458; travas 136 e
-- 137): os touch points nascem desligados e não construídos, e desligado nada grava; o limite de 20 mensagens por
-- conversa (a Maria e o mordomo somados), uma por vez, a chamada que falhou devolve a mensagem; 8 conversas por endereço;
-- o contato sai do texto, fica "[contato recebido]" e vai à parte, e vira o formulario.enviado da AVX uma vez; a ação
-- fora da lista fechada é recusada; o corte por valor na metade do teto do dia, com o aviso uma vez por dia; a limpeza
-- de 24 horas, com ou sem contato; a resposta atrasada não solta a vez de outra mensagem; o número espaçado inteiro.
BEGIN;
DO $t$
DECLARE
  r jsonb; cv uuid; cv2 uuid; i int; n bigint; mg bigint; mg2 bigint;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('chat218-' || g, 'UTF8')), 'hex') FROM generate_series(1, 12) g);
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  ASSERT (SELECT count(*) FROM ml.touch_points WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo') AND NOT ligado AND NOT construido) = 2,
    'os touch points não nasceram desligados e não construídos';

  -- 1. Desligado: nada grava, nada chama a IA.
  r := ml.chat_site_mensagem(NULL, 'maria', 'Oi, quero automatizar a sala', NULL, h[1]);
  ASSERT r->>'resultado' = 'desligado', 'desligado respondeu: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_conversas) AND NOT EXISTS (SELECT 1 FROM ml.chat_site_mensagens)
     AND NOT EXISTS (SELECT 1 FROM ml.chat_site_dia), 'desligado gravou';
  -- Ligado à mão só para o teste (o 81 recusa o que não está construído); o mordomo continua desligado.
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.chat_site', 'avx.tudo');
  r := ml.chat_site_mensagem(NULL, 'mordomo', 'Apague a luz', NULL, h[1]);
  ASSERT r->>'resultado' = 'desligado' AND NOT EXISTS (SELECT 1 FROM ml.chat_site_conversas), 'o mordomo desligado gravou';
  -- O "parar tudo" também segura.
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT ml.chat_site_mensagem(NULL, 'maria', 'Oi', NULL, h[1])->>'resultado' = 'desligado', 'o parar tudo não segurou';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'avx.mordomo_demo';

  -- 2. Os campos.
  ASSERT ml.chat_site_mensagem(NULL, 'maria', repeat('a', 501), NULL, h[1])->>'campo' = 'texto', 'passou de 500 letras';
  ASSERT ml.chat_site_mensagem(NULL, 'maria', '   ', NULL, h[1])->>'campo' = 'texto', 'aceitou vazio';
  ASSERT ml.chat_site_mensagem(NULL, 'maria', 'Oi', NULL, '1.2.3.4')->>'campo' = 'endereco', 'aceitou o IP cru';
  ASSERT ml.chat_site_mensagem(NULL, 'maria', 'Oi', '[1]', h[1])->>'campo' = 'contexto', 'aceitou contexto que não é objeto';
  ASSERT ml.chat_site_mensagem(NULL, 'outro', 'Oi', NULL, h[1])->>'resultado' = 'desligado', 'aceitou modo fora da lista';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_conversas), 'o campo errado gravou';

  -- 3. O id sorteado pelo banco; o contato sai do texto e vai à parte.
  r := ml.chat_site_mensagem(NULL, 'maria', 'Sou a Bia, meu zap é (48) 98821-8001 e o e-mail bia.inventada@exemplo.com.br',
                             '{"ambientes": ["sala"]}', h[1]);
  ASSERT r->>'resultado' = 'ok', 'não abriu: ' || r::text;
  cv := (r->>'conversa')::uuid;
  mg := (r->>'mensagem')::bigint;
  ASSERT r->'contato'->>'telefone' = '5548988218001' AND r->'contato'->>'email' = 'bia.inventada@exemplo.com.br',
    'o contato não veio à parte: ' || r::text;
  ASSERT r->>'texto' !~ '[0-9]{4}' AND r->>'texto' NOT LIKE '%@%' AND r->>'texto' LIKE '%[contato recebido]%', 'o contato ficou no texto: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_mensagens WHERE texto ~ '98821|exemplo\.com'), 'o contato foi gravado';
  ASSERT ml.chat_site_historico(cv)::text !~ '98821|exemplo\.com', 'o contato foi ao histórico';
  -- Outras formas do número e o número longo que não é telefone também saem; o CEP curto fica.
  r := ml.chat_site_tirar_contato('liga 4799821-8002 ou +55 47 3321 8003, CPF 123.456.789-09, CEP 89460-000');
  ASSERT r->>'telefone' = '5547998218002' AND r->>'texto' !~ '98218002|33218003|789' AND r->>'texto' LIKE '%89460-000%',
    'a regra fixa do telefone: ' || r::text;
  -- O número espaçado inteiro: nunca cortado no meio, nunca o telefone errado, nenhum dígito sobrando.
  r := ml.chat_site_tirar_contato('meu número é ( 4 8 )  9 8 8 2 1 - 8 0 0 1 obrigada');
  ASSERT r->>'telefone' = '5548988218001' AND r->>'texto' = 'meu número é [contato recebido] obrigada', 'o número espaçado: ' || r::text;
  r := ml.chat_site_tirar_contato('+ 5 5 4 8 9 8 8 2 1 8 0 0 1');
  ASSERT r->>'telefone' = '5548988218001' AND r->>'texto' !~ '[0-9]', 'o número espaçado com o 55: ' || r::text;
  r := ml.chat_site_tirar_contato('48.98821.8001');
  ASSERT r->>'telefone' = '5548988218001' AND r->>'texto' = '[contato recebido]', 'o número com pontos: ' || r::text;
  -- Dígito colado antes ou depois: a sequência inteira sai, mas não vira telefone (seria o número errado).
  r := ml.chat_site_tirar_contato('7 48 98821 8001 9');
  ASSERT r->>'telefone' IS NULL AND r->>'texto' = '[contato recebido]', 'o dígito colado virou telefone: ' || r::text;
  r := ml.chat_site_tirar_contato('48 98821 8001 48 98821 8002');
  ASSERT r->>'telefone' IS NULL AND r->>'texto' !~ '[0-9]', 'dois números colados: ' || r::text;
  ASSERT ml.chat_site_tirar_contato('quero 3 luzes e 2 cortinas')->>'texto' = 'quero 3 luzes e 2 cortinas', 'mexeu em texto sem contato';

  -- 4. Uma mensagem por vez; a resposta solta a vez.
  ASSERT ml.chat_site_mensagem(cv, 'maria', 'Oi de novo', NULL, h[1])->>'codigo' = 'ocupada', 'duas mensagens ao mesmo tempo';
  -- A resposta de outra mensagem (a atrasada) não grava nem solta a vez.
  ASSERT ml.chat_site_resposta(cv, mg + 1000, 'maria', 'atrasada', NULL, NULL, NULL, 0)->>'resultado' = 'sem_vez', 'a resposta atrasada gravou';
  ASSERT ml.chat_site_falhou(cv, mg + 1000, 0)->>'resultado' = 'sem_vez', 'a falha atrasada soltou a vez';
  ASSERT (SELECT vez_mensagem FROM ml.chat_site_conversas WHERE id = cv) = mg, 'a vez saiu da mensagem';
  r := ml.chat_site_resposta(cv, mg, 'maria', 'Olá, Bia. Que ambientes você quer?', NULL, NULL, NULL, 0.05);
  ASSERT r->>'resultado' = 'ok', 'a resposta não gravou: ' || r::text;
  ASSERT (SELECT vez_ate FROM ml.chat_site_conversas WHERE id = cv) IS NULL, 'a vez não saiu';
  ASSERT jsonb_array_length(ml.chat_site_historico(cv)) = 2, 'o histórico não tem as duas mensagens';

  -- 5. O contato vira o formulario.enviado da AVX, uma vez, com o pedido do titular e a versão da Política.
  ASSERT ml.chat_site_contato(cv, '5548988218001', NULL, h[2], h[3], 'sem')->>'campo' = 'politica', 'aceitou sem a versão da Política';
  ASSERT ml.chat_site_contato(cv, '999', NULL, h[2], h[3], '2026-12-v9')->>'campo' = 'telefone', 'aceitou telefone que não é número';
  r := ml.chat_site_contato(cv, '5548988218001', 'bia.inventada@exemplo.com.br', h[2], h[3], '2026-12-v9');
  ASSERT r->>'resultado' = 'ok', 'o contato não virou evento: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.api_eventos WHERE marca = 'avx' AND tipo = 'formulario.enviado' AND evento_id = (r->>'evento_id')::uuid) = 1,
    'o evento não entrou';
  ASSERT ml.chat_site_contato(cv, '5548988218001', NULL, h[2], h[3], '2026-12-v9')->>'resultado' = 'ja_recebido', 'o contato entrou duas vezes';
  ASSERT (SELECT com_contato FROM ml.chat_site_dia WHERE dia = ml.chat_site_hoje()) = 1, 'o resumo não contou o contato';

  -- 6. 20 mensagens por conversa, a Maria e o mordomo somados; a chamada que falhou devolve a mensagem, mas conta.
  r := ml.chat_site_mensagem(NULL, 'mordomo', 'Liga a luz da sala', NULL, h[4]);
  cv2 := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_falhou(cv2, (r->>'mensagem')::bigint, 0.01);
  ASSERT (SELECT mensagens FROM ml.chat_site_conversas WHERE id = cv2) = 0
     AND (SELECT chamadas FROM ml.chat_site_conversas WHERE id = cv2) = 1, 'a falha não devolveu a mensagem';
  FOR i IN 1..20 LOOP
    r := ml.chat_site_mensagem(cv2, CASE WHEN i % 2 = 0 THEN 'maria' ELSE 'mordomo' END, 'mensagem ' || i, NULL, h[4]);
    ASSERT r->>'resultado' = 'ok', 'parou antes das 20: ' || i || ' ' || r::text;
    PERFORM ml.chat_site_resposta(cv2, (r->>'mensagem')::bigint, CASE WHEN i % 2 = 0 THEN 'maria' ELSE 'mordomo' END, 'ok', '[]', '{sala}', NULL, 0);
  END LOOP;
  ASSERT ml.chat_site_mensagem(cv2, 'maria', 'a 21ª', NULL, h[4])->>'codigo' = 'conversa', 'passou de 20 mensagens';
  ASSERT jsonb_array_length(ml.chat_site_historico(cv2)) = 20, 'o histórico passou de 10 turnos';
  -- A conversa de mais de 6 horas acabou.
  UPDATE ml.chat_site_conversas SET aberta_em = now() - interval '7 hours' WHERE id = cv;
  ASSERT ml.chat_site_mensagem(cv, 'maria', 'oi', NULL, h[1])->>'codigo' = 'conversa', 'a conversa velha continuou';
  -- O id inventado pelo site não abre nada.
  ASSERT ml.chat_site_mensagem(gen_random_uuid(), 'maria', 'oi', NULL, h[1])->>'codigo' = 'conversa', 'o id do site abriu conversa';

  -- 7. 8 conversas por endereço em 24 horas.
  FOR i IN 1..8 LOOP
    r := ml.chat_site_mensagem(NULL, 'maria', 'oi', NULL, h[5]);
    ASSERT r->>'resultado' = 'ok', 'parou antes das 8: ' || r::text;
  END LOOP;
  ASSERT ml.chat_site_mensagem(NULL, 'maria', 'oi', NULL, h[5])->>'codigo' = 'pessoa', 'passou de 8 por endereço';

  -- 8. A lista fechada do mordomo: o que não bate sai.
  r := ml.chat_site_conferir_acoes('[{"tipo":"luz","comodo":"sala","valor":40},
      {"tipo":"luz","comodo":"sala","valor":140},
      {"tipo":"clima","comodo":"sala","valor":30},
      {"tipo":"clima","comodo":"quarto","valor":"desligado"},
      {"tipo":"musica","comodo":"cozinha","valor":20},
      {"tipo":"porta","comodo":"sala","valor":1},
      {"tipo":"luz","comodo":"sala","valor":10,"url":"http://exemplo.invalid"},
      {"tipo":"cena","valor":"cinema"},
      {"tipo":"cena","valor":"abrir_portao"}]', '{sala,quarto}', '{cinema}');
  ASSERT jsonb_array_length(r->'acoes') = 3 AND (r->>'recusadas')::int = 6, 'a lista fechada: ' || r::text;
  ASSERT ml.chat_site_conferir_acoes('"apague tudo"', '{sala}', '{}')->'acoes' = '[]'::jsonb, 'aceitou ação que não é lista';
  r := ml.chat_site_mensagem(NULL, 'mordomo', 'abre o portão', NULL, h[6]);
  cv := (r->>'conversa')::uuid;
  r := ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Pronto.', '[{"tipo":"porta","comodo":"sala","valor":1},{"tipo":"cortina","comodo":"sala","valor":0}]', '{sala}', '{}', 0);
  ASSERT r->'acoes' = '[{"tipo":"cortina","comodo":"sala","valor":0}]'::jsonb AND (r->>'recusadas')::int = 1, 'gravou ação fora da lista: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_mensagens WHERE acoes::text LIKE '%porta%'), 'a ação fora da lista foi gravada';

  -- 9. O corte por valor: a metade do teto do dia (R$ 20 dos R$ 40), com o aviso técnico uma vez por dia.
  UPDATE ml.chat_site_dia SET gasto_reais = (COALESCE((ml.verba_conta()->>'teto_dia')::numeric, 40) / 2) WHERE dia = ml.chat_site_hoje();
  r := ml.chat_site_mensagem(NULL, 'maria', 'oi', NULL, h[7]);
  ASSERT r->>'codigo' = 'verba' AND (r->>'avisar')::boolean, 'o corte por valor não avisou: ' || r::text;
  r := ml.chat_site_mensagem(NULL, 'maria', 'oi', NULL, h[8]);
  ASSERT r->>'codigo' = 'verba' AND NOT (r->>'avisar')::boolean, 'avisou duas vezes no dia';
  SELECT count(*) INTO n FROM ml.chat_site_conversas WHERE endereco_hash IN (h[7], h[8]);
  ASSERT n = 0, 'o corte abriu conversa';
  -- O teto do dia geral também corta (trava 62); o diário só cresce, e o corte fica até o fim do teste.
  UPDATE ml.chat_site_dia SET gasto_reais = 0 WHERE dia = ml.chat_site_hoje();
  INSERT INTO ml.diario (papel, operacao, resultado, custo_reais) VALUES ('maria', 'chat', 'ok', 1000);
  ASSERT ml.chat_site_mensagem(NULL, 'maria', 'oi', NULL, h[9])->>'codigo' = 'verba', 'o teto geral não cortou';

  -- 10. 300 conversas no dia.
  UPDATE ml.chat_site_dia SET conversas = 300 WHERE dia = ml.chat_site_hoje();
  ASSERT ml.chat_site_mensagem(NULL, 'maria', 'oi', NULL, h[10])->>'codigo' = 'dia', 'passou de 300 no dia';
  UPDATE ml.chat_site_dia SET conversas = 10 WHERE dia = ml.chat_site_hoje();

  -- 11. A limpeza: toda conversa, com ou sem contato, 24 horas depois da última mensagem; a de 23 horas fica.
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '25 hours';
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '23 hours' WHERE id = cv2;
  r := ml.chat_site_limpar();
  ASSERT (r->>'com_contato')::int = 1 AND NOT EXISTS (SELECT 1 FROM ml.chat_site_conversas WHERE contato_em IS NOT NULL), 'a com contato ficou: ' || r::text;
  ASSERT (SELECT array_agg(id) FROM ml.chat_site_conversas) = ARRAY[cv2], 'a limpeza apagou a de 23 horas ou deixou outra: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_mensagens m WHERE m.conversa_id <> cv2), 'sobrou mensagem da conversa apagada';
  ASSERT ml.chat_site_do_dia(ml.chat_site_hoje())->>'com_contato' = '1', 'o resumo do dia';
END
$t$;
ROLLBACK;
