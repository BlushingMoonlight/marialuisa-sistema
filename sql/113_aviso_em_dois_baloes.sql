-- 113: o aviso de IA e o assunto em dois balões, com uma apresentação só (DEC-314, trava 96).
-- O que é: com o <marca>.aviso_ia ligado, a primeira mensagem saía com o balão do aviso e, depois, a abertura aprovada,
-- que se apresentava de novo, com outro nome e a marca no masculino. Agora o primeiro balão é a saudação e o aviso
-- ("Oi, tudo bem? Aqui é a Maria, assistente virtual da RXSync."), e a abertura fica só com o assunto, sem a saudação,
-- o nome da pessoa, o "tudo bem?" e a apresentação (ml.abertura_sem_saudacao); na primeira mensagem e na rodada nova,
-- um nome só e a marca no feminino (ml.nome_e_marca); o texto aprovado fica em mensagens.texto_aprovado (trava 35); a
-- versão antiga fica marcada (mensagens.aviso_ia_antigo) e fora da comparação com e sem o aviso (Q-132) e da medição; a
-- que ainda não saiu volta à fila e sai no formato novo (ml.acertar_aviso_antigo).
-- Quem usa: o 22 (ml.fila_para_enviar, ml.separar_abertura), o 10 e o 17 (ml.mensagem_repetida), a "Ler estado" e o 81 (ml.medir_aviso_ia)
-- e o resumo da semana (ml.comparar_aviso_ia).
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE; o acerto só pega o que ainda não foi acertado).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS texto_aprovado text;
COMMENT ON COLUMN ml.mensagens.texto_aprovado IS 'No primeiro balão de uma primeira mensagem ou de uma rodada nova que a ml.separar_abertura mudou (o aviso de IA, a saudação tirada, o nome e a marca; DEC-314): o texto como foi aprovado, para a trava 35 comparar.';
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS aviso_ia_antigo boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.mensagens.aviso_ia_antigo IS 'A primeira mensagem que saiu com o aviso de IA no formato antigo, com duas apresentações (DEC-314): fica fora da comparação com e sem o aviso (Q-132) e da medição dos 60 dias.';



