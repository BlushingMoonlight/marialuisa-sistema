-- 267_cerca_pausada_so_responde.sql — Com a cerca pausada pelo Jean, ela para o que é iniciativa dela e continua a
--   responder quem escreve (DEC-518, trava 153; muda as travas 60 e 127). Travado.
-- Quem usa: o 74 (pausar e retomar), o 20, o 21 e o 05 (a resposta), o 22 (a fila e a saída), o 61 (os retornos), o 93 e
--   o 30 (os avisos) e o 18 (a "Ler estado").
-- Pode rodar de novo: sim (só CREATE OR REPLACE, e o ajuste do fim não muda o que já está certo).
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
-- O que é:
--   - a missão da empresa, com a cerca pausada pelo Jean e a frente ativa, fica em_andamento com pausada_pela = 'cerca':
--     tudo o que recebe, escreve e confere uma resposta funciona como sempre, e a porta de saída (a ml.reservar_envio, a
--     última conferência) só deixa passar a resposta a quem escreveu e o recado do Jean. Na dúvida, não sai;
--   - continuam parando tudo, também a resposta: o "parar tudo" (e a cerca que ele pausou), o número fora, o contato
--     segurado, pausado ou que saiu, a missão pausada à mão, o freio, a frente fora da cerca e o avx.prospeccao
--     desligado;
--   - quem escreve e fica sem resposta na empresa vira aviso ao Jean, com o porquê;
--   - no fim, as missões que a cerca já pausada segurava passam à regra nova, sem comando.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O estado: a cerca pausada pelo Jean só responde ----------
CREATE OR REPLACE FUNCTION ml.cerca_so_responde(p_frente bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT c.estado = 'pausada' AND c.pausada_por = 'jean' FROM ml.cerca c WHERE c.id), false)
     AND COALESCE((SELECT f.estado = 'ativa' FROM ml.frentes f WHERE f.id = p_frente), false)
     AND NOT COALESCE((SELECT g.parado FROM ml.estado_geral g WHERE g.id), false)
     AND (COALESCE((SELECT f.negocio FROM ml.frentes f WHERE f.id = p_frente), '') <> 'avx'
          OR ml.touch_point_ligado('avx.prospeccao'));
$fn$;
COMMENT ON FUNCTION ml.cerca_so_responde(bigint) IS 'A cerca pausada pelo Jean, com a frente ativa e sem o "parar tudo": ela responde quem escreve e não começa nada (DEC-518, trava 153).';
REVOKE ALL ON FUNCTION ml.cerca_so_responde(bigint) FROM PUBLIC;

