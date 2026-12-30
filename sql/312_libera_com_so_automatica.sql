-- 312_libera_com_so_automatica.sql — O "libera" do Jean que só teve uma resposta automática da empresa depois vira aviso, de qualquer tipo; e
-- "Conforme você pediu, podemos falar amanhã, dia 22/12?" fica retido (DEC-566; completa a DEC-557 e a DEC-560; travas 30 e 159).
-- Quem usa: o 21 (ml.calar_resposta_automatica) e a volta do texto velho (ml.texto_na_data, pela ml.soltar_texto_velho e a ml.acertar_a_data).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Não muda dado nenhum ao ser aplicado.
-- O que é:
--   1. Só o "libera" da pergunta ou da retida, com a orientação escrita, virava aviso. O sem orientação e o das outras escaladas (o pedido sobre
--      os dados, o preço, a exceção) ficavam sem resposta e sem aviso. Vale agora a regra da conversa solta (a ml.reler_quentes, DEC-551).
--   2. O convite que a pessoa pediu para aquele dia não muda de data.
-- Funções recriadas a partir da última versão: calar_resposta_automatica (304) e texto_na_data (307).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Só uma automática depois do "libera" (o 21) ----------
CREATE OR REPLACE FUNCTION ml.calar_resposta_automatica(p_mensagem bigint, p_contato bigint, p_humano boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_tipo text; v_ultima bigint; v_pergunta bigint;
BEGIN
  IF p_mensagem IS NULL OR p_contato IS NULL THEN RETURN jsonb_build_object('calar', false); END IF;
  v_ultima := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada');
  IF v_ultima IS DISTINCT FROM p_mensagem THEN RETURN jsonb_build_object('calar', false); END IF;
  v_tipo := ml.entrada_automatica(p_contato, COALESCE(p_humano, false));
  IF v_tipo IS NULL THEN RETURN jsonb_build_object('calar', false); END IF;
  UPDATE ml.mensagens SET automatica = v_tipo WHERE id = p_mensagem AND direcao = 'entrada';
  PERFORM ml.marcar_so_robo(p_contato, false);
  -- A pergunta que esperava a volta, ou o "libera" do Jean, com só esta automática depois (DEC-557): ninguém mais responderia, e ele é avisado.
  -- Qualquer "libera" que ainda não virou resposta, de qualquer tipo e com ou sem orientação, como na conversa solta (DEC-566).
  v_pergunta := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND e.id < p_mensagem
                   AND e.automatica IS NULL AND NOT ml.tratada_pela_fixa(e.id)
                   AND (e.estado = 'sem_resposta_ia' OR EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = p_contato AND x.estado = 'liberada')));
  IF v_pergunta IS NOT NULL AND NOT ml.ia_ja_respondeu(v_pergunta) AND ml.jean_ja_respondeu(v_pergunta) IS NULL THEN
    PERFORM ml.guardar_para_o_jean(v_pergunta, 'automatica');
  END IF;
  UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND estado = 'sem_resposta_ia';
  -- O "respondeu" que a mensagem automática trouxe (a ml.receber_mensagem) não conta: sem nenhuma entrada de pessoa, volta.
  UPDATE ml.contatos k SET estado = 'contatado'
  WHERE k.id = p_contato AND k.estado = 'respondeu'
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.automatica IS NULL);
  RETURN jsonb_build_object('calar', true, 'tipo', v_tipo);
END
$fn$;

-- ---------- 2. O convite preso ao dia ----------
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
  c_preso CONSTANT text := '(\mcombin(ad[oa]s?|amos|ei)\M|\mprometi|\macordad[oa]|\mconfirm(ando|ad[oa]s?)\M|\m(como|conforme|j[áa]) (eu |a gente )?(te |lhe )?(fal|marc|agend|diss|avis)|\m(como|conforme|j[áa]) (que )?(voc[êe]s?|vcs?|o senhor|a senhora) (j[áa] )?(me |nos )?(ped(iu|iram)|solicit(ou|aram)|suger(iu|iram)|prefer(iu|iram)|marc(ou|aram)|agend(ou|aram)|diss(e|eram)|fal(ou|aram)|avis(ou|aram))\M|\m(como|conforme) (foi )?(pedid|solicitad)[oa]|\m(a|seu|conforme o|como o) pedido\M|\m([ée]|ser[áa]|foi) (quando|o dia|a data)\M|\m(n?ess[ea]|n?est[ea]|mesm[oa]) (dia|data)\M)';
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
