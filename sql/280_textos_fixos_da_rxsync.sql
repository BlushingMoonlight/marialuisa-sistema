-- 280_textos_fixos_da_rxsync.sql — Os textos que o Jean aprovou para os leads quentes da RXSync saem palavra por palavra,
-- num balão, sem a IA (DEC-531; trava 163; seção 3.30 de docs/fluxo/negocios.md).
-- Quem usa: o 93, de minuto em minuto (a ml.textos_fixos_a_enfileirar); o 97 (a ml.estado_rxsync_resultado).
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE e o touch point que não muda se já existe).
-- Apaga dado: não. Muda dado de produção: só o cliente.pagou na lista dos tipos da rxsync e da teste.
-- Nada sai no Merge.
-- O que é: tudo só com o touch point `rxsync.textos_fixos`, que nasce construído e desligado (trava 87).
--   1. Os quatro momentos: o mini teste, o cadastro parado no meio, a conta pronta sem o WhatsApp e o teste acabando. O
--      gatilho zz_texto_fixo da ml.retomadas marca a vez que abre com ele ligado; a que já estava aberta segue como antes.
--   2. A vez marcada sai do caminho da IA: o proximo_em dela fica no infinito, e a hora mora na texto_fixo_em. O que para
--      uma vez (o "pare", a resposta, a reunião, o prazo, o touch point) continua o mesmo.
--   3. No lugar das boas-vindas e do aviso de conta parada, um texto só: a ficha concluída abre o da conta sem o WhatsApp,
--      1 hora depois, e quem o recebeu não recebe o aviso do 3º dia.
--   4. O horário: dia útil, das 8h às 18h de Brasília, fora os feriados e 24, 25 e 31/12 e 1º/01. O que ficou na fila
--      além dele volta a esperar.
--   5. O que a RXSync conta: os textos que afirmam como a clínica está só saem com ela confirmando agora; o aviso sem telefone
--      quer dizer que só existe o número da assistente, e nada por iniciativa dela vai a ele; o cliente.pagou é aceito.
--   6. A saudação da hora do envio reconhece o nome entre o "Oi" e o "boa tarde" (a ml.saudacao_da_hora do sql/264).
-- Funções recriadas a partir da última versão: saudacao_da_hora (264), detalhe_do_caso e api_evento_do_cliente (102),
--   estados_a_consultar (203), estado_rxsync_resultado (205), vez_no_lead (095), api_touch_point (124) e
--   api_trabalhar_eventos (255).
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
ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS texto_fixo_perguntado_em timestamptz;
COMMENT ON COLUMN ml.retomadas.texto_fixo_perguntado_em IS 'Quando ela perguntou à RXSync como a clínica está, antes de mandar o texto; a resposta vale 45 minutos (DEC-531).';
ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS texto_fixo_ref text;
COMMENT ON COLUMN ml.retomadas.texto_fixo_ref IS 'O código da clínica (CLI-) do evento que abriu a vez: é por ele que ela pergunta à RXSync, e não pelo código do contato (DEC-531).';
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
                  AND NOT ml.feriado_nacional(l::date) AND NOT ml.dia_sem_iniciativa(l::date), false)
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
    WHEN n ~ '(clinic|odonto|consultorio|laboratorio|hospital|veterinari|podolog|psicolog|fisioterap|fonoaudio|barbearia|farmacia|drogaria|academia|estetica)' THEN ''
    WHEN n ~ ('\m(clinic\w*|consultori\w*|odont\w*|dent\w*|sorri\w*|oral|ortodont\w*|implant\w*|estetic\w*|saude|bem estar|vida|corpo|mente|derm\w*|fisio\w*|psic\w*'
              || '|nutri\w*|medic\w*|hospital\w*|laborator\w*|instituto|centro|espaco|studio|estudio|grupo|equipe|empresa|ltda|me|eireli|cia|spa|care|center|clinic'
              || '|atend\w*|recepc\w*|secretari\w*|assistente\w*|virtual|robo|bot|chatbot|ia|sac|suporte|comercial|financeiro|adm|administra\w*|contato|agend\w*|oficial'
              || '|salao|saloes|barber\w*|cabelei\w*|beleza|pet|vet|terap\w*|pilates|yoga|optica|otica|loja|escola|igreja|restaurante|advoc\w*|contab\w*|imobiliaria|associados|holding|unidade|matriz|filial'
              || '|teste|test|cliente|paciente|dono|dona|proprietari\w*|responsavel|gerente|diretor\w*|rxsync)\M') THEN ''
    -- O título sozinho, a saudação e a frase no lugar do nome.
    WHEN ml.nome_para_juntar(p) ~ '^(dr|dra|sr|sra|prof|profa|doutor|doutora|senhor|senhora|professor|professora|dona|seu|bom|boa|oi|ola|opa|nao|sim|ok|quero|queria|gostaria|preciso|eu|meu|minha|nos|nosso|nossa|um|uma|o|a|os|as|de|da|do|para|pra|por|com|sem|como|qual|quanto|quando|onde|que|tudo|obrigad[oa]|nada|nenhum|ninguem|depois|agora|aqui|este|esse|isso|tenho|sou|estou|to|nome|x+|a+|k+|h?a?(ha)+)$' THEN ''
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
-- A do sql/102, com a etapa que a RXSync manda 1 hora depois da conta criada (conectar_whatsapp) e as datas conectado_em e pago_em.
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
  FOREACH v_n IN ARRAY ARRAY['termina_em', 'golive_em', 'caiu_em', 'conectado_em', 'pago_em'] LOOP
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

