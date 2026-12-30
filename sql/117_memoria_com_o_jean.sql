-- 117: a memória curta da conversa com o Jean pelo WhatsApp (DEC-318, trava 100).
-- O que é: o 17 tratava cada mensagem do Jean sozinha, sem as anteriores: o "pode encerrar" depois do "Encerro a
-- missão?" virava "qual missão?". Agora ele guarda as últimas mensagens entre os dois (48 horas, até 40) e as lê antes
-- de entender a nova. Na IA que pode virar comando, só vão o texto do Jean e o que essa mesma IA respondeu; da leitura,
-- da pesquisa, do CRM, do "Pode?" e dos avisos, que podem ter texto de terceiro (trava 23), vão só o tipo, o contato e a
-- missão. A IA da leitura, que nunca vira comando, recebe tudo. Quem foi esquecido sai da memória.
-- Quem usa: o 17 ("Ler as instruções", "Ler a conversa e o estado" e "Anotar a mensagem ao Jean").
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.conversa_jean (
  id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  quem       text        NOT NULL CHECK (quem IN ('jean', 'maria')),
  tipo       text        NOT NULL CHECK (tipo IN ('ordem', 'resposta', 'pode', 'leitura', 'crm', 'pesquisa', 'resultado', 'outra')),
  texto      text        NOT NULL CHECK (length(texto) BETWEEN 1 AND 4000),
  contato_id bigint,
  criada_em  timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.conversa_jean IS 'As últimas mensagens entre a Maria e o Jean pelo WhatsApp (48 horas, até 40), para o 17 entender a resposta curta (DEC-318, trava 100).';
COMMENT ON COLUMN ml.conversa_jean.id IS 'O número da mensagem.';
COMMENT ON COLUMN ml.conversa_jean.quem IS 'jean (a mensagem dele) ou maria (a resposta dela pelo 17).';
COMMENT ON COLUMN ml.conversa_jean.tipo IS 'ordem (a do Jean); resposta (o que a IA dos comandos respondeu); pode, leitura, crm, pesquisa, resultado ou outra (o que pode ter texto de terceiro).';
COMMENT ON COLUMN ml.conversa_jean.texto IS 'O texto como saiu. Na IA dos comandos, só o da ordem e o da resposta (trava 23).';
COMMENT ON COLUMN ml.conversa_jean.contato_id IS 'Na leitura, o contato lido (sem chave estrangeira: com o contato esquecido ou apagado, a mensagem sai da memória e da tabela).';
COMMENT ON COLUMN ml.conversa_jean.criada_em IS 'Quando foi escrita.';
CREATE INDEX IF NOT EXISTS conversa_jean_criada ON ml.conversa_jean (criada_em);

-- Anota uma mensagem e limpa o que passou de 48 horas, as além das 40 últimas e as de quem foi esquecido.
CREATE OR REPLACE FUNCTION ml.anotar_conversa_jean(p_quem text, p_tipo text, p_texto text, p_contato bigint DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NULLIF(btrim(COALESCE(p_texto, '')), '') IS NOT NULL THEN
    INSERT INTO ml.conversa_jean (quem, tipo, texto, contato_id)
    VALUES (p_quem, CASE WHEN p_quem = 'jean' THEN 'ordem' ELSE COALESCE(NULLIF(p_tipo, 'ordem'), 'outra') END, left(btrim(p_texto), 4000), p_contato);
  END IF;
  DELETE FROM ml.conversa_jean c
  WHERE c.criada_em < now() - interval '48 hours'
     OR c.id NOT IN (SELECT id FROM ml.conversa_jean ORDER BY criada_em DESC, id DESC LIMIT 40)
     OR (c.contato_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = c.contato_id AND k.esquecido_em IS NULL AND k.apagado_em IS NULL));
END
$fn$;
COMMENT ON FUNCTION ml.anotar_conversa_jean(text, text, text, bigint) IS 'O 17: anota uma mensagem da conversa com o Jean e limpa as de mais de 48 horas, as além das 40 últimas e as de quem foi esquecido (DEC-318).';

-- As últimas 12 mensagens entre os dois (as do 17 e os avisos do 30 pelo WhatsApp), da mais antiga para a mais nova.
-- Sem p_com_terceiro (a IA dos comandos), o texto só da ordem do Jean e da resposta da IA dos comandos; o resto vai com
-- o tipo, o contato e a missão (trava 23). O aviso nunca tem texto (ml.avisos não guarda).
CREATE OR REPLACE FUNCTION ml.conversa_com_jean(p_com_terceiro boolean DEFAULT false)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(x.j ORDER BY x.quando, x.ordem), '[]'::jsonb)
  FROM (SELECT * FROM (
          SELECT c.criada_em AS quando, c.id AS ordem,
                 jsonb_strip_nulls(jsonb_build_object('quem', c.quem, 'tipo', c.tipo, 'quando', c.criada_em, 'contato_id', c.contato_id,
                   'texto', CASE WHEN p_com_terceiro OR c.tipo IN ('ordem', 'resposta') THEN c.texto END)) AS j
          FROM ml.conversa_jean c
          WHERE c.criada_em >= now() - interval '48 hours'
            AND (c.contato_id IS NULL OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = c.contato_id AND k.esquecido_em IS NULL AND k.apagado_em IS NULL))
          UNION ALL
          SELECT a.enviado_em, a.id,
                 jsonb_strip_nulls(jsonb_build_object('quem', 'maria', 'tipo', 'aviso', 'quando', a.enviado_em, 'evento', a.evento, 'missao_id', a.missao_id))
          FROM ml.avisos a
          WHERE a.canal = 'whatsapp' AND a.enviado_em >= now() - interval '48 hours') t
        ORDER BY t.quando DESC, t.ordem DESC LIMIT 12) x;
$fn$;
COMMENT ON FUNCTION ml.conversa_com_jean(boolean) IS 'O 17: as últimas 12 mensagens com o Jean (48 horas), com os avisos do 30; sem p_com_terceiro, o texto só da ordem e da resposta da IA dos comandos (DEC-318, trava 100).';

-- A IA dos comandos: a memória de antes da mensagem nova (sem texto de terceiro), e a mensagem nova anotada.
CREATE OR REPLACE FUNCTION ml.lembrar_do_jean(p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb := ml.conversa_com_jean(false);
BEGIN
  PERFORM ml.anotar_conversa_jean('jean', 'ordem', p_texto, NULL);
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.lembrar_do_jean(text) IS 'O 17, antes da IA dos comandos: devolve a conversa recente com o Jean, sem texto de terceiro, e anota a mensagem nova dele (DEC-318, trava 100).';

REVOKE ALL ON TABLE ml.conversa_jean FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.anotar_conversa_jean(text, text, text, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.conversa_com_jean(boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.lembrar_do_jean(text) FROM PUBLIC;
