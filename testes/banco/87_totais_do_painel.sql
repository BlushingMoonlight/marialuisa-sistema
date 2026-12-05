-- Teste: os totais do painel de TV (sql/083; DEC-268; trava 70). Só números por empresa e por função: o lead do site,
-- a retomada, o caso da clínica, a reunião, o que espera o Jean e o pedido de orçamento contam; o nome, o número e o
-- texto da conversa nunca aparecem; todo valor é número; a marca de teste e a do Jean ficam de fora; os passos e os
-- contatos de hoje por função; o ml_leitura e o PUBLIC não leem a função. Dados
-- inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; rx jsonb; m bigint; k bigint; antes jsonb;
  tel text := '5511934' || '563' || '981';
  h text := repeat('f', 64);
BEGIN
  m := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca, papel_negocio)
  VALUES (m, 'pessoa', 'Nome Inventado Painel', tel, h, 'site', 'teste', 'teste', true, 'rxsync', 2) RETURNING id INTO k;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (k, 'rxsync', 'ficha.iniciada', true, 'teste');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado) VALUES (k, h, 'entrada', 'texto', 'texto secreto inventado', 'recebida');
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em) VALUES (k, 'rxsync', 'ficha.iniciada', now(), now());
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em) VALUES (k, 'rxsync', 'whatsapp.caiu', now(), now());
  INSERT INTO ml.reservas (contato_id, missao_id, inicio, fim, conferida, estado, vence_em) VALUES (k, m, now() + interval '2 days', now() + interval '2 days 30 minutes', true, 'confirmada', now() + interval '1 day');
  INSERT INTO ml.pedidos_de_orcamento (marca, itens) VALUES ('avx', '[{"descricao": "item inventado", "quantidade": 1}]');
  antes := COALESCE(ml.totais_do_painel()->'funcoes'->'maria', '{"passos": 0, "contatos": 0}');
  -- O diário de hoje: três passos da Maria com dois contatos diferentes (um deles em duas operações) e um de ontem.
  INSERT INTO ml.diario (papel, operacao, resultado, apelido) VALUES ('maria', 'chat', 'ok', 'c-0000a001'), ('maria', 'enviar', 'ok', 'c-0000a001'),
    ('maria', 'chat', 'ok', 'c-0000a002');
  INSERT INTO ml.diario (em, papel, operacao, resultado, apelido) VALUES (now() - interval '2 days', 'maria', 'chat', 'ok', 'c-0000a003');

  r := ml.totais_do_painel();
  SELECT x INTO rx FROM jsonb_array_elements(r->'marcas') x WHERE x->>'marca' = 'rxsync';
  ASSERT (rx->'leads_30_dias'->>'ficha.iniciada')::int = 1, 'o lead: ' || rx::text;
  ASSERT (rx->'retomadas_30_dias'->>'esperando')::int = 1, 'a retomada';
  ASSERT (rx->'clinicas'->>'whatsapp.caiu')::int = 1, 'a clínica com o WhatsApp fora';
  ASSERT (rx->>'reunioes_30_dias')::int = 1 AND (rx->>'reunioes_proximos_7_dias')::int = 1, 'as reuniões';
  ASSERT (rx->'hoje'->>'site_total')::int = 1, 'o dia de hoje';
  ASSERT ((SELECT x FROM jsonb_array_elements(r->'marcas') x WHERE x->>'marca' = 'avx')->>'pedidos_de_orcamento_30_dias')::int = 1, 'o pedido';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'marcas') x WHERE x->>'marca' IN ('teste', 'jean')), 'a marca de teste ou a do Jean';
  ASSERT (r->'funcoes'->'maria'->>'passos')::int = (antes->>'passos')::int + 3
         AND (r->'funcoes'->'maria'->>'contatos')::int = (antes->>'contatos')::int + 2, 'as funções: ' || (r->'funcoes')::text;
  -- Todo valor é número, menos a hora e o nome curto de cada marca.
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_path_query(r, 'strict $.**') v
                     WHERE jsonb_typeof(v) NOT IN ('number', 'object', 'array')
                       AND v <> r->'em' AND NOT (v #>> '{}' IN (SELECT marca FROM ml.marcas))), 'um valor que não é número: ' || r::text;
  -- Nada que identifique alguém nem texto de conversa (trava 70).
  ASSERT strpos(r::text, 'Inventado') = 0 AND strpos(r::text, '563981') = 0 AND strpos(r::text, 'secreto') = 0
         AND strpos(r::text, 'item inventado') = 0, 'o painel mostrou dado: ' || r::text;
  ASSERT NOT has_function_privilege('ml_leitura', 'ml.totais_do_painel()', 'EXECUTE'), 'o ml_leitura lê os totais';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.routine_privileges WHERE routine_name = 'totais_do_painel' AND grantee = 'PUBLIC'), 'o PUBLIC lê';
END
$t$;
ROLLBACK;