-- A do sql/205, com o que cada texto aprovado precisa confirmar.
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
    WHEN p_codigo = 200 AND jsonb_typeof(p_corpo) = 'object' AND p_corpo->>'tipo' = 'clinica' AND p_corpo->>'ref' = CASE WHEN r.texto_fixo IS NULL THEN k.ref_externa ELSE r.texto_fixo_ref END THEN
      -- Os textos aprovados (DEC-531): só segue o que a RXSync confirma agora.
      CASE WHEN r.texto_fixo IS NOT NULL AND (p_corpo->>'etapa' IN ('Cancelada', 'Dados apagados') OR p_corpo->'cancelamento_pedido' = 'true'::jsonb) THEN 'ja_saiu'
           WHEN r.texto_fixo = 'conta_sem_whatsapp' AND (p_corpo->>'etapa' IN ('No ar', 'Suspensa', 'Congelada', 'Teste encerrado') OR p_corpo->'whatsapp_conectado' = 'true'::jsonb) THEN 'ja_voltou'
           WHEN r.texto_fixo = 'conta_sem_whatsapp' AND NOT (p_corpo->>'etapa' IN ('Em teste', 'Em implantação') AND p_corpo->'whatsapp_conectado' = 'false'::jsonb) THEN 'sem_resposta'
           WHEN r.texto_fixo = 'teste_acabando' AND (p_corpo->>'etapa' <> 'Em teste' OR p_corpo->>'cobranca' <> 'sem_cobranca') THEN 'ja_tem'
           WHEN r.texto_fixo = 'teste_acabando' AND p_corpo->'whatsapp_conectado' = 'false'::jsonb THEN 'fora_do_ar'
           WHEN r.texto_fixo = 'teste_acabando' AND (p_corpo->>'etapa' IS NULL OR p_corpo->'whatsapp_conectado' IS DISTINCT FROM 'true'::jsonb) THEN 'sem_resposta'
           WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' IN ('No ar', 'Aguardando dados', 'Em implantação') THEN 'ja_tem'
           WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' IN ('Cancelada', 'Dados apagados') THEN 'ja_saiu'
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

-- A do sql/095: com o texto aprovado, uma vez só.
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

-- ---------- 3b. O número da assistente e o código da clínica ----------
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS ref_clinica text CHECK (ref_clinica ~ '^CLI-[A-Za-z0-9_.:-]{1,56}$');
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS numero_da_assistente_em timestamptz;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS parados_pela_assistente_em timestamptz;
COMMENT ON COLUMN ml.relacoes.parados_pela_assistente_em IS 'Quando os retornos pararam porque o número passou a ser o da assistente da clínica, e não pelo Jean; sai se o número voltar a ser da pessoa (DEC-531).';
COMMENT ON COLUMN ml.contatos.ref_clinica IS 'O código da clínica na RXSync (CLI-), que a ref_externa não guarda quando a pessoa chegou antes por outra entrada (DEC-531).';
COMMENT ON COLUMN ml.contatos.numero_da_assistente_em IS 'Desde quando a RXSync diz que este número é o da assistente da clínica (o aviso sem telefone): nada por iniciativa dela vai a ele; vazio: é da pessoa (DEC-531, trava 163).';

UPDATE ml.marcas SET tipos = array_append(tipos, 'cliente.pagou') WHERE marca IN ('rxsync', 'teste') AND NOT 'cliente.pagou' = ANY (tipos);

-- A pessoa da conta que já escreveu a ela por um número que não é o da assistente: pela mesma pessoa do CRM ou pelo e-mail.
CREATE OR REPLACE FUNCTION ml.outro_numero_da_pessoa(p_ref text)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT x.id FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = 'rxsync' AND x.numero IS NOT NULL AND x.numero_da_assistente_em IS NULL AND x.estado <> 'saiu' AND x.ativo
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
    AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.marca = 'rxsync' AND p_ref IN (k.ref_clinica, k.ref_externa) AND k.numero_hmac <> x.numero_hmac
                  AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND (k.pessoa_id = x.pessoa_id OR lower(k.email) = lower(x.email)))
    AND NOT EXISTS (SELECT 1 FROM ml.contatos n WHERE n.marca = 'rxsync' AND n.numero_hmac = x.numero_hmac AND n.numero_da_assistente_em IS NOT NULL)
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = x.id AND m.direcao = 'entrada' AND m.automatica IS NULL)
    -- O que um contato da conta pediu vale para todos: o "pare", o "não responde", a conversa segurada ou pausada, o esquecido
    -- e quem só pediu a resposta (trava 95), por qualquer número dela.
    AND NOT EXISTS (
      SELECT 1 FROM ml.contatos k
      WHERE (p_ref IN (k.ref_clinica, k.ref_externa) OR k.numero_hmac = x.numero_hmac OR k.pessoa_id = x.pessoa_id OR lower(k.email) = lower(x.email)
             OR k.pessoa_id IN (SELECT y.pessoa_id FROM ml.contatos y WHERE y.marca = 'rxsync' AND p_ref IN (y.ref_clinica, y.ref_externa)))
        AND (k.estado = 'saiu' OR k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL OR k.so_responder OR k.esquecido_em IS NOT NULL
             OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
             OR EXISTS (SELECT 1 FROM ml.nao_responder b WHERE b.numero_hmac = k.numero_hmac)))
  ORDER BY x.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.outro_numero_da_pessoa(text) IS 'O contato por onde a pessoa da conta já conversa com ela, fora do número da assistente da clínica; vazio se não há (DEC-531, trava 163).';
