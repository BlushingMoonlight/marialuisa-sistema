-- 361_menos_avisos.sql
-- O que é: o mínimo de avisos ao Jean (DEC-626; travas 76, 83, 155 e 167).
--   1. Um canal só por alarme (ml.canal_do_alarme): o WhatsApp, quando alguém pode ter ficado para trás ou a IA parou; o e-mail de emergência, só com o
--      número, o n8n ou o banco dela fora, ou a cópia do banco atrasada; o resto, só o registro técnico. A volta só avisa se a queda foi avisada.
--   2. O registro técnico guarda também o que deixou de sair (a agenda, os textos, o parecer, as rotinas do GitHub, a troca de modelo).
--   3. Deixam de sair: a carga do CRM, a conta apagada no teste, quem ficou sem a primeira mensagem, o lead em aberto no fim da missão, o mini teste e
--      os casos de cliente que ela já resolve (a cobrança do dia, quem parou de usar, o cadastro parado e o teste acabando).
--      A ficha da AVX gravada deixa de mandar o e-mail: a mensagem, o telefone e o e-mail inteiros vão no aviso do lead novo.
--   4. O evento aviso.negocio, da RXSync: a lista fechada de treze avisos, na fila do envio confirmado, sem repetir em 24 horas o mesmo da mesma clínica pela mesma causa.
--      A clínica que quer cancelar ou está sem o WhatsApp, e a quem ela não pode escrever, chega ao Jean pela mesma fila.
--   5. A prova de que o 95 voltou deixa de ser o e-mail da ficha gravada, que saiu.
-- As funções recriadas saem da versão que vale, só com o que está dito acima.
-- Quem usa: o 01, o 22, o 30, o 34, o 90 e o 93. Pode rodar de novo: sim. Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
-- 1. O canal de cada alarme.
CREATE OR REPLACE FUNCTION ml.canal_do_alarme(p_evento text, p_detalhe text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    -- Quando ela não pode avisar pelo WhatsApp (o número, o n8n ou o banco fora), e a cópia do banco: o e-mail de emergência.
    WHEN p_evento IN ('numero_caiu', 'numero_fora', 'numero_voltou', 'numero_trocado', 'troca_falhou', 'fora_do_ar', 'banco_voltou',
                      'copia_com_problema', 'copia_em_dia')
      OR (p_evento = 'falha' AND COALESCE(p_detalhe, '') LIKE '% e o banco não respondeu)%') THEN 'email'
    -- O técnico sem ninguém para trás: só o registro técnico. A troca de modelo e o parecer se leem no Projeto.
    WHEN p_evento IN ('agenda_sem_ler', 'agenda_voltou', 'textos_faltando', 'textos_voltaram', 'parecer_nao_saiu', 'acao_falhou', 'acao_voltou',
                      'ia_claude_falhou', 'troca_modelo')
      OR (p_evento IN ('falha', 'falha_continua', 'falha_voltou') AND COALESCE(p_detalhe, '') NOT LIKE 'juntas [%' AND ml.efeito_da_falha(p_detalhe) IS NULL) THEN 'registro'
    -- Alguém pode ter ficado para trás, a IA parou ou alguém manda demais.
    ELSE 'whatsapp' END;
$fn$;
COMMENT ON FUNCTION ml.canal_do_alarme(text, text) IS 'Por onde vai o alarme do sistema (DEC-626): whatsapp, email (a emergência) ou registro (só o registro técnico). Um canal só.';
-- O nome é de antes: hoje só diz se a falha pode ter deixado alguém para trás. Nada mais vai pelos dois canais.
CREATE OR REPLACE FUNCTION ml.aviso_nos_dois(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_evento, '') IN ('falha', 'falha_continua', 'falha_voltou') AND ml.efeito_da_falha(p_detalhe) IS NOT NULL;
$fn$;
COMMENT ON FUNCTION ml.aviso_nos_dois(text, text) IS 'A falha pode ter deixado alguém para trás (DEC-525). O nome é de quando ela ia pelos dois canais; desde a DEC-626, todo aviso vai por um só.';
CREATE OR REPLACE FUNCTION ml.rota_do_aviso(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL::bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a jsonb := ml.alarme_do_aviso(p_evento, p_detalhe); v_canal text := ml.canal_do_aviso(); v_det text; n integer; v_destino text := ml.canal_do_alarme(p_evento, p_detalhe);
  v_lote uuid; v_so_email boolean; v_simples boolean; v_volta jsonb;
  v_aberto timestamptz := (SELECT x.aberto_em FROM ml.alarmes x WHERE x.chave = a->>'chave' AND x.voltou_em IS NULL);
  c_registro CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  -- O aviso já junto (ml.avisos_da_rodada) e o da falha com o banco fora, que o 01 manda direto: saem agora, sem esperar outra.
  -- Desde a DEC-559, também o de qualquer evento que já veio da fila, com o lote.
  IF ml.lote_do_aviso(p_detalhe) IS NOT NULL OR (p_evento IN ('falha', 'falha_continua', 'falha_voltou') AND p_detalhe LIKE 'juntas [%') OR (p_evento = 'falha' AND p_detalhe LIKE '% e o banco não respondeu)%') THEN
    v_lote := ml.lote_do_aviso(p_detalhe);
    SELECT bool_or(x.so_email) INTO v_so_email FROM ml.falhas_a_avisar x WHERE x.lote = v_lote;
    -- A notícia seguinte do mesmo problema já a encerrou: não sai (DEC-559).
    -- O que junta várias falhas só deixa de sair se todas foram encerradas (DEC-564).
    IF EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.lote = v_lote HAVING bool_and(x.substituida_em IS NOT NULL)) THEN
      UPDATE ml.falhas_a_avisar SET pego_em = NULL WHERE lote = v_lote;
      RETURN c_registro;
    END IF;
    -- O WhatsApp de uma tentativa anterior pode ter saído: agora, só o e-mail, que não repete (DEC-550).
    IF v_so_email THEN RETURN '{"canal": "email", "nos_dois": false, "so_registro": false}'; END IF;
    -- As perguntas antigas não são alarme: vão pelo WhatsApp, com o e-mail só de reserva, como sempre.
    -- E os avisos com confirmação que não são alarme (o lembrete, a reunião vencida...), também (DEC-582).
    v_simples := p_evento = 'conferir_resposta' OR EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.lote = v_lote
                   AND ml.aviso_com_confirmacao(x.evento) AND ml.alarme_do_aviso(x.evento, x.detalhe) IS NULL);
    IF v_simples THEN v_canal := ml.canal_do_aviso(p_evento, p_detalhe);
    ELSIF v_destino = 'email' THEN v_canal := 'email'; END IF;
    IF v_canal = 'whatsapp' THEN
      -- A partir daqui o WhatsApp pode sair: se nada mais for dito, vale como envio incerto.
      UPDATE ml.falhas_a_avisar SET mandando_em = now() WHERE lote = v_lote;
    END IF;
    RETURN jsonb_build_object('canal', v_canal, 'nos_dois', false, 'so_registro', false);
  END IF;
  IF a IS NULL THEN
    -- A coisa técnica que não é alarme: só o registro técnico, também com o geral.avisos_de_negocio desligado (DEC-626).
    IF ml.aviso_e_tecnico(p_evento) OR ml.aviso_do_sistema(p_evento, p_detalhe) THEN
      -- As da lista técnica a ml.desviar_tecnico já grava; as outras entram aqui.
      IF NOT ml.aviso_e_tecnico(p_evento) THEN
        v_det := left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 300);
        INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES (left(p_evento || ':' || v_det, 160), p_evento, v_det)
        ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
      END IF;
      RETURN c_registro;
    END IF;
    RETURN jsonb_build_object('canal', ml.canal_do_aviso(p_evento, p_detalhe), 'nos_dois', false, 'so_registro', false);
  END IF;
  -- As mensagens que não saíram, ou podem não ter saído, em sequência: esperam 2 minutos sem outra (no máximo 10) e viram um
  -- aviso só, com a quantidade (ml.envios_para_avisar, pelo 22).
  IF p_evento IN ('envio_incerto', 'falha_no_envio') THEN
    IF COALESCE(p_detalhe, '') !~ '^juntos [0-9]{1,6} [0-9]{1,6}$' THEN
      INSERT INTO ml.envios_a_avisar (evento, missao_id) VALUES (p_evento, p_missao);
      RETURN c_registro;
    END IF;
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
    -- A volta do que o Jean nunca soube não vira aviso, também a do número e a da IA (DEC-626).
    IF n = 0 THEN RETURN c_registro; END IF;
  END IF;
  -- O alarme abriu ou fechou acima, para o vigia saber o que está aberto; o técnico sem ninguém para trás para aqui.
  IF v_destino = 'registro' THEN RETURN c_registro; END IF;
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
  -- O que antes ficava guardado para a volta do número (DEC-536) já foi por e-mail: não se repete (DEC-626).
  IF p_evento = 'numero_voltou' THEN UPDATE ml.alarmes_guardados SET dito_em = now() WHERE dito_em IS NULL; END IF;
  RETURN jsonb_build_object('canal', CASE WHEN v_destino = 'email' THEN 'email' ELSE v_canal END, 'nos_dois', false, 'so_registro', false);
