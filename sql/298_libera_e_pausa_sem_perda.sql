-- 298_libera_e_pausa_sem_perda.sql — A resposta que o Jean liberou e a pergunta de quem esperava não se perdem quando a conversa é
-- segurada e solta, nem quando a missão é pausada no meio (DEC-551; travas 104 e 159).
-- Quem usa: o 12 (ml.soltar_conversas), o 21 (ml.gravar_resposta, ml.guardar_para_a_volta) e o 22 (ml.reler_quentes).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Não muda dado nenhum ao ser aplicado, e não acorda conversa de antes.
-- O que é:
--   1. Soltar a conversa: a resposta com o texto do Jean, ou cujo primeiro balão já saiu, volta à fila, se ninguém escreveu depois; a
--      que a IA escreveu pelo "libera" é escrita de novo, com a ordem dele valendo.
--   2. A missão pausada enquanto o 21 prepara a resposta (também a do "libera"): a mensagem fica como a que chega na pausa (DEC-145),
--      o Jean é avisado como nela, e o 05 responde na volta.
-- Nada sai por aqui: tudo passa pela fila, com as travas de sempre (o "parar tudo", quem saiu, a lista, a resposta velha).
-- Funções recriadas a partir da última versão: soltar_conversas (120), reler_quentes (291) e gravar_resposta (291).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A mensagem que a pausa pegou no meio ----------
CREATE OR REPLACE FUNCTION ml.guardar_para_a_volta(p_entrada bigint)
RETURNS boolean
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH g AS (
    UPDATE ml.mensagens m SET estado = 'sem_resposta_ia'
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE m.id = p_entrada AND m.direcao = 'entrada' AND m.estado = 'recebida' AND m.automatica IS NULL AND NOT m.depois_da_missao
      AND k.id = m.contato_id AND k.ativo AND k.estado <> 'saiu' AND mi.estado = 'pausada'
      AND NOT ml.tratada_pela_fixa(m.id) AND NOT ml.ia_ja_respondeu(m.id)
      -- A que já está com o Jean (a pergunta, a retida) espera por ele.
      AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'esperando' AND x.mensagem_id >= m.id)
    RETURNING 1)
  SELECT EXISTS (SELECT 1 FROM g);
$fn$;
COMMENT ON FUNCTION ml.guardar_para_a_volta(bigint) IS 'O 21: a missão foi pausada enquanto ele preparava a resposta; a mensagem fica para o 05 responder depois do retomar, como a que chega na pausa (DEC-551, DEC-145).';
REVOKE ALL ON FUNCTION ml.guardar_para_a_volta(bigint) FROM PUBLIC;

-- ---------- 2. A gravação do 21 ----------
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
  IF p_mensagem IS NOT NULL AND v_aviso IS NULL AND p_estado IS DISTINCT FROM 'sem_interesse' AND ml.avisar_que_voltou(k.id) THEN v_aviso := 'lead'; END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  -- Sem o "ok", o material, a reserva e a resposta fixa da repetida não entram; o aviso vai.
  IF v_repetida THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_respondida', 'missao_id', mi.id, 'aviso', v_aviso); END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;