REVOKE ALL ON FUNCTION ml.outro_numero_da_pessoa(text) FROM PUBLIC;

-- O aviso da RXSync que deixa o texto sem motivo.
CREATE OR REPLACE FUNCTION ml.resolve_o_texto(p_momento text, p_tipo text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((p_momento = 'conta_sem_whatsapp' AND p_tipo IN ('cliente.golive', 'whatsapp.caiu', 'whatsapp.voltou', 'teste.acabando', 'cliente.pagou', 'cliente.cancelamento'))
               OR (p_momento = 'teste_acabando' AND p_tipo IN ('cliente.pagou', 'cliente.cancelamento')), false);
$fn$;
COMMENT ON FUNCTION ml.resolve_o_texto(text, text) IS 'Se o evento da RXSync tira o motivo do texto aprovado: já conectou, já pagou ou cancelou (DEC-531, trava 163).';
REVOKE ALL ON FUNCTION ml.resolve_o_texto(text, text) FROM PUBLIC;

-- O que um aviso da RXSync sobre a clínica muda, antes de qualquer touch point e mesmo sem telefone: casa pelo código.
CREATE OR REPLACE FUNCTION ml.anotar_a_clinica(e ml.api_eventos)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; v_outro bigint;
BEGIN
  IF e.marca <> 'rxsync' OR COALESCE(e.ref_externa, '') !~ '^CLI-.' OR e.corpo IS NULL OR e.tipo = 'mensagem.pedido'
     OR NOT (ml.caso_de_cliente(e.tipo) OR e.tipo IN ('whatsapp.voltou', 'cliente.pagou')) THEN RETURN; END IF;
  SELECT COALESCE(array_agg(x.id), '{}') INTO v_ids FROM ml.contatos x
  WHERE x.marca = e.marca AND (e.ref_externa IN (x.ref_clinica, x.ref_externa) OR x.numero_hmac = e.telefone_hmac
    OR EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = x.id AND r.texto_fixo_ref = e.ref_externa));
  -- Já conectou, já pagou ou cancelou: o texto que pergunta por isso para, também o que já está na fila.
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'caso_resolvido'
  FROM ml.retomadas r
  WHERE m.id = r.texto_fixo_mensagem AND m.estado = 'na_fila' AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz
    AND r.contato_id = ANY (v_ids) AND ml.resolve_o_texto(r.texto_fixo, e.tipo);
  UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
  WHERE r.contato_id = ANY (v_ids) AND ml.resolve_o_texto(r.texto_fixo, e.tipo)
    AND (r.estado IN ('esperando', 'ativa')
      OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = r.texto_fixo_mensagem AND m.estado = 'descartada' AND m.motivo = 'caso_resolvido'));
  IF COALESCE(e.corpo->'pessoa'->>'telefone', '') = '' THEN
    -- O telefone nulo: os números que ela tem da conta são o da assistente. Quem já conversa por outro número fica de fora,
    -- porque o contato dele não leva o código da clínica.
    UPDATE ml.contatos SET numero_da_assistente_em = now()
    WHERE marca = e.marca AND numero_da_assistente_em IS NULL AND e.ref_externa IN (ref_clinica, ref_externa);
    UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa)
      AND r.estado IN ('esperando', 'ativa') AND r.gatilho <> 'chat.iniciado';
    -- Os retornos do CRM seguem pelo outro número em que a pessoa já conversa; sem ele, param, com a marca deste motivo.
    v_outro := ml.outro_numero_da_pessoa(e.ref_externa);
    -- O outro número pode ser de outra pessoa no CRM (achado pelo e-mail): aí os retornos desta param, e não trocam.
    UPDATE ml.relacoes r SET contato_id = COALESCE(o.id, r.contato_id),
      retornos_parados = r.retornos_parados OR o.id IS NULL,
      parados_pela_assistente_em = CASE WHEN o.id IS NULL AND NOT r.retornos_parados THEN now() ELSE r.parados_pela_assistente_em END
    FROM ml.contatos x LEFT JOIN ml.contatos o ON o.id = v_outro AND o.pessoa_id = x.pessoa_id
    WHERE x.id = r.contato_id AND r.pessoa_id = x.pessoa_id AND r.aberta AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL
      AND e.ref_externa IN (x.ref_clinica, x.ref_externa);
    -- A relação que aponta para este número por outra pessoa do CRM também para.
    UPDATE ml.relacoes r SET retornos_parados = true, parados_pela_assistente_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND r.pessoa_id IS DISTINCT FROM x.pessoa_id AND r.aberta AND NOT r.retornos_parados AND x.marca = e.marca
      AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa);
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'numero_da_assistente'
    FROM ml.contatos x
    WHERE x.id = m.contato_id AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa)
      AND m.direcao = 'saida' AND m.estado = 'na_fila' AND (m.iniciativa IS NOT NULL OR m.retorno) AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  ELSE
    -- O aviso com este telefone diz que ele é o da pessoa.
    UPDATE ml.relacoes r SET retornos_parados = r.parados_pelo_jean_em IS NOT NULL OR r.parados_pelo_nao_em IS NOT NULL OR r.parados_por_robo_em IS NOT NULL,
      parados_pela_assistente_em = NULL
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND r.parados_pela_assistente_em IS NOT NULL AND x.marca = e.marca AND x.numero_hmac = e.telefone_hmac;
    UPDATE ml.contatos SET numero_da_assistente_em = NULL
    WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND numero_da_assistente_em IS NOT NULL;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_a_clinica(ml.api_eventos) IS 'Workflow 93 (DEC-531, trava 163): pelo código da clínica, para os textos aprovados de quem já conectou, pagou ou cancelou, e marca o número da assistente quando o aviso vem sem telefone.';