-- A ml.e_resposta conta também a pedida, a cobrança e a vez da retomada a quem já escreveu um dia: aqui, não.
CREATE OR REPLACE FUNCTION ml.responde_a_quem_escreveu(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT m.direcao = 'saida' AND m.lote_id IS NULL AND m.iniciativa IS NULL AND NOT m.retorno
                     AND (m.chamada_em IS NOT NULL OR ml.e_resposta(m.id))
                   FROM ml.mensagens m WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.responde_a_quem_escreveu(bigint) IS 'A mensagem responde a quem escreveu (no WhatsApp ou no chat do site): fora de lote, sem ser retorno nem iniciativa dela (DEC-518, trava 153).';
REVOKE ALL ON FUNCTION ml.responde_a_quem_escreveu(bigint) FROM PUBLIC;

COMMENT ON COLUMN ml.missoes.pausada_pela IS 'Na missão da empresa: a cerca ou o freio que a segura (DEC-211). Com o estado em_andamento e "cerca", a cerca está pausada pelo Jean: ela só responde quem escreve (DEC-518).';

CREATE OR REPLACE FUNCTION ml.missoes_da_cerca()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.da_empresa AND NEW.estado IN ('em_andamento', 'aguardando') AND NOT ml.frente_trabalha(NEW.frente_id) THEN
    IF ml.cerca_so_responde(NEW.frente_id) THEN
      -- A cerca pausada pelo Jean: a missão segue, só para responder (DEC-518).
      NEW.pausada_pela := 'cerca';
    ELSE
      NEW.estado := 'pausada';
      NEW.pausada_pela := CASE WHEN (SELECT f.estado FROM ml.frentes f WHERE f.id = NEW.frente_id) = 'freada' THEN 'freio' ELSE 'cerca' END;
    END IF;
  ELSIF NEW.estado <> 'pausada' THEN
    NEW.pausada_pela := NULL;
  ELSIF TG_OP = 'UPDATE' THEN
    -- A missão pausada à mão não é da cerca: a volta da cerca não a solta.
    IF OLD.estado <> 'pausada' THEN NEW.pausada_pela := NULL; END IF;
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.missoes_da_cerca() IS 'Gatilho: a missão da empresa sem a frente trabalhando fica pausada, pela cerca ou pelo freio (trava 60); com a cerca pausada pelo Jean, segue só para responder (trava 153).';

CREATE OR REPLACE FUNCTION ml.ajustar_missoes_da_empresa()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer; n2 integer; n3 integer;
BEGIN
  -- As que andam (ou só respondem) e não podem mais: pausadas pelo gatilho (o UPDATE passa por ele).
  UPDATE ml.missoes mi SET estado = 'em_andamento'
  WHERE mi.da_empresa AND mi.estado IN ('em_andamento', 'aguardando')
    AND NOT ml.frente_trabalha(mi.frente_id) AND NOT ml.cerca_so_responde(mi.frente_id);
  GET DIAGNOSTICS n = ROW_COUNT;
  -- As que a cerca ou o freio segurava e já podem andar de novo, ou voltar a responder. A retomada_em faz o retorno e a
  -- resposta escritos antes saírem da fila e serem escritos de novo, como sempre.
  UPDATE ml.missoes mi SET estado = 'em_andamento', retomada_em = now()
  WHERE mi.da_empresa AND mi.pausada_pela IS NOT NULL
    AND ((mi.estado IN ('pausada', 'em_andamento') AND ml.frente_trabalha(mi.frente_id))
         OR (mi.estado = 'pausada' AND ml.cerca_so_responde(mi.frente_id)));
  GET DIAGNOSTICS n2 = ROW_COUNT;
  -- As que andavam quando o Jean pausou a cerca: seguem só para responder (o gatilho marca).
  UPDATE ml.missoes mi SET estado = mi.estado
  WHERE mi.da_empresa
    AND ((mi.estado IN ('em_andamento', 'aguardando') AND mi.pausada_pela IS NULL AND ml.cerca_so_responde(mi.frente_id))
         -- e a que ainda espera a aprovação só perde a marca na volta.
         OR (mi.estado = 'aguardando' AND mi.pausada_pela IS NOT NULL AND ml.frente_trabalha(mi.frente_id)));
  GET DIAGNOSTICS n3 = ROW_COUNT;
  RETURN n + n2 + n3;
END
$fn$;
COMMENT ON FUNCTION ml.ajustar_missoes_da_empresa() IS 'Pausa as missões da empresa cuja frente não trabalha, deixa só respondendo as da cerca pausada pelo Jean e retoma as que já podem andar (DEC-210, DEC-211, DEC-518).';

-- ---------- 2. A porta de saída ----------
-- A da DEC-512 (sql/261), que agora diz cerca_pausada ao que espera a cerca, sem tirar nada da fila.
CREATE OR REPLACE FUNCTION ml.liberar_envio(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  g ml.estado_geral;
  m ml.mensagens;
  k ml.contatos;
  mi ml.missoes;
  l ml.lotes;
  v_descartar text;
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem FOR UPDATE;
  IF NOT FOUND OR m.estado <> 'na_fila' OR m.direcao <> 'saida' THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'nao_esta_na_fila'); END IF;
  IF g.parado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'parar_tudo'); END IF;              -- trava 13
  IF NOT g.numero_no_ar THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'numero_fora'); END IF;   -- trava 12
  -- O que nunca pode sair, com o motivo (a ml.motivo_de_descarte, a mesma do comando do Jean; DEC-512).
  v_descartar := ml.motivo_de_descarte(m.id);
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  -- A cerca pausada pelo Jean (DEC-518, trava 153): a abertura, o retorno e o resto que é iniciativa dela esperam na
  -- fila; a resposta a quem escreveu e o recado do Jean seguem.
  IF mi.da_empresa AND ml.cerca_so_responde(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT ml.responde_a_quem_escreveu(m.id) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cerca_pausada');
  END IF;
  -- Quem escreveu antes de a abertura sair e já teve resposta dela (na pausa, isso leva dias): a abertura não sai mais.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.id > m.id AND s.estado IN ('na_fila', 'enviada')
                   AND ml.responde_a_quem_escreveu(s.id)) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'ja_em_conversa' WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', 'ja_em_conversa');
  END IF;
  -- Só o agradecimento e a resposta a quem voltou depois da missão (DEC-178) chegam aqui com a missão encerrada; a
  -- resposta depois da missão não espera a missão (ela já acabou, ou o contato saiu dela), menos a pausa.
  -- A missão pausada segura também a resposta a quem saiu dela como "não atende".
  IF mi.estado = 'encerrada' OR (m.depois_da_missao AND mi.estado <> 'pausada') THEN NULL;
  -- O recado do Jean sai com a missão pausada ou com o parecer pronto (DEC-097); na que ainda espera a aprovação do
  -- primeiro lote, espera com ela, para não chegar antes da primeira mensagem.
  -- O agradecimento também (o do "esquecer", DEC-145).
  ELSIF mi.estado <> 'em_andamento' AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- O jean.tudo desligado segura tudo do papel 1 (a parte pessoal), menos a ordem do Jean (o recado e o agradecimento),
  -- como a pausa (DEC-308). Os papéis 2, 3 e 4 não passam por aqui.
  IF COALESCE(mi.marca, 'jean') = 'jean' AND COALESCE(mi.papel_negocio, CASE WHEN mi.papel = 'prospeccao' THEN 4 ELSE 1 END) = 1
     AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento') AND NOT ml.touch_point_ligado('jean.tudo') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'jean_parado');
  END IF;
  -- A prospecção da AVX só com o avx.prospeccao ligado (DEC-462, trava 140): desligado (ou o avx.tudo), a iniciativa
  -- dela (a abertura, o lote, o retorno) fica na fila; a resposta a quem escreveu, a ordem do Jean e a parte que
  -- continua uma mensagem seguem.
  IF mi.papel = 'prospeccao' AND mi.negocio = 'avx' AND (m.iniciativa IS NOT NULL OR m.retorno OR NOT ml.sai_na_hora(m.id))
     AND NOT ml.continua_parte(m.id) AND NOT ml.touch_point_ligado('avx.prospeccao') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'avx_prospeccao_desligada');
  END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  -- A parte 2 ou 3 de uma mensagem cuja primeira já saiu (a abertura em duas, a resposta separada) continua o que
  -- começou: não espera de novo a janela nem o ritmo (DEC-195).
  -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) espera a janela, mesmo a quem já escreveu
  -- (DEC-277): ela entrou na fila na janela, mas a pausa ou o número fora podem tê-la segurado até a noite.
  IF (m.iniciativa IS NOT NULL OR NOT ml.sai_na_hora(m.id)) AND NOT ml.continua_parte(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  -- O ritmo da prospecção, o que o Jean mandou no briefing (trava 30, DEC-101): só a iniciativa dela.
  IF mi.papel = 'prospeccao' AND NOT ml.sai_na_hora(m.id) AND NOT ml.continua_parte(m.id) THEN
    v_descartar := ml.ritmo_segura(mi.id);
    -- O retorno (DEC-182) segue o ritmo (o por dia e o intervalo), mas o "parar em" do ritmo só para as aberturas: o
    -- acompanhamento de quem se interessou precisa chegar a um fim (DEC-184).
    IF v_descartar = 'ritmo_parou' AND m.retorno THEN v_descartar := NULL; END IF;
    IF v_descartar IS NOT NULL THEN RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar); END IF;
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126), repartida entre as frentes (DEC-423): a primeira mensagem da
  -- empresa, sem cota no horário ou fora da vez da frente dela, volta ao fim da fila (o 22 marca a tentativa) e não prende
  -- as outras; a ml.reservar_envio conta de verdade, na hora de sair.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) AND ml.cota_do_horario_cheia(m.id) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cota_do_horario');
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;

