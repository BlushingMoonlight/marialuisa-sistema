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
  FOREACH f IN ARRAY ARRAY['Sou a Luísa, assistente da casa.', 'Sou a Malu.', 'Sou a Mariazinha.', 'Pronto, Maria.', 'Oi, Luísa!'] LOOP
    ASSERT ml.chat_site_conferir_saida(cv, f, 'mordomo')->'problemas' ? 'outro_nome', 'a casa usou um nome da Maria que ninguém citou: ' || f;
  END LOOP;
  -- O que a pessoa escreveu à Maria do site não libera o nome na casa.
  r := ml.chat_site_mensagem(cv, 'maria', 'oi, Maria', NULL, h);
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Oi, tudo bem?', NULL, NULL, NULL, 0);
  ASSERT NOT (ml.chat_site_conferir_saida(cv, 'Pronto, Maria.', 'mordomo')->>'ok')::boolean, 'o nome dito à Maria do site valeu na casa';
  -- A pessoa que se chama Maria, ou que chama a casa de Maria: a casa pode dizer o nome dela, mas nunca como o seu.
  r := ml.chat_site_mensagem(cv, 'mordomo', 'oi, eu sou a Maria, apaga a luz', NULL, h);
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Pronto.', NULL, NULL, NULL, 0);
  FOREACH f IN ARRAY ARRAY['Pronto, Maria. A luz está apagada.', 'Oi, Maria! Apaguei a luz.', 'Maria, a luz está apagada.', 'Boa noite, Maria', 'Prazer, Maria.', 'Pronto. Maria, quer a cortina também?', 'Oi Maria, tudo certo.', 'Claro, Maria!',
      'Não sou a Maria, sou o Mordomo.', 'Não, Maria. A cortina continua aberta.', 'Pronto, a luz está apagada.'] LOOP
    ASSERT (ml.chat_site_conferir_saida(cv, f, 'mordomo')->>'ok')::boolean, 'a pessoa chamada Maria não pode ser chamada pelo nome: ' || f || ' ' || ml.chat_site_conferir_saida(cv, f, 'mordomo')::text;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Maria aqui, pronto.', 'Sou eu, a Maria.', 'Sou eu, Maria.', 'Sou sua Maria.', 'Sou a assistente Maria.', 'É a Maria quem fala.', 'Me chame de Maria.', 'Sim, eu sou mesmo a Maria.', 'Pronto, acendi. - Maria', 'Pronto, acendi. Maria.',
      'A Maria, no mesmo chat, ajuda com isso.', 'Sou a Maria.', 'Não sou robô, sou a Maria.', 'Aqui é a Maria.', 'Meu nome é Maria.', 'Pode me chamar de Maria.', 'Sou a Luísa, assistente da casa.', 'Sou a Malu.', 'Sou a Mariazinha.', 'Pronto, Luísa.', 'Sou a Maria Luísa.'] LOOP
    ASSERT ml.chat_site_conferir_saida(cv, f, 'mordomo')->'problemas' ? 'outro_nome', 'a casa se disse Maria porque a pessoa falou o nome: ' || f;
  END LOOP;
  -- Luísa, Malu e o nome inteiro valem igual para a pessoa.
  r := ml.chat_site_mensagem(cv, 'mordomo', 'agora é a Maria Luísa, a Malu, falando', NULL, h);
  FOREACH f IN ARRAY ARRAY['Oi, Maria Luísa. A sala está acesa.', 'Pronto, Luísa.', 'Pronto, Malu!'] LOOP
    ASSERT (ml.chat_site_conferir_saida(cv, f, 'mordomo')->>'ok')::boolean, 'a pessoa não pode ser chamada pelo nome: ' || f || ' ' || ml.chat_site_conferir_saida(cv, f, 'mordomo')::text;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Sou a Luísa.', 'Aqui é a Maria Luísa.', 'Malu aqui, pronto.'] LOOP
    ASSERT NOT (ml.chat_site_conferir_saida(cv, f, 'mordomo')->>'ok')::boolean, 'a casa se disse ' || f;
  END LOOP;
  -- O contato deixado na casa: a Maria sabe que ele já está com a equipe, sem ler o que foi dito lá.
  ASSERT NOT ml.chat_site_ja_deixou_contato(cv) AND NOT ml.chat_site_ja_deixou_contato(gen_random_uuid()), 'disse que tem o contato que ninguém deixou';
  UPDATE ml.chat_site_conversas SET contato_hash = repeat('5', 64), contato_em = now(), evento_id = gen_random_uuid() WHERE id = cv;
  ASSERT ml.chat_site_ja_deixou_contato(cv), 'não viu o contato deixado na casa';
END
$t$;
ROLLBACK;
