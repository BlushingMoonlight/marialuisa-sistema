-- Teste: as conversas, do que chega ao que sai (o 20, o 21, o 22 e o 23; DEC-083). Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('conv' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 20) n;
DO $t$
DECLARE
  b jsonb := '{"objetivo":"camisetas","publico":"gráficas","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}';
  r jsonb; m bigint; k1 bigint; k2 bigint; g bigint; e bigint; f record; i int;
BEGIN
  PERFORM ml.publicar_manual('orcamento', 'Manual de teste.', repeat('a', 40));
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  r := ml.comando_criar_missao(b, jsonb_build_array(
    jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7801','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público'),
    jsonb_build_object('tipo','empresa','nome','B','numero','11 3456-7802','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','site','base_legal','contato público'),
    jsonb_build_object('tipo','grupo','nome','G','numero','120363000000000001@g.us','numero_hmac',(SELECT x FROM h WHERE n=3),'origem','convite_pesquisa','origem_detalhe','convite','base_legal','grupo público')),
    'Bom dia, vocês fazem camisetas?');
  ASSERT (r->>'ok')::boolean, 'missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=1);
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=2);
  SELECT id INTO g FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=3);

  -- O 22: a primeira mensagem sai (liberada e conferida); ao sair, o contato fica "contatado".
  i := 0;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, ARRAY['5548999990000', 'jean@exemplo.invalid']) LOOP
    ASSERT f.acao = 'enviar', 'primeira mensagem não liberada: ' || f.acao;
    PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL); i := i + 1;
  END LOOP;
  ASSERT i = 3, 'saíram ' || i;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k1) = 'contatado', 'não ficou contatado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, '{}')), 'saiu duas vezes';

  -- A lista dos que ela não responde: nada é guardado; o pedido de saída vira bloqueio em silêncio.
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES ((SELECT x FROM h WHERE n=9), '0009');
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=9), (SELECT x FROM h WHERE n=9), false, 'oi', 'texto', '{}');
  ASSERT r->>'acao' = 'ignorar' AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE numero_hmac = (SELECT x FROM h WHERE n=9)), 'a lista guardou: ' || r::text;
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=9), (SELECT x FROM h WHERE n=9), false, 'pare', 'texto', '{}');
  ASSERT r->>'acao' = 'ignorar' AND EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = (SELECT x FROM h WHERE n=9)), 'saída da lista sem bloqueio';

  -- De fora de missão: guarda só que houve mensagem, sem texto, e avisa uma vez por dia.
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=10), (SELECT x FROM h WHERE n=10), false, 'quem é?', 'texto', '{}');
  ASSERT r->>'aviso' = 'mensagem_de_fora', 'de fora sem aviso: ' || r::text;
  ASSERT (SELECT texto FROM ml.mensagens WHERE numero_hmac = (SELECT x FROM h WHERE n=10)) IS NULL, 'guardou texto de fora';
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=10), (SELECT x FROM h WHERE n=10), false, 'oi?', 'texto', '{}');
  ASSERT r->>'aviso' IS NULL, 'avisou duas vezes no dia';

  -- O áudio de um contato pede a transcrição antes, sem guardar nada.
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, NULL, 'audio', '{}');
  ASSERT r->>'acao' = 'transcrever' AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k1 AND direcao = 'entrada'), 'áudio: ' || r::text;

  -- Pessoa ou robô: a resposta fixa diz que é IA e o em_nome_de, e entra na fila (trava 5).
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'Você é um robô?', 'texto', '{}');
  ASSERT r->>'acao' = 'fixa', 'robô: ' || r::text;
  ASSERT (SELECT texto FROM ml.mensagens WHERE contato_id = k1 AND estado = 'na_fila') LIKE 'Sou uma assistente virtual, uma IA, e cuido desse orçamento pra AVX.%', 'resposta do robô errada';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k1) = 'respondeu', 'não ficou respondeu';
  -- Para quem é e fechar.
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'É pra quem? Qual o CNPJ?', 'texto', '{}');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k1 AND estado = 'na_fila' AND texto LIKE 'O pedido é pra AVX.%') = 1, 'para quem: ' || r::text;
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'Pode fechar, manda o pix', 'texto', '{}');
  ASSERT r->>'aviso' = 'quer_fechar' AND (SELECT estado FROM ml.contatos WHERE id = k1) = 'quer_fechar', 'fechar: ' || r::text;
  -- As respostas fixas passam pela conferência de saída e saem na mesma rodada, da mais velha para a mais nova (o 22
  -- manda uma de cada vez, nessa ordem; DEC-097).
  i := 0; e := 0;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, ARRAY['5548999990000']) LOOP
    ASSERT f.acao = 'enviar', 'resposta fixa retida: ' || COALESCE(f.motivo, f.acao);
    ASSERT f.mensagem_id > e, 'a fila trocou a ordem';
    e := f.mensagem_id;
    PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL); i := i + 1;
  END LOOP;
  ASSERT i = 3, 'respostas fixas que saíram: ' || i;

  -- A mensagem comum vai à IA; o número citado no texto é anotado (travas 9 e 24).
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=2), (SELECT x FROM h WHERE n=2), false, 'Fica 25 reais a peça, entrega em 10 dias', 'texto', ARRAY[(SELECT x FROM h WHERE n=11)]);
  ASSERT r->>'acao' = 'ia', 'não foi à IA: ' || r::text;
  e := (r->>'mensagem_id')::bigint;
  ASSERT EXISTS (SELECT 1 FROM ml.numeros_citados WHERE numero_hmac = (SELECT x FROM h WHERE n=11)), 'número citado não anotado';
  -- O contexto: o manual, o briefing e só esta conversa, sem dado do Jean.
  r := ml.contexto_da_resposta(e, NULL);
  ASSERT (r->>'ok')::boolean AND r->>'manual' = 'Manual de teste.' AND jsonb_array_length(r->'conversa') = 2, 'contexto: ' || r::text;
  ASSERT position('Você é um robô' IN r::text) = 0, 'o contexto trouxe outra conversa';
  ASSERT ml.ler_conversa(k1)->'mensagens'->0->>'estado' = 'enviada', 'a Ler conversa sem o estado';
  -- Chegou outra antes de a IA responder: a mais velha não responde.
  PERFORM ml.receber_mensagem((SELECT x FROM h WHERE n=2), (SELECT x FROM h WHERE n=2), false, 'Ah, e o frete é grátis', 'texto', '{}');
  ASSERT ml.contexto_da_resposta(e, NULL)->>'motivo' = 'mais_nova', 'a mais velha respondeu';
  -- A resposta da mais velha, que chega depois, não é gravada.
  ASSERT ml.gravar_resposta(e, k2, 'Resposta velha', NULL, NULL, NULL, 'respondeu')->>'motivo' = 'mais_nova', 'gravou a resposta da mais velha';
  e := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'entrada');
  -- O que a IA devolve: a resposta na fila, os campos e o estado; preço que não é número fica de fora.
  r := ml.gravar_resposta(e, k2, 'Obrigada! Qual a forma de pagamento?', '25,00', '2026-12-20', 'frete grátis', 'proposta_recebida');
  ASSERT (r->>'ok')::boolean AND r->>'aviso' IS NULL, 'gravar: ' || r::text;
  ASSERT (SELECT preco FROM ml.campos_extraidos WHERE contato_id = k2) = 25 AND (SELECT estado FROM ml.contatos WHERE id = k2) = 'proposta_recebida', 'campos ou estado';
  r := ml.gravar_resposta(e, k2, '', 'uns 30', 'amanhã', NULL, 'saiu');
  ASSERT (SELECT preco FROM ml.campos_extraidos WHERE contato_id = k2) = 25 AND (SELECT estado FROM ml.contatos WHERE id = k2) = 'proposta_recebida', 'a IA marcou saiu ou apagou o preço';
  -- Uma segunda resposta à mesma mensagem não entra, e o aviso que ela trazia vai (DEC-544).
  r := ml.gravar_resposta(e, k2, 'Vou ver com quem decide.', NULL, NULL, NULL, 'precisa_do_jean');
  ASSERT r->>'motivo' = 'ja_respondida' AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2 AND texto = 'Vou ver com quem decide.'), 'gravou duas respostas à mesma mensagem';
  ASSERT r->>'aviso' = 'precisa_do_jean', 'sem aviso de precisa do Jean';
  PERFORM ml.gravar_resposta(e, k2, '', NULL, NULL, NULL, 'respondeu');
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k2) = 'precisa_do_jean', 'a IA rebaixou o estado';

  -- A conferência de saída retém (emoji, trava 6) e a resposta com mais de 24 horas é escrita de novo.
  PERFORM ml.enfileirar_resposta(k2, 'Combinado 🙂', 'texto');
  UPDATE ml.mensagens SET criada_em = now() - interval '25 hours' WHERE contato_id = k2 AND estado = 'na_fila' AND texto = 'Obrigada! Qual a forma de pagamento?';
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, '{}') LOOP
    IF f.acao = 'enviar' THEN PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL); END IF;
    IF f.acao = 'reescrever' THEN ASSERT f.entrada_id = e, 'reescrever sem a última mensagem'; END IF;
  END LOOP;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'Combinado 🙂' AND estado = 'retida' AND motivo = 'emoji'), 'emoji saiu';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'Obrigada! Qual a forma de pagamento?' AND motivo = 'resposta_velha'), 'resposta velha saiu';

  -- A falha da Evolution: tenta 3 vezes e retém.
  e := ml.enfileirar_resposta(k2, 'Teste de falha', 'texto');
  FOR i IN 1..3 LOOP
    UPDATE ml.mensagens SET tentou_em = NULL WHERE id = e;
    PERFORM ml.fila_para_enviar(10, '{}');
    IF i < 3 THEN ASSERT NOT (ml.falha_no_envio(e, NULL)->>'retida')::boolean, 'reteve cedo'; END IF;
  END LOOP;
  ASSERT (ml.falha_no_envio(e, NULL)->>'retida')::boolean, 'não reteve na terceira';

  -- O opt-out: grava o bloqueio, descarta a fila, confirma (fora de grupo); no grupo, para de escrever no grupo.
  PERFORM ml.enfileirar_resposta(k1, 'Mais uma', 'texto');
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'Não quero mais receber mensagens', 'texto', '{}');
  ASSERT r->>'acao' = 'confirmar_saida' AND r->>'texto' = ml.texto_fixo('saida', NULL), 'opt-out: ' || r::text;
  ASSERT ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'pare', 'texto', '{}')->>'acao' = 'nada', 'confirmou duas vezes';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k1) = 'saiu' AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k1 AND estado = 'na_fila'), 'opt-out sem efeito';
  -- Num grupo, sem o telefone de quem escreveu: não vai à IA, não guarda o texto, avisa uma vez.
  r := ml.receber_mensagem(NULL, (SELECT x FROM h WHERE n=3), true, 'quanto fica?', 'texto', '{}');
  ASSERT r->>'acao' = 'nada' AND r->>'aviso' = 'mensagem_sem_numero', 'grupo sem o telefone: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'quanto fica?'), 'guardou o texto sem o telefone';
  ASSERT ml.receber_mensagem(NULL, (SELECT x FROM h WHERE n=3), true, 'oi', 'texto', '{}')->>'aviso' IS NULL, 'avisou duas vezes';
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=12), (SELECT x FROM h WHERE n=3), true, 'me tira dessa lista', 'texto', '{}');
  ASSERT r->>'acao' = 'nada' AND (SELECT estado FROM ml.contatos WHERE id = g) = 'saiu', 'grupo: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = (SELECT x FROM h WHERE n=12)), 'a pessoa do grupo não foi bloqueada';
  -- Com o "parar tudo" ligado, o opt-out vale sem confirmar.
  UPDATE ml.estado_geral SET parado = true WHERE id;
  r := ml.receber_mensagem((SELECT x FROM h WHERE n=2), (SELECT x FROM h WHERE n=2), false, 'pare', 'texto', '{}');
  ASSERT r->>'acao' = 'nada' AND EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = (SELECT x FROM h WHERE n=2)), 'parar tudo confirmou';
  UPDATE ml.estado_geral SET parado = false WHERE id;
