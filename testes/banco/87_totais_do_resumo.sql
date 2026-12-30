-- Teste: os totais de cada negócio para o resumo pelo WhatsApp do Jean (a ml.totais_do_painel; sql/351; DEC-268, DEC-613; trava 70). Só
-- números por empresa: o lead do site, a reunião e o que espera o Jean contam; o nome, o número e o texto da conversa nunca aparecem; a
-- marca de teste e a do Jean ficam de fora; o ml_leitura e o PUBLIC não leem a função. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; rx jsonb; m bigint; k bigint; 
  tel text := '5511934' || '563' || '981';
  h text := repeat('f', 64);
BEGIN
  m := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca, papel_negocio)
  VALUES (m, 'pessoa', 'Nome Inventado Resumo', tel, h, 'site', 'teste', 'teste', true, 'rxsync', 2) RETURNING id INTO k;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (k, 'rxsync', 'ficha.iniciada', true, 'teste');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado) VALUES (k, h, 'entrada', 'texto', 'texto secreto inventado', 'recebida');
  INSERT INTO ml.reservas (contato_id, missao_id, inicio, fim, conferida, estado, vence_em) VALUES (k, m, now() + interval '2 days', now() + interval '2 days 30 minutes', true, 'confirmada', now() + interval '1 day');

  r := ml.totais_do_painel();
  SELECT x INTO rx FROM jsonb_array_elements(r->'marcas') x WHERE x->>'marca' = 'rxsync';
  ASSERT (rx->>'leads_30_dias')::int = 1, 'o lead: ' || rx::text;
  ASSERT (rx->>'reunioes_proximos_7_dias')::int = 1, 'as reuniões';
  ASSERT (SELECT array_agg(c ORDER BY c) FROM jsonb_object_keys(rx) c) = ARRAY['abordados_hoje', 'esperam_o_jean', 'leads_30_dias', 'marca', 'reunioes_proximos_7_dias'], 'chave a mais: ' || rx::text;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'marcas') x WHERE x->>'marca' IN ('teste', 'jean')), 'a marca de teste ou a do Jean';
  -- Todo valor é número, menos a hora e o nome curto de cada marca.
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_path_query(r, 'strict $.**') v
                     WHERE jsonb_typeof(v) NOT IN ('number', 'object', 'array')
                       AND v <> r->'em' AND NOT (v #>> '{}' IN (SELECT marca FROM ml.marcas))), 'um valor que não é número: ' || r::text;
  -- Nada que identifique alguém nem texto de conversa (trava 70).
  ASSERT strpos(r::text, 'Inventado') = 0 AND strpos(r::text, '563981') = 0 AND strpos(r::text, 'secreto') = 0
         AND strpos(r::text, 'item inventado') = 0, 'os totais mostraram dado: ' || r::text;
  ASSERT NOT has_function_privilege('ml_leitura', 'ml.totais_do_painel()', 'EXECUTE'), 'o ml_leitura lê os totais';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.routine_privileges WHERE routine_name = 'totais_do_painel' AND grantee = 'PUBLIC'), 'o PUBLIC lê';
END
$t$;
ROLLBACK;