-- O balão do aviso: a saudação e o aviso, sem o nome da pessoa (DEC-314; substitui o texto da DEC-273).
CREATE OR REPLACE FUNCTION ml.texto_aviso_ia(p_marca text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_marca WHEN 'rxsync' THEN 'Oi, tudo bem? Aqui é a Maria, assistente virtual da RXSync.'
                      WHEN 'avx' THEN 'Oi, tudo bem? Aqui é a Maria, assistente virtual da AVX.' END;
$fn$;
COMMENT ON FUNCTION ml.texto_aviso_ia(text) IS 'O primeiro balão da primeira mensagem com o aviso de IA, por marca: a saudação e o aviso, sem o nome da pessoa (DEC-273, DEC-314).';
REVOKE ALL ON FUNCTION ml.texto_aviso_ia(text) FROM PUBLIC;


-- Um nome só para fora, a Maria, e a marca no feminino (DEC-314): "Maria Luísa" vira "Maria" só quando é ela que se
-- apresenta ("é a", "sou a", "me chamo", "Maria Luísa, da RXSync"; o nome de uma contato não muda); "o/do/no/pelo/ao/
-- num/pro/deste RXSync" (e a AVX) viram "a/da/na/pela/à/numa/pra/desta". O produto ("o AVX-Touchpad") fica no
-- masculino; não mexe em endereço nem e-mail (não têm espaço antes da marca).
CREATE OR REPLACE FUNCTION ml.nome_e_marca(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := p_texto; M constant text := '(\s+)(RXSync|AVX)\M(?!-)';
BEGIN
  IF t IS NULL THEN RETURN NULL; END IF;
  t := regexp_replace(t, '(^|[^[:alpha:]])(é|sou|chamo|chama)(\s+a)?(\s+)Maria\s+Lu[ií][sz]a\M', '\1\2\3\4Maria', 'gi');
  t := regexp_replace(t, '\mMaria\s+Lu[ií][sz]a(\s*,?\s*)(da|do|de)(\s+)(RXSync|AVX)\M', 'Maria\1\2\3\4', 'g');
  t := regexp_replace(t, '\m([dDnN])o' || M, '\1a\2\3', 'g');
  t := regexp_replace(t, '\m([pP])elo' || M, '\1ela\2\3', 'g');
  t := regexp_replace(t, '\m([nN])um' || M, '\1uma\2\3', 'g');
  t := regexp_replace(t, '\m([pP])ro' || M, '\1ra\2\3', 'g');
  t := regexp_replace(t, '\m([dD])este' || M, '\1esta\2\3', 'g');
  t := regexp_replace(t, '\mao' || M, 'à\1\2', 'g');
  t := regexp_replace(t, '\mAo' || M, 'À\1\2', 'g');
  t := regexp_replace(t, '\mo' || M, 'a\1\2', 'g');
  t := regexp_replace(t, '\mO' || M, 'A\1\2', 'g');
  RETURN t;
END
$fn$;
COMMENT ON FUNCTION ml.nome_e_marca(text) IS 'Para fora, um nome só (a Maria; o "Maria Luísa" é só o nome interno, e o nome de uma contato não muda) e a marca no feminino (a RXSync, a AVX; o produto AVX-... fica como está), DEC-314.';
REVOKE ALL ON FUNCTION ml.nome_e_marca(text) FROM PUBLIC;


-- O assunto, sem a saudação, o nome da pessoa logo depois dela, o "tudo bem?" (ou "como vai?") e a apresentação dela
-- (DEC-314). Só tira do começo; o resto do texto não muda. A primeira letra que sobra fica maiúscula (menos num
-- "iPhone"). p_nome: o nome do contato, para reconhecê-lo também sem vírgula e em minúscula.
DROP FUNCTION IF EXISTS ml.abertura_sem_saudacao(text);
CREATE OR REPLACE FUNCTION ml.abertura_sem_saudacao(p_texto text, p_nome text DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text := COALESCE(p_texto, ''); antes text; saudou boolean := false; i integer := 0; v_n text; v_um text;
  SAUD constant text := '(oi|oie|olá|ola|opa|e aí|e ai|bom dia|boa tarde|boa noite)';
  TB constant text := '((tudo|td)\s+(bem|bom|certo|joia|jóia|tranquilo|ótimo|otimo|beleza)|como\s+(vai|vão|vao|está|esta|estão|estao))';
BEGIN
  v_n := btrim(COALESCE(p_nome, ''));
  v_um := split_part(v_n, ' ', 1);
  LOOP
    i := i + 1;
    antes := t;
    t := regexp_replace(t, '^[\s,.!?;:/-]+', '');
    -- A saudação ("Oi,", "Boa tarde!", "Olá").
    IF t ~* ('^' || SAUD || '\M') THEN
      t := regexp_replace(t, '^' || SAUD || '\M\s*[,.!?]*', '', 'i');
      saudou := true;
      CONTINUE WHEN i <= 8;
    END IF;
    -- O nome da pessoa logo depois da saudação: o do contato (com ou sem vírgula, em qualquer caixa), ou até 3 palavras
    -- com maiúscula seguidas de vírgula, "!", "?" ou de "tudo", "como", "aqui"...
    IF saudou AND length(v_n) >= 2 AND lower(left(t, length(v_n))) = lower(v_n) AND substr(t, length(v_n) + 1, 1) !~ '[[:alpha:]]' THEN
      t := regexp_replace(substr(t, length(v_n) + 1), '^\s*[,!?]*', '');
    ELSIF saudou AND length(v_um) >= 2 AND lower(left(t, length(v_um))) = lower(v_um) AND substr(t, length(v_um) + 1, 1) !~ '[[:alpha:]]' THEN
      t := regexp_replace(substr(t, length(v_um) + 1), '^\s*[,!?]*', '');
    ELSIF saudou AND t ~ '^[[:upper:]][[:alpha:].]*(\s+[[:upper:]][[:alpha:].]*){0,2}(\s*[,!?]|\s+(tudo|td|como|aqui|meu|eu|sou|quem)\M)' THEN
      t := regexp_replace(t, '^[[:upper:]][[:alpha:].]*(\s+[[:upper:]][[:alpha:].]*){0,2}\s*[,!?]*', '');
    -- O "tudo bem?", o "como vai?".
    ELSIF t ~* ('^' || TB || '\M') THEN
      t := regexp_replace(t, '^' || TB || '\M(\s+(com\s+)?(você|vc|vocês|contigo|por aí|por ai))?\s*[?!.,]*', '', 'i');
    -- A apresentação dela, com a marca, o "assistente virtual" ou o "trabalho na" junto.
    ELSIF t ~* '^(e\s+)?(aqui é|aqui quem fala é|quem fala é|meu nome é|eu sou|sou|me chamo)\s+(a\s+)?maria\M' THEN
      t := regexp_replace(t, '^(e\s+)?(aqui é|aqui quem fala é|quem fala é|meu nome é|eu sou|sou|me chamo)\s+(a\s+)?maria(\s+lu[ií][sz]a)?\M'
                             || '(\s*,?\s*(a\s+|sou\s+a\s+)?assistente virtual)?'
                             || '(\s*,?\s*(e\s+)?(trabalho\s+(na|no|com\s+a|com\s+o|para\s+a|para\s+o|pra)|falo\s+(da|do|pela|pelo|em\s+nome\s+da|em\s+nome\s+do)|da\s+equipe\s+(da|do)|(da|do|de))\s+(a\s+|o\s+)?(rxsync|avx)\M(?!-))?\s*[,.!?]*', '', 'i');
    END IF;
    saudou := false;
    EXIT WHEN t = antes OR i > 8;
  END LOOP;
  t := btrim(t);
  IF t = '' THEN RETURN ''; END IF;
  IF substr(t, 2, 1) ~ '[[:upper:]]' THEN RETURN t; END IF;
  RETURN upper(left(t, 1)) || substr(t, 2);
END
$fn$;
COMMENT ON FUNCTION ml.abertura_sem_saudacao(text, text) IS 'O segundo balão da primeira mensagem com o aviso de IA: o assunto, sem a saudação, o nome da pessoa logo depois dela, o "tudo bem?" e a apresentação dela, que já estão no aviso (DEC-314, trava 96).';
REVOKE ALL ON FUNCTION ml.abertura_sem_saudacao(text, text) FROM PUBLIC;


-- A guarda (DEC-314, trava 96): o balão depois do aviso que ainda se apresenta ou começa com uma saudação (o que a
-- ml.abertura_sem_saudacao não reconheceu) não sai: a mensagem fica retida (apresentacao_repetida), para o Jean ver.
CREATE OR REPLACE FUNCTION ml.apresenta_de_novo(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_texto, '') ~* '(^|[^[:alpha:]])(aqui é|quem fala é|meu nome é|me chamo|eu sou|sou)\s+(a\s+)?maria\M'
      OR COALESCE(p_texto, '') ~* '^\s*(oi|oie|olá|ola|opa|e aí|bom dia|boa tarde|boa noite|tudo bem|td bem|como vai)\M'
      OR COALESCE(p_texto, '') ~* 'assistente virtual';
$fn$;
COMMENT ON FUNCTION ml.apresenta_de_novo(text) IS 'O balão depois do aviso de IA que ainda se apresenta, diz "assistente virtual" ou começa com uma saudação: a primeira mensagem fica retida (apresentacao_repetida, DEC-314, trava 96).';
REVOKE ALL ON FUNCTION ml.apresenta_de_novo(text) FROM PUBLIC;


-- A ml.separar_abertura do 086, com o aviso em dois balões (DEC-314).
CREATE OR REPLACE FUNCTION ml.separar_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_tipo text; v_b text[]; i integer; v_aviso text; v_s text;
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
  WHERE x.id = p_mensagem AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND x.tipo = 'texto' AND l.tipo IN ('primeiro', 'retomada', 'recado');
  IF NOT FOUND THEN RETURN false; END IF;
  SELECT l.tipo INTO v_tipo FROM ml.lotes l WHERE l.id = m.lote_id;
  IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id) THEN RETURN false; END IF;
  v_b := ml.baloes_do_texto(m.texto);
  -- Para fora, um nome só e a marca no feminino, na primeira mensagem e na rodada nova (o recado é o texto do Jean).
  IF v_tipo IN ('primeiro', 'retomada') THEN
    v_b := ARRAY(SELECT ml.nome_e_marca(b) FROM unnest(v_b) WITH ORDINALITY u(b, o) ORDER BY o);
  END IF;
  -- O aviso de IA (DEC-273, DEC-314): com o <marca>.aviso_ia ligado, a primeira mensagem de prospecção da marca começa
  -- com a saudação e o aviso, num balão só deles, e a abertura fica só com o assunto, sem se apresentar de novo.
  SELECT ml.texto_aviso_ia(mi.negocio) INTO v_aviso
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = m.contato_id AND v_tipo = 'primeiro' AND mi.papel = 'prospeccao' AND mi.negocio IN ('rxsync', 'avx')
    AND ml.touch_point_ligado(mi.negocio || '.aviso_ia');
  IF v_aviso IS NOT NULL THEN
    LOOP
      EXIT WHEN cardinality(v_b) = 0;
      v_s := ml.abertura_sem_saudacao(v_b[1], (SELECT k.nome FROM ml.contatos k WHERE k.id = m.contato_id));
      IF v_s <> '' THEN v_b[1] := v_s; EXIT; END IF;
      v_b := v_b[2:];
    END LOOP;
    -- A guarda: o que ainda se apresenta ou saúda depois do aviso não sai (a fila vê a retida e não manda).
    IF EXISTS (SELECT 1 FROM unnest(v_b) b WHERE ml.apresenta_de_novo(b)) THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'apresentacao_repetida', texto_aprovado = COALESCE(m.texto_aprovado, m.texto)
      WHERE id = m.id;
      RETURN true;
    END IF;
    v_b := ARRAY[v_aviso] || v_b;
  END IF;
  IF cardinality(v_b) < 2 AND v_aviso IS NULL THEN
    -- Um balão só: sai como veio, com o nome e a marca acertados (o verdadeiro faz a fila ler o texto de novo).
    IF v_tipo IN ('primeiro', 'retomada') AND cardinality(v_b) = 1 AND v_b[1] IS DISTINCT FROM btrim(m.texto) THEN
      UPDATE ml.mensagens SET texto = v_b[1], texto_aprovado = COALESCE(m.texto_aprovado, m.texto) WHERE id = m.id;
      RETURN true;
    END IF;
    RETURN false;
  END IF;
  -- Com o aviso, sai sempre com ele, mesmo quando a abertura era só a saudação (sem assunto, fica o aviso só).
  UPDATE ml.mensagens SET texto = v_b[1], aviso_ia = (v_aviso IS NOT NULL), texto_aprovado = COALESCE(m.texto_aprovado, m.texto) WHERE id = m.id;
  FOR i IN 2 .. COALESCE(cardinality(v_b), 0) LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de, depois_da_missao)
    VALUES (m.contato_id, m.numero_hmac, m.lote_id, 'saida', v_b[i], m.tipo, 'na_fila', m.id, m.depois_da_missao);
  END LOOP;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.separar_abertura(bigint) IS 'Workflow 22: a primeira mensagem, a rodada nova e o recado com mais de uma linha saem um balão por linha, na ordem, com o intervalo de pessoa entre eles (DEC-271); na primeira mensagem e na rodada nova, um nome só (a Maria) e a marca no feminino; com o <marca>.aviso_ia ligado, o primeiro balão da primeira mensagem de prospecção é a saudação e o aviso de IA, e a abertura fica só com o assunto; o que ainda se apresenta ou saúda depois do aviso fica retido (apresentacao_repetida; DEC-273, DEC-314, trava 96). O texto aprovado fica em texto_aprovado; o verdadeiro diz à fila que o texto mudou.';
REVOKE ALL ON FUNCTION ml.separar_abertura(bigint) FROM PUBLIC;


-- A ml.fila_para_enviar do 094, igual, menos uma coisa: a primeira mensagem que a ml.separar_abertura reteve (a
-- apresentação de novo depois do aviso de IA) não sai (DEC-314, trava 96).
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
  h   ml.mensagens;
  v_entrada bigint;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Os balões de um envio acabaram de sair (DEC-271): se a pessoa escreveu no meio, a resposta a ela é escrita agora,
  -- uma vez, com a conversa inteira (o 22 chama o 21, como na resposta velha). Enquanto os balões saíam, o 21 não
  -- respondia (ml.quem_responde, "baloes_saindo").
  FOR h IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND NOT x.retorno
             AND x.baloes_conferidos_em IS NULL AND x.estado = 'enviada' AND x.enviada_em > now() - interval '1 day'
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id));
    IF v_entrada IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = h.contato_id AND s.direcao = 'saida'
                         AND s.lote_id IS NULL AND s.tipo <> 'fixa' AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_dos_baloes'::text,
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, v_entrada;
    END IF;
  END LOOP;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo IN ('recado', 'agradecimento') AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) não é resposta (DEC-277): a de mais de 24
    -- horas só sai da fila, com as partes dela, e o 21 não é chamado. A mais nova sai como antes, também depois de uma
    -- pausa, porque não responde a nada.
    -- A resposta ao chat do site (DEC-284) também: passadas 24 horas da pergunta, ela só sai da fila (chamada_velha).
    IF (m.iniciativa IS NOT NULL AND m.criada_em < now() - interval '24 hours')
       OR (m.chamada_em IS NOT NULL AND m.chamada_em < now() - interval '24 hours') THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END
      WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = 'prazo', acabou_em = now()
      WHERE mensagem_id = COALESCE(m.parte_de, m.id) AND estado = 'na_fila';
      -- O Jean é avisado quando é a cobrança (o caso já fechou) ou a parte cuja primeira já saiu (meia mensagem).
      IF m.iniciativa = 'cobranca'
         OR (m.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text,
          (CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END)::text, k.missao_id, k.id, NULL::bigint;
      END IF;
      CONTINUE;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.iniciativa IS NULL AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno AND iniciativa IS NULL
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
        -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
        -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
        IF m.parte_de IS NOT NULL THEN
          IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
            RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
          END IF;
          CONTINUE;
        END IF;
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
          (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
        CONTINUE;
      END IF;
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto, x.estado, x.motivo INTO m.texto, m.estado, m.motivo FROM ml.mensagens x WHERE x.id = m.id;
      -- A primeira mensagem que ainda se apresentaria duas vezes fica retida (DEC-314, trava 96): não sai.
      IF m.estado = 'retida' THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, m.motivo, k.missao_id, k.id, NULL::bigint;
        CONTINUE;
      END IF;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    -- Os balões e as partes também aqui, juntos (DEC-271): o que a conferência pega no quarto balão retém o primeiro.
    v_venda := ml.conferir_venda(CASE WHEN m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id))
                                      THEN (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                            WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                              AND p.estado IN ('na_fila', 'enviada'))
                                      ELSE m.texto END, k.missao_id, k.id);
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;

COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora, com as conferências; a parte 2 em diante só depois da anterior e de um intervalo de pessoa, e a mensagem de lote em balões, um por linha, com a resposta a quem escreveu no meio depois do último (DEC-271); o intervalo do ritmo conferido a cada minuto e a janela que acaba com aberturas na fila avisam o Jean (abertura_adiada, DEC-229); a missão que acabou com alguém sem a primeira mensagem avisa o Jean (sem_receber); a resposta velha volta ao 21 uma vez por contato, e o lembrete espera a janela até 7 dias (DEC-145, DEC-176, DEC-195); a resposta da IA espera o tempo de pessoa (DEC-173). O retorno velho só sai da fila (DEC-182). A mensagem por iniciativa dela, velha, só sai da fila, sem reescrever (DEC-277); a resposta ao chat do site também, 24 horas depois da pergunta (DEC-284).';
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;


-- A ml.mensagem_repetida do 086: compara com o texto aprovado quando a ml.separar_abertura o mudou (trava 35, DEC-314).
CREATE OR REPLACE FUNCTION ml.mensagem_repetida(p_contatos jsonb, p_mensagem text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH alvo AS (SELECT CASE WHEN (e->>'contato_id') ~ '^[0-9]{1,18}$' THEN (e->>'contato_id')::bigint END AS id
                FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) e),
       achou AS (SELECT a.id, (SELECT bool_or(x.estado = 'enviada') FROM ml.mensagens x
                               WHERE x.contato_id = a.id AND x.direcao = 'saida' AND x.estado IN ('na_fila', 'enviada')
                                 AND x.parte_de IS NULL AND x.criada_em > now() - interval '30 minutes'
                                 AND btrim(regexp_replace(ml.limpar_sinais(COALESCE(x.texto_aprovado,
                                       (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                        WHERE (p.id = x.id AND NOT p.aviso_ia) OR p.parte_de = x.id))), '\s+', ' ', 'g'))
                                   = btrim(regexp_replace(ml.limpar_sinais(p_mensagem), '\s+', ' ', 'g'))) AS saiu
                 FROM alvo a)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM achou) OR COALESCE(btrim(p_mensagem), '') = '' THEN NULL
              WHEN EXISTS (SELECT 1 FROM achou WHERE saiu IS NULL) THEN NULL
              WHEN bool_and(saiu) THEN 'enviada' ELSE 'ja_na_fila' END
  FROM achou;
