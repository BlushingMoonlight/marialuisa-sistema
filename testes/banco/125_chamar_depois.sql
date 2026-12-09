-- Teste: quem só pediu a resposta e pede, na conversa, para ser chamado depois (sql/122, DEC-327, trava 107). Dados
-- inventados. Sem o pedido, nenhum retorno é escrito nem sai; o pedido só vale com a frase da pessoa (a IA sozinha não
-- solta) e de daqui a 5 minutos até 5 meses; o retorno pedido é escrito na hora pedida e sai, um só; depois dele, o
-- outro retorno, a retomada e o retorno sem pedido não saem, e o contato continua só para responder. O "agora não" com
-- o pedido reabre o acompanhamento no dia pedido; o pedido novo troca o antigo; a quem não é só para responder, nada muda.
BEGIN;
DO $t$
DECLARE
  r jsonb; mp bigint; ka bigint; kb bigint; e1 bigint; m1 bigint; rel bigint; ped bigint; v_dia date;
  tel1 text := '5511934' || '585' || '261'; tel2 text := '5511934' || '585' || '262';
  h1 text := encode(sha256('chamar126a'::bytea), 'hex'); h2 text := encode(sha256('chamar126b'::bytea), 'hex');
  todo_dia jsonb := '{"dias":[1,2,3,4,5,6,7]}';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = todo_dia, ritmo_prospeccao = '{"intervalo_min": 0, "por_dia": 40}'::jsonb WHERE id = mp;
  v_dia := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 1;

  -- A frase da pessoa.
  ASSERT ml.pede_para_chamar('Agora não consigo, pode me chamar amanhã às 15h?'), 'o "pode me chamar" não pediu';
  ASSERT ml.pede_para_chamar('Agora não. Me liga semana que vem'), 'o "me liga" depois do "agora não." não pediu';
  ASSERT ml.pede_para_chamar('Fala comigo na segunda'), 'o "fala comigo" não pediu';
  ASSERT NOT ml.pede_para_chamar('Não precisa me chamar, obrigado'), 'o "não precisa me chamar" pediu';
  ASSERT NOT ml.pede_para_chamar('nao me liga mais'), 'o "não me liga" pediu';
  ASSERT NOT ml.pede_para_chamar('Ok, obrigado pela resposta'), 'o "obrigado" pediu';
  ASSERT ml.pede_para_chamar('Falamos amanhã então'), 'o "falamos amanhã" não pediu';
  ASSERT ml.pede_para_chamar('Pode chamar às 15h'), 'o "pode chamar às 15h" não pediu';
  ASSERT NOT ml.pede_para_chamar('Me manda o link'), 'o "me manda o link" pediu';
  ASSERT NOT ml.pede_para_chamar('Me fala o preço'), 'o "me fala o preço" pediu';
  ASSERT NOT ml.pede_para_chamar('Quero conversar sobre valores'), 'o "quero conversar sobre valores" pediu';
  ASSERT NOT ml.pede_para_chamar('Gostei da conversa'), 'o "gostei da conversa" pediu';
  ASSERT NOT ml.pede_para_chamar('Boa tarde, me fala o preço'), 'o "boa tarde, me fala o preço" pediu';

  -- O contato do chat do site sem a caixa (só para responder, DEC-312).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, so_responder)
  VALUES (mp, 'pessoa', 'Pessoa Inventada 125', tel1, h1, 'site', 'O chat inventado', 'pedido do titular (art. 7º, V): inventado', 'respondeu', true, 'rxsync', 2, true)
  RETURNING id INTO ka;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h1, 'entrada', 'Obrigado pela resposta', 'recebida') RETURNING id INTO e1;
  SELECT id INTO rel FROM ml.relacoes WHERE contato_id = ka;
  ASSERT rel IS NOT NULL AND (SELECT aberta FROM ml.relacoes WHERE id = rel), 'o acompanhamento do contato não abriu';

  -- 1. Sem o pedido: o retorno vencido da cadência não é escrito nem sai.
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rel AND x.acao = 'retorno'), 'o retorno sem o pedido entrou na vez';
  ASSERT NOT ml.retorno_vale(rel), 'o retorno sem o pedido vale';
  ASSERT ml.gravar_retorno(rel, 'Um retorno inventado sem o pedido.')->>'motivo' = 'nao_vale', 'o retorno sem o pedido foi escrito';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno) VALUES (ka, h1, 'saida', 'Um retorno inventado.', 'na_fila', true) RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'o retorno sem o pedido saiu';

  -- 2. O pedido só vale com a frase da pessoa e no prazo.
  r := ml.anotar_retorno_pedido(e1, ka, to_char(v_dia, 'YYYY-MM-DD') || 'T15:00');
  ASSERT r->>'motivo' = 'sem_o_pedido_na_frase', 'a IA sozinha soltou: ' || r::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h1, 'entrada', 'Agora não consigo, pode me chamar amanhã às 15h?', 'recebida') RETURNING id INTO e1;
  ASSERT ml.anotar_retorno_pedido(e1, ka, to_char(now() AT TIME ZONE 'America/Sao_Paulo' - interval '1 day', 'YYYY-MM-DD'))->>'motivo' = 'fora_do_prazo', 'o pedido para ontem valeu';
  ASSERT ml.anotar_retorno_pedido(e1, ka, to_char(v_dia + 200, 'YYYY-MM-DD'))->>'motivo' = 'fora_do_prazo', 'o pedido para daqui a 200 dias valeu';
  ASSERT ml.anotar_retorno_pedido(e1, ka, 'amanhã')->>'motivo' = 'data_invalida', 'a data sem o formato valeu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_pedidos WHERE contato_id = ka), 'um pedido inválido foi anotado';

  -- 3. O pedido: sem hora, às 10h; com hora, na hora; o novo troca o antigo, e o retorno vence na hora pedida.
  r := ml.anotar_retorno_pedido(e1, ka, to_char(v_dia, 'YYYY-MM-DD'));
  ASSERT (r->>'ok')::boolean AND (r->>'para_em')::timestamptz = (v_dia + time '10:00') AT TIME ZONE 'America/Sao_Paulo', 'o pedido sem hora: ' || r::text;
  r := ml.anotar_retorno_pedido(e1, ka, to_char(v_dia, 'YYYY-MM-DD') || 'T15:00');
  ASSERT (r->>'ok')::boolean AND (r->>'para_em')::timestamptz = (v_dia + time '15:00') AT TIME ZONE 'America/Sao_Paulo', 'o pedido com hora: ' || r::text;
  ped := (r->>'pedido')::bigint;
  ASSERT (SELECT count(*) FROM ml.retornos_pedidos WHERE contato_id = ka AND cancelado_em IS NULL) = 1, 'o pedido novo não trocou o antigo';
  ASSERT (SELECT retorno_em FROM ml.relacoes WHERE id = rel) = (v_dia + time '15:00') AT TIME ZONE 'America/Sao_Paulo', 'o retorno não vence na hora pedida';
  -- Antes da hora, nada.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rel AND x.acao = 'retorno'), 'o retorno entrou antes da hora pedida';
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel;
  ASSERT NOT ml.retorno_vale(rel), 'o retorno vale antes da hora pedida';

  -- 4. Na hora pedida, o retorno é escrito e sai, um só.
  UPDATE ml.retornos_pedidos SET para_em = now() - interval '1 minute' WHERE id = ped;
  PERFORM ml.ajustar_acompanhamento(rel);
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rel AND x.acao = 'retorno'), 'o retorno pedido não entrou na vez';
  r := ml.gravar_retorno(rel, 'Oi! Como você pediu, voltei a falar. Ficou alguma dúvida?');
  ASSERT (r->>'ok')::boolean AND (r->>'pedido')::bigint = ped, 'o retorno pedido não foi escrito: ' || r::text;
  m1 := (r->>'na_fila')::bigint;
  ASSERT (SELECT mensagem_id = m1 AND usado_em IS NOT NULL FROM ml.retornos_pedidos WHERE id = ped), 'o retorno não levou o pedido';
  r := ml.liberar_envio(m1);
  ASSERT (r->>'liberar')::boolean, 'o retorno pedido não saiu: ' || r::text;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m1 OR parte_de = m1;
  ASSERT ml.retorno_pedido_aberto(ka) IS NULL, 'o pedido continuou aberto depois do retorno';

  -- 5. Depois dele: o outro retorno, o retorno sem pedido e a retomada não saem; o contato continua só para responder.
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rel AND x.acao = 'retorno'), 'um segundo retorno entrou na vez';
  ASSERT ml.gravar_retorno(rel, 'Um segundo retorno inventado.')->>'motivo' = 'nao_vale', 'um segundo retorno foi escrito';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno) VALUES (ka, h1, 'saida', 'Outro retorno inventado.', 'na_fila', true) RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'o retorno sem o pedido saiu depois do pedido';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) VALUES (ka, h1, 'saida', 'Uma retomada inventada.', 'na_fila', 'retomada') RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'a retomada saiu';
  ASSERT (SELECT so_responder FROM ml.contatos WHERE id = ka), 'o contato deixou de ser só para responder';
  -- A mensagem que finge ser de um pedido cancelado não passa.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno) VALUES (ka, h1, 'saida', 'Um retorno de pedido cancelado.', 'na_fila', true) RETURNING id INTO m1;
  INSERT INTO ml.retornos_pedidos (contato_id, entrada_id, para_em, mensagem_id, cancelado_em) VALUES (ka, e1, now(), m1, now());
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'o retorno de um pedido cancelado saiu';

  -- 6. O "agora não" com o pedido: o acompanhamento reabre no dia pedido.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h1, 'entrada', 'Agora não, me chama daqui a 3 dias', 'recebida') RETURNING id INTO e1;
  UPDATE ml.relacoes SET etapa = 'agora_nao', volta_em = NULL, fim = 'agora_nao', aberta = false WHERE id = rel;
  r := ml.anotar_retorno_pedido(e1, ka, to_char(v_dia + 2, 'YYYY-MM-DD') || 'T09:30');
  ASSERT (r->>'ok')::boolean, 'o pedido no agora não: ' || r::text;
  ASSERT (SELECT aberta AND volta_em = v_dia + 2 AND retorno_em = (v_dia + 2 + time '09:30') AT TIME ZONE 'America/Sao_Paulo' FROM ml.relacoes WHERE id = rel),
    'o agora não com o pedido não reabriu: ' || (SELECT row_to_json(x)::text FROM ml.relacoes x WHERE x.id = rel);

  -- 7. A quem não é só para responder, o pedido não muda nada (a cadência de sempre).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Pessoa Inventada 125 B', tel2, h2, 'site', 'O formulário inventado', 'consentimento: inventado', 'respondeu', true, 'rxsync', 2)
  RETURNING id INTO kb;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kb, h2, 'entrada', 'Pode me chamar amanhã', 'recebida') RETURNING id INTO e1;
  ASSERT ml.anotar_retorno_pedido(e1, kb, to_char(v_dia, 'YYYY-MM-DD'))->>'motivo' = 'nao_e_so_responder', 'o pedido valeu a quem não é só para responder';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno) VALUES (kb, h2, 'saida', 'Um retorno inventado B.', 'na_fila', true) RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' IS DISTINCT FROM 'so_responder', 'o retorno de quem não é só para responder caiu';
END
$t$;
ROLLBACK;
