-- 280_textos_fixos_da_rxsync.sql — Os textos que o Jean aprovou para os leads quentes da RXSync saem palavra por palavra,
-- num balão, sem a IA (DEC-531; trava 163; seção 3.30 de docs/fluxo/negocios.md).
-- Quem usa: o 93, de minuto em minuto (a ml.textos_fixos_a_enfileirar); o 97 (a ml.estado_rxsync_resultado).
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE e o touch point que não muda se já existe).
-- Apaga dado: não. Muda dado de produção: não. Nada sai no Merge.
-- O que é: tudo só com o touch point `rxsync.textos_fixos`, que nasce construído e desligado (trava 87).
--   1. Os quatro momentos: o mini teste, o cadastro parado no meio, a conta pronta sem o WhatsApp e o teste acabando. O
--      gatilho zz_texto_fixo da ml.retomadas marca a vez que abre com ele ligado; a que já estava aberta segue como antes.
--   2. A vez marcada sai do caminho da IA: o proximo_em dela fica no infinito, e a hora mora na texto_fixo_em. O que para
--      uma vez (o "pare", a resposta, a reunião, o prazo, o touch point) continua o mesmo.
--   3. No lugar das boas-vindas e do aviso de conta parada, um texto só: a ficha concluída não abre mais as boas-vindas,
--      e quem recebeu o da conta sem o WhatsApp não recebe o aviso do 3º dia.
--   4. O horário: dia útil, das 8h às 18h de Brasília, fora os feriados e 24, 25 e 31/12 e 1º/01. O que ficou na fila
--      além dele volta a esperar.
--   5. A saudação da hora do envio reconhece o nome entre o "Oi" e o "boa tarde" (a ml.saudacao_da_hora do sql/264).
-- Funções recriadas a partir da última versão: saudacao_da_hora (264), detalhe_do_caso (081), estado_rxsync_resultado (205)
--   e vez_no_lead (086).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O touch point e as colunas ----------
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('rxsync.textos_fixos', 'rxsync', 'mandar os textos aprovados pelo Jean no mini teste, no cadastro parado, na conta sem WhatsApp e no fim do teste, sem a IA (DEC-531)', false, true, 39)
ON CONFLICT (nome) DO NOTHING;

ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS texto_fixo text
  CHECK (texto_fixo IN ('mini_teste', 'cadastro_parado', 'conta_sem_whatsapp', 'teste_acabando'));
ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS texto_fixo_em timestamptz;
ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS texto_fixo_mensagem bigint REFERENCES ml.mensagens (id) ON DELETE SET NULL;
COMMENT ON COLUMN ml.retomadas.texto_fixo IS 'O momento cujo texto aprovado esta vez manda, sem a IA; vazio: a vez de sempre (DEC-531, trava 163).';
COMMENT ON COLUMN ml.retomadas.texto_fixo_em IS 'Desde quando o texto aprovado pode sair (DEC-531).';
COMMENT ON COLUMN ml.retomadas.texto_fixo_mensagem IS 'A mensagem com o texto aprovado que foi à fila (DEC-531).';
CREATE INDEX IF NOT EXISTS retomadas_texto_fixo ON ml.retomadas (texto_fixo_em) WHERE texto_fixo IS NOT NULL;

ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_estado_rxsync_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_estado_rxsync_check
  CHECK (estado_rxsync IN ('esperando', 'seguir', 'ja_tem', 'ja_saiu', 'ja_pagou', 'ja_voltou', 'fora_do_ar', 'sem_resposta', 'erro'));

-- ---------- 2. O horário, o nome e o texto ----------
CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(extract(isodow FROM l) < 6 AND extract(hour FROM l) >= 8 AND extract(hour FROM l) < 18
                  AND NOT ml.feriado_nacional(l::date) AND to_char(l, 'MM-DD') NOT IN ('12-24', '12-25', '12-31', '01-01'), false)
  FROM (SELECT p_quando AT TIME ZONE 'America/Sao_Paulo' AS l) x;
$fn$;
COMMENT ON FUNCTION ml.hora_do_texto_fixo(timestamptz) IS 'Se os textos aprovados podem sair: dia útil, das 8h às 18h de Brasília, fora os feriados nacionais e 24, 25 e 31/12 e 1º/01 (DEC-531, trava 163).';
REVOKE ALL ON FUNCTION ml.hora_do_texto_fixo(timestamptz) FROM PUBLIC;

