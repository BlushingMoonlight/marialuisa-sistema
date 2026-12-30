-- 326_aviso_que_nao_se_perde.sql — O lembrete, o freio, a pergunta do CRM, a reunião vencida e o resumo não se perdem no meio do caminho (DEC-582; trava 167).
-- Quem usa: o 52, o 62, o 75 e o 09 (ml.por_na_fila), o 30 (ml.rota_com_fila, ml.rota_do_aviso), o 01 (ml.alarme_urgente, ml.efeito_da_falha) e o 31 (ml.resumos_a_mandar).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não.
-- O que é: esses workflows marcavam o aviso como dado e só depois chamavam o 30. Se algo parasse no meio, o aviso sumia, e a falha ia só ao
--   registro técnico. Agora a marca e a entrada na fila do envio confirmado (sql/297 e sql/306) são uma gravação só, e a falha deles avisa o Jean.
--   O resumo que não saiu volta na rodada seguinte, até 3 vezes.
-- Funções recriadas a partir da última versão: rota_com_fila e alarme_urgente (306), rota_do_aviso (311), efeito_da_falha (290), resumos_a_mandar (283).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.resumos ADD COLUMN IF NOT EXISTS tentativas smallint NOT NULL DEFAULT 1;
COMMENT ON COLUMN ml.resumos.tentativas IS 'Quantas vezes o resumo foi pedido: o que não saiu volta em 15 minutos, até 3 vezes (DEC-582).';
COMMENT ON COLUMN ml.lembretes.dado_em IS 'Quando o lembrete entrou na fila do aviso, que só acaba com o envio confirmado (DEC-582); vazio, ainda não chegou a hora.';

