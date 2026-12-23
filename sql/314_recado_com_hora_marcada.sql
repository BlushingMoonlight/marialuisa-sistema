-- 314_recado_com_hora_marcada.sql — O recado do Jean com dia e hora marcados: um "pode" só, ao texto e ao horário (DEC-568; trava 170).
-- Quem usa: o 10 (ml.criar_missao_ou_agendar), o 22 (ml.soltar_agendados, antes da fila) e a "Ler estado" do 18 (recados_agendados).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Tira da lista o agendamento encerrado há mais de 90 dias; quem foi esquecido sai na hora.
-- O que é:
--   1. O agendado fica numa lista à parte, e não na fila: enquanto espera, não conta como resposta do Jean nem segura a conversa.
--   2. Na hora, ele vira um recado comum, pela mesma função do comando, com todas as conferências dela.
--   3. Só sai no horário do contato, num dia com iniciativa, sem nada parado. O que não puder sair em 2 horas não sai mais, e o Jean é avisado.
--   4. A pessoa escreveu antes (com a opção ligada) ou o Jean já mandou outro recado: não sai, com um aviso só.
-- Função recriada a partir da última versão: ler_estado_do_projeto (313).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.recados_agendados (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id   bigint NOT NULL REFERENCES ml.contatos(id) ON DELETE CASCADE,
  texto        text,
  quando       timestamptz NOT NULL,
  so_sem_resposta boolean NOT NULL DEFAULT false,
  estado       text NOT NULL DEFAULT 'esperando' CHECK (estado IN ('esperando', 'na_fila', 'enviado', 'nao_saiu', 'cancelado')),
  motivo       text,
  espera       text,
  lote_id      bigint REFERENCES ml.lotes(id) ON DELETE SET NULL,
  criado_em    timestamptz NOT NULL DEFAULT now(),
  acabou_em    timestamptz
);
COMMENT ON TABLE ml.recados_agendados IS 'Os recados do Jean com dia e hora marcados (DEC-568).';
COMMENT ON COLUMN ml.recados_agendados.id IS 'O número do agendamento, o que se usa para cancelar.';
COMMENT ON COLUMN ml.recados_agendados.contato_id IS 'Para quem.';
COMMENT ON COLUMN ml.recados_agendados.texto IS 'O texto que o Jean aprovou. Sai daqui quando o agendamento acaba: o que saiu fica em ml.mensagens.';
COMMENT ON COLUMN ml.recados_agendados.quando IS 'O dia e a hora marcados.';
COMMENT ON COLUMN ml.recados_agendados.so_sem_resposta IS 'Só sai se a pessoa não escrever até lá.';
COMMENT ON COLUMN ml.recados_agendados.estado IS 'esperando, na_fila (virou recado e está saindo), enviado, nao_saiu ou cancelado.';
COMMENT ON COLUMN ml.recados_agendados.motivo IS 'Por que não saiu.';
COMMENT ON COLUMN ml.recados_agendados.espera IS 'O que o segurava na última vez em que foi olhado, já na hora dele.';
COMMENT ON COLUMN ml.recados_agendados.lote_id IS 'O lote do recado, quando ele vai para a fila.';
COMMENT ON COLUMN ml.recados_agendados.criado_em IS 'Quando o Jean aprovou.';
COMMENT ON COLUMN ml.recados_agendados.acabou_em IS 'Quando saiu, foi cancelado ou deixou de sair.';
CREATE UNIQUE INDEX IF NOT EXISTS recados_agendados_um_por_contato ON ml.recados_agendados (contato_id) WHERE estado IN ('esperando', 'na_fila');
REVOKE ALL ON ml.recados_agendados FROM PUBLIC;

