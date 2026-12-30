-- 356_so_o_que_a_maria_usa.sql
-- Roda: depois dos workflows
-- O que é: o banco fica só com o que a Maria usa (DEC-617, ordem do Jean de 29/12/2026).
--   1. Confere antes, e para sem mudar nada se algo não bater: nenhuma missão com a marca antiga (o sql/354 já passou), quem foi procurado tem no
--      contato a origem e a base legal (LGPD, art. 37), e quem ainda vai ser registrado na Central tem a origem no contato.
--   2. Saem as funções, as visões, as tabelas, as colunas e as linhas que só a parte retirada usava, sem CASCADE: se algo ainda depender, para.
--   3. O diário perde as linhas dos quatro papéis que saíram e os totais delas. É a segunda exceção ao "só acréscimo" (a primeira foi o sql/066),
--      com o ok do Jean. O registro do pedido sobre os dados (LGPD) que ficou com o nome de um deles passa ao n8n, e fica. O gasto do mês somado pelo teto baixa no valor delas.
--   4. Confere depois: as tabelas das pessoas (o "pare", a lista, o "não tenho interesse", os contatos, as conversas, o CRM) têm as mesmas linhas.
-- Quem usa: ninguém mais o que sai; a ml.fechar_troca (o 73) e a ml.rota_do_aviso (o 30) são as mesmas, sem a coluna e sem a citação que saíram.
-- Recomeço: os arquivos de antes criam o que este tira, e não rodam mais depois dele (o testar_banco.sh aplica cada grupo duas vezes).
-- Apaga dado: SIM. Só com o ok do Jean e o snapshot da VPS do dia.
-- Pode rodar de novo: sim (a segunda vez não acha mais nada para tirar).

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Antes ----------
DO $do$
DECLARE n bigint;
BEGIN
  IF to_regclass('ml.leads') IS NULL THEN RETURN; END IF; -- já rodou
  SELECT count(*) INTO n FROM ml.missoes WHERE da_empresa OR frente_id IS NOT NULL OR pausada_pela IS NOT NULL;
  IF n > 0 THEN RAISE EXCEPTION '356: % missão(ões) ainda com a marca antiga. O sql/354 precisa ter rodado.', n; END IF;
  -- O registro do art. 37 passa a morar só no contato.
  SELECT count(*) INTO n FROM ml.leads l WHERE (l.usado_em IS NOT NULL OR l.missao_id IS NOT NULL)
    AND NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = l.numero_hmac AND btrim(k.origem) <> '' AND btrim(k.base_legal) <> '')
    AND NOT EXISTS (SELECT 1 FROM ml.esquecidos e WHERE e.numero_hmac = l.numero_hmac);
  IF n > 0 THEN RAISE EXCEPTION '356: % pessoa(s) procurada(s) sem a origem e a base legal no contato. Nada foi apagado.', n; END IF;
  SELECT count(*) INTO n FROM ml.crm_pessoas p JOIN ml.leads l ON l.numero_hmac = p.numero_hmac
  WHERE p.estado = 'a_registrar' AND NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = p.contato_id AND btrim(k.origem) <> '');
  IF n > 0 THEN RAISE EXCEPTION '356: % pessoa(s) por registrar na Central sem a origem no contato. Nada foi apagado.', n; END IF;
