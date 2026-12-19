-- Dados inventados. Teste: o sql/245 (DEC-492; a continuação da DEC-481, trava 129). As quatro contas de "respondeu"
-- descontam a entrada marcada como a resposta automática da empresa (ml.mensagens.automatica): o funil dos 30 dias do
-- painel de TV (ml.painel_numeros), a taxa de resposta da abertura da Analista (ml.contatos_medidos), as respostas da
-- frente (ml.totais_das_frentes) e o "responderam" da prospecção (ml.numeros_da_prospeccao).
--   1. A abertura respondida só pela saudação automática fica fora do "responderam" e da taxa.
--   2. A pessoa que escreve depois da saudação automática entra, como sempre.
--   3. A resposta de verdade, sem automática nenhuma, continua contando.
BEGIN;
DO $t$
DECLARE
  f1 bigint; m1 bigint; l1 bigint; ka bigint; kb bigint; kc bigint; base_funil integer; base_abord integer;
  r jsonb; v_em timestamptz := now() - interval '5 days';
  ha CONSTANT text := encode(sha256('t245a'::bytea), 'hex'); hb CONSTANT text := encode(sha256('t245b'::bytea), 'hex');
  hc CONSTANT text := encode(sha256('t245c'::bytea), 'hex');
BEGIN
  INSERT INTO ml.testes_li (nicho, negocio, termo) VALUES ('nicho_teste', 'rxsync', 'nicho de teste') ON CONFLICT (nicho) DO NOTHING;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Cidade Exemplo') RETURNING id INTO f1;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4, true, f1) RETURNING id INTO m1;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m1, 'TST245', 'primeiro', true) RETURNING id INTO l1;

  -- O funil antes: a base do banco, para contar só o que este teste põe.
  r := (SELECT x->'funil_30_dias' FROM jsonb_array_elements(ml.painel_numeros()->'marcas') x WHERE x->>'marca' = 'rxsync');
  ASSERT r IS NOT NULL, 'a RXSync fora do painel';
  base_abord := (r->>'abordados')::int; base_funil := (r->>'responderam')::int;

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
  r := (SELECT x->'funil_30_dias' FROM jsonb_array_elements(ml.painel_numeros()->'marcas') x WHERE x->>'marca' = 'rxsync');
  ASSERT (r->>'abordados')::int = base_abord + 3, 'os abordados do funil: ' || r::text;
  ASSERT (r->>'responderam')::int = base_funil, 'a saudação automática contou no funil da TV: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos_medidos(f1, NULL) x WHERE x.respondeu), 'a saudação automática contou na taxa da abertura';
  ASSERT (SELECT count(*) FROM ml.contatos_medidos(f1, NULL)) = 3, 'os 3 contatos medidos';
  r := (SELECT x FROM jsonb_array_elements(ml.totais_das_frentes()) x WHERE (x->>'frente')::bigint = f1);
  ASSERT (r->>'contatos')::int = 3 AND (r->>'respostas')::int = 0, 'a saudação automática contou na frente: ' || r::text;
  r := ml.numeros_da_prospeccao(m1)->'a';
  ASSERT (r->>'receberam')::int = 3 AND (r->>'responderam')::int = 0, 'a saudação automática contou na prospecção: ' || r::text;

  -- ---------- 2. B: a pessoa escreve depois da saudação automática ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (kb, hb, 'entrada', 'Oi, sou da recepção. Pode me explicar melhor?', 'recebida', v_em + interval '2 hours');
  -- ---------- 3. C: a resposta de verdade, sem automática nenhuma ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (kc, hc, 'entrada', 'Tenho interesse, quanto custa?', 'recebida', v_em + interval '3 hours');

  r := (SELECT x->'funil_30_dias' FROM jsonb_array_elements(ml.painel_numeros()->'marcas') x WHERE x->>'marca' = 'rxsync');
  ASSERT (r->>'responderam')::int = base_funil + 2, 'a resposta de verdade saiu do funil da TV: ' || r::text;
  ASSERT (SELECT array_agg(x.contato_id ORDER BY x.contato_id) FROM ml.contatos_medidos(f1, NULL) x WHERE x.respondeu)
         = ARRAY[kb, kc], 'a taxa da abertura: só B e C respondem';
  ASSERT (ml.medir_frente(f1)->'janela_1'->>'respostas')::int = 2 AND (ml.medir_frente(f1)->'janela_1'->>'contatos')::int = 3,
    'a conta da Analista: ' || ml.medir_frente(f1)::text;
  r := (SELECT x FROM jsonb_array_elements(ml.totais_das_frentes()) x WHERE (x->>'frente')::bigint = f1);
  ASSERT (r->>'respostas')::int = 2, 'as respostas da frente: ' || r::text;
  r := ml.numeros_da_prospeccao(m1)->'a';
  ASSERT (r->>'responderam')::int = 2, 'o responderam da prospecção: ' || r::text;
END
$t$;
ROLLBACK;
