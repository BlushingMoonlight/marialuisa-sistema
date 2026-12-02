-- Teste: a revisão ampla, as ordens (DEC-147). O "não" do WhatsApp recusa a ordem que espera ali, não a de esquecer
-- pedida pelo Projeto. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; c text; h text := encode(sha256('ord1'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa','numero','11 98765-' || '0901','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  PERFORM ml.criar_ordem_pendente('mudar_janela', jsonb_build_object('missao_id', m));
  c := ml.pedir_esquecer(jsonb_build_object('contato_id', k, 'origem', 'projeto'))->>'codigo';
  r := ml.recusar_ultima_ordem();
  ASSERT r->>'ok' = 'true' AND r->>'comando' = 'mudar_janela', 'o não recusou outra ordem: ' || r::text;
  ASSERT NOT (SELECT descartada FROM ml.ordens_pendentes WHERE codigo = c), 'o não derrubou a ordem do Projeto';
  ASSERT ml.esquecer_pelo_codigo(c)->>'ok' = 'true', 'a ordem do Projeto não valeu depois do não';
END
$t$;
ROLLBACK;