REVOKE ALL ON FUNCTION ml.anotar_a_clinica(ml.api_eventos) FROM PUBLIC;

-- A do sql/124, com o cliente.pagou.
CREATE OR REPLACE FUNCTION ml.api_touch_point(p_marca text, p_tipo text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_tipo IN ('pessoa.esquecer', 'contato.importacao') THEN NULL
    WHEN p_marca = 'teste' THEN 'teste.eventos'
    WHEN p_tipo = 'mensagem.pedido' THEN p_marca || '.mensagem_pedido'
    WHEN p_marca = 'avx' THEN CASE p_tipo WHEN 'formulario.enviado' THEN 'avx.ficha' WHEN 'orcamento.pedido' THEN 'avx.orcamento_fornecedores' END
    WHEN p_marca = 'rxsync' THEN CASE p_tipo
      WHEN 'ficha.iniciada' THEN 'rxsync.ficha' WHEN 'ficha.concluida' THEN 'rxsync.ficha'
      WHEN 'formulario.enviado' THEN 'rxsync.demonstracao' WHEN 'mini_teste.concluido' THEN 'rxsync.mini_teste'
      WHEN 'chat.iniciado' THEN 'rxsync.chat' WHEN 'onboarding.parado' THEN 'rxsync.onboarding'
      WHEN 'teste.acabando' THEN 'rxsync.teste_acabando' WHEN 'whatsapp.caiu' THEN 'rxsync.whatsapp_caiu'
      WHEN 'whatsapp.voltou' THEN 'rxsync.whatsapp_caiu' WHEN 'cliente.golive' THEN 'rxsync.checkin'
      WHEN 'cliente.cancelamento' THEN 'rxsync.retencao' WHEN 'cliente.parou' THEN 'rxsync.retencao'
      WHEN 'cobranca.atrasada' THEN 'rxsync.cobranca'
      -- O primeiro pagamento só para o texto do fim do teste (DEC-531).
      WHEN 'cliente.pagou' THEN 'rxsync.textos_fixos' END
  END;
$fn$;
REVOKE ALL ON FUNCTION ml.api_touch_point(text, text) FROM PUBLIC;

-- A do sql/102, com o aviso sem telefone e o cliente.pagou.
CREATE OR REPLACE FUNCTION ml.api_evento_do_cliente(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_missao bigint; v_tel text; v_num text; v_nome text; v_em timestamptz; v_comeca timestamptz;
  v_tipo text := e.tipo; v_det jsonb; v_id bigint; n integer; v_outro boolean := false;
BEGIN
  IF e.marca <> 'rxsync' THEN RETURN 'sem_trabalho_construido'; END IF;
  IF v_tipo = 'whatsapp.voltou' THEN
    WITH x AS (UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
               FROM ml.contatos c
               WHERE r.contato_id = c.id AND r.gatilho = 'whatsapp.caiu' AND r.estado IN ('esperando', 'ativa') AND c.marca = e.marca
                 AND ((e.ref_externa IS NOT NULL AND c.ref_externa = e.ref_externa) OR (e.telefone_hmac IS NOT NULL AND c.numero_hmac = e.telefone_hmac))
               RETURNING 1)
    SELECT count(*) INTO n FROM x;
    RETURN CASE WHEN n > 0 THEN 'caso_resolvido' ELSE 'sem_caso' END;
  END IF;
  -- O primeiro pagamento: a ml.anotar_a_clinica já parou o texto do fim do teste; nada mais sai (DEC-531).
  IF v_tipo = 'cliente.pagou' THEN RETURN 'registrado'; END IF;
  IF NOT ml.caso_de_cliente(v_tipo) THEN RETURN 'sem_trabalho_construido'; END IF;
  IF NOT ml.retomada_ligada(e.marca, v_tipo) THEN RETURN 'caso_desligado'; END IF;
  -- Só o WhatsApp que o dono deu para falar com a RXSync; nunca o número que a assistente da clínica atende (trava 84).
  -- O RXSync manda o aviso da clínica com o canal "cliente" e só com o WhatsApp do responsável pela conta (o
  -- rx_maria_telefone_dono do sql/135 de lá devolve nulo se for o da assistente), sem o "contato": esse canal vale como o
  -- dono (DEC-297). O "contato" que vier com outro valor continua fechando a porta.
  IF COALESCE(e.corpo->'dados'->>'contato', CASE WHEN e.corpo->'origem'->>'canal' = 'cliente' THEN 'dono' END)
     IS DISTINCT FROM 'dono' THEN RETURN 'sem_dono'; END IF;
  v_tel := e.corpo->'pessoa'->>'telefone';
  -- Sem telefone, só existe o número da assistente da clínica: nunca se escreve nele. O texto do fim do teste só vai à pessoa
  -- que já conversa com ela por outro número (DEC-531, trava 163).
  IF COALESCE(v_tel, '') = '' AND v_tipo = 'teste.acabando' AND ml.touch_point_ligado('rxsync.textos_fixos') THEN
    SELECT x.numero, x.numero_hmac INTO v_tel, e.telefone_hmac FROM ml.contatos x WHERE x.id = ml.outro_numero_da_pessoa(e.ref_externa);
    IF v_tel IS NULL THEN RETURN 'so_numero_da_assistente'; END IF;
    v_outro := true;
  END IF;
  IF e.telefone_hmac IS NULL OR COALESCE(v_tel, '') = '' THEN RETURN 'sem_telefone'; END IF;
  -- O "pare" vale para todas as marcas, para sempre (trava 1), e a lista do Jean também.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = e.telefone_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n2 WHERE n2.numero_hmac = e.telefone_hmac) THEN RETURN 'nao_responder'; END IF;
  v_num := ml.normalizar_numero(v_tel);
  IF v_num IS NULL THEN RETURN 'sem_telefone'; END IF;
  BEGIN
    v_em := LEAST((e.corpo->>'ocorrido_em')::timestamptz, now());
  EXCEPTION WHEN others THEN
    v_em := e.recebido_em;
  END;
  v_em := COALESCE(v_em, e.recebido_em);
  v_det := ml.detalhe_do_caso(v_tipo, e.corpo->'dados');
  -- O go-live conta do dia do go-live; os outros, do evento. O evento velho não abre nada.
  IF v_tipo = 'cliente.golive' THEN
    v_em := LEAST(COALESCE((v_det->>'golive_em')::timestamptz, v_em), now());
    IF v_em < now() - interval '25 days' THEN RETURN 'evento_velho'; END IF;
  ELSIF v_em < now() - interval '2 days' THEN RETURN 'evento_velho';
  END IF;
  IF v_tipo = 'cobranca.atrasada' AND NOT v_det ? 'link_pagamento' THEN RETURN 'sem_link'; END IF;
  -- A mesma clínica é a mesma pessoa na marca (trava 73): o contato numa missão em andamento, o ativo primeiro.
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = e.marca AND x.numero_hmac = e.telefone_hmac AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND mi.estado = 'em_andamento'
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    -- Quem era lead vira cliente: o papel 2 e a origem de cliente (a conversa passa ao manual de clientes).
    UPDATE ml.contatos SET papel_negocio = 2, origem = 'cliente',
      base_legal = 'execução do contrato: a clínica é cliente da RXSync e deu este WhatsApp para falar com a RXSync (DEC-266)',
      -- Pelo outro número da pessoa, o código da clínica fica só na vez: no contato, o próximo aviso sem telefone marcaria
      -- o número dela como o da assistente (DEC-531).
      ref_externa = CASE WHEN v_outro THEN ref_externa ELSE COALESCE(ref_externa, e.ref_externa) END
    WHERE id = k.id;
    IF k.papel_negocio = 4 THEN INSERT INTO ml.passagens_de_papel (contato_id, marca, de, para) VALUES (k.id, e.marca, 4, 2); END IF;
    -- A origem de antes não se perde (DEC-010): fica nas origens do contato, com a base legal de antes.
    IF k.origem IS DISTINCT FROM 'cliente' THEN
      INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal)
      VALUES (k.id, e.marca, e.tipo, 'cliente', false, left('antes de virar cliente: ' || COALESCE(k.origem, '') || '; ' || COALESCE(k.base_legal, ''), 300));
    END IF;
  ELSE
    v_missao := ml.missao_permanente(e.marca);
    v_nome := COALESCE(NULLIF(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 200), ''), 'O dono de uma clínica cliente da RXSync');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
    VALUES (v_missao, 'pessoa', left(v_nome, 200), v_num, e.telefone_hmac, 'cliente',
            left('A RXSync, pelo evento ' || v_tipo || ' de ' || to_char(e.recebido_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'), 500),
            'execução do contrato: a clínica é cliente da RXSync e deu este WhatsApp para falar com a RXSync (DEC-266)',
            'a_contatar', NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.ativo),
            e.ref_externa, e.marca, 2)
    RETURNING * INTO k;
  END IF;
  -- O ritmo de cada caso (seção 7.7): o check-in no 3º dia do go-live; os outros, na hora (sempre na janela).
  v_comeca := CASE WHEN v_tipo = 'cliente.golive' THEN v_em + interval '3 days' ELSE now() END;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe)
  VALUES (k.id, k.marca, v_tipo, v_em, v_comeca, v_comeca, v_det)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN CASE WHEN v_id IS NULL THEN 'caso_ja_aberto' ELSE 'caso_aberto' END;