END
$do$;
-- As travas, todas de uma vez ou nenhuma: enquanto espera, não segura nada, então não trava a Maria nem entra em impasse com ela. Sem conseguir em
-- 5 segundos, para. Quem muda aqui fica fechado até o fim; as outras que o arquivo conta ficam só sem gravação nova.
DO $do$
DECLARE v_ate timestamptz := clock_timestamp() + interval '5 seconds';
BEGIN
  LOOP
    BEGIN
      LOCK TABLE ml.contatos, ml.mensagens, ml.missoes, ml.escaladas, ml.diario, ml.diario_dias, ml.diario_meses, ml.roteiros, ml.modelos, ml.trocas_modelo
        IN ACCESS EXCLUSIVE MODE NOWAIT;
      LOCK TABLE ml.bloqueios, ml.nao_responder, ml.sem_interesse, ml.esquecidos, ml.crm_frio, ml.relacoes, ml.atividades, ml.pessoas, ml.empresas, ml.leads_novos, ml.leads_negocio, ml.precos_aprovados, ml.lotes, ml.comandos, ml.crm_pessoas, ml.crm_fila IN SHARE ROW EXCLUSIVE MODE NOWAIT;
      RETURN;
    EXCEPTION WHEN lock_not_available THEN
      IF clock_timestamp() > v_ate THEN RAISE EXCEPTION '356: o banco está ocupado há 5 segundos. Nada foi apagado; publique de novo.' USING ERRCODE = 'lock_not_available'; END IF;
      PERFORM pg_sleep(0.1);
    END;
  END LOOP;
END
$do$;
CREATE TEMP TABLE fica_356 ON COMMIT DROP AS
    SELECT 'bloqueios' AS t, count(*) AS n FROM ml.bloqueios UNION ALL
    SELECT 'nao_responder' AS t, count(*) AS n FROM ml.nao_responder UNION ALL
    SELECT 'sem_interesse' AS t, count(*) AS n FROM ml.sem_interesse UNION ALL
    SELECT 'esquecidos' AS t, count(*) AS n FROM ml.esquecidos UNION ALL
    SELECT 'crm_frio' AS t, count(*) AS n FROM ml.crm_frio UNION ALL
    SELECT 'contatos' AS t, count(*) AS n FROM ml.contatos UNION ALL
    SELECT 'mensagens' AS t, count(*) AS n FROM ml.mensagens UNION ALL
    SELECT 'relacoes' AS t, count(*) AS n FROM ml.relacoes UNION ALL
    SELECT 'atividades' AS t, count(*) AS n FROM ml.atividades UNION ALL
    SELECT 'pessoas' AS t, count(*) AS n FROM ml.pessoas UNION ALL
    SELECT 'empresas' AS t, count(*) AS n FROM ml.empresas UNION ALL
    SELECT 'leads_novos' AS t, count(*) AS n FROM ml.leads_novos UNION ALL
    SELECT 'leads_negocio' AS t, count(*) AS n FROM ml.leads_negocio UNION ALL
    SELECT 'precos_aprovados' AS t, count(*) AS n FROM ml.precos_aprovados UNION ALL
    SELECT 'escaladas' AS t, count(*) AS n FROM ml.escaladas UNION ALL
    SELECT 'roteiros' AS t, count(*) AS n FROM ml.roteiros UNION ALL
    SELECT 'lotes' AS t, count(*) AS n FROM ml.lotes UNION ALL
    SELECT 'comandos' AS t, count(*) AS n FROM ml.comandos UNION ALL
    SELECT 'crm_pessoas' AS t, count(*) AS n FROM ml.crm_pessoas UNION ALL
    SELECT 'crm_fila' AS t, count(*) AS n FROM ml.crm_fila UNION ALL
    SELECT 'missoes' AS t, count(*) AS n FROM ml.missoes;

