-- 310_data_que_envelhece_na_fila.sql — A abertura e a rodada que esperam na fila de um dia para o outro, sem pausa (a campanha de vários dias, o
-- número fora do ar, o "parar tudo" ligado e desligado), saem com a data do dia; a que não dá para acertar fica retida, com o aviso
-- (DEC-563, que completa a DEC-560; trava 30).
-- Quem usa: o 22 (ml.fila_para_enviar, pela ml.separar_abertura; e ml.soltar_texto_velho).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Não muda dado nenhum ao ser aplicado.
-- O que é:
--   1. Um caminho só: a ml.acertar_a_data, usada na hora de sair e no texto velho que o Jean liberou (DEC-560), com a mesma ml.texto_na_data.
--   2. As do mesmo lote que não dá para acertar ficam retidas juntas, num aviso só, e o "pode" não as solta.
-- Só a abertura e a rodada: a resposta, o recado do Jean e o retorno têm os prazos deles.
-- Funções recriadas a partir da última versão: soltar_texto_velho (307), separar_abertura (279), aviso_da_retida (291) e nao_se_solta (134).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O caminho único ----------
CREATE OR REPLACE FUNCTION ml.acertar_a_data(p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; v_escrito date; v_mudou boolean;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND parte_de IS NULL AND estado = 'na_fila';
  IF NOT FOUND THEN RETURN 'igual'; END IF;
  v_escrito := COALESCE(m.texto_do_dia, (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date);
  -- A do mesmo dia não muda.
  IF v_escrito >= v_hoje THEN RETURN 'igual'; END IF;
  SELECT bool_or(q.novo IS DISTINCT FROM q.texto) INTO v_mudou
  FROM (SELECT p.texto, ml.texto_na_data(p.texto, v_escrito, v_hoje) AS novo FROM ml.mensagens p WHERE (p.id = m.id OR p.parte_de = m.id) AND p.texto IS NOT NULL) q;
  IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE (p.id = m.id OR p.parte_de = m.id) AND p.texto IS NOT NULL AND ml.texto_na_data(p.texto, v_escrito, v_hoje) IS NULL) THEN
    -- As do mesmo lote com o mesmo problema ficam retidas juntas, para o Jean receber um aviso, e não um por pessoa.
    WITH presas AS (SELECT c.id FROM ml.mensagens c WHERE c.parte_de IS NULL AND c.estado = 'na_fila' AND NOT c.retorno AND NOT c.liberada_pelo_jean
        AND (c.id = m.id OR (c.lote_id = m.lote_id AND (c.enviando_em IS NULL OR c.enviando_em < now() - interval '5 minutes')
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE (p.id = c.id OR p.parte_de = c.id) AND p.texto IS NOT NULL
                           AND ml.texto_na_data(p.texto, COALESCE(c.texto_do_dia, (c.criada_em AT TIME ZONE 'America/Sao_Paulo')::date), v_hoje) IS NULL))))
    UPDATE ml.mensagens x SET estado = 'retida', motivo = 'data_velha' FROM presas WHERE (x.id = presas.id OR x.parte_de = presas.id) AND x.estado = 'na_fila';
    RETURN 'presa';
  END IF;
  UPDATE ml.mensagens p SET texto = n.novo, texto_do_dia = v_hoje, texto_aprovado = CASE WHEN n.novo IS DISTINCT FROM p.texto THEN COALESCE(p.texto_aprovado, p.texto) ELSE p.texto_aprovado END
  FROM (SELECT y.id, ml.texto_na_data(y.texto, v_escrito, v_hoje) AS novo FROM ml.mensagens y WHERE y.id = m.id OR y.parte_de = m.id) n
  WHERE p.id = n.id AND p.estado = 'na_fila';
  RETURN CASE WHEN v_mudou THEN 'certa' ELSE 'igual' END;
END
$fn$;
COMMENT ON FUNCTION ml.acertar_a_data(bigint) IS 'O texto na fila, com os balões, com a data do dia em que sai: igual, certa (mudou) ou presa (não dá para acertar, e fica retida com as outras do lote no mesmo caso) (DEC-563).';
REVOKE ALL ON FUNCTION ml.acertar_a_data(bigint) FROM PUBLIC;

