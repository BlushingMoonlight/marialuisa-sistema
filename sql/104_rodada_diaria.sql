-- 104_rodada_diaria.sql — A leitura do ok do Jean para a rodada diária (o PR 21 da fase 6 do plano
-- docs/planos/maria-funcionaria.md; DEC-299; travas 29 e 88). A rodada diária do Claude Code dá o Merge de um PR de
-- risco alto só com o "pode" do Jean gravado no banco dela, não só com a etiqueta "ok do Jean" (que qualquer um com
-- acesso ao repositório poria). Ela lê pelo conector "n8n Maria Luísa (leitura)", no 18, como o ml_leitura.
-- Quem usa: o 18 (a ferramenta "Ler o ok do Jean", ml.ler_ok_do_jean), e por ele a rodada diária e o Projeto.
-- Pode rodar de novo: sim. CREATE OR REPLACE, REVOKE e GRANT.
-- O que é:
--   - ml.ler_ok_do_jean(pr): o PR na lista dos que esperam o Jean, com quando ela perguntou, quando ele disse "pode" ou
--     "não" e se saiu da lista; "vale" só com o "pode", sem o "não" e sem ter saído da lista. A rodada confere também que o PR não mudou
--     depois da pergunta (o último commit antes do perguntado_em). Só lê; nunca o texto de terceiro (o título é o
--     limpo, escrito pela rodada).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.ler_ok_do_jean(p_pr text)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p ml.melhorias_prs; v_pr integer;
BEGIN
  IF NOT (btrim(COALESCE(p_pr, '')) ~ '^[0-9]{1,9}$') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pr_invalido'); END IF;
  v_pr := btrim(p_pr)::integer;
  SELECT * INTO p FROM ml.melhorias_prs WHERE pr = v_pr;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', true, 'pr', v_pr, 'na_lista', false, 'vale', false); END IF;
  RETURN jsonb_build_object('ok', true, 'pr', v_pr, 'na_lista', true, 'titulo', p.titulo,
    'perguntado_em', p.perguntado_em, 'ok_em', p.ok_em, 'recusado_em', p.recusado_em, 'saiu_em', p.saiu_em,
    'vale', p.ok_em IS NOT NULL AND p.recusado_em IS NULL AND p.saiu_em IS NULL AND p.perguntado_em IS NOT NULL AND p.ok_em >= p.perguntado_em);
END
$fn$;
COMMENT ON FUNCTION ml.ler_ok_do_jean(text) IS 'Workflow 18 ("Ler o ok do Jean"), para a rodada diária: o "pode" do Jean a um PR de risco alto, gravado no banco; vale só com o pode, sem o não, na lista e depois da pergunta (DEC-299, travas 29 e 88).';
REVOKE ALL ON FUNCTION ml.ler_ok_do_jean(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_ok_do_jean(text) TO ml_leitura;
