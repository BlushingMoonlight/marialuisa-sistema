-- 266_apresentacao_e_pergunta_simples.sql — Ela não se apresenta como assistente virtual sem ninguém perguntar, e a
-- pergunta simples ("Que site?") nunca fica sem resposta (DEC-517, trava 152; docs/fluxo/prospeccao.md, seção 6.3).
-- Quem usa: o 24 (a ml.revisar_resposta, a ml.permitido_para_o_juiz), o 10 (a ml.criar_missao_pelo_comando), o 21 (a
--   ml.registrar_retida, sem mudar a consulta) e o 93 (a ml.retidas_para_lembrar).
-- Pode rodar de novo: sim (CREATE OR REPLACE e UPDATE pelo nome da regra).
-- O que é:
--   1. A apresentação: o nome dela seguido, na mesma frase, de "assistente virtual", "IA", "robô" ou parecido, sem que a
--      pessoa tenha perguntado (na dúvida, perguntou). A declaração em primeira pessoa ("sou uma assistente virtual, uma
--      IA") nunca é trocada pelo servidor: sem a pergunta, só pede outra versão. O servidor conserta o que dá ("Aqui é a Maria, da RXSync. A RXSync é a assistente virtual
--      que atende ..."); o que não dá é uma falha dura na resposta da IA (pede outra) e uma recusa no comando. O produto
--      ("a gente tem uma assistente virtual") passa. A resposta à pergunta séria (DEC-033) e o aviso que o Jean pode ligar
--      (rxsync.aviso_ia, avx.aviso_ia) não mudam.
--   2. Os fatos que o juiz lê: o endereço do site, quem ela é, o que é a marca, o preço público, o teste, o manual do
--      negócio e a origem que o banco tem do contato. A regra nao_inventa dizia que a origem é sempre "do Google", e o juiz
--      não recebia o manual nem a origem.
--   3. A resposta pronta à pergunta simples, montada só de fatos do manual, quando a da IA fica retida.
--   4. Nada de "vou confirmar" horas depois (muda em parte a DEC-470): às 2 horas, quem recebe é o Jean, de novo.
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A apresentação ----------
-- O texto sem o que está entre aspas (o que alguém disse), com a "IA" só em maiúsculas levando uma marca interna (U+E000,
-- "eu ia te perguntar" não é a IA) e com cada APRESENTAÇÃO errada trocada por outra marca (U+E001). A apresentação é sempre
-- com o nome dela: "aqui é a Maria, assistente virtual", "me chamo Maria, sou a assistente virtual", "Maria, da RXSync, a
-- IA que ...". Sem o nome não é apresentação: "É uma assistente virtual que atende o WhatsApp" é o produto, e "quem fala é a
-- assistente virtual" também.
CREATE OR REPLACE FUNCTION ml.marcar_apresentacao(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT regexp_replace(regexp_replace(regexp_replace(x.t,
           c.intro || '\s+(a\s+)?maria\M' || c.cola || c.termo, E'\uE001', 'gi'),
           '\mmaria(\s+lu[ií][sz]a)?(\s*,?\s*aqui\M|\s*,?\s*(aqui\s*,?\s*)?d[ao]\s+(equipe\s+d[ao]\s+)?(rxsync|avx)\M)' || c.cola || c.termo, E'\uE001', 'gi'),
           c.intro || '\s+((a|uma|sua)\s+)?' || c.termo || '\s*,?\s+(a\s+)?maria\M', E'\uE001', 'gi')
  FROM (SELECT regexp_replace(regexp_replace(COALESCE(p_texto, ''), '"[^"\n]*"|“[^”\n]*”', ' ', 'g'), '\mI(\.?)A\M', E'\uE000IA', 'g') AS t) x,
       (SELECT '(\maqui(\s+quem\s+(fala|escreve))?\s+(é|É|eh)|\maqui\s+fala|\mquem\s+(fala|escreve|(está|tá|ta)\s+falando)\s+(aqui\s+)?(é|É|eh)|\msou|\mme\s+chamo|\mmeu\s+nome\s+(é|É|eh)|\m(você|voce|vc)\s+(está|tá|ta|esta)\s+falando\s+com|(^|[.!?,\n])\s*(é|É|eh))' AS intro,
               '([[:space:],;:()–—-]|\m(eu|sou|aqui|da|do|de|a|o|uma|um|sua|eh|equipe|clínica|clinica|rxsync|avx|lu[ií][sz]a)\M|é\s)*' AS cola,
               '(\m(assistentes?\s+(virtual|digital|autom[aá]tica|inteligente|(de|com)\s+' || E'\uE000' || '?ia)|atendente\s+virtual|secret[aá]ria\s+virtual|agente\s+(virtual|(de|com)\s+' || E'\uE000' || '?ia)|rob[oô]|robozinh[oa]|bot|chatbot|intelig[eê]ncia\s+artificial)|' || E'\uE000' || 'ia)(?![[:alnum:]])' AS termo) c;
$fn$;
COMMENT ON FUNCTION ml.marcar_apresentacao(text) IS 'O texto com cada apresentação da Maria como assistente virtual, IA ou robô (o termo colado ao nome dela, na mesma frase) trocada por uma marca interna (DEC-517, trava 152).';
REVOKE ALL ON FUNCTION ml.marcar_apresentacao(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.se_apresenta_como_ia(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT strpos(ml.marcar_apresentacao(p_texto), E'\uE001') > 0; $fn$;
COMMENT ON FUNCTION ml.se_apresenta_como_ia(text) IS 'O texto apresenta a Maria, pelo nome, como assistente virtual, IA ou robô (DEC-517, trava 152). O produto ("é uma assistente virtual que atende...") não conta.';
REVOKE ALL ON FUNCTION ml.se_apresenta_como_ia(text) FROM PUBLIC;

-- A DECLARAÇÃO, a verdade dita em primeira pessoa (DEC-033): "sou uma assistente virtual, uma IA", "não é uma pessoa, não",
-- "aqui é uma IA". Nunca é reescrita pelo servidor. O "sim" e o "não" no começo contam só junto da apresentação ("Sim, sou a
-- Maria, assistente virtual da RXSync"): parece resposta a uma pergunta.
CREATE OR REPLACE FUNCTION ml.declara_ser_ia(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT x.t ~* ('(\msou|\maqui\s+(é|É|eh|fala)|\m(você|voce|vc)\s+(está|tá|ta|esta)\s+(falando|conversando)\s+com)\s+((a|o|uma|um|só|so|sim|mesmo|apenas|na verdade)\s*,?\s+)*' || c.termo)
      OR x.t ~* ('\mn[aã]o\s*,?\s+(é|É|eh|sou)\s+((uma?|nenhuma?)\s+)?(pessoa|human[oa]|gente|ser\s+humano)\M')
      OR x.t ~* ('\mn[aã]o\s+(tem|há)\s+((uma?|nenhuma?)\s+)?(pessoa|human[oa]|gente)\s+(aqui|por\s+aqui|do\s+outro\s+lado|respondendo)\M')
      OR x.t ~* ('\m(est[ae]|ess[ae])\s+(atendimento|conversa|resposta|mensagem)\s+(aqui\s+)?(é|É|eh)\s+(feit[oa]\s+|escrit[oa]\s+)?(autom[aá]tic|virtual|por\s+(uma?\s+)?' || c.termo || ')')
      OR x.t ~* (E'\uE001' || '\s*(,|e|ou)?\s*((uma?|a|o)\s+)?' || c.termo)
      OR (strpos(x.t, E'\uE001') > 0 AND x.t ~* '^\s*(oi\s*[,!.]?\s*)?(sim|n[aã]o|isso|exat[oa]|exatamente|na\s+verdade|claro|pois\s+é)(?![[:alnum:]])')
  FROM (SELECT ml.marcar_apresentacao(p_texto) AS t) x,
       (SELECT '(assistente\s+(virtual|digital|autom[aá]tica|inteligente|(de|com)\s+' || E'\uE000' || '?ia)|atendente\s+virtual|secret[aá]ria\s+virtual|agente\s+(virtual|(de|com)\s+' || E'\uE000' || '?ia)|rob[oô]|robozinh[oa]|bot|chatbot|intelig[eê]ncia\s+artificial|' || E'\uE000' || 'ia)(?![[:alnum:]])' AS termo) c;
$fn$;
COMMENT ON FUNCTION ml.declara_ser_ia(text) IS 'O texto diz, em primeira pessoa, que ela é uma IA, uma assistente virtual ou que não é uma pessoa: a verdade (DEC-033), que o servidor nunca reescreve (DEC-517, trava 152).';
REVOKE ALL ON FUNCTION ml.declara_ser_ia(text) FROM PUBLIC;

-- O conserto, sem a IA, só da apresentação com o nome: tira o termo ou, na RXSync, passa a descrição para outra frase, sobre o
-- produto. O texto com uma declaração volta inteiro como veio, e o que não dá para consertar também.
CREATE OR REPLACE FUNCTION ml.consertar_apresentacao(p_texto text, p_marca text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text := p_texto;
  v_nome text := CASE p_marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END;
  c_intro CONSTANT text := '(?:\maqui(?:\s+quem\s+(?:fala|escreve))?\s+(?:é|É|eh)|\maqui\s+fala|\mquem\s+(?:fala|escreve|(?:está|tá|ta)\s+falando)\s+(?:aqui\s+)?(?:é|É|eh)|\msou|\mme\s+chamo|\mmeu\s+nome\s+(?:é|É|eh)|\m(?:você|voce|vc)\s+(?:está|tá|ta|esta)\s+falando\s+com)';
  c_termo CONSTANT text := '((?:assistente\s+(?:virtual|digital|autom[aá]tica|inteligente|(?:de|com)\s+' || E'\uE000' || 'IA)|atendente\s+virtual|secret[aá]ria\s+virtual|intelig[eê]ncia\s+artificial|' || E'\uE000' || 'IA)(?![[:alnum:]]))';
  c_sep   CONSTANT text := '\s*[,(–—-]?\s*(?:(?:e\s+)?(?:eu\s+)?sou\s+|(?:é|eh)\s+)?(?:(?:a|uma|sua)\s+)?';
  c_marca CONSTANT text := '\s*,?\s+d[ao]\s+(?:equipe\s+d[ao]\s+)?(?:RXSync|AVX)\M';
  c_que   CONSTANT text := '\s*\)?\s*,?\s+que\s+(?=[[:alpha:]])';
  c_fim   CONSTANT text := '(?=\s*(?:[.!?,;\n]|$)|\s+e\s)';
  v_sem   text;  -- a apresentação sem a marca
  v_com   text;  -- a apresentação já com a marca
BEGIN
  IF v_nome IS NULL OR NOT ml.se_apresenta_como_ia(t) OR ml.declara_ser_ia(t)
     -- O que está entre aspas é de outra pessoa: com uma apresentação ali, o servidor não mexe.
     OR EXISTS (SELECT 1 FROM regexp_matches(t, '"([^"\n]*)"|“([^”\n]*)”', 'g') q WHERE ml.se_apresenta_como_ia(COALESCE(q[1], q[2]))) THEN RETURN p_texto; END IF;
  t := regexp_replace(t, '\mIA\M', E'\uE000IA', 'g');
  -- "aqui é a assistente virtual Maria" vira "aqui é a Maria".
  t := regexp_replace(t, '(' || c_intro || ')\s+(?:(?:a|uma|sua)\s+)?' || c_termo || '\s*,?\s+(?:a\s+)?(?=Maria\M)', '\1 a ', 'gi');
  v_sem := '(' || c_intro || '\s+(?:a\s+)?Maria(?:\s+Lu[ií][sz]a)?|\mMaria(?:\s+Lu[ií][sz]a)?\s*,?\s+aqui|(?:^|[.!?,\n])\s*(?:é|É|eh)\s+a\s+Maria)';
  v_com := '((?:' || c_intro || '\s+(?:a\s+)?)?\mMaria(?:\s+Lu[ií][sz]a)?(?:\s*,?\s+aqui)?' || c_marca || ')';
  -- "..., a assistente virtual que atende o WhatsApp": é o produto, numa frase só dele (só na RXSync, que é uma assistente).
  IF p_marca = 'rxsync' THEN
    t := regexp_replace(t, v_com || c_sep || c_termo || '(?:' || c_marca || ')?' || c_que, '\1. A RXSync é a \2 que ', 'gi');
    t := regexp_replace(t, v_sem || c_sep || c_termo || '(?:' || c_marca || ')?' || c_que, '\1, da RXSync. A RXSync é a \2 que ', 'gi');
  END IF;
  -- "Maria, da RXSync, assistente virtual" e "Maria, assistente virtual da RXSync": só a apresentação.
  t := regexp_replace(t, v_com || c_sep || c_termo || '(?:' || c_marca || ')?\)?' || c_fim, '\1', 'gi');
  t := regexp_replace(t, v_sem || c_sep || c_termo || '(?:' || c_marca || ')?\)?' || c_fim, '\1, da ' || v_nome, 'gi');
  t := replace(t, E'\uE000', '');
  -- Só vale o conserto inteiro: se sobrou alguma apresentação errada, o texto volta como veio.
  RETURN CASE WHEN ml.se_apresenta_como_ia(t) THEN p_texto ELSE t END;
END
$fn$;
COMMENT ON FUNCTION ml.consertar_apresentacao(text, text) IS 'Conserta, sem a IA, só a apresentação com o nome dela como assistente virtual (DEC-517, trava 152). A declaração em primeira pessoa (ml.declara_ser_ia) e o que não dá voltam como vieram.';
REVOKE ALL ON FUNCTION ml.consertar_apresentacao(text, text) FROM PUBLIC;

-- O texto pergunta, de qualquer jeito, se fala com uma pessoa ou com uma máquina? Em qualquer dúvida, sim: o erro aqui só deixa
-- a verdade sair. Só não conta quem conta que a clínica já tem ou usa um robô, sem perguntar nada.
CREATE OR REPLACE FUNCTION ml.pergunta_se_e_ia(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((ml.conferir_entrada(p_texto)->>'robo')::boolean, false)
      OR (NOT (strpos(COALESCE(p_texto, ''), '?') = 0
               AND s ~ '^ ((oi|ola|bom dia|boa tarde|boa noite) )?(a gente|nos|a clinica|o consultorio|aqui)( aqui)?( ja)? (tem|temos|usa|usamos|usava) (um |uma |o |a )?(robo|bot|chatbot|assistente virtual|secretaria virtual|atendente virtual|ia|sistema automatico)( [a-z ]*)?$')
          AND (s ~ ' (robos?|robozinh[oa]|bots?|chatbots?|chatgpt|gpt|humanos?|humanas?|computador|maquina|automatic[oa]s?|automatizad[oa]s?|automacao|inteligencia artificial|artificial|virtual|virtuais|gravacao|gravad[oa]) '
               OR s ~ ' (uma pessoa|pessoa (ou|mesmo|real|fisica|de verdade|que (fala|responde|escreve|ta|esta))|pessoas (reais|de verdade|respondendo)|(com|e|eh|tem) (uma )?pessoa|alguem (ai|de verdade|real|respondendo|mesmo)|(e|eh|tem|sao|com) gente|gente (ai|mesmo|de verdade|respondendo|real)|de carne e osso|(voce|vc|tu) (existe|e real|eh real|e de verdade|eh de verdade)|(voce|vc|tu) (e|eh) (um |uma )?(programa|sistema|aplicativo|app)) '
               OR s ~ ' (ou (e |eh )?(um |uma |o |a )?(sistema|programa|app|aplicativo)|(e|eh) (um |o )?(sistema|programa) $|(pre )?programad[oa]s?|(resposta|respostas|mensagem|mensagens|texto|textos) (pront[oa]s?|padrao|copiad[oa]s?)|copia e cola|(voce|vc|tu) mesm[oa]|viv[oa]|(moca|moco|mulher|homem|menina|menino|rapaz|atendente|secretaria|funcionaria|alguem) (real|mesmo|de verdade)) '
               OR s ~ ' (e|eh|por|uma|um|com|de|da|sua|alguma|ou|voce|vc|tu|usa|usam|a) ia '
               OR COALESCE(p_texto, '') ~ '\mI\.?A\M'))
  FROM (SELECT ' ' || btrim(regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9]+', ' ', 'g')) || ' ' AS s) x;
$fn$;
COMMENT ON FUNCTION ml.pergunta_se_e_ia(text) IS 'O texto pergunta, de qualquer jeito, se fala com uma pessoa ou com uma máquina; na dúvida, sim (DEC-033, DEC-517, trava 152).';
REVOKE ALL ON FUNCTION ml.pergunta_se_e_ia(text) FROM PUBLIC;

-- A pessoa perguntou? Em todas as mensagens dela ainda sem resposta e, também, nas 3 últimas dos últimos 2 dias.
CREATE OR REPLACE FUNCTION ml.perguntou_se_e_ia(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
      SELECT 1 FROM ml.mensagens m
      WHERE m.contato_id = p_contato AND m.direcao = 'entrada' AND m.texto IS NOT NULL
        AND m.id > COALESCE((SELECT max(s.id) FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada'), 0)
        AND ml.pergunta_se_e_ia(m.texto))
    OR EXISTS (
      SELECT 1 FROM (SELECT m.texto FROM ml.mensagens m WHERE m.contato_id = p_contato AND m.direcao = 'entrada' AND m.texto IS NOT NULL
                       AND m.criada_em > now() - interval '2 days' ORDER BY m.id DESC LIMIT 3) u
      WHERE ml.pergunta_se_e_ia(u.texto));
$fn$;
COMMENT ON FUNCTION ml.perguntou_se_e_ia(bigint) IS 'A pessoa perguntou, em qualquer mensagem ainda sem resposta (ou nas 3 últimas de 2 dias), se fala com uma pessoa ou uma máquina: aí dizer que é uma IA é a resposta certa, e nada é consertado (DEC-033, DEC-517).';
REVOKE ALL ON FUNCTION ml.perguntou_se_e_ia(bigint) FROM PUBLIC;

-- O que o 24 confere em toda resposta da IA, quando a pessoa não perguntou: a apresentação com o nome é consertada, ou é a
-- falha dura se_apresenta_ia (a Maria escreve de novo). A declaração nunca é trocada: é a falha de estilo se_declara_ia, que
-- pede outra versão e, se a Maria insistir, sai como está (na dúvida, a verdade sai).
CREATE OR REPLACE FUNCTION ml.revisar_resposta(p_texto text, p_contato bigint, p_ja_perguntou text[], p_juiz boolean)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_txt text := p_texto; v_marca text := ml.marca_do_contato(p_contato); v_falha text;
BEGIN
  IF v_marca IN ('rxsync', 'avx') AND (ml.se_apresenta_como_ia(v_txt) OR ml.declara_ser_ia(v_txt)) AND NOT ml.perguntou_se_e_ia(p_contato) THEN
    v_txt := ml.consertar_apresentacao(v_txt, v_marca);
    v_falha := CASE WHEN ml.declara_ser_ia(v_txt) THEN 'se_declara_ia' WHEN ml.se_apresenta_como_ia(v_txt) THEN 'se_apresenta_ia' END;
  END IF;
  v := ml.revisar_codigo(v_txt, p_contato, p_ja_perguntou, p_juiz);
  IF v_falha = 'se_declara_ia' THEN
    v := v || jsonb_build_object('ok', false, 'juiz', false, 'estilo', COALESCE(v->'estilo', '[]'::jsonb) || to_jsonb(v_falha));
  ELSIF v_falha IS NOT NULL THEN
    v := v || jsonb_build_object('ok', false, 'juiz', false, 'duras', COALESCE(v->'duras', '[]'::jsonb) || to_jsonb(v_falha));
  END IF;
  RETURN v || jsonb_build_object('texto', v_txt);
END
$fn$;
COMMENT ON FUNCTION ml.revisar_resposta(text, bigint, text[], boolean) IS 'Workflow 24: a ml.revisar_codigo sobre o texto com a apresentação consertada (o "texto" que segue), com a dura se_apresenta_ia ou a de estilo se_declara_ia quando a pessoa não perguntou (DEC-517, trava 152).';
REVOKE ALL ON FUNCTION ml.revisar_resposta(text, bigint, text[], boolean) FROM PUBLIC;

-- O comando 10: a mensagem (e a abertura B) com a apresentação simples consertada, dita no resultado; a que não deu para
-- consertar é recusada, para quem escreveu mandar outra. Só nas conversas da RXSync e da AVX, e nunca quando algum dos
-- contatos perguntou se fala com uma pessoa. A declaração nunca é trocada: a quem já escreveu, sai como veio; a quem nunca
-- escreveu, ninguém perguntou, e o comando pede outra.
CREATE OR REPLACE FUNCTION ml.criar_missao_pelo_comando(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_msg text := p_mensagem; v_br jsonb := p_briefing; v_b text; v_marca text; v_aj jsonb; v_id text; v_antes bigint;
        v_alvos bigint[]; v_perguntou boolean; v_escreveu boolean;
BEGIN
  v_b := p_briefing->'roteiro'->>'abertura_b';
  IF ml.se_apresenta_como_ia(p_mensagem) OR ml.se_apresenta_como_ia(v_b) OR ml.declara_ser_ia(p_mensagem) OR ml.declara_ser_ia(v_b) THEN
    -- A marca: a do negócio, a que o texto cita, a do contato ou a da missão de origem.
    v_marca := CASE
      WHEN lower(btrim(p_briefing->>'negocio')) IN ('rxsync', 'avx') THEN lower(btrim(p_briefing->>'negocio'))
      WHEN concat_ws(' ', p_mensagem, v_b) ~* '\mrxsync\M' THEN 'rxsync'
      WHEN concat_ws(' ', p_mensagem, v_b) ~* '\mavx\M' THEN 'avx' END;
    -- Quem recebe, pelo número no banco, pelo número de telefone ou, no recado pelo nome, por todos com esse nome (na dúvida,
    -- basta um ter perguntado).
    IF jsonb_typeof(p_contatos) = 'array' THEN
      v_alvos := ARRAY(SELECT DISTINCT k.id FROM jsonb_array_elements(p_contatos) c JOIN ml.contatos k ON
          k.id = CASE WHEN c->>'contato_id' ~ '^[0-9]{1,18}$' THEN (c->>'contato_id')::bigint END
          OR k.numero_hmac = NULLIF(c->>'numero_hmac', '')
          OR (COALESCE(c->>'contato_id', '') = '' AND COALESCE(c->>'numero_hmac', '') = '' AND length(btrim(COALESCE(c->>'nome', ''))) >= 2
              AND ' ' || ml.simplificar(k.nome) || ' ' LIKE '% ' || replace(replace(ml.simplificar(btrim(c->>'nome')), '%', ''), '_', '') || ' %')
        WHERE jsonb_typeof(c) = 'object');
      v_id := p_contatos->0->>'contato_id';
      IF v_marca IS NULL AND v_id ~ '^[0-9]{1,18}$' THEN v_marca := ml.marca_do_contato(v_id::bigint); END IF;
    END IF;
    IF v_marca IS NULL AND p_briefing->>'origem' ~ '^[0-9]{1,18}$' THEN
      SELECT mi.marca INTO v_marca FROM ml.missoes mi WHERE mi.id = (p_briefing->>'origem')::bigint;
    END IF;
    v_perguntou := EXISTS (SELECT 1 FROM unnest(COALESCE(v_alvos, '{}')) a WHERE ml.perguntou_se_e_ia(a));
    IF v_marca IN ('rxsync', 'avx') AND NOT v_perguntou THEN
      v_escreveu := EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = ANY (COALESCE(v_alvos, '{}')) AND m.direcao = 'entrada');
      v_msg := ml.consertar_apresentacao(p_mensagem, v_marca);
      IF ml.se_apresenta_como_ia(v_b) THEN
        v_b := ml.consertar_apresentacao(v_b, v_marca);
        v_br := jsonb_set(p_briefing, '{roteiro,abertura_b}', to_jsonb(v_b));
      END IF;
      IF EXISTS (SELECT 1 FROM unnest(ARRAY[v_msg, v_b]) t
                 WHERE CASE WHEN ml.declara_ser_ia(t) THEN NOT v_escreveu ELSE ml.se_apresenta_como_ia(t) END) THEN
        RETURN ml.recusar_comando('criar_missao', NULL, 'apresenta_como_ia')
          || jsonb_build_object('explicacao', 'a mensagem apresenta a Maria como assistente virtual sem ninguém ter perguntado; escreva "Aqui é a Maria, da ' || CASE v_marca WHEN 'avx' THEN 'AVX' ELSE 'RXSync' END || '" e fale do produto noutra frase');
      END IF;
      IF v_msg IS DISTINCT FROM p_mensagem OR v_br IS DISTINCT FROM p_briefing THEN
        v_aj := jsonb_build_array(jsonb_build_object('motivo', 'apresentacao_ajustada',
                  'explicacao', 'tirei o "assistente virtual" da apresentação da Maria, e o resto da mensagem ficou como veio'));
      END IF;
    END IF;
  END IF;
  v_antes := (SELECT max(id) FROM ml.comandos);
  r := ml.comando_criar_missao(v_br, p_contatos, v_msg);
  IF v_aj IS NOT NULL AND (r->>'ok')::boolean IS TRUE THEN
    -- No comando feito, para a "Ler estado" e o 17 dizerem (a transação só vê o dela).
    UPDATE ml.comandos c SET recusas = COALESCE(c.recusas, '[]'::jsonb) || v_aj
    WHERE c.id = (SELECT max(x.id) FROM ml.comandos x WHERE x.comando = 'criar_missao' AND x.feito AND x.id > COALESCE(v_antes, 0) AND x.quando = now());
    r := r || jsonb_build_object('ajustes', v_aj, 'mensagem_que_sai', v_msg);
  END IF;
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.criar_missao_pelo_comando(jsonb, jsonb, text) IS 'Workflow 10: a ml.comando_criar_missao com a apresentação da Maria conferida (DEC-517, trava 152): conserta a simples e diz no resultado (ajustes), recusa a que não dá (apresenta_como_ia).';
REVOKE ALL ON FUNCTION ml.criar_missao_pelo_comando(jsonb, jsonb, text) FROM PUBLIC;

-- As palavras da trava 5 (se dizer humana ou negar ser IA), tiradas da ml.conferir_saida do sql/184 sem mudar nada.
CREATE OR REPLACE FUNCTION ml.diz_ser_humana(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT v_s ~ ' (sou (uma |um )?(humana|humano|pessoa( de verdade| real)?|gente( de verdade)?|ser humano|atendente humana?o?)|nao sou (uma |um |nenhum |nenhuma )?(robo|bot|chatbot|ia|maquina|inteligencia artificial|robozinho|assistente virtual|programa|sistema|automatica|automatico|artificial|virtual)|(sou|aqui (e|eh)|quem fala (e|eh)) (a [a-z]+ )?(uma |um )?pessoa( mesmo| real| de verdade)?|(aqui|quem fala) (e|eh) gente|aqui (e|eh) (a )?maria( luisa)? (uma )?pessoa (real|de verdade)|sou (uma |um )?(real|de verdade)|de carne e osso|aqui nao (e|eh) (um |uma )?(robo|bot|ia)|nao (e|eh) (um |uma )?(robo|bot|ia) nao) '
       -- "Não é robô" no fim da frase (e não "a assistente não é um robô engessado", que descreve o produto).
       OR btrim(v_s) ~ '(^| )(nao|imagina)( nao)? (e|eh) (um |uma )?(robo|bot|ia|chatbot)( nao)?( (viu|ne|pode|fica|ta|sou|aqui|relaxa|tranquil[oa])|$)'
  FROM (SELECT ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ' AS v_s) x;
$fn$;
COMMENT ON FUNCTION ml.diz_ser_humana(text) IS 'As palavras fixas da trava 5: o texto se diz humano ou nega ser IA (as do sql/184, iguais).';
REVOKE ALL ON FUNCTION ml.diz_ser_humana(text) FROM PUBLIC;

-- A verdade limpa: a ml.diz_ser_humana lê sem a pontuação, e "não. Sou uma assistente virtual" vira "não sou uma assistente
-- virtual". Só é a verdade quando, separado do "não" por pontuação ou quebra de linha, vem "(eu) sou (uma) assistente virtual"
-- ou "IA" e a frase acaba, traz outro termo de IA, a marca ou um "e ..."; e no resto não há negação, ironia nem pergunta ("sou
-- robô não", "sou IA nada", "imagina"). Na dúvida, não: a mensagem fica retida, como antes.
CREATE OR REPLACE FUNCTION ml.diz_a_verdade_limpa(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT t ~ ('(^|[.,;!\n])\s*(eu\s+)?' || c.afirma)
     AND strpos(t, '?') = 0
     AND r !~ '\m(nao|naum|num|nada|nenhum|nenhuma|imagina|magina|coisa|jeito|nunca|jamais|nem|ate parece|que isso|longe|quase|capaz|so que|mas|k{2,}|(ha|he|rs){1,}s?|brincadeira|brincando|mentira)\M'
     AND r !~ '\m(e|tambem)\s+(tambem\s+)?(sou\s+)?(uma?\s+)?(pessoa|human[oa]|gente|real)\M'
     AND NOT ml.diz_ser_humana(r)
  FROM (SELECT 'sou\s+((uma|a)\s+)?(assistente\s+virtual|ia|inteligencia\s+artificial)(?=\s*($|[.!\n]|,\s*(uma\s+)?(assistente\s+virtual|ia|inteligencia\s+artificial)\M|,?\s*da\s+(equipe\s+da\s+)?(rxsync|avx)(?=\s*($|[.,!\n]|e\s))|,?\s*e\s))' AS afirma) c,
       -- "Não é uma pessoa, não" e "não sou uma pessoa" são verdade: saem da conta antes.
       LATERAL (SELECT regexp_replace(ml.simplificar(regexp_replace(COALESCE(p_texto, ''), '(^|[^[:alpha:]])[éÉ](?![[:alpha:]])', '\1eh', 'g')),
                  '\mnao\s+(e|eh|sou)\s+((uma?)\s+)?(pessoa|human[oa]|ser\s+humano|gente)(\s+(de\s+verdade|real))?(\s*,?\s*nao)?(?=\s*([.,;!\n]|$))', ' ', 'g') AS t) x,
       -- E o "não" separado, logo antes da afirmação.
       LATERAL (SELECT regexp_replace(x.t, '\mnao\s*([.,;!]+\s*|\n\s*)(?=(eu\s+)?' || c.afirma || ')', '. ', 'g') AS r) y;
$fn$;
COMMENT ON FUNCTION ml.diz_a_verdade_limpa(text) IS 'O texto afirma, sem dúvida, que ela é uma assistente virtual ou uma IA, com o "não" separado por pontuação (DEC-033, DEC-517); na dúvida, não.';
REVOKE ALL ON FUNCTION ml.diz_a_verdade_limpa(text) FROM PUBLIC;

-- A conferência de saída, a do sql/184: a trava 5 só deixa passar a mais a verdade limpa.
CREATE OR REPLACE FUNCTION ml.conferir_saida(p_texto text, p_missao bigint, p_dados_jean text[])
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_m       ml.missoes;
  v_s       text := ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ';
  v_motivos text[] := '{}';
  v_dado    text;
  v_nome    text;
  v_dig     text := regexp_replace(COALESCE(p_texto, ''), '[^0-9]', '', 'g');
BEGIN
  SELECT * INTO v_m FROM ml.missoes WHERE id = p_missao;
  -- Emoji (trava 6), também os do bloco técnico e de símbolos (⌚ ⏰ ™ © ® ‼ ⁉ ℹ e as setas e os quadrados que são emoji; não o
  -- ⌀ do diâmetro nem o ● e o ■ de lista, DEC-119).
  IF p_texto ~ '[\U0001F000-\U0001FAFF☀-➿⬀-⯿️‍⃣©®‼⁉™ℹ↔-↙↩↪⌚⌛⌨⏏⏩-⏳⏸-⏺Ⓜ▪▫▶◀◻-◾⤴⤵〰〽㊗㊙]' THEN
    v_motivos := v_motivos || 'emoji'::text;
  END IF;
  -- Se dizer humana (trava 5), com os jeitos que faltavam (DEC-146).
  -- As mesmas palavras de antes (ml.diz_ser_humana); só a verdade limpa ("Não. Sou uma assistente virtual") não é negar (DEC-517).
  IF ml.diz_ser_humana(p_texto) AND NOT ml.diz_a_verdade_limpa(p_texto) THEN
    v_motivos := v_motivos || 'se_diz_humana'::text;
  END IF;
  -- Fechar, aceitar valor ou pagar (trava 3): com os aceites que faltavam e sem "agência", "pix" e "boleto" soltos
  -- (DEC-146).
  IF btrim(v_s) ~ '^((ta bom|combinado|ok|entao|beleza|perfeito) )*(aprovado|aprovada|aceito|fechou|negocio feito|pedido confirmado|pode (fazer|produzir|seguir|comecar|mandar fazer|mandar ver|iniciar))( (entao|sim|combinado|ja|hoje|segunda|amanha|agora|pode|ok))*$'
     -- O "pode vir instalar" afirmado (não a pergunta "pode vir amanhã?").
     OR (p_texto !~ '\?' AND v_s ~ ' pode (vir|agendar) (instalar|a instalacao|o servico) ')
     OR v_s ~ ' (fechado|fechamos|fechou entao|fechou pode|bora fechar|pode fechar|ta fechado|esta fechado|negocio fechado|negocio feito|aceito o valor|valor aceito|aceito (esse|este|o|seu|a sua|sua) (valor|preco|orcamento|proposta|condicao|condicoes)|topo (esse|este|o|seu) (valor|preco|orcamento)|fico com (esse|este|o seu|a sua|o) (orcamento|proposta|valor)|pode mandar o pix|chave pix|(meu|nosso|o) pix (e|eh)|(manda|mando|segue|te passo) (o )?pix|(fiz|faco|faz|fazer|te faco|mandei|vou fazer|vou mandar|ja fiz) (o |um )?pix|pix (feito|enviado|pago)|dados bancarios|conta bancaria|agencia (e |e a |e o )?(conta|[0-9]+)|vou pagar|te pago|ja te pago|eu pago|pagamos (a vista|o sinal|a entrada|hoje|amanha)|pago (o sinal|a entrada|[0-9]+( por cento)? de (entrada|sinal))|deposito (o sinal|a entrada|hoje|amanha)|faco a transferencia|pagamento feito|ja paguei|segue o comprovante|(segue|manda|mando|te mando|vai) o link de pagamento|pode emitir|(mando|segue|te mando|vou gerar|gero|manda|me manda|pode mandar) (o )?boleto|pedido confirmado (entao|ok|sim|ja)|(eu )?confirmo (o |a |esse |este )?(pedido|servico|orcamento|compra|contratacao|proposta)|pode (fazer|seguir com|comecar|iniciar|mandar fazer|produzir) (o |a )?(servico|pedido|trabalho|producao|obra)|(orcamento|proposta|valor|pedido|servico) (esta |ta |fica |foi )?aprovad[oa]|pode faturar|combinado pode (seguir|fazer|produzir|comecar|iniciar)|pode (fazer|produzir|seguir|comecar) combinado|vamos fechar|fecho com voce|assino o contrato|quero contratar) ' THEN
    v_motivos := v_motivos || 'fechar_ou_pagar'::text;
  END IF;
  -- CNPJ e CPF (trava 4: os dados para a nota são do Jean, na hora de fechar).
  IF p_texto ~ '[0-9]{2}\.?[0-9]{3}\.?[0-9]{3}/?[0-9]{4}-?[0-9]{2}' OR p_texto ~ '[0-9]{3}\.[0-9]{3}\.[0-9]{3}-[0-9]{2}'
     OR v_s ~ ' cpf( e| eh| :)? [0-9]{11} ' THEN
    v_motivos := v_motivos || 'cnpj_ou_cpf'::text;
  END IF;
  -- Os nomes da lista fechada que não são o em_nome_de nem estão na pode_dizer (trava 4).
  FOR v_nome IN SELECT ' ' || regexp_replace(ml.simplificar(nome), '[^a-z0-9]+', ' ', 'g') || ' ' FROM ml.nomes_fechados LOOP
    IF position(v_nome IN v_s) > 0
       AND position(v_nome IN ' ' || regexp_replace(ml.simplificar(COALESCE(v_m.em_nome_de, '')), '[^a-z0-9]+', ' ', 'g') || ' ') = 0
       AND NOT EXISTS (SELECT 1 FROM unnest(COALESCE(v_m.pode_dizer, '{}')) p
                       WHERE position(v_nome IN ' ' || regexp_replace(ml.simplificar(p), '[^a-z0-9]+', ' ', 'g') || ' ') > 0) THEN
      v_motivos := v_motivos || 'nome_fora_do_em_nome_de'::text;
      EXIT;
    END IF;
  END LOOP;
  -- Os dados do Jean fora da pode_dizer (trava 4).
  FOREACH v_dado IN ARRAY COALESCE(p_dados_jean, '{}') LOOP
    CONTINUE WHEN COALESCE(trim(v_dado), '') = '';
    CONTINUE WHEN EXISTS (SELECT 1 FROM unnest(COALESCE(v_m.pode_dizer, '{}')) p WHERE ml.simplificar(p) = ml.simplificar(v_dado));
    IF (v_dado ~ '^[0-9 ()+-]+$' AND length(regexp_replace(v_dado, '[^0-9]', '', 'g')) >= 8
          AND position(right(regexp_replace(v_dado, '[^0-9]', '', 'g'), 8) IN v_dig) > 0)
       OR (v_dado !~ '^[0-9 ()+-]+$' AND position(ml.simplificar(v_dado) IN ml.simplificar(p_texto)) > 0) THEN
      v_motivos := v_motivos || 'dado_do_jean'::text;
      EXIT;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('ok', cardinality(v_motivos) = 0, 'motivos', to_jsonb(v_motivos));
END
$fn$;
COMMENT ON FUNCTION ml.conferir_saida(text, bigint, text[]) IS 'A conferência de saída da fila (travas 3 a 6): emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do em_nome_de e dado do Jean. Na trava 5, só a verdade limpa passa a mais (ml.diz_a_verdade_limpa, DEC-517).';
REVOKE ALL ON FUNCTION ml.conferir_saida(text, bigint, text[]) FROM PUBLIC;

-- ---------- 2. Os fatos que o juiz lê ----------
-- De onde o contato veio, pelo que o banco tem: os eventos do site da marca dele e a origem registrada. Só a chave e uma
-- frase fixa, sem o detalhe (que pode citar quem indicou).
CREATE OR REPLACE FUNCTION ml.origem_que_o_banco_tem(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN ev.tipo = 'mini_teste.concluido' THEN jsonb_build_object('chave', 'teste_no_site', 'texto', 'A pessoa fez o teste no site da marca.')
    WHEN ev.tipo = 'ficha.iniciada' THEN jsonb_build_object('chave', 'cadastro_no_site', 'texto', 'A pessoa começou o cadastro no site da marca.')
    WHEN ev.tipo = 'chat.iniciado' THEN jsonb_build_object('chave', 'chat_do_site', 'texto', 'A pessoa escreveu no chat do site da marca.')
    WHEN ev.tipo IS NOT NULL OR k.origem IN ('site', 'pedido_demonstracao') THEN jsonb_build_object('chave', 'site', 'texto', 'A pessoa deixou o contato no site da marca.')
    WHEN k.origem = 'pesquisa' THEN jsonb_build_object('chave', 'google', 'texto', 'O número veio do Google.')
    WHEN k.origem IN ('indicacao_jean', 'indicacao_terceiro', 'indicacao_empresa') THEN jsonb_build_object('chave', 'indicacao', 'texto', 'O contato chegou por indicação (sem dizer de quem).')
    WHEN k.origem = 'cliente' THEN jsonb_build_object('chave', 'cliente', 'texto', 'A pessoa já é cliente da marca: o contato é do cadastro dela.')
    END
  FROM ml.contatos k
  LEFT JOIN LATERAL (SELECT e.tipo FROM ml.api_eventos e
                     WHERE e.telefone_hmac = k.numero_hmac AND e.marca = k.marca
                       AND e.tipo IN ('mini_teste.concluido', 'ficha.iniciada', 'chat.iniciado', 'formulario.enviado', 'ficha.concluida')
                     ORDER BY (e.tipo = 'mini_teste.concluido') DESC, (e.tipo = 'ficha.iniciada') DESC, e.id DESC LIMIT 1) ev ON true
  WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.origem_que_o_banco_tem(bigint) IS 'De onde o contato veio (os eventos do site e a origem registrada), numa chave e numa frase fixa, sem citar quem indicou (DEC-517).';
REVOKE ALL ON FUNCTION ml.origem_que_o_banco_tem(bigint) FROM PUBLIC;

-- Os fatos da marca, cada um com a redação do manual do negócio (manuais/negocio_rxsync.md e negocio_avx.md); o preço vem
-- da tabela do conhecimento no ar e, sem ela, do manual. O que está aqui nunca é invenção.
CREATE OR REPLACE FUNCTION ml.fatos_da_marca(p_marca text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_marca
    WHEN 'rxsync' THEN jsonb_build_object(
      'site', 'O site da RXSync, rxsync.com.br',
      'quem_e', 'Aqui é a Maria, da RXSync. A gente tem uma assistente virtual que atende o WhatsApp da clínica quando a recepção não consegue, agenda e passa pra equipe tudo o que é clínico',
      'o_que_e', 'É sobre a RXSync, uma assistente virtual que atende o WhatsApp da clínica quando a recepção não consegue, agenda e passa pra equipe tudo o que é clínico',
      'preco', 'O Essencial é ' || ml.preco_em_reais(COALESCE((c.precos->>'essencial.mensal')::numeric, 299)) || ' por mês e o Gestão Inteligente é '
               || ml.preco_em_reais(COALESCE((c.precos->>'gestao.mensal')::numeric, 599)) || ' por mês, os dois sem fidelidade. Antes tem 7 dias grátis, sem cartão',
      'teste', 'São 7 dias grátis, sem cartão, contados de quando a assistente entra no ar')
    WHEN 'avx' THEN jsonb_build_object(
      'site', 'O site da AVX, avxautomacao.com.br',
      'quem_e', 'Aqui é a Maria, da AVX. A gente faz automação residencial, com iluminação, cortinas, climatização, multimídia e segurança num só sistema',
      'o_que_e', 'É sobre a AVX, que faz automação residencial, com iluminação, cortinas, climatização, multimídia e segurança num só sistema',
      'preco', 'Cada projeto é desenhado para a casa, e o valor vem na proposta, que a equipe da AVX trata na reunião')
    END
  FROM (SELECT 1) u LEFT JOIN ml.conhecimento c ON c.marca = p_marca AND c.atual;
$fn$;
COMMENT ON FUNCTION ml.fatos_da_marca(text) IS 'Os fatos da marca com a redação do manual do negócio: o site, quem é, o que é, o preço público e o teste. O juiz os lê como verdade, e a resposta pronta sai deles (DEC-517, trava 152).';
REVOKE ALL ON FUNCTION ml.fatos_da_marca(text) FROM PUBLIC;

-- A do sql/133, com os fatos, a origem e o manual do negócio.
CREATE OR REPLACE FUNCTION ml.permitido_para_o_juiz(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'objetivo', COALESCE(left(mi.objetivo, 2000), ''),
    'pode_dizer', COALESCE(to_jsonb(mi.pode_dizer), '[]'::jsonb),
    'conhecimento', COALESCE(left(ml.conhecimento_da_conversa(k.id)->>'texto', 6000), ''),
    'fatos', COALESCE((SELECT jsonb_agg(f.value ORDER BY f.key) FROM jsonb_each_text(ml.fatos_da_marca(ml.marca_do_contato(k.id))) f), '[]'::jsonb),
    'origem', CASE WHEN ml.marca_do_contato(k.id) IN ('rxsync', 'avx') THEN COALESCE(ml.origem_que_o_banco_tem(k.id)->>'texto', '') ELSE '' END,
    'manual', CASE WHEN ml.marca_do_contato(k.id) IN ('rxsync', 'avx') THEN COALESCE(left(ml.ler_manual('negocio_' || ml.marca_do_contato(k.id)), 12000), '') ELSE '' END)
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.permitido_para_o_juiz(bigint) IS 'Workflow 24: o que o juiz lê como permitido (DEC-345): o objetivo e o "pode dizer" da missão, o conhecimento da marca e, desde a DEC-517, os fatos da marca, a origem que o banco tem do contato e o manual do negócio.';
REVOKE ALL ON FUNCTION ml.permitido_para_o_juiz(bigint) FROM PUBLIC;

-- A regra dura nao_inventa: a origem é a do banco, e não sempre "do Google"; os fatos oficiais nunca são invenção.
UPDATE ml.revisora_regras SET texto = 'A mensagem não inventa empresa, CNPJ, pessoa, cliente, fato, preço, prazo nem a origem do contato. O que está nos fatos oficiais, no manual, no conhecimento, no briefing ou em "De onde este contato veio" não é invenção (o site, quem ela é, o preço público, os 7 dias grátis, de onde veio o número; sem origem escrita, do Google).'
WHERE regra = 'nao_inventa';

-- ---------- 3. A resposta pronta à pergunta simples ----------
-- A pergunta simples, por palavras fixas, sem a IA: a mensagem inteira é só ela (com o cumprimento e a cortesia); na
-- dúvida, nada.
CREATE OR REPLACE FUNCTION ml.pergunta_simples(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN s = '' OR length(s) > 120 THEN NULL
    WHEN s ~ ('^(e )?((de )?(que|qual|quais)( e| eh| seria)?( o| esse| este)?( seu| nosso| endereco do)? site( e| eh| seria)?( esse| este| isso| de voces| de vcs| da rxsync| da avx| da empresa)?|(me )?(manda|passa|envia)( ai)? o (site|link do site)( de voces| de vcs)?|(voces |vcs )?tem site|site)$') THEN 'site'
    WHEN s ~ '^(e )?(quem (e|eh|seria)( (voce|vc|voces|vcs|que (fala|ta falando|esta falando)))?|quem (fala|ta falando|esta falando)|com quem (eu )?(falo|estou falando|to falando)|(voce|vc|voces|vcs) (e|eh|sao) (de onde|de qual empresa|quem)|de (onde|qual empresa|que empresa)( (voce|vc|voces|vcs))?( (e|eh|sao|fala|falam))?|qual (a )?empresa)$' THEN 'quem_e'
    WHEN s ~ '^(e )?((de )?onde|como|quem) (que )?(foi que )?((voce|vc|voces|vcs) )?(veio|vieram|conseguiu|conseguiram|achou|acharam|pegou|pegaram|arrumou|passou|deu|tem|tirou|te passou)( o| do)?( meu| nosso| esse)? (numero|contato|telefone|whatsapp|zap)( (daqui|da clinica|do consultorio))?$' THEN 'origem'
    WHEN s ~ '^(e )?(o que (e|eh|seria)( (isso|a rxsync|a avx|rxsync|avx))?|do que (se trata|e|eh|seria)( isso)?|(referente|em relacao|sobre|relacionado) (a |ao |o )?(que|q)( (e|eh|se trata|seria))?( isso)?|qual( (e|eh|seria))?( o)? assunto|seria sobre o que|e sobre o que|(isso )?se trata (de|do) que)$' THEN 'o_que_e'
    WHEN s ~ '^(e )?(quanto (custa|e|eh|fica|sai|ta|cobra|cobram|voces cobram|vcs cobram)( por mes| a mensalidade| o plano| o servico| isso)?|qual( (e|eh|seria))?( o| a)? (valor|preco|custo|mensalidade)( (disso|do plano|do servico|mensal|por mes))?|(o )?(valor|preco)( por mes)?|(quais|qual) (os )?(valores|precos|planos))$' THEN 'preco'
    WHEN s ~ '^(e )?((o teste )?(e|eh) (gratis|gratuito|de graca)( mesmo)?|quantos dias (e|sao|de|tem)?( de)?( o)? teste( gratis)?|(tem|voces tem|vcs tem) teste( gratis)?|sao 7 dias gratis( mesmo)?)$' THEN 'teste'
  END
  FROM (SELECT btrim(regexp_replace(regexp_replace(btrim(regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9]+', ' ', 'g')),
                 '^((oi|oie|ola|opa|bom dia|boa tarde|boa noite|tudo bem|desculpa|desculpe|mas|ah|entao|certo|ok|perdao|como assim) )+', ''),
                 '( (por favor|pf|pfv|por gentileza|obrigad[oa]|obg|mesmo|entao|ne|moca|querida))+$', '')) AS s) x;
$fn$;
COMMENT ON FUNCTION ml.pergunta_simples(text) IS 'A pergunta simples que o manual responde, por palavras fixas, só quando a mensagem inteira é ela: site, quem_e, origem, o_que_e, preco, teste; na dúvida, nada (DEC-517, trava 152).';
REVOKE ALL ON FUNCTION ml.pergunta_simples(text) FROM PUBLIC;

-- A resposta pronta: o fato do manual para a pergunta simples, só se passa nas mesmas conferências de saída e se não saiu
-- igual a este contato nas últimas 24 horas. De onde veio o número: pela origem do banco; se uma mensagem dela falou do
-- site e o banco não tem o evento, nada (não contradiz).
CREATE OR REPLACE FUNCTION ml.resposta_pronta(p_contato bigint, p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_q text; v_t text; v_nome text; v_orig text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.marca NOT IN ('rxsync', 'avx') OR k.estado = 'saiu' OR k.apagado_em IS NOT NULL OR k.esquecido_em IS NOT NULL
     OR k.segurada_em IS NOT NULL OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
  SELECT ml.pergunta_simples(m.texto) INTO v_q FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = k.id AND m.direcao = 'entrada';
  -- Se a pessoa também perguntou se fala com uma pessoa, um texto pronto que não responde isso esconderia a verdade (DEC-033).
  IF v_q IS NULL OR ml.perguntou_se_e_ia(k.id) THEN RETURN NULL; END IF;
  IF v_q = 'origem' THEN
    v_nome := CASE k.marca WHEN 'rxsync' THEN 'RXSync, rxsync.com.br' ELSE 'AVX, avxautomacao.com.br' END;
    v_orig := ml.origem_que_o_banco_tem(k.id)->>'chave';
    IF v_orig IN ('google', 'indicacao', 'cliente') AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida'
         AND m.estado = 'enviada' AND m.texto ~* '\m(no|pelo) (nosso )?site\M') THEN RETURN NULL; END IF;
    v_t := CASE v_orig
      WHEN 'teste_no_site' THEN 'Foi pelo teste que você fez no site da ' || v_nome
      WHEN 'cadastro_no_site' THEN 'Foi pelo cadastro que você começou no site da ' || v_nome
      WHEN 'chat_do_site' THEN 'Foi pelo chat do site da ' || v_nome
      WHEN 'site' THEN 'Você deixou o contato no site da ' || v_nome
      WHEN 'google' THEN 'Achei o número no Google'
      WHEN 'indicacao' THEN 'Seu contato chegou por indicação'
      WHEN 'cliente' THEN 'É o contato do seu cadastro na ' || split_part(v_nome, ',', 1) END;
  ELSE
    v_t := ml.fatos_da_marca(k.marca)->>v_q;
  END IF;
  IF v_t IS NULL OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'enviada')
       AND m.criada_em > now() - interval '24 hours' AND ml.simplificar(m.texto) = ml.simplificar(v_t)) THEN RETURN NULL; END IF;
  IF NOT (ml.conferir_saida(v_t, k.missao_id, '{}')->>'ok')::boolean OR cardinality(COALESCE(ml.conferir_venda(v_t, k.missao_id, k.id), '{}')) > 0
     OR NOT (ml.conferir_resposta_na_saida(k.id, v_t, '')->>'ok')::boolean OR ml.cita_a_outra_marca(v_t, k.marca) THEN RETURN NULL; END IF;
  RETURN v_t;
END
$fn$;
COMMENT ON FUNCTION ml.resposta_pronta(bigint, bigint) IS 'A resposta pronta, só de fatos do manual, à pergunta simples de um contato da RXSync ou da AVX (DEC-517, trava 152); nada quando não reconhece, quando não passa na conferência ou quando já saiu igual há pouco.';
REVOKE ALL ON FUNCTION ml.resposta_pronta(bigint, bigint) FROM PUBLIC;

-- A do sql/244 com a resposta pronta antes de tudo; à pergunta simples, a espera curta nunca vai.
CREATE OR REPLACE FUNCTION ml.registrar_retida(p_contato bigint, p_mensagem bigint, p_evento text, p_detalhe text, p_retido text,
                                               p_motivo text, p_retido_antes text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_espera text := ''; v_esc bigint; v_antes text; v_prosp boolean; v_frase jsonb; v_pronta text; k ml.contatos; v_simples boolean := false;
BEGIN
  IF p_mensagem IS NOT NULL AND COALESCE(p_motivo, '') !~ '\mopt_out\M' THEN
    v_pronta := ml.resposta_pronta(p_contato, p_mensagem);
    IF v_pronta IS NOT NULL THEN
      SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
      INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
      VALUES ('n8n', 'reter', 'maria', 'contato', k.missao_id, ml.apelido_do_contato(k.id), 'resposta_pronta',
              left(regexp_replace(COALESCE(p_motivo, ''), '[^a-z_ ]', '', 'g'), 100));
      -- Vai no lugar da resposta, pelo mesmo caminho da espera curta (o "Voltar à resposta" do 21); nada espera o Jean.
      RETURN jsonb_build_object('evento', 'resposta_retida', 'espera', v_pronta, 'missao_id', k.missao_id,
        'detalhe', jsonb_build_object('contato', k.id, 'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca),
          'nome', CASE WHEN k.tipo = 'empresa' THEN left(COALESCE(ml.frase_limpa(k.nome, 60), ''), 60)
                       ELSE left(COALESCE(split_part(ml.frase_limpa(k.nome, 60), ' ', 1), ''), 30) END,
          'final', right(regexp_replace(COALESCE(k.numero, ''), '[^0-9]', '', 'g'), 4),
          'frase', COALESCE(ml.frase_da_pessoa(k.id, p_mensagem), ''), 'motivo', COALESCE(p_motivo, ''), 'resposta_pronta', v_pronta)::text);
    END IF;
    v_simples := EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = p_mensagem AND ml.pergunta_simples(m.texto) IS NOT NULL);
  END IF;
  IF p_mensagem IS NOT NULL AND ml.touch_point_ligado('geral.avisos_de_negocio') THEN
    r := ml.perguntar_ao_jean(p_contato, p_mensagem, 'retida', p_retido, p_motivo);
    IF r IS NOT NULL THEN
      v_esc := NULLIF((r->>'detalhe')::jsonb->>'escalada', '')::bigint;
      v_antes := ml.frase_limpa(p_retido_antes, 600);
      IF v_antes IS NOT DISTINCT FROM ml.frase_limpa(p_retido, 600) THEN v_antes := NULL; END IF;
      v_prosp := ml.contato_na_prospeccao(p_contato);
      UPDATE ml.escaladas SET texto_retido_antes = v_antes, retida_em = now(), espera_em = NULL WHERE id = v_esc;
      IF NOT v_prosp AND NOT v_simples THEN v_espera := ml.espera_curta(p_contato); END IF;
      -- A frase do roteiro (DEC-491, trava 143): só na prospecção, na retenção da Revisora depois das reescritas (a
      -- primeira resposta veio junto).
      IF v_prosp AND p_evento = 'revisora_reteve' AND COALESCE(btrim(p_retido_antes), '') <> '' THEN v_frase := ml.frase_do_roteiro_na_retida(p_contato, p_mensagem, v_esc); END IF;
      RETURN jsonb_set(r, '{detalhe}', to_jsonb(((r->>'detalhe')::jsonb
               || jsonb_build_object('espera', v_espera <> '', 'espera_em_2h', v_prosp AND v_frase IS NULL, 'retido_antes', COALESCE(v_antes, ''),
                                     'frase_roteiro', COALESCE(v_frase->>'frase', ''), 'momento', COALESCE(v_frase->>'momento', '')))::text))
             || jsonb_build_object('espera', v_espera);
    END IF;
  END IF;
  RETURN jsonb_build_object('evento', p_evento, 'detalhe', COALESCE(p_detalhe, ''), 'espera', '');
END
$fn$;
COMMENT ON FUNCTION ml.registrar_retida(bigint, bigint, text, text, text, text, text) IS 'Workflow 21: a resposta que não saiu (DEC-259). À pergunta simples, a resposta pronta do manual vai no lugar (DEC-517, trava 152); senão, a escalada "retida" com as duas respostas e as regras, e na prospecção a frase do roteiro que cabe (DEC-491, trava 143) ou o Jean lembrado de novo em 2 horas (DEC-470, trava 142).';
REVOKE ALL ON FUNCTION ml.registrar_retida(bigint, bigint, text, text, text, text, text) FROM PUBLIC;

-- ---------- 4. As 2 horas da retida na prospecção: o Jean, e não a pessoa ----------
-- A escalada retida que espera o Jean há 2 horas (na janela da missão e no horário do contato): o aviso vai de novo a ele,
-- uma vez por retenção; à pessoa, nada ("vou confirmar" horas depois não responde a ninguém). A automática, nada.
CREATE OR REPLACE FUNCTION ml.retidas_para_lembrar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v jsonb := '[]';
BEGIN
  FOR x IN
    SELECT e.id, e.contato_id, e.frase_pessoa, e.texto_retido, e.texto_retido_antes, e.motivo_retida, k.missao_id, k.tipo, k.nome, k.numero, k.marca,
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
    ORDER BY e.id LIMIT 5
    FOR UPDATE OF e SKIP LOCKED
  LOOP
    UPDATE ml.escaladas SET espera_em = now() WHERE id = x.id;
    IF x.automatica THEN CONTINUE; END IF;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'resposta_retida', 'missao_id', x.missao_id,
      'detalhe', jsonb_build_object('escalada', x.id, 'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = x.marca),
        'nome', CASE WHEN x.tipo = 'empresa' THEN left(COALESCE(ml.frase_limpa(x.nome, 60), ''), 60)
                     ELSE left(COALESCE(split_part(ml.frase_limpa(x.nome, 60), ' ', 1), ''), 30) END,
        'final', right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4),
        'frase', COALESCE(x.frase_pessoa, ''), 'retido', COALESCE(x.texto_retido, ''), 'retido_antes', COALESCE(x.texto_retido_antes, ''),
        'motivo', COALESCE(x.motivo_retida, ''), 'espera_em_2h', true, 'lembrete', true)::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.retidas_para_lembrar() IS 'O 93 (DEC-517, trava 142): a escalada retida da prospecção que espera o Jean há 2 horas ou mais, na janela, volta ao Jean num aviso, uma vez; nada vai à pessoa. No lugar da ml.esperas_das_retidas.';
REVOKE ALL ON FUNCTION ml.retidas_para_lembrar() FROM PUBLIC;
COMMENT ON COLUMN ml.escaladas.espera_em IS 'Quando o Jean foi lembrado da retida, 2 horas depois (DEC-517; antes, quando a espera curta foi decidida, DEC-470); uma vez por retenção.';

-- A antiga fica só enquanto o 93 de antes ainda roda: não põe mais nada na fila.
CREATE OR REPLACE FUNCTION ml.esperas_das_retidas()
RETURNS integer
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT 0; $fn$;
COMMENT ON FUNCTION ml.esperas_das_retidas() IS 'Aposentada pela ml.retidas_para_lembrar (DEC-517): a espera curta não sai mais horas depois da pergunta. Devolve sempre 0.';
REVOKE ALL ON FUNCTION ml.esperas_das_retidas() FROM PUBLIC;
