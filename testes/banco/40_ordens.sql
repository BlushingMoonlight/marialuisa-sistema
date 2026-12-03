-- Teste: a revisão ampla, as ordens (DEC-147, DEC-170). O "não" do WhatsApp recusa a ordem que espera o "pode", e a de
-- esquecer é uma ordem como as outras: o "não" a recusa e ninguém é apagado. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; h text := encode(sha256('ord1'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa','numero','11 98765-' || '0901','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  PERFORM ml.criar_ordem_pendente('mudar_janela', jsonb_build_object('missao_id', m));
  r := ml.recusar_ultima_ordem();
  ASSERT r->>'ok' = 'true' AND r->>'comando' = 'mudar_janela', 'o não não recusou a ordem: ' || r::text;
  -- A de esquecer: o "não" a recusa, e a pessoa fica.
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k));
  ASSERT (r->>'ok')::boolean AND NOT r ? 'codigo', 'o pedido de esquecer: ' || r::text;
  r := ml.recusar_ultima_ordem();
  ASSERT r->>'ok' = 'true' AND r->>'comando' = 'esquecer', 'o não não recusou o esquecer: ' || r::text;
  ASSERT ml.confirmar_ultima_ordem()->>'motivo' = 'nada_esperando', 'o pode valeu depois do não';
  ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k), 'apagou depois do não';
END
$t$;
ROLLBACK;
