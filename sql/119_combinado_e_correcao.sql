-- 119: o combinado pelo Jean vale como fato, e ela nunca desdiz sozinha (DEC-321 e DEC-322, travas 102 e 103).
-- O que é: o incidente de 07/12/2026 (docs/incidentes/2026-12-07-oferta-desmentida.md). O Jean mandou, pelo Projeto, uma
-- oferta a uma contato; a contato aceitou; a assistente da conversa (o 21) não sabia que a oferta era do Jean, tratou
-- como promessa dela mesma, fora do "pode dizer", e mandou duas mensagens desdizendo, com pedido de desculpa.
-- Quem usa: o 21 (a "Ler o contexto" e a "Gravar a resposta"), o 24 (o juiz e a reescrita), o 22 (a "Pegar a fila"), o
-- 30 (os avisos "correcao" e "conferir_resposta") e o comando 11 (aprova ou recusa o lote, como sempre).
-- Pode rodar de novo: sim (CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE).
-- O que entra:
--   - ml.combinados_com_o_contato: o que saiu (ou está saindo) para o contato por ordem ou com o ok do Jean (os lotes de
--     recado liberados: o recado pelo Projeto, a ordem pelo WhatsApp do Jean, a correção que ele aprovou; a primeira
--     mensagem e a rodada nova que ele aprovou; a orientação que ele deu ao liberar o contato), em 60 dias; o 21 lê no
--     contexto, o 24 (a Revisora) também, e o pedido à IA leva como o combinado pelo Jean, que vale como o "pode dizer"
--     (trava 102).
--   - ml.desmente: as frases de quem desdiz o que já disse (me adiantei, acabei me adiantando, me enganei, desconsidere,
--     retiro o que disse, não precisa enviar as fotos...).
--   - ml.resposta_neutra: a resposta que só agradece, confirma ou cumprimenta ("que ótimo", "combinado, obrigada").
--   - ml.segurar_desmentido: a resposta nunca sai sozinha, vai inteira para um lote que espera o "pode" do Jean, e o 30
--     avisa com o número do lote (trava 103), quando: desdiz (pela frase ou pelo sinal "desdiz" da IA), numa conversa em
--     que já saiu alguma mensagem dela; foi reescrita pela Revisora numa conversa com um recado do Jean; ou é a primeira
--     resposta dela, não neutra, depois de um recado do Jean das últimas 24 horas (a conferência do código, sem frase de
--     desculpa nenhuma, como a das 10h24). A correção que ainda esperava e ficou velha dá lugar à nova.
--   - ml.desmentidos_na_fila: a mesma conferência na fila do 22, antes de qualquer envio, para toda origem (o retorno e a
--     retomada do 61, o lembrete, a resposta que não passou pela "Gravar a resposta"); devolve o aviso ao 30.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- As correções que esperam o Jean: o lote e o contato.
CREATE TABLE IF NOT EXISTS ml.correcoes (
  lote_id    bigint      PRIMARY KEY REFERENCES ml.lotes ON DELETE CASCADE,
  contato_id bigint      NOT NULL REFERENCES ml.contatos ON DELETE CASCADE,
  motivo     text        NOT NULL DEFAULT 'desdiz' CHECK (motivo IN ('desdiz', 'reescrita', 'primeira_depois_do_combinado')),
  criada_em  timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.correcoes IS 'As respostas seguradas num lote que espera o "pode" do Jean: a que desdizia o que já tinha sido dito, a reescrita numa conversa com recado dele e a primeira depois de um recado dele (DEC-322, trava 103).';
COMMENT ON COLUMN ml.correcoes.lote_id IS 'O lote de recado, não liberado, com as mensagens seguradas.';
COMMENT ON COLUMN ml.correcoes.contato_id IS 'O contato da conversa.';
COMMENT ON COLUMN ml.correcoes.motivo IS 'Por que esperou: desdiz (a frase ou o sinal), reescrita (pela Revisora, com um recado do Jean na conversa) ou primeira_depois_do_combinado (a primeira resposta não neutra depois de um recado do Jean, 24 horas).';
COMMENT ON COLUMN ml.correcoes.criada_em IS 'Quando a resposta foi segurada.';
CREATE INDEX IF NOT EXISTS correcoes_contato ON ml.correcoes (contato_id);

-- O combinado pelo Jean (DEC-321): nos últimos 60 dias, até os 10 mais novos, em ordem,
--   - o que saiu ou está saindo para o contato num lote de recado liberado e não recusado (o recado, a ordem pelo
--     WhatsApp do Jean, a correção que ele aprovou);
--   - a primeira mensagem e a rodada nova que ele aprovou (o lote com a decisão dele, decidido_em; o que saiu sem
--     "aprovar antes" é o roteiro da missão, não um ok dele);
--   - a orientação que ele deu ao liberar o contato (ml.liberar_contato, o 73), marcada como orientação a ela.
-- O texto que saiu é dela (por ordem dele), nunca do contato.
CREATE OR REPLACE FUNCTION ml.combinados_com_o_contato(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('quando', x.quando, 'texto', x.texto, 'de', x.de) ORDER BY x.quando, x.ord), '[]'::jsonb)
  FROM (SELECT y.* FROM (
          SELECT m.id AS ord, COALESCE(m.enviada_em, m.criada_em) AS quando, left(m.texto, 600) AS texto,
                 CASE WHEN l.tipo = 'recado' THEN 'recado' ELSE 'aprovada' END AS de
          FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
          WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado IN ('enviada', 'na_fila')
            AND l.liberado AND NOT l.recusado
            AND (l.tipo = 'recado' OR (l.tipo IN ('primeiro', 'retomada') AND l.decidido_em IS NOT NULL))
            AND m.criada_em > now() - interval '60 days' AND btrim(COALESCE(m.texto, '')) <> ''
          UNION ALL
          SELECT -e.id, e.liberada_em, 'Orientação do Jean a você (não foi dita ao contato): ' || left(e.orientacao, 500), 'orientacao'
          FROM ml.escaladas e
          WHERE e.contato_id = p_contato AND e.liberada_em > now() - interval '60 days' AND btrim(COALESCE(e.orientacao, '')) <> '') y
        ORDER BY y.quando DESC, y.ord DESC
        LIMIT 10) x;