-- ---------- 3. Soltar a conversa (o 12) ----------
CREATE OR REPLACE FUNCTION ml.soltar_conversas(p_missao bigint, p_escolhidos bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; v_voltaram integer := 0; v_tiradas integer := 0; v_responder integer := 0; c bigint; v_entrada bigint;
        v_volta bigint[]; v_presas bigint[]; v_abertas bigint[]; v_lib boolean;
BEGIN
  SELECT COALESCE(array_agg(x.id ORDER BY x.id), '{}') INTO v_ids
  FROM (SELECT k.id FROM ml.contatos k
        WHERE k.missao_id = p_missao AND k.segurada_em IS NOT NULL
          AND (COALESCE(cardinality(p_escolhidos), 0) = 0 OR k.id = ANY (p_escolhidos))
        FOR UPDATE) x;
  IF cardinality(v_ids) = 0 THEN RETURN jsonb_build_object('soltos', 0); END IF;
  -- As respostas a quem escreveu (só a primeira parte de cada) que a conversa segurada prendeu, ou não deixou entrar na fila.
  v_presas := ARRAY(SELECT h.id FROM ml.mensagens h
    WHERE h.contato_id = ANY (v_ids) AND h.direcao = 'saida' AND h.parte_de IS NULL AND h.lote_id IS NULL AND h.tipo = 'texto'
      AND h.iniciativa IS NULL AND NOT h.retorno AND h.chamada_em IS NULL
      AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE (p.id = h.id OR p.parte_de = h.id)
                    AND ((p.estado = 'retida' AND p.motivo = 'segurada') OR (p.estado = 'descartada' AND p.motivo = 'contato_segurado')))
      -- Só se a conversa não andou: nem a pessoa, nem o recado do Jean, nem outra resposta depois dela.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = h.contato_id AND y.id > h.id AND y.parte_de IS DISTINCT FROM h.id
                        AND ((y.direcao = 'saida' AND y.lote_id IS NULL AND y.tipo <> 'fixa' AND NOT y.retorno AND y.iniciativa IS NULL AND y.estado IN ('na_fila', 'enviada'))
                             OR ml.situacao_do_recado(y.id) IN ('saiu', 'saindo'))));
  -- Volta à fila, inteira, a que leva o texto do Jean (as palavras dele, a que ele soltou) ou cujo primeiro balão já saiu, se a
  -- pessoa não escreveu depois (DEC-551). A de mais de 24 horas, ou de antes da retomada, a fila manda escrever de novo, como sempre.
  v_volta := ARRAY(SELECT h.id FROM ml.mensagens h WHERE h.id = ANY (v_presas)
      AND (h.palavras_do_jean OR h.liberada_pelo_jean OR h.estado = 'enviada'
           OR EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = h.contato_id AND x.estado = 'usada' AND x.usada_em = h.criada_em AND x.liberada_em = x.usada_em))
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada' AND e.id > h.id
                        AND e.automatica IS NULL AND NOT ml.tratada_pela_fixa(e.id)));
  -- A que a IA escreveu pelo "libera" é escrita de novo: a ordem dele, com a orientação, volta a valer (DEC-551).
  v_abertas := ARRAY(SELECT DISTINCT ON (x.contato_id) x.id FROM ml.escaladas x JOIN ml.mensagens h ON h.contato_id = x.contato_id AND h.criada_em = x.usada_em
    WHERE h.id = ANY (v_presas) AND NOT h.id = ANY (v_volta) AND x.estado = 'usada' AND x.liberada_em IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens w WHERE w.id = ANY (v_volta) AND w.contato_id = x.contato_id)
    ORDER BY x.contato_id, (x.orientacao IS NOT NULL) DESC, x.id DESC);
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = ANY (v_ids);
  -- A resposta velha sai (a conversa pode ter andado); o que era de um lote volta para a fila, na ordem.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'segurada_solta'
  WHERE contato_id = ANY (v_ids) AND estado = 'retida' AND motivo = 'segurada' AND lote_id IS NULL
    AND NOT COALESCE(parte_de, id) = ANY (v_volta);
  GET DIAGNOSTICS v_tiradas = ROW_COUNT;
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, tentou_em = NULL
  WHERE contato_id = ANY (v_ids) AND ((estado = 'retida' AND motivo = 'segurada' AND lote_id IS NOT NULL)
    OR (COALESCE(parte_de, id) = ANY (v_volta) AND ((estado = 'retida' AND motivo = 'segurada') OR (estado = 'descartada' AND motivo = 'contato_segurado'))));
  GET DIAGNOSTICS v_voltaram = ROW_COUNT;
  UPDATE ml.escaladas SET estado = 'liberada', usada_em = NULL WHERE id = ANY (v_abertas);
  -- A última mensagem do contato que ficou sem resposta volta ao 21 (pela ml.reler_quentes, no 22).
  FOREACH c IN ARRAY v_ids LOOP
    SELECT max(e.id) INTO v_entrada FROM ml.mensagens e WHERE e.contato_id = c AND e.direcao = 'entrada';
    -- O "libera" que ainda não virou resposta (dado com a conversa segurada, ou devolvido acima) também volta, mesmo com o "vou
    -- confirmar" depois da pergunta (DEC-551).
    v_lib := EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = c AND x.estado = 'liberada'
                       AND (x.id = ANY (v_abertas) OR (x.tipo IN ('pergunta', 'retida') AND x.orientacao IS NOT NULL)))
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens w WHERE w.id = ANY (v_volta) AND w.contato_id = c);
    IF v_lib THEN
      SELECT max(e.id) INTO v_entrada FROM ml.mensagens e WHERE e.contato_id = c AND e.direcao = 'entrada' AND NOT ml.tratada_pela_fixa(e.id);
    END IF;
    IF v_entrada IS NOT NULL AND (v_lib OR NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = c AND s.direcao = 'saida'
         AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada'))) THEN
      UPDATE ml.contatos SET responder_ao_soltar = v_entrada WHERE id = c;
      v_responder := v_responder + 1;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('soltos', cardinality(v_ids), 'voltaram', v_voltaram, 'tiradas', v_tiradas, 'vai_responder', v_responder);
END
$fn$;

-- ---------- 4. A que volta à IA depois de solta (o 22) ----------
CREATE OR REPLACE FUNCTION ml.reler_quentes()
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE m ml.mensagens; k ml.contatos; v_andou boolean; v_entrada bigint; v_jean text; v_lib boolean;
BEGIN
  FOR k IN SELECT * FROM ml.contatos x WHERE x.responder_ao_soltar IS NOT NULL AND x.segurada_em IS NULL
             ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    -- O "libera" do Jean que ainda não virou resposta (DEC-551): o "vou confirmar" de antes não conta como resposta, e, com um
    -- recado dele por terminar, a mensagem espera a conferência em vez de se perder.
    v_lib := EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada');
    v_jean := ml.jean_ja_respondeu(k.responder_ao_soltar);
    CONTINUE WHEN v_lib AND v_jean IN ('saindo', 'depois');
    UPDATE ml.contatos SET responder_ao_soltar = NULL, relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = k.id)
    WHERE id = k.id;
    -- A que um recado do Jean respondeu, ou que a conferência dele vai olhar, não volta por aqui (DEC-544).
    IF v_jean IS NULL AND (v_lib OR NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                     AND s.id > k.responder_ao_soltar AND s.estado IN ('na_fila', 'enviada'))) THEN
      -- Os recados que já terminaram contam como conferidos: a mensagem volta à IA por aqui, e não duas vezes (DEC-544).
      UPDATE ml.mensagens x SET baloes_conferidos_em = now()
      WHERE x.contato_id = k.id AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND x.estado <> 'na_fila' AND x.baloes_conferidos_em IS NULL AND ml.situacao_do_recado(x.id) IS NOT NULL;
      -- Com uma automática da empresa por último, o 21 não escreveria a resposta liberada: o Jean é avisado (DEC-551).
      IF v_lib AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k.id AND y.direcao = 'entrada' AND y.id >= k.responder_ao_soltar AND y.automatica IS NOT NULL) THEN
        RETURN QUERY SELECT k.responder_ao_soltar, 'conferir_resposta'::text, NULL::text, NULL::text,
          'a última mensagem de ' || COALESCE(ml.texto_do_aviso(k.nome, 80), 'um contato') || ' ficou sem a resposta que você liberou', k.missao_id, k.id, NULL::bigint;
        CONTINUE;
      END IF;
      RETURN QUERY SELECT k.responder_ao_soltar, 'reescrever'::text, NULL::text, NULL::text, 'conversa_solta'::text,
        k.missao_id, k.id, k.responder_ao_soltar;
    END IF;
  END LOOP;
  FOR m IN SELECT * FROM ml.mensagens x WHERE x.reler AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now()) ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    IF m.lote_id IS NOT NULL THEN
      UPDATE ml.mensagens SET reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Com um recado do Jean depois da mensagem dela (DEC-544): respondida, esta sai da fila; por conferir, a conferência decide.
    v_jean := ml.jean_ja_respondeu((SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                      AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL));
    IF v_jean = 'saiu' THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'jean_respondeu', reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
    END IF;
    CONTINUE WHEN v_jean IS NOT NULL;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    SELECT max(e.id) INTO v_entrada FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada';
    v_andou := EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                         AND e.id > COALESCE(m.reler_desde, m.id))
            OR EXISTS (SELECT 1 FROM ml.mensagens s JOIN ml.lotes l ON l.id = s.lote_id
                       WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND l.tipo = 'recado' AND l.liberado
                         AND s.id > GREATEST(COALESCE(m.reler_desde, m.id), COALESCE(k.relido_ate, 0))
                         AND s.estado IN ('na_fila', 'enviada'));
    IF v_andou THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'conversa_andou', reler = false
      WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      -- O recado até aqui já vai estar no pedido novo: não conta de novo (senão, o 21 reescreveria sem fim).
      UPDATE ml.contatos SET relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = m.contato_id)
      WHERE id = m.contato_id;
      -- Os recados que já terminaram contam como conferidos: a mensagem volta à IA por aqui, e não duas vezes (DEC-544).
      UPDATE ml.mensagens x SET baloes_conferidos_em = now()
      WHERE x.contato_id = k.id AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND x.estado <> 'na_fila' AND x.baloes_conferidos_em IS NULL AND ml.situacao_do_recado(x.id) IS NOT NULL;
      IF v_entrada IS NOT NULL THEN
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, 'conversa_andou'::text,
          k.missao_id, m.contato_id, v_entrada;
      END IF;
    ELSE
      UPDATE ml.mensagens SET reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
    END IF;
  END LOOP;
END
$fn$;
