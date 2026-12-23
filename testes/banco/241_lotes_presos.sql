-- Teste: nenhum lote fica esperando para sempre (DEC-485, travas 103 e 145). A missão encerrada fecha os lotes que
-- esperavam, sem mandar nada (nem a recusa da reserva) e sem mexer no agradecimento; a correção sem o "pode" do Jean
-- em 2 dias úteis cai sem sair, pela ml.vencer_reservas do 09 (com o aviso da DEC-502, no teste 253); a correção nova continua esperando. Dados inventados.
BEGIN;
DO $t$
DECLARE
  b jsonb; r jsonb; m bigint; m2 bigint; k bigint; k2 bigint; resp bigint; lt bigint; lc bigint; lc2 bigint; n int;
  h1 text := encode(sha256('i241a'::bytea), 'hex'); h2 text := encode(sha256('i241b'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40))
    ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  -- 1. A missão com "aprovar antes": o lote da abertura espera; encerrada, ele fecha.
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste 241','publico','clínicas',
         'em_nome_de','o RXSync','aprovar_antes',true,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas 241"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0241','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste?');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  lt := (SELECT id FROM ml.lotes WHERE missao_id = m AND tipo = 'primeiro');
  ASSERT (SELECT NOT liberado AND NOT recusado FROM ml.lotes WHERE id = lt), 'o lote da abertura não esperava';
  -- Uma correção na mesma missão, também esperando, com uma mensagem que já saiu antes.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, h1, 'saida', 'Oi', 'enviada', now() - interval '1 hour');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'Na verdade não é bem isso que eu disse antes', 'na_fila') RETURNING id INTO resp;
  lc := (ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', resp), k, 'true')->>'lote_id')::bigint;
  ASSERT lc IS NOT NULL, 'a correção não foi para o lote';
  PERFORM ml.encerrar_missao(m, 'encerrar', true, NULL);
  ASSERT (SELECT recusado AND decidido_em IS NOT NULL FROM ml.lotes WHERE id = lt), 'o lote da abertura continuou esperando';
  ASSERT (SELECT recusado FROM ml.lotes WHERE id = lc), 'a correção da missão encerrada continuou esperando';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens m2 JOIN ml.lotes l ON l.id = m2.lote_id WHERE l.missao_id = m AND l.tipo <> 'agradecimento' AND m2.estado = 'na_fila'),
    'ficou mensagem na fila num lote fechado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.lotes WHERE missao_id = m AND tipo = 'agradecimento' AND recusado), 'o agradecimento foi fechado';

  -- 2. A correção: a nova espera; a de 3 dias úteis atrás vence pelo 09, sem sair e sem aviso.
  b := jsonb_set(jsonb_set(b, '{aprovar_antes}', 'false'), '{objetivo}', '"Prospecção de teste 241 b"');
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Modelo','numero','47 3456-' || '0242','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste?');
  m2 := (r->>'missao_id')::bigint;
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id = k2 AND direcao = 'saida';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'saida', 'Corrigindo o que eu disse antes', 'na_fila') RETURNING id INTO resp;
  lc2 := (ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', resp), k2, 'true')->>'lote_id')::bigint;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vencer_correcoes_avisos()), 'a correção nova venceu';
  ASSERT (SELECT NOT liberado AND NOT recusado FROM ml.lotes WHERE id = lc2), 'a correção nova não espera mais';
  UPDATE ml.lotes SET criado_em = now() - interval '5 days' WHERE id = lc2;
  -- Desde a DEC-502, a correção vencida avisa o Jean (correcao_vencida), nunca como reunião.
  SELECT count(*) FILTER (WHERE aviso = 'reuniao_vencida') INTO n FROM ml.vencer_reservas();
  ASSERT n = 0, 'a correção vencida virou aviso de reunião';
  ASSERT (SELECT recusado FROM ml.lotes WHERE id = lc2), 'a correção de 5 dias não venceu';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'correcao_vencida' FROM ml.mensagens WHERE id = resp), 'a mensagem da correção vencida';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m2) <> 'encerrada', 'a missão da correção vencida foi encerrada';
END
$t$;
ROLLBACK;
