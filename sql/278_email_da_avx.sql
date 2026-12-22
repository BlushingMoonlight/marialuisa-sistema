-- 278_email_da_avx.sql — O e-mail que chega nas caixas da AVX (sac@, privacidade@ e as outras) vira aviso ao Jean, sem o
-- assunto, o endereço nem o texto de quem escreveu (DEC-529, trava 161). Desligado até o Jean guardar o segredo.
--
-- O que é: (1) o touch point avx.email, desligado; (2) a ml.avx_email_config, com o segredo da assinatura do webhook do
--   Resend, que só o Jean grava, pela ml.avx_email_guardar_segredo, no terminal do banco, e que liga o avx.email; (3) a
--   ml.avx_emails, com a caixa, o domínio de quem mandou e o tipo, por 30 dias; (4) a ml.avx_email_receber, que confere a
--   assinatura (svix: HMAC-SHA256 de "id.hora.corpo") e guarda o e-mail uma vez; (5) a rodada do aviso: o de pessoa em até
--   um minuto, no máximo um aviso a cada 30 minutos, com os que chegaram nesse meio; o que parece cobrança falsa,
--   propaganda ou aviso automático, junto, uma vez por dia, a partir das 18h.
-- Quem usa: o 33 (o webhook do Resend e a rodada de cada minuto).
-- Pode rodar de novo: sim (IF NOT EXISTS, ON CONFLICT e CREATE OR REPLACE; não mexe no segredo nem no touch point ligado).
-- Apaga dado: não. Muda dado de produção: não.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O touch point, desligado ----------
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('avx.email', 'avx', 'o aviso ao Jean do e-mail que chega nas caixas da AVX (o workflow 33, DEC-529)', false, true, 58)
ON CONFLICT (nome) DO NOTHING;