-- ---------- 2. As funções e as visões ----------
CREATE OR REPLACE FUNCTION ml.fechar_troca(p_troca bigint, p_resultados jsonb, p_motivo text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t      ml.trocas_modelo;
  v_ids  text[];
  v_ok   text[];
  v_fal  jsonb;
BEGIN
  SELECT * INTO t FROM ml.trocas_modelo WHERE id = p_troca AND estado = 'testando' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'troca_nao_testando'); END IF;
  -- Os casos do conjunto lido quando o teste começou, nunca o publicado depois.
  SELECT array_agg(c) INTO v_ids FROM jsonb_array_elements_text(COALESCE(t.ids, '[]')) c WHERE c IS NOT NULL;
  SELECT array_agg(DISTINCT r->>'id') INTO v_ok
  FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_resultados) = 'array' THEN p_resultados ELSE '[]' END) r
  WHERE (r->>'ok')::text = 'true' AND r->>'id' = ANY (v_ids);
  SELECT COALESCE(jsonb_agg(i ORDER BY i), '[]') INTO v_fal FROM unnest(v_ids) i WHERE NOT (i = ANY (COALESCE(v_ok, '{}')));
  IF v_ids IS NULL OR jsonb_array_length(v_fal) > 0 THEN
    UPDATE ml.trocas_modelo SET estado = 'falhou', casos = COALESCE(array_length(v_ids, 1), 0),
      passaram = COALESCE(array_length(v_ok, 1), 0), falharam = v_fal, feita_em = now(),
      motivo = CASE WHEN v_ids IS NULL THEN 'conjunto_invalido'
                    WHEN p_motivo IN ('ia_sem_resposta', 'respondeu_a_reserva') THEN p_motivo END
    WHERE id = p_troca;
    RETURN jsonb_build_object('ok', true, 'estado', 'falhou', 'passaram', COALESCE(array_length(v_ok, 1), 0),
                              'casos', COALESCE(array_length(v_ids, 1), 0));
  END IF;
  -- No "só testar" (DEC-303), a tabela de modelos nunca muda.
  IF NOT t.so_testar THEN
    UPDATE ml.modelos SET empresa = t.empresa, modelo = t.modelo, reserva = t.reserva, esforco = t.esforco, mudou_por = 'jean'
    WHERE papel = t.papel;
  END IF;
  UPDATE ml.trocas_modelo SET estado = 'passou', casos = array_length(v_ids, 1), passaram = array_length(v_ids, 1),
    falharam = '[]', feita_em = now()
  WHERE id = p_troca;
  RETURN jsonb_build_object('ok', true, 'estado', 'passou', 'passaram', array_length(v_ids, 1), 'casos', array_length(v_ids, 1));
END
$fn$;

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
    -- E os avisos com confirmação que não são alarme (o lembrete, a reunião vencida...), também (DEC-582).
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
      -- As da lista técnica a ml.desviar_tecnico já grava; as outras entram aqui.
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
  ELSIF p_evento NOT IN ('numero_caiu', 'numero_fora') THEN
    -- O número dela fora do ar: o e-mail agora, e o WhatsApp junto do "o número voltou".
    INSERT INTO ml.alarmes_guardados (evento) SELECT p_evento FROM generate_series(1, LEAST(GREATEST(v_juntos, 1), 500));
  END IF;
  RETURN jsonb_build_object('canal', v_canal, 'nos_dois', true, 'so_registro', false);
END
$fn$;