END
$fn$;
REVOKE ALL ON FUNCTION ml.api_evento_do_cliente(ml.api_eventos) FROM PUBLIC;

-- A do sql/255, com a ml.anotar_a_clinica antes de cada evento e o código da clínica depois.
CREATE OR REPLACE FUNCTION ml.api_trabalhar_eventos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.api_eventos; v_motivo text; v_feitos integer := 0; v_jean integer := 0; v_apagados integer;
  v_avisos jsonb := '[]'; v_pedido bigint; v_pedidas integer; v_origem bigint;
BEGIN
  FOR e IN SELECT * FROM ml.api_eventos WHERE estado = 'a_trabalhar' ORDER BY id LIMIT 50 FOR UPDATE SKIP LOCKED LOOP
    -- O aviso da clínica sem telefone, o fim do teste resolvido e o número que voltou a ser da pessoa (DEC-531, trava 163).
    PERFORM ml.anotar_a_clinica(e);
    -- O código da clínica deste evento, para a vez que ele abrir (o gatilho zz_texto_fixo lê daqui).
    PERFORM set_config('ml.ref_da_clinica', CASE WHEN e.marca = 'rxsync' AND e.ref_externa LIKE 'CLI-_%' THEN e.ref_externa ELSE '' END, true);
    IF e.tipo = 'pessoa.esquecer' THEN
      v_motivo := ml.api_esquecer_pessoa(e.marca, e.ref_externa, e.telefone_hmac);
    ELSIF e.marca = 'teste' THEN
      v_motivo := 'registrado';
    -- O chat do site do RXSync entra pelo mesmo caminho da pessoa (DEC-284).
    ELSIF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado') THEN
      v_origem := COALESCE((SELECT max(o.id) FROM ml.origens_do_contato o), 0);
      v_motivo := ml.api_evento_da_pessoa(e);
      -- A conversa do site da AVX que gerou este evento liga ao contato, na mesma transação (DEC-506, trava 147). Um
      -- erro aqui não para a fila: a conversa fica sem vínculo e sai na limpeza de 24 horas.
      IF e.marca = 'avx' AND e.tipo = 'formulario.enviado' THEN
        BEGIN
          PERFORM ml.chat_site_ligar(e, v_origem);
        EXCEPTION WHEN others THEN
          RAISE WARNING 'conversa do site não ligada: %', SQLSTATE;
        END;
      END IF;
    ELSIF ml.caso_de_cliente(e.tipo) OR e.tipo IN ('whatsapp.voltou', 'cliente.pagou') THEN
      v_motivo := ml.api_evento_do_cliente(e);
    ELSIF e.tipo = 'orcamento.pedido' THEN
      v_pedido := ml.api_evento_do_orcamento(e);
      v_motivo := CASE WHEN v_pedido IS NOT NULL THEN 'pedido_guardado'
        WHEN e.marca <> 'avx' OR NOT ml.touch_point_ligado('avx.orcamento_fornecedores') THEN 'desligado' ELSE 'sem_itens' END;
      IF v_pedido IS NOT NULL THEN
        v_avisos := v_avisos || jsonb_build_object('evento', 'orcamento_pedido', 'detalhe', (SELECT jsonb_build_object('marca', m.nome,
          'pedido_id', p.id, 'itens', jsonb_array_length(p.itens)) FROM ml.pedidos_de_orcamento p JOIN ml.marcas m ON m.marca = p.marca WHERE p.id = v_pedido)::text);
      END IF;
    ELSIF e.tipo = 'mensagem.pedido' THEN
      -- A mensagem que o negócio pede (DEC-274): só o nome de um modelo do arquivo oficial, a quem já conversa com ela.
      v_motivo := ml.api_mensagem_pedida(e);
    ELSE
      v_motivo := 'sem_trabalho_construido';
    END IF;
    -- O código da clínica fica no contato: quem fez o mini teste antes guarda, na ref_externa, o código do lead (DEC-531).
    IF e.marca = 'rxsync' AND e.ref_externa LIKE 'CLI-_%' AND e.telefone_hmac IS NOT NULL AND e.tipo <> 'pessoa.esquecer' THEN
      UPDATE ml.contatos SET ref_clinica = e.ref_externa
      WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND ref_clinica IS DISTINCT FROM e.ref_externa AND esquecido_em IS NULL AND apagado_em IS NULL;
    END IF;
    UPDATE ml.api_eventos SET estado = CASE WHEN v_motivo = 'esquecer_recusado' THEN 'precisa_do_jean' ELSE 'trabalhado' END,
      motivo = v_motivo, trabalhado_em = now(), corpo = NULL,
      -- O esquecer recusado guarda quem é, para o Jean refazer; o resto perde o que identifica a pessoa.
      ref_externa = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.ref_externa END,
      telefone_hmac = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.telefone_hmac END
    WHERE id = e.id;
    IF v_motivo = 'esquecer_recusado' THEN v_jean := v_jean + 1; ELSE v_feitos := v_feitos + 1; END IF;
  END LOOP;
  -- O que a pessoa disse no chat do site sobre ser chamada (DEC-506): a dúvida e a preferência avisam o Jean.
  BEGIN
    v_avisos := v_avisos || ml.chat_site_avisos();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'avisos do chat do site não montados: %', SQLSTATE;
  END;
  PERFORM set_config('ml.ref_da_clinica', '', true);
  -- As mensagens pedidas que podem sair agora vão à fila (DEC-274); um erro aqui não desfaz os eventos da rodada.
  BEGIN
    v_pedidas := ml.mensagens_pedidas_a_enfileirar();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'mensagens pedidas não enfileiradas: %', SQLSTATE;
    v_pedidas := NULL;
  END;
  DELETE FROM ml.api_eventos WHERE recebido_em < now() - interval '30 days';
  GET DIAGNOSTICS v_apagados = ROW_COUNT;
  -- Depois da contagem: o apagados conta só os eventos.
  DELETE FROM ml.pedidos_de_orcamento WHERE recebido_em < now() - interval '30 days';
  RETURN jsonb_build_object('trabalhados', v_feitos, 'precisa_do_jean', v_jean, 'apagados', v_apagados, 'avisos', v_avisos,
    'mensagens_pedidas', v_pedidas);
