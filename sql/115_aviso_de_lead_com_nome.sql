-- 115: o aviso de lead, de "precisa de você" e de "quer fechar" com de quem é (DEC-316, trava 98).
-- O que é: o aviso dizia "um contato quer seguir com você. Ele virou lead", sem o nome e supondo o gênero. Agora o 21
-- (ml.aviso_de_negocio) e o 72 (ml.com_quem_do_aviso em volta da ml.decidir_supervisao) mandam ao 30, nesses três
-- avisos, o detalhe com a marca, o nome do contato (o primeiro nome da pessoa ou o nome da empresa), o final do número
-- e a última frase da pessoa (ml.quem_do_aviso), como a pergunta ao Jean já fazia (trava 76). O nome e a frase são texto
-- de terceiro: limpos aqui (sem e-mail nem número longo) e marcados no 30. A marca vazia do contato cai na da missão.
-- Quem usa: o 21 (ml.aviso_de_negocio, na gravação da resposta) e o 72 (ml.com_quem_do_aviso, no nó "Decidir").
-- Pode rodar de novo: sim (CREATE OR REPLACE).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- De quem é o aviso: a marca, o nome, o final do número e a última frase da pessoa até a mensagem. Sem o contato, NULL.
CREATE OR REPLACE FUNCTION ml.quem_do_aviso(p_contato bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    -- A marca do contato; o contato de uma missão criada pelo Jean pode não ter, e vale a da missão (a marca ou o negócio).
    'marca', COALESCE((SELECT ma.nome FROM ml.marcas ma WHERE ma.marca = k.marca AND ma.marca <> 'jean'),
                      (SELECT ma.nome FROM ml.marcas ma WHERE ma.marca = mi.marca AND ma.marca <> 'jean'),
                      (SELECT ma.nome FROM ml.marcas ma WHERE ma.marca = lower(btrim(mi.negocio)) AND ma.marca <> 'jean'), ''),
    'nome', CASE WHEN k.tipo = 'empresa' THEN left(COALESCE(ml.frase_limpa(k.nome, 60), ''), 60)
                 ELSE left(COALESCE(split_part(ml.frase_limpa(k.nome, 60), ' ', 1), ''), 30) END,
    'final', right(regexp_replace(COALESCE(k.numero, ''), '[^0-9]', '', 'g'), 4),
    'frase', COALESCE(ml.frase_da_pessoa(k.id, p_mensagem), ''))
  FROM ml.contatos k LEFT JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.quem_do_aviso(bigint, bigint) IS 'De quem é o aviso de lead, de "precisa de você" e de "quer fechar": a marca (a do contato, senão a da missão), o primeiro nome ou a empresa, o final do número e a última frase da pessoa, limpos (DEC-316, trava 98).';
REVOKE ALL ON FUNCTION ml.quem_do_aviso(bigint, bigint) FROM PUBLIC;

-- O detalhe de quem é, nos três avisos que falam de um contato e ainda não o trazem. Serve ao 21 (a chave "aviso") e ao
-- 72 (a chave "evento"). Outro aviso, o que já tem detalhe e o contato que não existe passam como vieram.
CREATE OR REPLACE FUNCTION ml.com_quem_do_aviso(p_g jsonb, p_contato bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE q jsonb;
BEGIN
  IF p_g IS NULL OR jsonb_typeof(p_g) <> 'object' OR COALESCE(p_g->>'detalhe', '') <> ''
     OR COALESCE(p_g->>'aviso', p_g->>'evento', '') NOT IN ('lead', 'quer_fechar', 'precisa_do_jean') THEN RETURN p_g; END IF;
  q := ml.quem_do_aviso(p_contato, p_mensagem);
  IF q IS NULL THEN RETURN p_g; END IF;
  RETURN p_g || jsonb_build_object('detalhe', q::text);
END
$fn$;
COMMENT ON FUNCTION ml.com_quem_do_aviso(jsonb, bigint, bigint) IS 'O 21 e o 72: o lead, o "precisa de você" e o "quer fechar" levam ao 30 de quem é (ml.quem_do_aviso, DEC-316, trava 98).';
REVOKE ALL ON FUNCTION ml.com_quem_do_aviso(jsonb, bigint, bigint) FROM PUBLIC;

-- A do 076, com uma mudança: o aviso que continua lead, "precisa de você" ou "quer fechar" leva de quem é (DEC-316), com
-- o touch point geral.avisos_de_negocio ligado ou não.
CREATE OR REPLACE FUNCTION ml.aviso_de_negocio(p_g jsonb, p_contato bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb;
BEGIN
  IF p_g IS NULL OR p_g->>'aviso' IS DISTINCT FROM 'precisa_do_jean' OR NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN
    RETURN ml.com_quem_do_aviso(p_g, p_contato, p_mensagem);
  END IF;
  r := ml.perguntar_ao_jean(p_contato, p_mensagem, 'pergunta', NULL, NULL);
  IF r IS NULL THEN RETURN ml.com_quem_do_aviso(p_g, p_contato, p_mensagem); END IF;
  RETURN p_g || jsonb_build_object('aviso', r->>'evento', 'missao_id', r->'missao_id', 'detalhe', r->>'detalhe');
END
$fn$;
COMMENT ON FUNCTION ml.aviso_de_negocio(jsonb, bigint, bigint) IS 'Workflow 21: com o geral.avisos_de_negocio ligado, o "precisa do Jean" de uma conversa de negócio vira a pergunta ao Jean, com a frase da pessoa (DEC-259); o lead, o "precisa de você" e o "quer fechar" levam de quem é (DEC-316).';
REVOKE ALL ON FUNCTION ml.aviso_de_negocio(jsonb, bigint, bigint) FROM PUBLIC;