-- ---------- 2. Na hora de sair (o 22) ----------
CREATE OR REPLACE FUNCTION ml.separar_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_tipo text; v_b text[]; i integer; v_data text := 'igual';
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
  WHERE x.id = p_mensagem AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND x.tipo = 'texto' AND l.tipo IN ('primeiro', 'retomada', 'recado');
  IF NOT FOUND THEN RETURN false; END IF;
  SELECT l.tipo INTO v_tipo FROM ml.lotes l WHERE l.id = m.lote_id;
  -- O texto que esperou na fila de um dia para o outro sai com a data de hoje; o que não dá para acertar fica retido, com o aviso (DEC-563).
  IF v_tipo IN ('primeiro', 'retomada') AND NOT m.liberada_pelo_jean THEN
    v_data := ml.acertar_a_data(m.id);
    IF v_data = 'presa' THEN RETURN true; END IF;
    IF v_data = 'certa' THEN SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem; END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id) THEN RETURN v_data = 'certa'; END IF;
  -- A rodada que o Jean aprovou e a situação da clínica desmente fica retida, com o aviso e o "pode" (DEC-530).
  IF v_tipo IN ('primeiro', 'retomada') AND NOT m.liberada_pelo_jean AND ml.texto_desdiz_a_situacao(m.texto, m.contato_id) THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'situacao_desmente' WHERE id = m.id;
    RETURN true;
  END IF;
  v_b := ml.baloes_do_texto(m.texto);
  -- Para fora, um nome só e a marca no feminino, na primeira mensagem e na rodada nova (o recado é o texto do Jean).
  IF v_tipo IN ('primeiro', 'retomada') THEN
    v_b := ARRAY(SELECT ml.nome_e_marca(b) FROM unnest(v_b) WITH ORDINALITY u(b, o) ORDER BY o);
  END IF;
  IF cardinality(v_b) < 2 THEN
    -- Um balão só: sai como veio, com o nome e a marca acertados (o verdadeiro faz a fila ler o texto de novo).
    IF v_tipo IN ('primeiro', 'retomada') AND cardinality(v_b) = 1 AND v_b[1] IS DISTINCT FROM btrim(m.texto) THEN
      UPDATE ml.mensagens SET texto = v_b[1], texto_aprovado = COALESCE(m.texto_aprovado, m.texto) WHERE id = m.id;
      RETURN true;
    END IF;
    RETURN v_data = 'certa';
  END IF;
  UPDATE ml.mensagens SET texto = v_b[1], texto_aprovado = COALESCE(m.texto_aprovado, m.texto) WHERE id = m.id;
  FOR i IN 2 .. COALESCE(cardinality(v_b), 0) LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de, depois_da_missao)
    VALUES (m.contato_id, m.numero_hmac, m.lote_id, 'saida', v_b[i], m.tipo, 'na_fila', m.id, m.depois_da_missao);
  END LOOP;
  RETURN true;
END
$fn$;

