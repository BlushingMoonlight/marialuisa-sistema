-- 003_avisos.sql — Os avisos ao Jean (o workflow 30) e a volta da IA (o 05).
--
-- O que é: as funções que o 30 usa para escolher o canal e anotar o aviso, e as que o 05 usa para achar as mensagens
--   que ficaram sem resposta quando as duas IAs pararam (DEC-069). Nenhuma tabela nova: usa ml.avisos e ml.mensagens.
-- Quem usa: o 30 (ml.canal_do_aviso, ml.registrar_aviso), o 04 (ml.conferir_numero) e o 05
--   (ml.mensagens_sem_resposta_ia).
-- Pode rodar de novo: sim. Tudo é CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 30: por onde vai o aviso. WhatsApp com o número dela no ar; senão, o e-mail de reserva (ADR 0009, item 5; trava 12).
-- O "parar tudo" não segura aviso ao Jean: é por ele que ele fica sabendo (DEC-061).
CREATE OR REPLACE FUNCTION ml.canal_do_aviso()
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN numero_no_ar THEN 'whatsapp' ELSE 'email' END FROM ml.estado_geral WHERE id;
$fn$;
COMMENT ON FUNCTION ml.canal_do_aviso() IS 'Workflow 30: whatsapp com o número dela no ar; senão, email (o Resend de reserva).';

-- 30: anota o aviso que saiu: o evento (um código fixo), o canal e a missão. Nunca o texto.
CREATE OR REPLACE FUNCTION ml.registrar_aviso(p_evento text, p_canal text, p_missao bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint;
BEGIN
  INSERT INTO ml.avisos (missao_id, evento, canal) VALUES (p_missao, p_evento, p_canal) RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.registrar_aviso(text, text, bigint) IS 'Workflow 30: anota o aviso mandado (evento, canal, missão), sem o texto.';

-- 05: as mensagens que chegaram enquanto as duas IAs estavam fora, na ordem em que chegaram (DEC-069). Devolve só os
-- números internos; quem as manda de novo ao 21 é o 05.
CREATE OR REPLACE FUNCTION ml.mensagens_sem_resposta_ia()
RETURNS bigint[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(id ORDER BY criada_em, id), '{}') FROM ml.mensagens WHERE estado = 'sem_resposta_ia';
$fn$;
COMMENT ON FUNCTION ml.mensagens_sem_resposta_ia() IS 'Workflow 05: as mensagens sem resposta da IA, em ordem, para mandar de novo ao 21 (DEC-069).';

-- 04: o resultado de uma conferência do número. 'open' (conectado) ou 'fechado' (a Evolution respondeu outro estado)
-- valem na hora; 'sem_resposta' (a Evolution não respondeu: reinício, tempo esgotado) só marca fora do ar na segunda
-- vez seguida, para um reinício rápido não virar dois avisos (trava 12). Devolve { mudou, no_ar }.
CREATE OR REPLACE FUNCTION ml.conferir_numero(p_resultado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_faltas int; v_mudou boolean := false; v_no_ar boolean;
BEGIN
  IF p_resultado NOT IN ('open', 'fechado', 'sem_resposta') THEN RAISE EXCEPTION 'resultado inválido'; END IF;
  IF p_resultado = 'sem_resposta' THEN
    INSERT INTO ml.estado_workflows (workflow, chave, valor) VALUES (4, 'faltas_seguidas', '1')
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = (COALESCE(ml.estado_workflows.valor, '0')::int + 1)::text, atualizado_em = now()
    RETURNING valor::int INTO v_faltas;
    IF v_faltas >= 2 THEN v_mudou := ml.marcar_numero(false); END IF;
  ELSE
    INSERT INTO ml.estado_workflows (workflow, chave, valor) VALUES (4, 'faltas_seguidas', '0')
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = '0', atualizado_em = now();
    v_mudou := ml.marcar_numero(p_resultado = 'open');
  END IF;
  PERFORM ml.marcar_rodada(4::smallint);
  SELECT numero_no_ar INTO v_no_ar FROM ml.estado_geral WHERE id;
  RETURN jsonb_build_object('mudou', v_mudou, 'no_ar', v_no_ar);
END
$fn$;
COMMENT ON FUNCTION ml.conferir_numero(text) IS 'Workflow 04: grava a conferência do número; sem resposta, só marca fora do ar na segunda vez seguida (trava 12).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
