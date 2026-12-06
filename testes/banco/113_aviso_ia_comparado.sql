-- Teste: a comparação do aviso de IA no resumo da semana (sql/108, DEC-306, a resposta da Q-132). Desligado, ou ligado
-- há menos de 14 dias, nada aparece; ligado há 14 dias, a taxa com o aviso e a das 8 semanas de antes, sem ele; com
-- menos de 20 mensagens de um lado, sem a queda; com a queda de até 20%, a sugestão de ligar o avx.aviso_ia (e, com
-- ele ligado, sem a sugestão); com a queda maior, sem a sugestão. Só números. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; x jsonb; m bigint; lt bigint;
BEGIN
  ASSERT ml.comparar_aviso_ia() = '[]'::jsonb, 'desligado apareceu';
  ASSERT ml.resumo_da_semana(current_date)->'aviso_ia' = '[]'::jsonb, 'o resumo sem a comparação';
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', false) RETURNING id INTO m;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (m, 'primeiro', true) RETURNING id INTO lt;
  -- 40 primeiras sem o aviso, nas semanas de antes (10 responderam: 25%), e 40 com o aviso (9 responderam: 22,5%).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  SELECT m, 'empresa', 'Clínica Inventada ' || i, '5511900' || lpad(i::text, 6, '0'), encode(sha256(('aviso113-' || i)::bytea), 'hex'),
         'pesquisa', 'teste', 'teste', true FROM generate_series(1, 80) i;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, lote_id, aviso_ia)
  SELECT k.id, k.numero_hmac, 'saida', 'Mensagem inventada.', 'enviada',
         CASE WHEN i <= 40 THEN now() - interval '25 days' ELSE now() - interval '10 days' END, lt, i > 40
  FROM ml.contatos k JOIN generate_series(1, 80) i ON k.numero_hmac = encode(sha256(('aviso113-' || i)::bytea), 'hex');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  SELECT h.contato_id, h.numero_hmac, 'entrada', 'Resposta inventada.', 'recebida', h.enviada_em + interval '1 day'
  FROM ml.mensagens h JOIN ml.contatos k ON k.id = h.contato_id
  WHERE h.lote_id = lt AND (k.nome IN (SELECT 'Clínica Inventada ' || i FROM generate_series(1, 10) i)
                            OR k.nome IN (SELECT 'Clínica Inventada ' || i FROM generate_series(41, 49) i));
  -- Ligado há 5 dias: ainda não compara.
  UPDATE ml.touch_points SET ligado = true, mudado_em = now() - interval '5 days' WHERE nome = 'rxsync.aviso_ia';
  ASSERT ml.comparar_aviso_ia() = '[]'::jsonb, 'comparou antes de 14 dias';
  -- Ligado há 15 dias: compara, e a queda de 10% sugere ligar o da AVX.
  UPDATE ml.touch_points SET mudado_em = now() - interval '15 days' WHERE nome = 'rxsync.aviso_ia';
  r := ml.comparar_aviso_ia();
  ASSERT jsonb_array_length(r) = 1, 'a comparação: ' || r::text;
  x := r->0;
  ASSERT x->>'marca' = 'rxsync' AND (x->'com'->>'enviadas')::int = 40 AND (x->'com'->>'responderam')::int = 9
         AND (x->'sem'->>'enviadas')::int = 40 AND (x->'sem'->>'taxa')::numeric = 25.0 AND (x->>'basta')::boolean
         AND (x->>'queda')::int = 10 AND (x->>'sugere_avx')::boolean AND (x->>'dias')::int BETWEEN 14 AND 16, 'os números: ' || x::text;
  ASSERT ml.resumo_da_semana(current_date)->'aviso_ia' = r, 'o resumo leu outra coisa';
  -- Só números: nenhum nome, número nem texto.
  ASSERT strpos(r::text, 'Inventad') = 0 AND strpos(r::text, '5511900') = 0, 'a comparação levou dado: ' || r::text;
  -- Com o da AVX já ligado, sem a sugestão.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.aviso_ia';
  ASSERT NOT (ml.comparar_aviso_ia()->0->>'sugere_avx')::boolean, 'sugeriu o que já está ligado';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.aviso_ia';
  -- A queda maior que 20% (só 4 com o aviso responderam: 10%, queda de 60%): sem a sugestão.
  DELETE FROM ml.mensagens e USING ml.contatos k WHERE e.contato_id = k.id AND e.direcao = 'entrada'
    AND k.nome IN (SELECT 'Clínica Inventada ' || i FROM generate_series(45, 49) i);
  x := ml.comparar_aviso_ia()->0;
  ASSERT (x->>'queda')::int = 60 AND NOT (x->>'sugere_avx')::boolean, 'a queda grande: ' || x::text;
  -- Poucas mensagens com o aviso (menos de 20): sem a queda e sem a sugestão.
  UPDATE ml.mensagens SET aviso_ia = false, enviada_em = now() - interval '30 days' WHERE lote_id = lt AND aviso_ia
    AND contato_id IN (SELECT id FROM ml.contatos WHERE nome IN (SELECT 'Clínica Inventada ' || i FROM generate_series(50, 80) i));
  x := ml.comparar_aviso_ia()->0;
  ASSERT NOT (x->>'basta')::boolean AND x->'queda' = 'null'::jsonb AND NOT (x->>'sugere_avx')::boolean, 'poucas: ' || x::text;
END
$t$;
ROLLBACK;
