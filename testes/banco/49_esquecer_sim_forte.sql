-- Teste: o esquecer só com o sim forte (DEC-171). O sim fraco e o joinha (digitado ou como reação), mesmo logo depois do
-- "Pode?", devolvem so_sim_forte e a ordem continua esperando; o sim forte confirma. Os outros comandos seguem com o sim
-- fraco (DEC-154). Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; h text := encode(sha256('forte1'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa de teste','numero','11 98765-' || '0711','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h);
  PERFORM ml.receber_mensagem(h, h, false, 'Fica 900 reais', 'texto', '{}');
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k));
  ASSERT r->>'ok' = 'true', 'o pedido: ' || r::text;
  -- O "Pode?" foi a última mensagem dela, e mesmo assim o sim fraco não confirma o esquecer.
  PERFORM ml.anotar_ao_jean(true, 'ID-DO-PODE');
  r := ml.confirmar_ultima_ordem(false);
  ASSERT r->>'motivo' = 'so_sim_forte' AND r->>'comando' = 'esquecer', 'o sim fraco confirmou o esquecer: ' || r::text;
  -- A reação de joinha na própria mensagem do "Pode?" também não.
  r := ml.confirmar_ultima_ordem(false, 'ID-DO-PODE');
  ASSERT r->>'motivo' = 'so_sim_forte', 'o joinha confirmou o esquecer: ' || r::text;
  ASSERT (SELECT usada_em IS NULL AND NOT descartada FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1), 'a ordem não ficou esperando';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k), 'apagou sem o sim forte';
  -- O sim forte confirma.
  r := ml.confirmar_ultima_ordem(true);
  ASSERT r->>'ok' = 'true' AND r->>'comando' = 'esquecer', 'o sim forte não confirmou: ' || r::text;
  -- Os outros comandos continuam com o sim fraco logo depois do "Pode?".
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  PERFORM ml.anotar_ao_jean(true);
  ASSERT ml.confirmar_ultima_ordem(false)->>'ok' = 'true', 'o sim fraco deixou de valer nos outros comandos';
END
$t$;
ROLLBACK;