DROP VIEW IF EXISTS consulta.frentes;
DROP VIEW IF EXISTS consulta.leads;
DROP FUNCTION IF EXISTS ml.busca_da_frente(text,text,text);
DROP FUNCTION IF EXISTS ml.guardar_busca_frente(text,text,text,jsonb);
DROP FUNCTION IF EXISTS ml.leads_da_busca(text,text,text,jsonb,jsonb,integer);
DROP FUNCTION IF EXISTS ml.guardar_dados_lead(bigint,jsonb);
DROP FUNCTION IF EXISTS ml.links_do_lead(bigint);
DROP FUNCTION IF EXISTS ml.leads_para_pesquisar(bigint[]);
DROP FUNCTION IF EXISTS ml.gravar_ficha_lead(bigint,jsonb,text);
DROP FUNCTION IF EXISTS ml.abrir_lote_pesquisa(text,text,bigint[]);
DROP FUNCTION IF EXISTS ml.lotes_abertos();
DROP FUNCTION IF EXISTS ml.registrar_ia_lote(text,text,bigint,bigint,bigint,text);
DROP FUNCTION IF EXISTS ml.fechar_lote_pesquisa(bigint,jsonb);
DROP FUNCTION IF EXISTS ml.limpar_leads();
DROP FUNCTION IF EXISTS ml.pausar_contato(bigint,text);
DROP FUNCTION IF EXISTS ml.escalar_contato(bigint,bigint,text,text,text);
DROP FUNCTION IF EXISTS ml.supervisao(bigint,bigint,text);
DROP FUNCTION IF EXISTS ml.decidir_supervisao(bigint,bigint,jsonb,text[]);
DROP FUNCTION IF EXISTS ml.frente_trabalha(bigint);
DROP FUNCTION IF EXISTS ml.missoes_da_cerca();
DROP FUNCTION IF EXISTS ml.ajustar_missoes_da_empresa();
DROP FUNCTION IF EXISTS ml.frear_frente(bigint,text);
DROP FUNCTION IF EXISTS ml.pedidos_para_sair_da_frente(bigint);
DROP FUNCTION IF EXISTS ml.freio_por_saida();
DROP FUNCTION IF EXISTS ml.freio_do_estado_geral();
DROP FUNCTION IF EXISTS ml.freios_a_avisar();
DROP FUNCTION IF EXISTS ml.abertura_vale(text);
DROP FUNCTION IF EXISTS ml.bora_trabalhar(jsonb);
DROP FUNCTION IF EXISTS ml.cerca_resumo();
DROP FUNCTION IF EXISTS ml.semana_da_empresa();
DROP FUNCTION IF EXISTS ml.gasto_da_empresa();
DROP FUNCTION IF EXISTS ml.totais_das_frentes();
DROP FUNCTION IF EXISTS ml.diretora_precisa();
DROP FUNCTION IF EXISTS ml.pedir_plano(text,text,text);
DROP FUNCTION IF EXISTS ml.anotar_lote_plano(bigint,text);
DROP FUNCTION IF EXISTS ml.planos_abertos();
DROP FUNCTION IF EXISTS ml.gravar_plano(bigint,jsonb,boolean);
DROP FUNCTION IF EXISTS ml.fechar_plano_lote(bigint,jsonb);
DROP FUNCTION IF EXISTS ml.planos_a_avisar();
DROP FUNCTION IF EXISTS ml.decidir_plano(jsonb);
DROP FUNCTION IF EXISTS ml.plano_da_frente(bigint);
DROP FUNCTION IF EXISTS ml.frentes_do_dia();
DROP FUNCTION IF EXISTS ml.lote_do_dia(bigint);
DROP FUNCTION IF EXISTS ml.relatorio_do_dia();
DROP FUNCTION IF EXISTS ml.fim_da_janela(jsonb,timestamp with time zone);
DROP FUNCTION IF EXISTS ml.frente_abre_lote(bigint);
DROP FUNCTION IF EXISTS ml.contatos_medidos(bigint,timestamp with time zone);
DROP FUNCTION IF EXISTS ml.medir_frente(bigint);
DROP FUNCTION IF EXISTS ml.taxa(jsonb,text);
DROP FUNCTION IF EXISTS ml.sinal_da_conta(jsonb,integer);
DROP FUNCTION IF EXISTS ml.marcar_sinais();
DROP FUNCTION IF EXISTS ml.conferir_analises(date);
DROP FUNCTION IF EXISTS ml.tirar_nome(text,text,text);
DROP FUNCTION IF EXISTS ml.analise_a_pedir();
DROP FUNCTION IF EXISTS ml.analista_rodada();
DROP FUNCTION IF EXISTS ml.pedir_analise(bigint,text,text);
DROP FUNCTION IF EXISTS ml.anotar_lote_analise(bigint,text);
DROP FUNCTION IF EXISTS ml.analises_abertas();
DROP FUNCTION IF EXISTS ml.gravar_analise(bigint,jsonb,boolean);
DROP FUNCTION IF EXISTS ml.fechar_analise_lote(bigint,jsonb);
DROP FUNCTION IF EXISTS ml.analises_a_avisar();
DROP FUNCTION IF EXISTS ml.anotar_passagem(text,text,text,text,text,bigint,text);
DROP FUNCTION IF EXISTS ml.passagem_do_diario();
DROP FUNCTION IF EXISTS ml.sondagens_para_fazer();
DROP FUNCTION IF EXISTS ml.gravar_sondagem(bigint,jsonb);
DROP FUNCTION IF EXISTS ml.mercado_para_diretora();
DROP FUNCTION IF EXISTS ml.linha_do_plano(jsonb);
DROP FUNCTION IF EXISTS ml.verba_da_busca();
DROP FUNCTION IF EXISTS ml.proxima_valida(jsonb,integer);
DROP FUNCTION IF EXISTS ml.guardar_pagina_frente(text,text,text,integer,jsonb);
DROP FUNCTION IF EXISTS ml.proxima_da_busca(text,text,text,boolean);
DROP FUNCTION IF EXISTS ml.registrar_ia(text,text,text,bigint,bigint,bigint,bigint,text,bigint,bigint,text);
DROP FUNCTION IF EXISTS ml.registrar_ia_lote(text,text,bigint,bigint,bigint,bigint,text);
DROP FUNCTION IF EXISTS ml.abertura_do_nicho(text);
DROP FUNCTION IF EXISTS ml.horario_de_abordagem(timestamp with time zone);
DROP FUNCTION IF EXISTS ml.contar_abordagem(bigint);
DROP FUNCTION IF EXISTS ml.cota_do_horario_cheia();
DROP FUNCTION IF EXISTS ml.abordagens_livres_hoje();
DROP FUNCTION IF EXISTS ml.aberturas_do_nicho(text);
DROP FUNCTION IF EXISTS ml.frente_da_mensagem(bigint);
DROP FUNCTION IF EXISTS ml.vez_da_frente(bigint);
DROP FUNCTION IF EXISTS ml.cota_do_horario_cheia(bigint);
DROP FUNCTION IF EXISTS ml.chave_da_frente(text,text);
DROP FUNCTION IF EXISTS ml.gasto_do_negocio(text);
DROP FUNCTION IF EXISTS ml.verba_do_negocio(text);
DROP FUNCTION IF EXISTS ml.registrar_ia_lote(text,text,bigint,bigint,bigint,bigint,text,text);
DROP FUNCTION IF EXISTS ml.touch_point_ajusta_empresa();
DROP FUNCTION IF EXISTS ml.negocio_do_nicho(text,text);
DROP FUNCTION IF EXISTS ml.parte_da_verba_acabou();
DROP FUNCTION IF EXISTS ml.frentes_voltam_com_o_numero();
DROP FUNCTION IF EXISTS ml.oferta_direta(text);
DROP FUNCTION IF EXISTS ml.abertura_nova_desde(bigint);
DROP FUNCTION IF EXISTS ml.cerca_so_responde(bigint);
DROP FUNCTION IF EXISTS ml.crm_especialidade(text);

