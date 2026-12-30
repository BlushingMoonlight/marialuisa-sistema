-- 283_leads_do_site_no_resumo_de_sexta.sql — Na sexta, o Jean vê até onde foram os leads do site da RXSync, em números e sem
-- nome (DEC-534; seção 3.10 de docs/fluxo/negocios.md).
-- Quem usa: o 31 (a ml.resumos_a_mandar) e o 93 (o gatilho da ml.api_eventos).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: só preenche a tabela nova com o que ela já sabia (o cadastro concluído e o go-live).
-- O que é:
--   1. A ml.passos_do_lead: quem criou a conta, conectou o WhatsApp e pagou, pelo evento da RXSync, uma vez cada.
--   2. A ml.funil_da_rxsync: deixou o contato, respondeu, criou a conta, conectou e pagou; quem deixou o contato na semana e em
--      30 dias. A semana vai de sexta 17h40 a sexta 17h40, e ninguém fica entre duas. Cada pessoa conta uma vez, também com dois
--      números e o mesmo e-mail. Só o site: a prospecção fria fica fora, e também quem está no "não responde".
--   2b. O teste nosso não conta: o Jean anota no CRM "não conta, é teste nosso", e a pessoa sai das contas (a nao_conta_em); "volta a
--      contar" desfaz. É a nota de sempre, sem comando novo.
--   3. A ml.resumos_a_mandar (a do sql/271) leva os números na sexta: no resumo da semana ou, com ele desligado, no do dia.
-- Só com o touch point `rxsync.funil`, que nasce construído e desligado (trava 87). Só o Jean recebe.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('rxsync.funil', 'rxsync', 'contar ao Jean, na sexta, até onde foram os leads do site, em números e sem nome (DEC-534)', false, true, 39)
ON CONFLICT (nome) DO NOTHING;

CREATE TABLE IF NOT EXISTS ml.passos_do_lead (
  contato_id bigint      NOT NULL REFERENCES ml.contatos (id) ON DELETE CASCADE,
  passo      text        NOT NULL CHECK (passo IN ('conta', 'conectou', 'pagou')),
  ref        text        CHECK (length(ref) <= 60),
  em         timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (contato_id, passo)
);
CREATE INDEX IF NOT EXISTS passos_do_lead_ref ON ml.passos_do_lead (ref);
COMMENT ON TABLE  ml.passos_do_lead IS 'Até onde foi cada lead do site da RXSync, pelo evento dela (DEC-534): só o passo e a data, para a contagem de sexta.';
COMMENT ON COLUMN ml.passos_do_lead.contato_id IS 'O contato; a linha sai junto com ele.';
COMMENT ON COLUMN ml.passos_do_lead.passo IS 'conta (cadastro concluído), conectou (o primeiro go-live) ou pagou (o primeiro pagamento).';
COMMENT ON COLUMN ml.passos_do_lead.ref IS 'O código da clínica na RXSync, para casar o aviso que vem sem telefone.';
COMMENT ON COLUMN ml.passos_do_lead.em IS 'Quando o evento chegou.';

-- ---------- O que não conta ----------
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS nao_conta_em timestamptz;
COMMENT ON COLUMN ml.contatos.nao_conta_em IS 'Desde quando este contato fica fora das contas dos leads, porque o Jean anotou que é teste nosso; não muda mais nada (DEC-534).';

