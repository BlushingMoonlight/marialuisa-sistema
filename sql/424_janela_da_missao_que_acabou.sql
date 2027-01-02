-- 424_janela_da_missao_que_acabou.sql — O recado marcado a quem está numa missão encerrada segue a janela padrão, e não a da missão (DEC-686, travado; trava 170).
-- Quem usa: o 10 (ao marcar o recado), o 22 (o marcado que chegou na hora) e a "Ler estado".
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato ao rodar e nada liga.
-- O que é: a janela da missão é a hora em que ela tomava a iniciativa naquela rodada, e some com ela. O recado do Jean a quem ficou numa missão
-- encerrada era recusado fora dessas horas, e ele não tinha como mudar: o "mudar janela" não vale para a encerrada. O horário do contato, o dia sem
-- iniciativa e as outras travas continuam iguais. Função recriada a partir da última versão: agendado_segura (423).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.agendado_segura(p_contato bigint, p_quando timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN ml.dia_sem_iniciativa((p_quando AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'dia_sem_iniciativa'
    -- A janela de uma missão que acabou não vale mais: vale a padrão (DEC-686). O horário do contato vale sempre.
    WHEN NOT ml.dentro_da_janela(COALESCE(CASE WHEN mi.estado <> 'encerrada' THEN mi.janela END, ml.janela_padrao()), p_quando) OR NOT ml.dentro_da_janela(k.horario_atendimento, p_quando) THEN 'fora_do_horario'
    WHEN g.parado THEN 'parar_tudo'
    WHEN NOT g.numero_no_ar THEN 'numero_fora'
    WHEN k.segurada_em IS NOT NULL THEN 'conversa_segurada'
    WHEN k.pausado_em IS NOT NULL THEN 'contato_pausado'
    -- A encerrada não segura: quem a derruba, ou não, é a ml.agendado_cai (DEC-685).
    WHEN mi.estado NOT IN ('em_andamento', 'parecer_pronto', 'encerrada') THEN 'missao_pausada' END
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id CROSS JOIN ml.estado_geral g WHERE k.id = p_contato AND g.id;
$fn$;