END
$t$;
ROLLBACK;

-- O lembrete: só quem recebeu uma mensagem há mais de 2 dias e não respondeu, uma vez.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('lemb' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 3) n;
DO $t$
DECLARE r jsonb; k1 bigint;
BEGIN
  PERFORM ml.publicar_manual('orcamento', 'Manual de teste.', repeat('a', 40));
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  r := ml.comando_criar_missao('{"objetivo":"x","publico":"y","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
    jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7801','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')), 'Oi');
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=1);
  PERFORM ml.marcar_enviada((SELECT mensagem_id FROM ml.fila_para_enviar(5, '{}') LIMIT 1), NULL, NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar()), 'lembrou antes de 2 dias';
  UPDATE ml.mensagens SET enviada_em = now() - interval '60 hours' WHERE contato_id = k1;
  ASSERT (SELECT contato_id FROM ml.contatos_para_lembrar()) = k1, 'não lembrou';
  ASSERT (ml.contexto_da_resposta(NULL, k1)->>'ok')::boolean, 'sem contexto para lembrar';
  r := ml.gravar_resposta(NULL, k1, 'Oi, conseguiu ver?', NULL, NULL, NULL, NULL);
  PERFORM ml.marcar_enviada((SELECT mensagem_id FROM ml.fila_para_enviar(5, '{}') LIMIT 1), NULL, NULL);
  UPDATE ml.mensagens SET enviada_em = now() - interval '60 hours' WHERE contato_id = k1;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar()), 'lembrou duas vezes';
  -- Depois de 3 dias, a IA não é perguntada de novo.
  DELETE FROM ml.mensagens WHERE contato_id = k1 AND texto = 'Oi, conseguiu ver?';
  UPDATE ml.mensagens SET enviada_em = now() - interval '4 days' WHERE contato_id = k1;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar()), 'perguntou à IA depois do terceiro dia';
