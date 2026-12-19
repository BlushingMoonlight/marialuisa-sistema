-- Dados inventados. Teste: o chat do site da AVX no resumo do dia, a correção com o nome dela na "Ler estado" e o
-- aviso ao Jean quando a correção vence (DEC-502, travas 103 e 145).
BEGIN;
DO $t$
DECLARE
  b jsonb; r jsonb; d jsonb; m bigint; k bigint; resp bigint; lc bigint; n int; av record;
  h1 text := encode(sha256('i253a'::bytea), 'hex');
  segunda_1800 timestamptz := timestamp '2026-12-07 18:00' AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  -- 1. O resumo do dia: sem conversa no chat, sem a linha; com conversa, só os dois números.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.resumo_dia';
  DELETE FROM ml.resumos;
  SELECT detalhe::jsonb INTO d FROM ml.resumos_a_mandar(segunda_1800) WHERE tipo = 'resumo_dia';
  ASSERT d IS NOT NULL, 'o resumo do dia não saiu';
  ASSERT NOT d ? 'chat_site', 'o resumo levou o chat sem conversa: ' || d::text;
  DELETE FROM ml.resumos;
  INSERT INTO ml.chat_site_dia (dia, conversas, com_contato, gasto_reais) VALUES (date '2026-12-07', 7, 2, 3.5);
  SELECT detalhe::jsonb INTO d FROM ml.resumos_a_mandar(segunda_1800) WHERE tipo = 'resumo_dia';
  ASSERT d->'chat_site' = '{"conversas": 7, "com_contato": 2}'::jsonb, 'o chat no resumo: ' || COALESCE((d->'chat_site')::text, 'nada');
  SELECT count(*) INTO n FROM ml.resumos_a_mandar(segunda_1800);
  ASSERT n = 0, 'o resumo do dia saiu duas vezes';

  -- 2. A correção: o lote dela aparece como "correcao" na leitura, não como "recado".
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40))
    ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste 253','publico','clínicas',
         'em_nome_de','o RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas 253"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0253','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste?');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id = k AND direcao = 'saida';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'Corrigindo o que eu disse antes', 'na_fila') RETURNING id INTO resp;
  lc := (ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', resp), k, 'true')->>'lote_id')::bigint;
  ASSERT lc IS NOT NULL, 'a correção não foi para o lote';
  ASSERT (SELECT tipo FROM ml.lotes WHERE id = lc) = 'recado', 'o tipo gravado mudou';
  ASSERT ml.tipo_do_lote(lc, 'recado') = 'correcao', 'o tipo lido não é correcao';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.ler_estado_resumo()->'lotes_esperando') x
                 WHERE (x->>'lote_id')::bigint = lc AND x->>'tipo' = 'correcao'), 'o resumo da leitura não mostra a correção';
  ASSERT jsonb_path_exists(ml.ler_estado(), 'strict $.**.lotes_esperando[*] ? (@.lote_id == $l && @.tipo == "correcao")',
                           jsonb_build_object('l', lc)), 'o estado completo não mostra a correção';

  -- 3. Nova, não avisa; vencida, cai e avisa uma vez, só com o apelido.
  SELECT count(*) INTO n FROM ml.vencer_reservas() WHERE aviso = 'correcao_vencida';
  ASSERT n = 0, 'a correção nova avisou';
  UPDATE ml.lotes SET criado_em = now() - interval '5 days' WHERE id = lc;
  SELECT * INTO av FROM ml.vencer_reservas() WHERE aviso = 'correcao_vencida';
  ASSERT av.missao_id = m AND av.detalhe = ml.apelido_do_contato(k), 'o aviso da correção: ' || COALESCE(av.detalhe, 'nada');
  ASSERT av.detalhe !~ 'Clínica|3456', 'o aviso levou nome ou número';
  ASSERT (SELECT recusado FROM ml.lotes WHERE id = lc), 'a correção não venceu';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'correcao_vencida' FROM ml.mensagens WHERE id = resp), 'a mensagem da correção vencida';
  SELECT count(*) INTO n FROM ml.vencer_reservas() WHERE aviso = 'correcao_vencida';
  ASSERT n = 0, 'a correção vencida avisou duas vezes';
  ASSERT ml.vencer_correcoes() = 0, 'a contagem da ml.vencer_correcoes';
END
$t$;
ROLLBACK;
