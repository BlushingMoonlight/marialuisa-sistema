-- 161_resposta_sem_aviso_em_dobro.sql — As pendências do #205: o índice por data nas mensagens de entrada e o aviso da
-- resposta que podia sair em dobro na secretária (DEC-376).
--
-- O que é:
--   - o índice mensagens_entrada_por_data: a ml.respostas_para_avisar roda a cada minuto (o 93) e procura as mensagens de
--     entrada dos últimos 30 minutos; sem o índice, lia a tabela inteira;
--   - ml.respostas_para_avisar (sobre a do sql/141): o contato da secretária já avisa o Jean pelo recado (DEC-110), e a
--     resposta dele não vira um segundo aviso; o grupo também fica de fora.
-- Quem usa: o 93.
-- Pode rodar de novo: sim. CREATE INDEX IF NOT EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '300s';

CREATE INDEX IF NOT EXISTS mensagens_entrada_por_data ON ml.mensagens (criada_em) WHERE direcao = 'entrada';

-- A do sql/141, sem o contato da secretária e sem o grupo.
CREATE OR REPLACE FUNCTION ml.respostas_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v jsonb := '[]';
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('respostas_para_avisar'));
  FOR x IN
    SELECT k.id, k.missao_id, k.marca, k.nome, k.numero, min(m.criada_em) AS em
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- O contato da secretária já avisa pelo recado (DEC-110, DEC-376), e o grupo não é uma pessoa: nenhum dos dois.
      AND k.tipo <> 'grupo'
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria')
      AND (k.resposta_avisada_em IS NULL OR k.resposta_avisada_em < m.criada_em)
      AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada'
                  AND s.criada_em < m.criada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <> m.id
                      AND e.criada_em < m.criada_em AND e.criada_em > m.criada_em - interval '1 hour')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
    GROUP BY k.id, k.missao_id, k.marca, k.nome, k.numero
    ORDER BY k.id
    LIMIT 20
  LOOP
    UPDATE ml.contatos SET resposta_avisada_em = now() WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.respostas_para_avisar() IS 'Workflow 93: quem respondeu à Maria depois de pelo menos 1 hora sem escrever, nos últimos 30 minutos, vai ao 30 como "contato_respondeu", uma vez por resposta, com a marca, o primeiro nome, o final do número e o contato; nunca o texto nem quem saiu; nem o contato da secretária, que avisa pelo recado, nem o grupo (DEC-353, DEC-376, trava 110).';
REVOKE ALL ON FUNCTION ml.respostas_para_avisar() FROM PUBLIC;
