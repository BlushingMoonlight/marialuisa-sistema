-- 171: o "não é comigo" sem o número de quem decide (DEC-386, sobre o sql/151).
-- O que é: na prospecção, quando a empresa diz que o assunto não é com quem respondeu e não passa o número de quem
--   decide, o pedido de encaminhamento do roteiro foi o único (DEC-364): essa conversa não recebe retorno. Antes, sem um
--   sinal no banco, ela ficava com o retorno único. O 21 manda o sinal nao_e_comigo da IA, e a ml.marcar_nao_e_comigo
--   grava a indicação sem número (ml.indicacoes, motivo sem_numero): a ml.retornos_maximos já zera o retorno de quem tem
--   indicação. Se o número vier depois, a ml.registrar_indicacao do sql/151 usa a nova chance de sempre.
--   Nenhum aviso ao Jean, nenhuma mensagem e nenhum contato novo: só a marca.
-- Quem usa: o workflow 21 ("Gravar a resposta").
-- Pode rodar de novo: sim (CREATE OR REPLACE; a indicação é uma por contato, ON CONFLICT DO NOTHING).
-- Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.marcar_nao_e_comigo(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; mi ml.missoes; v_n integer;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR NOT k.ativo THEN RETURN false; END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Só na prospecção em andamento, como a indicação com o número.
  IF mi.papel IS DISTINCT FROM 'prospeccao' OR mi.estado <> 'em_andamento' THEN RETURN false; END IF;
  INSERT INTO ml.indicacoes (missao_id, de_contato, motivo) VALUES (k.missao_id, k.id, 'sem_numero')
  ON CONFLICT (de_contato) DO NOTHING;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n > 0;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_nao_e_comigo(bigint) IS 'Workflow 21: na prospecção, o "não é comigo" sem o número de quem decide grava a indicação sem número, e a conversa fica sem retorno (DEC-364, DEC-386). Volta true se marcou agora.';
REVOKE ALL ON FUNCTION ml.marcar_nao_e_comigo(bigint) FROM PUBLIC;
