-- 237_automatica_calada_e_marcador.sql — A resposta automática não é resposta, e o campo por preencher não sai
-- (DEC-481 e DEC-482; travas 129 e 80; seção 3.24 do docs/fluxo/negocios.md).
-- Quem usa: o 21 (o "É resposta automática?" e o "Conferir a saída"), o 93 (a ml.esperas_das_retidas).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE. Apaga dado: não.
-- O que é:
--   - DEC-481: a mensagem automática da empresa (a ausência, a saudação, o horário de funcionamento, o catálogo) era
--     conferida só no fim do "Gravar a resposta" do 21, depois da Revisora, da retida e do aviso: a resposta dela era
--     descartada, mas a escalada já estava aberta, a espera curta saía 2 horas depois ("deixa eu ver isso direitinho e
--     te respondo") e o contato ficava como "respondeu". Agora o 21 pergunta logo depois da IA
--     (ml.calar_resposta_automatica): sendo automática, nada mais roda (nem a Revisora, nem a retida, nem o aviso, nem a
--     gravação), a entrada fica marcada (ml.mensagens.automatica), o robô é marcado como na DEC-424 e o "respondeu" que
--     só ela trouxe volta a "contatado". A espera das retidas nunca sai para a escalada de uma mensagem automática nem a
--     um contato marcado como robô. E os padrões conhecidos que faltavam: o horário de funcionamento com dois-pontos
--     (forte) e, só quando o texto não tem mais nada de pessoa, o catálogo, o "agradecemos o seu contato", o "recebemos
--     sua mensagem", o "em breve você será atendido", o "olá, bem-vindo" sem o "seja" e o fecho "como podemos ajudar?".
--   - DEC-482: a conferência de saída (trava 80) retém em toda conversa a resposta com um campo por preencher entre
--     colchetes ("[e-mail]", "[número]", "[nome]") ou entre chaves duplas, com o motivo "marcador" de sempre, e o Jean é
--     avisado; antes, só com o conhecimento da marca ligado e só as chaves duplas.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A marca na entrada ----------
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS automatica text;
COMMENT ON COLUMN ml.mensagens.automatica IS 'Na entrada: ausencia ou saudacao quando o 21 viu a resposta automática da empresa (DEC-481, trava 129); vazia nas mensagens de pessoa. Não conta como resposta.';

-- ---------- 2. O texto pronto, com os padrões que faltavam ----------
-- A do sql/196 (DEC-424) com mais frases de empresa, em dois grupos:
--   - os padrões fortes (os de ausência do sql/196 e o horário com dois-pontos): contam em qualquer ponto do texto;
--   - os padrões fracos ("recebemos sua mensagem", "agradecemos o seu contato", "será atendido", o catálogo, o
--     "bem-vindo à ..." com ou sem o "seja" e o "obrigado por entrar em contato", que eram fortes no sql/196), que uma
--     pessoa também escreve: só contam quando o texto não tem mais nada de pessoa. Tirados os fracos, a saudação ("bom
--     dia", "olá"), o fecho pronto de empresa ("e logo retornamos", "logo falamos com você") e o link, não pode sobrar
--     nenhuma letra nem número. "Recebemos sua mensagem, a doutora vai ver amanhã" é pessoa.
-- O "?" continua barrando, menos o fecho pronto da saudação de empresa ("como podemos ajudar?", "em que podemos
-- ajudar?", no plural), que sai do texto antes da conferência: o resto ainda precisa ser frase pronta, e "isso é
-- mensagem automática?" continua sendo uma pessoa. O texto só de fracos que fechava com esse fecho é saudação.
CREATE OR REPLACE FUNCTION ml.resposta_automatica(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN strpos(t, '?') > 0 THEN NULL
    -- A ausência, os padrões fortes (os do sql/196 e o horário com dois-pontos).
    WHEN t ~ '(esta|essa|isto|isso) e uma (mensagem|resposta) automatica'
      OR t ~ '^(mensagem|resposta) automatica\M'
      OR t ~ 'fora do (nosso )?horario de (atendimento|funcionamento)'
      OR t ~ 'fora do (nosso )?expediente'
      OR t ~ 'nao estamos (disponiveis|atendendo|online|on line)'
      OR t ~ 'estamos (ausentes|indisponiveis|fora do escritorio)'
      OR t ~ '(retornaremos|responderemos)( o (seu )?contato| a sua mensagem| sua mensagem)? (assim que (possivel|pudermos)|em breve|o mais (breve|rapido) possivel|no proximo (dia|horario) util)'
      OR t ~ 'em breve (retornaremos|responderemos|entraremos em contato|um de nossos atendentes|uma de nossas atendentes|nossa equipe)'
      OR t ~ 'nosso horario de (atendimento|funcionamento) (e|eh|:)'
      OR t ~ 'horario de (atendimento|funcionamento) ?:'
      THEN 'ausencia'
    -- Os padrões fracos: só com o resto vazio.
    WHEN t ~ fraco AND regexp_replace(
           regexp_replace(t, fraco || '|\m(ola|oi|bom dia|boa tarde|boa noite|tudo bem|tudo bom)\M'
                             || '|\m(e )?(logo|ja|em breve) (te )?(retornamos|respondemos|falamos com voce)\M'
                             || '|https?://\S+|www\.\S+|wa\.me/\S+', '', 'g'),
           '[^[:alnum:]]', '', 'g') = ''
      THEN CASE WHEN t <> t0 OR t ~ '(catalogo|bem ?-? ?vind|por entrar em contato)' THEN 'saudacao' ELSE 'ausencia' END
  END
  FROM (SELECT t0,
               -- O fecho pronto da saudação de empresa, no plural: sai antes do "?".
               regexp_replace(t0, '(como|em que) podemos (te |lhe )?(ajudar|ser uteis?)( (voce|hoje))?\s*\?', '', 'g') AS t,
               -- Os padrões fracos. O "bem-vindo à ..." (com ou sem o "seja") e o "obrigado por entrar em contato com ..." levam
               -- o nome do lugar, até 4 palavras, só com a pontuação logo depois (o fim do texto não conta, trava 129): sem
               -- pontuação, pode ser pessoa ("bem vindo ao consultorio pode vir amanha"). O custo aceito: o boas-vindas sem
               -- pontuação nenhuma ("Seja bem-vinda à Clínica Sorriso") não é calado, e a Maria responde.
               '(recebemos (a )?sua mensagem'
               || '|agradecemos (o seu|seu|o|a sua|sua) (contato|mensagem)'
               || '|(em instantes|em breve|logo|ja) (voce )?sera atendid[oa]'
               || '|(confira|conheca|acesse|veja) (o |o nosso |nosso )catalogo( completo)?'
               || '|(seja(m)? )?(muito )?bem ?-? ?vind[oa]s? (a|ao|na|no) (\S+ ?){1,4}(?=[.!,;:])'
               || '|(obrigad[oa]s?|agradecemos) por entrar em contato (conosco|com (\S+ ?){1,4}(?=[.!,;:])))' AS fraco
        FROM (SELECT regexp_replace(translate(lower(btrim(COALESCE(p_texto, ''))), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'),
                                    '\s+', ' ', 'g') AS t0) n) x;
$fn$;
COMMENT ON FUNCTION ml.resposta_automatica(text) IS 'O texto pronto da mensagem automática da empresa (DEC-424, DEC-481, trava 129): ausencia, saudacao ou nada; os padrões fortes em qualquer ponto, os fracos (recebemos sua mensagem, agradecemos o contato, será atendido, catálogo, bem-vindo, obrigado por entrar em contato) só com o resto vazio ou só saudação; nunca com "?" (menos o fecho "como podemos ajudar?"). Sozinho não basta: a ml.entrada_automatica confere também a hora.';
REVOKE ALL ON FUNCTION ml.resposta_automatica(text) FROM PUBLIC;

-- ---------- 3. Calar a resposta automática logo depois da IA ----------
-- O 21, logo depois da IA e antes da Revisora: a mensagem do contato que esta execução responde é a resposta automática
-- (as três coisas da DEC-424: o texto pronto, a hora e nenhum sinal de pessoa da IA)? Então nada mais roda: a entrada
-- fica marcada, a marca do robô vale como na DEC-424 (na prospecção, os retornos dela para a pessoa param) e o
-- "respondeu" que só mensagens automáticas trouxeram volta a "contatado". Só a mensagem mais nova do contato: a que
-- ficou para trás já deu lugar a outra.
CREATE OR REPLACE FUNCTION ml.calar_resposta_automatica(p_mensagem bigint, p_contato bigint, p_humano boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_tipo text; v_ultima bigint;
BEGIN
  IF p_mensagem IS NULL OR p_contato IS NULL THEN RETURN jsonb_build_object('calar', false); END IF;
  v_ultima := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada');
  IF v_ultima IS DISTINCT FROM p_mensagem THEN RETURN jsonb_build_object('calar', false); END IF;
  v_tipo := ml.entrada_automatica(p_contato, COALESCE(p_humano, false));
  IF v_tipo IS NULL THEN RETURN jsonb_build_object('calar', false); END IF;
  UPDATE ml.mensagens SET automatica = v_tipo WHERE id = p_mensagem AND direcao = 'entrada';
  PERFORM ml.marcar_so_robo(p_contato, false);
  -- O "respondeu" que a mensagem automática trouxe (a ml.receber_mensagem) não conta: sem nenhuma entrada de pessoa, volta.
  UPDATE ml.contatos k SET estado = 'contatado'
  WHERE k.id = p_contato AND k.estado = 'respondeu'
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.automatica IS NULL);
  RETURN jsonb_build_object('calar', true, 'tipo', v_tipo);
END
$fn$;
COMMENT ON FUNCTION ml.calar_resposta_automatica(bigint, bigint, boolean) IS 'Workflow 21, logo depois da IA (DEC-481, trava 129): a resposta automática da empresa não recebe resposta, não abre escalada, não ganha espera nem aviso e não conta como resposta; marca a entrada, marca o robô (DEC-424) e devolve o "respondeu" a "contatado".';
REVOKE ALL ON FUNCTION ml.calar_resposta_automatica(bigint, bigint, boolean) FROM PUBLIC;

-- ---------- 4. A espera das retidas nunca para a mensagem automática ----------
-- A do sql/227 (DEC-470): a escalada da retida cuja mensagem do contato é automática (marcada pelo 21 ou com o texto
-- pronto), ou com o contato marcado como robô, não ganha a espera curta: fica decidida (espera_em) sem mensagem.
CREATE OR REPLACE FUNCTION ml.esperas_das_retidas()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v text; n integer := 0;
BEGIN
  FOR x IN
    SELECT e.id, e.contato_id,
           (k.so_robo_em IS NOT NULL
            OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = e.mensagem_id AND m.direcao = 'entrada'
                         AND (m.automatica IS NOT NULL OR ml.resposta_automatica(m.texto) IS NOT NULL))) AS automatica
    FROM ml.escaladas e
    JOIN ml.contatos k ON k.id = e.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE e.tipo = 'retida' AND e.estado = 'esperando' AND e.retida_em IS NOT NULL AND e.espera_em IS NULL
      AND e.retida_em <= now() - interval '2 hours' AND mi.papel = 'prospeccao'
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND k.estado <> 'saiu' AND k.apagado_em IS NULL AND k.esquecido_em IS NULL AND k.segurada_em IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
    ORDER BY e.id
    FOR UPDATE OF e SKIP LOCKED
  LOOP
    UPDATE ml.escaladas SET espera_em = now() WHERE id = x.id;
    IF x.automatica THEN CONTINUE; END IF;
    v := ml.espera_curta(x.contato_id);
    IF v <> '' THEN
      PERFORM ml.enfileirar_resposta(x.contato_id, v, 'texto');
      n := n + 1;
    END IF;
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.esperas_das_retidas() IS 'O 93 (DEC-470, trava 142): a escalada retida da prospecção que espera o Jean há 2 horas ou mais, dentro da janela da missão e do horário do contato, ganha a espera curta da lista fixa, uma por dia por contato; nunca texto da IA; nunca para a mensagem automática nem ao contato marcado como robô (DEC-481, trava 129).';
REVOKE ALL ON FUNCTION ml.esperas_das_retidas() FROM PUBLIC;

-- ---------- 5. O campo por preencher (DEC-482) ----------
-- Um campo por preencher no texto: entre colchetes, só letras (com espaço, hífen, barra ou sublinhado), até 40 letras
-- ("[e-mail]", "[número]", "[nome da clínica]"); ou as chaves duplas. Número entre colchetes ("[1]") não conta.
CREATE OR REPLACE FUNCTION ml.tem_marcador(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_texto, '') ~ '\[\s*[[:alpha:]][[:alpha:] _/-]{0,39}\s*\]' OR COALESCE(p_texto, '') ~ '\{\{|\}\}';
$fn$;
COMMENT ON FUNCTION ml.tem_marcador(text) IS 'O texto tem um campo por preencher: [e-mail], [número], [nome] ou chaves duplas (DEC-482, trava 80).';
REVOKE ALL ON FUNCTION ml.tem_marcador(text) FROM PUBLIC;

-- A conferência de saída do 21: o campo por preencher em toda conversa, e a do conhecimento da marca (sql/133) quando
-- ligada. O motivo é o "marcador" de sempre ("porque tinha um campo por preencher" no aviso).
CREATE OR REPLACE FUNCTION ml.conferir_resposta_na_saida(p_contato bigint, p_texto text, p_horario_pedido text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_prob jsonb;
BEGIN
  v := ml.conferir_conhecimento_na_saida(p_contato, p_texto, p_horario_pedido);
  IF NOT ml.tem_marcador(p_texto) THEN RETURN v; END IF;
  v_prob := CASE WHEN (v->>'ok')::boolean IS FALSE THEN COALESCE(v->'problemas', '[]'::jsonb) ELSE '[]'::jsonb END;
  IF NOT v_prob ? 'marcador' THEN v_prob := '["marcador"]'::jsonb || v_prob; END IF;
  RETURN jsonb_build_object('ok', false, 'problemas', v_prob);
END
$fn$;
COMMENT ON FUNCTION ml.conferir_resposta_na_saida(bigint, text, text) IS 'Workflow 21, depois da Revisora e antes da fila (trava 80): o campo por preencher ([e-mail], [número], [nome], chaves duplas) em toda conversa (DEC-482) e a conferência do conhecimento da marca quando ligada (DEC-258); o que falha não sai e vai ao Jean.';
REVOKE ALL ON FUNCTION ml.conferir_resposta_na_saida(bigint, text, text) FROM PUBLIC;