-- ---------- 3. As colunas e as tabelas ----------
ALTER TABLE ml.missoes DROP COLUMN IF EXISTS da_empresa, DROP COLUMN IF EXISTS frente_id, DROP COLUMN IF EXISTS pausada_pela;
ALTER TABLE ml.contatos DROP COLUMN IF EXISTS pausa;
ALTER TABLE ml.mensagens DROP COLUMN IF EXISTS cota_esperou_em;
ALTER TABLE ml.roteiros DROP COLUMN IF EXISTS aprovada_em;
ALTER TABLE ml.modelos DROP COLUMN IF EXISTS batch;
DROP TABLE IF EXISTS ml.trabalho_dia, ml.relatorios_dia, ml.fichas, ml.leads, ml.buscas_frente, ml.pesquisa_lotes, ml.analises, ml.analista_noites, ml.sondagens, ml.planos, ml.abordagens, ml.partes_avisadas, ml.frentes, ml.testes_li, ml.cerca;
DROP FUNCTION IF EXISTS ml.meta_da_frente_nova();
DROP FUNCTION IF EXISTS ml.passagem_do_plano();
DROP FUNCTION IF EXISTS ml.passagem_do_lote_de_pesquisa();
DROP FUNCTION IF EXISTS ml.passagem_da_ficha();
DROP FUNCTION IF EXISTS ml.passagem_da_busca();
DROP FUNCTION IF EXISTS ml.passagem_da_analise();
DROP FUNCTION IF EXISTS ml.passagem_do_lote_do_dia();
DROP FUNCTION IF EXISTS ml.regiao_normal(text);
DROP FUNCTION IF EXISTS ml.frente_dono_na_freada();

