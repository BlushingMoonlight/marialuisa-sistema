-- Teste: nenhum código de confirmação (DEC-170). As funções do código saíram; as colunas antigas ficam vazias; o lote
-- se aprova pelo número; o esquecer passa pelo "pode" e não guarda código. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256('semcod1'::bytea), 'hex');
BEGIN
  -- As funções do código saíram.
  ASSERT to_regprocedure('ml.esquecer_pelo_codigo(text)') IS NULL, 'a esquecer_pelo_codigo ficou';
  ASSERT to_regprocedure('ml.confirmar_ordem(text)') IS NULL, 'a confirmar_ordem ficou';
  ASSERT to_regprocedure('ml.aprovar_lote(text,text)') IS NULL, 'a aprovar_lote pelo código ficou';
  ASSERT to_regprocedure('ml.novo_codigo_lote()') IS NULL, 'a novo_codigo_lote ficou';
  ASSERT to_regprocedure('ml.aprovar_lote(bigint,text)') IS NOT NULL, 'sem a aprovar_lote pelo número';
  -- As colunas antigas ficam vazias e aceitam vazio.
  ASSERT (SELECT is_nullable = 'YES' FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'lotes' AND column_name = 'codigo'), 'lotes.codigo ainda obrigatória';
  ASSERT (SELECT is_nullable = 'YES' FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'ordens_pendentes' AND column_name = 'codigo'), 'ordens_pendentes.codigo ainda obrigatória';
  -- O lote nasce sem código e se aprova pelo número.
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":true,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa','numero','11 98765-' || '4801','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  ASSERT NOT r ? 'codigo_lote', 'a missão devolveu um código: ' || r::text;
  m := (r->>'missao_id')::bigint; k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  l := (SELECT id FROM ml.lotes WHERE missao_id = m);
  ASSERT (SELECT codigo IS NULL FROM ml.lotes WHERE id = l), 'o lote nasceu com código';
  r := ml.aprovar_lote(l, 'aprovar');
  ASSERT (r->>'ok')::boolean AND (r->>'lote_id')::bigint = l, 'o lote não se aprovou pelo número: ' || r::text;
  -- Só o lote que espera: o já decidido, o que nasceu liberado (sem "aprovar antes") e o vazio são recusados.
  ASSERT ml.aprovar_lote(l, 'aprovar')->>'motivo' = 'lote_invalido', 'aprovou duas vezes';
  ASSERT ml.aprovar_lote(NULL, 'aprovar')->>'motivo' = 'lote_invalido', 'aprovou o lote vazio';
  r := ml.criar_missao('{"objetivo":"Orçamento sem aprovar","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Outra','numero','11 98765-' || '4802','numero_hmac',encode(sha256('semcod2'::bytea), 'hex'),'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  ASSERT ml.aprovar_lote((SELECT id FROM ml.lotes WHERE missao_id = (r->>'missao_id')::bigint), 'aprovar')->>'motivo' = 'lote_invalido', 'aprovou o lote que nasceu liberado';
  -- O esquecer: a ordem não guarda código, e o "pode" devolve os campos.
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k));
  ASSERT (r->>'ok')::boolean AND NOT r ? 'codigo', 'o pedido devolveu um código: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE codigo IS NOT NULL), 'uma ordem guardou código';
  r := ml.confirmar_ultima_ordem();
  ASSERT r->>'comando' = 'esquecer' AND (r->'campos'->>'contato_id')::bigint = k AND NOT r ? 'codigo', 'o pode: ' || r::text;
  ASSERT r->'campos'->>'final' = '4801', 'a ordem não levou o final: ' || r::text;
  ASSERT (ml.esquecer(r->'campos')->>'ok')::boolean, 'não esqueceu pelo pode';
  ASSERT (SELECT campos FROM ml.ordens_pendentes WHERE comando = 'esquecer' ORDER BY id DESC LIMIT 1) = '{"feito": true}'::jsonb, 'a ordem usada guardou dados';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k), 'o contato ficou';
END
$t$;
ROLLBACK;
