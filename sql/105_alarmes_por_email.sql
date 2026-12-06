-- 105_alarmes_por_email.sql — O alarme do sistema nunca vai ao WhatsApp do Jean (DEC-300; travas 12 e 83).
-- Pelo WhatsApp do Jean só vai o que vem de uma pessoa ou do negócio (o contato, o recado, o lead, a pergunta, o pedido
-- do "pode"). O alarme do sistema (a falha, a IA, o número, o teto de verba, a agenda sem ler) vai sempre por e-mail,
-- esteja o número dela no ar ou não e esteja o geral.avisos_de_negocio ligado ou não; com ele ligado, a lista técnica
-- da ml.desviar_tecnico continua indo ao registro técnico em vez do e-mail (trava 83).
-- Quem usa: o 30 (o "Ver o canal" passa o evento e o detalhe a ml.canal_do_aviso).
-- O que é:
--   - ml.aviso_do_sistema(evento, detalhe): a lista fixa dos alarmes do sistema; nos eventos de nome composto, o
--     estado vem no detalhe (o plano, a troca de modelo e a análise que falharam ou saíram da cerca; o freio pelo
--     número dela que caiu);
--   - ml.canal_do_aviso(evento, detalhe): 'email' para o alarme do sistema; para o resto, como a ml.canal_do_aviso() de sempre
--     (o WhatsApp com o número dela no ar; senão, o e-mail). A versão sem argumento fica, para o 30 antigo até a
--     publicação, e não é mais usada.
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
    'agenda_sem_ler', 'audio_sem_arquivo', 'envio_incerto', 'parecer_nao_saiu', 'mensagem_sem_numero')
  -- os de nome composto, pelo estado no detalhe (o mesmo formato que o "Montar o aviso" do 30 lê)
  OR (p_evento = 'plano' AND COALESCE(p_detalhe, '') ~ '^plano [0-9]{1,9} semana [0-9]{1,4} (recusado|falhou)( |$)')
  OR (p_evento = 'troca_modelo' AND COALESCE(p_detalhe, '') ~ '^troca [0-9]{1,9} [a-z]+ falhou( |$)')
  OR (p_evento = 'analise' AND COALESCE(p_detalhe, '') ~ '^analise [0-9]{1,9} frente [0-9]{1,9} [a-z]+ [a-z_]+ (recusada|falhou)( |$)')
  OR (p_evento = 'freio' AND COALESCE(p_detalhe, '') ~ '\(numero_fora\)$');
$fn$;
COMMENT ON FUNCTION ml.aviso_do_sistema(text, text) IS 'A lista fixa dos alarmes do sistema, que nunca vão ao WhatsApp do Jean; nos compostos, pelo estado no detalhe (DEC-300).';
REVOKE ALL ON FUNCTION ml.aviso_do_sistema(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.canal_do_aviso(p_evento text, p_detalhe text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.aviso_do_sistema(p_evento, p_detalhe) THEN 'email' ELSE ml.canal_do_aviso() END;
$fn$;
COMMENT ON FUNCTION ml.canal_do_aviso(text, text) IS 'Workflow 30: o alarme do sistema sempre por e-mail; o resto, WhatsApp com o número dela no ar, senão e-mail (DEC-300).';
REVOKE ALL ON FUNCTION ml.canal_do_aviso(text, text) FROM PUBLIC;
