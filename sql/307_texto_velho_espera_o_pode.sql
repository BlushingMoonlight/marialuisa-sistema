-- 307_texto_velho_espera_o_pode.sql — A abertura, a rodada e o retorno escritos há mais de 24 horas não saem sozinhos quando a missão volta
-- de uma pausa: esperam o "pode" do Jean, num aviso só, e saem com a data de hoje, um a cada 10 minutos (DEC-560; travas 30 e 159).
-- Quem usa: o gatilho da retomada em ml.missoes, o 11 (ml.aprovar_lote), o 12 (ml.soltar_conversas), o 22 (ml.perguntas_para_avisar) e o 61
--   (ml.retornos_a_fazer).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Não muda dado nenhum ao ser aplicado, e não solta nada: só segura.
-- O que é:
--   1. Na volta (a missão retomada, a cerca que volta a trabalhar, a conversa solta), o que tem mais de 24 horas passa a um lote novo, sem
--      aprovação. O lote sem aprovação já não sai (trava 7).
--   2. O aviso junta os lotes de todas as missões que voltaram em até 10 minutos e pede um "pode" só.
--   3. Com o "pode", um texto por vez, a cada 10 minutos e até 15 por dia, somando todas as missões, na janela e no ritmo de sempre. A data é
--      acertada na hora de sair (ml.texto_na_data); a que não dá para acertar fica retida. O retorno é escrito de novo pelo 61.
--   4. A pergunta que a pausa pegou no meio antes da DEC-551 e a que já esperava o Jean entram no aviso das perguntas (DEC-557).
-- Funções recriadas a partir da última versão: aprovar_lote (043), retornos_a_fazer (279), soltar_conversas (298) e guardar_para_o_jean,
--   perguntas_para_avisar e velhas_na_retomada (304) e lote_do_dia (194).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O lote dos textos velhos ----------
ALTER TABLE ml.lotes ADD COLUMN IF NOT EXISTS velho_em timestamptz;
ALTER TABLE ml.lotes ADD COLUMN IF NOT EXISTS velho_grupo bigint;
COMMENT ON COLUMN ml.lotes.velho_em IS 'O lote dos textos de mais de 24 horas que uma pausa deixou para trás: quando foram segurados (DEC-560). Vazio nos outros.';
COMMENT ON COLUMN ml.lotes.velho_grupo IS 'O número do lote que o aviso ao Jean disse, o mesmo em todos os lotes daquele aviso (DEC-560).';
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS texto_do_dia date;
COMMENT ON COLUMN ml.mensagens.texto_do_dia IS 'O dia para o qual a data do texto foi acertada, no texto velho que o Jean liberou (DEC-560).';

CREATE OR REPLACE FUNCTION ml.dia_de_falar(p_dia date)
RETURNS date
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT d::date FROM generate_series(p_dia, p_dia + 15, interval '1 day') d
  WHERE extract(isodow FROM d) < 6 AND NOT ml.feriado_nacional(d::date) AND NOT ml.dia_sem_iniciativa(d::date) ORDER BY d LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.dia_de_falar(date) IS 'O dia, ou o próximo que não é fim de semana, feriado nem dia sem iniciativa (DEC-560).';
