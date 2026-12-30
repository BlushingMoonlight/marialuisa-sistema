-- 316_mesma_clinica.sql — Uma função só para "estes contatos são da mesma clínica?" (DEC-570, trava 162).
-- Quem usa: o que precisa valer para a clínica, e não só para o número (o preço aprovado, a situação antes da iniciativa).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Só lê: nenhuma mensagem sai nem para por causa deste arquivo.
-- O que é:
--   1. ml.contatos_da_clinica: os contatos da RXSync da mesma clínica de um contato, com a certeza (sim ou duvida), ele junto.
--   2. ml.mesma_clinica: a resposta para dois contatos: sim, duvida ou nao.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.contatos_da_clinica(p_contato bigint)
RETURNS TABLE (contato_id bigint, certeza text)
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE v_ids bigint[] := ARRAY[p_contato]; v_novos bigint[] := v_ids;
BEGIN
  -- Só quem tem alguma ligação com o contato (o número, a pessoa, o e-mail, o código ou a empresa), de ligação em ligação.
  WHILE cardinality(v_novos) > 0 LOOP
    v_novos := ARRAY(
      SELECT DISTINCT n.id FROM ml.contatos n LEFT JOIN ml.pessoas pn ON pn.id = n.pessoa_id
      WHERE n.marca = 'rxsync' AND n.esquecido_em IS NULL AND n.apagado_em IS NULL AND n.id <> ALL (v_ids)
        AND (n.numero_hmac = ANY (ARRAY(SELECT o.numero_hmac FROM ml.contatos o WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))
          OR n.pessoa_id = ANY (ARRAY(SELECT o.pessoa_id FROM ml.contatos o WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))
          OR n.email = ANY (ARRAY(SELECT o.email FROM ml.contatos o WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))
          OR COALESCE(n.ref_clinica, n.ref_externa) = ANY (ARRAY(SELECT COALESCE(o.ref_clinica, substring(o.ref_externa FROM '^CLI-.+$')) FROM ml.contatos o WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))
          OR pn.empresa_id = ANY (ARRAY(SELECT po.empresa_id FROM ml.contatos o JOIN ml.pessoas po ON po.id = o.pessoa_id WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))));
    v_ids := v_ids || v_novos;
  END LOOP;
  RETURN QUERY
  WITH c AS MATERIALIZED (
    SELECT x.id, COALESCE('p' || x.pessoa_id, x.numero_hmac) AS dono, x.email, x.pessoa_id,
      COALESCE(x.ref_clinica, substring(x.ref_externa FROM '^CLI-.+$')) AS codigo,
      -- A empresa só do CRM da RXSync, ou sem negócio escrito (a da AVX não conta).
      CASE WHEN COALESCE(p.empresa_negocio, 'rxsync') = 'rxsync' THEN p.empresa_id END AS empresa
    FROM ml.contatos x LEFT JOIN ml.pessoas p ON p.id = x.pessoa_id
    WHERE x.id = ANY (v_ids) AND x.marca = 'rxsync' AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL),
  -- Os códigos de cada pessoa, por qualquer número ou e-mail dela: com um só, ele vale para o contato que não tem código.
  g AS (
    SELECT d.id, count(DISTINCT d.codigo) AS quantos, min(d.codigo) AS um
    FROM (SELECT a.id, b.codigo FROM c a JOIN c b ON b.dono = a.dono WHERE b.codigo IS NOT NULL
          UNION ALL SELECT a.id, b.codigo FROM c a JOIN c b ON b.email = a.email WHERE b.codigo IS NOT NULL) d GROUP BY d.id),
  y AS (
    SELECT c.*, COALESCE(c.codigo, CASE WHEN g.quantos = 1 THEN g.um END) AS cli, COALESCE(g.quantos, 0) > 1 AS varios
    FROM c LEFT JOIN g ON g.id = c.id)
  SELECT x.id, r.certeza
  FROM y k JOIN y x ON true CROSS JOIN LATERAL (SELECT CASE
    WHEN x.id = k.id OR x.cli = k.cli THEN 'sim'
    -- Dois códigos: a mesma pessoa pode ter dois negócios, ou ter refeito o cadastro; só a empresa em comum é uma rede.
    WHEN x.cli IS NOT NULL AND k.cli IS NOT NULL THEN CASE WHEN x.dono = k.dono OR x.email = k.email THEN 'duvida' END
    WHEN x.dono = k.dono OR x.email = k.email
      -- O Jean disse no CRM que são a mesma empresa: a certeza é dele, e só vale para as duas da mesma palavra (o comando grava as duas
      -- linhas na mesma hora). Duas palavras dele, cada uma sobre outra pessoa, não juntam estas duas.
      OR x.empresa = k.empresa AND EXISTS (SELECT 1 FROM ml.atividades a JOIN ml.atividades b ON b.quando = a.quando
           WHERE a.pessoa_id = x.pessoa_id AND b.pessoa_id = k.pessoa_id
             AND a.quem = 'jean' AND a.tipo = 'jean_contou' AND a.texto LIKE '%é a mesma empresa de outra pessoa do CRM%'
             AND b.quem = 'jean' AND b.tipo = 'jean_contou' AND b.texto LIKE '%é a mesma empresa de outra pessoa do CRM%')
      -- A pessoa com mais de um código: não dá para saber de qual clínica é o contato sem código.
      THEN CASE WHEN x.varios OR k.varios THEN 'duvida' ELSE 'sim' END
    WHEN x.empresa = k.empresa THEN 'duvida' END AS certeza) r
  WHERE k.id = p_contato AND r.certeza IS NOT NULL;
END
$fn$;
COMMENT ON FUNCTION ml.contatos_da_clinica(bigint) IS 'Os contatos da RXSync da mesma clínica deste, com ele junto (DEC-570, trava 162): sim (o mesmo código CLI; a mesma pessoa, número ou e-mail sem códigos diferentes; ou a mesma empresa pela palavra do Jean) ou duvida (a mesma pessoa com dois códigos, ou só a empresa achada na busca, que pode ser uma rede). As unidades com códigos diferentes não vêm.';
REVOKE ALL ON FUNCTION ml.contatos_da_clinica(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_clinica(p_a bigint, p_b bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Ninguém em comum é "nao"; a dúvida num dos sentidos vale para os dois.
  SELECT CASE WHEN count(*) = 0 THEN 'nao' WHEN bool_or(q.certeza = 'duvida') THEN 'duvida' ELSE 'sim' END
  FROM (SELECT c.certeza FROM ml.contatos_da_clinica(p_a) c WHERE c.contato_id = p_b
        UNION ALL SELECT c.certeza FROM ml.contatos_da_clinica(p_b) c WHERE c.contato_id = p_a) q;
$fn$;
COMMENT ON FUNCTION ml.mesma_clinica(bigint, bigint) IS 'Estes dois contatos são da mesma clínica? sim, duvida ou nao, a mesma resposta nos dois sentidos (DEC-570, trava 162). Quem decide dinheiro usa só o sim.';
REVOKE ALL ON FUNCTION ml.mesma_clinica(bigint, bigint) FROM PUBLIC;