END
$fn$;
REVOKE ALL ON FUNCTION ml.api_trabalhar_eventos() FROM PUBLIC;

-- A do sql/203: a pergunta do texto aprovado sai na hora de mandar, pelo código da clínica.
CREATE OR REPLACE FUNCTION ml.estados_a_consultar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb;
BEGIN
  -- Solta o que não pergunta mais: o caso que acabou, o touch point desligado e os 15 minutos sem decisão. Segue como
  -- hoje, pelo aviso que chegou (nada vira suposição).
  UPDATE ml.retomadas r SET estado_rxsync = 'sem_resposta', proximo_em = LEAST(r.proximo_em, now())
  WHERE r.estado_rxsync = 'esperando'
    AND (r.estado NOT IN ('esperando', 'ativa') OR NOT ml.touch_point_ligado('rxsync.estado') OR COALESCE(r.texto_fixo_perguntado_em, r.criada_em) <= now() - interval '15 minutes');
  -- Só o papel 2 da RXSync, só o código da clínica; até 10 por minuto (o limite da RXSync é 60).
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', x.id::text, 'corpo', jsonb_build_object('tipo', 'clinica', 'ref', x.ref)) ORDER BY x.id), '[]'::jsonb)
  INTO v
  FROM (SELECT r.id, CASE WHEN r.texto_fixo IS NULL THEN k.ref_externa ELSE r.texto_fixo_ref END AS ref FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
        WHERE r.estado_rxsync = 'esperando' AND r.estado IN ('esperando', 'ativa') AND r.marca = 'rxsync'
          AND k.marca = 'rxsync' AND k.papel_negocio = 2 AND COALESCE(CASE WHEN r.texto_fixo IS NULL THEN k.ref_externa ELSE r.texto_fixo_ref END, '') ~ '^[A-Za-z0-9._-]{1,80}$'
        ORDER BY r.id LIMIT 10) x;
  RETURN v;