$fn$;
COMMENT ON FUNCTION ml.mensagem_repetida(jsonb, text) IS 'Workflows 10 e 17: a mesma mensagem, com os balões juntos, já foi (enviada) ou está para ir (ja_na_fila) aos mesmos contatos nos últimos 30 minutos (trava 35, DEC-099, DEC-271); compara com o texto aprovado, sem o balão do aviso de IA (DEC-273, DEC-314).';
REVOKE ALL ON FUNCTION ml.mensagem_repetida(jsonb, text) FROM PUBLIC;


-- A medição dos 60 dias (a do 086), sem a versão antiga (DEC-314).
CREATE OR REPLACE FUNCTION ml.medir_aviso_ia()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_object_agg(x.marca || CASE WHEN x.aviso_ia THEN ' com o aviso' ELSE ' sem o aviso' END,
           jsonb_build_object('enviadas', x.enviadas, 'responderam', x.responderam,
             'taxa', CASE WHEN x.enviadas > 0 THEN round(100.0 * x.responderam / x.enviadas, 1) END)), '{}'::jsonb)
  FROM (SELECT mi.negocio AS marca, h.aviso_ia, count(*) AS enviadas,
               count(*) FILTER (WHERE EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                                               AND e.criada_em >= h.enviada_em AND e.criada_em < h.enviada_em + interval '3 days')) AS responderam
        FROM ml.mensagens h JOIN ml.lotes l ON l.id = h.lote_id JOIN ml.contatos k ON k.id = h.contato_id
        JOIN ml.missoes mi ON mi.id = k.missao_id
        WHERE h.direcao = 'saida' AND h.parte_de IS NULL AND h.estado = 'enviada' AND l.tipo = 'primeiro' AND NOT h.aviso_ia_antigo
          AND mi.papel = 'prospeccao' AND mi.negocio IN ('rxsync', 'avx')
          AND h.enviada_em > now() - interval '60 days' AND h.enviada_em < now() - interval '3 days'
        GROUP BY mi.negocio, h.aviso_ia) x;
