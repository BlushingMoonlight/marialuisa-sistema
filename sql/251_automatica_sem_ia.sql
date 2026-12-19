-- 251_automatica_sem_ia.sql — A resposta automática não chama a IA, e as quatro pontas do PR #303 (DEC-500; travas 129
-- e 80; seção 3.24 do docs/fluxo/negocios.md).
-- Quem usa: o 21 (o "Pular a IA?", novo, antes do "Perguntar à IA (06)"), o 93 (a ml.esperas_das_retidas e a
-- ml.respostas_para_avisar), o 22 (a ml.desmentidos_na_fila, no "Pegar a fila") e o 90 (a ml.anotar_lead_do_evento).
-- Pode rodar de novo: sim. Só CREATE OR REPLACE. Apaga dado: não.
-- O que é:
--   1. A IA era chamada para a resposta automática da empresa, e a resposta dela era descartada logo depois (a
--      ml.calar_resposta_automatica, DEC-481): gasto à toa. Agora o 21 pergunta antes da IA (ml.calar_antes_da_ia), com o
--      mesmo teste de sempre (o texto pronto e a hora, DEC-424) e, no lugar do sinal de pessoa da IA, o sinal de pessoa
--      no próprio texto (ml.texto_de_pessoa: a primeira pessoa, o interesse, o pedido para sair, o "número errado", o
--      "sim", o passado) e, mais forte, o texto inteiro pronto (ml.so_texto_pronto: tirando os padrões, as saudações, a
--      pontuação e os links, não sobra nada; qualquer sobra chama a IA). Calada, o que acontece depois é o mesmo de antes: a entrada marcada, o robô marcado, o
--      "respondeu" de volta a "contatado", nada mais roda. Na dúvida, a IA é chamada, e a conferência depois dela continua.
--   2. As pontas do PR #303:
--      - a ml.esperas_das_retidas decidia só pelo texto: agora pela ml.mensagem_automatica (o texto pronto inteiro, a
--        hora e nenhum sinal de pessoa no texto), como o 21;
--      - o aviso "respondeu" do 93 (ml.respostas_para_avisar) contava a resposta automática: a marcada nunca conta, a
--        de texto pronto espera 3 minutos (o tempo de o 21 conferir), e a automática não esconde a pessoa que escreve
--        logo depois;
--      - a frase de espera e o que mais entra na fila sem passar pela conferência de saída do 21 (a espera curta do 93
--        e da retida, as respostas prontas do banco) é conferido no 22, antes da fila, de qualquer origem: o campo por
--        preencher fica retido com o motivo "marcador", e o Jean é avisado (DEC-482, trava 80);
--      - "Estava fora do horário de atendimento, desculpe. Atendemos sim." era ausência: a pessoa no passado ("estava",
--        "fiquei") nunca é texto pronto.
--   3. O lead que chega sem mensagem (o mini teste) ficava com a frase "especialidade X", como se a pessoa tivesse
--      escrito: agora a frase fica vazia.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O texto pronto: a pessoa no passado não é a empresa ----------
-- A do sql/237, com uma regra a mais no começo.
CREATE OR REPLACE FUNCTION ml.resposta_automatica(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN strpos(t, '?') > 0 THEN NULL
    -- Quem conta que estava fora (no passado, na primeira pessoa) é uma pessoa (DEC-500): "Estava fora do horário de
    -- atendimento, desculpe. Atendemos sim." O texto pronto da empresa fala no presente ou no futuro.
    WHEN t ~ '\m(estava|estive|estivemos|estavamos|tava|tavamos|fiquei|ficamos)\M' THEN NULL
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
COMMENT ON FUNCTION ml.resposta_automatica(text) IS 'O texto pronto da mensagem automática da empresa (DEC-424, DEC-481, trava 129): ausencia, saudacao ou nada; nunca com a pessoa no passado ("estava", "fiquei", DEC-500); os padrões fortes em qualquer ponto, os fracos (recebemos sua mensagem, agradecemos o contato, será atendido, catálogo, bem-vindo, obrigado por entrar em contato) só com o resto vazio ou só saudação; nunca com "?" (menos o fecho "como podemos ajudar?"). Sozinho não basta: a ml.entrada_automatica confere também a hora.';
REVOKE ALL ON FUNCTION ml.resposta_automatica(text) FROM PUBLIC;

-- ---------- 2. O sinal de pessoa no próprio texto ----------
-- O que uma pessoa escreve e o texto pronto da empresa não escreve: a primeira pessoa do singular, o interesse, o pedido
-- para sair ou parar, o "número errado", o "engano", o pedido para ligar ou chamar, a pergunta se é robô, o "sim" e o
-- passado (o "desculpe" não: a empresa também escreve). Serve onde a IA não foi chamada (ou não deixou o sinal): na dúvida, é pessoa.
CREATE OR REPLACE FUNCTION ml.texto_de_pessoa(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT t ~ ('\m(eu|me|meu|minha|comigo|quero|queremos|interess\w*|pode mandar|sair|remov\w*|descadastr\w*'
              || '|pare|parar|para de|nao (quero|queremos|tenho|temos)|numero errado|engano|ligue|liga|chame|chama'
              || '|robo|inteligencia artificial|sim|estava|estive|estivemos|estavamos|tava|tavamos|fiquei|ficamos)\M')
  FROM (SELECT regexp_replace(translate(lower(btrim(COALESCE(p_texto, ''))), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'),
                              '\s+', ' ', 'g') AS t) x;
$fn$;
COMMENT ON FUNCTION ml.texto_de_pessoa(text) IS 'O texto tem sinal de pessoa (a primeira pessoa, o interesse, o pedido para sair, o número errado, o sim, o passado): onde a IA não deu o sinal dela, a mensagem não é tratada como resposta automática (DEC-500, trava 129).';
REVOKE ALL ON FUNCTION ml.texto_de_pessoa(text) FROM PUBLIC;

-- ---------- 2b. Só o texto pronto, e nada mais ----------
-- Calar antes da IA (e a espera das retidas) só quando o texto inteiro é o texto pronto: tirando os padrões fortes e
-- fracos da ml.resposta_automatica, as saudações, o "desculpe", o "obrigado", o "estamos", o "no momento", o horário
-- (os dias e as horas, só quando o texto fala do horário de atendimento), a pontuação e os links, não sobra nada.
-- Qualquer sobra ("Não estamos atendendo representantes", "Fora do horário de atendimento. Já temos sistema") é de
-- pessoa até a IA dizer o contrário (trava 129: a pessoa nunca é calada como robô).
CREATE OR REPLACE FUNCTION ml.so_texto_pronto(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.resposta_automatica(p_texto) IS NOT NULL
     AND regexp_replace(
           -- 4. O horário (os dias, as horas e as ligações), só quando o texto fala do horário de atendimento.
           CASE WHEN t0 ~ 'horario de (atendimento|funcionamento)'
                THEN regexp_replace(t3,
                       '\m(segunda|terca|quarta|quinta|sexta|sabado|domingo)s?(-feiras?)?\M|\m(seg|ter|qua|qui|sex|sab|dom|feriados?)\M'
                       || '|\m[0-9]{1,2} ?(h|hs|hrs|horas)([0-9]{2})?\M|\m[0-9]{1,2} ?: ?[0-9]{2}\M|\m[0-9]{1,2}h\M'
                       || '|\m(de|da|das|do|dos|a|as|ate|e|aos|nos)\M', '', 'g')
                ELSE t3 END,
           '[^[:alnum:]]', '', 'g') = ''
  FROM (SELECT t0,
               -- 3. As saudações, os fechos de sempre e os enchimentos do texto pronto.
               regexp_replace(t2, '\m(ola|oi|bom dia|boa tarde|boa noite|tudo bem|tudo bom)\M'
                                  || '|\m(e )?(logo|ja|em breve) (te )?(retornamos|respondemos|falamos com voce)\M'
                                  || '|\m(obrigad[oa]s?|agradecemos)( (pela|pelo|por sua|pela sua|pelo seu) (mensagem|contato))?\M'
                                  || '|\m(desculpe|desculpa|pedimos desculpas|no momento|neste momento|nesse momento|estamos)\M'
                                  || '|https?://\S+|www\.\S+|wa\.me/\S+', '', 'g') AS t3
        FROM (SELECT t0,
                     -- 2. Os padrões fracos (os mesmos da ml.resposta_automatica).
                     regexp_replace(t1,
                       '(recebemos (a )?sua mensagem'
                       || '|agradecemos (o seu|seu|o|a sua|sua) (contato|mensagem)'
                       || '|(em instantes|em breve|logo|ja) (voce )?sera atendid[oa]'
                       || '|(confira|conheca|acesse|veja) (o |o nosso |nosso )catalogo( completo)?'
                       || '|(seja(m)? )?(muito )?bem ?-? ?vind[oa]s? (a|ao|na|no) (\S+ ?){1,4}(?=[.!,;:])'
                       || '|(obrigad[oa]s?|agradecemos) por entrar em contato (conosco|com (\S+ ?){1,4}(?=[.!,;:])))', '', 'g') AS t2
              FROM (SELECT t0,
                           -- 1. O fecho "como podemos ajudar?" e os padrões fortes, em qualquer ponto.
                           regexp_replace(regexp_replace(t0, '(como|em que) podemos (te |lhe )?(ajudar|ser uteis?)( (voce|hoje))?\s*\?', '', 'g'),
                             '(esta|essa|isto|isso) e uma (mensagem|resposta) automatica|(mensagem|resposta) automatica'
                             || '|fora do (nosso )?horario de (atendimento|funcionamento)|fora do (nosso )?expediente'
                             || '|nao estamos (disponiveis|atendendo|online|on line)|estamos (ausentes|indisponiveis|fora do escritorio)'
                             || '|(retornaremos|responderemos)( o (seu )?contato| a sua mensagem| sua mensagem)? (assim que (possivel|pudermos)|em breve|o mais (breve|rapido) possivel|no proximo (dia|horario) util)'
                             || '|em breve (retornaremos|responderemos|entraremos em contato)'
                             || '|nosso horario de (atendimento|funcionamento) (e|eh|:)|horario de (atendimento|funcionamento) ?:', '', 'g') AS t1
                    FROM (SELECT regexp_replace(translate(lower(btrim(COALESCE(p_texto, ''))), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'),
                                                '\s+', ' ', 'g') AS t0) n) a) b) c;
$fn$;
COMMENT ON FUNCTION ml.so_texto_pronto(text) IS 'O texto inteiro é o texto pronto da empresa (DEC-500, trava 129): tirando os padrões da ml.resposta_automatica, as saudações, o desculpe, o obrigado, o horário (quando o texto fala dele), a pontuação e os links, não sobra nada; qualquer sobra é de pessoa até a IA dizer o contrário.';
REVOKE ALL ON FUNCTION ml.so_texto_pronto(text) FROM PUBLIC;

-- ---------- 3. Uma mensagem é a resposta automática? ----------
-- A ml.entrada_automatica (sql/196) para uma mensagem dada, e não só a última do contato: o texto pronto, a hora (até 5
-- minutos depois de uma mensagem dela que saiu, ou a primeira entrada depois da abertura), nenhum sinal de pessoa no
-- texto e o texto inteiro é o texto pronto (ml.so_texto_pronto). Usada pela ml.esperas_das_retidas.
CREATE OR REPLACE FUNCTION ml.mensagem_automatica(p_mensagem bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.resposta_automatica(e.texto)
  FROM ml.mensagens e
  WHERE e.id = p_mensagem AND e.direcao = 'entrada' AND NOT ml.texto_de_pessoa(e.texto) AND ml.so_texto_pronto(e.texto)
    AND (EXISTS (SELECT 1 FROM ml.mensagens s
                 WHERE s.contato_id = e.contato_id AND s.direcao = 'saida' AND s.estado = 'enviada'
                   AND s.enviada_em <= e.criada_em AND s.enviada_em > e.criada_em - interval '5 minutes')
         OR (EXISTS (SELECT 1 FROM ml.mensagens s
                     WHERE s.contato_id = e.contato_id AND s.direcao = 'saida' AND s.estado = 'enviada' AND s.enviada_em <= e.criada_em)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens o
                             WHERE o.contato_id = e.contato_id AND o.direcao = 'entrada' AND o.id <> e.id AND o.criada_em <= e.criada_em)));
$fn$;
COMMENT ON FUNCTION ml.mensagem_automatica(bigint) IS 'A mensagem dada é a resposta automática da empresa (DEC-424, DEC-500, trava 129): o texto pronto inteiro, sem sobra (ml.so_texto_pronto), a hora e nenhum sinal de pessoa no texto; o tipo, ou nada.';
REVOKE ALL ON FUNCTION ml.mensagem_automatica(bigint) FROM PUBLIC;

-- ---------- 4. Calar antes da IA ----------
-- O 21, antes do "Perguntar à IA (06)": a ml.calar_resposta_automatica de sempre (só a mensagem mais nova do contato, o
-- texto pronto e a hora; a marca na entrada, o robô, o "respondeu" que volta), só quando o texto inteiro é o texto
-- pronto (ml.so_texto_pronto, sem sobra nenhuma) e sem sinal de pessoa no texto, no lugar do sinal da IA. Qualquer
-- sobra chama a IA. Calada, a IA não é chamada; senão, segue tudo como antes, e o "É resposta automática?" depois da
-- IA confere de novo, com o sinal dela.
CREATE OR REPLACE FUNCTION ml.calar_antes_da_ia(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE sql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.calar_resposta_automatica(p_mensagem, p_contato,
           COALESCE((SELECT ml.texto_de_pessoa(e.texto) OR NOT ml.so_texto_pronto(e.texto) FROM ml.mensagens e WHERE e.id = p_mensagem AND e.contato_id = p_contato), true));
$fn$;
COMMENT ON FUNCTION ml.calar_antes_da_ia(bigint, bigint) IS 'Workflow 21, antes da IA (DEC-500, trava 129): a resposta automática da empresa não chama a IA; o mesmo teste da ml.calar_resposta_automatica, só com o texto inteiro pronto (ml.so_texto_pronto, sem sobra) e sem sinal de pessoa no texto, no lugar do sinal da IA; qualquer sobra, e na dúvida, a IA é chamada.';
REVOKE ALL ON FUNCTION ml.calar_antes_da_ia(bigint, bigint) FROM PUBLIC;

-- ---------- 5. A espera das retidas: o texto, a hora e o sinal de pessoa ----------
-- A do sql/237, com a ml.mensagem_automatica no lugar do texto sozinho.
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
                         AND (m.automatica IS NOT NULL OR ml.mensagem_automatica(m.id) IS NOT NULL))) AS automatica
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
COMMENT ON FUNCTION ml.esperas_das_retidas() IS 'O 93 (DEC-470, trava 142): a escalada retida da prospecção que espera o Jean há 2 horas ou mais, dentro da janela da missão e do horário do contato, ganha a espera curta da lista fixa, uma por dia por contato; nunca texto da IA; nunca para a mensagem automática (a marcada pelo 21, ou o texto pronto com a hora e sem sinal de pessoa, DEC-500) nem ao contato marcado como robô (DEC-481, trava 129).';
REVOKE ALL ON FUNCTION ml.esperas_das_retidas() FROM PUBLIC;

-- ---------- 6. O "respondeu" do 93 sem a resposta automática ----------
-- A do sql/195, com a resposta automática fora da parte 1.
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
  -- bloqueados e os contatos das missões da empresa de agentes (a empresa tem os alarmes dela).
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
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.da_empresa)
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
COMMENT ON FUNCTION ml.respostas_para_avisar() IS 'Workflow 93, a cada minuto, ao 30 como "contato_respondeu": quem respondeu à Maria depois de pelo menos 1 hora sem escrever, uma vez por resposta, nunca pela resposta automática da empresa (DEC-500), com o porquê quando ela não responde (DEC-353, DEC-420); e a mensagem que ficou sem resposta (a IA que falhou, a missão pausada, o contato pausado, a conversa segurada), com o porquê, uma vez por contato a cada hora (DEC-419, trava 127). A marca, o primeiro nome, o final do número e o contato; nunca o texto.';
REVOKE ALL ON FUNCTION ml.respostas_para_avisar() FROM PUBLIC;

-- ---------- 7. O campo por preencher na fila do 22, de qualquer origem ----------
-- A do sql/195, com a conferência do marcador antes da do desmentido.
CREATE OR REPLACE FUNCTION ml.desmentidos_na_fila()
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE m ml.mensagens; r jsonb;
BEGIN
  FOR m IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.estado = 'na_fila' AND x.lote_id IS NULL AND x.parte_de IS NULL
             AND x.enviando_em IS NULL AND x.tipo = 'texto' AND x.contato_id IS NOT NULL
             AND NOT x.palavras_do_jean
             AND x.criada_em > now() - interval '7 days'
           ORDER BY x.id LIMIT 50
           FOR UPDATE OF x SKIP LOCKED LOOP
    -- O campo por preencher (DEC-482, DEC-500, trava 80): a conferência de saída do 21 não vê o que entra na fila por
    -- outro caminho (a espera curta do 93 e da retida, as respostas prontas do banco); aqui, de qualquer origem, a
    -- mensagem fica retida com o motivo "marcador", e o 22 avisa o Jean (a mensagem_retida). A que o Jean soltou sai.
    IF NOT m.liberada_pelo_jean
       AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = m.id OR x.parte_de = m.id) AND x.estado = 'na_fila'
                     AND ml.tem_marcador(x.texto)) THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'marcador' WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, 'marcador'),
                          (SELECT k.missao_id FROM ml.contatos k WHERE k.id = m.contato_id), m.contato_id, NULL::bigint;
      CONTINUE;
    END IF;
    r := ml.segurar_desmentido(jsonb_build_object('na_fila', m.id), m.contato_id, 'false');
    IF r ? 'aviso' THEN
      RETURN QUERY SELECT m.id, r->>'aviso', NULL::text, NULL::text, r->>'detalhe', (r->>'missao_id')::bigint, m.contato_id, NULL::bigint;
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.desmentidos_na_fila() IS 'Workflow 22, antes da fila: o campo por preencher, de qualquer origem, fica retido com o motivo marcador e o aviso da mensagem retida (DEC-500, trava 80); a conferência da ml.segurar_desmentido em toda resposta dela na fila, de qualquer origem (o retorno, a retomada, o lembrete); a que não pode sair sozinha vai ao lote que espera o Jean, e o 22 avisa pelo 30 (DEC-322, trava 103). A resposta que o Jean escreveu não é conferida (DEC-421).';
REVOKE ALL ON FUNCTION ml.desmentidos_na_fila() FROM PUBLIC;