END
$fn$;
REVOKE ALL ON FUNCTION ml.estados_a_consultar() FROM PUBLIC;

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
    -- O fim do teste vale até o último dia do teste, e não pelas 48 horas do caso, que o 61 fecha como 'fim' e 'prazo'.
    IF NEW.texto_fixo = 'teste_acabando' AND NEW.estado = 'fim' AND NEW.motivo = 'prazo' AND OLD.estado IN ('esperando', 'ativa')
       AND left(NEW.detalhe->>'termina_em', 10)::date >= (now() AT TIME ZONE 'America/Sao_Paulo')::date THEN
      NEW.estado := OLD.estado; NEW.motivo := OLD.motivo; NEW.acabou_em := OLD.acabou_em;
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.marca <> 'rxsync' THEN RETURN NEW; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  -- O número da assistente da clínica: quem responde é ela. Só a resposta ao chat do site segue.
  IF NEW.gatilho <> 'chat.iniciado' AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.marca = NEW.marca AND x.numero_hmac = k.numero_hmac AND x.numero_da_assistente_em IS NOT NULL) THEN
    RETURN NULL;
  END IF;
  IF NOT ml.touch_point_ligado('rxsync.textos_fixos') THEN RETURN NEW; END IF;
  IF NEW.gatilho = 'ficha.concluida' THEN
    -- No lugar das boas-vindas, 1 hora depois do cadastro concluído.
    NEW.texto_fixo := 'conta_sem_whatsapp';
    NEW.comeca_em := NEW.evento_em + interval '1 hour';
  ELSIF NEW.gatilho = 'mini_teste.concluido' THEN
    -- Quem já criou a conta não recebe a pergunta do mini teste.
    IF EXISTS (SELECT 1 FROM ml.origens_do_contato o JOIN ml.contatos x ON x.id = o.contato_id
               WHERE o.marca = NEW.marca AND o.evento = 'ficha.concluida' AND x.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
    NEW.texto_fixo := 'mini_teste';
  ELSIF NEW.gatilho = 'ficha.iniciada' THEN
    NEW.texto_fixo := 'cadastro_parado';
  ELSIF NEW.gatilho = 'onboarding.parado' THEN
    IF NEW.detalhe->>'etapa' = 'conectar_whatsapp' THEN
      -- Quem concluiu pouco antes de o touch point ligar já recebeu, ou vai receber, as boas-vindas: um dos dois só.
      IF EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                 WHERE r.gatilho = 'ficha.concluida' AND r.texto_fixo IS NULL AND r.marca = NEW.marca AND r.criada_em > now() - interval '7 days'
                   AND (r.passo > 0 OR r.estado IN ('esperando', 'ativa')) AND x.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
      -- O aviso da RXSync de que ela não conectou: vale no lugar da vez que ainda espera; se o texto já foi, nada.
      IF EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                 WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.passo > 0 AND r.criada_em > now() - interval '30 days'
                   AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica)) THEN RETURN NULL; END IF;
      UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
      FROM ml.contatos x
      WHERE x.id = r.contato_id AND r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.estado IN ('esperando', 'ativa')
        AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica);
      NEW.texto_fixo := 'conta_sem_whatsapp';
    ELSE
      -- O aviso do 3º dia de quem já recebeu (ou vai receber) o texto da conta sem o WhatsApp não sai em dobro. O do
      -- contrato parado (15 dias ou mais) e o de quem parou antes de conectar seguem como antes.
      v_dias := CASE WHEN NEW.detalhe->>'dias_parado' ~ '^[0-9]{1,3}$' THEN (NEW.detalhe->>'dias_parado')::integer ELSE 0 END;
      IF v_dias < 15 AND EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                                 WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.criada_em > now() - interval '30 days'
                                   AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica)) THEN RETURN NULL; END IF;
      RETURN NEW;
    END IF;
  ELSIF NEW.gatilho = 'teste.acabando' AND NEW.detalhe->>'termina_em' ~ '^\d{4}-\d{2}-\d{2}' THEN
    NEW.texto_fixo := 'teste_acabando';
  ELSE
    RETURN NEW;
  END IF;
  NEW.texto_fixo_em := COALESCE(NEW.comeca_em, now());
  NEW.proximo_em := 'infinity';
  NEW.texto_fixo_ref := NULLIF(current_setting('ml.ref_da_clinica', true), '');
  -- A pergunta à RXSync sai na hora de mandar, e não agora.
  NEW.estado_rxsync := NULL;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.texto_fixo_da_vez() IS 'Gatilho da ml.retomadas (DEC-531, trava 163): com o rxsync.textos_fixos ligado, a vez que abre num dos quatro momentos manda o texto aprovado, fora do caminho da IA; as boas-vindas e o aviso repetido da conta parada não abrem. Nada abre, ligado ou não, para o número da assistente de uma clínica.';
