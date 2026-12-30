-- Dados inventados. Teste: no chat do "Fale com o suporte", o que ela não sabe vai ao Jean antes de qualquer resposta
-- (sql/183, DEC-400; travas 76 e 114). Nada sai à clínica, a pergunta nasce já na primeira vez (sem mensagem da pessoa),
-- o aviso diz suporte, e a resposta do Jean sai uma vez, pela vez do chat; o chat comum segue como antes.
BEGIN;
DO $t$
DECLARE
  r jsonb; e bigint; mp bigint; ka bigint; kb bigint; ca bigint; cb bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-183', 'UTF8')), 'hex');
  tel1 text := '5511934' || '587' || '011'; tel2 text := '5511934' || '587' || '012';
  h1 text := encode(sha256('chat183a'::bytea), 'hex'); h2 text := encode(sha256('chat183b'::bytea), 'hex');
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
  ev := jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000183001', 'tipo', 'chat.iniciado',
          'ocorrido_em', agora, 'ref_externa', 'CHAT-183A', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada A', 'telefone', tel1),
          'origem', jsonb_build_object('canal', 'suporte', 'pagina', '/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'base_legal', 'pedido_do_titular', 'texto_versao', 'pedido-chat-v1', 'marcado_em', agora),
          'dados', jsonb_build_object('duvida', 'Como troco o horário de atendimento da clínica inventada?'));
  r := ml.api_receber_evento(chave_rx, ev, 400, h1);
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000183002', 'ref_externa', 'CHAT-183B',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada B', 'telefone', tel2),
         'origem', jsonb_build_object('canal', 'chat', 'pagina', '/')), 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, contato_id INTO ca, ka FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h1);
  SELECT id, contato_id INTO cb, kb FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h2);
  ASSERT ca IS NOT NULL AND cb IS NOT NULL, 'os dois chats não abriram';
  -- O 93 dá a vez ao 21 (a ml.chats_a_fazer), como no teste 101.
  ASSERT (SELECT count(*) FROM ml.chats_a_fazer(10)) = 2, 'os dois chats não saíram';

  -- 1. O aviso do chat diz "suporte", não "lead novo": a entrada da fila do aviso (DEC-400).
  ASSERT (SELECT array_agg(entrada ORDER BY entrada) FROM ml.leads_novos) = ARRAY['chat', 'suporte'], 'as entradas do aviso: '
    || (SELECT string_agg(entrada, ',') FROM ml.leads_novos);
  ASSERT (ml.conhecimento_da_conversa(ka)->>'suporte')::boolean AND NOT (ml.conhecimento_da_conversa(kb)->>'suporte')::boolean,
    'a marca do suporte na conversa';

  -- 2. O chat do suporte, sem saber: nada sai à clínica (nem o texto que a IA tenha escrito), a pergunta ao Jean nasce
  -- já na primeira vez, sem mensagem da pessoa, com a dúvida como a frase, e o aviso leva a marca do suporte.
  r := ml.gravar_retomada(ca, 'O sistema não faz isso', 'precisa_do_jean');
  ASSERT (r->>'ok')::boolean AND r->>'na_fila' IS NULL AND r->>'aviso' = 'pergunta_ao_jean', 'a pergunta do suporte: ' || r::text;
  ASSERT ((r->>'detalhe')::jsonb->>'suporte')::boolean
     AND (r->>'detalhe')::jsonb->>'frase' = 'Como troco o horário de atendimento da clínica inventada?', 'o aviso: ' || (r->>'detalhe');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = ka AND direcao = 'saida'), 'saiu algo à clínica';
  SELECT id INTO e FROM ml.escaladas WHERE contato_id = ka AND estado = 'esperando' AND saida = 'perguntar' AND tipo = 'pergunta' AND mensagem_id IS NULL;
  ASSERT e IS NOT NULL, 'a escalada da pergunta não nasceu';
  ASSERT (SELECT chat_tentativas = 2 AND detalhe ? 'duvida' FROM ml.retomadas WHERE id = ca), 'a vez voltaria sozinha ou perdeu a dúvida';
  -- Uma por contato: a mesma vez de novo não abre outra pergunta nem outro aviso.
  r := ml.gravar_retomada(ca, '', 'precisa_do_jean');
  ASSERT r->>'aviso' IS NULL AND (SELECT count(*) FROM ml.escaladas WHERE contato_id = ka) = 1, 'a pergunta repetiu: ' || r::text;
  ASSERT ml.vez_do_suporte_do_contato(ka) IS NULL, 'a vez valeu antes da resposta do Jean';

  -- 3. O Jean responde ("libera a escalada"): a vez do suporte vale de novo, mesmo depois das 2 horas, com a resposta dele.
  UPDATE ml.retomadas SET acabou_em = now() - interval '3 hours' WHERE id = ca;
  ASSERT NOT ml.retomada_vale(ca), 'a vez comum ainda valia';
  r := ml.liberar_contato(e, 'O horário muda na agenda da clínica, em ajustes');
  ASSERT (r->>'ok')::boolean AND r->>'mensagem_id' IS NULL, 'a liberação: ' || r::text;
  ASSERT ml.vez_do_suporte_do_contato(ka) = ca, 'a vez do suporte não voltou';
  r := ml.orientacao_do_jean(NULL, ka, 'retomada');
  ASSERT r->>'caminho' = 'seguir' AND r->>'orientacao' = 'O horário muda na agenda da clínica, em ajustes', 'a resposta do Jean não chega à IA: ' || r::text;
  r := ml.contexto_da_retomada(ca);
  ASSERT (r->>'ok')::boolean AND (r->'retomada'->>'suporte')::boolean AND r->'retomada'->>'duvida' <> '', 'o contexto da vez respondida: ' || r::text;
  r := ml.gravar_retomada(ca, 'Boa tarde, o horário muda na agenda da clínica, em ajustes', 'respondeu');
  ASSERT (r->>'ok')::boolean AND r->>'na_fila' IS NOT NULL, 'a resposta não entrou: ' || r::text;
  ASSERT (SELECT chamada_em IS NOT NULL FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint), 'a resposta não é a do pedido';
  ASSERT (SELECT estado = 'usada' FROM ml.escaladas WHERE id = e), 'a resposta do Jean não foi gasta';
  ASSERT ml.vez_do_suporte_do_contato(ka) IS NULL AND NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = ca), 'a vez valeu duas vezes';

  -- 4. O chat comum segue como antes: o texto dela sai, sem a pergunta do suporte.
  r := ml.gravar_retomada(cb, 'Boa tarde, a equipe responde isso', 'precisa_do_jean');
  ASSERT (r->>'ok')::boolean AND r->>'na_fila' IS NOT NULL AND r->>'aviso' IS NULL, 'o chat comum mudou: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = kb), 'o chat comum abriu a pergunta do suporte';
  ASSERT ml.perguntar_do_suporte(cb) IS NULL, 'a pergunta do suporte no chat comum';
END
$t$;
ROLLBACK;