-- ---------- 8. O lead sem mensagem fica sem frase ----------
-- A do sql/183, sem a especialidade no lugar da frase.
CREATE OR REPLACE FUNCTION ml.anotar_lead_do_evento(p_marca text, p_tipo text, p_corpo jsonb, p_telefone_hmac text, p_ela_chama boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_o jsonb := CASE WHEN jsonb_typeof(p_corpo->'origem') = 'object' THEN p_corpo->'origem' ELSE '{}' END;
        v_d jsonb := CASE WHEN jsonb_typeof(p_corpo->'dados') = 'object' THEN p_corpo->'dados' ELSE '{}' END;
        v_quando timestamptz; v_entrada text;
BEGIN
  BEGIN
    v_quando := (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    v_quando := NULL;
  END;
  IF v_quando < now() - interval '72 hours' THEN RETURN false; END IF;
  v_entrada := CASE WHEN p_marca = 'rxsync' AND p_tipo = 'chat.iniciado' AND v_o->>'canal' = 'suporte' THEN 'suporte'
                    ELSE ml.entrada_do_lead(p_marca, p_tipo) END;
  RETURN ml.anotar_lead_novo(p_marca, v_entrada,
    COALESCE(NULLIF(p_telefone_hmac, ''), NULLIF(p_corpo->>'ref_externa', ''), p_corpo->>'evento_id'),
    p_corpo->'pessoa'->>'nome', p_corpo->'pessoa'->>'telefone', p_corpo->'empresa'->>'nome',
    NULLIF(concat_ws(', ', ml.texto_curto(regexp_replace(COALESCE(v_o->>'canal', ''), '[^[:alnum:] _./-]', '', 'g'), 30),
                     'campanha ' || ml.texto_curto(regexp_replace(COALESCE(v_o->>'utm_source', ''), '[^[:alnum:] _./-]', '', 'g'), 30)), ''),
    -- Só o que a pessoa escreveu (DEC-500): sem mensagem, a frase fica vazia; a especialidade não vira frase.
    COALESCE(ml.texto_curto(v_d->>'mensagem', 200), ml.texto_curto(v_d->>'duvida', 200), ml.texto_curto(v_d->>'assunto', 200)),
    p_ela_chama);
EXCEPTION WHEN others THEN
  RAISE WARNING 'lead novo do evento não anotado: %', SQLSTATE;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_lead_do_evento(text, text, jsonb, text, boolean) IS 'Workflow 90: o evento de lead (o cadastro, o pedido de demonstração, o mini teste, o chat, o formulário da AVX) vai à fila do aviso ao Jean, mesmo com o touch point da entrada desligado (DEC-272, trava 91); o chat do suporte entra como "suporte" (DEC-400); o evento com mais de 72 horas, não (DEC-315, trava 97); a frase é só o que a pessoa escreveu, vazia sem mensagem (DEC-500).';
REVOKE ALL ON FUNCTION ml.anotar_lead_do_evento(text, text, jsonb, text, boolean) FROM PUBLIC;