-- ---------- 3. O texto velho que o Jean liberou ----------
CREATE OR REPLACE FUNCTION ml.soltar_texto_velho()
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m record; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('ml.soltar_texto_velho'));
  -- A que teve a vez e não saiu em 10 minutos (a cota, o ritmo, a janela) volta ao fim da fila, e a data dela é acertada de novo na vez seguinte:
  -- só uma por vez espera a saída, e nunca saem várias juntas quando a cota ou a janela abre.
  UPDATE ml.mensagens x SET sai_depois_de = 'infinity', tentou_em = now() FROM ml.lotes l
  WHERE l.id = x.lote_id AND l.velho_em IS NOT NULL AND l.liberado AND x.estado = 'na_fila' AND x.parte_de IS NULL
    AND x.sai_depois_de <= now() - interval '10 minutes' AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes');
  IF ml.dia_sem_iniciativa(v_hoje) OR EXISTS (SELECT 1 FROM ml.estado_geral g WHERE g.id AND (g.parado OR NOT g.numero_no_ar)) THEN RETURN NULL; END IF;
  -- Uma a cada 10 minutos e até 15 por dia, somando todas as missões.
  IF (SELECT count(*) FILTER (WHERE (x.sai_depois_de AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje) >= 15 OR COALESCE(max(GREATEST(x.sai_depois_de, x.enviada_em)) > now() - interval '10 minutes', false) FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
      WHERE l.velho_em IS NOT NULL AND l.liberado AND x.parte_de IS NULL AND x.estado IN ('na_fila', 'enviada') AND x.sai_depois_de < 'infinity' AND x.sai_depois_de > now() - interval '2 days') THEN RETURN NULL; END IF;
  FOR m IN SELECT x.id, x.contato_id
           FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id JOIN ml.contatos k ON k.id = x.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
           WHERE l.velho_em IS NOT NULL AND l.liberado AND x.estado = 'na_fila' AND x.parte_de IS NULL AND x.sai_depois_de = 'infinity'
             AND mi.estado = 'em_andamento' AND NOT (mi.da_empresa AND mi.pausada_pela IS NOT NULL) AND k.segurada_em IS NULL AND k.pausado_em IS NULL
             AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
             AND NOT (mi.papel = 'prospeccao' AND mi.negocio = 'avx' AND NOT ml.touch_point_ligado('avx.prospeccao'))
           ORDER BY x.tentou_em NULLS FIRST, x.id FOR UPDATE OF x SKIP LOCKED LOOP
    -- A conversa andou: a pessoa escreveu, ou outra mensagem saiu, depois do texto velho.
    IF EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.id > m.id AND y.parte_de IS DISTINCT FROM m.id AND (y.direcao = 'entrada' OR y.estado IN ('na_fila', 'enviada'))) THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'ja_em_conversa' WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      CONTINUE;
    END IF;
    CONTINUE WHEN ml.acertar_a_data(m.id) = 'presa';
    UPDATE ml.mensagens p SET sai_depois_de = now(), tentou_em = NULL WHERE (p.id = m.id OR p.parte_de = m.id) AND p.estado = 'na_fila';
    RETURN m.id;
  END LOOP;
  RETURN NULL;
END
$fn$;