$fn$;
COMMENT ON FUNCTION ml.medir_aviso_ia() IS 'A taxa de resposta das primeiras mensagens de prospecção com e sem o aviso de IA, por marca, nos últimos 60 dias, contando só as que já passaram de 3 dias e sem a versão antiga, com duas apresentações (DEC-273, DEC-314). Só números.';
REVOKE ALL ON FUNCTION ml.medir_aviso_ia() FROM PUBLIC;


-- A taxa das primeiras (a do 108), sem a versão antiga (DEC-314).
CREATE OR REPLACE FUNCTION ml.taxa_das_primeiras(p_marca text, p_aviso boolean, p_de timestamptz, p_ate timestamptz)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('enviadas', x.enviadas, 'responderam', x.responderam,
           'taxa', CASE WHEN x.enviadas > 0 THEN round(100.0 * x.responderam / x.enviadas, 1) END)
  FROM (SELECT count(*) AS enviadas,
               count(*) FILTER (WHERE EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                                               AND e.criada_em >= h.enviada_em AND e.criada_em < h.enviada_em + interval '3 days')) AS responderam
        FROM ml.mensagens h JOIN ml.lotes l ON l.id = h.lote_id JOIN ml.contatos k ON k.id = h.contato_id
        JOIN ml.missoes mi ON mi.id = k.missao_id
        WHERE h.direcao = 'saida' AND h.parte_de IS NULL AND h.estado = 'enviada' AND l.tipo = 'primeiro'
          AND mi.papel = 'prospeccao' AND mi.negocio = p_marca AND h.aviso_ia = p_aviso AND NOT h.aviso_ia_antigo
          AND h.enviada_em >= p_de AND h.enviada_em < LEAST(p_ate, now() - interval '3 days')) x;
