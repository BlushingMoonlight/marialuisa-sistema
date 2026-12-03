-- Teste: a carga do 051 roda de novo sem erro quando dois números têm o mesmo LID (troca de aparelho): o LID fica
-- com um número só. E o "pare" apaga também a pessoa ligada pelo LID. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint;
  ha text := encode(sha256('carga_a'::bytea), 'hex'); hb text := encode(sha256('carga_b'::bytea), 'hex');
  l  text := encode(sha256('carga_lid'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(
          jsonb_build_object('tipo','empresa','nome','Empresa A','numero','11 3456-' || '0921','numero_hmac',ha,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
          jsonb_build_object('tipo','empresa','nome','Empresa B','numero','11 3456-' || '0922','numero_hmac',hb,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  ASSERT (r->>'ok')::boolean, 'a missão não abriu: ' || r::text;
  -- O estado de antes do 051: os dois contatos com o mesmo LID e nenhuma pessoa.
  UPDATE ml.contatos SET lid_hmac = l WHERE numero_hmac IN (ha, hb);
  DELETE FROM ml.pessoas WHERE numero_hmac IN (ha, hb);
END
$t$;
\i sql/051_crm_base.sql
DO $t$
DECLARE
  ha text := encode(sha256('carga_a'::bytea), 'hex'); hb text := encode(sha256('carga_b'::bytea), 'hex');
  l  text := encode(sha256('carga_lid'::bytea), 'hex');
BEGIN
  ASSERT (SELECT count(*) FROM ml.pessoas WHERE numero_hmac IN (ha, hb)) = 2, 'a carga não criou as duas pessoas';
  ASSERT (SELECT count(*) FROM ml.pessoas WHERE lid_hmac = l) = 1, 'o LID não ficou com um número só';
  -- O "pare" do número B apaga também a pessoa a que o contato dele está ligado.
  UPDATE ml.contatos SET pessoa_id = (SELECT id FROM ml.pessoas WHERE numero_hmac = ha) WHERE numero_hmac = hb;
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (hb);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac IN (ha, hb)), 'o pare deixou a pessoa ligada pelo LID';
END
$t$;
ROLLBACK;