END
$fn$;
CREATE OR REPLACE FUNCTION ml.rota_com_fila(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL::bigint)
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
  -- A volta que não vai ao Jean também encerra o que ainda esperava na fila: o lembrete de que o número está fora não sai com ele no ar.
  IF a->>'fase' = 'fecha' AND (r->>'so_registro')::boolean AND p_evento <> 'falha_voltou' AND COALESCE(p_detalhe, '') NOT LIKE 'juntas [%' THEN
    UPDATE ml.falhas_a_avisar x SET substituida_em = now(), sem_aviso_em = now() WHERE x.chave = a->>'chave' AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL;
  END IF;
  -- O que já veio da fila, o que não vai ao Jean, o que não é alarme e a falha (que a ml.rota_do_aviso já põe na fila) seguem a rota.
  IF p_detalhe LIKE 'juntas [%' OR (r->>'so_registro')::boolean OR p_evento IN ('falha', 'falha_continua', 'falha_voltou') OR (a IS NULL AND NOT v_velhas AND NOT ml.aviso_com_confirmacao(p_evento))
     OR ml.aviso_so_informa(p_evento, p_missao, p_detalhe) OR NOT ml.aviso_vai_agora(p_evento, p_missao) THEN RETURN r; END IF;
  IF a->>'fase' IN ('abre', 'fecha') THEN
    -- A queda que ainda não tinha nem começado a sair: a volta encerra as duas, e o Jean não recebe nada (DEC-626).
    IF a->>'fase' = 'fecha' AND EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.chave = a->>'chave' AND x.criado_em >= v_aberto)
       AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.chave = a->>'chave' AND x.criado_em >= v_aberto
                         AND (x.dito_em IS NOT NULL OR x.tentativas > 0)) THEN
      UPDATE ml.falhas_a_avisar x SET substituida_em = now(), sem_aviso_em = COALESCE(x.sem_aviso_em, now())
      WHERE x.chave = a->>'chave' AND x.criado_em >= v_aberto AND x.substituida_em IS NULL;
      RETURN '{"canal": "email", "nos_dois": false, "so_registro": true}';
    END IF;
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
  INSERT INTO ml.falhas_a_avisar (evento, detalhe, missao_id, chave, volta)
  VALUES (p_evento, left(COALESCE(p_detalhe, ''), 8000), p_missao, COALESCE(a->>'chave', p_evento), v_volta);
  RETURN '{"canal": "email", "nos_dois": false, "so_registro": true}';
END
$fn$;
-- 2. O registro técnico.
CREATE OR REPLACE FUNCTION ml.aviso_e_tecnico(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_evento, '') IN ('falha', 'falha_continua', 'falha_voltou', 'ia_claude_falhou', 'ia_reserva', 'ia_voltou',
    'agenda_sem_ler', 'comandos_demais', 'audio_sem_arquivo', 'chat_site_teto',
    -- O que deixou de ir ao Jean (DEC-626), e a volta de cada um; a carga do CRM, só a que não anda (a ml.desviar_tecnico confere).
    'agenda_voltou', 'textos_faltando', 'textos_voltaram', 'parecer_nao_saiu', 'acao_falhou', 'acao_voltou', 'troca_modelo', 'carga_do_crm');
$fn$;
CREATE OR REPLACE FUNCTION ml.desviar_tecnico(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_det text := left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 300); v_chave text;
BEGIN
  -- O aviso que junta várias falhas: cada uma já entrou no registro (DEC-540).
  IF p_detalhe LIKE 'juntas [%' THEN RETURN false; END IF;
  IF NOT ml.aviso_e_tecnico(p_evento) THEN RETURN false; END IF;
  v_chave := CASE WHEN p_evento IN ('falha', 'falha_continua', 'falha_voltou') THEN ml.chave_da_falha(v_det)
                  WHEN p_evento IN ('ia_claude_falhou', 'ia_reserva', 'ia_voltou') THEN 'ia'
                  WHEN p_evento IN ('agenda_sem_ler', 'agenda_voltou') THEN 'agenda_sem_ler'
                  WHEN p_evento IN ('textos_faltando', 'textos_voltaram') THEN 'textos_faltando'
                  WHEN p_evento IN ('acao_falhou', 'acao_voltou') THEN left('acao:' || split_part(v_det, ' ', 1), 160)
                  ELSE p_evento END;
  -- O que não tem aviso de volta (o erro do Claude, a agenda sem ler, o vigia dos comandos, o áudio sem o arquivo, o
  -- teto do dia do chat do site) se dá por resolvido depois de 7 dias sem repetir.
  UPDATE ml.registro_tecnico SET resolvido_em = now()
  WHERE resolvido_em IS NULL AND ultima_em < now() - interval '7 days'
    AND evento IN ('ia_claude_falhou', 'agenda_sem_ler', 'comandos_demais', 'audio_sem_arquivo', 'chat_site_teto',
                   'parecer_nao_saiu', 'troca_modelo');
  IF p_evento IN ('falha_voltou', 'ia_voltou', 'agenda_voltou', 'textos_voltaram', 'acao_voltou')
     OR (p_evento = 'carga_do_crm' AND v_det NOT LIKE '%"parada": true%') THEN
    UPDATE ml.registro_tecnico SET resolvido_em = now(), ultima_em = now() WHERE chave = v_chave AND resolvido_em IS NULL;
  ELSE
    INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES (v_chave, p_evento, v_det)
    ON CONFLICT (chave) WHERE resolvido_em IS NULL
    DO UPDATE SET evento = EXCLUDED.evento, detalhe = EXCLUDED.detalhe, vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
  END IF;
  DELETE FROM ml.registro_tecnico WHERE resolvido_em < now() - interval '90 days';
  RETURN true;
END
$fn$;
-- 3. O que deixa de ir ao Jean.
CREATE OR REPLACE FUNCTION ml.aviso_so_informa(p_evento text, p_missao bigint, p_detalhe text)
RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_pref text; d jsonb; v_esc bigint;
BEGIN
  -- O alarme do sistema e o que vai pelos dois canais têm o caminho deles (DEC-300, DEC-341, DEC-514, DEC-519).
  IF ml.aviso_do_sistema(p_evento, p_detalhe) OR ml.aviso_nos_dois(p_evento, p_detalhe) THEN RETURN false; END IF;
  -- O "me avise na hora" que o Jean pediu na missão traz também o que só informa.
  v_pref := (SELECT ml.simplificar(p.preferencia) FROM ml.avisos_preferencias p WHERE p.missao_id = p_missao);
  IF v_pref ~ '\mna hora\M' AND v_pref !~ '\m(nao|nem|nada|sem|so|apenas)\M' THEN RETURN false; END IF;
  -- Saíram com a DEC-626: a carga do CRM, quem apagou a conta no teste (está no CRM) e quem ficou sem a primeira mensagem no fim da missão.
  IF p_evento IN ('abertura_adiada', 'esquecido', 'carga_do_crm', 'conta_apagada', 'sem_receber') THEN RETURN true; END IF;
  -- Só o retorno preso, que espera o Jean soltar; quem parou de responder, a retomada que acabou e o lead em aberto no fim da missão, não.
  IF p_evento = 'fim_dos_retornos' THEN
    BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN false; END;
    RETURN jsonb_typeof(d) = 'object' AND COALESCE(d->>'preso', '') IN ('', 'retomada_desmentida');
  END IF;
  -- A escalada que nasceu só de resposta automática não avisa na hora: enquanto esperar, entra no lembrete do dia (ml.escaladas_para_lembrar).
  IF p_evento = 'escalada' THEN
    RETURN ml.escalada_so_automatica(substring(p_detalhe FROM '^escalada ([0-9]{1,9}) ')::bigint);
  END IF;
  IF p_evento NOT IN ('contato_respondeu', 'pergunta_ao_jean', 'resposta_retida', 'retomada') THEN RETURN false; END IF;
  -- Daqui em diante, o detalhe é o JSON do banco; o que não se lê sai.
  BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN false; END;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
  IF p_evento = 'contato_respondeu' THEN
    -- Só com ela seguindo a conversa; quem ficou sem resposta sai na hora.
    RETURN COALESCE(d->>'contato', '') ~ '^[0-9]{1,18}$' AND COALESCE(d->>'parada', '') = '' AND COALESCE(d->>'sem_resposta', '') <> 'true';
  ELSIF p_evento = 'retomada' THEN
    -- O que ela já resolve com a clínica (DEC-626): a cobrança do dia, quem parou de usar, o cadastro parado e o teste acabando. O cancelamento e o
    -- WhatsApp caído continuam na hora. O mini teste também não avisa.
    IF COALESCE(d->>'gatilho', '') IN ('cobranca.atrasada', 'cliente.parou', 'onboarding.parado', 'teste.acabando', 'mini_teste.concluido') THEN RETURN true; END IF;
    -- A segunda novidade sobre um lead que já foi avisado (o lead novo é sempre na hora); o caso de cliente, na hora.
    RETURN COALESCE(d->>'gatilho', '') IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado', 'cliente.golive')
       AND EXISTS (SELECT 1 FROM ml.touch_points t WHERE t.nome = 'geral.lead_novo' AND t.ligado AND t.construido);
  END IF;
  -- A retida que já teve o texto pronto ou a frase do roteiro no lugar não espera o Jean.
  IF p_evento = 'resposta_retida' AND (COALESCE(btrim(d->>'resposta_pronta'), '') <> '' OR COALESCE(btrim(d->>'frase_roteiro'), '') <> '') THEN RETURN true; END IF;
  v_esc := CASE WHEN COALESCE(d->>'escalada', '') ~ '^[0-9]{1,18}$' THEN (d->>'escalada')::bigint END;
  RETURN ml.escalada_so_automatica(v_esc);