REVOKE ALL ON FUNCTION ml.dia_de_falar(date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.texto_na_data(p_texto text, p_escrito date, p_hoje date)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text := p_texto; r text; v_conv text[]; v_pos integer; v_antes text; v_depois text; v_frase text; e text; v_f text; v_x text[];
  v_d date; v_novo date; v_dist integer; v_data text; v_sem text;
  c_nomes CONSTANT text[] := ARRAY['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];
  c_meses CONSTANT text[] := ARRAY['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
  c_mes CONSTANT text := '(?:janeiro|fevereiro|mar[çc]o|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)';
  c_sem CONSTANT text := '(?:segunda|ter[çc]a|quarta|quinta|sexta|s[áa]bado|domingo)(?:(?:-| )feira)?';
  c_amanha CONSTANT text := '(?:depois de )?amanh[ãa]';
  c_quando CONSTANT text := '(?:hoje|' || c_amanha || '|' || c_sem || ')';
  c_data CONSTANT text := '(?:(?:dia )?[0-9]{1,2}/[0-9]{1,2}|dia [0-9]{1,2}(?![0-9/]))';
  c_hora CONSTANT text := '(\m[0-9]{1,2} ?(h|hs|hrs|horas?)([0-9]{2})?\M|\m[0-9]{1,2}:[0-9]{2}\M|\mmeio[- ]dia\M)';
  -- O convite para falar, a única frase em que a data muda: quem convida, o que propõe (falar, conversar, ligar, marcar, passar) e, logo em
  -- seguida, o dia. A lista é fechada de propósito.
  c_convite CONSTANT text := '((?:^|[.!?,\n])\s*(?:e |ent[ãa]o |ser[áa] que )?(?:a gente )?(?:'
    || '(?:podemos|poder[íi]amos|posso|poderia|pode|podem|vamos|d[áa] (?:para|pra)(?: a gente)?|conseguimos|consegue|conseguem|quer|querem|topa|topam|bora|queria|gostaria de) (?:te |lhe )?(?:falar|conversar|ligar|marcar|agendar|bater um papo)'
    || '|(?:posso|podemos) passar(?: a[íi])?|se fala|falamos|conversamos|marcamos|(?:eu )?te (?:ligo|chamo)|que tal(?: falar| conversar)?|pode ser)'
    || '(?: com voc[êe]s?| contigo| um papo| uma conversa| uma liga[çc][ãa]o| uma reuni[ãa]o| rapidinho| de novo| por telefone| por aqui| por v[íi]deo| para| pra| na| no| em|,)* )'
    || '(' || c_quando || '(?:,? (?:no |em )?' || c_data || ')?|(?:no )?' || c_data || '(?:,? (?:na |no )?' || c_quando || ')?)(?![0-9/]|\w)';
  -- O que diz que a frase é um fato, um prazo ou uma oferta: aí a data nunca muda.
  c_fato CONSTANT text := '(\m(prazos?|venc|termin|acab|encerr|[úu]ltim|promo|descontos?|ofertas?|condi[çc]|eventos?|cursos?|palestra|feiras?\M|feriad|f[ée]rias|recesso|reajust|entreg|lan[çc]|estrei|inaugur|come[çc]|abre|abri|fech|sobe|subi|muda|vale|v[áa]lid|a partir|desde|antes|faltam?|restam?|garant|anivers|congress|semin[áa]rio|workshop|mutir|t[ée]cnic)|\m(at[ée]|somente|apenas|lives?|s[óo](?! (?:para|pra) (?:o|a|os|as|isso|responder|atender)\M))\M)';
  -- O que pode vir na mesma frase depois do dia do convite; qualquer outra coisa pode ser um fato colado na data ("que é aniversário", "no congresso").
  c_segue CONSTANT text := '^(,? (por (uns |cerca de )?[0-9]{1,2} ?min(utos?|utinhos)?|por telefone|por v[íi]deo|por aqui|por liga[çc][ãa]o|rapidinho|com calma|com voc[êe]s?|de manh[ãa]|pela manh[ãa]|[àa] tarde|de tarde|sobre [^,;:.!?\n]+|(para|pra) (eu )?(te |lhe )?(mostrar|explicar|contar|entender|apresentar) [^,;:.!?\n]+|tudo bem|pode ser))*\s*([.!?\n]|$)';
  -- O que prende o convite àquele dia: o que já estava combinado, ou a frase que explica a data ("É quando o técnico está na cidade").
  c_preso CONSTANT text := '(\mcombin(ad[oa]s?|amos|ei)\M|\mprometi|\macordad[oa]|\mconfirm(ando|ad[oa]s?)\M|\m(como|conforme|j[áa]) (eu |a gente )?(te |lhe )?(fal|marc|agend|diss|avis)|\m([ée]|ser[áa]|foi) (quando|o dia|a data)\M|\m(n?ess[ea]|n?est[ea]|mesm[oa]) (dia|data)\M)';
BEGIN
  IF t IS NULL OR p_escrito IS NULL OR p_hoje IS NULL THEN RETURN NULL; END IF;
  IF p_escrito = p_hoje THEN RETURN t; END IF;
  -- 1. Os formatos que ela não lê com segurança ficam retidos: o "dia 1º", os dias em lista ou intervalo, o "do dia 20", a data com ponto ou
  --    hífen, o número solto depois do dia da semana, as festas e o que se conta a partir de hoje.
  IF t ~* '(\mdias [0-9]|\mdia ([0-9]{1,2} ?[ºª°]|1o\M|primeiro)|\m(do|desde o?|desde|[úu]ltimo) dia [0-9]|\m[0-9]{1,2} ?(,|-|e|ou|a|at[ée]) ?(o )?(dia )?[0-9]{1,2}/[0-9]|\mdia [0-9]{1,2} ?(,|-|e|ou|a|at[ée]) ?(o )?(dia )?[0-9]|\m[0-9]{1,2}[.-](0[1-9]|1[0-2])\M|\mdia [0-9]{1,2}[.-][0-9]|\m(segunda|ter[çc]a|quarta|quinta|sexta|s[áa]bado|domingo|amanh[ãa]|hoje)((?:-| )feira)?,? ?\(?[0-9]{1,2}\M(?! ?(/|h|:))|\mfestas\M|\mfestivo|\montem\M|\manteontem\M|\msemana (passada|que vem)|\m(n?est[ae]|n?ess[ae]|pr[óo]xim[ao]|[úu]ltim[ao]) (semana|fim de semana|final de semana|noite|tarde|manh[ãa])\M|\m(pr[óo]ximos|[úu]ltimos) dias\M|\mdaqui a\M|\m(faltam?|restam?) [0-9])' THEN RETURN NULL; END IF;
  -- 2. O convite, se houver, sai de lado: o resto do texto não pode ter nada que o tempo tenha deixado errado.
  v_conv := regexp_match(t, c_convite, 'i');
  IF v_conv IS NULL THEN r := t;
  ELSE
    v_pos := strpos(t, v_conv[1] || v_conv[2]); v_antes := left(t, v_pos - 1); v_depois := substr(t, v_pos + length(v_conv[1] || v_conv[2])); e := v_conv[2];
    r := v_antes || ' - ' || v_depois;
  END IF;
  r := regexp_replace(r, '(\m24/7\M|\mhoje em dia\M|\mde segunda a (sexta|s[áa]bado|domingo)(-feira)?\M)', '', 'gi');
  IF r ~* ('\m(' || c_amanha || '|' || c_sem || ')\M') THEN RETURN NULL; END IF;
  -- O "hoje" só passa na pergunta de como a pessoa faz ("quem responde as mensagens hoje?", "vocês usam algum sistema hoje?").
  FOR v_x IN SELECT regexp_matches(r, '([^.!?\n]*[.!?\n]*)', 'g') LOOP
    IF v_x[1] ~* '\mhoje\M' AND (v_x[1] !~ '\?' OR v_x[1] ~* c_fato OR (v_x[1] !~* '\m(quem|como|quant[oa]s?|onde|qual|quais|o que)\M[^,;:]*\mhoje\M'
         AND (v_x[1] !~* '\m(voc[êe]s|vcs)\M' OR v_x[1] ~* c_hora OR v_x[1] ~* '\m(com|para|pra) (voc[êe]s|vcs)\M|\m(vi|vimos)\M|(aram|eram|iram)\M'))) THEN RETURN NULL; END IF;
  END LOOP;
  -- As festas, o mês e o ano valem enquanto não passaram.
  IF r ~* '\m(o|do|no|ao|feliz|pr[ée])[ -]natal\M' AND p_hoje > make_date(extract(year FROM p_escrito)::int, 12, 24) THEN RETURN NULL; END IF;
  IF r ~* '(\mano novo\M|\mr[ée]veillon\M|\m(fim|final) d[eo] ano\M|\m(este|esse|neste|nesse|pr[óo]ximo) ano\M|\mano (que vem|passado)\M|\mrecesso\M)' AND extract(year FROM p_hoje) <> extract(year FROM p_escrito) THEN RETURN NULL; END IF;
  IF (r ~* '(\m(fim|final) d[eo] m[êe]s\M|\m(este|esse|neste|nesse|pr[óo]ximo) m[êe]s\M|\mm[êe]s (que vem|passado)\M)' OR regexp_replace(r, '\m[0-9]{1,2}(º|o)? de ' || c_mes, '', 'gi') ~* ('\m' || c_mes || '\M'))
     AND date_trunc('month', p_hoje) <> date_trunc('month', p_escrito) THEN RETURN NULL; END IF;
  -- A data escrita fora do convite: a que ainda não chegou fica como está, e a que passou retém o texto.
  FOR v_x IN SELECT regexp_matches(r, '\m([0-9]{1,2})/([0-9]{1,2})(?:/([0-9]{4}|[0-9]{2}))?\M|\m([0-9]{1,2}) de (jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)[a-zç]*\M|\mdia ([0-9]{1,2})\M(?! de |/)', 'gi') LOOP
    BEGIN
      IF v_x[6] IS NOT NULL THEN
        SELECT d::date INTO v_d FROM generate_series(p_escrito, p_escrito + 30, interval '1 day') d WHERE extract(day FROM d) = v_x[6]::int ORDER BY d LIMIT 1;
      ELSE
        v_d := make_date(CASE WHEN v_x[3] IS NULL THEN extract(year FROM p_escrito)::int WHEN length(v_x[3]) = 2 THEN 2000 + v_x[3]::int ELSE v_x[3]::int END,
                         COALESCE(v_x[2]::int, array_position(c_meses, lower(v_x[5]))), COALESCE(v_x[1], v_x[4])::int);
        IF v_x[3] IS NULL AND v_d < p_escrito - 180 THEN v_d := (v_d + interval '1 year')::date; END IF;
      END IF;
    EXCEPTION WHEN others THEN RETURN NULL; END;
    IF v_d IS NULL OR v_d < p_hoje THEN RETURN NULL; END IF;
  END LOOP;
  IF v_conv IS NULL THEN RETURN t; END IF;
  -- 3. O convite. Na mesma frase, nada de fato, prazo ou hora marcada; e é uma pergunta ("pode marcar dia 22/12" é um aviso), menos o "te ligo".
  v_frase := (regexp_match(v_antes || v_conv[1], '([^!?\n]*)$'))[1] || ' ' || (regexp_match(v_depois, '^([^!?\n]*)'))[1];
  IF v_frase ~* c_fato OR v_frase ~* c_hora OR v_depois !~* c_segue OR t ~* c_preso THEN RETURN NULL; END IF;
  -- A frase seguinte que começa explicando o dia ("É quando…", "Vou estar aí") também o prende, menos o "é rapidinho".
  IF regexp_replace(v_depois, '^[^.!?\n]*[.!?\s]+', '') ~* '^([ée]|ser[áa]|vai ser|quando|pois|porque|que|a[íi]|aproveit\w*|estarei|vou estar|estaremos|vamos estar)\M(?! (r[áa]pid|rapidinh|coisa de))' THEN RETURN NULL; END IF;
  IF v_conv[1] !~* '\mte (ligo|chamo)\M' AND v_depois !~ '^([^.!?\n]|\.[0-9])*\?' THEN RETURN NULL; END IF;
  v_data := (regexp_match(e, '([0-9]{1,2}/[0-9]{1,2}|dia [0-9]{1,2}(?![0-9/]))', 'i'))[1];
  v_sem := (regexp_match(e, '(' || c_sem || ')', 'i'))[1];
  v_dist := CASE WHEN e ~* '\mhoje\M' THEN 0 WHEN e ~* 'depois de amanh' THEN 2 WHEN e ~* 'amanh' THEN 1 END;
  IF v_data IS NULL THEN
    -- "Hoje" e "na quinta" continuam sendo um convite; o "amanhã" que cairia num dia sem trabalho vira o nome do dia.
    IF COALESCE(v_dist, 0) = 0 THEN RETURN t; END IF;
    v_novo := ml.dia_de_falar(p_hoje + v_dist);
    IF v_novo = p_hoje + v_dist THEN RETURN t; END IF;
    RETURN v_antes || v_conv[1] || c_nomes[extract(isodow FROM v_novo)::int] || v_depois;
  END IF;
  -- A distância da data ao dia em que o texto foi escrito é a mesma a partir de hoje.
  BEGIN
    IF v_data ~ '/' THEN
      v_d := make_date(extract(year FROM p_escrito)::int, split_part(v_data, '/', 2)::int, regexp_replace(split_part(v_data, '/', 1), '[^0-9]', '', 'g')::int);
      IF v_d < p_escrito - 180 THEN v_d := (v_d + interval '1 year')::date; END IF;
    ELSE
      SELECT d::date INTO v_d FROM generate_series(p_escrito, p_escrito + 30, interval '1 day') d WHERE extract(day FROM d) = regexp_replace(v_data, '[^0-9]', '', 'g')::int ORDER BY d LIMIT 1;
    END IF;
  EXCEPTION WHEN others THEN RETURN NULL; END;
  IF v_d IS NULL OR v_d < p_escrito OR v_d > p_escrito + 30 OR (v_dist IS NOT NULL AND v_dist <> v_d - p_escrito)
     OR (v_sem IS NOT NULL AND translate(lower(regexp_replace(v_sem, '(-| )feira', '', 'i')), 'cá', 'ça') <> translate(c_nomes[extract(isodow FROM v_d)::int], 'cá', 'ça')) THEN RETURN NULL; END IF;
  IF v_d >= p_hoje AND v_dist IS NULL THEN RETURN t; END IF;
  -- Outro número na frase que pode ser um dia: na dúvida, retido.
  IF regexp_replace(v_frase, '\m[0-9]{1,2} ?(min|minutos?|segundos?|anos?|%|vezes|x\M)', '', 'gi') ~ '(^|[^0-9.,])(0?[1-9]|[12][0-9]|3[01])($|[^0-9.,%])' THEN RETURN NULL; END IF;
  v_novo := ml.dia_de_falar(p_hoje + (v_d - p_escrito));
  v_f := replace(e, v_data, CASE WHEN v_data ~ '/' THEN to_char(v_novo, 'DD/MM') ELSE left(v_data, 4) || extract(day FROM v_novo)::int END);
  IF v_sem IS NOT NULL THEN
    v_f := replace(v_f, v_sem, c_nomes[extract(isodow FROM v_novo)::int] || CASE WHEN extract(isodow FROM v_novo) < 6 THEN COALESCE((regexp_match(v_sem, '((?:-| )feira)', 'i'))[1], '') ELSE '' END);
  ELSIF v_dist IS NOT NULL THEN
    v_f := regexp_replace(v_f, '(hoje|' || c_amanha || ')', CASE v_novo - p_hoje WHEN 0 THEN 'hoje' WHEN 1 THEN 'amanhã' WHEN 2 THEN 'depois de amanhã' ELSE c_nomes[extract(isodow FROM v_novo)::int] END, 'i');
  END IF;
  RETURN v_antes || v_conv[1] || v_f || v_depois;
END
$fn$;
COMMENT ON FUNCTION ml.texto_na_data(text, date, date) IS 'O texto escrito noutro dia: a data muda só no convite para falar ("podemos falar amanhã, dia 22/12?"); a data de um fato ou de um prazo nunca muda, fica como está enquanto não chegou e devolve vazio (retido) se passou ou na dúvida (DEC-560).';
REVOKE ALL ON FUNCTION ml.texto_na_data(text, date, date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.segurar_textos_velhos(p_missao bigint, p_contatos bigint[] DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE mi ml.missoes; v_ids bigint[]; v_lote bigint; v_tipo text; n integer := 0;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  -- Parada, ou da empresa e só respondendo, nada dela sai: o texto velho é segurado quando ela voltar.
  IF NOT FOUND OR mi.estado <> 'em_andamento' OR (mi.da_empresa AND mi.pausada_pela IS NOT NULL) THEN RETURN 0; END IF;
  -- A missão voltou com um lote que o Jean ainda não decidiu: o aviso sai de novo.
  IF p_contatos IS NULL THEN UPDATE ml.lotes SET velho_em = now(), velho_grupo = NULL WHERE missao_id = p_missao AND velho_em IS NOT NULL AND decidido_em IS NULL; END IF;
  FOREACH v_tipo IN ARRAY ARRAY['primeiro', 'retomada'] LOOP
    -- O retorno vai com a rodada. O que já começou a sair, a confirmação de um horário e a correção ficam como estão.
    v_ids := ARRAY(SELECT m.id FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id LEFT JOIN ml.lotes l ON l.id = m.lote_id
      WHERE k.missao_id = p_missao AND (p_contatos IS NULL OR k.id = ANY (p_contatos)) AND k.segurada_em IS NULL
        AND m.direcao = 'saida' AND m.estado = 'na_fila' AND m.parte_de IS NULL AND m.criada_em < now() - interval '24 hours'
        AND (m.enviando_em IS NULL OR m.enviando_em < now() - interval '5 minutes')
        AND CASE WHEN m.retorno THEN v_tipo = 'retomada' AND l.id IS NULL ELSE l.tipo = v_tipo AND l.liberado END
        AND NOT EXISTS (SELECT 1 FROM ml.reservas rs WHERE rs.lote_id = l.id OR rs.lote_recusa_id = l.id)
        AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id)
      ORDER BY m.id FOR UPDATE OF m);
    CONTINUE WHEN cardinality(v_ids) = 0;
    INSERT INTO ml.lotes (missao_id, tipo, liberado, velho_em) VALUES (p_missao, v_tipo, false, now()) RETURNING id INTO v_lote;
    UPDATE ml.mensagens SET lote_id = v_lote, sai_depois_de = 'infinity', tentou_em = NULL WHERE (id = ANY (v_ids) OR parte_de = ANY (v_ids)) AND estado = 'na_fila';
    n := n + cardinality(v_ids);
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.segurar_textos_velhos(bigint, bigint[]) IS 'Na volta da missão ou da conversa: a abertura, a rodada e o retorno de mais de 24 horas vão a um lote sem aprovação (DEC-560).';
REVOKE ALL ON FUNCTION ml.segurar_textos_velhos(bigint, bigint[]) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.textos_velhos_na_volta()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.segurar_textos_velhos(NEW.id);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.textos_velhos_na_volta() IS 'Gatilho da volta da missão, também a da empresa quando a cerca volta a trabalhar (DEC-560).';
REVOKE ALL ON FUNCTION ml.textos_velhos_na_volta() FROM PUBLIC;
DROP TRIGGER IF EXISTS textos_velhos_na_volta ON ml.missoes;
CREATE TRIGGER textos_velhos_na_volta AFTER UPDATE OF estado, retomada_em ON ml.missoes FOR EACH ROW
  WHEN (NEW.estado = 'em_andamento' AND (NEW.retomada_em > COALESCE(OLD.retomada_em, '-infinity') OR OLD.pausada_pela IS DISTINCT FROM NEW.pausada_pela))
  EXECUTE FUNCTION ml.textos_velhos_na_volta();

-- ---------- 2. O aviso e a decisão ----------
CREATE OR REPLACE FUNCTION ml.textos_velhos_para_avisar()
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE v_lotes bigint[]; v_n integer; v_missoes integer; v_quais text; v_sem integer; v_grupo bigint; v_msg bigint; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  -- Como as perguntas (DEC-557): 2 minutos sem outra missão voltando, no máximo 10.
  IF NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.velho_em IS NOT NULL AND l.velho_grupo IS NULL AND l.decidido_em IS NULL
                 HAVING max(l.velho_em) <= now() - interval '2 minutes' OR min(l.velho_em) <= now() - interval '10 minutes') THEN RETURN; END IF;
  -- Todos os que esperam a decisão vão no aviso, também os de um aviso anterior: o número é sempre o do mais antigo, e o de antes continua valendo.
  v_lotes := ARRAY(SELECT l.id FROM ml.lotes l WHERE l.velho_em IS NOT NULL AND l.decidido_em IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.lote_id = l.id AND m.estado = 'na_fila') ORDER BY l.id FOR UPDATE SKIP LOCKED);
  v_grupo := v_lotes[1];
  UPDATE ml.lotes SET velho_grupo = COALESCE(v_grupo, id) WHERE id = ANY (v_lotes) OR (velho_em IS NOT NULL AND velho_grupo IS NULL AND decidido_em IS NULL);
  UPDATE ml.ordens_pendentes o SET descartada = true WHERE o.comando = 'aprovar_lote' AND o.usada_em IS NULL AND NOT o.descartada
    AND o.campos->>'lote_id' IN (SELECT i::text FROM unnest(v_lotes) i);
  SELECT count(*), count(DISTINCT mi.id), min(m.id), count(*) FILTER (WHERE NOT m.retorno AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE (p.id = m.id OR p.parte_de = m.id)
           AND ml.texto_na_data(p.texto, COALESCE(p.texto_do_dia, (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date), ml.dia_de_falar(v_hoje)) IS NULL))
    INTO v_n, v_missoes, v_msg, v_sem
  FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id JOIN ml.missoes mi ON mi.id = l.missao_id WHERE l.id = ANY (v_lotes) AND m.estado = 'na_fila' AND m.parte_de IS NULL;
  IF v_n = 0 THEN RETURN; END IF;
  -- Até 6 missões pelo nome: o 30 corta em 1100 letras, e o número do lote vem no fim.
  SELECT string_agg(q.linha, ', ' ORDER BY q.o) FILTER (WHERE q.o <= 6) || CASE WHEN count(*) > 6 THEN ', e mais ' || (count(*) - 6) || CASE WHEN count(*) = 7 THEN ' missão' ELSE ' missões' END ELSE '' END INTO v_quais
  FROM (SELECT row_number() OVER (ORDER BY l.missao_id) AS o, COALESCE(ml.texto_do_aviso(regexp_replace(ml.nome_da_missao(l.missao_id), '[.,()]', ' ', 'g'), 50), 'uma missão') || ' ('
               || concat_ws(' e ', CASE count(*) FILTER (WHERE l.tipo = 'primeiro') WHEN 0 THEN NULL WHEN 1 THEN '1 abertura' ELSE count(*) FILTER (WHERE l.tipo = 'primeiro') || ' aberturas' END,
                            CASE count(*) FILTER (WHERE l.tipo = 'retomada' AND NOT m.retorno) WHEN 0 THEN NULL WHEN 1 THEN '1 da rodada' ELSE count(*) FILTER (WHERE l.tipo = 'retomada' AND NOT m.retorno) || ' da rodada' END,
                            CASE count(*) FILTER (WHERE m.retorno) WHEN 0 THEN NULL WHEN 1 THEN '1 retorno' ELSE count(*) FILTER (WHERE m.retorno) || ' retornos' END) || ')' AS linha
        FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id WHERE l.id = ANY (v_lotes) AND m.estado = 'na_fila' AND m.parte_de IS NULL GROUP BY l.missao_id) q;
  RETURN QUERY SELECT v_msg, 'conferir_resposta'::text, NULL::text, NULL::text,
    'textos_velhos ' || CASE WHEN v_n = 1 THEN '1 mensagem escrita há mais de 24 horas está presa, de ' ELSE v_n || ' mensagens escritas há mais de 24 horas estão presas, de ' END || v_quais
      || '. Com o seu pode, eu acerto a data para o dia em que cada uma sair e mando no ritmo normal, uma a cada 10 minutos e até 15 por dia'
      || CASE WHEN v_sem = 0 THEN '' WHEN v_sem = 1 THEN '. Uma delas tem uma data que eu não sei acertar, e essa não sai' ELSE '. ' || v_sem || ' delas têm uma data que eu não sei acertar, e essas não saem' END
      || CASE WHEN ml.esperar_o_pode('aprovar_lote', jsonb_build_object('lote_id', v_grupo::text, 'decisao', 'aprovar')) THEN ' (o lote ' || v_grupo || ', pode)' ELSE ' (o lote ' || v_grupo || ')' END,
    NULL::bigint, NULL::bigint, NULL::bigint;
END
$fn$;
COMMENT ON FUNCTION ml.textos_velhos_para_avisar() IS 'O 22: um aviso só ao Jean com os textos velhos que uma volta segurou, quantos e de quais missões, e um "pode" para todos (DEC-560).';
REVOKE ALL ON FUNCTION ml.textos_velhos_para_avisar() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.decidir_textos_velhos(p_lote bigint, p_decisao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_lote ml.lotes; v_lotes bigint[]; n integer;
BEGIN
  SELECT * INTO v_lote FROM ml.lotes WHERE id = p_lote AND velho_em IS NOT NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'lote_invalido'); END IF;
  -- O número do aviso vale por todos; o de outro lote do mesmo aviso, só por ele.
  v_lotes := ARRAY(SELECT l.id FROM ml.lotes l WHERE (l.id = p_lote OR l.velho_grupo = p_lote) AND l.decidido_em IS NULL ORDER BY l.id FOR UPDATE);
  UPDATE ml.lotes SET liberado = (p_decisao = 'aprovar'), recusado = (p_decisao <> 'aprovar'), decidido_em = now() WHERE id = ANY (v_lotes);
  -- O retorno recusado não volta sozinho; o aprovado sai desta fila, e o 61 escreve outro, com a conversa de hoje.
  IF p_decisao <> 'aprovar' THEN
    UPDATE ml.relacoes r SET retornos_parados = true
    WHERE r.aberta AND r.contato_id IN (SELECT m.contato_id FROM ml.mensagens m WHERE m.lote_id = ANY (v_lotes) AND m.retorno AND m.estado = 'na_fila');
  END IF;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN p_decisao = 'aprovar' THEN 'retorno_velho' ELSE 'lote_recusado' END
  WHERE lote_id = ANY (v_lotes) AND estado = 'na_fila' AND (retorno OR p_decisao <> 'aprovar');
  GET DIAGNOSTICS n = ROW_COUNT;
  PERFORM ml.anotar_comando('aprovar_lote', v_lote.missao_id, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', v_lote.missao_id, 'lote_id', p_lote, 'decisao', p_decisao, 'lotes', cardinality(v_lotes));
END
$fn$;
COMMENT ON FUNCTION ml.decidir_textos_velhos(bigint, text) IS 'O 11, pela ml.aprovar_lote: o "pode" ou o "não" do Jean aos textos velhos, todos os lotes do aviso (DEC-560). O "não" nunca encerra a missão.';
REVOKE ALL ON FUNCTION ml.decidir_textos_velhos(bigint, text) FROM PUBLIC;

-- ---------- 3. Um de cada vez, com a data de hoje ----------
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
  FOR m IN SELECT x.id, x.contato_id, COALESCE(x.texto_do_dia, (x.criada_em AT TIME ZONE 'America/Sao_Paulo')::date) AS escrito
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
    IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE (p.id = m.id OR p.parte_de = m.id) AND ml.texto_na_data(p.texto, m.escrito, v_hoje) IS NULL) THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'data_velha' WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      CONTINUE;
    END IF;
    UPDATE ml.mensagens p SET texto = ml.texto_na_data(p.texto, m.escrito, v_hoje), texto_do_dia = v_hoje, sai_depois_de = now(), tentou_em = NULL,
      texto_aprovado = CASE WHEN ml.texto_na_data(p.texto, m.escrito, v_hoje) IS DISTINCT FROM p.texto THEN COALESCE(p.texto_aprovado, p.texto) ELSE p.texto_aprovado END
    WHERE (p.id = m.id OR p.parte_de = m.id) AND p.estado = 'na_fila';
    RETURN m.id;
  END LOOP;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.soltar_texto_velho() IS 'O 22: o próximo texto velho que o Jean liberou, com a data de hoje, um a cada 10 minutos e até 15 por dia; daí em diante, as travas e o ritmo de sempre (DEC-560).';
REVOKE ALL ON FUNCTION ml.soltar_texto_velho() FROM PUBLIC;

-- ---------- 4. As perguntas que faltavam no aviso da retomada ----------
ALTER TABLE ml.perguntas_ao_jean DROP CONSTRAINT IF EXISTS perguntas_ao_jean_motivo_check;
ALTER TABLE ml.perguntas_ao_jean ADD CONSTRAINT perguntas_ao_jean_motivo_check CHECK (motivo IN ('velha', 'automatica', 'espera_jean'));
COMMENT ON COLUMN ml.perguntas_ao_jean.motivo IS 'velha (mais de 24 horas), automatica (só chegou uma automática da empresa depois dela) ou espera_jean (já era uma pergunta ao Jean, DEC-560).';

-- ---------- 5. A lista, com a que já esperava o Jean ----------
CREATE OR REPLACE FUNCTION ml.guardar_para_o_jean(p_entrada bigint, p_motivo text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos;
BEGIN
  SELECT c.* INTO k FROM ml.contatos c JOIN ml.mensagens m ON m.contato_id = c.id WHERE m.id = p_entrada AND m.direcao = 'entrada';
  -- Quem saiu, quem pediu para sair e a lista de quem ela não responde não viram aviso; a segurada e a pausada esperam a vez delas.
  IF NOT FOUND OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR k.segurada_em IS NOT NULL OR (k.pausado_em IS NOT NULL AND p_motivo <> 'espera_jean')
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN RETURN false; END IF;
  UPDATE ml.mensagens SET estado = 'recebida' WHERE contato_id = k.id AND direcao = 'entrada' AND estado = 'sem_resposta_ia' AND id <= p_entrada;
  -- A mesma pergunta só volta ao aviso se o Jean a liberou depois dele.
  INSERT INTO ml.perguntas_ao_jean AS p (mensagem_id, contato_id, motivo) VALUES (p_entrada, k.id, p_motivo)
  ON CONFLICT (mensagem_id) DO UPDATE SET motivo = EXCLUDED.motivo, guardada_em = now(), dito_em = NULL
    WHERE p.dito_em < (SELECT max(x.liberada_em) FROM ml.escaladas x WHERE x.contato_id = p.contato_id);
  RETURN true;
END
$fn$;

-- ---------- 6. O aviso ----------
CREATE OR REPLACE FUNCTION ml.perguntas_para_avisar()
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE v_todas bigint[]; v_vale bigint[]; v_velhas text; v_auto text; v_jean text; v_n integer; v_missao bigint; v_sep text;
BEGIN
  -- As aberturas e os retornos que ficaram velhos numa pausa (DEC-560): o aviso deles, e o próximo a sair, se o Jean disse pode.
  RETURN QUERY SELECT * FROM ml.textos_velhos_para_avisar();
  PERFORM ml.soltar_texto_velho();
  DELETE FROM ml.perguntas_ao_jean WHERE dito_em < now() - interval '90 days';
  -- Espera 2 minutos sem outra, no máximo 10, para as retomadas seguidas virarem um aviso só.
  IF NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p WHERE p.dito_em IS NULL HAVING max(p.guardada_em) <= now() - interval '2 minutes'
                    OR min(p.guardada_em) <= now() - interval '10 minutes') THEN RETURN; END IF;
  v_todas := ARRAY(SELECT p.mensagem_id FROM ml.perguntas_ao_jean p WHERE p.dito_em IS NULL ORDER BY p.mensagem_id FOR UPDATE SKIP LOCKED);
  UPDATE ml.perguntas_ao_jean SET dito_em = now() WHERE mensagem_id = ANY (v_todas);
  -- Fora a que já se resolveu: a pessoa escreveu de novo (vale a mensagem nova), o Jean respondeu, algo saiu depois do aviso guardado, ou saiu da missão.
  v_vale := ARRAY(SELECT p.mensagem_id FROM ml.perguntas_ao_jean p JOIN ml.contatos k ON k.id = p.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE p.mensagem_id = ANY (v_todas) AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- quem escreveu depois de a missão acabar também espera resposta
      AND (mi.estado <> 'encerrada' OR (SELECT d.depois_da_missao FROM ml.mensagens d WHERE d.id = p.mensagem_id))
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k.id AND y.id > p.mensagem_id AND y.criada_em >= p.guardada_em
                        AND ((y.direcao = 'entrada' AND y.automatica IS NULL) OR (y.direcao = 'saida' AND y.tipo <> 'fixa' AND y.estado IN ('na_fila', 'enviada'))))
      -- o "libera" dado depois de entrar na lista
      AND (p.motivo <> 'velha' OR ml.pergunta_velha(p.mensagem_id))
      AND (p.motivo <> 'espera_jean' OR EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'esperando'))
      AND COALESCE(ml.jean_ja_respondeu(p.mensagem_id), '') NOT IN ('saiu', 'saindo'));
  v_n := cardinality(v_vale);
  IF v_n = 0 THEN RETURN; END IF;
  -- O nome e há quanto tempo, por missão quando são várias (com uma só, o 30 já diz qual); o 30 limpa o texto e corta o que passar.
  v_missao := (SELECT CASE WHEN count(DISTINCT k.missao_id) = 1 THEN max(k.missao_id) END FROM ml.perguntas_ao_jean p JOIN ml.contatos k ON k.id = p.contato_id WHERE p.mensagem_id = ANY (v_vale));
  SELECT string_agg(g.linha, '. ' ORDER BY g.nova DESC) FILTER (WHERE g.motivo = 'velha'), string_agg(g.linha, '. ' ORDER BY g.nova DESC) FILTER (WHERE g.motivo = 'automatica'),
         string_agg(g.linha, '. ' ORDER BY g.nova DESC) FILTER (WHERE g.motivo = 'espera_jean')
    INTO v_velhas, v_auto, v_jean
  FROM (SELECT x.motivo, max(x.criada_em) AS nova, CASE WHEN v_missao IS NULL THEN COALESCE((SELECT upper(left(n.t, 1)) || substr(n.t, 2) FROM (SELECT ml.texto_do_aviso(replace(ml.nome_da_missao(x.missao_id), '.', ' '), 60) AS t) n), 'Uma missão') || ', ' ELSE '' END
          || string_agg(x.quem, ', ' ORDER BY x.criada_em DESC) AS linha
  FROM (SELECT p.motivo, k.missao_id, m.criada_em, COALESCE(NULLIF(ml.texto_do_aviso(replace(k.nome, ',', ' '), 40), ''), 'um contato') || ' ('
               || CASE WHEN m.criada_em < now() - interval '48 hours' THEN floor(extract(epoch FROM now() - m.criada_em) / 86400)::text || ' dias'
                       WHEN m.criada_em < now() - interval '24 hours' THEN '1 dia' ELSE 'hoje' END || ')' AS quem
        FROM ml.perguntas_ao_jean p JOIN ml.mensagens m ON m.id = p.mensagem_id JOIN ml.contatos k ON k.id = p.contato_id WHERE p.mensagem_id = ANY (v_vale)) x
        GROUP BY x.motivo, x.missao_id) g;
  v_sep := CASE WHEN v_missao IS NULL THEN '. ' ELSE ', ' END;
  RETURN QUERY SELECT v_vale[1], 'conferir_resposta'::text, NULL::text, NULL::text, 'perguntas_ao_jean ' || v_n || '. '
      || concat_ws('. ', 'Pergunta de mais de 24 horas' || v_sep || v_velhas, 'Só chegou uma resposta automática depois da pergunta' || v_sep || v_auto,
         'Já esperava a sua resposta' || v_sep || v_jean),
    v_missao, NULL::bigint, NULL::bigint;
