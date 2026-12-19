-- Dados inventados. Teste: o sql/208 (DEC-447, trava 70). O "andamento" da ml.painel_numeros diz, só por estado, hora
-- e contagem, o que a empresa está fazendo agora, passo a passo: a cerca ligada e o plano pedido à Diretora (o caso de
-- 16/12/2026), o plano valendo, a sondagem pedida, a pesquisa pedida, mandada ao Batch e lida, o lote do dia montado, as
-- abordagens na fila e saindo, fora da janela, o teto da IA, a cerca pausada, o "parar tudo" e a falha aberta. As
-- frentes levam o nicho e a cidade (da cerca do Jean). Nada de nome, telefone, texto, recusa nem tipo de falha.
BEGIN;
-- O relógio do teste: as funções do ml leem a ml.now() antes da pg_catalog.now().
DO $$ BEGIN PERFORM set_config('t208.agora', '2026-12-16 13:15-03', true); END $$;   -- uma quarta-feira, 13h15
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t208.agora')::timestamptz $$;
DO $t$
DECLARE
  r jsonb; a jsonb; fr jsonb; f1 bigint; f2 bigint; p1 bigint; m1 bigint; l1 bigint; k1 bigint;
  permitidas text[] := ARRAY['parar_tudo', 'cerca', 'pausada_por', 'cerca_desde', 'janela', 'janela_fim', 'janela_volta', 'plano',
    'plano_valendo', 'sondagens_pedidas', 'sondagem_pedida_em', 'pesquisa_pedida_em', 'pesquisas_no_lote', 'pesquisa_enviada_em',
    'pesquisa_lida_em', 'lotes_do_dia', 'lote_do_dia_em', 'lote_contatos', 'lotes_recusados', 'na_fila', 'saidas_hoje',
    'ultima_saida_em', 'verba', 'falhas_abertas'];