END
$fn$;
CREATE OR REPLACE FUNCTION ml.por_na_fila(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL::bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF COALESCE(p_evento, '') = '' THEN RETURN false; END IF;
  -- O que só informa não sai (DEC-616).
  IF ml.aviso_so_informa(p_evento, p_missao, p_detalhe) THEN PERFORM ml.desviar_tecnico(p_evento, p_detalhe); RETURN true; END IF;
  IF NOT (ml.rota_com_fila(p_evento, p_detalhe, p_missao)->>'so_registro')::boolean THEN RETURN false; END IF;
  PERFORM ml.desviar_tecnico(p_evento, p_detalhe);
  RETURN true;
END
$fn$;
-- O mini teste fica anotado, sem os dados da pessoa e sem aviso, e não conta como o aviso dela: se depois vier o cadastro, ele avisa.
CREATE OR REPLACE FUNCTION ml.anotar_lead_novo(p_marca text, p_entrada text, p_pessoa text, p_nome text, p_numero text, p_empresa text, p_origem text, p_frase text, p_ela_chama boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_chave text; v_frase text := ml.texto_curto(p_frase, CASE WHEN p_marca = 'avx' AND p_entrada = 'formulario' THEN 5000 ELSE 200 END); v_hash text;
BEGIN
  IF p_marca NOT IN ('rxsync', 'avx') OR p_entrada IS NULL OR COALESCE(p_pessoa, '') = '' THEN RETURN false; END IF;
  v_chave := encode(sha256(convert_to(p_marca || ':' || p_pessoa, 'UTF8')), 'hex');
  PERFORM pg_advisory_xact_lock(hashtext('lead_novo:' || v_chave));
  IF EXISTS (SELECT 1 FROM ml.leads_novos l WHERE l.chave = v_chave AND l.recebido_em > now() - interval '24 hours'
               AND (l.entrada <> 'mini_teste' OR p_entrada = 'mini_teste'))
     -- A ficha nova da AVX com outra mensagem avisa também: sem o e-mail (DEC-626), o Jean não a leria em lugar nenhum.
     AND NOT (p_marca = 'avx' AND p_entrada = 'formulario' AND btrim(COALESCE(p_frase, '')) ~ '\s'
              -- O chat do site repete a mesma conversa: um aviso só.
              AND COALESCE(p_origem, '') NOT LIKE 'chat do site%') THEN
    RETURN false;
  END IF;
  IF p_marca = 'avx' AND p_entrada = 'formulario' THEN
    -- A mesma ficha mandada de novo na mesma hora (o botão tocado duas vezes): um aviso só.
    v_hash := encode(sha256(convert_to(v_chave || ':' || lower(COALESCE(v_frase, '')), 'UTF8')), 'hex');
    IF EXISTS (SELECT 1 FROM ml.leads_novos l WHERE l.chave = v_chave AND l.frase_hash = v_hash AND l.recebido_em > now() - interval '1 hour') THEN RETURN false; END IF;
  END IF;
  IF p_entrada = 'mini_teste' THEN
    INSERT INTO ml.leads_novos (marca, entrada, chave, ela_chama, avisado_em) VALUES (p_marca, p_entrada, v_chave, COALESCE(p_ela_chama, false), now());
    RETURN true;
  END IF;
  INSERT INTO ml.leads_novos (marca, entrada, chave, nome, final, empresa, origem, frase, frase_hash, ela_chama)
  VALUES (p_marca, p_entrada, v_chave,
          ml.texto_curto(substring(regexp_replace(COALESCE(p_nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
          NULLIF(right(regexp_replace(COALESCE(p_numero, ''), '[^0-9]', '', 'g'), 4), ''),
          ml.texto_curto(p_empresa, 80), ml.texto_curto(p_origem, 80), v_frase, v_hash, COALESCE(p_ela_chama, false));
  RETURN true;
EXCEPTION WHEN others THEN
  RAISE WARNING 'lead novo não anotado: %', SQLSTATE;
  RETURN false;
END
$fn$;
-- A mensagem inteira da ficha da AVX e os campos do formulário dela vão no aviso do lead novo, no lugar do e-mail; saem da fila com o resto, depois do aviso.
ALTER TABLE ml.leads_novos DROP CONSTRAINT IF EXISTS leads_novos_frase_check;
ALTER TABLE ml.leads_novos ADD CONSTRAINT leads_novos_frase_check CHECK (length(frase) BETWEEN 1 AND 5000);
-- O telefone e o e-mail inteiros da ficha também, como o e-mail levava: com ela desligada ou com quem pediu para sair, não ficam em mais lugar nenhum.
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS telefone text CHECK (telefone ~ '^[0-9]{8,20}$');
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS ficha boolean NOT NULL DEFAULT false;
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS dados jsonb;
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS frase_hash text CHECK (frase_hash ~ '^[0-9a-f]{64}$');
COMMENT ON COLUMN ml.leads_novos.dados IS 'O nome inteiro, a cidade e o assunto da ficha da AVX, só até o aviso ao Jean sair (DEC-626).';
COMMENT ON COLUMN ml.leads_novos.frase_hash IS 'O resumo da mensagem da ficha da AVX, com a pessoa: a mesma ficha mandada duas vezes na mesma hora é um aviso só (DEC-626).';
COMMENT ON COLUMN ml.leads_novos.telefone IS 'O telefone inteiro de quem mandou a ficha da AVX, só até o aviso ao Jean sair (DEC-626). Nas outras entradas, vazio.';
COMMENT ON COLUMN ml.leads_novos.ficha IS 'Veio pela ficha do site da AVX (o 95): o aviso vai inteiro, fora do resumo (DEC-626).';

CREATE OR REPLACE FUNCTION ml.lead_avisado_sem_email()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.avisado_em IS NOT NULL THEN NEW.email := NULL; NEW.telefone := NULL; NEW.dados := NULL; END IF;
  RETURN NEW;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.por_que_nao_chama(p_marca text, p_chave text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE ml.chave_do_lead(p_marca, b.numero_hmac) = p_chave)
      OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.estado = 'saiu' AND k.numero_hmac IS NOT NULL AND ml.chave_do_lead(p_marca, k.numero_hmac) = p_chave) THEN 'saiu'
    WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE ml.chave_do_lead(p_marca, n.numero_hmac) = p_chave) THEN 'nao_responder'
    WHEN (SELECT g.parado FROM ml.estado_geral g WHERE g.id) THEN 'parado'
    WHEN NOT ml.touch_point_ligado('avx.ficha') THEN 'desligada'
    ELSE 'outro' END;
$fn$;
COMMENT ON FUNCTION ml.por_que_nao_chama(text, text) IS 'Por que ela não chama quem mandou a ficha da AVX, para o aviso ao Jean dizer a verdade (DEC-626).';

CREATE OR REPLACE FUNCTION ml.lead_passou_do_teto(p_lead bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- As fichas da AVX contam à parte (DEC-626): a partir da 11ª da hora, vão juntas, com os dados de cada uma.
  SELECT COALESCE((SELECT count(*) >= 10 FROM ml.leads_novos x
                   WHERE x.marca = l.marca AND x.ficha = l.ficha AND x.id < l.id AND x.recebido_em > l.recebido_em - interval '1 hour'), false)
  FROM ml.leads_novos l WHERE l.id = p_lead;
$fn$;

CREATE OR REPLACE FUNCTION ml.espera_do_lead(p_ficha boolean, p_tentativas integer)
RETURNS interval
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A ficha da AVX só existe na fila: 10 minutos, 30, 1 hora, e depois de 3 em 3, por cerca de 33 horas. Os outros, de 10 em 10 minutos.
  SELECT CASE WHEN NOT p_ficha OR p_tentativas <= 1 THEN interval '10 minutes' WHEN p_tentativas = 2 THEN interval '30 minutes' WHEN p_tentativas = 3 THEN interval '1 hour' ELSE interval '3 hours' END;
$fn$;
COMMENT ON FUNCTION ml.espera_do_lead(boolean, integer) IS 'Quanto esperar para tentar de novo o aviso de um lead, pelas tentativas já feitas (DEC-626).';
-- A ficha que não chegou ao Jean em nenhum canal, em cerca de 33 horas: a conta fica no registro técnico, sem dado da pessoa.
CREATE OR REPLACE FUNCTION ml.ficha_sem_aviso(p_quantas integer)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  INSERT INTO ml.registro_tecnico (chave, evento, detalhe, vezes) VALUES ('ficha_sem_aviso', 'ficha_sem_aviso', 'Ficha da AVX que não chegou ao Jean em 33 horas', p_quantas)
  ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET vezes = ml.registro_tecnico.vezes + EXCLUDED.vezes, ultima_em = now();
$fn$;
COMMENT ON FUNCTION ml.ficha_sem_aviso(integer) IS 'Conta no registro técnico a ficha da AVX que acabou as tentativas sem chegar ao Jean (DEC-626).';

CREATE OR REPLACE FUNCTION ml.leads_para_avisar()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l ml.leads_novos; g record; v jsonb := '[]'; v_vez jsonb; v_nao text; v_ids bigint[]; v_tam integer; v_fichas jsonb;
BEGIN
  -- Uma rodada por vez: duas rodadas do 93 juntas mandariam o mesmo resumo duas vezes.
  PERFORM pg_advisory_xact_lock(hashtext('leads_para_avisar'));
  DELETE FROM ml.leads_novos WHERE recebido_em < now() - interval '30 days';
  -- O evento que chegou depois de o 93 trabalhar os eventos desta rodada: a mesma conferência, pelo número (DEC-513). O chat
  -- de agora segue com a resposta. Um erro aqui nunca segura o aviso.
  BEGIN
    UPDATE ml.leads_novos n SET ja_em_conversa = true
    FROM ml.api_eventos e
    WHERE n.avisado_em IS NULL AND n.ela_chama AND NOT n.ja_em_conversa AND e.estado = 'a_trabalhar' AND e.marca = n.marca
      AND e.telefone_hmac IS NOT NULL AND ml.entrada_do_lead(e.marca, e.tipo) IS NOT NULL
      AND ml.chave_do_lead(e.marca, e.telefone_hmac) = n.chave AND ml.em_conversa_na_marca(e.marca, e.telefone_hmac)
      AND (e.tipo <> 'chat.iniciado' OR LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em) < now() - interval '1 hour');
  EXCEPTION WHEN others THEN
    RAISE WARNING 'lead em conversa sem conferir: %', SQLSTATE;
  END;
  FOR l IN SELECT * FROM ml.leads_novos WHERE avisado_em IS NULL AND (reservado_em IS NULL OR reservado_em < now() - ml.espera_do_lead(ficha, tentativas))
           ORDER BY id LIMIT 500 FOR UPDATE SKIP LOCKED LOOP
    -- O lead do resumo vai com o grupo (parte 3).
    CONTINUE WHEN l.resumo_de IS NOT NULL;
    IF l.tentativas >= (CASE WHEN l.ficha THEN 14 ELSE 5 END) THEN
      IF l.ficha THEN PERFORM ml.ficha_sem_aviso(1); END IF;
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE id = l.id;
      CONTINUE;
    END IF;
    -- Passou do teto: vai no resumo (parte 2).
    CONTINUE WHEN COALESCE(ml.lead_passou_do_teto(l.id), false);
    -- O evento da ficha ainda não foi trabalhado: só depois se sabe se ela chama (DEC-626).
    CONTINUE WHEN l.ficha AND l.recebido_em > now() - interval '10 minutes' AND EXISTS (SELECT 1 FROM ml.api_eventos e WHERE e.marca = l.marca AND e.estado = 'a_trabalhar'
      AND e.telefone_hmac IS NOT NULL AND ml.chave_do_lead(e.marca, e.telefone_hmac) = l.chave);
    -- A vez da entrada aberta da mesma pessoa e marca fica presa ao lead que avisa sozinho: o aviso do começo dela não
    -- sai de novo (DEC-285). O lead do resumo não leva vez (o resumo não diz quem é), e o começo dela avisa como antes.
    IF l.retomada_id IS NULL THEN
      l.retomada_id := ml.vez_do_lead(l.marca, l.chave);
      IF l.retomada_id IS NOT NULL THEN UPDATE ml.leads_novos SET retomada_id = l.retomada_id WHERE id = l.id; END IF;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE id = l.id;
    v_vez := CASE WHEN l.retomada_id IS NOT NULL THEN ml.vez_no_lead(l.retomada_id) END;
    -- Na ficha, ela só diz que chama quando há uma vez aberta; senão, o porquê vai no aviso.
    v_nao := CASE WHEN l.ficha AND l.telefone IS NOT NULL AND l.retomada_id IS NULL AND NOT l.ja_em_conversa THEN ml.por_que_nao_chama(l.marca, l.chave) END;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', l.id, 'detalhe', jsonb_strip_nulls(jsonb_build_object(
      'marca', CASE l.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'entrada', l.entrada, 'nome', l.nome, 'final', l.final, 'email', l.email, 'telefone', l.telefone, 'dados', l.dados, 'nao_chama', v_nao,
      'empresa', l.empresa, 'origem', l.origem, 'frase', l.frase, 'ela_chama', v_nao IS NULL AND (l.ela_chama OR v_vez IS NOT NULL), 'vez', v_vez,
      -- Ela não manda outra abertura a quem já está em conversa (DEC-513): o 30 diz isso, no lugar do "já vou falar".
      'ja_em_conversa', CASE WHEN l.ela_chama AND l.ja_em_conversa AND v_vez IS NULL THEN true END,
      -- Com o número fora, ela só fala quando ele voltar, e o aviso diz isso (DEC-606).
      'numero_fora', CASE WHEN ml.fora_desde() IS NOT NULL THEN true END))::text));
  END LOOP;
  -- O resumo novo: os que passaram do teto e ainda não estão num resumo, um grupo por marca, se a marca não teve resumo
  -- na última hora. O primeiro lead do grupo é o número do resumo.
  FOR g IN
    SELECT x.marca, array_agg(x.id ORDER BY x.id) AS ids FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND NOT x.ficha AND x.resumo_de IS NULL AND x.tentativas < 5 AND ml.lead_passou_do_teto(x.id)
      AND NOT EXISTS (SELECT 1 FROM ml.leads_novos y WHERE y.marca = x.marca AND NOT y.ficha AND y.resumido_em > now() - interval '1 hour')
    GROUP BY x.marca
  LOOP
    UPDATE ml.leads_novos SET resumo_de = g.ids[1], resumido_em = now() WHERE id = ANY (g.ids);
  END LOOP;
  -- As fichas da AVX que passaram do teto (DEC-626): uma mensagem por hora, com os dados de cada uma; passando de uns 6.000 caracteres, noutra parte. Cada
  -- parte é um grupo, com a confirmação dela. A ficha cujo evento ainda não foi trabalhado espera a vez seguinte, na mesma hora.
  IF NOT EXISTS (SELECT 1 FROM ml.leads_novos y WHERE y.ficha AND y.resumido_em > now() - interval '1 hour')
     AND NOT EXISTS (SELECT 1 FROM ml.leads_novos x WHERE x.avisado_em IS NULL AND x.ficha AND x.resumo_de IS NULL AND x.recebido_em > now() - interval '10 minutes' AND EXISTS (SELECT 1 FROM ml.api_eventos e WHERE e.marca = x.marca AND e.estado = 'a_trabalhar'
      AND e.telefone_hmac IS NOT NULL AND ml.chave_do_lead(e.marca, e.telefone_hmac) = x.chave)) THEN
    v_ids := '{}'; v_tam := 0;
    FOR l IN SELECT * FROM ml.leads_novos x WHERE x.avisado_em IS NULL AND x.ficha AND x.resumo_de IS NULL AND x.tentativas = 0 AND ml.lead_passou_do_teto(x.id) ORDER BY x.id LOOP
      IF cardinality(v_ids) > 0 AND v_tam + COALESCE(length(l.frase), 0) + 300 > 6000 THEN
        UPDATE ml.leads_novos SET resumo_de = v_ids[1], resumido_em = now() WHERE id = ANY (v_ids); v_ids := '{}'; v_tam := 0;
      END IF;
      v_ids := v_ids || l.id; v_tam := v_tam + COALESCE(length(l.frase), 0) + 300;
    END LOOP;
    UPDATE ml.leads_novos SET resumo_de = v_ids[1], resumido_em = now() WHERE id = ANY (v_ids);
  END IF;
  -- Os resumos a mandar: o grupo sem reserva (ou com a reserva vencida, o 30 falhou), até 5 tentativas.
  FOR g IN
    SELECT x.resumo_de AS id, min(x.marca) AS marca, count(*)::int AS n, count(*) FILTER (WHERE x.ela_chama AND NOT x.ja_em_conversa)::int AS chama,
           count(*) FILTER (WHERE x.ela_chama AND x.ja_em_conversa)::int AS em_conversa,
           max(x.tentativas) AS tentativas, bool_or(x.ficha) AS ficha
    FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NOT NULL
    GROUP BY x.resumo_de
    HAVING bool_and(x.reservado_em IS NULL OR x.reservado_em < now() - ml.espera_do_lead(x.ficha, x.tentativas))
    ORDER BY x.resumo_de
  LOOP
    IF g.tentativas >= (CASE WHEN g.ficha THEN 14 ELSE 5 END) THEN
      IF g.ficha THEN PERFORM ml.ficha_sem_aviso(g.n); END IF;
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE resumo_de = g.id;
      CONTINUE;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE resumo_de = g.id AND avisado_em IS NULL;
    IF g.ficha THEN
      SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object('nome', x.nome, 'telefone', x.telefone, 'email', x.email, 'frase', x.frase, 'dados', x.dados,
               'situacao', CASE WHEN x.telefone IS NULL THEN 'so_email' WHEN ml.vez_do_lead(x.marca, x.chave) IS NOT NULL THEN 'chama' WHEN x.ja_em_conversa THEN 'em_conversa' ELSE ml.por_que_nao_chama(x.marca, x.chave) END)) ORDER BY x.id)
      INTO v_fichas FROM ml.leads_novos x WHERE x.resumo_de = g.id AND x.avisado_em IS NULL;
      v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', g.id, 'detalhe', jsonb_build_object('marca', 'AVX', 'numero_fora', ml.fora_desde() IS NOT NULL, 'fichas', v_fichas)::text));
      CONTINUE;
    END IF;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', g.id, 'detalhe', jsonb_build_object(
      'resumo', true, 'marca', CASE g.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'n', g.n, 'numero_fora', ml.fora_desde() IS NOT NULL, 'chama', g.chama, 'em_conversa', g.em_conversa,
      'entradas', (SELECT jsonb_object_agg(e.entrada, e.n) FROM (SELECT x.entrada, count(*)::int AS n FROM ml.leads_novos x
                   WHERE x.resumo_de = g.id AND x.avisado_em IS NULL GROUP BY x.entrada) e))::text));
  END LOOP;
  RETURN v;