-- ---------- 4. O diário e os totais dele ----------
DO $do$
DECLARE v_lgpd bigint; v_antes bigint;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'diario' AND column_name = 'frente') THEN RETURN; END IF;
  ALTER TABLE ml.diario DISABLE TRIGGER so_acrescimo;
  -- O pedido sobre os dados (LGPD) de qualquer contato, anotado até 29/12/2026 com o nome de um dos papéis: o registro fica, com o n8n, como hoje.
  -- Os totais não mudam por isso: essas linhas não têm custo.
  UPDATE ml.diario SET papel = 'n8n', de_quem = 'n8n' WHERE papel = 'supervisora' AND operacao = 'reter' AND resumo = 'lgpd';
  GET DIAGNOSTICS v_lgpd = ROW_COUNT;
  SELECT count(*) INTO v_antes FROM ml.diario WHERE papel = 'n8n' AND operacao = 'reter' AND resumo = 'lgpd';
  DELETE FROM ml.diario WHERE papel IN ('diretora', 'supervisora', 'pesquisadora', 'analista') OR de_quem IN ('diretora', 'supervisora', 'pesquisadora', 'analista') OR para_quem IN ('diretora', 'supervisora', 'pesquisadora', 'analista')
    OR operacao IN ('batch', 'busca', 'pedir', 'entregar', 'avisar', 'decidir');
  IF v_antes < v_lgpd OR (SELECT count(*) FROM ml.diario WHERE papel = 'n8n' AND operacao = 'reter' AND resumo = 'lgpd') <> v_antes THEN
    RAISE EXCEPTION '356: o registro dos pedidos sobre os dados mudou. Nada foi apagado.';
  END IF;
  ALTER TABLE ml.diario ENABLE TRIGGER so_acrescimo;
  ALTER TABLE ml.diario DROP COLUMN frente;
  -- Os totais: sem os quatro papéis, e as linhas que só diferiam pela frente viram uma.
  CREATE TEMP TABLE dias_356 ON COMMIT DROP AS
    SELECT dia, papel, operacao, resultado, empresa, modelo, missao_id, sum(passos) AS passos, max(contatos) AS contatos, sum(tokens_entrada) AS tokens_entrada,
      sum(tokens_saida) AS tokens_saida, sum(tokens_cache) AS tokens_cache, sum(custo_usd) AS custo_usd, sum(custo_reais) AS custo_reais, sum(tokens_cache_escrita) AS tokens_cache_escrita
    FROM ml.diario_dias WHERE papel NOT IN ('diretora', 'supervisora', 'pesquisadora', 'analista') AND operacao NOT IN ('batch', 'busca', 'pedir', 'entregar', 'avisar', 'decidir') GROUP BY 1, 2, 3, 4, 5, 6, 7;
  CREATE TEMP TABLE meses_356 ON COMMIT DROP AS
    SELECT mes, papel, operacao, resultado, empresa, modelo, sum(passos) AS passos, sum(tokens_entrada) AS tokens_entrada, sum(tokens_saida) AS tokens_saida,
      sum(tokens_cache) AS tokens_cache, sum(custo_usd) AS custo_usd, sum(custo_reais) AS custo_reais, sum(tokens_cache_escrita) AS tokens_cache_escrita
    FROM ml.diario_meses WHERE papel NOT IN ('diretora', 'supervisora', 'pesquisadora', 'analista') AND operacao NOT IN ('batch', 'busca', 'pedir', 'entregar', 'avisar', 'decidir') GROUP BY 1, 2, 3, 4, 5, 6;
  DELETE FROM ml.diario_dias; DELETE FROM ml.diario_meses;
  ALTER TABLE ml.diario_dias DROP CONSTRAINT diario_dias_pkey, DROP COLUMN frente, ADD PRIMARY KEY (dia, papel, operacao, resultado, empresa, modelo, missao_id);
  ALTER TABLE ml.diario_meses DROP CONSTRAINT diario_meses_pkey, DROP COLUMN frente, ADD PRIMARY KEY (mes, papel, operacao, resultado, empresa, modelo);
  INSERT INTO ml.diario_dias (dia, papel, operacao, resultado, empresa, modelo, missao_id, passos, contatos, tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais, tokens_cache_escrita)
    SELECT dia, papel, operacao, resultado, empresa, modelo, missao_id, passos, contatos, tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais, tokens_cache_escrita FROM dias_356;
  INSERT INTO ml.diario_meses (mes, papel, operacao, resultado, empresa, modelo, passos, tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais, tokens_cache_escrita)
    SELECT mes, papel, operacao, resultado, empresa, modelo, passos, tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais, tokens_cache_escrita FROM meses_356;