-- ---------- 2. As tabelas ----------
CREATE TABLE IF NOT EXISTS ml.avx_email_config (
  id         boolean     PRIMARY KEY DEFAULT true CHECK (id),
  segredo    text        NOT NULL CHECK (segredo ~ '^whsec_[A-Za-z0-9+/=]{20,200}$'),
  gravado_em timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.avx_email_config IS 'O segredo da assinatura do webhook do Resend que leva o e-mail da AVX ao 33 (DEC-529, trava 161). Só o Jean grava, no terminal do banco; nunca passa pelo n8n, pelo GitHub nem pelo chat.';
COMMENT ON COLUMN ml.avx_email_config.id IS 'Uma linha só.';
COMMENT ON COLUMN ml.avx_email_config.segredo IS 'O "Signing secret" do webhook, começando por whsec_.';
COMMENT ON COLUMN ml.avx_email_config.gravado_em IS 'Quando o Jean gravou.';
REVOKE ALL ON ml.avx_email_config FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.avx_emails (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email_id    text        NOT NULL UNIQUE CHECK (email_id ~ '^[A-Za-z0-9-]{8,64}$'),
  caixa       text        NOT NULL CHECK (caixa IN ('sac', 'privacidade', 'outra')),
  dominio     text        NOT NULL DEFAULT '' CHECK (length(dominio) <= 60),
  tipo        text        NOT NULL CHECK (tipo IN ('pessoa', 'duvida')),
  anexo       boolean     NOT NULL DEFAULT false,
  recebido_em timestamptz NOT NULL DEFAULT now(),
  lote        uuid,
  pego_em     timestamptz,
  avisado_em  timestamptz
);
COMMENT ON TABLE  ml.avx_emails IS 'O e-mail que chegou nas caixas da AVX e o aviso dele ao Jean (DEC-529, trava 161). Nunca o assunto, o endereço, o nome nem o texto de quem escreveu. Sai em 30 dias.';
COMMENT ON COLUMN ml.avx_emails.id IS 'O número.';
COMMENT ON COLUMN ml.avx_emails.email_id IS 'O código do e-mail no Resend (ou sem-codigo-, do código do aviso, se ele não vier): o mesmo e-mail entregue duas vezes conta uma.';
COMMENT ON COLUMN ml.avx_emails.caixa IS 'A caixa: sac, privacidade ou outra (as que o site não publica, ou, com o tipo pessoa, o aviso que não deu para ler).';
COMMENT ON COLUMN ml.avx_emails.dominio IS 'Só o domínio de quem mandou (exemplo.com); vazio se não deu para ler.';
COMMENT ON COLUMN ml.avx_emails.tipo IS 'pessoa (avisa logo) ou duvida (parece cobrança falsa, propaganda ou aviso automático: junta no aviso do dia).';
COMMENT ON COLUMN ml.avx_emails.anexo IS 'Se veio com anexo. O anexo nunca é aberto nem baixado.';
COMMENT ON COLUMN ml.avx_emails.recebido_em IS 'Quando chegou ao 33.';
COMMENT ON COLUMN ml.avx_emails.lote IS 'A rodada que está avisando.';
COMMENT ON COLUMN ml.avx_emails.pego_em IS 'Quando a rodada pegou.';
COMMENT ON COLUMN ml.avx_emails.avisado_em IS 'Quando o Jean foi avisado.';
CREATE INDEX IF NOT EXISTS avx_emails_por_avisar ON ml.avx_emails (tipo, id) WHERE avisado_em IS NULL;
REVOKE ALL ON ml.avx_emails FROM PUBLIC;

-- ---------- 3. O segredo, pelo Jean ----------
CREATE OR REPLACE FUNCTION ml.avx_email_guardar_segredo(p_segredo text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text := btrim(COALESCE(p_segredo, '')); v_era boolean;
BEGIN
  IF v !~ '^whsec_[A-Za-z0-9+/=]{20,200}$' THEN RETURN 'Não guardei: o segredo começa com whsec_ e vem inteiro do Resend.'; END IF;
  BEGIN
    PERFORM decode(substr(v, 7), 'base64');
  EXCEPTION WHEN OTHERS THEN RETURN 'Não guardei: o segredo veio cortado. Copie de novo no Resend.';
  END;
  INSERT INTO ml.avx_email_config (id, segredo) VALUES (true, v)
  ON CONFLICT (id) DO UPDATE SET segredo = EXCLUDED.segredo, gravado_em = now();
  SELECT t.ligado INTO v_era FROM ml.touch_points t WHERE t.nome = 'avx.email' FOR UPDATE;
  IF v_era IS FALSE THEN
    UPDATE ml.touch_points SET ligado = true, mudado_em = now(), mudado_por = 'jean' WHERE nome = 'avx.email';
    INSERT INTO ml.touch_points_registro (nome, de, para) VALUES ('avx.email', false, true);
  END IF;
  RETURN 'Pronto: segredo guardado e avx.email ligado.';
END
$fn$;
COMMENT ON FUNCTION ml.avx_email_guardar_segredo(text) IS 'O Jean, no terminal do banco: guarda o segredo da assinatura do webhook do Resend e liga o avx.email, com o registro (DEC-529). Nunca devolve o segredo.';
REVOKE ALL ON FUNCTION ml.avx_email_guardar_segredo(text) FROM PUBLIC;

-- ---------- 4. A conta da assinatura ----------
-- O HMAC-SHA256 (RFC 2104) só com o sha256 do Postgres: o banco dela não tem a extensão pgcrypto.
CREATE OR REPLACE FUNCTION ml.hmac_sha256(p_texto bytea, p_chave bytea)
RETURNS bytea
LANGUAGE plpgsql IMMUTABLE STRICT
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k bytea := CASE WHEN length(p_chave) > 64 THEN sha256(p_chave) ELSE p_chave END; i bytea; o bytea;
BEGIN
  k := k || decode(repeat('00', 64 - length(k)), 'hex');
  i := k; o := k;
  FOR n IN 0..63 LOOP
    i := set_byte(i, n, get_byte(k, n) # 54);
    o := set_byte(o, n, get_byte(k, n) # 92);
  END LOOP;
  RETURN sha256(o || sha256(i || p_texto));
END
$fn$;
COMMENT ON FUNCTION ml.hmac_sha256(bytea, bytea) IS 'O HMAC-SHA256 do texto com a chave, sem extensão (DEC-529).';
REVOKE ALL ON FUNCTION ml.hmac_sha256(bytea, bytea) FROM PUBLIC;

-- ---------- 5. Pessoa ou dúvida ----------
-- Só o que vem no aviso do Resend, sem abrir o e-mail. Na dúvida, "duvida": nada é descartado, só espera o aviso do dia.
-- O privacidade@ (os pedidos da LGPD) avisa sempre logo.
CREATE OR REPLACE FUNCTION ml.avx_email_tipo(p_caixa text, p_quem text, p_assunto text, p_message_id text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_caixa = 'privacidade' THEN 'pessoa'
    WHEN p_caixa IS DISTINCT FROM 'sac' THEN 'duvida'
    -- Sem o Message-ID, que todo programa de e-mail põe: o Resend inventa um com este fim.
    WHEN COALESCE(p_message_id, '') ~* 'missing-id@inbound\.resend\.dev' THEN 'duvida'
    -- O remetente automático.
    WHEN COALESCE(p_quem, '') ~* '^(no[-_.]?reply|nao[-_.]?responda|mailer-daemon|postmaster|notifications?|notificac(ao|oes)|newsletter|bounces?)([-_.+0-9]|$)' THEN 'duvida'
    -- A cobrança em inglês no assunto, quando não é resposta a um e-mail. Boleto, fatura, cobrança, nota fiscal e vencido são
    -- palavras de cliente: sozinhas, avisam logo; só com um dos sinais de cima esperam o aviso do dia.
    WHEN COALESCE(p_assunto, '') !~* '^\s*(re|res|enc|fw|fwd)\s*:'
     AND COALESCE(p_assunto, '') ~* '\m(payments?|billing|invoices?|subscription|purchase order|past due|overdue|suspended)\M' THEN 'duvida'
    ELSE 'pessoa'
  END;
$fn$;
COMMENT ON FUNCTION ml.avx_email_tipo(text, text, text, text) IS 'O e-mail da AVX é de pessoa (avisa logo) ou de dúvida (junta no aviso do dia)? Pela caixa, o remetente automático, a falta do Message-ID e a cobrança em inglês no assunto (a palavra de cobrança em português, sozinha, não conta); o privacidade@ avisa sempre logo (DEC-529, trava 161).';
REVOKE ALL ON FUNCTION ml.avx_email_tipo(text, text, text, text) FROM PUBLIC;

-- ---------- 6. Receber ----------
-- Devolve só o código HTTP e o motivo. 503 (sem o segredo) faz o Resend tentar de novo por horas: o e-mail que chega
-- entre criar o webhook e guardar o segredo não se perde. O "parar tudo" não para isto: é aviso ao Jean, não fala com ninguém.
-- Nunca levanta erro: o nó do n8n escreve os valores dentro da consulta, e o Postgres grava no log a consulta que falha,
-- com o endereço e o assunto. Todo erro é pego aqui dentro (o que é pego não vai ao log): o e-mail que não deu para ler
-- vira um aviso genérico, e, se nem isso der, volta 500, e o Resend tenta de novo.
CREATE OR REPLACE FUNCTION ml.avx_email_receber(p_id text, p_hora text, p_corpo_b64 text, p_assinatura text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_seg text; v_corpo bytea; v_calc text; d jsonb; v_caixas text[]; v_caixa text; v_de text; v_quem text; v_dom text; v_email text; v_reserva text;
BEGIN
  SELECT c.segredo INTO v_seg FROM ml.avx_email_config c WHERE c.id;
  IF v_seg IS NULL THEN RETURN jsonb_build_object('codigo', 503, 'motivo', 'sem_segredo'); END IF;
  IF COALESCE(p_id, '') !~ '^[A-Za-z0-9_-]{1,100}$' OR COALESCE(p_hora, '') !~ '^[0-9]{9,11}$'
     OR COALESCE(p_assinatura, '') = '' OR length(p_assinatura) > 1000 OR COALESCE(p_corpo_b64, '') = '' THEN
    RETURN jsonb_build_object('codigo', 401, 'motivo', 'sem_assinatura');
  END IF;
  IF length(p_corpo_b64) > 700000 THEN RETURN jsonb_build_object('codigo', 413, 'motivo', 'grande_demais'); END IF;
  IF abs(extract(epoch FROM clock_timestamp())::bigint - p_hora::bigint) > 300 THEN RETURN jsonb_build_object('codigo', 401, 'motivo', 'fora_do_prazo'); END IF;
  BEGIN
    v_corpo := decode(p_corpo_b64, 'base64');
  EXCEPTION WHEN OTHERS THEN RETURN jsonb_build_object('codigo', 401, 'motivo', 'corpo_ilegivel');
  END;
  v_calc := 'v1,' || encode(ml.hmac_sha256(convert_to(p_id || '.' || p_hora || '.', 'UTF8') || v_corpo, decode(substr(v_seg, 7), 'base64')), 'base64');
  IF NOT v_calc = ANY (regexp_split_to_array(btrim(p_assinatura), '\s+')) THEN RETURN jsonb_build_object('codigo', 401, 'motivo', 'assinatura_errada'); END IF;

  IF NOT EXISTS (SELECT 1 FROM ml.touch_points t WHERE t.nome = 'avx.email' AND t.ligado AND t.construido) THEN
    RETURN jsonb_build_object('codigo', 200, 'motivo', 'desligado');
  END IF;
  -- O código de reserva, do código do aviso do Resend (o mesmo quando ele tenta de novo), para o que vier sem o do e-mail.
  v_reserva := 'sem-codigo-' || left(encode(sha256(convert_to(p_id, 'UTF8')), 'hex'), 32);

  BEGIN
    -- O \u0000 e o meio emoji (um \ud83d solto) derrubam o jsonb: todos eles saem, também o emoji inteiro, que não faz falta
    -- aqui. A barra dupla (\\u0000 é texto, não escape) fica como está.
    d := regexp_replace(convert_from(v_corpo, 'UTF8'), '(\\\\)|\\u(?:0000|[dD][89a-fA-F][0-9a-fA-F]{2})', '\1', 'g')::jsonb;
    IF d->>'type' IS DISTINCT FROM 'email.received' THEN RETURN jsonb_build_object('codigo', 200, 'motivo', 'outro_evento'); END IF;
    d := d->'data';
    IF jsonb_typeof(d->'to') IS NULL AND jsonb_typeof(d->'received_for') IS NULL THEN RAISE EXCEPTION 'sem_destinatario'; END IF;

    -- A conta do Resend é uma só, e todo webhook recebe os e-mails de todos os domínios dela: o que não é da AVX sai aqui, sem
    -- guardar nada. O "+algo" (privacidade+x) é da mesma caixa.
    SELECT array_agg(split_part(lower(m[1]), '+', 1)) INTO v_caixas
    FROM unnest(ARRAY['to', 'cc', 'bcc', 'received_for']) k
    CROSS JOIN LATERAL jsonb_array_elements_text(CASE jsonb_typeof(d->k) WHEN 'array' THEN d->k WHEN 'string' THEN jsonb_build_array(d->k) ELSE '[]'::jsonb END) e(txt)
    CROSS JOIN LATERAL regexp_matches(e.txt, '([^[:space:]<>@,;"]+)@avxautomacao\.com\.br(?![a-z0-9.-])', 'gi') m;
    IF v_caixas IS NULL THEN RETURN jsonb_build_object('codigo', 200, 'motivo', 'de_outro_dominio'); END IF;
    v_caixa := CASE WHEN 'privacidade' = ANY (v_caixas) THEN 'privacidade' WHEN 'sac' = ANY (v_caixas) THEN 'sac' ELSE 'outra' END;

    -- Quem mandou: o endereço entre < e >, se houver (o nome pode trazer outro endereço, para enganar).
    v_de := lower(btrim(COALESCE(d->>'from', '')));
    v_de := COALESCE(substring(v_de from '<([^<>]*)>\s*$'), v_de);
    v_quem := left(split_part(v_de, '@', 1), 100);
    v_dom := COALESCE(substring(v_de from '@([a-z0-9-]+(?:\.[a-z0-9-]+)+)$'), '');
    IF length(v_dom) > 60 THEN v_dom := ''; END IF;
    -- Sem laço: o e-mail que sai dos domínios do Jean (o próprio aviso de reserva dela, a resposta dele com cópia) não avisa.
    IF v_dom IN ('avxautomacao.com.br', 'duartecavalheiro.com', 'rxsync.com.br') THEN RETURN jsonb_build_object('codigo', 200, 'motivo', 'da_casa'); END IF;

    v_email := d->>'email_id';
    IF COALESCE(v_email, '') !~ '^[A-Za-z0-9-]{8,64}$' THEN v_email := v_reserva; END IF;
    INSERT INTO ml.avx_emails (email_id, caixa, dominio, tipo, anexo)
    VALUES (v_email, v_caixa, v_dom, ml.avx_email_tipo(v_caixa, v_quem, left(d->>'subject', 500), left(d->>'message_id', 500)),
            CASE WHEN jsonb_typeof(d->'attachments') = 'array' THEN jsonb_array_length(d->'attachments') > 0 ELSE false END)
    ON CONFLICT (email_id) DO NOTHING;
    RETURN jsonb_build_object('codigo', 200, 'motivo', CASE WHEN FOUND THEN 'guardado' ELSE 'repetido' END);
  EXCEPTION WHEN OTHERS THEN
    -- Não deu para ler. Se o corpo nem cita a AVX, é de outro domínio; senão, o aviso genérico, sem nada do e-mail.
    IF position('avxautomacao.com.br' IN lower(encode(v_corpo, 'escape'))) = 0 THEN RETURN jsonb_build_object('codigo', 200, 'motivo', 'de_outro_dominio'); END IF;
    INSERT INTO ml.avx_emails (email_id, caixa, tipo) VALUES (v_reserva, 'outra', 'pessoa') ON CONFLICT (email_id) DO NOTHING;
    RETURN jsonb_build_object('codigo', 200, 'motivo', CASE WHEN FOUND THEN 'guardado_sem_ler' ELSE 'repetido' END);
  END;
EXCEPTION WHEN query_canceled OR OTHERS THEN
  RETURN jsonb_build_object('codigo', 500, 'motivo', 'falha');
END
$fn$;
COMMENT ON FUNCTION ml.avx_email_receber(text, text, text, text) IS 'Workflow 33: confere a assinatura do Resend sobre o corpo cru, joga fora o que não é da AVX e guarda, uma vez, a caixa, o domínio de quem mandou, o tipo e se tem anexo; o que não dá para ler vira um aviso genérico; devolve o código HTTP e o motivo, nunca nada do e-mail, e nunca levanta erro, para o corpo não ir ao log (DEC-529, trava 161).';
REVOKE ALL ON FUNCTION ml.avx_email_receber(text, text, text, text) FROM PUBLIC;

-- ---------- 7. A rodada do aviso ----------
CREATE OR REPLACE FUNCTION ml.avx_emails_da_rodada(p_agora timestamptz DEFAULT now())
RETURNS TABLE (lote text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_lote uuid := gen_random_uuid(); v_tipo text; v_local timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  DELETE FROM ml.avx_emails a WHERE a.recebido_em < p_agora - interval '30 days';
  IF NOT EXISTS (SELECT 1 FROM ml.touch_points t WHERE t.nome = 'avx.email' AND t.ligado AND t.construido) THEN RETURN; END IF;
  -- Uma rodada de cada vez.
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.avx_emails_da_rodada')) THEN RETURN; END IF;
  -- A rodada presa 15 minutos (o n8n caiu no meio) volta: melhor um aviso repetido que um cliente perdido.
  UPDATE ml.avx_emails a SET lote = NULL, pego_em = NULL WHERE a.avisado_em IS NULL AND a.pego_em < p_agora - interval '15 minutes';
  IF EXISTS (SELECT 1 FROM ml.avx_emails a WHERE a.lote IS NOT NULL AND a.avisado_em IS NULL) THEN RETURN; END IF;
  IF EXISTS (SELECT 1 FROM ml.avx_emails a WHERE a.tipo = 'pessoa' AND a.avisado_em IS NULL)
     AND NOT EXISTS (SELECT 1 FROM ml.avx_emails a WHERE a.tipo = 'pessoa' AND a.avisado_em > p_agora - interval '30 minutes') THEN
    v_tipo := 'pessoa';
  ELSIF v_local::time >= time '18:00' AND EXISTS (SELECT 1 FROM ml.avx_emails a WHERE a.tipo = 'duvida' AND a.avisado_em IS NULL)
     AND NOT EXISTS (SELECT 1 FROM ml.avx_emails a WHERE a.tipo = 'duvida' AND (a.avisado_em AT TIME ZONE 'America/Sao_Paulo')::date = v_local::date) THEN
    v_tipo := 'duvida';
  ELSE RETURN;
  END IF;
  UPDATE ml.avx_emails a SET lote = v_lote, pego_em = p_agora WHERE a.tipo = v_tipo AND a.avisado_em IS NULL;
  RETURN QUERY
  SELECT v_lote::text, v_tipo || ' sac ' || count(*) FILTER (WHERE a.caixa = 'sac') || ' privacidade ' || count(*) FILTER (WHERE a.caixa = 'privacidade')
         || ' outra ' || count(*) FILTER (WHERE a.caixa = 'outra') || ' anexo ' || count(*) FILTER (WHERE a.anexo)
         || COALESCE((SELECT ' de ' || string_agg(x.dominio, ' ') FROM (SELECT b.dominio FROM ml.avx_emails b WHERE b.lote = v_lote AND b.dominio <> ''
                       GROUP BY b.dominio ORDER BY count(*) DESC, b.dominio LIMIT 3) x), '')
  FROM ml.avx_emails a WHERE a.lote = v_lote;
END
$fn$;
COMMENT ON FUNCTION ml.avx_emails_da_rodada(timestamptz) IS 'Workflow 33, a cada minuto: o aviso que sai agora, um só, com as contagens por caixa, os anexos e até 3 domínios. O de pessoa, no máximo um a cada 30 minutos; o de dúvida, um por dia, a partir das 18h. Só fica avisado pela ml.avx_emails_avisados. Tira o que tem mais de 30 dias (DEC-529, trava 161).';
REVOKE ALL ON FUNCTION ml.avx_emails_da_rodada(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.avx_emails_avisados(p_lote text, p_saiu boolean)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  IF COALESCE(p_lote, '') !~ '^[0-9a-f-]{36}$' THEN RETURN 0; END IF;
  UPDATE ml.avx_emails a SET avisado_em = CASE WHEN p_saiu THEN now() END, lote = CASE WHEN p_saiu THEN a.lote END, pego_em = CASE WHEN p_saiu THEN a.pego_em END
  WHERE a.lote = p_lote::uuid AND a.avisado_em IS NULL;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.avx_emails_avisados(text, boolean) IS 'Workflow 33: o 30 voltou bem, a rodada fica avisada; o 30 falhou, a rodada volta para o minuto seguinte (DEC-529).';
REVOKE ALL ON FUNCTION ml.avx_emails_avisados(text, boolean) FROM PUBLIC;