$fn$;
COMMENT ON FUNCTION ml.taxa_das_primeiras(text, boolean, timestamptz, timestamptz) IS 'As primeiras mensagens de prospecção de uma marca num período, com ou sem o aviso de IA, e a taxa de resposta em até 3 dias, sem a versão antiga, com duas apresentações (DEC-306, DEC-314). Só números.';
REVOKE ALL ON FUNCTION ml.taxa_das_primeiras(text, boolean, timestamptz, timestamptz) FROM PUBLIC;


-- A comparação (a do 108): a conta dos 14 dias começa depois da última primeira mensagem na versão antiga (DEC-314).
CREATE OR REPLACE FUNCTION ml.comparar_aviso_ia()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (
    SELECT l.marca, l.desde,
           ml.taxa_das_primeiras(l.marca, true, l.desde, now()) AS com,
           -- O "sem" são as 8 semanas antes de o Jean ligar (sem nenhum dia com o aviso ligado).
           ml.taxa_das_primeiras(l.marca, false, l.ligou - interval '56 days', l.ligou) AS sem
    FROM (SELECT x.marca, x.ligou,
                 -- O "com" começa depois da última primeira mensagem na versão antiga, se ela for depois (DEC-314).
                 GREATEST(x.ligou, (SELECT max(h.enviada_em) FROM ml.mensagens h JOIN ml.contatos k ON k.id = h.contato_id
                                    JOIN ml.missoes mi ON mi.id = k.missao_id WHERE h.aviso_ia_antigo AND mi.negocio = x.marca)) AS desde
          FROM (SELECT tp.marca,
                       -- A última vez que o Jean ligou (um PR que muda o texto do touch point não recomeça a conta).
                       COALESCE((SELECT max(r.quando) FROM ml.touch_points_registro r WHERE r.nome = tp.nome AND r.para AND NOT r.de),
                                tp.mudado_em) AS ligou
                FROM ml.touch_points tp
                WHERE tp.nome IN ('rxsync.aviso_ia', 'avx.aviso_ia') AND tp.ligado AND tp.construido) x) l
    WHERE l.desde <= now() - interval '14 days'
      -- Sem 20 mensagens de cada lado em 10 semanas, a comparação sai do resumo (não repete "poucas" para sempre).
      AND l.desde > now() - interval '70 days'),
  c AS (
    SELECT t.*, (t.com->>'enviadas')::int >= 20 AND (t.sem->>'enviadas')::int >= 20 AND (t.sem->>'taxa')::numeric > 0 AS basta,
           CASE WHEN (t.sem->>'taxa')::numeric > 0
                THEN round(100 * ((t.sem->>'taxa')::numeric - COALESCE((t.com->>'taxa')::numeric, 0)) / (t.sem->>'taxa')::numeric) END AS queda
    FROM t)
  SELECT COALESCE(jsonb_agg(jsonb_build_object('marca', c.marca,
           'dias', (now()::date - (c.desde AT TIME ZONE 'America/Sao_Paulo')::date),
           'com', c.com, 'sem', c.sem, 'basta', c.basta, 'queda', CASE WHEN c.basta THEN c.queda END,
           'sugere_avx', c.marca = 'rxsync' AND c.basta AND c.queda <= 20
                         AND NOT EXISTS (SELECT 1 FROM ml.touch_points a WHERE a.nome = 'avx.aviso_ia' AND a.ligado))
         ORDER BY c.marca), '[]'::jsonb)
  FROM c;