CREATE OR REPLACE FUNCTION ml.aviso_com_confirmacao(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT COALESCE(p_evento, '') IN ('lembrete', 'freio', 'frente_voltou', 'frente_nao_voltou', 'pergunta_crm', 'reuniao_vencida', 'correcao_vencida') $fn$;
COMMENT ON FUNCTION ml.aviso_com_confirmacao(text) IS 'O aviso que não é alarme, mas sai uma vez só e por isso vai pela fila do envio confirmado (DEC-582, trava 167).';

CREATE OR REPLACE FUNCTION ml.alarme_urgente(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT p_evento IN ('numero_caiu', 'numero_voltou', 'ia_parada', 'ia_destravou', 'lembrete') $fn$;
COMMENT ON FUNCTION ml.alarme_urgente(text) IS 'O aviso que não espera atrás de outro (DEC-559): o número fora do ar, a IA parada e a volta dos dois, e o lembrete, que tem hora (DEC-582).';

CREATE OR REPLACE FUNCTION ml.rota_com_fila(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_volta jsonb := ml.alarmes_da_volta(p_evento); a jsonb := ml.alarme_do_aviso(p_evento, left(p_detalhe, 300));
  v_velhas boolean := p_evento = 'conferir_resposta' AND COALESCE(p_detalhe, '') LIKE 'perguntas_ao_jean %';
  v_aberto timestamptz := (SELECT x.aberto_em FROM ml.alarmes x WHERE x.chave = a->>'chave' AND x.voltou_em IS NULL);
  r jsonb := ml.rota_do_aviso(p_evento, left(p_detalhe, 300), p_missao);
BEGIN
  -- O que já veio da fila, o que não vai ao Jean, o que não é alarme e a falha (que a ml.rota_do_aviso já põe na fila) seguem a rota.
  IF p_detalhe LIKE 'juntas [%' OR (r->>'so_registro')::boolean OR p_evento IN ('falha', 'falha_continua', 'falha_voltou') OR (a IS NULL AND NOT v_velhas AND NOT ml.aviso_com_confirmacao(p_evento))
     OR ml.aviso_para_o_resumo(p_evento, p_missao, p_detalhe) OR NOT ml.aviso_vai_agora(p_evento, p_missao) THEN RETURN r; END IF;
  IF a->>'fase' IN ('abre', 'fecha') THEN
    -- A volta do que o Jean ainda não soube (a queda sem confirmação, também a que acabou as tentativas) diz de quando a quando foi.
    IF a->>'fase' = 'fecha' AND EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.chave = a->>'chave' AND x.criado_em >= v_aberto AND x.dito_em IS NULL) THEN
      v_volta := COALESCE(v_volta, '{}') || jsonb_build_object('fora', ml.periodo_fora(v_aberto, now()));
    END IF;
    -- A notícia nova encerra a de antes que não foi confirmada: a volta, a queda; e a queda nova, a volta. O que a volta encerrada ia
    -- contar (o que só foi por e-mail) fica para a próxima.
    UPDATE ml.alarmes_guardados g SET dito_em = NULL FROM ml.falhas_a_avisar x
    WHERE x.chave = a->>'chave' AND x.evento = 'numero_voltou' AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL AND g.dito_em = x.criado_em;
    UPDATE ml.falhas_a_avisar x SET substituida_em = now(), sem_aviso_em = now() WHERE x.chave = a->>'chave' AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL;
  END IF;
  -- O resto sai pelo 01, em até 20 segundos, e só conta como dito com o envio confirmado (DEC-559).
  INSERT INTO ml.falhas_a_avisar (evento, detalhe, missao_id, chave, volta, guardada)
  VALUES (p_evento, left(COALESCE(p_detalhe, ''), 8000), p_missao, COALESCE(a->>'chave', p_evento), v_volta, r->>'canal' <> 'whatsapp');
  RETURN '{"canal": "email", "nos_dois": false, "so_registro": true}';
END
$fn$;
COMMENT ON FUNCTION ml.rota_com_fila(text, text, bigint) IS 'Workflow 30 e ml.por_na_fila: a ml.rota_do_aviso, com os alarmes, as perguntas antigas e os avisos da ml.aviso_com_confirmacao na fila, em vez de mandados na hora sem confirmação (DEC-559, DEC-582, trava 167).';

CREATE OR REPLACE FUNCTION ml.rota_do_aviso(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a jsonb := ml.alarme_do_aviso(p_evento, p_detalhe); v_canal text := ml.canal_do_aviso(); v_det text; n integer; v_juntos integer := 1;
  v_lote uuid; v_so_email boolean; v_guardada boolean; v_dois boolean := true; v_simples boolean; v_volta jsonb;
  v_aberto timestamptz := (SELECT x.aberto_em FROM ml.alarmes x WHERE x.chave = a->>'chave' AND x.voltou_em IS NULL);
  c_registro CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  -- O aviso já junto (ml.avisos_da_rodada) e o da falha com o banco fora, que o 01 manda direto: saem agora, sem esperar outra.
  -- Desde a DEC-559, também o de qualquer evento que já veio da fila, com o lote.
  IF ml.lote_do_aviso(p_detalhe) IS NOT NULL OR (p_evento IN ('falha', 'falha_continua', 'falha_voltou') AND p_detalhe LIKE 'juntas [%') OR (p_evento = 'falha' AND p_detalhe LIKE '% e o banco não respondeu)%') THEN
    v_lote := ml.lote_do_aviso(p_detalhe);
    SELECT bool_or(x.so_email), bool_or(x.guardada) INTO v_so_email, v_guardada FROM ml.falhas_a_avisar x WHERE x.lote = v_lote;
    -- A notícia seguinte do mesmo problema já a encerrou: não sai (DEC-559).
    -- O que junta várias falhas só deixa de sair se todas foram encerradas (DEC-564).
    IF EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.lote = v_lote HAVING bool_and(x.substituida_em IS NOT NULL)) THEN
      UPDATE ml.falhas_a_avisar SET pego_em = NULL WHERE lote = v_lote;
      RETURN c_registro;
    END IF;
    -- O WhatsApp de uma tentativa anterior pode ter saído: agora, só o e-mail, que não repete (DEC-550).
    IF v_so_email THEN RETURN '{"canal": "email", "nos_dois": false, "so_registro": false}'; END IF;
    -- As perguntas antigas não são alarme: vão pelo WhatsApp, com o e-mail só de reserva, como sempre.
    -- E os avisos com confirmação que não são alarme (o lembrete, o freio pelos pedidos para sair, a pergunta do CRM...), também (DEC-582).
    v_simples := p_evento = 'conferir_resposta' OR EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.lote = v_lote
                   AND ml.aviso_com_confirmacao(x.evento) AND ml.alarme_do_aviso(x.evento, x.detalhe) IS NULL);
    IF v_simples THEN v_canal := ml.canal_do_aviso(p_evento, p_detalhe); v_dois := ml.aviso_nos_dois(p_evento, p_detalhe); END IF;
    IF v_canal = 'whatsapp' THEN
      -- A partir daqui o WhatsApp pode sair: se nada mais for dito, vale como envio incerto.
      UPDATE ml.falhas_a_avisar SET mandando_em = now() WHERE lote = v_lote;
    ELSIF v_guardada IS NOT TRUE AND p_evento <> 'numero_caiu' AND NOT v_simples THEN
      INSERT INTO ml.alarmes_guardados (evento) VALUES (p_evento);
      UPDATE ml.falhas_a_avisar SET guardada = true WHERE lote = v_lote;
    END IF;
    RETURN jsonb_build_object('canal', v_canal, 'nos_dois', v_dois, 'so_registro', false);
  END IF;
  IF a IS NULL THEN
    -- A coisa técnica que não é alarme: só o registro técnico; com ele desligado, o e-mail, como antes, para nada se perder.
    IF p_evento <> 'troca_modelo' AND (ml.aviso_e_tecnico(p_evento) OR ml.aviso_do_sistema(p_evento, p_detalhe)) THEN
      IF NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN RETURN '{"canal": "email", "nos_dois": false, "so_registro": false}'; END IF;
      -- As da lista técnica a ml.desviar_tecnico já grava; as outras (o plano e a análise que falharam) entram aqui.
      IF NOT ml.aviso_e_tecnico(p_evento) THEN
        v_det := left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 300);
        INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES (left(p_evento || ':' || v_det, 160), p_evento, v_det)
        ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
      END IF;
      RETURN c_registro;
    END IF;
    RETURN jsonb_build_object('canal', ml.canal_do_aviso(p_evento, p_detalhe), 'nos_dois', ml.aviso_nos_dois(p_evento, p_detalhe), 'so_registro', false);
  END IF;
  -- As mensagens que não saíram, ou podem não ter saído, em sequência: esperam 2 minutos sem outra (no máximo 10) e viram um
  -- aviso só, com a quantidade (ml.envios_para_avisar, pelo 22).
  IF p_evento IN ('envio_incerto', 'falha_no_envio') THEN
    IF COALESCE(p_detalhe, '') !~ '^juntos [0-9]{1,6} [0-9]{1,6}$' THEN
      INSERT INTO ml.envios_a_avisar (evento, missao_id) VALUES (p_evento, p_missao);
      RETURN c_registro;
    END IF;
    v_juntos := split_part(p_detalhe, ' ', 2)::integer + split_part(p_detalhe, ' ', 3)::integer;
  END IF;
  DELETE FROM ml.envios_a_avisar WHERE dito_em < now() - interval '30 days';
  DELETE FROM ml.alarmes WHERE voltou_em < now() - interval '90 days';
  DELETE FROM ml.alarmes_guardados WHERE dito_em < now() - interval '30 days';
  IF a->>'fase' = 'abre' THEN
    INSERT INTO ml.alarmes (chave, evento) VALUES (a->>'chave', p_evento)
    ON CONFLICT (chave) WHERE voltou_em IS NULL DO UPDATE SET vezes = ml.alarmes.vezes + 1, evento = EXCLUDED.evento,
      aberto_em = CASE WHEN EXCLUDED.evento = 'numero_caiu' THEN EXCLUDED.aberto_em ELSE ml.alarmes.aberto_em END RETURNING vezes INTO n;
    -- Já avisado, e ainda não voltou: não repete. Menos a falha nova que pode ter deixado alguém para trás (a
    -- ml.registrar_falha só a dá como nova uma vez, DEC-525) e o número que caiu (o 04 só avisa quando muda): sempre avisam.
    IF n > 1 AND p_evento NOT IN ('falha', 'numero_caiu') THEN RETURN c_registro; END IF;
  ELSIF a->>'fase' = 'fecha' THEN
    UPDATE ml.alarmes SET voltou_em = now() WHERE chave = a->>'chave' AND voltou_em IS NULL;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF p_evento = 'agenda_voltou' THEN UPDATE ml.registro_tecnico SET resolvido_em = now() WHERE chave = 'agenda_sem_ler' AND resolvido_em IS NULL; END IF;
    -- A volta do que o Jean nunca soube não vira aviso; o número e a IA avisam sempre (só mudam de verdade).
    IF n = 0 AND p_evento NOT IN ('numero_voltou', 'ia_destravou', 'ia_voltou') THEN RETURN c_registro; END IF;
  END IF;
  -- A falha, a que continua e a volta esperam na fila e saem pelo 01 (ml.avisos_da_rodada, DEC-540 e DEC-550).
  IF p_evento IN ('falha', 'falha_continua', 'falha_voltou') THEN
    -- A última notícia é sempre a certa (DEC-564): a volta encerra a falha que ainda não foi confirmada, e leva desde quando e o que ela pode
    -- ter deixado para trás; a falha nova encerra a volta que não saiu.
    IF p_evento = 'falha_voltou' THEN
      -- Desde a primeira vez da falha, e não de quando o aviso entrou na fila, ou desde o começo que ela herdou de uma volta encerrada.
      SELECT jsonb_build_object('de', LEAST(min(x.criado_em), min((x.volta->>'de')::timestamptz), (SELECT f.primeira_em FROM ml.falhas f
          WHERE f.resolvida_em > now() - interval '1 hour'
            AND left(ml.chave_da_falha(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END), 160) = a->>'chave'
          ORDER BY f.resolvida_em DESC, f.id DESC LIMIT 1)), 'ate', now()) INTO v_volta FROM ml.falhas_a_avisar x
      WHERE x.chave = a->>'chave' AND x.evento IN ('falha', 'falha_continua') AND x.criado_em >= v_aberto AND (x.dito_em IS NULL OR x.volta ? 'de') HAVING count(*) > 0;
    ELSE
      -- A volta que não chegou contava uma falha que ele não soube: o começo dela passa adiante, para a volta seguinte contar.
      SELECT jsonb_build_object('de', min((x.volta->>'de')::timestamptz)) INTO v_volta FROM ml.falhas_a_avisar x
      WHERE x.chave = a->>'chave' AND x.evento = 'falha_voltou' AND x.dito_em IS NULL AND x.substituida_em IS NULL AND x.volta ? 'de' HAVING count(*) > 0;
    END IF;
    UPDATE ml.falhas_a_avisar x SET substituida_em = now(), sem_aviso_em = COALESCE(x.sem_aviso_em, now())
    WHERE x.chave = a->>'chave' AND x.dito_em IS NULL AND x.substituida_em IS NULL AND (x.evento = 'falha_voltou') <> (p_evento = 'falha_voltou');
    INSERT INTO ml.falhas_a_avisar (evento, detalhe, fechou, chave, volta)
    VALUES (p_evento, left(COALESCE(p_detalhe, ''), 300), ml.como_fechou(p_evento, p_detalhe), a->>'chave', v_volta);
    DELETE FROM ml.falhas_a_avisar WHERE COALESCE(dito_em, sem_aviso_em) < now() - interval '30 days';
    RETURN c_registro;
  END IF;
  IF v_canal = 'whatsapp' THEN
    IF p_evento = 'numero_voltou' THEN UPDATE ml.alarmes_guardados SET dito_em = now() WHERE dito_em IS NULL; END IF;
  ELSIF p_evento <> 'numero_caiu' THEN
    -- O número dela fora do ar: o e-mail agora, e o WhatsApp junto do "o número voltou".
    INSERT INTO ml.alarmes_guardados (evento) SELECT p_evento FROM generate_series(1, LEAST(GREATEST(v_juntos, 1), 500));
  END IF;
  RETURN jsonb_build_object('canal', v_canal, 'nos_dois', true, 'so_registro', false);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.por_na_fila(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF COALESCE(p_evento, '') = '' THEN RETURN false; END IF;
  -- O que espera o resumo do dia fica guardado aqui mesmo, como no 30 (DEC-522).
  IF ml.guardar_para_o_resumo(p_evento, p_missao, p_detalhe) THEN RETURN true; END IF;
  IF NOT (ml.rota_com_fila(p_evento, p_detalhe, p_missao)->>'so_registro')::boolean THEN RETURN false; END IF;
  PERFORM ml.desviar_tecnico(p_evento, p_detalhe);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.por_na_fila(text, text, bigint) IS 'Workflows 09, 52, 62 e 75: põe o aviso na fila do envio confirmado (ou no resumo do dia) na mesma gravação que o marca como dado; falso, o workflow ainda chama o 30 (DEC-582, trava 167).';

CREATE OR REPLACE FUNCTION ml.efeito_da_falha(p_detalhe text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    -- Depois do trabalho feito, em qualquer workflow: o sinal e a devolução do resultado.
    WHEN no IN ('Anotar que rodou bem', 'Devolver o resultado') THEN NULL
    -- Um aviso ao Jean que não saiu.
    WHEN w IN ('20', '21', '22') AND no ~ '^Avisar' THEN 'aviso'
    -- Quem só existe para avisar o Jean (DEC-582): a agenda e as reuniões que vencem, os resumos, os lembretes, o CRM e os freios.
    WHEN w IN ('09', '31', '52', '62', '75') THEN 'aviso'
    WHEN w = '20' THEN CASE
      WHEN no IN ('Anotar a mensagem do aparelho', 'Mandar a confirmação (25)', 'Anotar o aviso do dia') THEN NULL
      WHEN no IN ('Responder (21)', 'Ordem do Jean (17)', 'Chamar a IA') THEN 'resposta'
      ELSE 'mensagem' END
    WHEN w = '21' THEN CASE WHEN no = 'Guardar a foto' THEN NULL ELSE 'resposta' END
    -- O envio: até a Evolution responder. Depois disso, a mensagem já saiu ou fica como envio incerto, com o aviso dela.
    WHEN w = '22' THEN CASE
      WHEN no IN ('Escrever de novo', 'Responder de novo (21)') THEN 'resposta'
      WHEN no IN ('Saiu pelo WhatsApp', 'Ler a resposta do envio', 'Marcar enviada', 'Retida na terceira', 'Retida', 'Ficou sem receber',
                  'Ver os envios presos', 'Ver se fiquei fora', 'Fiquei fora', 'Refazer os totais') THEN NULL
      ELSE 'envio' END
    -- A entrada de lead: até o evento ou a ficha ficar gravada.
    WHEN w = '90' THEN CASE WHEN no = 'Responder' THEN NULL ELSE 'lead' END
    WHEN w = '93' THEN CASE
      WHEN no IN ('Quais chats', 'Tem chat', 'Responder o chat (21)') THEN 'resposta'
      WHEN no IN ('Separar os avisos', 'Avisar o Jean', 'Ler as respostas', 'Separar as respostas', 'Avisar o Jean da resposta') THEN 'aviso'
      -- O "Ler as escaladas esperando" já marcou o lembrete no banco (lembrada_em, espera_em): se ele se perde daqui em diante, o das
      -- retidas não volta, e o do dia só amanhã.
      WHEN no IN ('Separar os lembretes', 'Avisar o Jean do lembrete') THEN 'aviso'
      -- Depois de o Jean ser avisado do lead; e a leitura das escaladas, que ao falhar desfaz a marca e volta no minuto seguinte.
      WHEN no IN ('Confirmar os leads avisados', 'Ler as escaladas esperando') THEN NULL
      ELSE 'lead' END
    WHEN w = '95' THEN CASE WHEN no ~ '^(Responder|Recusar)' OR no = 'Parar com alerta (e-mail)' THEN NULL ELSE 'lead' END
    WHEN w = '98' THEN CASE
      WHEN no ~ '^Recusar' OR no IN ('Responder (desligado)', 'Responder (limite)', 'Avisar o teto', 'Avisar o teto do dia (30)',
                                     'O contato falhou', 'Foi falha',
                                     -- O site perguntando se a conversa está no ar (DEC-541): ninguém escreveu nada ainda.
                                     'Ver se está no ar', 'Responder (estado)') THEN NULL
      WHEN no IN ('', 'Webhook (chat do site)', 'Conferir o pedido', 'Qual caminho', 'Registrar a mensagem', 'Como foi a mensagem',
                  'Montar o contato', 'Gravar o contato', 'Parar com alerta (banco)', 'Parar com alerta (contato)') THEN 'lead'
      ELSE 'resposta' END
    -- O 92 (o negócio lê o andamento) e o 94 (a saída, que tenta de novo por 7 dias) não recebem lead nem respondem a ninguém.
  END
  FROM (SELECT substring(COALESCE(p_detalhe, '') FROM '^([0-9]{2}) - ') AS w,
               btrim(replace(COALESCE(substring(p_detalhe FROM '\)(?: [0-9]+ vezes)?,? no nó (.*)$'), ''), '?', '')) AS no) d;
$fn$;

CREATE OR REPLACE FUNCTION ml.resumo_nao_saiu(p_tipo text, p_criado timestamptz, p_tentativas integer, p_agora timestamptz)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O 30 anota o resumo quando um canal aceita (ml.registrar_aviso). Sem isso em 15 minutos, o 31 parou no meio ou o envio falhou.
  SELECT p_tentativas < 3 AND p_criado <= p_agora - interval '15 minutes'
     AND NOT EXISTS (SELECT 1 FROM ml.avisos a WHERE a.evento = p_tipo AND a.enviado_em >= p_criado);
$fn$;
COMMENT ON FUNCTION ml.resumo_nao_saiu(text, timestamptz, integer, timestamptz) IS 'A ml.resumos_a_mandar: o resumo pedido há 15 minutos ou mais que nenhum canal aceitou, até 3 vezes (DEC-582).';

CREATE OR REPLACE FUNCTION ml.resumos_a_mandar(p_agora timestamp with time zone DEFAULT now())
RETURNS TABLE(tipo text, detalhe text, frases jsonb)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_agora timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
  v_dia date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_dow int := extract(isodow FROM (p_agora AT TIME ZONE 'America/Sao_Paulo'))::int;
  v_dados jsonb;
  v_chegou jsonb;
  v_chat jsonb;
  v_novas jsonb;
BEGIN
  DELETE FROM ml.resumos WHERE criado_em < p_agora - interval '90 days';
  IF v_dow = 5 AND v_agora::time >= time '17:40' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_semana') THEN
    v_dados := ml.resumo_da_semana(v_dia);
    -- Como chegaram, pela boca deles, na semana (DEC-455): por marca, a contagem, quantas batem com o link e a "outra".
    v_chegou := ml.como_chegou_da_semana(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    -- Os leads do site da RXSync, da semana e dos 30 dias (DEC-534).
    IF ml.touch_point_ligado('rxsync.funil') THEN v_dados := v_dados || jsonb_build_object('funil', ml.funil_da_rxsync(v_dia)); END IF;
    INSERT INTO ml.resumos AS r (tipo, dia, dados, criado_em) VALUES ('resumo_semana', v_dia, v_dados, p_agora)
      ON CONFLICT (tipo, dia) DO UPDATE SET dados = EXCLUDED.dados, criado_em = EXCLUDED.criado_em, tentativas = r.tentativas + 1
      WHERE ml.resumo_nao_saiu(r.tipo, r.criado_em, r.tentativas, p_agora);
    IF FOUND THEN
      tipo := 'resumo_semana'; detalhe := v_dados::text; frases := ml.frases_da_semana(v_dia);
      RETURN NEXT;
    END IF;
  END IF;
  IF v_dow BETWEEN 1 AND 5 AND v_agora::time >= time '17:50' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_dia') THEN
    v_dados := ml.resumo_do_dia(v_dia);
    IF ml.touch_point_ligado('geral.melhorias') THEN v_dados := v_dados || jsonb_build_object('melhorias', ml.melhorias_do_dia(v_dia)); END IF;
    -- Como chegaram, pela boca deles, hoje (DEC-455): por marca, quantos disseram cada fonte.
    v_chegou := ml.como_chegou_do_dia(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    -- O chat do site da AVX (DEC-456, DEC-502): as conversas e quantas deixaram o contato, só com conversa no dia.
    v_chat := ml.chat_site_do_dia(v_dia);
    IF COALESCE((v_chat->>'conversas')::int, 0) > 0 THEN v_dados := v_dados || jsonb_build_object('chat_site', v_chat); END IF;
    -- Com o resumo da semana desligado, os leads do site vão no do dia da sexta (DEC-534).
    IF v_dow = 5 AND ml.touch_point_ligado('rxsync.funil') AND NOT ml.touch_point_ligado('geral.resumo_semana') THEN
      v_dados := v_dados || jsonb_build_object('funil', ml.funil_da_rxsync(v_dia));
    END IF;
    INSERT INTO ml.resumos AS r (tipo, dia, dados, criado_em) VALUES ('resumo_dia', v_dia, v_dados, p_agora)
      ON CONFLICT (tipo, dia) DO UPDATE SET dados = EXCLUDED.dados, criado_em = EXCLUDED.criado_em, tentativas = r.tentativas + 1
      WHERE ml.resumo_nao_saiu(r.tipo, r.criado_em, r.tentativas, p_agora);
    IF FOUND THEN
      -- O que saiu da hora (DEC-522, trava 155) vai junto, agrupado, e fica marcado; só conta como dito quando o 30 anota
      -- o aviso (a ml.registrar_aviso). Os nomes vão só ao 30, nunca à ml.resumos, que guarda números.
      UPDATE ml.avisos_do_resumo SET resumo_em = now() WHERE dito_em IS NULL;
      v_novas := ml.novidades_do_resumo();
      IF (v_novas->>'total')::int > 0 THEN v_dados := v_dados || jsonb_build_object('novidades', v_novas); END IF;
      tipo := 'resumo_dia'; detalhe := v_dados::text; frases := '[]'::jsonb;
      RETURN NEXT;
    END IF;
  END IF;
END
$fn$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