-- A última conferência, logo antes de mandar: com a cerca pausada pelo Jean, só a resposta passa.
CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; g ml.estado_geral; k ml.contatos; mi ml.missoes; l ml.lotes; p ml.mensagens;
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  -- Na hora de mandar, confere de novo o que pode ter mudado desde a fila (DEC-145), sem refazer a janela nem o ritmo
  -- (a fila já fez, e a própria mensagem contaria no ritmo): o "parar tudo", o número, o bloqueio, a lista dos que ela
  -- não responde, quem saiu e a missão.
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'bloqueado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF k.estado = 'saiu' THEN RETURN false; END IF;
  -- O contato pausado (DEC-241, trava 69): nada sai, nem a mensagem que tinha começado a sair antes da pausa e vai
  -- tentar de novo; só o recado do Jean.
  IF k.pausado_em IS NOT NULL AND COALESCE(l.tipo, '') <> 'recado' THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'contato_pausado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  -- A missão da empresa (DEC-242): só com a frente trabalhando (a cerca ligada, a frente ativa, sem o "parar tudo"),
  -- em qualquer estado da missão; o recado do Jean passa. Com a cerca pausada pelo Jean, passa também a resposta a quem
  -- escreveu, e só ela (DEC-518, trava 153).
  IF mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT (ml.cerca_so_responde(mi.frente_id) AND ml.responde_a_quem_escreveu(m.id)) THEN RETURN false; END IF;
  IF mi.estado <> 'em_andamento' AND NOT (m.depois_da_missao AND mi.estado <> 'pausada')
     AND NOT (mi.estado = 'encerrada' AND COALESCE(l.tipo, '') = 'agradecimento')
     AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN false;
  END IF;
  -- A parte 2 ou 3 só sai depois da 1; se a 1 não vai sair (retida, descartada), a irmã fica retida junto.
  IF m.parte_de IS NOT NULL THEN
    SELECT * INTO p FROM ml.mensagens WHERE id = m.parte_de;
    IF p.estado IN ('retida', 'descartada') THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida' WHERE id = m.id AND estado = 'na_fila';
      RETURN false;
    END IF;
    IF p.estado <> 'enviada' THEN RETURN false; END IF;
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa a um contato novo, por último,
  -- para contar só a que vai sair agora; fora da cota, espera na fila.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = p_mensagem AND estado = 'na_fila'
                   AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz) THEN
      RETURN false;
    END IF;
    IF NOT ml.contar_abordagem(m.id) THEN RETURN false; END IF;
  END IF;
  UPDATE ml.mensagens SET tentou_em = 'infinity', enviando_em = now()
  WHERE id = p_mensagem AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  RETURN FOUND;