$fn$;
COMMENT ON FUNCTION ml.combinados_com_o_contato(bigint) IS 'Workflows 21 e 24: o que foi dito ao contato por ordem ou com o ok do Jean (os recados liberados, a primeira mensagem e a rodada nova que ele aprovou) e a orientação dele ao liberar o contato, em 60 dias, até 10; vale como o "pode dizer" (DEC-321, trava 102).';
REVOKE ALL ON FUNCTION ml.combinados_com_o_contato(bigint) FROM PUBLIC;

-- As frases de quem desdiz (DEC-322): pede desculpa por ter dito, se corrige, retira, pede para desconsiderar ou para não
-- fazer o que foi oferecido. "Desculpa a demora" não é desdizer.
CREATE OR REPLACE FUNCTION ml.desmente(p_texto text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.simplificar(COALESCE(p_texto, '')) ~ ('('
    || 'me (adiantei|precipitei|enganei|equivoquei|confundi|expressei mal|atrapalhei)'
    || '|(acabei|eu) (me )?(adiantando|precipitando|confundindo|enganando|equivocando|passando do ponto)'
    || '|(fui|estava) (precipitad|apressad|errad)'
    || '|\mme expressei\M|\mquis dizer\M|\merrei\M|\meu errei\M'
    || '|desconsider|pode (ignorar|esquecer) (a|o|minha|meu|aquela|aquele|isso)'
    || '|(esqueca|esquece|ignore|ignora) (o|isso|aquilo) que (eu )?(te )?(falei|disse|mandei|escrevi|ofereci)'
    || '|(retiro|corrijo) o que (eu )?(te )?(falei|disse|ofereci)'
    || '|(falei|disse|escrevi|informei|ofereci|passei) (errado|sem poder|antes da hora|por engano|uma informacao errada)'
    || '|(foi|era) (um |uma )?(engano|equivoco|mal entendido|mal-entendido|confusao minha)'
    || '|(desculp\w*|perdao|perdoa) (pelo|pela|por|a) (engano|confusao|mal entendido|mal-entendido|equivoco|informacao errada|ter (falado|dito|oferecido|prometido))'
    || '|informacao (errada|incorreta|equivocada)'
    || '|(nao|nem) (esta|ta|estava|esta mais) (confirmad|aprovad|autorizad|valendo|disponivel)'
    || '|nao (vale|valera|vai valer) mais'
    || '|(acabei|eu) (oferecendo|prometendo) (algo|uma coisa|o que)'
    || '|(nao|melhor nao) (envie|mande|manda|precisa mandar|precisa enviar|precisa mais mandar|precisa mais enviar|precisa me mandar|precisa me enviar|e preciso enviar|e preciso mandar) (as |a |os |o |nenhuma |nenhum )?(foto|imagem|arquivo|documento|agenda|print)s?'
    || '|\mcorrigindo\M|\mcorrecao\M|\mretificando\M'
    || '|na (verdade|real),? (nao|isso nao|a gente nao|nos nao|eu nao|quem)'
    || '|(nao e|nao funciona) (bem )?(assim|desse jeito)'
    || '|mudanca de planos|deixa (pra|para) la'
    || ')');
$fn$;
COMMENT ON FUNCTION ml.desmente(text) IS 'O texto desdiz o que ela já disse (me adiantei, acabei me adiantando, me enganei, desconsidere, retiro, não vale mais, na verdade não, não precisa enviar as fotos...); "desculpa a demora" não conta (DEC-322, trava 103).';
REVOKE ALL ON FUNCTION ml.desmente(text) FROM PUBLIC;

-- A resposta neutra (DEC-322): só agradece, confirma ou cumprimenta, sem dizer nada novo ("que ótimo", "combinado,
-- obrigada", "perfeito, até mais"). Tirando essas palavras, os sinais e os espaços, não sobra nada; até 160 letras.
CREATE OR REPLACE FUNCTION ml.resposta_neutra(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT length(t) BETWEEN 1 AND 160
     AND btrim(regexp_replace(regexp_replace(t,
           '\m(ok|okay|certo|certinho|combinado|combinadissimo|perfeito|perfeita|otimo|otima|que bom|que otimo|que legal|'
           || 'beleza|show|obrigad[ao]s?|muito obrigad[ao]|valeu|de nada|imagina|por nada|fico feliz|maravilha|legal|entendi|'
           || 'entendido|anotado|anotei|bom dia|boa tarde|boa noite|tudo bem|tudo certo|tudo otimo|sim|claro|isso|isso mesmo|'
           || 'ate mais|ate logo|ate breve|tchau|abraco|abracos|disponha|eu que agradeco|nos que agradecemos|que bom saber|'
           || 'oi|ola|e|muito|mesmo|ai|entao|pra voce|para voce|tambem)\M', '', 'g'),
           '[[:punct:][:space:]]+', '', 'g')) = ''
  FROM (SELECT ml.simplificar(btrim(COALESCE(p_texto, ''))) AS t) s;
$fn$;
COMMENT ON FUNCTION ml.resposta_neutra(text) IS 'A resposta só agradece, confirma ou cumprimenta, sem nada novo, até 160 letras (DEC-322, trava 103).';
REVOKE ALL ON FUNCTION ml.resposta_neutra(text) FROM PUBLIC;

-- A resposta que nunca sai sozinha (DEC-322, trava 103): a que acabou de entrar na fila (o "na_fila" da
-- ml.gravar_resposta, ou a que a ml.desmentidos_na_fila acha na fila) vai inteira para um lote de recado não liberado,
-- que só sai com o "pode" do Jean (o comando 11), quando:
--   - desdiz: uma parte desdiz pela frase (ml.desmente) ou a IA marcou o sinal "desdiz", numa conversa em que já saiu
--     alguma mensagem dela;
--   - reescrita: a Revisora reescreveu a resposta (o 21 manda "reescrita") numa conversa com um recado do Jean (60 dias):
--     a reescrita não tem o sinal "desdiz", e nada garante que respeitou o combinado;
--   - primeira_depois_do_combinado: é a primeira resposta dela depois de um recado do Jean das últimas 24 horas e não é
--     neutra (ml.resposta_neutra). É a conferência do código para o que nenhuma frase pega (a mensagem das 10h24 do
--     incidente, "a secretária lança no painel", contradizia a oferta sem pedir desculpa).
-- A correção anterior do mesmo contato que ainda esperava dá lugar a esta (o lote recusado, as mensagens descartadas).
-- Devolve o aviso ao 30: "correcao" (desdiz) ou "conferir_resposta" (as outras duas), com o número do lote.
CREATE OR REPLACE FUNCTION ml.segurar_desmentido(p_g jsonb, p_contato bigint, p_desdiz text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_fila   bigint := CASE WHEN (p_g->>'na_fila') ~ '^[0-9]{1,18}$' THEN (p_g->>'na_fila')::bigint END;
  v_sinal  text := lower(btrim(COALESCE(p_desdiz, '')));
  k        ml.contatos;
  v_ids    bigint[];
  v_txt    text;
  v_lote   bigint;
  v_nome   text;
  v_rec    bigint;
  v_motivo text;
BEGIN
  IF v_fila IS NULL THEN RETURN '{}'::jsonb; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN '{}'::jsonb; END IF;
  SELECT array_agg(m.id ORDER BY m.id), string_agg(m.texto, ' / ' ORDER BY m.id) INTO v_ids, v_txt
  FROM ml.mensagens m
  WHERE m.contato_id = p_contato AND (m.id = v_fila OR m.parte_de = v_fila) AND m.direcao = 'saida'
    AND m.estado = 'na_fila' AND m.lote_id IS NULL AND m.enviando_em IS NULL;
  IF v_ids IS NULL THEN RETURN '{}'::jsonb; END IF;
  -- Só desdiz quem já disse alguma coisa: sem mensagem dela que já saiu, a resposta segue o caminho de sempre.
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado = 'enviada') THEN
    RETURN '{}'::jsonb;
  END IF;
  IF v_sinal IN ('true', 'sim') OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = ANY (v_ids) AND ml.desmente(m.texto)) THEN
    v_motivo := 'desdiz';
  ELSIF v_sinal = 'reescrita' AND EXISTS (
          SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
          WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado IN ('enviada', 'na_fila')
            AND l.tipo = 'recado' AND l.liberado AND NOT l.recusado AND m.criada_em > now() - interval '60 days'
            AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id)) THEN
    v_motivo := 'reescrita';
  ELSE
    -- O último recado do Jean que saiu nas 24 horas (a correção que ele aprovou não conta: senão, uma puxaria a outra).
    SELECT max(m.id) INTO v_rec FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
    WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado = 'enviada' AND l.tipo = 'recado'
      AND l.liberado AND NOT l.recusado AND m.enviada_em > now() - interval '24 hours'
      AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id);
    IF v_rec IS NOT NULL AND v_fila > v_rec
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada'
                         AND s.id > v_rec AND (s.lote_id IS NULL OR EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = s.lote_id)))
       AND NOT ml.resposta_neutra(v_txt) THEN
      v_motivo := 'primeira_depois_do_combinado';
    END IF;
  END IF;
  IF v_motivo IS NULL THEN RETURN '{}'::jsonb; END IF;
  v_nome := ml.texto_do_aviso(k.nome, 80);
  v_txt := ml.texto_do_aviso(v_txt, 300);
  -- A correção anterior que ainda esperava fica velha: dá lugar a esta.
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  FROM ml.correcoes c WHERE c.lote_id = l.id AND c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado;
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'substituida'
  FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE m.lote_id = c.lote_id AND c.contato_id = p_contato AND l.recusado AND m.estado = 'na_fila';
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'recado', false) RETURNING id INTO v_lote;
  UPDATE ml.mensagens SET lote_id = v_lote, sai_depois_de = NULL WHERE id = ANY (v_ids);
  INSERT INTO ml.correcoes (lote_id, contato_id, motivo) VALUES (v_lote, p_contato, v_motivo);
  RETURN jsonb_build_object('aviso', CASE WHEN v_motivo = 'desdiz' THEN 'correcao' ELSE 'conferir_resposta' END,
    'motivo', v_motivo, 'missao_id', k.missao_id, 'lote_id', v_lote, 'detalhe',
    CASE v_motivo
      WHEN 'desdiz' THEN 'A resposta para ' || COALESCE(v_nome, 'um contato') || ' desdizia o que já tinha sido dito na conversa, e eu segurei'
      WHEN 'reescrita' THEN 'A resposta para ' || COALESCE(v_nome, 'um contato') || ' foi reescrita pela revisão numa conversa com um recado seu, e eu segurei para você conferir'
      ELSE 'A primeira resposta para ' || COALESCE(v_nome, 'um contato') || ' depois do recado que você mandou ficou para você conferir'
    END || '. O texto é este, ' || v_txt || ' (o lote ' || v_lote || ')');