BEGIN
  UPDATE ml.estado_geral SET parado = false;
  UPDATE ml.falhas SET resolvida_em = now() WHERE resolvida_em IS NULL;
  UPDATE ml.verba SET teto_mes_reais = 600, teto_dia_reais = 40, cortada = NULL WHERE id;
  INSERT INTO ml.testes_li (nicho, negocio, termo) VALUES ('nicho_teste', 'rxsync', 'nicho de teste') ON CONFLICT (nicho) DO NOTHING;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Cidade Exemplo') RETURNING id INTO f1;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Vila Inventada') RETURNING id INTO f2;
  -- ---------- 1. O caso de 16/12/2026: a cerca ligada às 12h49, o plano 1 pedido às 13h00, esperando o Batch ----------
  UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, mudou_em = '2026-12-16 12:49-03', verba_mes_reais = 300,
    teto_dia_reais = 20, janela = '{"inicio": "08:00", "fim": "19:00", "dias": [1, 2, 3, 4, 5]}' WHERE id;
  INSERT INTO ml.planos (semana, motivo, caminho, pedido_em) VALUES (1, 'semana', 'batch', '2026-12-16 13:00-03') RETURNING id INTO p1;
  r := ml.painel_numeros(); a := r->'andamento';
  ASSERT a->>'cerca' = 'ligada' AND a->>'cerca_desde' = '2026-12-16T12:49' AND NOT (a->>'parar_tudo')::boolean, 'a cerca: ' || a::text;
  ASSERT a->>'janela' = 'dentro' AND a->>'janela_fim' = '19:00' AND a->'janela_volta' = 'null', 'a janela: ' || a::text;
  ASSERT a->'plano' = jsonb_build_object('numero', p1, 'estado', 'pedido', 'caminho', 'batch', 'pedido_em', '2026-12-16T13:00',
                                         'feito_em', null, 'decidido_em', null), 'o plano pedido: ' || a::text;
  ASSERT a->'plano_valendo' = 'null' AND (a->>'pesquisas_no_lote')::int = 0 AND (a->>'lotes_do_dia')::int = 0
         AND (a->>'na_fila')::int = 0 AND (a->>'saidas_hoje')::int = 0 AND a->'verba' = 'null' AND (a->>'falhas_abertas')::int = 0,
    'nada mais andando: ' || a::text;
  -- Só as chaves da lista fixa (trava 70).
  ASSERT (SELECT bool_and(k = ANY (permitidas)) AND count(*) = array_length(permitidas, 1) FROM jsonb_object_keys(a) k),
    'o andamento com chave fora da lista: ' || a::text;
  ASSERT (SELECT bool_and(k IN ('numero', 'estado', 'caminho', 'pedido_em', 'feito_em', 'decidido_em')) FROM jsonb_object_keys(a->'plano') k),
    'o plano com chave a mais';
  -- As frentes com o nicho e a cidade, e mais nada novo.
  fr := (SELECT x FROM jsonb_array_elements(r->'frentes') x WHERE (x->>'frente')::bigint = f1);
  ASSERT fr->>'nicho' = 'nicho_teste' AND fr->>'cidade' = 'Cidade Exemplo', 'a frente sem o nicho e a cidade: ' || fr::text;
  ASSERT (SELECT bool_and(k IN ('frente', 'negocio', 'nicho', 'cidade', 'estado', 'amostra_minima', 'resultados_meta', 'meta_por',
                                'meta_em', 'contatos', 'resultados')) FROM jsonb_object_keys(fr) k), 'a frente com chave a mais: ' || fr::text;

  -- ---------- 2. O plano valendo, a sondagem pedida e a pesquisa do dia ----------
  UPDATE ml.planos SET estado = 'valendo', feito_em = '2026-12-16 13:20-03', frentes = '[]' WHERE id = p1;
  INSERT INTO ml.sondagens (negocio, nicho, cidade, uf, termo, motivo, pedida_em)
  VALUES ('rxsync', 'nicho_teste', 'Cidade Sondada - SC', 'SC', 'nicho de teste', 'Motivo inventado', '2026-12-16 13:20-03');
  INSERT INTO ml.trabalho_dia (dia, frente_id, pesquisa_em) VALUES ('2026-12-16', f1, '2026-12-16 13:30-03');
  INSERT INTO ml.pesquisa_lotes (lote_externo, modelo, leads, enviado_em) VALUES ('lote_inventado_208', 'modelo-de-teste', '{}', '2026-12-16 13:31-03');
  PERFORM set_config('t208.agora', '2026-12-16 13:40-03', true);
  a := ml.painel_numeros()->'andamento';
  ASSERT (a->>'plano_valendo')::bigint = p1 AND a->'plano'->>'estado' = 'valendo' AND a->'plano'->>'feito_em' = '2026-12-16T13:20', 'o plano valendo: ' || a::text;
  ASSERT (a->>'sondagens_pedidas')::int = 1 AND a->>'sondagem_pedida_em' = '2026-12-16T13:20', 'a sondagem: ' || a::text;
  ASSERT a->>'pesquisa_pedida_em' = '2026-12-16T13:30' AND (a->>'pesquisas_no_lote')::int = 1
         AND a->>'pesquisa_enviada_em' = '2026-12-16T13:31' AND a->'pesquisa_lida_em' = 'null', 'a pesquisa no Batch: ' || a::text;
  -- A pesquisa lida e o lote do dia montado, com as abordagens na fila e uma saindo.
  UPDATE ml.pesquisa_lotes SET estado = 'fechado', fechado_em = '2026-12-16 13:45-03' WHERE lote_externo = 'lote_inventado_208';
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4, true, f1) RETURNING id INTO m1;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m1, 'TST208', 'primeiro', true) RETURNING id INTO l1;
  UPDATE ml.trabalho_dia SET lote_em = '2026-12-16 14:00-03', missao_id = m1, contatos = 3, resultado = 'ok' WHERE frente_id = f1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m1, 'empresa', 'Empresa Inventada 208', '5500000' || '20800', encode(sha256('t208k'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO k1;
  INSERT INTO ml.mensagens (lote_id, contato_id, numero_hmac, direcao, texto, estado, enviada_em)
  VALUES (l1, k1, encode(sha256('t208k'::bytea), 'hex'), 'saida', 'Texto inventado 208', 'enviada', '2026-12-16 14:05-03');
  INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado)
  VALUES (l1, encode(sha256('t208a'::bytea), 'hex'), 'saida', NULL, 'na_fila'), (l1, encode(sha256('t208b'::bytea), 'hex'), 'saida', NULL, 'na_fila');
  PERFORM set_config('t208.agora', '2026-12-16 14:10-03', true);
  r := ml.painel_numeros(); a := r->'andamento';
  ASSERT a->>'pesquisa_lida_em' = '2026-12-16T13:45' AND (a->>'pesquisas_no_lote')::int = 0, 'a pesquisa lida: ' || a::text;
  ASSERT (a->>'lotes_do_dia')::int = 1 AND a->>'lote_do_dia_em' = '2026-12-16T14:00' AND (a->>'lote_contatos')::int = 3
         AND (a->>'lotes_recusados')::int = 0, 'o lote do dia: ' || a::text;
  ASSERT (a->>'na_fila')::int = 2 AND (a->>'saidas_hoje')::int = 1 AND a->>'ultima_saida_em' = '2026-12-16T14:05', 'as abordagens: ' || a::text;
  -- Nada que identifique alguém: o nome, o telefone e o texto da mensagem nunca saem (trava 70).
  ASSERT strpos(r::text, 'Inventada 208') = 0 AND strpos(r::text, '20800') = 0 AND strpos(r::text, 'Texto inventado') = 0
         AND strpos(r::text, 'Motivo inventado') = 0 AND strpos(r::text, 'lote_inventado') = 0 AND strpos(r::text, 'Sondada') = 0,
    'a porta mostrou dado: ' || r::text;

  -- ---------- 3. Fora da janela, o teto da IA e a falha aberta ----------
  PERFORM set_config('t208.agora', '2026-12-16 19:30-03', true);
  a := ml.painel_numeros()->'andamento';
  ASSERT a->>'janela' = 'fora' AND a->'janela_volta' = 'null', 'fora da janela, depois do fim: ' || a::text;
  PERFORM set_config('t208.agora', '2026-12-16 07:30-03', true);
  a := ml.painel_numeros()->'andamento';
  ASSERT a->>'janela' = 'fora' AND a->>'janela_volta' = '08:00', 'fora da janela, antes do começo: ' || a::text;
  PERFORM set_config('t208.agora', '2026-12-16 14:10-03', true);
  INSERT INTO ml.diario (em, papel, operacao, de_quem, para_quem, resultado, custo_reais)
  VALUES ('2026-12-16 14:06-03', 'maria', 'chat', 'maria', 'anthropic', 'ok', 41);
  INSERT INTO ml.falhas (workflow_nome, tipo) VALUES ('78 - Empresa - Trabalho do dia', 'TipoInventado:208');
  r := ml.painel_numeros(); a := r->'andamento';
  ASSERT a->>'verba' = 'ia_dia' AND (a->>'falhas_abertas')::int = 1, 'o teto e a falha: ' || a::text;
  ASSERT strpos(r::text, 'TipoInventado') = 0, 'o tipo da falha saiu';

  -- ---------- 4. A cerca pausada, o "parar tudo" e sem cerca ----------
  UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean', mudou_em = '2026-12-16 14:08-03' WHERE id;
  a := ml.painel_numeros()->'andamento';
  ASSERT a->>'cerca' = 'pausada' AND a->>'pausada_por' = 'jean' AND a->>'cerca_desde' = '2026-12-16T14:08', 'a cerca pausada: ' || a::text;
  UPDATE ml.estado_geral SET parado = true;
  ASSERT (ml.painel_numeros()->'andamento'->>'parar_tudo')::boolean, 'o parar tudo';
  UPDATE ml.cerca SET estado = 'sem_cerca', pausada_por = NULL WHERE id;
  a := ml.painel_numeros()->'andamento';
  ASSERT a->>'cerca' = 'sem_cerca' AND a->'pausada_por' = 'null', 'sem cerca: ' || a::text;
END
$t$;
ROLLBACK;