REVOKE ALL ON FUNCTION ml.texto_fixo_da_vez() FROM PUBLIC;
-- O nome começa com zz para rodar depois do estado_rxsync_antes e do vez_do_evento_atrasado.
DROP TRIGGER IF EXISTS zz_texto_fixo ON ml.retomadas;
CREATE TRIGGER zz_texto_fixo BEFORE INSERT OR UPDATE OF proximo_em, estado ON ml.retomadas FOR EACH ROW EXECUTE FUNCTION ml.texto_fixo_da_vez();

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
        UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL, passo = 0, texto_fixo_mensagem = NULL, estado_rxsync = NULL, texto_fixo_perguntado_em = NULL WHERE id = x.id;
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
      -- O número passou a ser o da assistente da clínica.
      WHEN EXISTS (SELECT 1 FROM ml.contatos c WHERE c.marca = x.marca AND c.numero_hmac = k.numero_hmac AND c.numero_da_assistente_em IS NOT NULL) THEN 'resolvido'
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
      OR EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo WHERE r.pessoa_id = k.pessoa_id AND t.negocio = x.marca
                   AND r.retornos_parados AND (r.parados_pela_assistente_em IS NULL OR r.parados_pelo_jean_em IS NOT NULL
                        OR r.parados_pelo_nao_em IS NOT NULL OR r.parados_por_robo_em IS NOT NULL))
      OR EXISTS (SELECT 1 FROM ml.escaladas s JOIN ml.contatos c ON c.id = s.contato_id WHERE c.numero_hmac = k.numero_hmac AND s.estado = 'esperando')
      -- A clínica com o WhatsApp fora do ar recebe o aviso da queda, não a pergunta do fim do teste.
      OR (x.texto_fixo = 'teste_acabando' AND EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
            WHERE c.numero_hmac = k.numero_hmac AND q.gatilho = 'whatsapp.caiu' AND q.estado IN ('esperando', 'ativa')))
      -- No meio de uma conversa, o texto espera 1 hora de silêncio.
      OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                 WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.estado <> 'descartada'
                   AND GREATEST(m.criada_em, m.enviada_em) > now() - interval '1 hour');
    -- A conta e o fim do teste afirmam como a clínica está: só saem com a RXSync confirmando agora (a resposta vale 45
    -- minutos). Sem o rxsync.estado, ou sem resposta, o texto espera, e o prazo acaba com ele.
    IF x.texto_fixo IN ('conta_sem_whatsapp', 'teste_acabando')
       AND NOT (x.estado_rxsync IS NOT DISTINCT FROM 'seguir' AND x.texto_fixo_perguntado_em > now() - interval '45 minutes') THEN
      IF ml.touch_point_ligado('rxsync.estado') AND (x.texto_fixo_perguntado_em IS NULL OR x.texto_fixo_perguntado_em <= now() - interval '45 minutes') THEN
        UPDATE ml.retomadas SET estado_rxsync = 'esperando', texto_fixo_perguntado_em = now() WHERE id = x.id;
      END IF;
      CONTINUE;
    END IF;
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
