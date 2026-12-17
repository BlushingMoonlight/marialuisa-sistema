-- 232_email_do_contato_pelo_jean.sql — O Jean grava o e-mail de um contato pelo WhatsApp (DEC-474; trava 29).
-- O que é: não havia como o Jean gravar o e-mail de um contato (o ml.contatos.email só vinha do site da AVX, DEC-331).
--   Agora, pelo 17, "o e-mail da escalada N é fulana@exemplo.com.br" (ou "e-mail do contato N, ...") grava o e-mail no
--   cadastro desse contato, com a origem "informado pelo Jean" e a data na ml.contatos.email_origem (a base legal é a
--   do contato). O e-mail sai no esquecer e no apagar, pelo gatilho contato_sem_email do sql/124, e a origem junto
--   (o gatilho contato_sem_email_origem daqui). Não manda nada a ninguém: sai direto, sem o "pode", como a frase da
--   mesma pessoa (DEC-452). Para que serve: a mesma pessoa que depois deixa esse e-mail no site da AVX ou da RXSync
--   (a ficha e o formulário, sql/124 e sql/146; as sugestões da mesma pessoa, sql/212) é reconhecida como esse contato,
--   e não como alguém novo; no esquecer, o e-mail entra embaralhado na lista dos esquecidos, para ela não voltar.
-- Quem usa: o 17 (o nó "Gravar o e-mail do contato").
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE, DROP TRIGGER IF EXISTS).
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS email_origem text CHECK (email_origem IS NULL OR length(email_origem) <= 120);
COMMENT ON COLUMN ml.contatos.email_origem IS 'De onde veio o e-mail, quando não foi do site da AVX: "informado pelo Jean em DD/MM/AAAA" (DEC-474). Sai com o e-mail.';
COMMENT ON COLUMN ml.contatos.email IS 'O e-mail, em minúsculas: dos contatos do site (a AVX desde a DEC-331; o RXSync desde a DEC-356) ou o que o Jean informou pelo WhatsApp (DEC-474, a origem na email_origem); junta a mesma pessoa, também com outro número, e guarda quem só deixou o e-mail; sai no esquecer e no apagar.';

-- A origem sai com o e-mail (o gatilho contato_sem_email do sql/124 apaga o e-mail no esquecer e no apagar).
CREATE OR REPLACE FUNCTION ml.contato_sem_email_origem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.email IS NULL OR NEW.esquecido_em IS NOT NULL OR NEW.apagado_em IS NOT NULL THEN NEW.email_origem := NULL; END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.contato_sem_email_origem() IS 'Gatilho da ml.contatos: sem o e-mail (o esquecer, o apagar), sem a origem dele (DEC-474).';
REVOKE ALL ON FUNCTION ml.contato_sem_email_origem() FROM PUBLIC;
DROP TRIGGER IF EXISTS contato_sem_email_origem ON ml.contatos;
CREATE TRIGGER contato_sem_email_origem BEFORE UPDATE OF esquecido_em, apagado_em, email, email_origem ON ml.contatos
  FOR EACH ROW EXECUTE FUNCTION ml.contato_sem_email_origem();

-- O 17: "o e-mail da escalada N é ..." ou "e-mail do contato N, ...". Confere o e-mail (um só, sem espaço), acha o
-- contato pela escalada (o número do aviso) ou pelo id do contato e grava. Recusa o contato esquecido, apagado, que pediu para sair ou de
-- grupo. Devolve o que fez, com o apelido (nunca o nome nem o número) e se trocou um e-mail que já estava.
CREATE OR REPLACE FUNCTION ml.email_do_contato_pelo_jean(p_ref text, p_id text, p_email text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_email text := lower(btrim(COALESCE(p_email, '')));
  v_id bigint := CASE WHEN COALESCE(p_id, '') ~ '^[0-9]{1,18}$' THEN p_id::bigint END;
  v_contato bigint;
  k ml.contatos;
BEGIN
  IF length(v_email) > 254 OR v_email !~ '^[a-z0-9._%+-]{1,64}@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,24}$' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'email_invalido');
  END IF;
  IF v_id IS NULL OR p_ref NOT IN ('escalada', 'contato') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  v_contato := CASE p_ref WHEN 'escalada' THEN (SELECT e.contato_id FROM ml.escaladas e WHERE e.id = v_id) ELSE v_id END;
  SELECT * INTO k FROM ml.contatos WHERE id = v_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  IF k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'esquecido'); END IF;
  IF k.tipo = 'grupo' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'grupo'); END IF;
  IF k.estado = 'saiu' OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'pediu_para_sair');
  END IF;
  IF k.email = v_email THEN
    RETURN jsonb_build_object('ok', true, 'ja_estava', true, 'apelido', ml.apelido_do_contato(k.id));
  END IF;
  UPDATE ml.contatos SET email = v_email, email_origem = 'informado pelo Jean em ' || to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
  WHERE id = k.id;
  RETURN jsonb_build_object('ok', true, 'trocou', k.email IS NOT NULL, 'apelido', ml.apelido_do_contato(k.id), 'email', v_email);
END
$fn$;
COMMENT ON FUNCTION ml.email_do_contato_pelo_jean(text, text, text) IS 'Workflow 17: grava o e-mail que o Jean informou no cadastro do contato da escalada ou do número dado, com a origem "informado pelo Jean" (DEC-474); recusa o e-mail inválido, o contato esquecido, apagado, de grupo ou que pediu para sair.';
REVOKE ALL ON FUNCTION ml.email_do_contato_pelo_jean(text, text, text) FROM PUBLIC;
