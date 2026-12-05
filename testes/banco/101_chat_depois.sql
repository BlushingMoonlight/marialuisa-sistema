-- Teste: o que ficou para depois no chat do site do RXSync (sql/096, DEC-287; travas 2 e 13). A vez cujo 21 falhou
-- volta 10 minutos depois, até 2 vezes, dentro do prazo, e não volta com a resposta da pessoa, com outra vez do site
-- aberta, com o touch point desligado nem com algo já saído; a resposta longa demais também volta. Quando ela não sabe,
-- a dúvida fica até 7 dias e vai ao 21 no modo de sempre (ml.duvida_do_chat); quando ela responde, sai na hora; e sai
-- com a resposta descartada, depois do prazo sem nada saído, depois de 7 dias e quando a pessoa sai. A resposta entra
-- uma vez só (o 21 atrasado); a volta não vem com o contato pausado nem com um chat mais novo. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; x record; mp bigint; ka bigint; kb bigint; kc bigint; kd bigint; ca bigint; cb bigint; cc bigint; cd bigint; v bigint; dem bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-101', 'UTF8')), 'hex');
  tel1 text := '5511934' || '585' || '011'; tel2 text := '5511934' || '585' || '012'; tel3 text := '5511934' || '585' || '013';
  tel4 text := '5511934' || '585' || '014';
  h1 text := encode(sha256('chat101a'::bytea), 'hex'); h2 text := encode(sha256('chat101b'::bytea), 'hex');
  h3 text := encode(sha256('chat101c'::bytea), 'hex'); h4 text := encode(sha256('chat101d'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb; nunca jsonb; era text;
  -- A vez dada como feita há 11 minutos (o 21 falhou: nada gravou).
  passou CONSTANT interval := interval '11 minutes';
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_rxsync', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('prospeccao', 'MANUAL DE PROSPECÇÃO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  nunca := jsonb_build_object('dias', (SELECT jsonb_agg(d) FROM generate_series(1, 7) d
                                        WHERE d <> extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int));
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = nunca WHERE id = mp;
  UPDATE ml.touch_points SET ligado = false WHERE marca = 'rxsync';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.chat', 'rxsync.demonstracao');
  ev := jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000101001', 'tipo', 'chat.iniciado',
          'ocorrido_em', agora, 'ref_externa', 'CHAT-101A', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada A', 'telefone', tel1),
          'origem', jsonb_build_object('canal', 'chat', 'pagina', '/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora),
          'dados', jsonb_build_object('duvida', 'A assistente confirma a consulta pelo WhatsApp?'));
  r := ml.api_receber_evento(chave_rx, ev, 400, h1);
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000101002', 'ref_externa', 'CHAT-101B',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada B', 'telefone', tel2), 'dados', jsonb_build_object('duvida', 'Integra com o sistema de prontuário inventado?')), 400, h2);
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000101003', 'ref_externa', 'CHAT-101C',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada C', 'telefone', tel3), 'dados', jsonb_build_object('duvida', 'Tem lembrete na véspera?')), 400, h3);
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000101004', 'ref_externa', 'CHAT-101D',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada D', 'telefone', tel4), 'dados', jsonb_build_object('duvida', 'Quanto tempo leva para começar?')), 400, h4);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, contato_id INTO ca, ka FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h1);
  SELECT id, contato_id INTO cb, kb FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h2);
  SELECT id, contato_id INTO cc, kc FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h3);
  SELECT id, contato_id INTO cd, kd FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h4);
  ASSERT ca IS NOT NULL AND cb IS NOT NULL AND cc IS NOT NULL AND cd IS NOT NULL, 'os quatro chats não abriram';
  ASSERT (SELECT count(*) FROM ml.chats_a_fazer(10)) = 4, 'os quatro chats não saíram';
  ASSERT (SELECT bool_and(chat_tentativas = 0) FROM ml.retomadas WHERE id IN (ca, cb, cc, cd)), 'as tentativas não começam em zero';

  -- 1. O 21 falhou na vez A (nada gravou): antes de 10 minutos, ela não volta; depois, volta uma vez, atrasada.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = ca), 'voltou antes de 10 minutos';
  UPDATE ml.retomadas SET acabou_em = now() - passou WHERE id = ca;
  SELECT * INTO x FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = ca;
  ASSERT x.retomada_id = ca AND x.missao_id = mp, 'a vez do 21 que falhou não voltou';
  ASSERT (SELECT estado = 'fim' AND motivo = 'tres_contatos' AND chat_tentativas = 1 AND detalhe ? 'duvida' FROM ml.retomadas WHERE id = ca), 'a volta não contou';
  ASSERT (ml.contexto_da_retomada(ca)->'retomada'->>'duvida') = 'A assistente confirma a consulta pelo WhatsApp?', 'a volta sem a dúvida';
  -- Falhou de novo: volta a segunda vez; na terceira, não.
  UPDATE ml.retomadas SET acabou_em = now() - passou WHERE id = ca;
  ASSERT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = ca), 'a segunda volta não veio';
  UPDATE ml.retomadas SET acabou_em = now() - passou WHERE id = ca;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = ca), 'voltou mais de 2 vezes';
  ASSERT (SELECT estado = 'fim' AND chat_tentativas = 2 FROM ml.retomadas WHERE id = ca), 'a terceira mexeu na vez';
  -- Passado o prazo de 1 dia sem nada saído, a dúvida sai.
  UPDATE ml.retomadas SET evento_em = now() - interval '25 hours' WHERE id = ca;
  PERFORM ml.chats_a_fazer(10);
  ASSERT NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = ca), 'a dúvida ficou depois do prazo sem nada saído';

  -- 2. O que não deixa voltar: a resposta da pessoa no WhatsApp, o touch point desligado, outra vez do site aberta e o
  -- prazo. E, sem nada disso, a resposta longa demais volta (a dúvida fica).
  r := ml.gravar_retomada(cd, repeat('Uma resposta inventada longa demais. ', 60), 'respondeu');
  ASSERT r->>'motivo' = 'resposta_longa' AND (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = cd), 'a resposta longa: ' || r::text;
  UPDATE ml.retomadas SET acabou_em = now() - passou WHERE id = cd;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kd, h4, 'entrada', 'oi, mandei no site', 'recebida');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cd), 'voltou com a resposta da pessoa';
  DELETE FROM ml.mensagens WHERE contato_id = kd AND direcao = 'entrada';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.chat';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cd), 'voltou com o touch point desligado';
  ASSERT (SELECT estado = 'fim' AND chat_tentativas = 0 FROM ml.retomadas WHERE id = cd), 'o touch point desligado gastou a volta';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.chat';
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em)
  VALUES (kd, 'rxsync', 'formulario.enviado', now(), now() + interval '1 day', 'esperando', 0, now() + interval '1 day') RETURNING id INTO dem;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cd), 'voltou com outra vez do site aberta';
  DELETE FROM ml.retomadas WHERE id = dem;
  -- O contato pausado não deixa voltar (nem gasta a volta).
  UPDATE ml.contatos SET pausado_em = now() WHERE id = kd;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cd), 'voltou com o contato pausado';
  ASSERT (SELECT estado = 'fim' AND chat_tentativas = 0 FROM ml.retomadas WHERE id = cd), 'o contato pausado gastou a volta';
  UPDATE ml.contatos SET pausado_em = NULL WHERE id = kd;
  -- Um chat mais novo da pessoa (já feito) não deixa o antigo voltar depois dele.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em, acabou_em, motivo)
  VALUES (kd, 'rxsync', 'chat.iniciado', now() + interval '1 minute', now() + interval '1 minute', 'fim', 1, now(), now(), 'tres_contatos') RETURNING id INTO dem;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cd), 'o chat antigo voltou depois do novo';
  DELETE FROM ml.retomadas WHERE id = dem;
  UPDATE ml.retomadas SET evento_em = now() - interval '25 hours' WHERE id = cd;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cd), 'voltou depois do prazo';
  UPDATE ml.retomadas SET evento_em = now() - interval '20 minutes', acabou_em = now() - passou WHERE id = cd;
  UPDATE ml.retomadas SET detalhe = detalhe || '{"duvida": "Quanto tempo leva para começar?"}' WHERE id = cd;
  ASSERT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cd), 'a resposta longa não voltou';
  ASSERT (ml.contexto_da_retomada(cd)->'retomada'->>'atrasado')::boolean, 'a volta não pediu desculpa pela demora';

  -- 3. Quando ela responde, a dúvida sai e nada vai ao 21 depois; e nada volta (já saiu).
  r := ml.gravar_retomada(cc, 'Tem, sim: o lembrete sai na véspera.', 'respondeu');
  ASSERT (r->>'ok')::boolean AND NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = cc), 'a dúvida ficou depois da resposta';
  ASSERT ml.duvida_do_chat(kc) IS NULL, 'a dúvida respondida foi ao 21';
  UPDATE ml.retomadas SET acabou_em = now() - passou, detalhe = detalhe || '{"duvida": "Tem lembrete na véspera?"}' WHERE id = cc;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cc), 'voltou com a resposta já na fila';
  -- Um 21 atrasado grava depois da resposta: nada entra de novo.
  r := ml.gravar_retomada(cc, 'Tem, sim: o lembrete sai na véspera.', 'respondeu');
  ASSERT r->>'motivo' = 'ja_saiu' AND (SELECT count(*) FROM ml.mensagens WHERE contato_id = kc AND direcao = 'saida') = 1, 'a resposta entrou duas vezes: ' || r::text;
  UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = cc;

  -- 4. Quando ela não sabe, a dúvida fica e vai ao 21 quando a pessoa responder; não volta (a apresentação saiu).
  r := ml.gravar_retomada(cb, 'Vou ver.', 'precisa_do_jean');
  v := (r->>'na_fila')::bigint;
  ASSERT v IS NOT NULL AND (SELECT detalhe->>'duvida' = 'Integra com o sistema de prontuário inventado?' FROM ml.retomadas WHERE id = cb), 'a dúvida saiu quando ela não sabia';
  ASSERT ml.duvida_do_chat(kb) = 'Integra com o sistema de prontuário inventado?', 'a dúvida não foi ao 21';
  UPDATE ml.retomadas SET acabou_em = now() - passou WHERE id = cb;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10) c WHERE c.retomada_id = cb), 'voltou depois da apresentação';
  ASSERT ml.duvida_do_chat(kb) IS NOT NULL, 'a dúvida saiu antes dos 7 dias';
  -- Só do contato certo, e nada de quem nunca usou o chat.
  ASSERT ml.duvida_do_chat(ka) IS NULL AND ml.duvida_do_chat(NULL) IS NULL, 'a dúvida de outro ou de ninguém';
  -- A apresentação descartada (o "parar tudo" segurou por 24 horas): a dúvida não vai mais ao 21.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'chamada_velha' WHERE id = v;
  ASSERT ml.duvida_do_chat(kb) IS NULL, 'a dúvida foi ao 21 com a apresentação descartada';
  -- E, passado o prazo, a dúvida sai do detalhe (a apresentação descartada conta como nada saído).
  UPDATE ml.retomadas SET evento_em = now() - interval '25 hours' WHERE id = cb;
  UPDATE ml.mensagens SET chamada_em = (SELECT evento_em FROM ml.retomadas WHERE id = cb) WHERE id = v;
  PERFORM ml.chats_a_fazer(10);
  ASSERT NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = cb), 'a dúvida ficou com a apresentação descartada';
  UPDATE ml.retomadas SET evento_em = now() - interval '20 minutes', detalhe = detalhe || '{"duvida": "Integra com o sistema de prontuário inventado?"}' WHERE id = cb;
  UPDATE ml.mensagens SET estado = 'enviada', motivo = NULL, chamada_em = (SELECT evento_em FROM ml.retomadas WHERE id = cb) WHERE id = v;
  ASSERT ml.duvida_do_chat(kb) IS NOT NULL, 'a dúvida não voltou ao 21 (o teste)';
  -- A pessoa saiu: a dúvida sai.
  SELECT estado INTO era FROM ml.contatos WHERE id = kb;
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = kb;
  ASSERT ml.duvida_do_chat(kb) IS NULL, 'a dúvida foi ao 21 de quem saiu';
  PERFORM ml.chats_a_fazer(10);
  ASSERT NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = cb), 'a dúvida de quem saiu ficou';
  -- Depois de 7 dias, também sai.
  UPDATE ml.contatos SET estado = era WHERE id = kb;
  UPDATE ml.retomadas SET detalhe = detalhe || '{"duvida": "Integra com o sistema de prontuário inventado?"}', acabou_em = now() - interval '8 days',
                         evento_em = now() - interval '8 days' WHERE id = cb;
  UPDATE ml.mensagens SET chamada_em = now() - interval '8 days' WHERE id = v;
  ASSERT ml.duvida_do_chat(kb) IS NULL, 'a dúvida de mais de 7 dias foi ao 21';
  PERFORM ml.chats_a_fazer(10);
  ASSERT NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = cb), 'a dúvida de mais de 7 dias ficou';

  -- 5. O "parar tudo" segura a volta (a limpeza vale sempre).
  UPDATE ml.retomadas SET acabou_em = now() - passou, evento_em = now() - interval '20 minutes', chat_tentativas = 0,
                         detalhe = detalhe || '{"duvida": "A assistente confirma a consulta pelo WhatsApp?"}' WHERE id = ca;
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(10)), 'o parar tudo não segurou a volta';
  ASSERT (SELECT estado = 'fim' AND chat_tentativas = 0 FROM ml.retomadas WHERE id = ca), 'o parar tudo gastou a volta';
  UPDATE ml.estado_geral SET parado = false WHERE id;
END
$t$;
ROLLBACK;
