-- 110_falha_no_envio.sql — A mensagem que o WhatsApp recusou três vezes é alarme do sistema (DEC-310; travas 12 e 83).
-- Antes, o 22 avisava a falha no envio como "mensagem retida" (do negócio): ia ao WhatsApp do Jean, pela mesma Evolution
-- que estava recusando, e dizia "a conferência segurou". Agora o 22 manda o evento falha_no_envio, que entra na lista
-- fixa dos alarmes e vai por e-mail (DEC-300), com o texto próprio no 30.
-- O que é: ml.aviso_do_sistema, a do 105, com o falha_no_envio na lista.
-- Quem usa: o 30 (pela ml.canal_do_aviso).
-- Apaga dado: não.
-- Pode rodar de novo: sim. CREATE OR REPLACE e REVOKE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.aviso_do_sistema(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_evento, '') IN (
    -- falhas dos workflows e o vigia dos comandos
    'falha', 'falha_continua', 'falha_voltou', 'comandos_demais',
    -- a IA: a reserva, o erro do Claude, a parada e a volta
    'ia_claude_falhou', 'ia_reserva', 'ia_voltou', 'ia_parada', 'ia_destravou',
    -- o teto de verba
    'teto_do_dia', 'teto_do_mes',
    -- o número dela e a troca
    'numero_caiu', 'numero_voltou', 'numero_trocado', 'troca_falhou', 'fora_do_ar',
    -- o que o sistema não conseguiu fazer
    'agenda_sem_ler', 'audio_sem_arquivo', 'envio_incerto', 'falha_no_envio', 'parecer_nao_saiu', 'mensagem_sem_numero')
  -- os de nome composto, pelo estado no detalhe (o mesmo formato que o "Montar o aviso" do 30 lê)
  OR (p_evento = 'plano' AND COALESCE(p_detalhe, '') ~ '^plano [0-9]{1,9} semana [0-9]{1,4} (recusado|falhou)( |$)')
  OR (p_evento = 'troca_modelo' AND COALESCE(p_detalhe, '') ~ '^troca [0-9]{1,9} [a-z]+ falhou( |$)')
  OR (p_evento = 'analise' AND COALESCE(p_detalhe, '') ~ '^analise [0-9]{1,9} frente [0-9]{1,9} [a-z]+ [a-z_]+ (recusada|falhou)( |$)')
  OR (p_evento = 'freio' AND COALESCE(p_detalhe, '') ~ '\(numero_fora\)$');
$fn$;
COMMENT ON FUNCTION ml.aviso_do_sistema(text, text) IS 'A lista fixa dos alarmes do sistema, que nunca vão ao WhatsApp do Jean; nos compostos, pelo estado no detalhe (DEC-300, DEC-310).';
REVOKE ALL ON FUNCTION ml.aviso_do_sistema(text, text) FROM PUBLIC;