END
$fn$;


CREATE OR REPLACE FUNCTION ml.anotar_lead_do_evento(p_marca text, p_tipo text, p_corpo jsonb, p_telefone_hmac text, p_ela_chama boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_o jsonb := CASE WHEN jsonb_typeof(p_corpo->'origem') = 'object' THEN p_corpo->'origem' ELSE '{}' END;
        v_d jsonb := CASE WHEN jsonb_typeof(p_corpo->'dados') = 'object' THEN p_corpo->'dados' ELSE '{}' END;
        v_quando timestamptz; v_entrada text; v_email text; v_novo boolean;
BEGIN
  BEGIN
    v_quando := (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    v_quando := NULL;
  END;
  IF v_quando < now() - interval '72 hours' THEN RETURN false; END IF;
  v_entrada := CASE WHEN p_marca = 'rxsync' AND p_tipo = 'chat.iniciado' AND v_o->>'canal' = 'suporte' THEN 'suporte'
                    ELSE ml.entrada_do_lead(p_marca, p_tipo) END;
  -- Só com o e-mail, no site da AVX (DEC-561): o Jean recebe o endereço, a chave é o resumo do e-mail (o mesmo contato avisa uma vez em
  -- 24 horas, como pelo telefone), e ela não chama, porque não tem para onde escrever.
  v_email := CASE WHEN p_marca = 'avx' AND p_tipo = 'formulario.enviado' AND NULLIF(p_telefone_hmac, '') IS NULL THEN ml.email_do_evento(p_corpo) END;
  v_novo := ml.anotar_lead_novo(p_marca, v_entrada,
    COALESCE(NULLIF(p_telefone_hmac, ''), ml.marca_do_email(v_email), NULLIF(p_corpo->>'ref_externa', ''), p_corpo->>'evento_id'),
    p_corpo->'pessoa'->>'nome', p_corpo->'pessoa'->>'telefone', p_corpo->'empresa'->>'nome',
    NULLIF(concat_ws(', ', ml.texto_curto(regexp_replace(COALESCE(v_o->>'canal', ''), '[^[:alnum:] _./-]', '', 'g'), 30),
                     'campanha ' || ml.texto_curto(regexp_replace(COALESCE(v_o->>'utm_source', ''), '[^[:alnum:] _./-]', '', 'g'), 30)), ''),
    -- Só o que a pessoa escreveu (DEC-500): sem mensagem, a frase fica vazia; a especialidade não vira frase.
    COALESCE(CASE WHEN p_marca = 'avx' AND p_tipo = 'formulario.enviado' THEN ml.texto_curto(concat_ws(' ', NULLIF(btrim(v_d->>'mensagem'), ''),
               (SELECT string_agg(replace(c.key, '_', ' ') || ', ' || c.value, '. ' ORDER BY c.key) FROM jsonb_each_text(CASE WHEN jsonb_typeof(v_d->'campos') = 'object' THEN v_d->'campos' ELSE '{}' END) c)), 5000) END,
             ml.texto_curto(v_d->>'mensagem', 200), ml.texto_curto(v_d->>'duvida', 200), ml.texto_curto(v_d->>'assunto', 200)),
    p_ela_chama AND v_email IS NULL);
  -- A ficha do 95 leva o telefone e o e-mail inteiros ao Jean (DEC-626); o telefone que não vira número vem como a pessoa digitou.
  IF v_novo AND p_marca = 'avx' AND p_tipo = 'formulario.enviado' AND COALESCE(v_o->>'canal', '') <> 'chat do site' THEN
    UPDATE ml.leads_novos SET ficha = true, email = ml.email_do_evento(p_corpo),
      dados = jsonb_strip_nulls(jsonb_build_object('nome', ml.texto_curto(p_corpo->'pessoa'->>'nome', 120), 'cidade', ml.texto_curto(concat_ws('/', NULLIF(v_d->>'cidade', ''), NULLIF(v_d->>'uf', '')), 90),
        'assunto', substring(v_d->>'assunto' FROM '^[a-z-]{1,40}$'), 'formulario', NULLIF(substring(v_d->>'formulario' FROM '^[a-z0-9-]{1,40}$'), 'contato'))),
      telefone = substring(COALESCE(NULLIF(p_corpo->'pessoa'->>'telefone', ''), v_d->>'telefone_digitado', '') FROM '^[0-9]{8,20}$')
    WHERE id = (SELECT max(id) FROM ml.leads_novos WHERE marca = 'avx' AND entrada = 'formulario' AND avisado_em IS NULL
      AND chave = ml.chave_do_lead('avx', COALESCE(NULLIF(p_telefone_hmac, ''), ml.marca_do_email(v_email), NULLIF(p_corpo->>'ref_externa', ''), p_corpo->>'evento_id')));
  ELSIF v_novo AND v_email IS NOT NULL THEN
    UPDATE ml.leads_novos SET email = v_email WHERE marca = p_marca AND chave = ml.chave_do_lead(p_marca, ml.marca_do_email(v_email)) AND avisado_em IS NULL;
  END IF;
  RETURN v_novo;
EXCEPTION WHEN others THEN
  RAISE WARNING 'lead novo do evento não anotado: %', SQLSTATE;
  RETURN false;
END
$fn$;

-- 4. O aviso que a RXSync pede para levar ao Jean.
UPDATE ml.marcas SET tipos = array_append(tipos, 'aviso.negocio') WHERE marca IN ('rxsync', 'teste') AND NOT ('aviso.negocio' = ANY (tipos));

CREATE TABLE IF NOT EXISTS ml.avisos_do_negocio (
  marca      text        NOT NULL REFERENCES ml.marcas (marca),
  aviso      text        NOT NULL CHECK (aviso ~ '^[a-z_0-9]{1,40}$'),
  clinica    text        NOT NULL DEFAULT '' CHECK (clinica ~ '^[A-Za-z0-9_.:-]{0,60}$'),
  causa      text        NOT NULL CHECK (causa ~ '^[0-9a-f]{64}$'),
  avisado_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (marca, aviso, clinica, causa)
);
COMMENT ON TABLE  ml.avisos_do_negocio IS 'A última vez de cada aviso que o negócio pediu para levar ao Jean, para o mesmo não se repetir em 24 horas (DEC-626). Sem nome nem texto; sai em 30 dias.';
COMMENT ON COLUMN ml.avisos_do_negocio.marca IS 'O negócio, pela chave dele.';
COMMENT ON COLUMN ml.avisos_do_negocio.aviso IS 'O tipo do aviso, da lista fechada da ml.aviso_do_negocio_invalido.';
COMMENT ON COLUMN ml.avisos_do_negocio.clinica IS 'O código da clínica no negócio; vazio quando o aviso não é de uma clínica.';
COMMENT ON COLUMN ml.avisos_do_negocio.causa IS 'O resumo (SHA-256) do texto do que decidir, fixo por causa: dois problemas diferentes da mesma clínica são dois avisos.';
COMMENT ON COLUMN ml.avisos_do_negocio.avisado_em IS 'Quando o aviso entrou na fila do Jean.';

CREATE OR REPLACE FUNCTION ml.aviso_do_negocio_invalido(p_dados jsonb)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O primeiro campo errado, ou nulo. O campo que ela não conhece é ignorado, como em todo evento.
  SELECT CASE
    WHEN jsonb_typeof(p_dados) IS DISTINCT FROM 'object' THEN 'dados'
    WHEN jsonb_typeof(p_dados->'aviso') IS DISTINCT FROM 'string' OR p_dados->>'aviso' NOT IN ('atraso_30_dias', 'pagamento_diferente', 'pagamento_sem_dono',
      'cobranca_falhou', 'whatsapp_sem_codigo', 'assistente_calada', 'urgencia_nao_entregue', 'contrato_novo', 'central_tentativa', 'ia_parada',
      'pedido_agenda', 'pedido_assinatura', 'teste_quer_pagar') THEN 'dados.aviso'
    WHEN COALESCE(jsonb_typeof(p_dados->'clinica'), 'null') NOT IN ('string', 'null') OR COALESCE(p_dados->>'clinica', '') !~ '^[A-Za-z0-9_.:-]{0,60}$' THEN 'dados.clinica'
    WHEN COALESCE(jsonb_typeof(p_dados->'clinica_nome'), 'null') NOT IN ('string', 'null') OR length(p_dados->>'clinica_nome') > 120 THEN 'dados.clinica_nome'
    WHEN jsonb_typeof(p_dados->'decidir') IS DISTINCT FROM 'string' OR btrim(p_dados->>'decidir') = '' OR length(p_dados->>'decidir') > 200 THEN 'dados.decidir' END;
$fn$;
COMMENT ON FUNCTION ml.aviso_do_negocio_invalido(jsonb) IS 'O campo errado do evento aviso.negocio, ou nulo (DEC-626). A lista dos avisos é fechada, igual à do contrato.';

CREATE OR REPLACE FUNCTION ml.aviso_do_negocio(p_marca text, p_evento uuid, p_hash text, p_dados jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_clinica text := COALESCE(p_dados->>'clinica', ''); v_novo boolean; v_avisa boolean := p_marca <> 'teste';
BEGIN
  -- O id repetido que chegou junto espera aqui e não avisa outra vez.
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, jean_avisado, estado, motivo, trabalhado_em)
  VALUES (p_marca, p_evento, 'aviso.negocio', p_hash, v_avisa, 'trabalhado', 'avisado', now()) ON CONFLICT (marca, evento_id) DO NOTHING;
  IF NOT FOUND THEN
    IF EXISTS (SELECT 1 FROM ml.api_eventos e WHERE e.marca = p_marca AND e.evento_id = p_evento AND e.conteudo_hash = p_hash) THEN
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', p_evento, 'duplicado', true, 'jean_avisado', v_avisa));
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  DELETE FROM ml.avisos_do_negocio WHERE avisado_em < now() - interval '30 days';
  INSERT INTO ml.avisos_do_negocio AS a (marca, aviso, clinica, causa) VALUES (p_marca, p_dados->>'aviso', v_clinica, encode(sha256(convert_to(btrim(p_dados->>'decidir'), 'UTF8')), 'hex'))
  ON CONFLICT (marca, aviso, clinica, causa) DO UPDATE SET avisado_em = now() WHERE a.avisado_em <= now() - interval '24 hours';
  -- Sem a clínica, um problema não se distingue do outro: cada um avisa, e quem não repete o mesmo é a RXSync.
  -- O pedido urgente nunca se junta aqui: cada um é um paciente esperando.
  v_novo := FOUND OR p_dados->>'aviso' = 'urgencia_nao_entregue' OR (v_clinica = '' AND p_dados->>'aviso' NOT IN ('central_tentativa', 'ia_parada'));
  IF NOT v_novo THEN
    -- O mesmo aviso, da mesma clínica e pela mesma causa, entrou na fila há menos de 24 horas.
    UPDATE ml.api_eventos SET motivo = 'repetido' WHERE marca = p_marca AND evento_id = p_evento;
  -- A marca de teste só registra, como nos outros tipos.
  ELSIF p_marca <> 'teste' AND NOT ml.por_na_fila('aviso_negocio', jsonb_build_object('aviso', p_dados->>'aviso', 'clinica', v_clinica,
      'clinica_nome', COALESCE(ml.frase_limpa(p_dados->>'clinica_nome', 80), ''), 'decidir', COALESCE(ml.frase_limpa(p_dados->>'decidir', 200), ''))::text) THEN
    -- Fora da fila, ninguém avisaria: o erro desfaz tudo, e o negócio manda de novo.
    RAISE EXCEPTION 'aviso_do_negocio_fora_da_fila';
  END IF;
  RETURN ml.api_resposta(202, jsonb_build_object('recebido', true, 'evento_id', p_evento, 'duplicado', false, 'jean_avisado', v_avisa));
END
$fn$;
COMMENT ON FUNCTION ml.aviso_do_negocio(text, uuid, text, jsonb) IS 'Põe na fila do Jean, uma vez, o aviso que o negócio mandou (aviso.negocio, DEC-626): só os quatro campos, nunca como ordem.';
CREATE OR REPLACE FUNCTION ml.aviso_com_confirmacao(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT COALESCE(p_evento, '') IN ('lembrete', 'reuniao_vencida', 'correcao_vencida', 'arquivos_recebidos', 'carga_do_crm', 'lead_venceu', 'conta_apagada', 'aviso_negocio') OR ml.aviso_espera_o_dia(p_evento) $fn$;
-- A clínica que quer cancelar ou está sem o WhatsApp, e a quem ela não pode escrever: o Jean sabe na hora, pela mesma fila. Verdadeiro só quando o aviso entrou.
CREATE OR REPLACE FUNCTION ml.avisar_cliente_sem_contato(p_marca text, p_tipo text, p_ref text, p_telefone_hmac text, p_corpo jsonb)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_aviso text := CASE p_tipo WHEN 'whatsapp.caiu' THEN 'whatsapp_caiu' ELSE 'quer_cancelar' END; v_porque text; v_clinica text := COALESCE(p_ref, ''); v_decidir text;
BEGIN
  IF NOT ml.retomada_ligada(p_marca, p_tipo) THEN RETURN false; END IF;
  -- As mesmas portas da ml.api_evento_do_cliente.
  v_porque := CASE
    WHEN COALESCE(p_corpo->'dados'->>'contato', CASE WHEN p_corpo->'origem'->>'canal' = 'cliente' THEN 'dono' END) IS DISTINCT FROM 'dono' OR p_telefone_hmac IS NULL
      THEN 'não tenho o telefone da pessoa'
    WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_telefone_hmac)
      OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = p_telefone_hmac AND x.estado = 'saiu') THEN 'a pessoa pediu para eu não escrever mais'
    WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = p_telefone_hmac) THEN 'o número está na lista dos que eu não respondo' END;
  IF v_porque IS NULL THEN RETURN false; END IF;
  v_decidir := CASE v_aviso WHEN 'whatsapp_caiu' THEN 'O WhatsApp da clínica caiu. Não escrevo a ela, porque ' || v_porque || '. Ajude a clínica a conectar de novo.'
                            ELSE 'A clínica pediu para cancelar. Não escrevo a ela, porque ' || v_porque || '. Vale você falar com ela.' END;
  INSERT INTO ml.avisos_do_negocio AS a (marca, aviso, clinica, causa) VALUES (p_marca, v_aviso, v_clinica, encode(sha256(convert_to(v_decidir, 'UTF8')), 'hex'))
  ON CONFLICT (marca, aviso, clinica, causa) DO UPDATE SET avisado_em = now() WHERE a.avisado_em <= now() - interval '24 hours';
  -- O mesmo, da mesma clínica, já entrou há menos de 24 horas.
  IF NOT FOUND AND v_clinica <> '' THEN RETURN true; END IF;
  RETURN ml.por_na_fila('aviso_negocio', jsonb_build_object('aviso', v_aviso, 'clinica', v_clinica,
    'clinica_nome', COALESCE(ml.frase_limpa(p_corpo->'empresa'->>'nome', 80), ''),
    'decidir', v_decidir)::text);
