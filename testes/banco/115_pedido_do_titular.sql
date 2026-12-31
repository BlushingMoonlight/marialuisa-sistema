-- Teste: o pedido do titular no chat do site (sql/111, DEC-312, trava 95). Dados inventados.
-- O chat sem a caixa manda consentimento.base_legal = 'pedido_do_titular': a origem e o contato guardam a base legal do
-- art. 7º, V, com a versão do texto, sem contar como consentimento; a vez do chat abre e a resposta sai; nada sai por
-- iniciativa dela (a cobrança, a vez da retomada, o retorno, o lote de outra missão da marca com o mesmo número),
-- o recado do Jean sai, e a entrada seguinte do site não abre a retomada. A caixa do WhatsApp marcada depois, o cadastro
-- concluído e a clínica que vira cliente soltam a iniciativa. O evento antigo, sem o campo, segue como antes (a caixa marcada é consentimento).
BEGIN;
DO $t$
DECLARE
  r jsonb; mp bigint; ka bigint; kb bigint; kc bigint; kl bigint; mpr bigint; lt bigint; m1 bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-115', 'UTF8')), 'hex');
  tel1 text := '5511934' || '585' || '151'; tel2 text := '5511934' || '585' || '152'; tel3 text := '5511934' || '585' || '153';
  h1 text := encode(sha256('pedido115a'::bytea), 'hex'); h2 text := encode(sha256('pedido115b'::bytea), 'hex');
  h3 text := encode(sha256('pedido115c'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  todo_dia jsonb := '{"dias":[1,2,3,4,5,6,7]}';
  ev jsonb; o record;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_rxsync', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('prospeccao', 'MANUAL DE PROSPECÇÃO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = todo_dia WHERE id = mp;
  UPDATE ml.touch_points SET ligado = true WHERE marca = 'rxsync' AND nome <> 'rxsync.textos_fixos';

  -- 1. O chat novo: o pedido do titular.
  ev := jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000115001', 'tipo', 'chat.iniciado',
          'ocorrido_em', agora, 'ref_externa', 'CHAT-115A', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada A', 'telefone', tel1),
          'origem', jsonb_build_object('canal', 'chat', 'pagina', '/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'base_legal', 'pedido_do_titular',
                                              'texto_versao', 'pedido-chat-2026-12-v1', 'marcado_em', agora),
          'dados', jsonb_build_object('duvida', 'A assistente confirma a consulta pelo WhatsApp?'));
  r := ml.api_receber_evento(chave_rx, ev, 400, h1);
  ASSERT (r->>'codigo')::int = 202, 'o evento do pedido não entrou: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO ka FROM ml.contatos WHERE numero_hmac = h1 AND marca = 'rxsync';
  ASSERT ka IS NOT NULL, 'o contato do pedido não nasceu';
  ASSERT (SELECT so_responder FROM ml.contatos WHERE id = ka), 'o contato do pedido não ficou só para responder';
  ASSERT (SELECT base_legal LIKE 'pedido do titular (art. 7º, V): procedimentos preliminares a contrato;%' AND base_legal LIKE '%pedido-chat-2026-12-v1%' FROM ml.contatos WHERE id = ka),
    'a base legal do contato: ' || (SELECT base_legal FROM ml.contatos WHERE id = ka);
  SELECT * INTO o FROM ml.origens_do_contato WHERE contato_id = ka ORDER BY id DESC LIMIT 1;
  ASSERT NOT o.consentimento AND o.texto_versao = 'pedido-chat-2026-12-v1' AND o.base_legal LIKE 'pedido do titular (art. 7º, V)%',
    'a origem do pedido: ' || row_to_json(o)::text;
  -- A vez do chat abre: é a resposta ao pedido.
  ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = ka AND gatilho = 'chat.iniciado'), 'a vez do chat não abriu';

  -- 2. A resposta sai; a iniciativa dela, não.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h1, 'saida', 'Uma resposta inventada.', 'na_fila') RETURNING id INTO m1;
  r := ml.liberar_envio(m1);
  ASSERT (r->>'liberar')::boolean, 'a resposta ao pedido não saiu: ' || r::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) VALUES (ka, h1, 'saida', 'Uma cobrança inventada.', 'na_fila', 'cobranca') RETURNING id INTO m1;
  r := ml.liberar_envio(m1);
  ASSERT r->>'motivo' = 'so_responder' AND (SELECT estado = 'descartada' AND motivo = 'so_responder' FROM ml.mensagens WHERE id = m1), 'a cobrança saiu: ' || r::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) VALUES (ka, h1, 'saida', 'Uma retomada inventada.', 'na_fila', 'retomada') RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'a vez da retomada saiu';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno) VALUES (ka, h1, 'saida', 'Um retorno inventado.', 'na_fila', true) RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'o retorno saiu';
  -- O lote de uma prospecção da mesma marca para o mesmo número também não sai.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true, todo_dia) RETURNING id INTO mpr;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mpr, 'empresa', 'Clínica Inventada 115', tel1, h1, 'pesquisa', 'Busca inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'a_contatar', false, 'rxsync', 4)
  RETURNING id INTO kl;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (mpr, 'primeiro', true) RETURNING id INTO lt;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (kl, h1, lt, 'saida', 'Uma abertura inventada.', 'na_fila') RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'o lote da prospecção saiu a quem só pediu a resposta';

  -- O recado do Jean sai.
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (mp, 'recado', true) RETURNING id INTO lt;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (ka, h1, lt, 'saida', 'Um recado inventado do Jean.', 'na_fila') RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' IS DISTINCT FROM 'so_responder', 'o recado do Jean não saiu a quem só pediu a resposta';

  -- 3. A entrada seguinte do site (a ficha, sem a caixa) não abre a retomada: a vez do chat acabou antes, para a ficha
  -- poder abrir a dela se a trava faltasse.
  UPDATE ml.retomadas SET estado = 'fim', motivo = 'respondeu', acabou_em = now() WHERE contato_id = ka;
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000115002', 'tipo', 'ficha.iniciada',
         'ocorrido_em', agora, 'ref_externa', 'FICHA-115A', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada A', 'telefone', tel1),
         'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/cadastro')), 400, h1);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = ka AND gatilho = 'ficha.iniciada'), 'a ficha abriu a retomada de quem só pediu a resposta';
  ASSERT (SELECT so_responder FROM ml.contatos WHERE id = ka), 'a ficha sem a caixa soltou a iniciativa';

  -- 4. A própria pessoa marca a caixa do WhatsApp: a base vira o consentimento e a iniciativa volta.
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000115003', 'tipo', 'ficha.iniciada',
         'ocorrido_em', agora, 'ref_externa', 'FICHA-115A', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada A', 'telefone', tel1),
         'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/cadastro'),
         'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v2', 'marcado_em', agora)), 400, h1);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT NOT so_responder AND base_legal LIKE 'consentimento: a caixa do WhatsApp%' FROM ml.contatos WHERE id = ka),
    'a caixa marcada não soltou: ' || (SELECT base_legal FROM ml.contatos WHERE id = ka);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) VALUES (ka, h1, 'saida', 'Outra iniciativa inventada.', 'na_fila', 'retomada') RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' IS DISTINCT FROM 'so_responder', 'a iniciativa não voltou com a caixa marcada';

  -- 5. Quem conclui o cadastro (a ficha.concluida) solta, e as boas-vindas abrem.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000115005', 'ref_externa', 'CHAT-115C',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada C', 'telefone', tel3)), 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO kc FROM ml.contatos WHERE numero_hmac = h3 AND marca = 'rxsync';
  ASSERT (SELECT so_responder FROM ml.contatos WHERE id = kc), 'o contato C não ficou só para responder';
  UPDATE ml.retomadas SET estado = 'fim', motivo = 'respondeu', acabou_em = now() WHERE contato_id = kc;
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000115006', 'tipo', 'ficha.concluida',
         'ocorrido_em', agora, 'ref_externa', 'CHAT-115C', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada C', 'telefone', tel3),
         'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/cadastro')), 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT (SELECT so_responder FROM ml.contatos WHERE id = kc), 'o cadastro concluído não soltou';
  ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = kc AND gatilho = 'ficha.concluida'), 'as boas-vindas não abriram';

  -- 6. A clínica que vira cliente solta todos os contatos da marca com o número: a cobrança sai.
  UPDATE ml.contatos SET so_responder = true WHERE id = kc;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mpr, 'empresa', 'Clínica Inventada C', tel3, h3, 'cliente', 'Evento inventado', 'execução do contrato: inventado', 'a_contatar', false, 'rxsync', 2);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = h3 AND so_responder), 'virar cliente não soltou';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) VALUES (kc, h3, 'saida', 'Uma cobrança inventada.', 'na_fila', 'cobranca') RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' IS DISTINCT FROM 'so_responder', 'a cobrança da cliente foi descartada';

  -- 7. O evento antigo, sem a base legal: a caixa marcada é consentimento, como antes, e o contato não fica só para responder.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000115004', 'ref_externa', 'CHAT-115B',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada B', 'telefone', tel2),
         'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora)), 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO kb FROM ml.contatos WHERE numero_hmac = h2 AND marca = 'rxsync';
  ASSERT kb IS NOT NULL AND NOT (SELECT so_responder FROM ml.contatos WHERE id = kb), 'o evento antigo ficou só para responder';
  ASSERT (SELECT base_legal LIKE 'consentimento: a caixa do WhatsApp%' FROM ml.contatos WHERE id = kb), 'o evento antigo mudou a base legal';
  SELECT * INTO o FROM ml.origens_do_contato WHERE contato_id = kb ORDER BY id DESC LIMIT 1;
  ASSERT o.consentimento AND o.texto_versao = 'v1', 'a origem do evento antigo: ' || row_to_json(o)::text;
  ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = kb AND gatilho = 'chat.iniciado'), 'a vez do chat antigo não abriu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE so_responder AND id <> ka AND marca = 'rxsync'), 'outro contato ficou só para responder';
END
$t$;
ROLLBACK;