END
$fn$;

-- ---------- 3. O que ela começa sozinha nem é escrito com a cerca pausada ----------
CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE(relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_hoje integer; v_resta integer;
BEGIN
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
  WHERE retorno AND estado = 'na_fila' AND criada_em < now() - interval '20 hours';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR g.retornos_pausados OR NOT g.numero_no_ar THEN RETURN; END IF;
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
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      AND NOT g.parado AND NOT g.retornos_pausados AND g.numero_no_ar
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
      AND (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
           AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) < 10
      -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
      AND (NOT ml.so_responder_na_marca(k.id)
           OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())));
$fn$;

CREATE OR REPLACE FUNCTION ml.contatos_para_lembrar()
RETURNS TABLE(contato_id bigint)
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.ativo AND k.estado = 'contatado' AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
    -- A prospecção só com o retorno a frio que o Jean ligou na missão (DEC-183).
    AND (mi.papel = 'orcamento' OR (mi.papel = 'prospeccao' AND mi.retorno_a_frio))
    AND (mi.prazo_decisao IS NULL OR mi.prazo_decisao >= (now() AT TIME ZONE 'America/Sao_Paulo')::date)
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada')
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    AND (SELECT count(*) FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada') = 1
    -- No orçamento, entre 2 e 3 dias depois; na prospecção, de 3 a 5 dias úteis depois da abertura (DEC-183). O 23, uma
    -- vez por dia, pergunta à IA uma vez só; se ela não quis lembrar, fica assim.
    AND CASE WHEN mi.papel = 'orcamento' THEN
          (SELECT max(s.enviada_em) FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada')
          BETWEEN now() - interval '3 days' AND now() - interval '2 days'
        ELSE
          (SELECT ml.somar_dias_uteis(max(s.enviada_em), 3) <= now() AND ml.somar_dias_uteis(max(s.enviada_em), 5) > now()
           FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada')
          AND NOT EXISTS (SELECT 1 FROM ml.mensagens d WHERE d.contato_id = k.id AND d.direcao = 'saida' AND d.lote_id IS NULL
                            AND d.estado = 'descartada' AND d.motivo = 'lembrete_velho')
        END
  ORDER BY k.id;
$fn$;

CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE(retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint;
BEGIN
  -- O que para: quem saiu (o "pare" vale para todas as marcas, trava 1), foi esquecido, respondeu depois do evento (menos
  -- o check-in, que continua até o 30º dia), tem reunião (a retomada), passou do prazo, ou o touch point desligou.
  -- A clínica que quer cancelar ou parou de usar e respondeu: o Jean é avisado (a conversa fica na "Ler conversa").
  FOR x IN
    WITH u AS (
  UPDATE ml.retomadas r SET estado = CASE WHEN s.motivo IN ('prazo', 'tres_contatos') THEN 'fim' ELSE 'parada' END, motivo = s.motivo, acabou_em = now()
  FROM (SELECT r2.id, CASE
          WHEN k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
            OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
            OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          WHEN now() > r2.evento_em + ml.prazo_do_caso(r2.gatilho) THEN 'prazo'
          -- A vez que já escreveu o que pode (o <marca>.retomada desligado depois da 1ª) acaba aqui (DEC-276).
          WHEN r2.passo >= ml.vezes_do_caso(r2.marca, r2.gatilho) THEN 'tres_contatos'
          WHEN NOT ml.retomada_ligada(r2.marca, r2.gatilho) THEN 'desligada'
        END AS motivo
        FROM ml.retomadas r2 LEFT JOIN ml.contatos k ON k.id = r2.contato_id
        WHERE r2.estado IN ('esperando', 'ativa')) s
  WHERE r.id = s.id AND s.motivo IS NOT NULL
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.motivo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, NULL) || '{"respondeu": true}')::text;
    RETURN NEXT;
  END LOOP;
  DELETE FROM ml.retomadas WHERE acabou_em < now() - interval '6 months';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- O contato da missão permanente que esperava a outra conversa do número acabar volta a ficar ativo quando o número
  -- fica livre (DEC-031): a outra conversa da permanente fica inativa depois de 7 dias sem mensagem (ml.limpar_permanente).
  UPDATE ml.contatos k SET ativo = true
  FROM ml.retomadas r, ml.missoes mi
  WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa') AND mi.id = k.missao_id AND mi.permanente AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id);
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam. A vez
  -- que já foi no aviso do lead novo da mesma pessoa e marca (ou vai, com o lead ainda na fila) não avisa de novo: o
  -- Jean recebe um aviso por pessoa (DEC-285). A avisada_em fica marcada nos dois casos.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada',
                                             'ficha.concluida', 'chat.iniciado')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL AND NOT ml.vez_no_aviso_do_lead(u.id) ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    -- Quantas vezes ela vai escrever (1 só com a entrada; 3 com a retomada), para o aviso dizer o certo (DEC-276).
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)
                || jsonb_build_object('vezes', ml.vezes_do_caso(x.marca, x.gatilho)))::text;
    RETURN NEXT;
  END LOOP;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- da pessoa na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        -- O chat do site tem a vez dele, de minuto em minuto e fora da janela (ml.chats_a_fazer, o 93, DEC-284).
        AND r.gatilho <> 'chat.iniciado'
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        -- Nada da pessoa na fila, em qualquer contato dela na marca (DEC-285).
        AND NOT ml.numero_tem_fila(k.id)
        -- Uma vez por pessoa na rodada (o número dentro da marca, DEC-285): a outra fica para a próxima (a primeira põe
        -- algo na fila). A vez do chat não conta aqui (DEC-285, correção): ela não sai por esta lista, e antes podia
        -- segurar a vez de outra entrada da pessoa até acabar.
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 JOIN ml.contatos k3 ON k3.id = r3.contato_id
                        WHERE k3.numero_hmac = k.numero_hmac AND k3.marca IS NOT DISTINCT FROM k.marca
                          AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.marca, r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho)
                          AND r3.gatilho <> 'chat.iniciado')
      ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET passo = r.passo + 1, ultima_vez_em = now(),
        estado = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'fim' ELSE r.estado END,
        motivo = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'tres_contatos' END,
        acabou_em = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN now() END,
        -- A retomada e o onboarding: o 2º no dia útil seguinte; o 3º, o último, no 4º dia depois do evento. O WhatsApp:
        -- o 2º 1 hora depois. O check-in: o 2º no 30º dia do go-live.
        proximo_em = CASE WHEN r.gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour'
                          WHEN r.gatilho = 'cliente.golive' THEN r.evento_em + interval '30 days'
                          ELSE CASE r.passo + 1 WHEN 1 THEN ml.somar_dias_uteis(now(), 1)
                                                WHEN 2 THEN GREATEST(ml.somar_dias_uteis(now(), 1), r.evento_em + interval '3 days') END END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.passo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
  LOOP
    retomada_id := x.id; contato_id := x.contato_id; missao_id := x.k_missao;
    IF x.gatilho = 'cobranca.atrasada' THEN
      -- A cobrança: só o texto aprovado, sem a IA (trava 85); sem ele, nada sai e o Jean é avisado.
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe);
      IF v_txt IS NULL THEN
        UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      ELSE
        v_fila := ml.enfileirar_resposta(x.contato_id, v_txt, 'texto');
        PERFORM ml.marcar_iniciativa(v_fila, 'cobranca');
      END IF;
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retomada_vale(p_retomada bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT r.passo > 0 AND (r.estado = 'ativa' OR (r.estado = 'fim' AND r.motivo = 'tres_contatos'))
       AND r.gatilho <> 'cobranca.atrasada'
       AND COALESCE(r.acabou_em, now()) > now() - interval '2 hours'
       AND k.ativo AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pausado_em IS NULL
       AND mi.estado = 'em_andamento'
       -- A resposta a quem chamou no chat do site segue com a cerca pausada (DEC-518).
       AND (mi.pausada_pela IS NULL OR r.gatilho = 'chat.iniciado') AND ml.retomada_ligada(r.marca, r.gatilho)
       -- No check-in, a resposta ao 3º dia não para o 30º: conta só a resposta depois da vez de agora.
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada'
                         AND m.criada_em >= CASE WHEN r.gatilho = 'cliente.golive' THEN COALESCE(r.ultima_vez_em, r.evento_em) ELSE r.evento_em END)
       -- Nada na fila da pessoa, em qualquer contato dela na marca (DEC-285).
       AND NOT ml.numero_tem_fila(k.id)
    FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.id = p_retomada), false);
