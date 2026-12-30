-- 164_sem_colunas_do_aviso_ia.sql — Saem as duas colunas do aviso de IA que ficaram sem uso na tabela de mensagens
-- (DEC-381). APAGA DADO.
--
-- O que é: o aviso de IA saiu inteiro na DEC-347 (sql/135), e as colunas ml.mensagens.aviso_ia e
--   ml.mensagens.aviso_ia_antigo ficaram, sem uso, com o que já tinha sido gravado (a marca de que um balão era o aviso).
--   O Jean deu o ok para tirar as duas (11/12/2026, 00h54). Nenhuma função, view, workflow ou script lê nem grava as
--   colunas desde o sql/135, menos a ml.mensagem_repetida (a do sql/113), que ainda pulava o balão marcado: ela é
--   refeita aqui sem a coluna. Desde o sql/135 nenhum balão é marcado, e a função só olha os últimos 30 minutos, então
--   nada muda no que ela responde. O DROP sem CASCADE falha se algo ainda depender das colunas (o testes/banco/164
--   confere as funções pelo texto), e nada mais é apagado: a mensagem continua, só sem a marca.
-- Quem usa: o 10 e o 17 (ml.mensagem_repetida, trava 35).
-- Pode rodar de novo: sim. CREATE OR REPLACE e DROP COLUMN IF EXISTS.
-- Apaga dado: SIM. As duas colunas e o que estava nelas (a marca do aviso de IA nas mensagens antigas). O Merge espera
--   o orquestrador, com o ok do Jean.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A do sql/113, sem a coluna aviso_ia (o resto igual).
CREATE OR REPLACE FUNCTION ml.mensagem_repetida(p_contatos jsonb, p_mensagem text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH alvo AS (SELECT CASE WHEN (e->>'contato_id') ~ '^[0-9]{1,18}$' THEN (e->>'contato_id')::bigint END AS id
                FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) e),
       achou AS (SELECT a.id, (SELECT bool_or(x.estado = 'enviada') FROM ml.mensagens x
                               WHERE x.contato_id = a.id AND x.direcao = 'saida' AND x.estado IN ('na_fila', 'enviada')
                                 AND x.parte_de IS NULL AND x.criada_em > now() - interval '30 minutes'
                                 AND btrim(regexp_replace(ml.limpar_sinais(COALESCE(x.texto_aprovado,
                                       (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                        WHERE p.id = x.id OR p.parte_de = x.id))), '\s+', ' ', 'g'))
                                   = btrim(regexp_replace(ml.limpar_sinais(p_mensagem), '\s+', ' ', 'g'))) AS saiu
                 FROM alvo a)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM achou) OR COALESCE(btrim(p_mensagem), '') = '' THEN NULL
              WHEN EXISTS (SELECT 1 FROM achou WHERE saiu IS NULL) THEN NULL
              WHEN bool_and(saiu) THEN 'enviada' ELSE 'ja_na_fila' END
  FROM achou;
$fn$;
COMMENT ON FUNCTION ml.mensagem_repetida(jsonb, text) IS 'Workflows 10 e 17: a mesma mensagem, com os balões juntos, já foi (enviada) ou está para ir (ja_na_fila) aos mesmos contatos nos últimos 30 minutos (trava 35, DEC-099, DEC-271); compara com o texto aprovado; sem a coluna do aviso de IA, que saiu no sql/164 (DEC-381).';
REVOKE ALL ON FUNCTION ml.mensagem_repetida(jsonb, text) FROM PUBLIC;

ALTER TABLE ml.mensagens DROP COLUMN IF EXISTS aviso_ia_antigo;
ALTER TABLE ml.mensagens DROP COLUMN IF EXISTS aviso_ia;