END
$do$;

-- ---------- 5. As linhas nas tabelas que ficam ----------
DELETE FROM ml.trocas_modelo WHERE papel IN ('diretora', 'supervisora', 'pesquisadora', 'analista');
DELETE FROM ml.modelos WHERE papel IN ('diretora', 'supervisora', 'pesquisadora', 'analista');
DELETE FROM ml.manuais WHERE papel IN ('papel_maria', 'papel_diretora', 'papel_supervisora', 'papel_pesquisadora', 'papel_analista',
  'testes_diretora', 'testes_supervisora', 'testes_pesquisadora', 'testes_analista');
DELETE FROM ml.touch_points_registro WHERE nome = 'rxsync.prospeccao';
DELETE FROM ml.touch_points WHERE nome = 'rxsync.prospeccao';
DELETE FROM ml.avisos WHERE evento IN ('plano', 'analise', 'freio', 'frente_voltou', 'frente_nao_voltou', 'parte_da_verba', 'relatorio_empresa', 'contato_pausado');
DELETE FROM ml.falhas WHERE workflow_nome LIKE '__ - Empresa - %';
DELETE FROM ml.alarmes WHERE strpos(chave, ' - Empresa - ') > 0;
DELETE FROM ml.registro_tecnico WHERE strpos(chave, ' - Empresa - ') > 0;
UPDATE ml.ia_config SET precos = precos - 'serpapi-maps' WHERE precos ? 'serpapi-maps';
UPDATE ml.escaladas SET saida = 'escalar' WHERE saida = 'pausar';

-- ---------- 6. As regras de cada coluna ----------
ALTER TABLE ml.modelos DROP CONSTRAINT IF EXISTS modelos_papel_check;
ALTER TABLE ml.modelos ADD CONSTRAINT modelos_papel_check CHECK (papel IN ('maria', 'revisora', 'mordomo'));
ALTER TABLE ml.trocas_modelo DROP CONSTRAINT IF EXISTS trocas_modelo_papel_check;
ALTER TABLE ml.trocas_modelo ADD CONSTRAINT trocas_modelo_papel_check CHECK (papel IN ('maria', 'revisora'));
ALTER TABLE ml.diario DROP CONSTRAINT IF EXISTS diario_papel_check;
ALTER TABLE ml.diario ADD CONSTRAINT diario_papel_check CHECK (papel IN ('maria', 'revisora', 'mordomo', 'n8n'));
ALTER TABLE ml.diario DROP CONSTRAINT IF EXISTS diario_operacao_check;
ALTER TABLE ml.diario ADD CONSTRAINT diario_operacao_check CHECK (operacao IN ('chat', 'receber', 'enviar', 'descartar', 'reter', 'teto', 'revisar', 'transcrever'));
ALTER TABLE ml.escaladas DROP CONSTRAINT IF EXISTS escaladas_saida_check;
ALTER TABLE ml.escaladas ADD CONSTRAINT escaladas_saida_check CHECK (saida IN ('escalar', 'perguntar'));
COMMENT ON COLUMN ml.diario.operacao IS 'O que foi feito: chat, receber, enviar, descartar, reter, teto, revisar ou transcrever.';
COMMENT ON FUNCTION ml.prospeccao_avx_recusa(jsonb) IS 'A recusa da prospecção da AVX no "criar missão" (DEC-462, trava 140): avx_prospeccao_desligada (a nova, a rodada nova ou a indicação, com o avx.prospeccao desligado), nicho_fora_da_avx (a nova fora dos três nichos da AVX) ou negocio_do_nicho (outro negócio num nicho da AVX); nada no recado do Jean e no que não é prospecção.';
COMMENT ON FUNCTION ml.ritmo_agora(bigint) IS 'A conta do ritmo da prospecção, só de leitura e sem a trava (DEC-431): o que o ritmo segura agora (limite_do_dia, intervalo, ritmo_parou), ou NULL; a ml.ritmo_segura é esta conta depois da trava.';
COMMENT ON FUNCTION ml.modelo_do_papel(text) IS 'O modelo de um papel (a empresa, o modelo, a reserva e o esforço), da tabela de modelos (DEC-205).';
COMMENT ON TABLE ml.escaladas IS 'Cada conversa que espera o Jean (DEC-212, DEC-227, trava 69): a pergunta, a resposta retida, o suporte e o pedido sobre os dados; a orientação dele volta pela Maria uma vez.';