-- "Não conta" só vale sozinho, entre as vírgulas e os pontos: "não conta os pacientes por dia" é sobre a clínica. E "está em
-- teste" é a clínica no teste grátis, não um teste nosso.
CREATE OR REPLACE FUNCTION ml.diz_que_nao_conta(p_texto text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(bool_or(
    t ~ '^((essa|esta|esse|este|a|o) (pessoa|contato|lead|numero|conta) |ela |ele |isso |isto |esse |essa )?nao (conta|contar|contem|conte)( (mais|como lead|na conta|nas contas|nos numeros|nos leads|no resumo|no relatorio))*$'
    OR t ~ '\m(teste nosso|nosso teste|testes nossos|nossos testes)\M'
    OR t ~ '^((essa|esta|esse|este|a|o) (pessoa|contato|lead|numero|conta|cadastro) |ela |ele |isso |isto |esse |essa |porque |pois )*(e|era|foi) (so |apenas )?(um |uma |de )?(conta de |contato de |cadastro de |lead de )?teste( (meu|minha|do jean|interno|da equipe))?$'
    OR t ~ '^(conta|contato|cadastro|lead|numero) de teste$'), false)
  FROM (SELECT ml.texto_plano(x) AS t FROM regexp_split_to_table(COALESCE(p_texto, ''), '[,.;:!()\n]+') x) y;
$fn$;
COMMENT ON FUNCTION ml.diz_que_nao_conta(text) IS 'Se a nota do Jean diz que a pessoa é teste nosso ou não conta como lead (DEC-534); "não conta os pacientes por dia" e "está em teste" não dizem.';
REVOKE ALL ON FUNCTION ml.diz_que_nao_conta(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.nota_que_nao_conta()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := ml.texto_plano(NEW.texto);
BEGIN
  -- Só a nota do Jean; a dela e o texto de terceiro nunca tiram ninguém da conta.
  IF NEW.quem IS DISTINCT FROM 'jean' THEN RETURN NULL; END IF;
  IF t ~ '\m(volta a contar|volta pras? contas?|volta para as? contas?|conta de novo|pode contar de novo|nao e (mais )?teste)\M' THEN
    UPDATE ml.contatos SET nao_conta_em = NULL WHERE pessoa_id = NEW.pessoa_id AND nao_conta_em IS NOT NULL;
    -- A nota antiga sai, para o Jean poder anotar de novo o contrário.
    DELETE FROM ml.notas_pessoa WHERE pessoa_id = NEW.pessoa_id AND id <> NEW.id AND quem = 'jean' AND ml.diz_que_nao_conta(texto);
  ELSIF ml.diz_que_nao_conta(NEW.texto) THEN
    UPDATE ml.contatos SET nao_conta_em = now() WHERE pessoa_id = NEW.pessoa_id AND nao_conta_em IS NULL;
    DELETE FROM ml.notas_pessoa WHERE pessoa_id = NEW.pessoa_id AND id <> NEW.id AND quem = 'jean' AND ml.texto_plano(texto) ~ '\m(volta a contar|conta de novo|pode contar de novo|nao e (mais )?teste)\M';
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.nota_que_nao_conta() IS 'Gatilho da ml.notas_pessoa (DEC-534): a nota do Jean "não conta, é teste nosso" tira a pessoa das contas dos leads, e "volta a contar" devolve.';
REVOKE ALL ON FUNCTION ml.nota_que_nao_conta() FROM PUBLIC;
DROP TRIGGER IF EXISTS nota_que_nao_conta ON ml.notas_pessoa;
CREATE TRIGGER nota_que_nao_conta AFTER INSERT ON ml.notas_pessoa FOR EACH ROW EXECUTE FUNCTION ml.nota_que_nao_conta();

-- ---------- O passo de cada lead ----------
CREATE OR REPLACE FUNCTION ml.anotar_passo_do_lead()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_passo text; v_contato bigint;
BEGIN
  v_passo := CASE OLD.tipo WHEN 'ficha.concluida' THEN 'conta' WHEN 'cliente.golive' THEN 'conectou' WHEN 'cliente.pagou' THEN 'pagou' END;
  IF v_passo IS NULL OR (OLD.ref_externa IS NULL AND OLD.telefone_hmac IS NULL) THEN RETURN NULL; END IF;
  -- Pelo código que o cadastro concluído guardou; depois, pelo telefone; por último, pelo código do contato.
  v_contato := COALESCE(
    (SELECT p.contato_id FROM ml.passos_do_lead p WHERE p.ref = OLD.ref_externa ORDER BY p.em DESC, p.contato_id DESC LIMIT 1),
    (SELECT k.id FROM ml.contatos k WHERE k.marca = OLD.marca AND k.numero_hmac = OLD.telefone_hmac AND k.esquecido_em IS NULL AND k.apagado_em IS NULL ORDER BY k.ativo DESC, k.id DESC LIMIT 1),
    (SELECT k.id FROM ml.contatos k WHERE k.marca = OLD.marca AND OLD.ref_externa IN (k.ref_clinica, k.ref_externa) AND k.esquecido_em IS NULL AND k.apagado_em IS NULL ORDER BY k.ativo DESC, k.id DESC LIMIT 1));
  IF v_contato IS NOT NULL THEN
    INSERT INTO ml.passos_do_lead (contato_id, passo, ref, em) VALUES (v_contato, v_passo, OLD.ref_externa, OLD.recebido_em)
    -- A conta nova da mesma pessoa troca o código, para os avisos dela casarem; a data é a da primeira.
    ON CONFLICT (contato_id, passo) DO UPDATE SET ref = COALESCE(EXCLUDED.ref, passos_do_lead.ref);
  END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN
  -- A contagem nunca segura o evento.
  RAISE WARNING 'passo do lead não anotado: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_passo_do_lead() IS 'Gatilho da ml.api_eventos (DEC-534): guarda o passo do lead quando o evento da RXSync é trabalhado.';
REVOKE ALL ON FUNCTION ml.anotar_passo_do_lead() FROM PUBLIC;
DROP TRIGGER IF EXISTS passo_do_lead ON ml.api_eventos;
CREATE TRIGGER passo_do_lead AFTER UPDATE OF estado ON ml.api_eventos FOR EACH ROW
  WHEN (OLD.estado = 'a_trabalhar' AND NEW.estado = 'trabalhado' AND OLD.marca = 'rxsync') EXECUTE FUNCTION ml.anotar_passo_do_lead();

-- O que ela já sabia.
INSERT INTO ml.passos_do_lead (contato_id, passo, ref, em)
SELECT x.contato_id, x.passo, COALESCE(k.ref_clinica, substring(k.ref_externa from '^CLI-.+$')), x.em
FROM (SELECT o.contato_id, 'conta' AS passo, min(o.em) AS em FROM ml.origens_do_contato o WHERE o.marca = 'rxsync' AND o.evento = 'ficha.concluida' GROUP BY 1
      UNION ALL
      SELECT r.contato_id, 'conectou', min(r.criada_em) FROM ml.retomadas r WHERE r.marca = 'rxsync' AND r.gatilho = 'cliente.golive' GROUP BY 1) x
  JOIN ml.contatos k ON k.id = x.contato_id
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION ml.funil_da_rxsync(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A mesma pessoa em dois contatos, ou em duas entradas, conta uma vez: a pessoa do CRM, senão o número; e o mesmo e-mail junta
  -- dois números.
  WITH base AS (
    SELECT k.id, COALESCE('p' || k.pessoa_id, 'n' || k.numero_hmac, 'c' || k.id) AS b, NULLIF(lower(btrim(k.email)), '') AS email, k.so_robo_em,
      k.nao_conta_em IS NOT NULL OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) AS fora
    FROM ml.contatos k),
  pelo_email AS (SELECT id, b, fora, so_robo_em, CASE WHEN email IS NULL THEN b ELSE min(b) OVER (PARTITION BY email) END AS e FROM base),
  chave AS (SELECT id, so_robo_em, min(e) OVER (PARTITION BY b) AS quem, fora FROM pelo_email),
  -- O teste nosso e o "não responde" tiram a pessoa inteira, por qualquer contato dela.
  fora AS (SELECT DISTINCT quem FROM chave WHERE fora),
  lead AS (
    SELECT c.quem, min(o.em) AS em
    FROM ml.origens_do_contato o JOIN chave c ON c.id = o.contato_id
    WHERE o.marca = 'rxsync' AND o.evento IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado')
      AND c.quem NOT IN (SELECT f.quem FROM fora f)
    GROUP BY 1),
  passo AS (SELECT c.quem, p.passo FROM ml.passos_do_lead p JOIN chave c ON c.id = p.contato_id),
  resposta AS (
    -- Uma pessoa, e não a resposta automática da clínica.
    SELECT c.quem, max(m.criada_em) AS em
    FROM ml.mensagens m JOIN chave c ON c.id = m.contato_id JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE m.direcao = 'entrada' AND m.automatica IS NULL AND c.so_robo_em IS NULL AND 'rxsync' IN (k.marca, mi.negocio) GROUP BY 1),
  conta AS (
    SELECT j.nome, count(*) AS contato,
      count(*) FILTER (WHERE EXISTS (SELECT 1 FROM resposta r WHERE r.quem = l.quem AND r.em >= l.em)) AS respondeu,
      count(*) FILTER (WHERE EXISTS (SELECT 1 FROM passo p WHERE p.quem = l.quem AND p.passo = 'conta')) AS conta,
      count(*) FILTER (WHERE EXISTS (SELECT 1 FROM passo p WHERE p.quem = l.quem AND p.passo = 'conectou')) AS conectou,
      count(*) FILTER (WHERE EXISTS (SELECT 1 FROM passo p WHERE p.quem = l.quem AND p.passo = 'pagou')) AS pagou
    FROM lead l JOIN (VALUES ('semana', 7), ('mes', 30)) j(nome, dias)
      -- De 17h40 a 17h40, a hora do resumo: quem chega na sexta depois dele entra na semana seguinte.
      ON l.em >= ((p_dia - j.dias) + time '17:40') AT TIME ZONE 'America/Sao_Paulo' AND l.em < (p_dia + time '17:40') AT TIME ZONE 'America/Sao_Paulo'
    GROUP BY 1),
  -- O passo que a RXSync nunca contou não é zero: é "não sei".
  sabe AS (
    SELECT EXISTS (SELECT 1 FROM ml.passos_do_lead WHERE passo = 'conectou') AS conectou, EXISTS (SELECT 1 FROM ml.passos_do_lead WHERE passo = 'pagou') AS pagou)
  SELECT jsonb_object_agg(j.nome, jsonb_build_object('contato', COALESCE(c.contato, 0), 'respondeu', COALESCE(c.respondeu, 0), 'conta', COALESCE(c.conta, 0),
           'conectou', CASE WHEN s.conectou THEN COALESCE(c.conectou, 0) END, 'pagou', CASE WHEN s.pagou THEN COALESCE(c.pagou, 0) END))
  FROM (VALUES ('semana'), ('mes')) j(nome) LEFT JOIN conta c ON c.nome = j.nome, sabe s;
$fn$;
COMMENT ON FUNCTION ml.funil_da_rxsync(date) IS 'Os leads do site da RXSync em números (DEC-534): quem deixou o contato na semana (de sexta 17h40 a sexta 17h40) e em 30 dias, fora o teste nosso e o "não responde", e quantos responderam, criaram a conta, conectaram o WhatsApp e pagaram; nulo no passo que a RXSync ainda não contou. Nunca quem.';
REVOKE ALL ON FUNCTION ml.funil_da_rxsync(date) FROM PUBLIC;

-- A do sql/271, com os leads do site na sexta.
CREATE OR REPLACE FUNCTION ml.resumos_a_mandar(p_agora timestamp with time zone DEFAULT now())
RETURNS TABLE(tipo text, detalhe text, frases jsonb)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_agora timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
  v_dia date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_dow int := extract(isodow FROM (p_agora AT TIME ZONE 'America/Sao_Paulo'))::int;
  v_dados jsonb;
  v_chegou jsonb;
  v_chat jsonb;
  v_novas jsonb;
BEGIN
  DELETE FROM ml.resumos WHERE criado_em < p_agora - interval '90 days';
  IF v_dow = 5 AND v_agora::time >= time '17:40' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_semana') THEN
    v_dados := ml.resumo_da_semana(v_dia);
    -- Como chegaram, pela boca deles, na semana (DEC-455): por marca, a contagem, quantas batem com o link e a "outra".
    v_chegou := ml.como_chegou_da_semana(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    -- Os leads do site da RXSync, da semana e dos 30 dias (DEC-534).
    IF ml.touch_point_ligado('rxsync.funil') THEN v_dados := v_dados || jsonb_build_object('funil', ml.funil_da_rxsync(v_dia)); END IF;
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_semana', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      tipo := 'resumo_semana'; detalhe := v_dados::text; frases := ml.frases_da_semana(v_dia);
      RETURN NEXT;
    END IF;
  END IF;
  IF v_dow BETWEEN 1 AND 5 AND v_agora::time >= time '17:50' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_dia') THEN
    v_dados := ml.resumo_do_dia(v_dia);
    IF ml.touch_point_ligado('geral.melhorias') THEN v_dados := v_dados || jsonb_build_object('melhorias', ml.melhorias_do_dia(v_dia)); END IF;
    -- Como chegaram, pela boca deles, hoje (DEC-455): por marca, quantos disseram cada fonte.
    v_chegou := ml.como_chegou_do_dia(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    -- O chat do site da AVX (DEC-456, DEC-502): as conversas e quantas deixaram o contato, só com conversa no dia.
    v_chat := ml.chat_site_do_dia(v_dia);
    IF COALESCE((v_chat->>'conversas')::int, 0) > 0 THEN v_dados := v_dados || jsonb_build_object('chat_site', v_chat); END IF;
    -- Com o resumo da semana desligado, os leads do site vão no do dia da sexta (DEC-534).
    IF v_dow = 5 AND ml.touch_point_ligado('rxsync.funil') AND NOT ml.touch_point_ligado('geral.resumo_semana') THEN
      v_dados := v_dados || jsonb_build_object('funil', ml.funil_da_rxsync(v_dia));
    END IF;
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_dia', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      -- O que saiu da hora (DEC-522, trava 155) vai junto, agrupado, e fica marcado; só conta como dito quando o 30 anota
      -- o aviso (a ml.registrar_aviso). Os nomes vão só ao 30, nunca à ml.resumos, que guarda números.
      UPDATE ml.avisos_do_resumo SET resumo_em = now() WHERE dito_em IS NULL;
      v_novas := ml.novidades_do_resumo();
      IF (v_novas->>'total')::int > 0 THEN v_dados := v_dados || jsonb_build_object('novidades', v_novas); END IF;
      tipo := 'resumo_dia'; detalhe := v_dados::text; frases := '[]'::jsonb;
      RETURN NEXT;
    END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.resumos_a_mandar(timestamptz) IS 'Workflow 31 (sem argumento, agora; o teste passa a hora): o resumo do dia (dias úteis, a partir das 17h50), com o que saiu da hora (DEC-522), e o da semana (sexta, a partir das 17h40), até as 23h, uma vez por dia, com o touch point ligado (seção 7.10, DEC-247, DEC-262). Na sexta, os leads do site da RXSync em números, com o rxsync.funil ligado (DEC-534).';
REVOKE ALL ON FUNCTION ml.resumos_a_mandar(timestamptz) FROM PUBLIC;
