-- Teste: o que o Jean ou uma proteção segurou de propósito não vira pedido de melhoria nem entra nas seguradas do resumo do dia (sql/341, DEC-601,
-- trava 86); a resposta que a conferência reprovou continua contando nos dois. A conversa é segurada pela função de verdade. Dados inventados.
BEGIN;
DO $t$
DECLARE m bigint; k bigint; l bigint; mot text; agora timestamptz := now(); hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; r jsonb; antes integer;
BEGIN
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome = 'geral.melhorias';
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes, marca)
  VALUES ('secretaria', 'em_andamento', 'teste', 'teste', 'Jean', false, 'rxsync') RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca)
  VALUES (m, 'pessoa', 'Pessoa Inventada', '5511934560' || '341', repeat('e', 64), 'pesquisa', 'teste', 'teste', true, 'rxsync') RETURNING id INTO k;
  SELECT COALESCE(sum((x->>'seguradas')::int), 0) INTO antes FROM jsonb_array_elements(ml.resumo_do_dia(hoje)->'marcas') x;

  -- 1. Três mensagens na fila, e a conversa segurada pela ordem de verdade: ficam retidas por "segurada" e não abrem pedido.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  SELECT k, repeat('e', 64), 'saida', 'texto inventado', 'na_fila' FROM generate_series(1, 3);
  r := ml.segurar_conversa(k::text);
  ASSERT (r->>'retidas')::int = 3 AND (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND estado = 'retida' AND motivo = 'segurada') = 3, 'segurar: ' || r::text;
  ASSERT ml.ver_melhorias(agora) = 0, 'a conversa segurada virou pedido';

  -- 2. As outras proteções, 3 vezes cada uma, também não.
  FOREACH mot IN ARRAY ARRAY['recado_preso', 'data_velha', 'duvida_da_clinica'] LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo)
    SELECT k, repeat('e', 64), 'saida', 'texto inventado', 'retida', mot FROM generate_series(1, 3);
  END LOOP;
  ASSERT ml.ver_melhorias(agora) = 0, 'uma proteção virou pedido';
  ASSERT (SELECT COALESCE(sum((x->>'seguradas')::int), 0) FROM jsonb_array_elements(ml.resumo_do_dia(hoje)->'marcas') x) = antes, 'o segurado de propósito no resumo';

  -- 3. A escrita dela que a conferência reprovou continua contando, no pedido e no resumo.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo)
  SELECT k, repeat('e', 64), 'saida', 'texto inventado', 'retida', 'emoji' FROM generate_series(1, 3);
  ASSERT ml.ver_melhorias(agora) = 1, 'a reprovada não abriu o pedido';
  ASSERT (SELECT vezes = 3 FROM ml.melhorias WHERE assunto = 'emoji' AND marca = 'rxsync'), 'a reprovada sumiu';
  ASSERT (SELECT COALESCE(sum((x->>'seguradas')::int), 0) FROM jsonb_array_elements(ml.resumo_do_dia(hoje)->'marcas') x) = antes + 3, 'a reprovada sumiu do resumo';
  ASSERT NOT ml.segurada_de_proposito(NULL) AND NOT ml.segurada_de_proposito('preco_fora_da_tabela'), 'a lista pegou demais';
END
$t$;
ROLLBACK;