END
$fn$;
COMMENT ON FUNCTION ml.segurar_desmentido(jsonb, bigint, text) IS 'Workflows 21 e 22: a resposta que desdiz o que já foi dito (a frase ou o sinal da IA), a reescrita pela Revisora numa conversa com recado do Jean e a primeira resposta não neutra depois de um recado dele (24 horas) vão inteiras para um lote que espera o "pode" do Jean; devolve o aviso "correcao" ou "conferir_resposta" com o número do lote (DEC-322, trava 103).';
REVOKE ALL ON FUNCTION ml.segurar_desmentido(jsonb, bigint, text) FROM PUBLIC;

-- A mesma conferência na fila (DEC-322, trava 103), para toda origem: antes de qualquer envio, o 22 passa aqui a
-- resposta dela que está na fila e ainda não foi conferida pela "Gravar a resposta" do 21 (o retorno e a retomada do
-- 61, o lembrete, o que o 05 escreveu); a que desdiz ou é a primeira depois de um recado do Jean vai para o lote que
-- espera, e o 22 avisa o Jean pelo 30. Devolve as linhas no formato da ml.fila_para_enviar (acao "correcao" ou
-- "conferir_resposta", o motivo com o texto do aviso).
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
             AND x.criada_em > now() - interval '7 days'
           ORDER BY x.id LIMIT 50
           FOR UPDATE OF x SKIP LOCKED LOOP
    r := ml.segurar_desmentido(jsonb_build_object('na_fila', m.id), m.contato_id, 'false');
    IF r ? 'aviso' THEN
      RETURN QUERY SELECT m.id, r->>'aviso', NULL::text, NULL::text, r->>'detalhe', (r->>'missao_id')::bigint, m.contato_id, NULL::bigint;
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.desmentidos_na_fila() IS 'Workflow 22, antes da fila: a conferência da ml.segurar_desmentido em toda resposta dela na fila, de qualquer origem (o retorno, a retomada, o lembrete); a que não pode sair sozinha vai ao lote que espera o Jean, e o 22 avisa pelo 30 (DEC-322, trava 103).';
REVOKE ALL ON FUNCTION ml.desmentidos_na_fila() FROM PUBLIC;