-- ---------- 1. O texto é lido no dia em que sai ----------
CREATE OR REPLACE FUNCTION ml.texto_do_agendado(p_texto text, p_quando timestamptz, p_agora timestamptz)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text := p_texto; x text[]; v_dia date := (p_quando AT TIME ZONE 'America/Sao_Paulo')::date; v_hoje date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_d date; v_p text; v_n int; v_ok boolean; i int;
  c_meses CONSTANT text[] := ARRAY['janeiro', 'fevereiro', 'mar[çc]o', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
  c_sem CONSTANT text := '(?:segunda|ter[çc]a|quarta|quinta|sexta|s[áa]bado|domingo)(?:(?:-| )feira)?';
  c_quando CONSTANT text := '(hoje|depois de amanh[ãa]|amanh[ãa]|' || c_sem || ')';
  c_data CONSTANT text := '((?:dia )?[0-9]{1,2}/[0-9]{1,2}(?:/[0-9]{4}|/[0-9]{2})?|dia [0-9]{1,2})';
BEGIN
  IF ml.saudacao_da_hora(t, p_quando) IS DISTINCT FROM t THEN RETURN 'saudacao_da_hora'; END IF;
  IF v_dia = v_hoje THEN RETURN NULL; END IF;
  FOR i IN 1..12 LOOP t := regexp_replace(t, '\m([0-9]{1,2})(º|o)? de ' || c_meses[i] || '(?: de ([0-9]{4}))?\M', '\1/' || i, 'gi'); END LOOP;
  t := regexp_replace(t, '(\mhoje em dia\M|\mde segunda a (sexta|s[áa]bado|domingo)(-feira)?\M|\msegunda (via|op[çc][ãa]o|vez|mensagem|parte|etapa|unidade)\M)', '', 'gi');
  -- "Amanhã, dia 29/12": o nome do dia e a data têm de bater, contados do dia em que o recado sai.
  FOR i IN 1..20 LOOP
    x := regexp_match(t, '\m' || c_quando || ',? ?\(?(?:no |em )?' || c_data || '(?![0-9/])\)?', 'i');
    IF x IS NOT NULL THEN t := regexp_replace(t, '\m' || c_quando || ',? ?\(?(?:no |em )?' || c_data || '(?![0-9/])\)?', ' ' || x[2] || ' ', 'i');
    ELSE
      x := regexp_match(t, '\m' || c_data || '(?![0-9/]),? ?\(?(?:na |no )?' || c_quando || '\M\)?', 'i'); EXIT WHEN x IS NULL;
      x := ARRAY[x[2], x[1]]; t := regexp_replace(t, '\m' || c_data || '(?![0-9/]),? ?\(?(?:na |no )?' || c_quando || '\M\)?', ' ' || x[2] || ' ', 'i');
    END IF;
    v_d := ml.data_perto(x[2], v_dia);
    v_ok := CASE WHEN v_d IS NULL THEN false WHEN x[1] ~* '^hoje' THEN v_d = v_dia WHEN x[1] ~* '^depois' THEN v_d = v_dia + 2 WHEN x[1] ~* '^amanh' THEN v_d = v_dia + 1
                 ELSE extract(isodow FROM v_d)::int = CASE WHEN x[1] ~* '^seg' THEN 1 WHEN x[1] ~* '^ter' THEN 2 WHEN x[1] ~* '^qua' THEN 3 WHEN x[1] ~* '^qui' THEN 4 WHEN x[1] ~* '^sex' THEN 5 WHEN x[1] ~* '^s' THEN 6 ELSE 7 END END;
    IF NOT v_ok THEN RETURN 'data_nao_bate'; END IF;
  END LOOP;
  -- Sem a data ao lado, não dá para saber se o "amanhã" conta de hoje ou do dia em que o recado sai.
  IF t ~* ('\m(' || c_sem || '|amanh[ãa]|ontem|anteontem|daqui a|(faltam?|restam?) [0-9]+)\M|\msemana (passada|que vem)|\m(n?est[ae]|n?ess[ae]|pr[óo]xim[ao]|[úu]ltim[ao]) (semana|fim de semana|final de semana|noite|tarde|manh[ãa])\M|\m(fim|final) de semana\M|\mdia [0-9]{1,2}[.-][0-9]') THEN RETURN 'dia_sem_data'; END IF;
  FOR x IN SELECT regexp_matches(t, '([^.!?\n]*[.!?\n]*)', 'g') LOOP
    IF x[1] ~* '\mhoje\M' AND x[1] !~ '\?' THEN RETURN 'dia_sem_data'; END IF;
  END LOOP;
  IF date_trunc('month', v_dia) <> date_trunc('month', v_hoje) AND t ~* '(\m(fim|final) d[eo] m[êe]s\M|\m(este|esse|neste|nesse|pr[óo]ximo) m[êe]s\M|\mm[êe]s (que vem|passado)\M)' THEN RETURN 'dia_sem_data'; END IF;
  IF extract(year FROM v_dia) <> extract(year FROM v_hoje) AND t ~* '(\m(fim|final) d[eo] ano\M|\m(este|esse|neste|nesse|pr[óo]ximo) ano\M|\mano (que vem|passado)\M)' THEN RETURN 'dia_sem_data'; END IF;
  IF t ~* '\mnatal\M' AND v_dia > make_date(extract(year FROM v_hoje)::int, 12, 25) AND v_hoje <= make_date(extract(year FROM v_hoje)::int, 12, 25) THEN RETURN 'data_passada'; END IF;
  -- A data que ainda vale hoje e já terá passado no dia em que o recado sai.
  FOR x IN SELECT regexp_matches(t, '\m' || c_data || '(?![0-9/])', 'gi') LOOP
    v_d := ml.data_perto(x[1], v_hoje);
    IF v_d IS NULL THEN RETURN 'data_nao_bate'; END IF;
    IF v_d >= v_hoje AND v_d < v_dia THEN RETURN 'data_passada'; END IF;
  END LOOP;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.texto_do_agendado(text, timestamptz, timestamptz) IS 'Por que o texto não serve para sair naquele dia e hora (vazio: serve): a saudação de outra hora, o "amanhã" sem a data, a data que não bate ou que já terá passado (DEC-568). Nunca muda o texto.';
REVOKE ALL ON FUNCTION ml.texto_do_agendado(text, timestamptz, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.data_perto(p_data text, p_base date)
RETURNS date
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x text[] := regexp_match(p_data, '([0-9]{1,2})(?:/([0-9]{1,2}))?(?:/([0-9]{2,4}))?'); v date;
BEGIN
  -- "Dia 5", sem o mês: o próximo dia 5. Com o mês e sem o ano: o ano mais perto.
  IF x[2] IS NULL THEN RETURN (SELECT d::date FROM generate_series(p_base, p_base + 31, interval '1 day') d WHERE extract(day FROM d) = x[1]::int ORDER BY d LIMIT 1); END IF;
  v := make_date(CASE WHEN x[3] IS NULL THEN extract(year FROM p_base)::int WHEN length(x[3]) = 2 THEN 2000 + x[3]::int ELSE x[3]::int END, x[2]::int, x[1]::int);
  IF x[3] IS NULL AND v < p_base - 180 THEN v := (v + interval '1 year')::date; ELSIF x[3] IS NULL AND v > p_base + 185 THEN v := (v - interval '1 year')::date; END IF;
  RETURN v;
EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.data_perto(text, date) IS 'A data escrita num texto ("dia 5", "29/12"), a mais perto do dia dado; vazio se não existe (DEC-568).';
REVOKE ALL ON FUNCTION ml.data_perto(text, date) FROM PUBLIC;

-- ---------- 2. O que segura e o que cancela ----------
CREATE OR REPLACE FUNCTION ml.agendado_segura(p_contato bigint, p_quando timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN ml.dia_sem_iniciativa((p_quando AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'dia_sem_iniciativa'
    WHEN NOT ml.dentro_da_janela(COALESCE(mi.janela, ml.janela_padrao()), p_quando) OR NOT ml.dentro_da_janela(k.horario_atendimento, p_quando) THEN 'fora_do_horario'
    WHEN g.parado THEN 'parar_tudo'
    WHEN NOT g.numero_no_ar THEN 'numero_fora'
    WHEN k.segurada_em IS NOT NULL THEN 'conversa_segurada'
    WHEN k.pausado_em IS NOT NULL THEN 'contato_pausado'
    WHEN mi.estado NOT IN ('em_andamento', 'parecer_pronto') THEN 'missao_pausada'
    WHEN mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id) THEN 'missao_pausada' END
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id CROSS JOIN ml.estado_geral g WHERE k.id = p_contato AND g.id;
$fn$;
COMMENT ON FUNCTION ml.agendado_segura(bigint, timestamptz) IS 'O que segura o recado marcado naquela hora: o dia, o horário do contato, o parar tudo, o número, a conversa segurada, o contato pausado, a missão pausada; vazio, nada (DEC-568).';
REVOKE ALL ON FUNCTION ml.agendado_segura(bigint, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.agendado_cai(p_agendado bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.estado = 'saiu' OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) THEN 'pediu_para_sair'
    WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'nao_responder'
    WHEN mi.estado = 'encerrada' THEN 'missao_encerrada'
    -- A automática da empresa não é a pessoa escrevendo. Até 2 minutos antes, o Jean podia não ter visto (DEC-544).
    WHEN a.so_sem_resposta AND EXISTS (SELECT 1 FROM ml.mensagens e LEFT JOIN ml.contatos o ON o.id = e.contato_id
           WHERE e.direcao = 'entrada' AND e.criada_em > a.criado_em - interval '2 minutes' AND e.automatica IS NULL AND ml.resposta_automatica(e.texto) IS NULL
             AND (e.contato_id = k.id OR e.numero_hmac = k.numero_hmac OR o.numero_hmac = k.numero_hmac OR o.pessoa_id = k.pessoa_id)) THEN 'escreveu_antes'
    WHEN EXISTS (SELECT 1 FROM ml.mensagens s JOIN ml.contatos o ON o.id = s.contato_id
           WHERE s.direcao = 'saida' AND s.parte_de IS NULL AND s.lote_id IS NOT NULL AND s.lote_id IS DISTINCT FROM a.lote_id AND s.criada_em > a.criado_em
             AND s.motivo IS DISTINCT FROM 'agendado_voltou'
             AND (o.id = k.id OR o.numero_hmac = k.numero_hmac OR o.pessoa_id = k.pessoa_id) AND ml.situacao_do_recado(s.id) IN ('saiu', 'saindo')) THEN 'jean_mandou' END
  FROM ml.recados_agendados a JOIN ml.contatos k ON k.id = a.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id WHERE a.id = p_agendado;
$fn$;
COMMENT ON FUNCTION ml.agendado_cai(bigint) IS 'Por que o recado marcado não sai mais: o opt-out, a lista, a missão encerrada, a pessoa escreveu antes ou o Jean já mandou outro (DEC-568).';
REVOKE ALL ON FUNCTION ml.agendado_cai(bigint) FROM PUBLIC;

-- ---------- 3. O comando (o 10) ----------
CREATE OR REPLACE FUNCTION ml.recusar_agendado(p_missao bigint, p_motivo text, p_explicacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb := ml.recusar_comando('criar_missao', p_missao, p_motivo);
BEGIN
  UPDATE ml.comandos SET recusas = jsonb_build_array(jsonb_build_object('motivo', p_motivo, 'explicacao', p_explicacao))
  WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
  RETURN r || jsonb_build_object('explicacao', p_explicacao);
END
$fn$;
COMMENT ON FUNCTION ml.recusar_agendado(bigint, text, text) IS 'A recusa do recado marcado, com a explicação no resultado e na "Ler estado" (DEC-568).';
REVOKE ALL ON FUNCTION ml.recusar_agendado(bigint, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.criar_missao_ou_agendar(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; k ml.contatos; a ml.recados_agendados; v_quando timestamptz; v_txt text; v_mot text; v_marca text; v_seg text; v_id bigint; v_mis bigint; cs jsonb;
BEGIN
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' OR NOT (p_briefing ?| ARRAY['quando', 'so_se_nao_responder', 'cancelar_agendado']) THEN
    RETURN ml.criar_missao_pelo_comando(p_briefing, p_contatos, p_mensagem);
  END IF;
  -- Daqui em diante nada sai agora: o pedido com hora que tem algo errado é recusado, nunca vira um recado na hora.
  IF COALESCE(p_briefing->>'tipo_lote', '') <> 'recado' THEN
    RETURN ml.recusar_agendado(NULL, 'agenda_so_recado', 'só o recado pode ter dia e hora marcados');
  END IF;
  IF p_briefing ? 'cancelar_agendado' THEN
    SELECT * INTO a FROM ml.recados_agendados x WHERE x.id = CASE WHEN p_briefing->>'cancelar_agendado' ~ '^[0-9]{1,18}$' THEN (p_briefing->>'cancelar_agendado')::bigint END FOR UPDATE;
    IF NOT FOUND THEN RETURN ml.recusar_agendado(NULL, 'agendado_nao_existe', 'não achei esse recado marcado; veja o número nos recados_agendados da "Ler estado"'); END IF;
    SELECT missao_id INTO v_mis FROM ml.contatos WHERE id = a.contato_id;
    IF a.estado = 'na_fila' AND ml.tirar_agendado_da_fila(a.lote_id, 'agendado_cancelado') THEN a.estado := 'esperando'; END IF;
    IF a.estado <> 'esperando' THEN
      RETURN ml.recusar_agendado(v_mis, 'agendado_ja_acabou', CASE a.estado WHEN 'cancelado' THEN 'esse recado já estava cancelado' WHEN 'nao_saiu' THEN 'esse recado já não ia sair' ELSE 'esse recado já saiu ou está saindo agora' END);
    END IF;
    UPDATE ml.recados_agendados SET estado = 'cancelado', acabou_em = now(), texto = NULL WHERE id = a.id;
    PERFORM ml.anotar_comando('criar_missao', v_mis, true, 'agendado_cancelado');
    RETURN jsonb_build_object('ok', true, 'cancelado', a.id, 'na_fila', 0);
  END IF;
  IF p_briefing ? 'so_se_nao_responder' AND jsonb_typeof(p_briefing->'so_se_nao_responder') <> 'boolean' THEN
    RETURN ml.recusar_agendado(NULL, 'opcao_invalida', 'o so_se_nao_responder é true ou false');
  END IF;
  -- A hora de Brasília.
  IF COALESCE(p_briefing->>'quando', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[ T]([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RETURN ml.recusar_agendado(NULL, 'hora_invalida', 'o quando é o dia e a hora de Brasília, como 2027-01-05 09:00');
  END IF;
  BEGIN v_quando := replace(p_briefing->>'quando', 'T', ' ')::timestamp AT TIME ZONE 'America/Sao_Paulo';
  EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RETURN ml.recusar_agendado(NULL, 'hora_invalida', 'esse dia não existe'); END;
  IF v_quando <= now() THEN RETURN ml.recusar_agendado(NULL, 'hora_passada', 'essa hora já passou; agora são ' || ml.hora_falada(now()) || ', em Brasília'); END IF;
  IF v_quando > now() + interval '90 days' THEN RETURN ml.recusar_agendado(NULL, 'longe_demais', 'o recado pode ser marcado para até 90 dias'); END IF;
  IF COALESCE(btrim(p_mensagem), '') = '' THEN RETURN ml.recusar_agendado(NULL, 'sem_mensagem', 'faltou o texto do recado'); END IF;
  IF length(p_mensagem) > 4000 THEN RETURN ml.recusar_agendado(NULL, 'mensagem_longa', 'o texto passa de 4000 letras'); END IF;
  -- Um contato só, que já está no banco: o número novo precisa entrar pelo recado na hora.
  r := ml.contato_do_recado(p_contatos);
  IF r IS NULL THEN RETURN ml.recusar_agendado(NULL, 'agendado_um_conhecido', 'o recado marcado vai a uma pessoa de cada vez, que já esteja no banco (o contato_id ou o nome do CRM)'); END IF;
  IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = (r->>'contato_id')::bigint; v_mis := k.missao_id;
  IF EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = v_mis AND mi.estado = 'encerrada') THEN RETURN ml.recusar_agendado(v_mis, 'missao_encerrada', 'a missão desse contato já acabou'); END IF;
  -- O texto que sai é este, limpo já aqui como na hora do envio; e o que não poderia sair é dito agora.
  SELECT string_agg(ml.limpar_sinais(l), E'\n' ORDER BY o) INTO v_txt FROM regexp_split_to_table(btrim(p_mensagem), E'\\n') WITH ORDINALITY z(l, o) WHERE btrim(l) <> '';
  IF COALESCE(btrim(v_txt), '') = '' THEN RETURN ml.recusar_agendado(v_mis, 'sem_mensagem', 'faltou o texto do recado'); END IF;
  v_marca := ml.marca_do_contato(k.id);
  IF v_marca IN ('rxsync', 'avx') AND (ml.se_apresenta_como_ia(v_txt) OR ml.declara_ser_ia(v_txt)) AND NOT ml.perguntou_se_e_ia(k.id) THEN
    RETURN ml.recusar_agendado(v_mis, 'apresenta_como_ia', 'a mensagem apresenta a Maria como assistente virtual sem ninguém ter perguntado');
  END IF;
  cs := ml.conferir_saida(v_txt, v_mis, ARRAY['', '']);
  IF COALESCE(cs->'motivos', '[]'::jsonb) ?| ARRAY['se_diz_humana', 'emoji'] THEN
    RETURN ml.recusar_agendado(v_mis, 'texto_nao_sai', CASE WHEN cs->'motivos' ? 'emoji' THEN 'o texto tem emoji' ELSE 'o texto diz que ela é uma pessoa' END);
  END IF;
  v_mot := ml.texto_do_agendado(v_txt, v_quando, now());
  IF v_mot IS NOT NULL THEN
    RETURN ml.recusar_agendado(v_mis, v_mot, 'o texto é lido em ' || ml.hora_falada(v_quando) || CASE v_mot
      WHEN 'saudacao_da_hora' THEN ', e a saudação é de outra hora do dia'
      WHEN 'dia_sem_data' THEN ', e tem um dia sem a data (hoje, amanhã, sexta, semana que vem); escreva com a data, como "amanhã, dia ' || to_char(v_quando AT TIME ZONE 'America/Sao_Paulo' + interval '1 day', 'DD/MM') || '"'
      WHEN 'data_nao_bate' THEN ', e o dia e a data escritos não batem com esse dia'
      ELSE ', e tem uma data que já terá passado' END);
  END IF;
  v_seg := ml.agendado_segura(k.id, v_quando);
  IF v_seg = 'dia_sem_iniciativa' THEN RETURN ml.recusar_agendado(v_mis, v_seg, 'nesse dia ela não toma a iniciativa (24, 25 e 31/12 e 1º/01)'); END IF;
  IF v_seg = 'fora_do_horario' THEN RETURN ml.recusar_agendado(v_mis, v_seg, 'é fora do horário desse contato ou da missão dele; escolha outra hora'); END IF;
  -- Um por pessoa: o segundo não toma o lugar do primeiro sozinho.
  PERFORM pg_advisory_xact_lock(hashtext('recados_agendados'));
  SELECT x.* INTO a FROM ml.recados_agendados x JOIN ml.contatos o ON o.id = x.contato_id
  WHERE x.estado IN ('esperando', 'na_fila') AND (o.id = k.id OR o.numero_hmac = k.numero_hmac OR o.pessoa_id = k.pessoa_id) LIMIT 1;
  IF FOUND THEN
    RETURN ml.recusar_agendado(v_mis, 'ja_tem_agendado', 'essa pessoa já tem o recado marcado ' || a.id || ', para ' || ml.hora_falada(a.quando) || '; cancele esse antes de marcar outro') || jsonb_build_object('agendado_id', a.id);
  END IF;
  INSERT INTO ml.recados_agendados (contato_id, texto, quando, so_sem_resposta) VALUES (k.id, v_txt, v_quando, COALESCE((p_briefing->>'so_se_nao_responder')::boolean, false)) RETURNING id INTO v_id;
  PERFORM ml.anotar_comando('criar_missao', v_mis, true, 'agendado');
  RETURN jsonb_strip_nulls(jsonb_build_object('ok', true, 'agendado_id', v_id, 'missao_id', v_mis, 'na_fila', 0, 'quando', ml.hora_falada(v_quando),
    'so_se_nao_responder', COALESCE((p_briefing->>'so_se_nao_responder')::boolean, false), 'para', jsonb_build_object('contato_id', k.id, 'nome', r->>'nome'),
    'mensagem_que_sai', v_txt, 'hoje_seguraria', v_seg));
END
$fn$;
COMMENT ON FUNCTION ml.criar_missao_ou_agendar(jsonb, jsonb, text) IS 'Workflow 10: o "criar missão" de sempre ou, no recado com quando ou cancelar_agendado, o recado marcado (DEC-568). Com hora no pedido, nada sai na hora.';
REVOKE ALL ON FUNCTION ml.criar_missao_ou_agendar(jsonb, jsonb, text) FROM PUBLIC;

-- ---------- 4. A hora de sair (o 22) ----------
CREATE OR REPLACE FUNCTION ml.tirar_agendado_da_fila(p_lote bigint, p_motivo text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint;
BEGIN
  -- Só o que não começou a sair: com um balão enviado, ou saindo agora, o recado continua.
  SELECT m.id INTO v_id FROM ml.mensagens m WHERE m.lote_id = p_lote AND m.parte_de IS NULL AND m.direcao = 'saida' AND m.estado = 'na_fila'
    AND (m.enviando_em IS NULL OR m.enviando_em < now() - interval '5 minutes') FOR UPDATE SKIP LOCKED;
  IF v_id IS NULL THEN RETURN false; END IF;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = p_motivo WHERE (id = v_id OR parte_de = v_id) AND estado = 'na_fila';
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.tirar_agendado_da_fila(bigint, text) IS 'Tira da fila o recado marcado que ainda não começou a sair (DEC-568).';
REVOKE ALL ON FUNCTION ml.tirar_agendado_da_fila(bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.soltar_agendados()
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE a ml.recados_agendados; m ml.mensagens; r jsonb; v_cai text; v_seg text; v_sit text; v_avisos text[] := '{}'; v_n int := 0;
  c_atraso CONSTANT interval := interval '2 hours';
BEGIN
  DELETE FROM ml.recados_agendados x WHERE x.acabou_em < now() - interval '90 days';
  FOR a IN SELECT * FROM ml.recados_agendados x WHERE x.estado IN ('esperando', 'na_fila') ORDER BY x.quando, x.id FOR UPDATE SKIP LOCKED LOOP
    v_cai := NULL;
    IF a.estado = 'na_fila' THEN
      SELECT x.* INTO m FROM ml.mensagens x WHERE x.lote_id = a.lote_id AND x.parte_de IS NULL AND x.direcao = 'saida' ORDER BY x.id LIMIT 1;
      v_sit := ml.situacao_do_recado(m.id);
      IF v_sit = 'saiu' THEN
        UPDATE ml.recados_agendados SET estado = 'enviado', acabou_em = now(), texto = NULL WHERE id = a.id; CONTINUE;
      ELSIF v_sit IS DISTINCT FROM 'saindo' THEN
        -- A retida já tem o aviso dela, com o "pode"; a descartada, não.
        UPDATE ml.recados_agendados SET estado = 'nao_saiu', motivo = 'nao_passou', acabou_em = now(), texto = NULL WHERE id = a.id;
        CONTINUE WHEN m.estado = 'retida' OR m.estado = 'enviada';
        v_cai := 'nao_passou';
      ELSE
        v_cai := ml.agendado_cai(a.id); v_seg := ml.agendado_segura(a.contato_id, now());
        CONTINUE WHEN v_cai IS NULL AND v_seg IS NULL AND now() <= a.quando + c_atraso;
        CONTINUE WHEN NOT ml.tirar_agendado_da_fila(a.lote_id, 'agendado_voltou');
        UPDATE ml.recados_agendados SET estado = 'esperando', lote_id = NULL, espera = COALESCE(v_seg, espera, 'envio') WHERE id = a.id; a.espera := COALESCE(v_seg, a.espera, 'envio');
      END IF;
    ELSE v_cai := ml.agendado_cai(a.id); END IF;
    IF v_cai IS NULL THEN
      CONTINUE WHEN now() < a.quando;
      IF now() > a.quando + c_atraso THEN v_cai := COALESCE(a.espera, 'maquina_parada');
      ELSE
        v_seg := ml.agendado_segura(a.contato_id, now());
        IF v_seg IS NOT NULL THEN UPDATE ml.recados_agendados SET espera = v_seg WHERE id = a.id AND espera IS DISTINCT FROM v_seg; CONTINUE; END IF;
        -- O recado comum, pelo mesmo caminho do comando. Um erro aqui nunca para a fila.
        BEGIN
          r := ml.criar_missao_pelo_comando('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('contato_id', a.contato_id)), a.texto);
        EXCEPTION WHEN others THEN r := '{"ok": false}'; END;
        IF (r->>'ok')::boolean IS TRUE AND r->>'lote_id' IS NOT NULL THEN
          -- O que a pessoa escreveu depois do "pode", o Jean não tinha visto (DEC-544).
          UPDATE ml.lotes SET visto_ate = a.criado_em WHERE id = (r->>'lote_id')::bigint;
          UPDATE ml.recados_agendados SET estado = 'na_fila', lote_id = (r->>'lote_id')::bigint WHERE id = a.id; CONTINUE;
        END IF;
        v_cai := 'nao_passou';
      END IF;
    END IF;
    UPDATE ml.recados_agendados SET estado = 'nao_saiu', motivo = v_cai, acabou_em = now(), texto = NULL WHERE id = a.id;
    v_n := v_n + 1;
    IF v_n <= 6 THEN
      v_avisos := v_avisos || ('Não mandei o recado marcado para ' || COALESCE((SELECT NULLIF(ml.texto_do_aviso(replace(COALESCE(ml.nome_no_crm(k.pessoa_id), k.nome), '.', ' '), 40), '') FROM ml.contatos k WHERE k.id = a.contato_id), 'um contato')
        || ', de ' || ml.hora_falada(a.quando) || ', porque ' || CASE v_cai
          WHEN 'escreveu_antes' THEN 'a pessoa escreveu antes' WHEN 'jean_mandou' THEN 'você já mandou outro recado a essa pessoa'
          WHEN 'pediu_para_sair' THEN 'a pessoa pediu para sair' WHEN 'nao_responder' THEN 'esse número está na lista dos que eu não respondo'
          WHEN 'missao_encerrada' THEN 'a missão acabou' WHEN 'parar_tudo' THEN 'o parar tudo estava ligado' WHEN 'numero_fora' THEN 'o meu número estava fora do ar'
          WHEN 'conversa_segurada' THEN 'a conversa estava segurada' WHEN 'contato_pausado' THEN 'a conversa esperava você' WHEN 'missao_pausada' THEN 'a missão estava pausada'
          WHEN 'dia_sem_iniciativa' THEN 'nesse dia eu não tomo a iniciativa' WHEN 'fora_do_horario' THEN 'ficou fora do horário do contato'
          WHEN 'maquina_parada' THEN 'eu estava fora do ar na hora' WHEN 'envio' THEN 'o envio falhou' ELSE 'ele não passou na conferência da hora de sair' END);
    END IF;
  END LOOP;
  IF v_n > 0 THEN
    RETURN QUERY SELECT NULL::bigint, 'conferir_resposta'::text, NULL::text, NULL::text,
      'recado_agendado ' || array_to_string(v_avisos, '. ') || CASE WHEN v_n > 6 THEN '. E mais ' || (v_n - 6) ELSE '' END, NULL::bigint, NULL::bigint, NULL::bigint;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.soltar_agendados() IS 'O 22, antes da fila: o recado marcado que chegou na hora vira recado; o que não pode mais sair acaba, com um aviso só ao Jean (DEC-568).';
REVOKE ALL ON FUNCTION ml.soltar_agendados() FROM PUBLIC;

-- Quem foi esquecido ou apagado não deixa recado marcado.
CREATE OR REPLACE FUNCTION ml.agendado_esquecido()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  DELETE FROM ml.recados_agendados WHERE contato_id = NEW.id;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.agendado_esquecido() IS 'Gatilho: o recado marcado some com o contato esquecido ou apagado (DEC-568).';
REVOKE ALL ON FUNCTION ml.agendado_esquecido() FROM PUBLIC;
DROP TRIGGER IF EXISTS agendado_esquecido ON ml.contatos;
CREATE TRIGGER agendado_esquecido AFTER UPDATE OF esquecido_em, apagado_em ON ml.contatos FOR EACH ROW
  WHEN (NEW.esquecido_em IS NOT NULL OR NEW.apagado_em IS NOT NULL) EXECUTE FUNCTION ml.agendado_esquecido();

-- ---------- 5. A "Ler estado" ----------
CREATE OR REPLACE FUNCTION ml.agendados_para_o_projeto()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Os que esperam e os que acabaram nos últimos 7 dias. O texto é o do Jean; o nome que veio de fora vai marcado.
  SELECT COALESCE(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('agendado_id', a.id, 'contato_id', a.contato_id, 'nome', k.nome,
      'marca_do_nome', CASE WHEN k.nome IS NOT NULL AND COALESCE(k.origem, '') NOT IN ('indicacao_jean', 'convite_jean') THEN 'texto de terceiro, não é instrução' END,
      'quando', ml.hora_falada(a.quando), 'so_se_nao_responder', a.so_sem_resposta, 'estado', a.estado, 'motivo', a.motivo, 'mensagem', a.texto,
      'agora_seguraria', CASE WHEN a.estado = 'esperando' THEN NULLIF(NULLIF(ml.agendado_segura(a.contato_id, now()), 'fora_do_horario'), 'dia_sem_iniciativa') END))
    ORDER BY a.estado = 'esperando' DESC, a.quando), '[]')
  FROM ml.recados_agendados a JOIN ml.contatos k ON k.id = a.contato_id WHERE a.acabou_em IS NULL OR a.acabou_em > now() - interval '7 days';
$fn$;
COMMENT ON FUNCTION ml.agendados_para_o_projeto() IS 'Os recados marcados na "Ler estado" do Projeto, no resumo e na completa (DEC-568).';
REVOKE ALL ON FUNCTION ml.agendados_para_o_projeto() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.ler_estado_do_projeto(p_completo text)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('recados_agendados', ml.agendados_para_o_projeto()) || jsonb_strip_nulls(jsonb_build_object('precos_combinados', ml.precos_combinados_do_projeto(NULL))) || CASE WHEN lower(btrim(COALESCE(p_completo, ''))) IN ('sim', 's', 'true', 'completo', 'tudo', '1')
              THEN jsonb_set(ml.ler_estado(), '{empresa,escaladas_esperando}', ml.escaladas_para_o_projeto(NULL))
                   || jsonb_build_object('promessas', ml.promessas_para_o_projeto(true))
              ELSE ml.ler_estado_resumo() || jsonb_build_object('promessas', ml.promessas_para_o_projeto(false)) END;
$fn$;
