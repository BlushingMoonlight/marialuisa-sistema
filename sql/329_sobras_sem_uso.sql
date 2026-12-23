-- 329_sobras_sem_uso.sql — As funções que só os testes chamavam, as versões antigas das que ganharam um parâmetro e os touch points que saíram (DEC-586).
-- Quem usa: o 17, o 18 e o 81 (ml.painel_touch_points). As funções que saem não têm quem as chame.
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: marca 4 touch points como aposentados; as linhas e o registro deles ficam.
-- O que é: cada função foi procurada, pelo nome e pela quantidade de parâmetros, em todas as funções, visões e gatilhos do banco, nos nós dos
--   workflows, nos scripts, nas Actions e nos manuais: só os testes as chamavam. A ml.pedir_liberar_contato de 2 parâmetros fica: a de 3 a chama.
--   A ml.retomar_respostas_que_falharam (sql/220), rodada uma vez à mão, dá lugar à ml.recuperar_paradas (sql/327).
-- Função recriada a partir da última versão: painel_touch_points (136).
-- Sai de propósito: painel_touch_points — o rótulo "saiu" dá lugar à lista sem os aposentados.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 1. As que só os testes chamavam.
DROP FUNCTION IF EXISTS ml.descartar_repetidas();
DROP FUNCTION IF EXISTS ml.ficha_do_lead(bigint);
DROP FUNCTION IF EXISTS ml.mensagens_sem_resposta_ia();
DROP FUNCTION IF EXISTS ml.mesma_pessoa_e_o_jean(text);
DROP FUNCTION IF EXISTS ml.por_no_roteiro_testado(bigint);
DROP FUNCTION IF EXISTS ml.registrar_aviso_ia_desligado();
DROP FUNCTION IF EXISTS ml.resposta_neutra(text);
DROP FUNCTION IF EXISTS ml.so_robo_respondeu(bigint);
DROP FUNCTION IF EXISTS ml.troca_pendente();
DROP FUNCTION IF EXISTS ml.vencer_correcoes();
DROP FUNCTION IF EXISTS ml.como_chegou_do_contato(bigint);
DROP FUNCTION IF EXISTS ml.retomar_respostas_que_falharam(timestamptz, timestamptz);

-- 2. As versões antigas das que ganharam um parâmetro: vale só a nova.
DROP FUNCTION IF EXISTS ml.cabe_na_faixa(date, time, time);
DROP FUNCTION IF EXISTS ml.conferir_venda(text, bigint);
DROP FUNCTION IF EXISTS ml.falha_no_envio(bigint);
DROP FUNCTION IF EXISTS ml.gravar_retomada(bigint, text);
DROP FUNCTION IF EXISTS ml.marcar_enviada(bigint);
DROP FUNCTION IF EXISTS ml.marcar_sucesso(smallint, text);
DROP FUNCTION IF EXISTS ml.registrar_ia(text, text, text, bigint, bigint, bigint, text, bigint, bigint, text);
DROP FUNCTION IF EXISTS ml.registrar_retida(bigint, bigint, text, text, text, text);
DROP FUNCTION IF EXISTS ml.somar_uso(text, bigint, bigint, bigint);

-- 3. Os touch points que saíram continuam no banco, por causa do registro, e somem da lista do Jean.
ALTER TABLE ml.touch_points ADD COLUMN IF NOT EXISTS aposentado boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.touch_points.aposentado IS 'Saiu do ar de vez: fica só pelo registro, e não aparece na lista do Jean (DEC-586).';
UPDATE ml.touch_points SET aposentado = true WHERE nome IN ('rxsync.aviso_ia', 'avx.aviso_ia', 'avx.retomada', 'avx.saida') AND NOT construido AND NOT ligado;

CREATE OR REPLACE FUNCTION ml.painel_touch_points()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'touch_points', COALESCE((SELECT jsonb_agg(jsonb_build_object('nome', x.nome, 'o_que', x.o_que,
               'estado', CASE WHEN x.nome = 'geral.lead_novo' THEN 'sempre ligado'
                              WHEN x.comando IS NOT NULL THEN 'pelo comando ' || x.comando
                              WHEN NOT x.construido THEN 'a construir'
                              WHEN ml.touch_point_ligado(x.nome) THEN 'ligado'
                              WHEN x.ligado THEN 'ligado, mas parado (o "tudo" da empresa ou o "parar tudo")'
                              ELSE 'desligado' END,
               'mudado_em', to_char(x.mudado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
               'mudado_por', x.mudado_por) ORDER BY x.ordem, x.nome) FROM ml.touch_points x WHERE NOT x.aposentado), '[]'::jsonb),
    'eventos_7_dias', COALESCE((SELECT jsonb_object_agg(e.marca || ' ' || e.estado, e.n) FROM (
        SELECT marca, estado, count(*) AS n FROM ml.api_eventos WHERE recebido_em > now() - interval '7 days'
        GROUP BY marca, estado) e), '{}'::jsonb));
$fn$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