-- O primeiro nome, ou vazio quando não parece nome de gente: a clínica, o cargo, o robô, a frase. Na dúvida, vazio.
CREATE OR REPLACE FUNCTION ml.nome_no_texto_fixo(p_nome text, p_empresa text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN COALESCE(n, '') = '' OR ml.nome_e_rotulo(p_nome) THEN ''
    -- O nome da clínica no campo do nome.
    WHEN COALESCE(e, '') <> '' AND (n = e OR replace(n, ' ', '') = replace(e, ' ', '')) THEN ''
    WHEN n ~ ('\m(clinic\w*|consultori\w*|odont\w*|dent\w*|sorri\w*|oral|ortodont\w*|implant\w*|estetic\w*|saude|bem estar|vida|corpo|mente|derm\w*|fisio\w*|psic\w*'
              || '|nutri\w*|medic\w*|hospital\w*|laborator\w*|instituto|centro|espaco|studio|estudio|grupo|equipe|empresa|ltda|me|eireli|cia|spa|care|center|clinic'
              || '|atend\w*|recepc\w*|secretari\w*|assistente\w*|virtual|robo|bot|chatbot|ia|sac|suporte|comercial|financeiro|adm|administra\w*|contato|agend\w*|oficial'
              || '|teste|test|cliente|paciente|dono|dona|proprietari\w*|responsavel|gerente|diretor\w*|rxsync)\M') THEN ''
    WHEN p !~ '^[A-Za-zÀ-ÖØ-öø-ÿ]{2,20}$' THEN ''
    -- Tudo em maiúsculas ou em minúsculas vira "Fulana"; os acentos vão à parte, porque o lower do banco no locale C não os muda.
    WHEN p !~ '[a-zà-öø-ÿ]' THEN left(p, 1) || translate(lower(substr(p, 2)), 'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ', 'áàâãäéèêëíìîïóòôõöúùûüçñ')
    WHEN p !~ '[A-ZÀ-ÖØ-Þ]' THEN translate(upper(left(p, 1)), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ') || substr(p, 2)
    ELSE p END
  FROM (SELECT n, e, (regexp_split_to_array(btrim(regexp_replace(btrim(COALESCE(p_nome, '')), '^((dr|dra|sr|sra|prof|profa)\.?|doutora?|senhora?)\s+', '', 'i')), '\s+'))[1] AS p
        FROM (SELECT ml.nome_para_juntar(p_nome) AS n, ml.nome_para_juntar(p_empresa) AS e) a) b;
$fn$;
COMMENT ON FUNCTION ml.nome_no_texto_fixo(text, text) IS 'O primeiro nome para o texto aprovado, sem o título; vazio se faltar ou parecer nome de clínica, de cargo ou de robô (DEC-531, trava 163).';
REVOKE ALL ON FUNCTION ml.nome_no_texto_fixo(text, text) FROM PUBLIC;

-- Os textos aprovados pelo Jean em 22/12/2026. Muda só por PR, com o texto novo aprovado por ele (trava 163).
CREATE OR REPLACE FUNCTION ml.texto_aprovado_do_momento(p_momento text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_momento
    WHEN 'mini_teste' THEN 'Oi, boa tarde, aqui é a Maria, da RXSync. Vi que você fez o teste no site, me conta como foi?'
    WHEN 'cadastro_parado' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Vi que você começou o cadastro no nosso site e não chegou a terminar. Ficou alguma dúvida em que eu possa ajudar?'
    WHEN 'conta_sem_whatsapp' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Sua conta tá pronta e falta conectar o WhatsApp da clínica. Quer que eu te passe o passo a passo por aqui?'
    WHEN 'teste_acabando' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Seu teste vai até [data] e nada é cobrado sozinho. Como foi a assistente com os pacientes até aqui?'
  END;
$fn$;
COMMENT ON FUNCTION ml.texto_aprovado_do_momento(text) IS 'O texto que o Jean aprovou para cada momento, com o [nome] e a [data] (DEC-531, trava 163). Só muda por PR.';
REVOKE ALL ON FUNCTION ml.texto_aprovado_do_momento(text) FROM PUBLIC;

-- Só mudam a saudação, o [nome] e a [data]; faltou a data que o texto pede, ou sobrou marcador, nada sai (nulo).
CREATE OR REPLACE FUNCTION ml.montar_texto_fixo(p_momento text, p_nome text, p_empresa text, p_data date, p_quando timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN t ~ '[][{}]' THEN NULL ELSE ml.saudacao_da_hora(t, p_quando) END
  FROM (SELECT replace(CASE WHEN n = '' THEN replace(b, ' [nome]', '') ELSE replace(b, '[nome]', n) END,
                       '[data]', COALESCE(to_char(p_data, 'DD/MM'), '[data]')) AS t
        FROM (SELECT ml.texto_aprovado_do_momento(p_momento) AS b, ml.nome_no_texto_fixo(p_nome, p_empresa) AS n) a) x;
$fn$;
COMMENT ON FUNCTION ml.montar_texto_fixo(text, text, text, date, timestamptz) IS 'O texto aprovado com a saudação da hora, o primeiro nome (some limpo se não houver) e a data; nulo se sobrar marcador (DEC-531, trava 163).';
REVOKE ALL ON FUNCTION ml.montar_texto_fixo(text, text, text, date, timestamptz) FROM PUBLIC;

-- A do sql/264, com um nome só entre o "Oi" e a saudação ("Oi Fulana, boa tarde").
CREATE OR REPLACE FUNCTION ml.saudacao_da_hora(p_texto text, p_quando timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN g[2] IS NULL OR lower(g[2]) = certa THEN p_texto
              ELSE g[1] || CASE WHEN left(g[2], 1) = upper(left(g[2], 1)) THEN upper(left(certa, 1)) || substr(certa, 2) ELSE certa END
                   || substr(p_texto, length(g[1]) + length(g[2]) + 1) END
  FROM (SELECT regexp_match(p_texto, '^(\s*(?:(?:oi|ol[áa]|opa|oie)(?:\s+[^\s,.!?]{2,20}(?=[,.!]))?[,.! ]+)?)(bom dia|boa tarde|boa noite)\M', 'i') AS g,
               CASE WHEN extract(hour FROM p_quando AT TIME ZONE 'America/Sao_Paulo') < 12 THEN 'bom dia'
                    WHEN extract(hour FROM p_quando AT TIME ZONE 'America/Sao_Paulo') < 18 THEN 'boa tarde' ELSE 'boa noite' END AS certa) x;
$fn$;
COMMENT ON FUNCTION ml.saudacao_da_hora(text, timestamptz) IS 'A saudação do começo pela hora de Brasília do envio (DEC-515), também com o primeiro nome entre o "Oi" e ela (DEC-531); o resto do texto fica igual.';
REVOKE ALL ON FUNCTION ml.saudacao_da_hora(text, timestamptz) FROM PUBLIC;

-- ---------- 3. O que a RXSync conta ----------
-- A do sql/081, com a etapa que a RXSync manda 1 hora depois da conta criada (conectar_whatsapp).
CREATE OR REPLACE FUNCTION ml.detalhe_do_caso(p_tipo text, p_dados jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE d jsonb := CASE WHEN jsonb_typeof(p_dados) = 'object' THEN p_dados ELSE '{}'::jsonb END; v jsonb := '{}'::jsonb;
  v_n text; v_x text;
BEGIN
  -- Os dias (parado, sem uso, de atraso): um número inteiro pequeno.
  FOREACH v_n IN ARRAY ARRAY['dias_parado', 'dias_sem_uso', 'dias'] LOOP
    IF (d->>v_n) ~ '^[0-9]{1,3}$' THEN v := v || jsonb_build_object(v_n, (d->>v_n)::integer); END IF;
  END LOOP;
  -- A etapa e o plano: o texto do cadastro do RXSync, sem acento e em minúsculas, só se estiver na lista fixa.
  v_x := lower(translate(btrim(COALESCE(d->>'etapa', '')), 'ãâáàçéêíóôõúÃÂÁÀÇÉÊÍÓÔÕÚ ', 'aaaaceeiooouaaaaceeiooou_'));
  IF v_x IN ('em_teste', 'aguardando_dados', 'em_implantacao', 'pago', 'conectar_whatsapp') THEN v := v || jsonb_build_object('etapa', v_x); END IF;
  v_x := lower(translate(btrim(COALESCE(d->>'plano', '')), 'ãâáàçéêíóôõúÃÂÁÀÇÉÊÍÓÔÕÚ ', 'aaaaceeiooouaaaaceeiooou_'));
  IF v_x IN ('essencial', 'gestao', 'enterprise') THEN v := v || jsonb_build_object('plano', v_x); END IF;
  -- O motivo escolhido numa lista: palavras curtas, sem número nem pontuação.
  IF (d->>'motivo_escolhido') ~ '^[a-z_]{1,40}$' THEN v := v || jsonb_build_object('motivo_escolhido', d->>'motivo_escolhido'); END IF;
  -- As datas: só a data, no formato do envelope.
  FOREACH v_n IN ARRAY ARRAY['termina_em', 'golive_em', 'caiu_em'] LOOP
    IF (d->>v_n) ~ '^\d{4}-\d{2}-\d{2}' THEN
      BEGIN
        v := v || jsonb_build_object(v_n, ((d->>v_n)::timestamptz)::text);
      EXCEPTION WHEN others THEN NULL;
      END;
    END IF;
  END LOOP;
  -- O link de pagamento, só na cobrança: https, sem espaço, curto (o endereço é conferido com o conhecimento no envio).
  IF p_tipo = 'cobranca.atrasada' AND (d->>'link_pagamento') ~ '^https://[A-Za-z0-9.-]+\.[a-z]{2,}(/[A-Za-z0-9/_.~%-]*)?$'
     AND length(d->>'link_pagamento') <= 200 THEN
    v := v || jsonb_build_object('link_pagamento', d->>'link_pagamento');
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.detalhe_do_caso(text, jsonb) IS 'Os campos fixos do evento da clínica que ficam no caso: os dias, a etapa (também a conectar_whatsapp, DEC-531) e o plano por lista fixa (como o RXSync manda, DEC-297), o motivo escolhido, as datas e o link de pagamento; o resto do "dados" nunca entra (trava 84, DEC-266).';
REVOKE ALL ON FUNCTION ml.detalhe_do_caso(text, jsonb) FROM PUBLIC;

-- A do sql/205, com o fim do teste de quem está com o WhatsApp fora do ar.
CREATE OR REPLACE FUNCTION ml.estado_rxsync_resultado(p_retomada bigint, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; v text;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND OR r.estado_rxsync IS DISTINCT FROM 'esperando' THEN RETURN 'ignorado'; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  v := CASE
    -- Só o papel 2 da RXSync (trava 82): outro contato nunca decide por aqui.
    WHEN k.id IS NULL OR k.marca IS DISTINCT FROM 'rxsync' OR k.papel_negocio IS DISTINCT FROM 2 THEN 'sem_resposta'
    -- A resposta certa: a clínica perguntada, por campos fixos e valores fixos. Nada do texto vira ordem.
    WHEN p_codigo = 200 AND jsonb_typeof(p_corpo) = 'object' AND p_corpo->>'tipo' = 'clinica' AND p_corpo->>'ref' = k.ref_externa THEN
      CASE WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' IN ('No ar', 'Aguardando dados', 'Em implantação') THEN 'ja_tem'
           WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' IN ('Cancelada', 'Dados apagados') THEN 'ja_saiu'
           -- O texto do fim do teste pergunta como foi a assistente: com o WhatsApp fora do ar agora, ele não sai (DEC-531).
           WHEN r.texto_fixo = 'teste_acabando' AND p_corpo->'whatsapp_conectado' = 'false'::jsonb THEN 'fora_do_ar'
           WHEN r.gatilho = 'cobranca.atrasada' AND p_corpo->>'cobranca' = 'em_dia' THEN 'ja_pagou'
           -- Só o booleano true; o texto "true", o nulo e o campo ausente seguem como hoje.
           WHEN r.gatilho = 'whatsapp.caiu' AND p_corpo->'whatsapp_conectado' = 'true'::jsonb THEN 'ja_voltou'
           ELSE 'seguir' END
    -- O 429, o 5xx (menos o 503) e a falta de resposta: de novo no minuto seguinte, até os 15 minutos.
    WHEN COALESCE(p_codigo, 0) = 0 OR p_codigo = 429 OR (p_codigo >= 500 AND p_codigo <> 503) THEN 'esperando'
    -- O 404 (a RXSync não conhece ou não é da Maria) e o 503 (desligada): segue como hoje, sem supor nada.
    WHEN p_codigo IN (404, 503) THEN 'sem_resposta'
    -- O 400, o 401 e a resposta fora do contrato: segue como hoje, e o 97 para com erro.
    ELSE 'erro' END;
  IF v = 'esperando' THEN RETURN 'tentar_de_novo'; END IF;
  IF v IN ('ja_tem', 'ja_saiu', 'ja_pagou', 'ja_voltou', 'fora_do_ar') THEN
    UPDATE ml.retomadas SET estado_rxsync = v, estado = 'parada', motivo = 'resolvido', acabou_em = now() WHERE id = r.id;
  ELSE
    UPDATE ml.retomadas SET estado_rxsync = v, proximo_em = LEAST(proximo_em, now()) WHERE id = r.id;
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.estado_rxsync_resultado(bigint, integer, jsonb) IS 'Workflow 97 (DEC-439, DEC-441, trava 132): decide o caso pela resposta da RXSync, por campos e valores fixos; nunca guarda a resposta. O texto aprovado do fim do teste também para com o WhatsApp fora do ar (DEC-531).';
REVOKE ALL ON FUNCTION ml.estado_rxsync_resultado(bigint, integer, jsonb) FROM PUBLIC;

-- A do sql/086: com o texto aprovado, uma vez só.
CREATE OR REPLACE FUNCTION ml.vez_no_lead(p_retomada bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_strip_nulls(jsonb_build_object('gatilho', r.gatilho,
           'vezes', CASE WHEN r.texto_fixo IS NOT NULL THEN 1 ELSE ml.vezes_do_caso(r.marca, r.gatilho) END,
           'espera', NOT k.ativo, 'cidade', r.detalhe->'cidade'))
  FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
  WHERE r.id = p_retomada AND r.estado IN ('esperando', 'ativa');
$fn$;
COMMENT ON FUNCTION ml.vez_no_lead(bigint) IS 'A vez da entrada no aviso do lead novo: o gatilho, as vezes (uma, com o texto aprovado, DEC-531), a espera e a cidade (DEC-285).';
REVOKE ALL ON FUNCTION ml.vez_no_lead(bigint) FROM PUBLIC;

-- ---------- 4. A vez que abre com o touch point ligado ----------
CREATE OR REPLACE FUNCTION ml.texto_fixo_da_vez()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_dias integer;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- A vez marcada nunca volta ao caminho da IA, venha a mudança de onde vier (o 97, por exemplo, solta a espera).
    IF NEW.texto_fixo IS NOT NULL THEN NEW.proximo_em := 'infinity'; END IF;
    RETURN NEW;
  END IF;
  IF NEW.marca <> 'rxsync' THEN RETURN NEW; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  -- A clínica entrou no ar: o texto que pede para conectar o WhatsApp não sai mais.
  IF NEW.gatilho = 'cliente.golive' THEN
    UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND r.texto_fixo = 'conta_sem_whatsapp' AND r.estado IN ('esperando', 'ativa') AND r.marca = NEW.marca
      AND (x.numero_hmac = k.numero_hmac OR x.ref_externa = k.ref_externa);
    RETURN NEW;
  END IF;
  IF NOT ml.touch_point_ligado('rxsync.textos_fixos') THEN RETURN NEW; END IF;
  -- As boas-vindas saíram: o texto da conta sem o WhatsApp vem 1 hora depois, se ela não conectou.
  IF NEW.gatilho = 'ficha.concluida' THEN RETURN NULL; END IF;
  IF NEW.gatilho = 'mini_teste.concluido' THEN
    -- Quem já criou a conta não recebe a pergunta do mini teste.
    IF EXISTS (SELECT 1 FROM ml.origens_do_contato o JOIN ml.contatos x ON x.id = o.contato_id
               WHERE o.marca = NEW.marca AND o.evento = 'ficha.concluida' AND x.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
    NEW.texto_fixo := 'mini_teste';
  ELSIF NEW.gatilho = 'ficha.iniciada' THEN
    NEW.texto_fixo := 'cadastro_parado';
  ELSIF NEW.gatilho = 'onboarding.parado' THEN
    IF NEW.detalhe->>'etapa' = 'conectar_whatsapp' THEN
      NEW.texto_fixo := 'conta_sem_whatsapp';
    ELSE
      -- O aviso do 3º dia de quem já recebeu (ou vai receber) o texto da conta sem o WhatsApp não sai em dobro. O do
      -- contrato parado (15 dias ou mais) e o de quem parou antes de conectar seguem como antes.
      v_dias := CASE WHEN NEW.detalhe->>'dias_parado' ~ '^[0-9]{1,3}$' THEN (NEW.detalhe->>'dias_parado')::integer ELSE 0 END;
      IF v_dias < 15 AND EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                                 WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.criada_em > now() - interval '30 days'
                                   AND (x.numero_hmac = k.numero_hmac OR x.ref_externa = k.ref_externa)) THEN RETURN NULL; END IF;
      RETURN NEW;
    END IF;
  ELSIF NEW.gatilho = 'teste.acabando' AND NEW.detalhe->>'termina_em' ~ '^\d{4}-\d{2}-\d{2}' THEN
    NEW.texto_fixo := 'teste_acabando';
  ELSE
    RETURN NEW;
  END IF;
  NEW.texto_fixo_em := COALESCE(NEW.comeca_em, now());
  NEW.proximo_em := 'infinity';
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.texto_fixo_da_vez() IS 'Gatilho da ml.retomadas (DEC-531, trava 163): com o rxsync.textos_fixos ligado, a vez que abre num dos quatro momentos manda o texto aprovado, fora do caminho da IA; as boas-vindas e o aviso repetido da conta parada não abrem.';
REVOKE ALL ON FUNCTION ml.texto_fixo_da_vez() FROM PUBLIC;
-- O nome começa com zz para rodar depois do estado_rxsync_antes e do vez_do_evento_atrasado.
DROP TRIGGER IF EXISTS zz_texto_fixo ON ml.retomadas;
CREATE TRIGGER zz_texto_fixo BEFORE INSERT OR UPDATE OF proximo_em ON ml.retomadas FOR EACH ROW EXECUTE FUNCTION ml.texto_fixo_da_vez();

-- ---------- 5. O texto vai à fila ----------
CREATE OR REPLACE FUNCTION ml.textos_fixos_a_enfileirar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; x record; k ml.contatos; mi ml.missoes; v_txt text; v_msg bigint; v_motivo text; n integer := 0; v_hora boolean; v_data date;
BEGIN
  v_hora := ml.hora_do_texto_fixo(now());
  -- O que foi à fila e não saiu: desligado, sai da fila e acaba; fora do horário, sai da fila e espera o próximo dia útil.
  FOR x IN
    SELECT r.id, r.texto_fixo_mensagem AS msg, NOT ml.touch_point_ligado('rxsync.textos_fixos') AS desligado
    FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem
    WHERE m.estado = 'na_fila' AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz
      AND (NOT v_hora OR NOT ml.touch_point_ligado('rxsync.textos_fixos'))
    ORDER BY r.id FOR UPDATE OF r, m SKIP LOCKED
  LOOP
    UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN x.desligado THEN 'texto_desligado' ELSE 'espera_dia_util' END WHERE id = x.msg;
    IF x.desligado THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = 'desligada', acabou_em = now() WHERE id = x.id;
    ELSE
      BEGIN
        UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL, passo = 0, texto_fixo_mensagem = NULL WHERE id = x.id;
      EXCEPTION WHEN unique_violation THEN NULL;  -- Outra vez da mesma pessoa abriu enquanto isso: a de agora vale.
      END;
    END IF;
  END LOOP;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar OR NOT v_hora THEN RETURN 0; END IF;
  FOR x IN SELECT r.* FROM ml.retomadas r
           WHERE r.texto_fixo IS NOT NULL AND r.estado IN ('esperando', 'ativa') AND r.passo = 0 AND r.texto_fixo_em <= now()
           ORDER BY r.texto_fixo_em, r.id LIMIT 200 FOR UPDATE SKIP LOCKED
  LOOP
    EXIT WHEN n >= 5;
    SELECT * INTO k FROM ml.contatos WHERE id = x.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    v_data := CASE WHEN x.detalhe->>'termina_em' ~ '^\d{4}-\d{2}-\d{2}' THEN left(x.detalhe->>'termina_em', 10)::date END;
    v_motivo := CASE
      WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
        OR EXISTS (SELECT 1 FROM ml.nao_responder b WHERE b.numero_hmac = k.numero_hmac)
        -- Quem só pediu a resposta no chat do site (trava 95).
        OR ml.so_responder_na_marca(k.id) THEN 'saiu'
      WHEN NOT ml.touch_point_ligado('rxsync.textos_fixos') OR NOT ml.retomada_ligada(x.marca, x.gatilho) THEN 'desligada'
      -- A resposta em qualquer conversa dela na marca.
      WHEN EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                   WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.direcao = 'entrada' AND m.automatica IS NULL
                     AND m.criada_em >= x.evento_em) THEN 'respondeu'
      -- O texto diz até quando vai o teste: depois do dia, ele não é mais verdade.
      WHEN x.texto_fixo = 'teste_acabando' AND (v_data IS NULL OR v_data < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'prazo'
    END;
    IF v_motivo IS NOT NULL THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = v_motivo, acabou_em = now() WHERE id = x.id;
      CONTINUE;
    END IF;
    -- O que espera, sem perder a vez (o prazo de sempre acaba com ela).
    CONTINUE WHEN x.estado_rxsync IS NOT DISTINCT FROM 'esperando'
      OR NOT k.ativo OR k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL OR mi.estado <> 'em_andamento' OR mi.pausada_pela IS NOT NULL
      OR NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())
      OR ml.numero_tem_fila(k.id)
      -- O Jean parou os retornos desta pessoa, ou ela espera uma resposta dele.
      OR EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo WHERE r.pessoa_id = k.pessoa_id AND t.negocio = x.marca AND r.retornos_parados)
      OR EXISTS (SELECT 1 FROM ml.escaladas s JOIN ml.contatos c ON c.id = s.contato_id WHERE c.numero_hmac = k.numero_hmac AND s.estado = 'esperando')
      -- A clínica com o WhatsApp fora do ar recebe o aviso da queda, não a pergunta do fim do teste.
      OR (x.texto_fixo = 'teste_acabando' AND EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
            WHERE c.numero_hmac = k.numero_hmac AND q.gatilho = 'whatsapp.caiu' AND q.estado IN ('esperando', 'ativa')))
      -- No meio de uma conversa, o texto espera 1 hora de silêncio.
      OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                 WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.estado <> 'descartada'
                   AND GREATEST(m.criada_em, m.enviada_em) > now() - interval '1 hour');
    v_txt := ml.montar_texto_fixo(x.texto_fixo, k.nome, k.empresa_site, v_data, now());
    IF v_txt IS NULL THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      CONTINUE;
    END IF;
    v_msg := ml.enfileirar_resposta(k.id, v_txt, 'texto');
    PERFORM ml.marcar_iniciativa(v_msg, 'retomada');
    UPDATE ml.retomadas SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now(), texto_fixo_mensagem = v_msg
    WHERE id = x.id;
    n := n + 1;
  END LOOP;
  RETURN n;
EXCEPTION WHEN others THEN
  -- Um erro aqui nunca segura os eventos nem o aviso do lead novo, que rodam no mesmo minuto.
  RAISE WARNING 'textos aprovados não enfileirados: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.textos_fixos_a_enfileirar() IS 'Workflow 93, de minuto em minuto (DEC-531, trava 163): põe na fila o texto aprovado de cada momento, um por vez aberta, no horário comercial de dia útil e com tudo o que segura a iniciativa dela; devolve quantos.';
REVOKE ALL ON FUNCTION ml.textos_fixos_a_enfileirar() FROM PUBLIC;