$fn$;

CREATE OR REPLACE FUNCTION ml.mensagens_pedidas_a_enfileirar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; p ml.mensagens_pedidas; k ml.contatos; mi ml.missoes; v_txt text; v_motivo text; n integer := 0;
BEGIN
  -- O que aconteceu com a mensagem que foi à fila: saiu (enviada), foi tirada (descartada, com o motivo dela: o "pare",
  -- a iniciativa velha, a missão encerrada...) ou ficou retida; a que sumiu (o contato apagado) conta como descartada.
  UPDATE ml.mensagens_pedidas q SET
    estado = CASE WHEN f.id IS NULL THEN 'descartada' WHEN f.estado = 'enviada' THEN 'enviada' WHEN f.estado = 'retida' THEN 'retida' ELSE 'descartada' END,
    motivo = CASE WHEN f.id IS NULL THEN 'apagada' WHEN f.estado = 'enviada' THEN NULL ELSE COALESCE(f.motivo, 'sem_motivo') END,
    acabou_em = now()
  FROM ml.mensagens_pedidas q2 LEFT JOIN ml.mensagens f ON f.id = q2.mensagem_id
  WHERE q.id = q2.id AND q2.estado = 'na_fila' AND (f.id IS NULL OR f.estado <> 'na_fila');
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  FOR p IN SELECT * FROM ml.mensagens_pedidas WHERE estado = 'esperando' ORDER BY id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    SELECT * INTO k FROM ml.contatos WHERE id = p.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    v_txt := ml.texto_do_modelo(p.marca, p.modelo);
    v_motivo := CASE
      WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
        OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.estado = 'saiu')
        OR EXISTS (SELECT 1 FROM ml.nao_responder x WHERE x.numero_hmac = k.numero_hmac) THEN 'saiu'
      -- O desligado para (também o "parar tudo" e o "tudo" da empresa, que desligam os touch points dela).
      WHEN NOT ml.touch_point_ligado(p.marca || '.mensagem_pedido') OR NOT ml.touch_point_ligado(p.marca || '.conhecimento') THEN 'desligada'
      WHEN v_txt IS NULL THEN 'sem_texto'
      WHEN p.recebida_em < now() - interval '2 days' THEN 'prazo'
    END;
    IF v_motivo IS NOT NULL THEN
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = v_motivo, acabou_em = now() WHERE id = p.id;
      CONTINUE;
    END IF;
    -- Espera: o número fora do ar, a janela da missão e do contato, o contato ativo e livre, nada da pessoa na fila em
    -- nenhum contato dela na marca (nem os balões de um envio saindo, DEC-285). O que ela faz porque o negócio pediu é
    -- iniciativa dela (DEC-026).
    CONTINUE WHEN NOT g.numero_no_ar OR NOT k.ativo OR k.pausado_em IS NOT NULL OR mi.estado <> 'em_andamento' OR mi.pausada_pela IS NOT NULL
      OR NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())
      OR ml.numero_tem_fila(k.id);
    UPDATE ml.mensagens_pedidas SET estado = 'na_fila', acabou_em = now(),
      mensagem_id = ml.enfileirar_resposta(k.id, v_txt, 'texto') WHERE id = p.id;
    PERFORM ml.marcar_iniciativa((SELECT x.mensagem_id FROM ml.mensagens_pedidas x WHERE x.id = p.id), 'pedida');
    n := n + 1;
  END LOOP;
  DELETE FROM ml.mensagens_pedidas WHERE recebida_em < now() - interval '30 days';
  RETURN n;