END
$fn$;

-- ---------- 7. A volta da missão ----------
CREATE OR REPLACE FUNCTION ml.velhas_na_retomada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r record; v_fila bigint[];
BEGIN
  FOR r IN SELECT k.id AS contato, e.id AS entrada, e.estado FROM ml.contatos k
             CROSS JOIN LATERAL (SELECT x.id, x.estado FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.automatica IS NULL
                                   AND NOT ml.tratada_pela_fixa(x.id) ORDER BY x.id DESC LIMIT 1) e
           WHERE k.missao_id = NEW.id AND k.ativo AND k.estado <> 'saiu' AND ml.pergunta_velha(e.id) AND ml.jean_ja_respondeu(e.id) IS NULL
             -- a que já virou pergunta ao Jean entra embaixo
             AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'esperando') LOOP
    -- As respostas a ela que ficaram na fila, menos a que já começou a sair.
    v_fila := ARRAY(SELECT q.id FROM ml.mensagens q WHERE q.contato_id = r.contato AND q.id > r.entrada AND q.direcao = 'saida' AND q.estado = 'na_fila' AND q.lote_id IS NULL
                      AND q.tipo = 'texto' AND q.parte_de IS NULL AND q.iniciativa IS NULL AND NOT q.retorno AND q.chamada_em IS NULL);
    CONTINUE WHEN r.estado <> 'sem_resposta_ia' AND cardinality(v_fila) = 0
      AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = r.contato AND x.estado = 'liberada' AND x.tipo IN ('pergunta', 'retida') AND x.orientacao IS NOT NULL)
      -- A que a pausa pegou no meio antes da DEC-551: ninguém respondeu, e ela não ficou marcada (DEC-560).
      AND (EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = r.contato AND s.direcao = 'saida' AND s.id > r.entrada AND (s.estado IN ('na_fila', 'enviada') OR s.motivo = 'envio_incerto'))
           OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = r.contato AND (k.so_robo_em IS NOT NULL OR k.estado IN ('sem_interesse', 'agora_nao'))));
    CONTINUE WHEN NOT ml.guardar_para_o_jean(r.entrada, 'velha');
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'pergunta_velha' WHERE (id = ANY (v_fila) OR parte_de = ANY (v_fila)) AND estado = 'na_fila';
  END LOOP;
  -- As que já esperavam o Jean há mais de 24 horas entram no mesmo aviso, para ele não esquecer delas (DEC-560).
  FOR r IN SELECT DISTINCT ON (k.id) k.id AS contato, COALESCE(x.mensagem_id, (SELECT max(m.id) FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada')) AS entrada
           FROM ml.contatos k JOIN ml.escaladas x ON x.contato_id = k.id AND x.estado = 'esperando' AND x.criada_em < now() - interval '24 hours'
           WHERE k.missao_id = NEW.id AND k.estado <> 'saiu' ORDER BY k.id, x.id DESC LOOP
    PERFORM ml.guardar_para_o_jean(r.entrada, 'espera_jean');
  END LOOP;
  RETURN NULL;
END
$fn$;

-- ---------- 8. A aprovação (o 11) ----------
CREATE OR REPLACE FUNCTION ml.aprovar_lote(p_lote bigint, p_decisao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_lote ml.lotes;
BEGIN
  SELECT * INTO v_lote FROM ml.lotes WHERE id = p_lote FOR UPDATE;
  IF NOT FOUND OR v_lote.decidido_em IS NOT NULL OR v_lote.liberado OR v_lote.recusado THEN
    PERFORM ml.anotar_comando('aprovar_lote', v_lote.missao_id, false, 'lote_invalido');
    RETURN jsonb_build_object('ok', false, 'motivo', 'lote_invalido');
  END IF;
  -- Os textos que ficaram velhos numa pausa (DEC-560): o número do aviso vale por todos os lotes dele, e o "não" nunca encerra a missão.
  IF v_lote.velho_em IS NOT NULL AND p_decisao IN ('aprovar', 'recusar') THEN
    RETURN ml.decidir_textos_velhos(v_lote.id, p_decisao);
  END IF;
  IF p_decisao = 'aprovar' THEN
    UPDATE ml.lotes SET liberado = true, decidido_em = now() WHERE id = v_lote.id;
    UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = v_lote.missao_id AND estado = 'aguardando';
  ELSIF p_decisao = 'recusar' THEN
    UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = v_lote.id;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lote_recusado' WHERE lote_id = v_lote.id AND estado = 'na_fila';
    IF v_lote.tipo = 'primeiro' THEN
      UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = v_lote.missao_id;
      UPDATE ml.contatos SET ativo = false WHERE missao_id = v_lote.missao_id;
    END IF;
  ELSE
    PERFORM ml.anotar_comando('aprovar_lote', v_lote.missao_id, false, 'decisao_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'decisao_invalida');
  END IF;
  PERFORM ml.anotar_comando('aprovar_lote', v_lote.missao_id, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', v_lote.missao_id, 'lote_id', v_lote.id, 'decisao', p_decisao);
END
$fn$;

-- ---------- 9. A conversa solta (o 12) ----------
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
  -- A abertura que voltou com mais de 24 horas espera o "pode" do Jean (DEC-560).
  PERFORM ml.segurar_textos_velhos(p_missao, v_ids);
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

-- ---------- 10. Os retornos (o 61) ----------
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
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode AND ml.situacao_pronta(c.kid)
     -- Os dias sem iniciativa (DEC-521, trava 154): o que venceu espera o próximo dia, com o mesmo limite de 10.
     AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;

-- ---------- 11. As frentes seguem abrindo o lote do dia com as velhas à espera ----------
CREATE OR REPLACE FUNCTION ml.lote_do_dia(p_frente bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_ab   jsonb;
  v_txt  text;
  v_ids  bigint[];
  v_cont jsonb;
  v_brf  jsonb;
  r      jsonb;
  v_mis  bigint;
  v_cota integer;
  v_rot  jsonb;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  SELECT * INTO f FROM ml.frentes WHERE id = p_frente;
  SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = p_frente FOR UPDATE;
  pf := ml.plano_da_frente(p_frente);
  v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
  -- Conferido de novo aqui, na mesma transação do lote: nada sai fora da cerca (trava 60).
  IF NOT FOUND OR t.lote_em IS NOT NULL OR NOT ml.frente_abre_lote(p_frente) OR v_cota = 0
     OR NOT ml.dentro_da_janela(c.janela, now()) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_da_cerca');
  END IF;
  -- A verba da cerca de novo: entre a lista do dia e o lote, a pesquisa (o 70) gastou.
  IF (ml.gasto_da_empresa()->>'hoje')::numeric >= c.teto_dia_reais OR (ml.gasto_da_empresa()->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'verba_da_cerca');
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126): o lote não põe na fila mais do que ainda cabe hoje (15 menos as
  -- que já saíram), contando as primeiras mensagens da empresa que já esperam na fila, de todas as frentes.
  v_cota := LEAST(v_cota, ml.abordagens_livres_hoje()
                  - (SELECT count(*) FROM ml.mensagens x JOIN ml.lotes lo ON lo.id = x.lote_id AND lo.tipo = 'primeiro'
                     JOIN ml.missoes mi ON mi.id = lo.missao_id
                     WHERE mi.da_empresa AND mi.estado <> 'encerrada' AND x.estado = 'na_fila' AND x.parte_de IS NULL
                       -- as velhas que ainda esperam o "pode" do Jean não vão sair: não ocupam a vez das novas (DEC-560)
                       AND NOT (lo.velho_em IS NOT NULL AND NOT lo.liberado))::integer);
  IF v_cota <= 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'cota_do_dia' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'cota_do_dia');
  END IF;
  -- O teto de contatos por dia é da frente: a primeira mensagem que ainda espera na fila das missões dela sai da cota
  -- de hoje. Conta a mensagem na fila, não o estado do contato: a retida pela Revisora ou descartada não enche a fila.
  v_cota := v_cota - (SELECT count(DISTINCT x.contato_id) FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
                      JOIN ml.missoes mi ON mi.id = k.missao_id
                      WHERE mi.frente_id = p_frente AND mi.estado <> 'encerrada' AND x.direcao = 'saida'
                        AND x.estado = 'na_fila' AND k.estado = 'a_contatar'
                        AND NOT EXISTS (SELECT 1 FROM ml.lotes lv WHERE lv.id = x.lote_id AND lv.velho_em IS NOT NULL AND NOT lv.liberado));
  IF v_cota <= 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'fila_cheia' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'fila_cheia');
  END IF;
  -- A abertura do nicho (DEC-418, trava 126): só a testada do nicho desta frente, nunca a de outro nicho nem a da cerca;
  -- sem ela, o nicho não recebe abordagem.
  v_rot := ml.abertura_do_nicho(f.nicho);
  v_ab := CASE WHEN v_rot IS NULL THEN NULL
               ELSE jsonb_build_array(v_rot->>'abertura_a')
                    || CASE WHEN v_rot->>'abertura_b' IS NOT NULL THEN jsonb_build_array(v_rot->>'abertura_b') ELSE '[]'::jsonb END END;
  IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR jsonb_array_length(v_ab) = 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'sem_abertura' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_abertura');
  END IF;
  -- A abertura da vez: a A do roteiro, com a B para metade do lote, como na prospecção (DEC-105); a que a Analista
  -- escolheu (DEC-280), se for uma das duas do nicho, vai para todo o lote depois.
  v_txt := v_rot->>'abertura_a';
  IF ml.abertura_vale(v_txt) IS NOT NULL THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'abertura_invalida' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'abertura_invalida');
  END IF;
  -- Não incomodar (DEC-364): quem, desde a pesquisa, virou lead, terminou o cadastro ou conversou com ela nas últimas
  -- 2 semanas no negócio fica de fora, marcado como usado para não voltar no lote de amanhã.
  UPDATE ml.leads l SET usado_em = now()
  WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade AND l.estado IN ('com_ficha', 'sem_ficha')
    AND l.usado_em IS NULL AND ml.nao_incomodar(l.numero_hmac, f.negocio);
  SELECT array_agg(l.id ORDER BY l.id),
         jsonb_agg(jsonb_build_object('tipo', 'empresa', 'nome', l.nome, 'numero', l.numero, 'numero_hmac', l.numero_hmac,
           'origem', 'pesquisa',
           'origem_detalhe', 'Google Maps, busca de ' || to_char(l.buscado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
                             || COALESCE(', teste de legítimo interesse ' || l.teste_versao, ''),
           'base_legal', 'Legítimo interesse (art. 7º, IX, da LGPD)') ORDER BY l.id)
    INTO v_ids, v_cont
  FROM (SELECT * FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
          AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL
        ORDER BY l.id LIMIT v_cota FOR UPDATE SKIP LOCKED) l;
  IF v_ids IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_lead'); END IF;
  -- O roteiro do nicho inteiro, igual ao que vale: a missão usa a versão testada, sem criar outra.
  v_brf := jsonb_build_object('papel', 'prospeccao', 'negocio', f.negocio,
    'roteiro', jsonb_strip_nulls(jsonb_build_object('nicho', v_rot->>'nicho', 'abertura_b', v_rot->>'abertura_b',
                                                    'objecoes', v_rot->>'objecoes', 'quando_chamar', v_rot->>'quando_chamar')),
    'objetivo', 'Frente ' || f.id || ' do bora trabalhar', 'publico', f.nicho || ' em ' || f.cidade,
    'em_nome_de', CASE f.negocio WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'aprovar_antes', false,
    'janela', c.janela, 'ritmo_prospeccao', jsonb_build_object('por_dia', v_cota), 'retornos', 1,
    'pular_recusados', true, 'apelido', 'Empresa, frente ' || f.id || ', ' || to_char(v_hoje, 'DD/MM'));
  r := ml.comando_criar_missao(v_brf, v_cont, v_txt);
  -- O lead que foi para o lote não vai de novo, entrando ou ficando de fora pelas conferências dos contatos; numa recusa
  -- do sistema (sem manual, briefing), ele fica livre para o lote de amanhã.
  IF COALESCE((r->>'ok')::boolean, false) OR r->>'motivo' IN ('contato_recusado', 'sem_contatos') THEN
    UPDATE ml.leads SET usado_em = now() WHERE id = ANY (v_ids);
  END IF;
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = left(COALESCE(r->>'motivo', 'recusado'), 40)
    WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', r->>'motivo', 'frente', p_frente);
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET da_empresa = true, frente_id = p_frente WHERE id = v_mis;
  -- A escolha da Analista, se é uma das aberturas deste nicho e o roteiro tem as duas: todo o lote com ela.
  IF f.abertura_escolhida IS NOT NULL AND v_ab ? f.abertura_escolhida AND jsonb_array_length(v_ab) = 2 THEN
    UPDATE ml.mensagens x SET texto = f.abertura_escolhida
    FROM ml.lotes lo WHERE lo.id = x.lote_id AND lo.missao_id = v_mis AND lo.tipo = 'primeiro' AND x.parte_de IS NULL
      AND x.estado = 'na_fila';
    UPDATE ml.contatos k SET versao = CASE WHEN f.abertura_escolhida = v_rot->>'abertura_a' THEN 'a' ELSE 'b' END
    WHERE k.missao_id = v_mis;
  END IF;
  UPDATE ml.leads l SET missao_id = v_mis
  WHERE l.id = ANY (v_ids) AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = v_mis AND k.numero_hmac = l.numero_hmac);
  UPDATE ml.trabalho_dia SET lote_em = now(), missao_id = v_mis, contatos = COALESCE((r->>'na_fila')::integer, 0), resultado = 'ok'
  WHERE dia = v_hoje AND frente_id = p_frente;
  RETURN jsonb_build_object('ok', true, 'frente', p_frente, 'missao_id', v_mis, 'na_fila', COALESCE((r->>'na_fila')::integer, 0));
END
$fn$;