-- ---------- 4. O aviso, e o que o "pode" não solta ----------
CREATE OR REPLACE FUNCTION ml.aviso_da_retida(p_mensagem bigint, p_motivo text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; k ml.contatos; v_cab bigint; v_txt text; v_msg text; v_resp text := ''; v_pode boolean := false;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND THEN RETURN p_motivo; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  v_cab := COALESCE(m.parte_de, m.id);
  SELECT string_agg(x.texto, ' / ' ORDER BY x.id) INTO v_msg FROM ml.mensagens x WHERE x.id = v_cab OR x.parte_de = v_cab;
  -- O motivo em palavras de gente (DEC-346).
  v_txt := CASE p_motivo
    WHEN 'preco_fora_da_tabela' THEN 'porque citava um preço que não está na tabela nem no que você disse'
    WHEN 'desconto' THEN 'porque oferecia um desconto ou uma condição que você não disse'
    WHEN 'valor_na_avx' THEN 'porque dizia um valor da AVX'
    WHEN 'comissao_por_escrito' THEN 'porque falava de comissão por escrito'
    WHEN 'claim_proibido' THEN 'porque tinha uma frase que a marca não diz'
    WHEN 'promessa_de_resultado' THEN 'porque prometia um resultado com número'
    WHEN 'numero_sem_fonte' THEN 'porque citava um número sem fonte'
    WHEN 'fechar_ou_pagar' THEN 'porque falava de fechar ou de pagamento'
    WHEN 'se_diz_humana' THEN 'porque dizia que eu sou uma pessoa, e isso eu não digo'
    WHEN 'emoji' THEN 'porque tinha emoji'
    WHEN 'dado_do_jean' THEN 'porque tinha um dado seu'
    WHEN 'cnpj_ou_cpf' THEN 'porque tinha um CPF ou um CNPJ'
    WHEN 'cita_o_jean' THEN 'porque citava o seu nome numa conversa da marca'
    WHEN 'marcador' THEN 'porque tinha um campo por preencher'
    WHEN 'link_fora_do_arquivo' THEN 'porque tinha um link que não está no conhecimento'
    WHEN 'outra_marca' THEN 'porque falava de outra marca'
    WHEN 'nome_fora_do_dado' THEN 'porque tinha um nome que não está na conversa'
    WHEN 'nome_fora_do_em_nome_de' THEN 'porque tinha um nome que não está na conversa'
    WHEN 'data_fora_do_dado' THEN 'porque tinha uma data que não confere'
    WHEN 'apresentacao_repetida' THEN 'porque eu me apresentaria duas vezes'
    WHEN 'resposta_velha' THEN 'porque era o resto de uma resposta antiga'
    WHEN 'iniciativa_velha' THEN 'porque ficou mais de um dia na fila'
    WHEN 'chamada_velha' THEN 'porque ficou mais de um dia na fila'
    WHEN 'recado_preso' THEN 'porque o seu recado ficou 2 horas sem conseguir sair, e eu vou responder à pessoa enquanto isso'
    WHEN 'situacao_desmente' THEN 'porque falava da situação da clínica, e a RXSync não confirma isso agora'
    WHEN 'data_velha' THEN 'porque esperou na fila, e a data do texto passou ou não vale mais, e eu não sei acertar'
    ELSE 'porque a conferência segurou (' || COALESCE(p_motivo, 'sem motivo') || ')' END;
  -- As outras do mesmo lote, presas pelo mesmo motivo, vão neste aviso (DEC-563).
  IF p_motivo = 'data_velha' THEN
    v_resp := (SELECT CASE count(*) WHEN 0 THEN '' WHEN 1 THEN '. Outra mensagem do mesmo lote ficou presa pelo mesmo motivo' ELSE '. Outras ' || count(*) || ' do mesmo lote ficaram presas pelo mesmo motivo' END
               FROM ml.mensagens x WHERE x.lote_id = m.lote_id AND x.id <> v_cab AND x.parte_de IS NULL AND x.estado = 'retida' AND x.motivo = 'data_velha');
  END IF;
  -- O recado do Jean que ficou retido não responde à pessoa: a conferência a devolve à IA (DEC-544).
  IF p_motivo <> 'recado_preso' AND ml.situacao_do_recado(v_cab) IS NOT NULL THEN
    v_resp := '. Se a pessoa estiver esperando uma resposta, eu respondo a ela enquanto isso';
  END IF;
  -- O "pode" solta o que pode sair: não o "sou uma pessoa" nem o emoji (os limites ficam), nem o que já ficou velho.
  IF NOT ml.nao_se_solta(p_motivo)
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND ml.nao_se_solta(x.motivo))
     AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida') THEN
    v_pode := ml.esperar_o_pode('soltar_mensagem', jsonb_build_object('missao_id', k.missao_id::text, 'mensagem_id', v_cab::text));
  END IF;
  RETURN 'para ' || COALESCE(ml.texto_do_aviso(k.nome, 80), 'um contato') || ', ' || v_txt
    || '. A mensagem era esta, ' || COALESCE(ml.texto_do_aviso(v_msg, 300), '(vazia)') || v_resp
    || CASE WHEN v_pode THEN '. Se puder sair assim, me responda pode'
            WHEN ml.nao_se_solta(p_motivo) THEN '. Essa não sai assim'
            ELSE '. Pelo Projeto, ela sai com o comando de pausa, a ação soltar_mensagem, mensagem ' || v_cab END;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.nao_se_solta(p_motivo text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_motivo, '') IN ('se_diz_humana', 'emoji', 'segurada', 'apresentacao_repetida', 'envio_incerto', 'falha_no_envio',
                                    'resposta_velha', 'iniciativa_velha', 'chamada_velha', 'data_velha');
$fn$;
