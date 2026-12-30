-- 277_nota_do_chat_e_agenda.sql — A nota da dúvida do chat do site diz que foi a pessoa que escreveu, e o "pode dizer"
-- das missões não afirma mais que o Google Agenda conecta direto (DEC-528).
--
-- O que é: a ml.nota_do_chat, a ml.duvida_do_chat_sem_vez (a do sql/262, só com a nota nova), a
--   ml.corrigir_agenda_do_google (a do sql/265, também com "conecta direto", sem o "se") e um gatilho na ml.missoes.
-- Quem usa: o 93 (a dúvida do chat de quem já está em conversa) e quem cria missão (o 10 e as outras funções).
-- Pode rodar de novo: sim (CREATE OR REPLACE e DROP TRIGGER IF EXISTS; o que já foi corrigido não muda outra vez).
-- Apaga dado: não. Muda dado de produção: sim, só texto: as notas que começam por "No chat do site: " e a frase antiga
--   da agenda no "pode dizer" das missões da RXSync que não acabaram. Nenhuma mensagem é criada, solta nem mudada.
--
-- O porquê: a nota levava só "No chat do site: " e as 100 primeiras letras da dúvida, sem aspas. Uma pergunta comprida
-- perdia o fim, com o ponto de interrogação, e parecia uma afirmação do site. O chat do site da RXSync não tem IA.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A nota do chat ----------
-- Entre aspas, com quem escreveu, e "…" quando foi cortada. Cabe nas 120 letras da ml.anotar_nota.
CREATE OR REPLACE FUNCTION ml.nota_do_chat(p_duvida text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN v.t = '' THEN NULL ELSE
    CASE WHEN position('?' IN v.t) > 0 THEN 'Perguntou' ELSE 'Escreveu' END || ' no chat do site: “'
    || CASE WHEN length(v.t) > 88 THEN btrim(left(v.t, 87)) || '…' ELSE v.t END || '”' END
  FROM (SELECT COALESCE(ml.texto_curto(translate(ml.frase_limpa(p_duvida, 1000), '“”', '""'), 1000), '') AS t) v;
$fn$;
COMMENT ON FUNCTION ml.nota_do_chat(text) IS 'A nota do CRM com a dúvida do chat do site: diz que foi a pessoa que perguntou ou escreveu, entre aspas, com "…" quando foi cortada (DEC-528).';
REVOKE ALL ON FUNCTION ml.nota_do_chat(text) FROM PUBLIC;

-- A do sql/262, só com a nota nova.
CREATE OR REPLACE FUNCTION ml.duvida_do_chat_sem_vez()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_contato bigint; v_pessoa bigint; v_quando timestamptz;
BEGIN
  SELECT k.id, k.pessoa_id INTO v_contato, v_pessoa FROM ml.contatos k JOIN ml.origens_do_contato o ON o.contato_id = k.id
  WHERE k.numero_hmac = OLD.telefone_hmac AND o.marca = OLD.marca AND o.evento = 'chat.iniciado' ORDER BY o.id DESC LIMIT 1;
  v_quando := LEAST((OLD.corpo->>'ocorrido_em')::timestamptz, OLD.recebido_em);
  IF v_contato IS NULL OR NOT (ml.falou_depois_do_evento(v_contato, OLD.marca, v_quando, false)
                               OR ml.em_conversa_no_cadastro(v_contato, OLD.marca)) THEN RETURN NEW; END IF;
  NEW.motivo := 'ja_em_conversa';
  IF v_pessoa IS NOT NULL AND jsonb_typeof(OLD.corpo->'dados') = 'object' THEN
    PERFORM ml.anotar_nota(v_pessoa, 'ela', ml.nota_do_chat(OLD.corpo->'dados'->>'duvida'));
  END IF;
  RETURN NEW;
EXCEPTION WHEN others THEN
  RAISE WARNING 'dúvida do chat sem nota: %', SQLSTATE;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.duvida_do_chat_sem_vez() IS 'Gatilho da ml.api_eventos: a dúvida do chat de quem já está em conversa vira nota do CRM, entre aspas e com quem escreveu (DEC-528), e o motivo do evento, ja_em_conversa (DEC-513, trava 97).';
REVOKE ALL ON FUNCTION ml.duvida_do_chat_sem_vez() FROM PUBLIC;

-- As notas que já existem. O texto inteiro não está mais no banco: a que tinha perto de 100 letras foi cortada.
UPDATE ml.notas_pessoa n SET texto = CASE WHEN length(v.t) >= 95 THEN 'Escreveu no chat do site: “' || btrim(left(v.t, 87)) || '…”'
                                          ELSE ml.nota_do_chat(v.t) END
FROM (SELECT id, substr(texto, length('No chat do site: ') + 1) AS t FROM ml.notas_pessoa
      WHERE quem = 'ela' AND texto LIKE 'No chat do site: _%') v
WHERE v.id = n.id;

-- ---------- 2. O fato da agenda no "pode dizer" ----------
-- A do sql/265, também com "a assistente conecta direto" (sem o "se"), que é como a frase está nas missões.
CREATE OR REPLACE FUNCTION ml.corrigir_agenda_do_google(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT regexp_replace(p_texto,
    '(?<!\m(n[aã]o|nunca|nem|jamais)\M[^.!?;\n]*)\m(se a cl[ií]nica usa|se usa|com)\s+(o\s+)?google agenda ou (o\s+)?reservio, (a assistente|ela) (se )?conecta direto\M(?![^.!;\n]*\?)',
    'só com o Reservio a assistente se conecta direto (do Google Agenda, dá para trazer a agenda por um arquivo, sem ligar a conta)', 'gi');
$fn$;
COMMENT ON FUNCTION ml.corrigir_agenda_do_google(text) IS 'Troca só o trecho antigo do manual que afirmava a conexão com o Google Agenda ("se conecta" ou "conecta" direto) pelo fato certo: só o Reservio conecta direto (DEC-516, DEC-528). Pergunta, negação e o resto do texto ficam iguais.';
REVOKE ALL ON FUNCTION ml.corrigir_agenda_do_google(text) FROM PUBLIC;

-- A missão nova, ou a que muda o "pode dizer", já entra com o fato certo.
CREATE OR REPLACE FUNCTION ml.pode_dizer_agenda_certa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.pode_dizer IS NOT NULL AND 'rxsync' IN (COALESCE(NEW.marca, ''), COALESCE(NEW.negocio, '')) THEN
    NEW.pode_dizer := ARRAY(SELECT ml.corrigir_agenda_do_google(u.p) FROM unnest(NEW.pode_dizer) WITH ORDINALITY u(p, i) ORDER BY u.i);
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.pode_dizer_agenda_certa() IS 'Gatilho da ml.missoes: numa missão da RXSync, o "pode dizer" nunca afirma que o Google Agenda conecta direto (DEC-528).';
REVOKE ALL ON FUNCTION ml.pode_dizer_agenda_certa() FROM PUBLIC;
DROP TRIGGER IF EXISTS pode_dizer_agenda_certa ON ml.missoes;
CREATE TRIGGER pode_dizer_agenda_certa BEFORE INSERT OR UPDATE OF pode_dizer, negocio, marca ON ml.missoes
FOR EACH ROW EXECUTE FUNCTION ml.pode_dizer_agenda_certa();

-- As missões que não acabaram e ainda têm a frase: o gatilho troca só ela.
UPDATE ml.missoes SET pode_dizer = pode_dizer
WHERE estado <> 'encerrada' AND 'rxsync' IN (COALESCE(marca, ''), COALESCE(negocio, ''))
  AND EXISTS (SELECT 1 FROM unnest(pode_dizer) p WHERE ml.corrigir_agenda_do_google(p) <> p);
