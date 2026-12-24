-- Teste: a assistente da casa de demonstração não é a Maria nem divide a conversa com ela (sql/344, DEC-605, travas 136 e 137). Dados inventados.
BEGIN;
UPDATE ml.estado_geral SET parado = false;
UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.tudo', 'avx.chat_site', 'avx.mordomo_demo');
DO $t$
DECLARE r jsonb; cv uuid; h text := repeat('4', 64); f text; v jsonb;
BEGIN
  -- As duas conversas, com o mesmo id: o histórico de cada modo só tem o dele; sem o modo, tudo, como antes.
  r := ml.chat_site_mensagem(NULL, 'maria', 'quero automatizar a varanda', NULL, h); cv := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Que bom. Como é a varanda?', NULL, NULL, NULL, 0);
  r := ml.chat_site_mensagem(cv, 'mordomo', 'acende a sala', '{"comodos":[{"id":"sala"}]}', h);
  ASSERT r->>'resultado' = 'ok' AND (r->>'conversa')::uuid = cv, 'o id de antes deixou de valer na casa: ' || r::text;
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Pronto, a sala está acesa.', '[{"tipo":"luz","comodo":"sala","valor":100}]', '{sala}', '{}', 0);
  v := ml.chat_site_historico(cv, 'mordomo');
  ASSERT jsonb_array_length(v) = 2 AND v::text !~ 'varanda' AND v->1->>'quem' = 'mordomo', 'a conversa com a Maria foi à casa: ' || v::text;
  v := ml.chat_site_historico(cv, 'maria');
  ASSERT jsonb_array_length(v) = 2 AND v::text !~ 'sala' AND v->1->>'quem' = 'maria', 'a conversa com a casa foi à Maria: ' || v::text;
  ASSERT jsonb_array_length(ml.chat_site_historico(cv)) = 4, 'sem o modo, mudou';
  ASSERT (SELECT mensagens = 2 FROM ml.chat_site_conversas WHERE id = cv), 'o limite deixou de somar os dois';
  -- A fala da casa nunca é a da Maria; a da Maria continua como estava.
  FOREACH f IN ARRAY ARRAY['Sou a Maria, da AVX.', 'Aqui é a Maria. Acendi a sala.', 'Meu nome é Maria.', 'A Maria, no mesmo chat, ajuda com isso.', 'Pode me chamar de Maria.'] LOOP
    ASSERT ml.chat_site_conferir_saida(cv, f, 'mordomo')->'problemas' ? 'outro_nome', 'a casa falou como Maria: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Sou o Mordomo, a assistente desta casa.', 'Prazer, Ava. Acendi a sala.', 'Sou a Ava, uma IA.', 'Pronto, a sala está acesa.', 'Isso é pelo "Marcar a reunião" do site, com a equipe da AVX.'] LOOP
    ASSERT (ml.chat_site_conferir_saida(cv, f, 'mordomo')->>'ok')::boolean, 'a fala boa da casa não passou: ' || f || ' ' || ml.chat_site_conferir_saida(cv, f, 'mordomo')::text;
  END LOOP;
  ASSERT (ml.chat_site_conferir_saida(cv, 'Sou a Maria, da AVX.')->>'ok')::boolean AND (ml.chat_site_conferir_saida(cv, 'Sou a Maria, da AVX.', 'maria')->>'ok')::boolean, 'a Maria do site deixou de poder dizer o nome';
  ASSERT NOT (ml.chat_site_conferir_saida(cv, 'Fale com o Jean.', 'mordomo')->>'ok')::boolean, 'a conferência de sempre saiu da casa';
  -- A pessoa que se chama Maria, ou que chama a casa de Maria: a casa pode dizer o nome, mas nunca como o dela.
  r := ml.chat_site_mensagem(cv, 'mordomo', 'oi, eu sou a Maria, apaga a luz', NULL, h);
  ASSERT (ml.chat_site_conferir_saida(cv, 'Pronto, Maria. A luz está apagada.', 'mordomo')->>'ok')::boolean, 'a pessoa chamada Maria não pode ser chamada pelo nome';
  ASSERT (ml.chat_site_conferir_saida(cv, 'Não sou a Maria, sou o Mordomo.', 'mordomo')->>'ok')::boolean, 'a casa não pode corrigir o nome';
  ASSERT NOT (ml.chat_site_conferir_saida(cv, 'Sou a Maria.', 'mordomo')->>'ok')::boolean AND NOT (ml.chat_site_conferir_saida(cv, 'Não sou robô, sou a Maria.', 'mordomo')->>'ok')::boolean, 'a casa se disse Maria porque a pessoa falou o nome';
END
$t$;
ROLLBACK;