END
$fn$;

-- ---------- 4. O Jean sabe de quem ficou sem resposta, também na empresa ----------
-- O retorno vencido que espera a cerca continua avisado uma vez, com o motivo certo.
CREATE OR REPLACE FUNCTION ml.retorno_preso(p_relacao bigint)
RETURNS text
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.segurada_em IS NOT NULL THEN 'conversa_segurada'
    WHEN k.pausado_em IS NOT NULL THEN 'contato_pausado'
    WHEN ml.so_responder_na_marca(k.id)
         AND NOT EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id)) THEN 'so_responder'
    WHEN mi.estado <> 'encerrada' AND mi.pausada_pela IS NOT NULL THEN CASE mi.pausada_pela WHEN 'freio' THEN 'frente_freada' ELSE 'cerca_pausada' END
    WHEN mi.estado = 'pausada' THEN 'missao_pausada'
    WHEN EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id) THEN 'outra_conversa' END
  FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
    AND (r.retornos_feitos < ml.retornos_maximos(r.id)
         -- O contato antigo segurado ou pausado cuja relação a ml.religar_relacoes não leva ao contato de agora: a missão
         -- dele acabou (nenhum retorno por ela), mas a pessoa está noutra do mesmo negócio, e o Jean precisa saber.
         OR (NOT k.ativo AND (k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL) AND r.etapa <> 'contatado' AND r.retornos_feitos = 0
             AND EXISTS (SELECT 1 FROM ml.contatos a WHERE a.numero_hmac = k.numero_hmac AND a.ativo AND a.id <> k.id AND a.pessoa_id = r.pessoa_id
                           AND a.estado <> 'saiu' AND a.esquecido_em IS NULL AND a.apagado_em IS NULL AND ml.tipo_do_contato(a.id) = r.tipo)))
    AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
    AND NOT ml.so_robo_na_pessoa(k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila');
$fn$;

CREATE OR REPLACE FUNCTION ml.por_que_nao_responde(p_contato bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.segurada_em IS NOT NULL THEN jsonb_build_object('parada', 'conversa_segurada')
    WHEN k.pausado_em IS NOT NULL THEN (
      SELECT jsonb_strip_nulls(jsonb_build_object('parada', 'contato_pausado', 'esc', e.id,
        -- Como o Jean destrava: "e a resposta" quando ela sai como ele escreveu; "e o que eu faço" quando vai à IA.
        'como', CASE WHEN e.id IS NULL THEN NULL WHEN ml.resposta_do_jean_literal(e.id) THEN 'resposta' ELSE 'orientacao' END))
      FROM (SELECT 1) um LEFT JOIN LATERAL (SELECT x.id FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'esperando'
                                           ORDER BY x.id DESC LIMIT 1) e ON true)
    -- A missão da empresa parada pelo freio, ou pela cerca de um jeito que não deixa nem responder (o "parar tudo", a
    -- frente fora da cerca, o touch point da AVX desligado): a missão dela não se retoma pelo 12 (DEC-518).
    WHEN k.ativo AND mi.da_empresa AND mi.estado = 'pausada' AND mi.pausada_pela = 'freio' THEN jsonb_build_object('parada', 'frente_freada', 'frente', mi.frente_id)
    WHEN k.ativo AND mi.da_empresa AND mi.estado = 'pausada' AND mi.pausada_pela = 'cerca' THEN jsonb_build_object('parada', 'empresa_parada')
    WHEN k.ativo AND mi.estado = 'pausada' THEN jsonb_build_object('parada', 'missao_pausada')
  END
  FROM ml.contatos k LEFT JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato;
$fn$;

CREATE OR REPLACE FUNCTION ml.respostas_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v jsonb := '[]'; v_por jsonb; v_motivo text; g ml.estado_geral; v_teto boolean;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('respostas_para_avisar'));
  -- 1. Quem respondeu depois de pelo menos 1 hora sem escrever (DEC-353), agora com o porquê, quando ela não responde.
  FOR x IN
    SELECT k.id, k.missao_id, k.marca, k.nome, k.numero, min(m.criada_em) AS em
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      -- A resposta automática da empresa não é resposta (DEC-500, trava 129): a marcada pelo 21 nunca conta; a que tem o
      -- texto pronto espera 3 minutos, o tempo de o 21 conferir (o silêncio e a conferência antes da IA).
      AND m.automatica IS NULL
      AND (ml.resposta_automatica(m.texto) IS NULL OR m.criada_em < now() - interval '3 minutes')
      -- A que chegou rápido demais na abertura espera 5 (DEC-515): o 21 só a confere depois do último balão.
      AND (m.criada_em < now() - interval '5 minutes' OR NOT ml.automatica_da_abertura(m.id))
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- O contato da secretária já avisa pelo recado (DEC-110, DEC-376), e o grupo não é uma pessoa: nenhum dos dois.
      AND k.tipo <> 'grupo'
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria')
      AND (k.resposta_avisada_em IS NULL OR k.resposta_avisada_em < m.criada_em)
      AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada'
                  AND s.criada_em < m.criada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <> m.id
                      AND e.automatica IS NULL
                      AND e.criada_em < m.criada_em AND e.criada_em > m.criada_em - interval '1 hour')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
    GROUP BY k.id, k.missao_id, k.marca, k.nome, k.numero
    ORDER BY k.id
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    -- O porquê já foi dito: a mesma mensagem não vira um segundo aviso pela parte 2.
    UPDATE ml.contatos SET resposta_avisada_em = now(),
      sem_resposta_avisada_em = CASE WHEN v_por IS NOT NULL THEN now() ELSE sem_resposta_avisada_em END
    WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  -- 2. A mensagem que ficou sem resposta (DEC-419): a "sem resposta da IA" (a IA que falhou ou a missão pausada) e a do
  -- contato pausado ou da conversa segurada, que ninguém responde, depois de 1 minuto. Uma vez por contato a cada hora.
  -- Fica de fora: a IA parada e o teto de verba (já avisam o Jean, uma vez, e o 05 responde quando voltarem), o áudio
  -- ainda na transcrição (a resposta vem com ele), a mensagem que a resposta fixa atendeu, a que já tem resposta, a que
  -- abriu a escalada que espera ou veio antes dela (o aviso da escalada já saiu), quem saiu, o grupo, a lista do não, os
  -- bloqueados. Na empresa de agentes (DEC-518), só quando há um porquê (a conversa segurada, o contato ou a missão
  -- pausados, o freio), e nunca pela mensagem automática; o erro da IA continua com os alarmes dela.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  v_teto := COALESCE((SELECT vb.cortada IS NOT NULL FROM ml.verba vb WHERE vb.id), false);
  FOR x IN
    SELECT DISTINCT ON (k.id) k.id, k.missao_id, k.marca, k.nome, k.numero, m.estado AS estado_msg
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.tipo <> 'grupo'
      AND (k.sem_resposta_avisada_em IS NULL OR (k.sem_resposta_avisada_em < m.criada_em AND k.sem_resposta_avisada_em < now() - interval '1 hour'))
      AND NOT ml.tratada_pela_fixa(m.id)
      AND m.id > COALESCE((SELECT max(e.mensagem_id) FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando'), 0)
      AND (NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.da_empresa)
           OR (ml.por_que_nao_responde(k.id) IS NOT NULL AND m.automatica IS NULL AND NOT COALESCE(ml.so_texto_pronto(m.texto), false)))
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.id > m.id
                      AND s.estado IN ('na_fila', 'enviada', 'enviando'))
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND ((m.estado = 'sem_resposta_ia' AND NOT COALESCE(g.ia_parada, false) AND NOT v_teto
            AND (k.audio_chegou_em IS NULL OR k.audio_chegou_em < now() - interval '3 minutes'))
           OR (m.estado = 'recebida' AND m.criada_em < now() - interval '1 minute'
               AND (k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL)))
    ORDER BY k.id, m.id DESC
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    v_motivo := COALESCE(v_por->>'parada', CASE WHEN x.estado_msg = 'sem_resposta_ia' THEN 'erro_da_ia' END);
    CONTINUE WHEN v_motivo IS NULL;
    UPDATE ml.contatos SET sem_resposta_avisada_em = now(), resposta_avisada_em = now() WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id, 'sem_resposta', true, 'parada', v_motivo)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  RETURN v;
END
$fn$;

-- ---------- 5. A cerca que já está pausada passa à regra nova, sem comando ----------
-- Só as missões que a cerca segurava: a pausada à mão, a freada e o contato segurado ficam como estão.
DO $do$ BEGIN PERFORM ml.ajustar_missoes_da_empresa(); END $do$;