END
$t$;
ROLLBACK;

-- A fila não trava: 60 mensagens que esperam (a missão pausada) não tiram a vez da que pode sair (DEC-083).
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('fila' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 3) n;
DO $t$
DECLARE r jsonb; m1 bigint; k1 bigint; k2 bigint; i int;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  r := ml.comando_criar_missao('{"objetivo":"x","publico":"y","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
    jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7801','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')), 'Oi');
  m1 := (r->>'missao_id')::bigint;
  SELECT id INTO k1 FROM ml.contatos WHERE missao_id = m1;
  PERFORM ml.encerrar_missao(m1, 'pausar', false, '{}');
  FOR i IN 1..60 LOOP PERFORM ml.enfileirar_resposta(k1, 'Espera ' || i, 'texto'); END LOOP;
  r := ml.comando_criar_missao('{"objetivo":"x","publico":"y","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
    jsonb_build_array(jsonb_build_object('tipo','empresa','nome','B','numero','11 3456-7802','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')), 'Olá');
  SELECT id INTO k2 FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint;
  ASSERT (SELECT count(*) FROM ml.fila_para_enviar(5, '{}') f WHERE f.contato_id = k2 AND f.acao = 'enviar') = 1, 'a fila travou';
  -- Com o "parar tudo", a fila nem é olhada.
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}')), 'saiu com o parar tudo';
END
$t$;
ROLLBACK;