END
$fn$;
COMMENT ON FUNCTION ml.avisar_cliente_sem_contato(text, text, text, text, jsonb) IS 'whatsapp.caiu e cliente.cancelamento de quem ela não pode procurar: põe o aviso na fila do Jean (DEC-626). Falso: segue o caminho de sempre, ou nada foi avisado.';

CREATE OR REPLACE FUNCTION ml.conta_apagada_no_teste(e ml.api_eventos)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_em timestamptz; v_id bigint; v_por text; v_min integer; v_ini timestamptz; v_fichas integer := 0; d jsonb := CASE WHEN jsonb_typeof(e.corpo->'dados') = 'object' THEN e.corpo->'dados' ELSE '{}'::jsonb END;
BEGIN
  -- O que a chegada decidiu e disse à RXSync é o que vale.
  IF e.jean_avisado IS NOT TRUE OR e.corpo->'dados'->'em_teste' IS DISTINCT FROM 'true'::jsonb THEN RETURN NULL; END IF;
  BEGIN v_em := LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em, now());
  EXCEPTION WHEN others THEN v_em := e.recebido_em;
  END;
  v_em := COALESCE(v_em, e.recebido_em);
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = e.marca AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND (e.ref_externa IN (x.ref_clinica, x.ref_externa) OR x.numero_hmac = e.telefone_hmac)
  ORDER BY (x.numero_hmac IS NOT DISTINCT FROM e.telefone_hmac) DESC, (mi.estado = 'em_andamento') DESC, x.ativo DESC, x.id DESC LIMIT 1 FOR UPDATE OF x;
  IF FOUND THEN
    -- A mesma pessoa com outra conta de pé: só o aviso.
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, avisada_em, detalhe)
    VALUES (k.id, k.marca, e.tipo, v_em, now(), now(), 'ativa', now(), jsonb_strip_nulls(jsonb_build_object('em_teste', true, 'aceitou', CASE WHEN jsonb_typeof(d->'aceitou_whatsapp') = 'boolean' THEN d->'aceitou_whatsapp' END,
      'pode_perguntar', CASE WHEN d->'pode_perguntar' = 'false'::jsonb THEN d->'pode_perguntar' END))) ON CONFLICT DO NOTHING RETURNING id INTO v_id;
    v_por := CASE WHEN NOT ml.retomada_ligada(e.marca, e.tipo) THEN 'desligada' WHEN ml.numero_e_da_assistente(k.numero_hmac) THEN 'numero_da_assistente' 
      -- A vez de antes ainda está aberta neste contato.
      WHEN v_id IS NULL THEN 'a_caminho'
      -- A conta mais nova da pessoa é outra, e ela não a apagou também.
      WHEN k.ref_clinica <> e.ref_externa AND k.ref_clinica IS DISTINCT FROM k.conta_apagada_ref THEN 'voltou'
      -- A falta do texto por último: quem já escreveu ou está com o Jean não espera por ele.
      ELSE COALESCE(NULLIF(NULLIF(ml.nao_pergunta_da_conta_apagada(v_id), 'sem_texto'), 'espera_a_rxsync'), NULLIF(NULLIF(ml.pos_venda_decide(v_id), 'vai'), 'espera'), ml.nao_pergunta_da_conta_apagada(v_id)) END;
    IF v_por IS NOT NULL AND v_por NOT IN ('espera', 'sem_texto', 'espera_a_rxsync') THEN
      UPDATE ml.retomadas SET estado = 'parada', acabou_em = now(), motivo = CASE WHEN v_por IN ('saiu', 'respondeu', 'com_o_jean') THEN v_por ELSE 'resolvido' END WHERE id = v_id;
    END IF;
    -- Sem o "criou_em" da RXSync, só com um cadastro concluído: com dois, não se sabe de qual é o tempo nem até onde este chegou.
    SELECT min(o.em), count(*) INTO v_ini, v_fichas FROM ml.origens_do_contato o JOIN ml.contatos x ON x.id = o.contato_id
    WHERE (x.numero_hmac = k.numero_hmac OR x.pessoa_id = k.pessoa_id) AND o.marca = 'rxsync' AND o.evento = 'ficha.concluida' AND o.em <= v_em;
    IF v_fichas = 1 THEN v_min := floor(extract(epoch FROM v_em - v_ini) / 60)::integer; END IF;
  END IF;
  -- Quando criou a conta, pela RXSync, se ela disser.
  BEGIN v_ini := (d->>'criou_em')::timestamptz; IF v_ini <= v_em THEN v_min := floor(extract(epoch FROM v_em - v_ini) / 60)::integer; END IF;
  EXCEPTION WHEN others THEN NULL;
  END;
  RETURN jsonb_build_object('evento', 'conta_apagada', 'detalhe', jsonb_strip_nulls(jsonb_build_object('marca', 'RXSync',
    'nome', NULLIF(ml.frase_limpa(COALESCE(k.nome, e.corpo->'pessoa'->>'nome'), 60), ''), 'empresa', NULLIF(ml.frase_limpa(e.corpo->'empresa'->>'nome', 80), ''),
    'final', right(regexp_replace(COALESCE(k.numero, e.corpo->'pessoa'->>'telefone', ''), '[^0-9]', '', 'g'), 4),
    -- De onde veio: o link, em palavras; sem ele, nada.
    'origem', COALESCE(CASE WHEN k.id IS NOT NULL THEN ml.como_chegou_em_palavras(ml.como_chegou_do_link(k.id)) END, ml.como_chegou_em_palavras(lower(d->>'origem_detalhe'))), 'minutos', v_min,
    'ate_onde', CASE
      -- A RXSync sabe melhor; sem ela, o que o banco viu.
      WHEN d->>'chegou_ate' = 'no_ar' THEN 'no_ar' WHEN d->>'chegou_ate' = 'whatsapp' THEN 'whatsapp' WHEN d->>'chegou_ate' = 'cadastro' THEN 'preencheu' WHEN d->>'chegou_ate' = 'conta' THEN 'so_conta'
      WHEN v_fichas > 1 THEN NULL
      WHEN EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = k.id AND r.gatilho = 'cliente.golive') THEN 'no_ar'
      WHEN EXISTS (SELECT 1 FROM ml.situacoes_rxsync s WHERE s.contato_id = k.id AND s.whatsapp) OR EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = k.id AND r.gatilho = 'whatsapp.caiu') THEN 'conectou'
      WHEN v_fichas = 1 THEN 'cadastro' END,
    'pergunta', v_por IS NULL AND k.id IS NOT NULL OR v_por IN ('espera', 'espera_a_rxsync'), 'porque', CASE WHEN k.id IS NULL THEN 'sem_contato' WHEN v_por NOT IN ('espera', 'espera_a_rxsync') THEN v_por END))::text);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.api_receber_evento_da_marca(p_marca text, p_corpo jsonb, p_tamanho integer, p_telefone_hmac text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text; v_tipo text; v_id uuid; v_hash text; v_ref text; v_tel text; v_tp text; v_ligado boolean;
  v_campo text; e ml.api_eventos; v_res text; v_espera text; v_avisa boolean;
  v_em_teste boolean := COALESCE(p_corpo->'dados'->'em_teste' = 'true'::jsonb, false);
BEGIN
  -- A marca vem de quem chama: a chave do negócio (a ml.api_receber_evento) ou a ficha do site da AVX (DEC-331).
  v_marca := p_marca;
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = v_marca) THEN RETURN ml.api_resposta(401, '{"erro": "chave"}'); END IF;
  IF COALESCE(p_tamanho, 0) > 16384 THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tamanho"}'); END IF;
  IF jsonb_typeof(p_corpo) IS DISTINCT FROM 'object' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "corpo"}'); END IF;
  -- A marca vem da chave: o campo "marca" no corpo é recusado (trava 71), como qualquer campo fora do envelope.
  SELECT k INTO v_campo FROM jsonb_object_keys(p_corpo) k
  WHERE k NOT IN ('versao', 'evento_id', 'tipo', 'ocorrido_em', 'ref_externa', 'pessoa', 'empresa', 'origem', 'consentimento', 'dados')
  ORDER BY k = 'marca' DESC, k LIMIT 1;
  IF v_campo IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', left(v_campo, 40))); END IF;
  IF p_corpo->'versao' IS DISTINCT FROM '1'::jsonb THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "versao"}'); END IF;
  IF COALESCE(p_corpo->>'evento_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "evento_id"}');
  END IF;
  v_id := (p_corpo->>'evento_id')::uuid;
  v_tipo := COALESCE(p_corpo->>'tipo', '');
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = 'teste' AND v_tipo = ANY (m.tipos)) THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tipo"}');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = v_marca AND v_tipo = ANY (m.tipos)) THEN
    RETURN ml.api_resposta(403, '{"erro": "tipo_nao_permitido"}');
  END IF;
  IF COALESCE(p_corpo->>'ocorrido_em', '') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}:\d{2})$' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ocorrido_em"}');
  END IF;
  -- A data precisa existir (o 30 de fevereiro passa no formato): senão, o 93 travaria a fila inteira (DEC-260).
  BEGIN
    PERFORM (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ocorrido_em"}');
  END;
  v_ref := p_corpo->>'ref_externa';
  IF v_ref IS NOT NULL AND v_ref !~ '^[A-Za-z0-9_.:-]{1,60}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}'); END IF;
  FOREACH v_campo IN ARRAY ARRAY['pessoa', 'empresa', 'origem', 'consentimento', 'dados'] LOOP
    IF p_corpo ? v_campo AND jsonb_typeof(p_corpo->v_campo) NOT IN ('object', 'null') THEN
      RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', v_campo));
    END IF;
  END LOOP;
  -- O telefone vem só com dígitos e precisa virar um número de verdade (o 90 manda o HMAC, ou vazio se não normalizou).
  IF COALESCE(p_corpo->'pessoa'->>'telefone', '') <> '' THEN
    IF (p_corpo->'pessoa'->>'telefone') !~ '^[0-9]{8,15}$' OR COALESCE(p_telefone_hmac, '') !~ '^[0-9a-f]{64}$' THEN
      -- Na importação dos contatos antigos da AVX (DEC-331), o telefone que não vira número sai do evento, e o contato
      -- entra pelo e-mail (ou volta 422, sem contato): o contato antigo nunca fica parado num 400.
      IF v_tipo <> 'contato.importacao' THEN
        RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "pessoa.telefone"}');
      END IF;
      p_corpo := p_corpo #- '{pessoa,telefone}';
    ELSE
      v_tel := p_telefone_hmac;
    END IF;
  END IF;
  IF v_tipo = 'pessoa.esquecer' AND v_ref IS NULL AND v_tel IS NULL THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}');
  END IF;
  -- Os dois do CRM da RXSync (DEC-581): o código LEAD- é obrigatório.
  IF v_tipo IN ('crm.mudou', 'crm.saiu') AND COALESCE(v_ref, '') !~ '^LEAD-[0-9]{6,18}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}'); END IF;
  -- O aviso que o negócio pede para levar ao Jean (DEC-626): a lista fechada e os quatro campos, conferidos antes de tudo.
  IF v_tipo = 'aviso.negocio' THEN
    v_campo := ml.aviso_do_negocio_invalido(p_corpo->'dados');
    IF v_campo IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', v_campo)); END IF;
  END IF;
  v_hash := encode(sha256(convert_to(p_corpo::text, 'UTF8')), 'hex');
  -- O reenvio: o mesmo evento com o mesmo conteúdo é recebido de novo sem fazer nada; com outro conteúdo, é erro.
  SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
  IF FOUND THEN
    IF e.conteudo_hash = v_hash THEN
      -- A importação reenviada responde o mesmo que da primeira vez (gravado ou recusado), nunca um ok que não houve.
      IF e.tipo = 'contato.importacao' THEN RETURN ml.api_resposta_da_importacao(e.motivo, v_id::text, true); END IF;
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true)
        || CASE WHEN v_tipo IN ('cliente.cancelamento', 'whatsapp.caiu', 'aviso.negocio') THEN jsonb_build_object('jean_avisado', COALESCE(e.jean_avisado, false) AND NOT v_em_teste) ELSE '{}'::jsonb END);
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O limite por chave: 60 eventos por minuto por marca.
  IF (SELECT count(*) FROM ml.api_eventos WHERE marca = v_marca AND recebido_em > now() - interval '1 minute') >= 60 THEN
    RETURN ml.api_resposta(429, '{"erro": "limite", "tente_depois_min": 1}');
  END IF;
  -- Entra na fila do envio confirmado nesta mesma gravação: a resposta de recebido só sai com o aviso guardado (DEC-626).
  IF v_tipo = 'aviso.negocio' THEN RETURN ml.aviso_do_negocio(v_marca, v_id, v_hash, p_corpo->'dados'); END IF;
  -- Com o touch point desligado, fica só o id e o tipo: ligar depois não age sobre o que já passou (seção 8.5).
  -- Os eventos da retomada também são guardados inteiros com o <marca>.retomada ligado (DEC-260).
  v_tp := ml.api_touch_point(v_marca, v_tipo);
  v_ligado := CASE WHEN v_tipo IN ('pessoa.esquecer', 'contato.importacao', 'crm.mudou', 'crm.saiu') THEN true
                   ELSE ml.touch_point_ligado(v_tp) OR ml.api_evento_da_retomada(v_marca, v_tipo) END;
  -- Quem avisa o Jean da conta apagada no teste (DEC-610): decidido aqui, uma vez, e guardado; a resposta repetida diz o mesmo.
  -- E a clínica a quem ela não pode escrever: o aviso entra na fila aqui (DEC-626). O da conta apagada só abre a pergunta à pessoa.
  v_avisa := CASE WHEN v_tipo = 'cliente.cancelamento' AND v_em_teste THEN v_ligado AND ml.avisa_da_conta_apagada(v_marca, v_tipo, p_corpo, now()) END;
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, corpo, jean_avisado, estado, motivo)
  VALUES (v_marca, v_id, v_tipo, v_hash,
          CASE WHEN v_ligado THEN v_ref END, CASE WHEN v_ligado THEN v_tel END,
          CASE WHEN v_ligado AND v_tipo <> 'pessoa.esquecer' THEN p_corpo END, v_avisa,
          CASE WHEN v_ligado THEN 'a_trabalhar' ELSE 'guardado' END,
          CASE WHEN v_ligado THEN NULL WHEN v_tp IS NULL THEN 'sem_touch_point' ELSE 'desligado' END)
  ON CONFLICT (marca, evento_id) DO NOTHING;
  IF NOT FOUND THEN
    -- Dois envios do mesmo evento ao mesmo tempo: o segundo confere com o primeiro.
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    IF e.conteudo_hash = v_hash THEN
      -- A importação reenviada responde o mesmo que da primeira vez (gravado ou recusado), nunca um ok que não houve.
      IF e.tipo = 'contato.importacao' THEN RETURN ml.api_resposta_da_importacao(e.motivo, v_id::text, true); END IF;
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true)
        || CASE WHEN v_tipo IN ('cliente.cancelamento', 'whatsapp.caiu', 'aviso.negocio') THEN jsonb_build_object('jean_avisado', COALESCE(e.jean_avisado, false) AND NOT v_em_teste) ELSE '{}'::jsonb END);
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O WhatsApp voltou: a próxima queda é outra, e avisa de novo.
  IF v_marca = 'rxsync' AND v_tipo = 'whatsapp.voltou' AND v_ref IS NOT NULL THEN
    DELETE FROM ml.avisos_do_negocio WHERE marca = v_marca AND aviso = 'whatsapp_caiu' AND clinica = v_ref;
  END IF;
  IF v_marca = 'rxsync' AND v_ligado AND NOT v_em_teste AND v_tipo IN ('cliente.cancelamento', 'whatsapp.caiu') THEN
    v_avisa := ml.avisar_cliente_sem_contato(v_marca, v_tipo, v_ref, v_tel, p_corpo);
    UPDATE ml.api_eventos SET jean_avisado = v_avisa WHERE marca = v_marca AND evento_id = v_id;
  END IF;
  -- O lead novo (DEC-272, trava 91): o evento de lead vai à fila do aviso ao Jean, mesmo com o touch point da entrada
  -- desligado; o reenvio não chega aqui.
  IF ml.entrada_do_lead(v_marca, v_tipo) IS NOT NULL THEN
    PERFORM ml.anotar_lead_do_evento(v_marca, v_tipo, p_corpo, v_tel, v_ligado);
  END IF;
  -- A importação dos contatos antigos da AVX (DEC-331): vai ao CRM na hora, sem conversa nenhuma, nesta mesma
  -- transação; o 90 só responde depois de o banco gravar, e só o que foi gravado (ou juntado) responde 200: é a
  -- confirmação de recebimento que a AVX conta antes de apagar o banco dela. O evento fica trabalhado e sem o corpo.
  IF v_tipo = 'contato.importacao' THEN
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    v_res := ml.api_importar_contato(e);
    UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = v_res, trabalhado_em = now(), corpo = NULL,
      ref_externa = NULL, telefone_hmac = NULL
    WHERE id = e.id;
    RETURN ml.api_resposta_da_importacao(v_res, v_id::text, false);
  END IF;
  -- O que o Jean fez no CRM da RXSync vale na chegada (DEC-602), antes da próxima mensagem dela. O que falhar ou for para o Jean fica com o 93.
  IF v_marca = 'rxsync' AND v_tipo IN ('crm.mudou', 'crm.saiu') THEN
    v_espera := current_setting('lock_timeout');
    BEGIN
      PERFORM set_config('lock_timeout', '3s', true);
      SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id AND estado = 'a_trabalhar' FOR UPDATE SKIP LOCKED;
      IF FOUND THEN
        v_res := ml.crm_evento(e);
        IF v_res NOT IN ('retrato_falhou', 'esquecer_recusado') THEN
          UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = v_res, trabalhado_em = now(), corpo = NULL, ref_externa = NULL, telefone_hmac = NULL WHERE id = e.id;
        END IF;
      END IF;
    EXCEPTION WHEN others THEN RAISE WARNING 'o evento do CRM ficou para o 93: %', SQLSTATE;
    END;
    PERFORM set_config('lock_timeout', v_espera, true);
  END IF;
  RETURN ml.api_resposta(202, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', false)
    || CASE WHEN v_tipo IN ('cliente.cancelamento', 'whatsapp.caiu') THEN jsonb_build_object('jean_avisado', COALESCE(v_avisa, false) AND NOT v_em_teste) ELSE '{}'::jsonb END);
