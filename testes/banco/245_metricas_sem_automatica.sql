-- Dados inventados. Teste: o sql/245 (DEC-492; a continuação da DEC-481, trava 129). O "responderam"
-- da prospecção (ml.numeros_da_prospeccao) desconta a entrada marcada como a resposta automática da empresa
-- (ml.mensagens.automatica).
--   1. A abertura respondida só pela saudação automática fica fora do "responderam".
--   2. A pessoa que escreve depois da saudação automática entra, como sempre.
--   3. A resposta de verdade, sem automática nenhuma, continua contando.
BEGIN;
DO $t$
DECLARE
  m1 bigint; l1 bigint; ka bigint; kb bigint; kc bigint;
  r jsonb; v_em timestamptz := now() - interval '5 days';
  ha CONSTANT text := encode(sha256('t245a'::bytea), 'hex'); hb CONSTANT text := encode(sha256('t245b'::bytea), 'hex');
  hc CONSTANT text := encode(sha256('t245c'::bytea), 'hex');
BEGIN
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4) RETURNING id INTO m1;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m1, 'TST245', 'primeiro', true) RETURNING id INTO l1;

  -- Três empresas inventadas abordadas há 5 dias pela abertura do lote.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m1, 'empresa', 'Empresa Inventada A', '5500000' || '24501', ha, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m1, 'empresa', 'Empresa Inventada B', '5500000' || '24502', hb, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO kb;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m1, 'empresa', 'Empresa Inventada C', '5500000' || '24503', hc, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO kc;
  INSERT INTO ml.mensagens (lote_id, contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (l1, ka, ha, 'saida', 'Abertura inventada.', 'enviada', v_em, v_em),
         (l1, kb, hb, 'saida', 'Abertura inventada.', 'enviada', v_em, v_em),
         (l1, kc, hc, 'saida', 'Abertura inventada.', 'enviada', v_em, v_em);

  -- ---------- 1. A e B: só a saudação automática da empresa (marcada pelo 21, DEC-481) ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, automatica)
  VALUES (ka, ha, 'entrada', 'Olá! Seja bem-vindo à Empresa Inventada A. Como podemos ajudar?', 'recebida', v_em + interval '1 minute', 'saudacao'),
         (kb, hb, 'entrada', 'Estamos fora do horário de atendimento. Retornaremos em breve.', 'recebida', v_em + interval '1 minute', 'ausencia');
  r := ml.numeros_da_prospeccao(m1)->'a';
  ASSERT (r->>'receberam')::int = 3 AND (r->>'responderam')::int = 0, 'a saudação automática contou na prospecção: ' || r::text;

  -- ---------- 2. B: a pessoa escreve depois da saudação automática ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (kb, hb, 'entrada', 'Oi, sou da recepção. Pode me explicar melhor?', 'recebida', v_em + interval '2 hours');
  -- ---------- 3. C: a resposta de verdade, sem automática nenhuma ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (kc, hc, 'entrada', 'Tenho interesse, quanto custa?', 'recebida', v_em + interval '3 hours');

  r := ml.numeros_da_prospeccao(m1)->'a';
  ASSERT (r->>'responderam')::int = 2, 'o responderam da prospecção: ' || r::text;
END
$t$;
ROLLBACK;
