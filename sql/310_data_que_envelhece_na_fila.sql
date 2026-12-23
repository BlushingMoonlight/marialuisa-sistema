-- 310_data_que_envelhece_na_fila.sql — A abertura e a rodada que esperam na fila de um dia para o outro, sem pausa (a campanha de vários dias, o
-- número fora do ar, o "parar tudo" ligado e desligado), saem com a data do dia; a que não dá para acertar fica retida, com o aviso
-- (DEC-563, que completa a DEC-560; trava 30).
-- Quem usa: o 22 (ml.fila_para_enviar, pela ml.separar_abertura; e ml.soltar_texto_velho).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Não muda dado nenhum ao ser aplicado.
-- O que é:
--   1. Um caminho só: a ml.acertar_a_data, usada na hora de sair e no texto velho que o Jean liberou (DEC-560), com a mesma ml.texto_na_data.
--   2. A ml.texto_na_data ficou mais certa: a data que ainda não chegou, as festas e o mês que ainda não passaram e o horário de funcionamento
--      continuam como estão; o prazo ("até 22/12") nunca é esticado.
--   3. As do mesmo lote que não dá para acertar ficam retidas juntas, num aviso só, e o "pode" não as solta.
-- Só a abertura e a rodada: a resposta, o recado do Jean e o retorno têm os prazos deles.
-- Funções recriadas a partir da última versão: texto_na_data e soltar_texto_velho (307), separar_abertura (279), aviso_da_retida (291) e
--   nao_se_solta (134).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A data de hoje no texto ----------
CREATE OR REPLACE FUNCTION ml.texto_na_data(p_texto text, p_escrito date, p_hoje date)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := p_texto; v_datas text[]; v_d date; v_novo date; v_dist integer; v_sem text[]; v_rel text; v_ano integer;
  c_nomes CONSTANT text[] := ARRAY['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];
  c_semana CONSTANT text := '\m(segunda|ter[çc]a|quarta|quinta|sexta|s[áa]bado|domingo)((?:-| )feira)?\M';
  c_amanha CONSTANT text := '\m(depois de )?amanh[ãa]\M';
  c_meses CONSTANT text[] := ARRAY['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
  v_rela boolean := t ~* c_amanha; v_escritas date[] := '{}'; v_x text[]; v_n integer := 0;
BEGIN
  IF t IS NULL OR p_escrito IS NULL OR p_hoje IS NULL THEN RETURN NULL; END IF;
  IF p_escrito = p_hoje THEN RETURN t; END IF;
  -- Na dúvida, fica retido: o "dia 1º", os dias em lista ou intervalo, o "do dia 20" (já passou), a data com ponto ou hífen, o número solto depois
  -- do dia da semana ou do "amanhã" e as festas.
  IF t ~* '(\mdias [0-9]|\mdia ([0-9]{1,2} ?[ºª°]|1o\M|primeiro)|\m(do|desde o?|desde|[úu]ltimo) dia [0-9]|\m[0-9]{1,2} ?(,|-|e|ou|a|at[ée]) ?(o )?(dia )?[0-9]{1,2}/[0-9]|\mdia [0-9]{1,2} ?(,|-|e|ou|a|at[ée]) ?(o )?(dia )?[0-9]|\m[0-9]{1,2}[.-](0[1-9]|1[0-2])\M|\mdia [0-9]{1,2}[.-][0-9]|\m(segunda|ter[çc]a|quarta|quinta|sexta|s[áa]bado|domingo|amanh[ãa]|hoje)((?:-| )feira)?,? ?\(?[0-9]{1,2}\M(?! ?(/|h|:))|\mfestas\M|\mfestivo|\msemana passada\M)' THEN RETURN NULL; END IF;
  -- O que não dá para acertar sem reescrever: o "ontem" e o prazo ("até amanhã"), que viraria uma promessa nova.
  IF t ~* '(\monte[mn]\M|\manteontem\M|\mat[ée] (o dia )?(depois de )?amanh[ãa]\M)' THEN RETURN NULL; END IF;
  -- As festas, o mês e o ano valem enquanto não passaram.
  IF t ~* '\m(o|do|no|ao|feliz|pr[ée])[ -]natal\M' AND p_hoje > make_date(extract(year FROM p_escrito)::int, 12, 24) THEN RETURN NULL; END IF;
  IF t ~* '(\mano novo\M|\mr[ée]veillon\M|\m(fim|final) d[eo] ano\M|\m(este|esse|neste|nesse|pr[óo]ximo) ano\M|\mano que vem\M|\mrecesso\M)' AND extract(year FROM p_hoje) <> extract(year FROM p_escrito) THEN RETURN NULL; END IF;
  IF t ~* '(\m(fim|final) d[eo] m[êe]s\M|\m(este|esse|neste|nesse|pr[óo]ximo) m[êe]s\M|\mm[êe]s que vem\M)' AND date_trunc('month', p_hoje) <> date_trunc('month', p_escrito) THEN RETURN NULL; END IF;
  -- O mês solto ("ainda em dezembro") vale enquanto é o mesmo mês.
  IF regexp_replace(t, '\m[0-9]{1,2}(º|o)? de [a-zç]+', '', 'gi') ~* '\m(janeiro|fevereiro|mar[çc]o|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)\M' AND date_trunc('month', p_hoje) <> date_trunc('month', p_escrito) THEN RETURN NULL; END IF;
  -- As datas escritas, com o ano, o mês por extenso ou só o dia. Sem o "amanhã", a que ainda não chegou continua certa.
  FOR v_x IN SELECT regexp_matches(t, '\m([0-9]{1,2})/([0-9]{1,2})(?:/([0-9]{4}|[0-9]{2}))?\M|\m([0-9]{1,2})(?:º|o)? de (jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)[a-zç]*\M|\mdia ([0-9]{1,2})\M(?! de |/)', 'gi') LOOP
    CONTINUE WHEN v_x[1] = '24' AND v_x[2] = '7' AND v_x[3] IS NULL;
    v_n := v_n + 1;
    BEGIN
      IF v_x[6] IS NOT NULL THEN
        SELECT d::date INTO v_d FROM generate_series(p_escrito, p_escrito + 30, interval '1 day') d WHERE extract(day FROM d) = v_x[6]::int ORDER BY d LIMIT 1;
      ELSE
        v_d := make_date(CASE WHEN v_x[3] IS NULL THEN extract(year FROM p_escrito)::int WHEN length(v_x[3]) = 2 THEN 2000 + v_x[3]::int ELSE v_x[3]::int END,
                         COALESCE(v_x[2]::int, array_position(c_meses, lower(v_x[5]))), COALESCE(v_x[1], v_x[4])::int);
        IF v_x[3] IS NULL AND v_d < p_escrito - 180 THEN v_d := (v_d + interval '1 year')::date; END IF;
      END IF;
    EXCEPTION WHEN others THEN RETURN NULL; END;
    IF v_d IS NULL THEN RETURN NULL; END IF;
    v_escritas := v_escritas || v_d;
  END LOOP;
  IF v_n > 0 AND NOT v_rela AND p_hoje <= ALL (v_escritas) THEN RETURN t; END IF;
  -- A que passou só se acerta sozinha se for uma, no formato curto, sem prazo.
  IF v_n > 0 AND (t ~* '(\m[0-9]{1,2}(º|o)? de (jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)|\m[0-9]{1,2}/[0-9]{1,2}/[0-9]{2,4}\M|\mat[ée] (o )?(dia )?[0-9])' OR v_escritas[1] < p_escrito) THEN RETURN NULL; END IF;
  -- O horário de funcionamento ("de segunda a sexta") não é data.
  v_sem := ARRAY(SELECT lower(y[1]) FROM regexp_matches(t, c_semana, 'gi') y);
  IF v_n = 0 AND NOT v_rela AND cardinality(v_sem) > 1 THEN RETURN t; END IF;
  -- O dia com a hora marcada: a agenda mudou.
  IF regexp_replace(t, '\m24 ?(h|hs|horas)\M', '', 'gi') ~* '(\m[0-9]{1,2} ?(h|hs|hrs|horas?)([0-9]{2})?\M|\m[0-9]{1,2}:[0-9]{2}\M)'
     AND (v_rela OR v_n > 0 OR cardinality(v_sem) = 1 OR t ~* '\mhoje,? ([àa]s|a partir d[ae]s?) ') THEN RETURN NULL; END IF;
  v_datas := ARRAY(SELECT DISTINCT x[1] FROM regexp_matches(t, '\m([0-9]{1,2}/[0-9]{1,2}|dia [0-9]{1,2}(?![0-9/]))', 'gi') x WHERE x[1] <> '24/7');
  v_rel := lower((regexp_match(t, c_amanha, 'i'))[1]);
  v_dist := CASE WHEN t !~* c_amanha THEN NULL WHEN v_rel IS NULL THEN 1 ELSE 2 END;
  IF cardinality(v_datas) > 1 THEN RETURN NULL; END IF;
  IF cardinality(v_datas) = 0 THEN
    -- Sem data escrita, só o "amanhã" que cairia num dia sem trabalho muda, para o nome do dia.
    IF v_dist IS NULL THEN RETURN t; END IF;
    v_novo := ml.dia_de_falar(p_hoje + v_dist);
    IF v_novo = p_hoje + v_dist THEN RETURN t; END IF;
    IF t ~* c_semana THEN RETURN NULL; END IF;
    RETURN regexp_replace(t, c_amanha, c_nomes[extract(isodow FROM v_novo)::int], 'gi');
  END IF;
  -- A data escrita: a distância dela ao dia em que o texto foi escrito é a mesma a partir de hoje.
  BEGIN
    IF v_datas[1] ~ '/' THEN
      v_ano := extract(year FROM p_escrito)::int;
      v_d := make_date(v_ano, split_part(v_datas[1], '/', 2)::int, split_part(v_datas[1], '/', 1)::int);
      IF v_d < p_escrito THEN v_d := make_date(v_ano + 1, split_part(v_datas[1], '/', 2)::int, split_part(v_datas[1], '/', 1)::int); END IF;
    ELSE
      SELECT d::date INTO v_d FROM generate_series(p_escrito, p_escrito + 30, interval '1 day') d
      WHERE extract(day FROM d) = regexp_replace(v_datas[1], '[^0-9]', '', 'g')::int ORDER BY d LIMIT 1;
    END IF;
  EXCEPTION WHEN others THEN RETURN NULL; END;
  IF v_d IS NULL OR v_d - p_escrito > 30 OR (v_dist IS NOT NULL AND v_dist <> v_d - p_escrito) THEN RETURN NULL; END IF;
  -- Outro número que pode ser um dia, além da data: na dúvida, retido.
  IF regexp_replace(replace(t, v_datas[1], ''), '(\m24/7\M|\m[0-9]{1,2} ?(min|minutos?|segundos?|anos?|%|vezes|x\M))', '', 'gi') ~ '(^|[^0-9.,])(0?[1-9]|[12][0-9]|3[01])($|[^0-9.,%])' THEN RETURN NULL; END IF;
  v_novo := ml.dia_de_falar(p_hoje + (v_d - p_escrito));
  -- O dia da semana só se for um, e o da data.
  v_sem := ARRAY(SELECT lower(x[1]) FROM regexp_matches(t, c_semana, 'gi') x);
  IF cardinality(v_sem) > 1 OR (cardinality(v_sem) = 1 AND translate(v_sem[1], 'cá', 'ça') <> translate(c_nomes[extract(isodow FROM v_d)::int], 'cá', 'ça')) THEN RETURN NULL; END IF;
  t := regexp_replace(t, v_datas[1] || '(?![0-9/])', CASE WHEN v_datas[1] ~ '/' THEN to_char(v_novo, 'DD/MM') ELSE left(v_datas[1], 4) || extract(day FROM v_novo)::int END, 'g');
  IF cardinality(v_sem) = 1 THEN
    t := regexp_replace(t, c_semana, c_nomes[extract(isodow FROM v_novo)::int] || CASE WHEN extract(isodow FROM v_novo) < 6 THEN '\2' ELSE '' END, 'i');
  END IF;
  IF v_dist IS NOT NULL OR (v_d = p_escrito AND t ~* '\mhoje\M') THEN
    t := regexp_replace(t, CASE WHEN v_dist IS NULL THEN '\mhoje\M' ELSE c_amanha END,
      CASE v_novo - p_hoje WHEN 0 THEN 'hoje' WHEN 1 THEN 'amanhã' WHEN 2 THEN 'depois de amanhã' ELSE c_nomes[extract(isodow FROM v_novo)::int] END, 'gi');
  END IF;
  RETURN t;
END
$fn$;

-- ---------- 2. O caminho único ----------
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

-- ---------- 3. Na hora de sair (o 22) ----------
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

-- ---------- 4. O texto velho que o Jean liberou ----------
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

-- ---------- 5. O aviso, e o que o "pode" não solta ----------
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