$fn$;
COMMENT ON FUNCTION ml.comparar_aviso_ia() IS 'O resumo da semana: para cada marca com o aviso de IA ligado há 14 dias ou mais (contados depois da última primeira mensagem na versão antiga, DEC-314), a taxa de resposta das primeiras mensagens com o aviso e a das 8 semanas antes de o Jean ligar, sem ele, sem a versão antiga; a queda relativa só com 20 mensagens de cada lado; na RXSync, com a queda de até 20%, a sugestão de ligar o avx.aviso_ia (DEC-306). Só números.';
REVOKE ALL ON FUNCTION ml.comparar_aviso_ia() FROM PUBLIC;


-- A versão antiga (DEC-314): a que já saiu (ao menos um balão enviado) fica marcada, fora da comparação; a que ainda
-- não saiu volta inteira (o texto aprovado, sem o balão do aviso) e é separada de novo, no formato novo, quando a fila
-- chegar a ela. Devolve quantas foram marcadas e quantas voltaram. Roda uma vez, no fim deste arquivo.
CREATE OR REPLACE FUNCTION ml.acertar_aviso_antigo()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_marcadas integer; v_voltaram integer := 0; r record; b record; v_s text; v_achou boolean;
BEGIN
  UPDATE ml.mensagens h SET aviso_ia_antigo = true
  WHERE h.aviso_ia AND NOT h.aviso_ia_antigo AND h.texto_aprovado IS NULL AND h.parte_de IS NULL
    AND (h.estado = 'enviada' OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id AND p.estado = 'enviada'));
  GET DIAGNOSTICS v_marcadas = ROW_COUNT;
  -- O aviso antigo já saiu e o resto ainda não: os balões que faltam, em ordem, perdem a saudação e a apresentação de
  -- novo; o que fica vazio é apagado (não descartado: o descartado seguraria os seguintes); a apresentação que ainda
  -- sobrar retém os que faltam (apresentacao_repetida), para o Jean ver.
  FOR r IN SELECT h.id, h.contato_id FROM ml.mensagens h
           WHERE h.aviso_ia_antigo AND h.estado = 'enviada'
             AND EXISTS (SELECT 1 FROM ml.mensagens q WHERE q.parte_de = h.id AND q.estado IN ('na_fila', 'retida'))
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens q WHERE q.parte_de = h.id AND q.estado = 'enviada') LOOP
    v_achou := false;
    FOR b IN SELECT q.id, q.texto FROM ml.mensagens q WHERE q.parte_de = r.id AND q.estado IN ('na_fila', 'retida') ORDER BY q.id LOOP
      v_s := ml.nome_e_marca(b.texto);
      IF NOT v_achou THEN
        v_s := ml.abertura_sem_saudacao(v_s, (SELECT k.nome FROM ml.contatos k WHERE k.id = r.contato_id));
        IF v_s = '' THEN DELETE FROM ml.mensagens WHERE id = b.id; CONTINUE; END IF;
        v_achou := true;
      END IF;
      UPDATE ml.mensagens SET texto = v_s WHERE id = b.id;
    END LOOP;
    IF EXISTS (SELECT 1 FROM ml.mensagens q WHERE q.parte_de = r.id AND q.estado IN ('na_fila', 'retida') AND ml.apresenta_de_novo(q.texto)) THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'apresentacao_repetida' WHERE parte_de = r.id AND estado IN ('na_fila', 'retida');
    END IF;
  END LOOP;
  -- A que ainda não saiu (na fila ou retida, e não está saindo agora) volta inteira: quando sair, sai no formato novo.
  FOR r IN SELECT h.id, (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p WHERE p.parte_de = h.id) AS texto
           FROM ml.mensagens h
           WHERE h.aviso_ia AND NOT h.aviso_ia_antigo AND h.texto_aprovado IS NULL AND h.parte_de IS NULL
             AND h.estado IN ('na_fila', 'retida')
             AND (h.enviando_em IS NULL OR h.enviando_em < now() - interval '5 minutes')
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id AND p.estado NOT IN ('na_fila', 'retida'))
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id) LOOP
    DELETE FROM ml.mensagens WHERE parte_de = r.id;
    UPDATE ml.mensagens SET texto = r.texto, aviso_ia = false WHERE id = r.id;
    v_voltaram := v_voltaram + 1;
  END LOOP;
  RETURN jsonb_build_object('marcadas', v_marcadas, 'voltaram', v_voltaram);