END
$fn$;

-- 5. O 95 não manda mais o e-mail da ficha gravada: a prova de que ele voltou é a resposta dela.
CREATE OR REPLACE FUNCTION ml.prova_da_falha(p_workflow text, p_no text, p_nos text[])
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM (VALUES
    -- Sem nó: o passo que prova que o workflow voltou a fazer o que a falha pode ter perdido.
    ('20', '', ARRAY['Decidir']),
    ('21', '', ARRAY['Gravar a resposta']),
    ('22', '', ARRAY['Marcar enviada']),
    ('90', '', ARRAY['Gravar o evento']),
    ('93', '', ARRAY['Confirmar os leads avisados']),
    ('95', '', ARRAY['Gravar a ficha']),
    ('98', '', ARRAY['Gravar o contato']),
    -- O 95: a ficha gravada ou, com o avx.site desligado, o e-mail que saiu (com ele ligado de novo, a resposta da ficha gravada, DEC-626).
    ('95', 'Enviar e-mail ao Jean (sem gravar)', ARRAY['Gravar a ficha']),
    ('95', 'Parar com alerta (gravar)', ARRAY['Gravar a ficha']),
    ('95', 'Parar com alerta (gravar e e-mail)', ARRAY['Gravar a ficha']),
    ('95', 'Parar com alerta (desligado)', ARRAY['Enviar e-mail ao Jean (desligado)']),
    ('95', 'Parar com alerta (desligado)', ARRAY['Responder (recebido)']),
    -- O 98: o banco, a IA e o contato, cada um pelo passo dele. A frase fixa do pedido para não ser chamada grava a resposta sem
    -- a IA, e a "Gravar o contato" só roda quando há contato.
    ('98', 'Responder (fora do ar)', ARRAY['Registrar a mensagem']),
    ('98', 'Parar com alerta (banco)', ARRAY['Registrar a mensagem']),
    ('98', 'Parar com alerta (IA)', ARRAY['Perguntar à IA (06)', 'Gravar a resposta']),
    ('98', 'Parar com alerta (contato)', ARRAY['Gravar o contato'])
  ) p(workflow, no, prova) WHERE p.workflow = left(p_workflow, 2) AND p.no = COALESCE(p_no, '') AND p_nos @> p.prova);
$fn$;
