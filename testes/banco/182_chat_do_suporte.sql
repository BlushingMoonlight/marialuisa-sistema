-- Dados inventados. Teste: o chat que vem do "Fale com o suporte" do site do RXSync (sql/182, DEC-399; travas 82 e 95).
-- O chat.iniciado com a origem.canal "suporte" abre a vez do chat como sempre (o pedido do titular), mas a vez leva o
-- manual de clientes, não o de vendas, e a marca "suporte"; a conversa que segue também; o chat comum ("chat") segue
-- com o de vendas; e o chat comum mais novo da mesma pessoa volta ao de vendas.
BEGIN;
DO $t$
DECLARE
  r jsonb; mp bigint; ka bigint; kb bigint; ca bigint; cb bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-182', 'UTF8')), 'hex');
  tel1 text := '5511934' || '586' || '011'; tel2 text := '5511934' || '586' || '012';
  h1 text := encode(sha256('chat182a'::bytea), 'hex'); h2 text := encode(sha256('chat182b'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_rxsync', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('clientes_rxsync', 'MANUAL DE CLIENTES INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas)
  VALUES ('rxsync', 'abc1234', E'# Conhecimento da Maria: RXSync\n\n## As respostas\n### Suporte inventado\n- id: R-001\n- resposta: inventada\n', '{}', 1);
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.touch_points SET ligado = false WHERE marca = 'rxsync';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.chat', 'rxsync.conhecimento');
  ev := jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000182001', 'tipo', 'chat.iniciado',
          'ocorrido_em', agora, 'ref_externa', 'CHAT-182A', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada A', 'telefone', tel1),
          'origem', jsonb_build_object('canal', 'suporte', 'pagina', '/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'base_legal', 'pedido_do_titular', 'texto_versao', 'pedido-chat-v1', 'marcado_em', agora),
          'dados', jsonb_build_object('duvida', 'Como troco o horário de atendimento da clínica inventada?'));
  r := ml.api_receber_evento(chave_rx, ev, 400, h1);
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000182002', 'ref_externa', 'CHAT-182B',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada B', 'telefone', tel2),
         'origem', jsonb_build_object('canal', 'chat', 'pagina', '/')), 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, contato_id INTO ca, ka FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h1);
  SELECT id, contato_id INTO cb, kb FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h2);
  ASSERT ca IS NOT NULL AND cb IS NOT NULL, 'os dois chats não abriram';
  -- O 93 dá a vez ao 21 (a ml.chats_a_fazer), como no teste 101.
  ASSERT (SELECT count(*) FROM ml.chats_a_fazer(10)) = 2, 'os dois chats não saíram';

  -- 1. O chat do suporte: a vez de sempre (o pedido do titular, só para responder), com o manual de clientes.
  ASSERT ml.chat_de_suporte(ka) AND NOT ml.chat_de_suporte(kb), 'o canal não foi lido';
  ASSERT (SELECT so_responder AND papel_negocio = 2 AND marca = 'rxsync' FROM ml.contatos WHERE id = ka), 'o contato do suporte mudou de papel ou de base';
  r := ml.contexto_da_retomada(ca);
  ASSERT (r->>'ok')::boolean AND (r->'retomada'->>'chat')::boolean AND (r->'retomada'->>'suporte')::boolean, 'a vez do suporte: ' || r::text;
  ASSERT strpos(r->>'manual', 'MANUAL DE CLIENTES') > 0 AND strpos(r->>'manual', 'MANUAL DE VENDAS') = 0, 'o manual do suporte: ' || (r->>'manual');
  ASSERT r->'retomada'->>'duvida' = 'Como troco o horário de atendimento da clínica inventada?', 'a dúvida do suporte';

  -- 2. O chat comum segue igual: o manual de vendas, sem a marca do suporte.
  r := ml.contexto_da_retomada(cb);
  ASSERT NOT (r->'retomada'->>'suporte')::boolean, 'o chat comum virou suporte';
  ASSERT strpos(r->>'manual', 'MANUAL DE VENDAS') > 0 AND strpos(r->>'manual', 'MANUAL DE CLIENTES') = 0, 'o manual do chat comum: ' || (r->>'manual');

  -- 3. A conversa que segue: o manual de clientes no suporte, o de vendas no chat comum.
  r := ml.conhecimento_da_conversa(ka);
  ASSERT strpos(r->>'manual', 'MANUAL DE CLIENTES') > 0 AND strpos(r->>'manual', 'MANUAL DE VENDAS') = 0, 'a conversa do suporte: ' || COALESCE(r->>'manual', 'nada');
  r := ml.conhecimento_da_conversa(kb);
  ASSERT strpos(r->>'manual', 'MANUAL DE VENDAS') > 0 AND strpos(r->>'manual', 'MANUAL DE CLIENTES') = 0, 'a conversa do chat comum: ' || COALESCE(r->>'manual', 'nada');

  -- 4. O chat comum mais novo da mesma pessoa vale: volta ao de vendas.
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, pagina, consentimento, base_legal, em)
  VALUES (ka, 'rxsync', 'chat.iniciado', 'chat', '/', false, 'pedido do titular (teste)', now() + interval '1 second');
  ASSERT NOT ml.chat_de_suporte(ka), 'o chat comum mais novo não valeu';
  r := ml.conhecimento_da_conversa(ka);
  ASSERT strpos(r->>'manual', 'MANUAL DE VENDAS') > 0, 'depois do chat comum, o de vendas';
END
$t$;
ROLLBACK;