END
$fn$;
COMMENT ON FUNCTION ml.acertar_aviso_antigo() IS 'Uma vez, no sql/113 (DEC-314): a primeira mensagem com o aviso de IA no formato antigo, com duas apresentações, que já saiu fica marcada (aviso_ia_antigo), e os balões que ainda não saíram perdem a saudação e a apresentação (o vazio é apagado; a apresentação que sobra retém); a que ainda não saiu volta inteira para a fila e sai no formato novo. Só números.';
REVOKE ALL ON FUNCTION ml.acertar_aviso_antigo() FROM PUBLIC;


-- O texto do aviso no painel e na Ler estado, igual ao que sai (DEC-314; o PR não mexe no ligado nem no mudado_em).
UPDATE ml.touch_points SET o_que = 'o aviso de IA na primeira mensagem ("Oi, tudo bem? Aqui é a Maria, assistente virtual da RXSync."), e a abertura só com o assunto'
WHERE nome = 'rxsync.aviso_ia' AND o_que NOT LIKE '%Oi, tudo bem? Aqui é a Maria%';
UPDATE ml.touch_points SET o_que = 'o aviso de IA na primeira mensagem ("Oi, tudo bem? Aqui é a Maria, assistente virtual da AVX."), e a abertura só com o assunto'
WHERE nome = 'avx.aviso_ia' AND o_que NOT LIKE '%Oi, tudo bem? Aqui é a Maria%';
-- O "em nome de" das missões que não acabaram, no feminino (as respostas fixas o usam: "em nome da RXSync").
UPDATE ml.missoes SET em_nome_de = ml.nome_e_marca(em_nome_de)
WHERE estado <> 'encerrada' AND em_nome_de IS DISTINCT FROM ml.nome_e_marca(em_nome_de);
UPDATE ml.missoes SET em_nome_de = 'a ' || em_nome_de
WHERE estado <> 'encerrada' AND em_nome_de ~ '^(RXSync|AVX)$';

-- Uma vez: a versão antiga marcada, e a que ainda não saiu de volta à fila.
SELECT ml.acertar_aviso_antigo();
