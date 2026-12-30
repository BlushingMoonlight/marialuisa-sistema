-- 346_cartoes_que_fecham.sql — O cartão em que só um robô respondeu fecha sozinho, e o "não" fecha o lead da RXSync na hora (DEC-607, travas 52 e 150).
-- Quem usa: o 61 (ml.retornos_a_fazer e ml.fim_dos_retornos), o 21 (ml.gravar_resposta e ml.aviso_de_negocio), o 20 (ml.receber_com_hora) e o gatilho crm_etapa.
-- Pode rodar de novo: sim. Depende do 342, do 343 e do 345. Apaga dado: não. Muda dado: só a etapa do lead da RXSync cujo contato já está em "sem interesse" e
--   que disse isso com clareza; vira perdido, com a linha do tempo. Os do robô fecham pelo 61, na primeira rodada em que o prazo já passou. Nenhuma mensagem sai.
-- O que é: a ml.fim_do_robo diz quando o cartão em que só um robô respondeu já pode fechar; o 61 fecha. O "não" que o servidor também
--   reconhece fecha o lead e a proposta; o que só a IA leu para os retornos e avisa o Jean uma vez.
-- Funções recriadas a partir da última versão: mover_etapa_pela_conversa (272), fim_dos_retornos (342), retornos_a_fazer (331), gravar_resposta (298),
--   aviso_de_negocio (275), receber_com_hora (345).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.fim_do_robo(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT r.aberta AND t.retornos AND ml.so_robo_na_pessoa(k.id)
      -- O prazo de quem recebe o retorno e não responde: 2 dias úteis (3 na proposta) e mais 3, da última conversa, ou 3 do retorno que já saiu.
      AND ml.somar_dias_uteis(CASE WHEN r.retornos_feitos > 0 THEN COALESCE(r.ultimo_retorno_em, r.retorno_base_em)
            ELSE ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END) END, 3) <= now()
      -- Nas outras vendas, do lead em diante, o próximo passo é do Jean (DEC-187): nada muda.
      AND (r.etapa IN ('contatado', 'conversando', 'interessado') OR (r.tipo = 'venda_rxsync' AND r.etapa IN ('lead', 'proposta_enviada')))
      -- O que o Jean parou é dele, e a data que alguém marcou vale.
      AND r.parados_pelo_jean_em IS NULL AND COALESCE(r.retorno_marcado_em, '-infinity') <= now() AND ml.retorno_pedido_aberto(k.id) IS NULL
      AND COALESCE(r.volta_em, '-infinity') <= (now() AT TIME ZONE 'America/Sao_Paulo')::date
      -- Em teste, cliente, com o Jean, com reunião, com preço combinado ou com um texto aprovado por sair: fica.
      AND (r.tipo <> 'venda_rxsync' OR ml.fim_que_nao_fecha(r.id) IS NULL)
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.pausado_em IS NULL AND k.segurada_em IS NULL
      AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      -- A pausa da cerca não segura: nada sai daqui. A missão que o Jean pausou, sim.
      AND mi.estado <> 'pausada'
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.id = p_relacao), false);
$fn$;
COMMENT ON FUNCTION ml.fim_do_robo(bigint) IS 'Se a relação em que só um robô respondeu já pode fechar como perdida, sem resposta (DEC-607, trava 52): no prazo de quem recebeu o retorno e não respondeu, sem mandar nada; a pessoa que escrever depois reabre.';
REVOKE ALL ON FUNCTION ml.fim_do_robo(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.fim_dos_retornos(p_relacao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_encerrada boolean; v_fica text; v_robo boolean;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false); END IF;
  v_encerrada := ml.prospeccao_encerrada(r.id);
  -- Na prospecção encerrada, não espera a data de um retorno que não vem mais, só a janela de silêncio (DEC-437).
  -- Quem só teve a resposta de um robô não recebe retorno: fecha no prazo de quem recebeu e não respondeu (DEC-607).
  v_robo := ml.fim_do_robo(r.id);
  IF NOT r.aberta OR (NOT v_robo AND ((r.retorno_em > now() AND NOT ml.fim_da_prospeccao_encerrada(r.id))
     OR r.retornos_feitos < ml.retornos_maximos(r.id))) THEN
    RETURN jsonb_build_object('ok', false);
  END IF;
  -- Quem já está em teste, quem é cliente e quem o Jean pegou para si não viram perdido em nenhuma etapa (DEC-602).
  IF r.tipo = 'venda_rxsync' THEN v_fica := ml.fim_que_nao_fecha(r.id); END IF;
  IF r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao') AND COALESCE(v_fica, '') NOT IN ('cliente', 'do_jean') THEN
    UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', aberta = false,
      fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
            CASE WHEN v_robo THEN 'Fim: perdido, sem resposta, só um robô respondeu' WHEN r.etapa = 'contatado' THEN 'Fim: perdido, sem resposta à abertura' ELSE 'Fim dos retornos: perdido, sem resposta' END
            || CASE WHEN v_encerrada THEN ' (a missão acabou)' ELSE '' END);
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  -- A venda da RXSync é toda dela (DEC-602): do lead em diante, também é ela que fecha, sem aviso ao Jean.
  IF r.tipo = 'venda_rxsync' THEN
    IF v_fica = 'texto_por_vir' THEN RETURN jsonb_build_object('ok', false); END IF;
    IF v_fica IS NULL THEN
      UPDATE ml.relacoes SET antes_do_fim = jsonb_build_object('etapa', r.etapa, 'etapa_por', r.etapa_por, 'em', now()), etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela',
        aberta = false, fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    ELSE UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id; END IF;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim', 'Fim dos retornos (era ' || replace(r.etapa, '_', ' ') || CASE WHEN v_encerrada THEN ', a missão acabou' ELSE '' END || '): '
      || CASE v_fica WHEN 'cliente' THEN 'a etapa fica, o teste começou ou já é cliente' WHEN 'do_jean' THEN 'a etapa fica, a conversa está com o Jean' WHEN 'reuniao' THEN 'a etapa fica, por causa da reunião' WHEN 'preco' THEN 'a etapa fica, com o preço combinado' WHEN 'espera_o_jean' THEN 'a etapa fica, a conversa espera o Jean' ELSE 'perdido, sem resposta' || CASE WHEN v_robo THEN ', só um robô respondeu' ELSE '' END END);
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
          'Fim dos retornos (' || replace(r.etapa, '_', ' ') || CASE WHEN v_encerrada THEN ', a missão acabou' ELSE '' END
          || '): o próximo passo é do Jean');
  RETURN jsonb_build_object('ok', true, 'aviso', 'fim_dos_retornos', 'missao_id', ml.missao_dos_retornos(r.id),
                            'missao_encerrada', v_encerrada);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE(relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_hoje integer; v_resta integer;
BEGIN
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
  WHERE retorno AND estado = 'na_fila' AND criada_em < now() - interval '20 hours'
    -- o da missão pausada espera a volta, e o que já espera o "pode" do Jean espera por ele (DEC-560)
    AND lote_id IS NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                                        WHERE k.id = ml.mensagens.contato_id AND (mi.estado = 'pausada' OR (mi.estado <> 'encerrada' AND mi.pausada_pela IS NOT NULL)));
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR g.retornos_pausados OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- A situação da clínica antes do retorno (DEC-530, trava 162).
  PERFORM ml.pedir_situacoes();
  PERFORM ml.parar_pela_situacao();
  v_hoje := (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
             AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date);
  v_resta := LEAST(GREATEST(COALESCE(p_limite, 10), 0), GREATEST(10 - v_hoje, 0));
  RETURN QUERY
  WITH c AS (
    SELECT r.id, k.id AS kid, k.missao_id AS mid, r.etapa, r.ultima_resposta_em,
           r.retornos_feitos >= ml.retornos_maximos(r.id) AS acabou,
           ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now()) AS na_janela,
           -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
           (NOT ml.so_responder_na_marca(k.id)
            OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())) AS pode
    FROM ml.relacoes r
    JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id
    JOIN ml.missoes mi ON mi.id = k.missao_id
    -- Na prospecção encerrada (DEC-434, DEC-437), o fim não espera a data de um retorno que não vem mais: vem depois da
    -- janela de silêncio de sempre, contada da última mensagem (trava 52).
    WHERE r.aberta AND (r.retorno_em <= now() OR ml.fim_da_prospeccao_encerrada(r.id)) AND NOT r.retornos_parados
      -- Quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele.
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND NOT ml.pediu_silencio(k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  -- Só um robô respondeu (DEC-607): nenhum retorno, só o fim, no mesmo prazo.
  (SELECT r.id, 'fim'::text, r.contato_id, ml.missao_dos_retornos(r.id) FROM ml.relacoes r WHERE r.aberta AND ml.fim_do_robo(r.id) ORDER BY r.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode AND ml.situacao_pronta(c.kid)
     -- O retido na dúvida da clínica espera o Jean: nenhum outro é escrito no lugar (DEC-574).
     AND NOT ml.espera_a_duvida(c.kid)
     -- Os dias sem iniciativa (DEC-521, trava 154): o que venceu espera o próximo dia, com o mesmo limite de 10.
     AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;

-- O "não" que o servidor reconhece: o que a pessoa escreveu desde a última mensagem que saiu diz, com clareza, que não tem interesse ou que é número errado.
CREATE OR REPLACE FUNCTION ml.nao_reconhecido(p_contato bigint, p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM (SELECT e.texto, string_agg(e.texto, '. ') OVER (ORDER BY e.criada_em, e.id ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING) AS sobra
                   FROM ml.mensagens e
                   WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND (p_mensagem IS NULL OR e.id <= p_mensagem)
                     AND (e.id = p_mensagem OR NOT ml.tratada_pela_fixa(e.id))
                     AND (e.id = p_mensagem OR e.criada_em > COALESCE((SELECT max(o.enviada_em) FROM ml.mensagens o
                            WHERE o.contato_id = p_contato AND o.direcao = 'saida' AND o.estado = 'enviada'), '-infinity'::timestamptz))) y
    WHERE ml.disse_sem_interesse(y.sobra) OR ml.numero_errado(y.sobra));
$fn$;
COMMENT ON FUNCTION ml.nao_reconhecido(bigint, bigint) IS 'Se o que a pessoa escreveu desde a última mensagem que saiu é um "não" claro ou o número errado, pelas palavras fixas, sem a IA (DEC-607, trava 150). Com a mensagem, só até ela.';
REVOKE ALL ON FUNCTION ml.nao_reconhecido(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.nao_ja_avisado(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.relacoes r ON r.pessoa_id = k.pessoa_id AND r.tipo = ml.tipo_do_contato(k.id)
                   JOIN ml.atividades a ON a.relacao_id = r.id AND a.texto = 'O Jean foi avisado: li um não, e o lead segue aberto'
                 WHERE k.id = p_contato AND r.parados_pelo_nao_em IS NOT NULL);
$fn$;
COMMENT ON FUNCTION ml.nao_ja_avisado(bigint) IS 'Se o Jean já foi avisado do "não" que só a IA leu, e os retornos continuam parados por ele (DEC-607).';
REVOKE ALL ON FUNCTION ml.nao_ja_avisado(bigint) FROM PUBLIC;

-- O lead ou a proposta da RXSync, depois do "não": devolve se o Jean precisa ser avisado.
CREATE OR REPLACE FUNCTION ml.nao_do_lead(p_contato bigint, p_certo boolean, p_ja_avisado boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; r ml.relacoes;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  -- Quem já espera o Jean continua com ele.
  IF NOT FOUND OR k.estado IN ('saiu', 'precisa_do_jean', 'quer_fechar') OR ml.tipo_do_contato(k.id) IS DISTINCT FROM 'venda_rxsync' THEN RETURN false; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = 'venda_rxsync' FOR UPDATE;
  IF NOT FOUND OR r.etapa NOT IN ('lead', 'proposta_enviada') OR ml.ja_passou_da_venda(r.id) THEN RETURN false; END IF;
  IF p_certo THEN
    -- Já reconhecido por quem chamou (a mensagem atrasada tem a hora de antes, e a conferência da etapa não a acharia).
    PERFORM set_config('ml.nao_certo', k.id::text, true);
    -- O contato em "lead" também passa a "sem interesse": sem isso, só os retornos paravam.
    UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k.id AND estado = 'lead';
    INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, 'rxsync', now() + interval '6 months')
    ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
    PERFORM ml.mover_etapa_pela_conversa(k.id, 'sem_interesse');
    PERFORM set_config('ml.nao_certo', '', true);
    RETURN false;
  END IF;
  IF p_ja_avisado THEN RETURN false; END IF;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (r.pessoa_id, r.id, k.missao_id, 'ela', 'etapa', 'O Jean foi avisado: li um não, e o lead segue aberto');
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.nao_do_lead(bigint, boolean, boolean) IS 'O lead ou a proposta da RXSync que disse não (DEC-607, trava 150): o "não" que o servidor reconhece fecha na hora, também com o contato em lead; o que só a IA leu não fecha, e devolve true uma vez, para o Jean ser avisado.';
REVOKE ALL ON FUNCTION ml.nao_do_lead(bigint, boolean, boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mover_etapa_pela_conversa(p_contato bigint, p_estado text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; r ml.relacoes; v_tipo text; v_etapa text; v_motivo text; v_rel bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF k.pessoa_id IS NULL THEN RETURN NULL; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF v_tipo IS NULL OR NOT COALESCE((SELECT funil FROM ml.tipos_crm WHERE chave = v_tipo), false) THEN RETURN NULL; END IF;
  v_etapa := CASE p_estado WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead'
                           WHEN 'sem_interesse' THEN 'perdido' WHEN 'nao_atende' THEN 'perdido' WHEN 'agora_nao' THEN 'agora_nao' END;
  v_motivo := CASE p_estado WHEN 'sem_interesse' THEN 'sem_interesse' WHEN 'nao_atende' THEN 'nao_atende' END;
  IF v_etapa IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = v_tipo FOR UPDATE;
  IF NOT FOUND THEN
    IF v_etapa IN ('perdido', 'agora_nao') THEN RETURN NULL; END IF;
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, missao_origem_id, ultima_conversa_em)
    VALUES (k.pessoa_id, v_tipo, v_etapa, k.id, k.missao_id, now()) RETURNING id INTO v_rel;
  ELSE
    -- O ganho e o que o Jean decidiu (o perdido, o "agora não") só mudam por frase dele.
    IF r.etapa = 'ganho' OR (r.etapa_por = 'jean' AND r.etapa IN ('perdido', 'agora_nao')) THEN RETURN NULL; END IF;
    -- O perdido que ela marcou e que volta com interesse volta a lead (DEC-523, trava 156).
    IF r.etapa = 'perdido' AND v_etapa = 'interessado' THEN v_etapa := 'lead'; END IF;
    IF v_etapa = 'perdido' THEN
      -- Na venda da RXSync, o "não" que o servidor reconhece fecha também o lead e a proposta (DEC-607), menos quem já está em teste ou é cliente. A volta que a IA ainda não leu
      -- é da ml.desfazer_volta. Nas outras vendas, o lead continua lead (DEC-104).
      IF NOT (r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao')
              OR (r.tipo = 'venda_rxsync' AND r.etapa IN ('lead', 'proposta_enviada') AND r.antes_da_volta IS NULL AND NOT ml.ja_passou_da_venda(r.id) 
                  AND (ml.nao_reconhecido(k.id, NULL) OR COALESCE(current_setting('ml.nao_certo', true), '') = k.id::text))) THEN RETURN NULL; END IF;
    -- O "agora não" pela conversa só no interessado (DEC-189): do lead em diante, a IA não rebaixa (DEC-104).
    ELSIF v_etapa = 'agora_nao' THEN
      IF r.etapa NOT IN ('contatado', 'conversando', 'interessado') THEN RETURN NULL; END IF;
    ELSIF NOT (r.etapa IN ('perdido', 'agora_nao') OR ml.ordem_da_etapa(r.etapa) < ml.ordem_da_etapa(v_etapa)) THEN
      RETURN NULL;
    END IF;
    UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'ela', contato_id = k.id,
      missao_origem_id = k.missao_id, atualizada_em = now(),
      fim = NULL, volta_em = CASE WHEN v_etapa = 'agora_nao' THEN volta_em END
    WHERE id = r.id;
    v_rel := r.id;
  END IF;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, v_rel, k.missao_id, 'ela', 'etapa',
          'Etapa: ' || replace(v_etapa, '_', ' ') || COALESCE(' (' || replace(v_motivo, '_', ' ') || ')', '') || ', pela conversa');
  -- O acompanhamento abre ou fecha com a etapa (DEC-184).
  PERFORM ml.ajustar_acompanhamento(v_rel);
  RETURN v_rel;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.gravar_resposta(p_mensagem bigint, p_contato bigint, p_texto text, p_preco text, p_prazo text, p_condicoes text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k        ml.contatos;
  mi       ml.missoes;
  v_preco  numeric;
  v_prazo  date;
  v_cond   text := NULLIF(left(btrim(COALESCE(p_condicoes, '')), 200), '');
  v_texto  text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_aviso  text;
  v_fila   bigint;
  v_teto   boolean := false;
  v_acomp  jsonb;
  v_nao    boolean := false;
  v_claro  boolean := false;
  v_precisa boolean := false;
  v_repetida boolean := false;
  v_certo  boolean := false;
  v_ja     boolean := false;
  v_leu    boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem trouxe uma necessidade concreta não vira perdido (DEC-523, trava 156): o "sem interesse" da IA vale como pergunta
  -- ao Jean, e a relação fica em lead. O "não" claro da pessoa não passa na ml.necessidade_aberta.
  IF p_mensagem IS NOT NULL AND k.id IS NOT NULL AND p_estado = 'sem_interesse' AND ml.e_contato_de_venda(k.id)
     AND ml.necessidade_aberta(k.id, p_mensagem) IS NOT NULL THEN
    p_estado := 'precisa_do_jean';
    v_precisa := true;
  END IF;
  -- Nunca duas respostas à mesma mensagem (DEC-544): se a IA já respondeu a ela, a segunda não entra. A trocada já saiu da fila antes; a
  -- ordem do Jean (o "libera") passa. Se a recusada pedia o Jean, só o texto cai: o estado e o aviso seguem.
  IF p_mensagem IS NOT NULL AND v_texto IS NOT NULL AND ml.ia_ja_respondeu(p_mensagem) THEN
    IF COALESCE(p_estado, '') NOT IN ('precisa_do_jean', 'quer_fechar', 'lead') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_respondida'); END IF;
    v_texto := NULL;
    v_repetida := true;
  END IF;
  -- Depois do "não tenho interesse" (DEC-515, trava 150): ela agradece e para, sem outra pergunta. Vale quando a IA marca,
  -- quando a pessoa acabou de dizer com clareza e enquanto o contato estiver em "sem interesse": aí ela responde ao que a
  -- pessoa perguntar, sem perguntar de volta, e o contato não volta a "respondeu". O interesse de novo e o recado do Jean
  -- depois do "não" devolvem a conversa de sempre.
  IF p_mensagem IS NOT NULL AND k.id IS NOT NULL AND COALESCE(p_estado, '') NOT IN ('interessado', 'lead') THEN
    v_nao := k.estado = 'sem_interesse' AND NOT ml.recado_depois_do_nao(k.id);
    -- O que a pessoa escreveu desde a última mensagem que saiu, até a que está sendo respondida: o "não" vale se depois dele
    -- só veio cortesia ("Não tenho interesse", "Obrigada").
    v_claro := mi.papel = 'prospeccao' AND EXISTS (
      SELECT 1 FROM (SELECT string_agg(e.texto, '. ') OVER (ORDER BY e.id ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING) AS sobra
                     FROM ml.mensagens e
                     WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <= p_mensagem
                       AND (e.id = p_mensagem OR e.criada_em > COALESCE((SELECT max(o.enviada_em) FROM ml.mensagens o
                              WHERE o.contato_id = k.id AND o.direcao = 'saida' AND o.estado = 'enviada'), '-infinity'::timestamptz))) y
      WHERE ml.disse_sem_interesse(y.sobra));
    IF v_nao OR v_claro OR p_estado = 'sem_interesse' THEN v_texto := ml.sem_pergunta_no_nao(v_texto); END IF;
    -- O "não" claro com a IA no "respondeu" (ou sem estado) vale como o "sem interesse" dela: o estado, os 6 meses e os
    -- retornos parados. O que ela marcar além disso (agora não, precisa do Jean, quer fechar) continua valendo.
    IF v_claro AND COALESCE(p_estado, '') IN ('', 'respondeu') THEN p_estado := 'sem_interesse';
    ELSIF v_nao AND p_estado = 'respondeu' THEN p_estado := NULL; END IF;
  END IF;
  -- O "não" que o servidor também reconhece, e se o Jean já soube do que só a IA leu (DEC-607): antes de os retornos pararem.
  IF p_mensagem IS NOT NULL AND k.id IS NOT NULL AND p_estado = 'sem_interesse' THEN
    v_certo := v_claro OR ml.nao_reconhecido(k.id, p_mensagem);
    v_ja := ml.nao_ja_avisado(k.id);
  END IF;
  -- Quem volta depois da missão (DEC-178): só a resposta curta e, se a pessoa trouxe algo novo, o aviso ao Jean. Nada
  -- de preço, estado, recado nem ficha: a missão acabou.
  IF mi.id IS NOT NULL AND p_mensagem IS NOT NULL AND k.estado <> 'saiu'
     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.id = p_mensagem AND e.contato_id = k.id AND e.direcao = 'entrada' AND e.depois_da_missao) THEN
    -- O acompanhamento aberto, ou quem volta mostrando interesse num negócio, segue como na missão (DEC-184).
    IF ml.acompanhamento_aberto(k.id) IS NOT NULL
       OR (p_estado IN ('interessado', 'lead') AND COALESCE((SELECT t.funil FROM ml.tipos_crm t WHERE t.chave = ml.tipo_do_contato(k.id)), false)) THEN
      v_acomp := ml.gravar_acompanhamento(p_mensagem, k.id, v_texto, p_prazo, p_estado);
      IF (v_acomp->>'ok')::boolean THEN
        PERFORM ml.parar_pelo_nao(k.id, p_estado);
        IF v_precisa THEN PERFORM ml.mover_etapa_pela_conversa(k.id, 'lead'); END IF;
        PERFORM ml.fechar_volta(k.id, p_estado);
        IF p_estado = 'sem_interesse' AND ml.nao_do_lead(k.id, v_certo, v_ja) AND v_acomp->>'aviso' IS NULL THEN v_acomp := v_acomp || jsonb_build_object('aviso', 'precisa_do_jean', 'disse_nao', true); END IF;
        IF v_acomp->>'aviso' IS NULL AND p_estado IS DISTINCT FROM 'sem_interesse' AND ml.avisar_que_voltou(k.id) THEN v_acomp := v_acomp || jsonb_build_object('aviso', 'lead'); END IF;
      END IF;
      RETURN v_acomp;
    END IF;
    RETURN ml.gravar_depois_da_missao(p_mensagem, k.id, v_texto, p_estado);
  END IF;
  IF mi.id IS NULL OR NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN
    -- A missão pausada enquanto a IA escrevia: a mensagem fica guardada para a volta (DEC-551).
    PERFORM ml.guardar_para_a_volta(p_mensagem);
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- O lembrete (sem a mensagem) só vale para quem nunca escreveu: se o contato escreveu enquanto a IA pensava, o
  -- lembrete não entra, e a mensagem dele é respondida pelo caminho de sempre (DEC-093).
  IF p_mensagem IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_escreveu');
  END IF;
  -- Chegou outra mensagem enquanto a IA respondia: vale só a resposta à mais nova (DEC-083).
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem
                                     AND NOT ml.tratada_pela_fixa(x.id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  IF p_mensagem IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  END IF;
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- O teto de respostas (DEC-115), de novo aqui: a resposta que a IA escreveu enquanto o contato passava do teto não sai.
  -- O aviso do teto vai no fim, só se não houver outro (o "quer fechar" vem antes, e o do teto sai na vez seguinte).
  IF v_texto IS NOT NULL AND ml.passou_do_teto(k.id) THEN
    v_texto := NULL;
    v_teto := true;
  END IF;
  IF v_texto IS NOT NULL THEN v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto'); END IF;

  -- Os campos (trava 10): só o que veio certo; o resto fica como estava.
  IF replace(btrim(COALESCE(p_preco, '')), ',', '.') ~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' THEN
    v_preco := replace(btrim(p_preco), ',', '.')::numeric;
  END IF;
  IF btrim(COALESCE(p_prazo, '')) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    BEGIN v_prazo := btrim(p_prazo)::date; EXCEPTION WHEN others THEN v_prazo := NULL; END;
  END IF;
  -- Na prospecção, o prazo é a data do "agora não" (DEC-189), e não vai aos campos; o preço e as condições, sim.
  IF mi.papel = 'prospeccao' THEN v_prazo := NULL; END IF;
  IF p_mensagem IS NOT NULL AND (v_preco IS NOT NULL OR v_prazo IS NOT NULL OR v_cond IS NOT NULL) THEN
    INSERT INTO ml.campos_extraidos (contato_id, preco, prazo, condicoes) VALUES (k.id, v_preco, v_prazo, v_cond)
    ON CONFLICT (contato_id) DO UPDATE SET preco = COALESCE(EXCLUDED.preco, ml.campos_extraidos.preco),
      prazo = COALESCE(EXCLUDED.prazo, ml.campos_extraidos.prazo),
      condicoes = COALESCE(EXCLUDED.condicoes, ml.campos_extraidos.condicoes), atualizado_em = now();
  END IF;

  -- O estado, de uma lista fixa por papel; a IA nunca marca "saiu" nem "sem resposta" e nunca rebaixa: "quer fechar",
  -- "precisa do Jean" e "lead" só o Jean tira, e "proposta recebida" e "interessado" não voltam a "respondeu".
  IF p_mensagem IS NOT NULL AND p_estado <> k.estado
     AND ((mi.papel = 'prospeccao' AND p_estado IN ('respondeu', 'interessado', 'lead', 'sem_interesse', 'precisa_do_jean', 'agora_nao'))
          OR (mi.papel = 'secretaria' AND p_estado IN ('respondeu', 'precisa_do_jean'))
          -- Na secretária, quem chegou por indicação para um negócio também vira lead (DEC-141).
          OR (mi.papel = 'secretaria' AND p_estado = 'lead' AND k.negocio_interesse IS NOT NULL)
          OR (mi.papel = 'orcamento' AND p_estado IN ('respondeu', 'proposta_recebida', 'quer_fechar', 'precisa_do_jean')))
     AND NOT (k.estado IN ('quer_fechar', 'precisa_do_jean', 'lead') AND p_estado IN ('respondeu', 'proposta_recebida', 'interessado', 'sem_interesse', 'agora_nao'))
     AND NOT (k.estado IN ('proposta_recebida', 'interessado') AND p_estado = 'respondeu') THEN
    UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
    IF p_estado IN ('quer_fechar', 'precisa_do_jean', 'lead') THEN v_aviso := p_estado; END IF;
    -- Mudou de ideia (interessado ou lead depois de dizer não): sai da lista do não.
    IF p_estado IN ('interessado', 'lead') AND mi.negocio IS NOT NULL THEN
      DELETE FROM ml.sem_interesse WHERE numero_hmac = k.numero_hmac AND negocio = mi.negocio;
    END IF;
    -- "Não tenho interesse" não volta numa prospecção do mesmo negócio por 6 meses (DEC-103).
    IF p_estado = 'sem_interesse' AND mi.negocio IS NOT NULL THEN
      INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, mi.negocio, now() + interval '6 months')
      ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
    END IF;
  END IF;
  -- O "agora não" com a data que a pessoa deu (DEC-189): ela volta na data.
  IF p_mensagem IS NOT NULL AND mi.papel = 'prospeccao' AND p_estado = 'agora_nao' THEN PERFORM ml.anotar_volta(k.id, p_prazo); END IF;
  -- O "não" para os retornos também de quem já era lead no CRM, e o interesse de novo os devolve (DEC-515).
  IF p_mensagem IS NOT NULL AND mi.papel = 'prospeccao' THEN PERFORM ml.parar_pelo_nao(k.id, p_estado); END IF;
  -- O contato que espera o Jean e mostra interesse de novo: o estado dele fica, e a relação perdida por ela volta a lead.
  IF p_mensagem IS NOT NULL AND ml.e_contato_de_venda(k.id)
     AND (v_precisa OR (p_estado IN ('interessado', 'lead') AND ml.perdida_por_ela(k.id))) THEN
    PERFORM ml.mover_etapa_pela_conversa(k.id, 'lead');
  END IF;
  -- A IA leu a mensagem de quem voltou: o "sem interesse" desfaz a volta, sem aviso; o interesse confirma.
  IF p_mensagem IS NOT NULL THEN PERFORM ml.fechar_volta(k.id, p_estado); END IF;
  -- O lead da RXSync que disse não (DEC-607): o reconhecido fecha; o que só a IA leu avisa o Jean, uma vez.
  IF p_mensagem IS NOT NULL AND p_estado = 'sem_interesse' AND ml.nao_do_lead(k.id, v_certo, v_ja) AND v_aviso IS NULL THEN
    v_aviso := 'precisa_do_jean';
    v_leu := true;
  END IF;
  IF p_mensagem IS NOT NULL AND v_aviso IS NULL AND p_estado IS DISTINCT FROM 'sem_interesse' AND ml.avisar_que_voltou(k.id) THEN v_aviso := 'lead'; END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  -- Sem o "ok", o material, a reserva e a resposta fixa da repetida não entram; o aviso vai.
  IF v_repetida THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_respondida', 'missao_id', mi.id, 'aviso', v_aviso); END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso) || CASE WHEN v_leu THEN '{"disse_nao": true}'::jsonb ELSE '{}'::jsonb END;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.aviso_de_negocio(p_g jsonb, p_contato bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_precisa text;
BEGIN
  -- Quem voltou com interesse (DEC-523): o aviso de lead diz que voltou, e se o perdido é do Jean e fica como ele deixou.
  IF p_g->>'aviso' = 'lead' AND ml.voltou_agora(p_contato) IS NOT NULL THEN
    RETURN p_g || jsonb_build_object('detalhe', (COALESCE(ml.quem_do_aviso(p_contato, p_mensagem), '{}'::jsonb)
                                                 || jsonb_build_object('voltou', ml.voltou_agora(p_contato)))::text);
  END IF;
  -- O "não" que só a IA leu (DEC-607): só o aviso, sem escalada; a conversa segue.
  IF p_g->>'aviso' = 'precisa_do_jean' AND p_g->>'disse_nao' = 'true' THEN
    RETURN p_g || jsonb_build_object('detalhe', (COALESCE(ml.quem_do_aviso(p_contato, p_mensagem), '{}'::jsonb) || '{"disse_nao": true}'::jsonb)::text);
  END IF;
  IF p_g IS NULL OR p_g->>'aviso' IS DISTINCT FROM 'precisa_do_jean' OR NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN
    RETURN ml.com_quem_do_aviso(p_g, p_contato, p_mensagem);
  END IF;
  r := ml.perguntar_ao_jean(p_contato, p_mensagem, 'pergunta', NULL, NULL);
  -- O robô que a IA tomou por pessoa (DEC-526, trava 159): sem escalada, sem aviso e sem a resposta.
  IF r IS NULL AND ml.so_automatica(p_contato, p_mensagem) THEN
    PERFORM ml.anotar_so_automatica(p_contato);
    RETURN p_g || jsonb_build_object('aviso', NULL);
  END IF;
  IF r IS NULL THEN RETURN ml.com_quem_do_aviso(p_g, p_contato, p_mensagem); END IF;
  -- A necessidade resumida (DEC-523): o período, o volume, a tarefa, tirados do que a pessoa escreveu.
  v_precisa := ml.necessidade_aberta(p_contato, p_mensagem);
  RETURN p_g || jsonb_build_object('aviso', r->>'evento', 'missao_id', r->'missao_id', 'detalhe',
    CASE WHEN v_precisa IS NULL OR NOT ml.e_contato_de_venda(p_contato) THEN r->>'detalhe'
         ELSE ((r->>'detalhe')::jsonb || jsonb_build_object('precisa', v_precisa))::text END);
END
$fn$;

-- O "não" que chega com mais de 24 horas (a do sql/345, inteira, com uma linha a mais).
CREATE OR REPLACE FUNCTION ml.receber_com_hora(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text, p_tipo text, p_citados text[], p_numero text, p_nome text, p_segundos bigint)
RETURNS jsonb LANGUAGE plpgsql SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; m ml.mensagens; v_antes bigint; v_guardou boolean := false; v_robo boolean := false; v_resto text;
  v_em timestamptz := CASE WHEN p_segundos BETWEEN 1 AND 4102444800 THEN to_timestamp(p_segundos) END;
BEGIN
  IF v_em IS NULL OR v_em > now() - interval '1 hour' THEN
    RETURN ml.receber_e_atender(p_hmac_pessoa, p_hmac_conversa, p_grupo, p_texto, p_tipo, p_citados, p_numero, p_nome);
  END IF;
  -- A que já tinha entrado, entregue de novo na reconexão: nada a fazer, menos se for o pedido de saída.
  IF COALESCE(btrim(p_texto), '') <> '' AND NOT COALESCE((ml.conferir_entrada(p_texto)->>'sair')::boolean, false)
     AND EXISTS (SELECT 1 FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
                 WHERE k.numero_hmac = p_hmac_conversa AND x.direcao = 'entrada' AND x.texto = left(btrim(p_texto), 20000)
                   AND x.criada_em BETWEEN v_em - interval '2 minutes' AND v_em + interval '2 minutes') THEN
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  v_antes := COALESCE((SELECT max(x.id) FROM ml.mensagens x), 0);
  PERFORM set_config('ml.escrita_em', v_em::text, true);
  r := ml.receber_e_atender(p_hmac_pessoa, p_hmac_conversa, p_grupo, p_texto, p_tipo, p_citados, p_numero, p_nome);
  PERFORM set_config('ml.escrita_em', '', true);
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE x.id > v_antes AND x.direcao = 'entrada' AND x.chegou_em IS NOT NULL AND k.numero_hmac = p_hmac_conversa ORDER BY x.id DESC LIMIT 1;
  IF NOT FOUND OR r->>'acao' IN ('confirmar_saida', 'ignorar', 'transcrever') THEN RETURN r; END IF;
  -- A missão pausada: a ml.receber_e_atender só acha a do último minuto, e esta é antiga.
  IF r->>'acao' = 'nada' AND COALESCE(r->>'aviso', '') = '' THEN
    UPDATE ml.mensagens x SET estado = 'sem_resposta_ia' FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE x.id = m.id AND x.estado = 'recebida' AND k.id = x.contato_id AND k.ativo AND k.estado <> 'saiu' AND mi.estado = 'pausada'
    RETURNING x.* INTO m;
    IF NOT FOUND THEN SELECT * INTO m FROM ml.mensagens x WHERE x.id = (SELECT max(y.id) FROM ml.mensagens y JOIN ml.contatos k ON k.id = y.contato_id
                                                                       WHERE y.id > v_antes AND y.direcao = 'entrada' AND k.numero_hmac = p_hmac_conversa); END IF;
  END IF;
  IF v_em >= now() - interval '24 hours' THEN RETURN r; END IF;
  -- Mais de 24 horas: a resposta fixa que entrou na fila não sai.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'pergunta_velha' WHERE contato_id = m.contato_id AND id > m.id AND direcao = 'saida' AND tipo = 'fixa' AND estado = 'na_fila';
  UPDATE ml.mensagens SET pendente_desde = NULL WHERE id = m.id;
  -- O que o 21 faria com a mensagem, sem a IA. Quem só um robô tinha atendido e agora escreveu deixa de ser "só robô"; a automática de novo, não.
  IF ml.so_robo_na_pessoa(m.contato_id) THEN v_robo := NOT ml.desmarcar_so_robo(m.contato_id); END IF;
  -- O "não" claro vale já, como na ml.gravar_resposta (DEC-515, DEC-524, trava 150), se o que a pessoa escreveu depois dele não o desfaz.
  IF NOT v_robo AND ml.e_contato_de_venda(m.contato_id) THEN
    v_resto := (SELECT string_agg(e.texto, '. ' ORDER BY e.criada_em, e.id) FROM ml.mensagens e
                WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.automatica IS NULL AND (e.criada_em, e.id) >= (m.criada_em, m.id));
    IF ml.disse_sem_interesse(v_resto) THEN
      PERFORM ml.aplicar_estado_de_venda(m.contato_id, 'sem_interesse', NULL);
      PERFORM ml.parar_pelo_nao(m.contato_id, 'sem_interesse');
      PERFORM ml.fechar_volta(m.contato_id, 'sem_interesse');
      PERFORM ml.nao_do_lead(m.contato_id, true, true);   -- o lead e a proposta da RXSync fecham também aqui (DEC-607)
    END IF;
  END IF;
  -- Se a pessoa escreveu de novo há menos de 24 horas e essa já chegou, a IA responde a ela, com a conversa inteira.
  IF NOT v_robo AND (r->>'acao' IN ('ia', 'fixa') OR m.estado = 'sem_resposta_ia' OR r->>'aviso' = 'mensagem_depois_do_parecer'
      OR EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p WHERE p.contato_id = m.contato_id AND p.dito_em IS NULL))
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.direcao = 'entrada' AND y.id < m.id AND y.criada_em > m.criada_em
                       AND y.criada_em >= now() - interval '24 hours') THEN
    v_guardou := ml.guardar_para_o_jean(m.id, 'velha');
  END IF;
  -- Um aviso só: o de cada mensagem não sai, menos o pedido sobre os dados pessoais.
  RETURN CASE WHEN v_guardou AND r->>'aviso' IN ('quer_fechar', 'mensagem_depois_do_parecer') THEN r - 'aviso' ELSE r END || '{"acao": "nada"}';
END
$fn$;

-- Quem já tinha dito não, com clareza, e continuava aberto: só a etapa. A resposta dela já saiu depois do "não"; por isso, aqui, mensagem por mensagem.
WITH u AS (
  UPDATE ml.relacoes r SET etapa = 'perdido', motivo_perda = 'sem_interesse', etapa_por = 'ela', aberta = false, fim = 'perdido', retorno_em = NULL, atualizada_em = now()
  FROM ml.contatos k
  WHERE k.id = r.contato_id AND k.pessoa_id = r.pessoa_id AND r.tipo = 'venda_rxsync' AND r.etapa IN ('lead', 'proposta_enviada') AND r.etapa_por = 'ela'
    AND k.estado = 'sem_interesse' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND r.antes_da_volta IS NULL
    AND NOT ml.ja_passou_da_venda(r.id)
    AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND (ml.disse_sem_interesse(e.texto) OR ml.numero_errado(e.texto)))
  RETURNING r.id, r.pessoa_id, k.missao_id)
INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
SELECT u.pessoa_id, u.id, u.missao_id, 'ela', 'etapa', 'Etapa: perdido (sem interesse), acertada pelo não que já tinha dito' FROM u;