-- ---------- 7. Depois ----------
DO $do$
DECLARE r record;
BEGIN
  FOR r IN SELECT a.t, a.n AS antes, d.n AS depois FROM fica_356 a JOIN (
    SELECT 'bloqueios' AS t, count(*) AS n FROM ml.bloqueios UNION ALL
    SELECT 'nao_responder' AS t, count(*) AS n FROM ml.nao_responder UNION ALL
    SELECT 'sem_interesse' AS t, count(*) AS n FROM ml.sem_interesse UNION ALL
    SELECT 'esquecidos' AS t, count(*) AS n FROM ml.esquecidos UNION ALL
    SELECT 'crm_frio' AS t, count(*) AS n FROM ml.crm_frio UNION ALL
    SELECT 'contatos' AS t, count(*) AS n FROM ml.contatos UNION ALL
    SELECT 'mensagens' AS t, count(*) AS n FROM ml.mensagens UNION ALL
    SELECT 'relacoes' AS t, count(*) AS n FROM ml.relacoes UNION ALL
    SELECT 'atividades' AS t, count(*) AS n FROM ml.atividades UNION ALL
    SELECT 'pessoas' AS t, count(*) AS n FROM ml.pessoas UNION ALL
    SELECT 'empresas' AS t, count(*) AS n FROM ml.empresas UNION ALL
    SELECT 'leads_novos' AS t, count(*) AS n FROM ml.leads_novos UNION ALL
    SELECT 'leads_negocio' AS t, count(*) AS n FROM ml.leads_negocio UNION ALL
    SELECT 'precos_aprovados' AS t, count(*) AS n FROM ml.precos_aprovados UNION ALL
    SELECT 'escaladas' AS t, count(*) AS n FROM ml.escaladas UNION ALL
    SELECT 'roteiros' AS t, count(*) AS n FROM ml.roteiros UNION ALL
    SELECT 'lotes' AS t, count(*) AS n FROM ml.lotes UNION ALL
    SELECT 'comandos' AS t, count(*) AS n FROM ml.comandos UNION ALL
    SELECT 'crm_pessoas' AS t, count(*) AS n FROM ml.crm_pessoas UNION ALL
    SELECT 'crm_fila' AS t, count(*) AS n FROM ml.crm_fila UNION ALL
    SELECT 'missoes' AS t, count(*) AS n FROM ml.missoes) d USING (t) WHERE a.n <> d.n LOOP
    RAISE EXCEPTION '356: a tabela ml.% mudou de % para % linhas. Nada foi apagado.', r.t, r.antes, r.depois;
  END LOOP;
END
$do$;
