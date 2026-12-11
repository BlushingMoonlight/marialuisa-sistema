-- 156: o "só um robô respondeu" completo (DEC-372, DEC-373 e DEC-374, sobre o sql/155).
-- O que é:
-- 1. A marca sai (DEC-372): quando uma resposta nova do contato vem de uma pessoa (o 21 diz so_robo = false), a marca
--    sai de todos os contatos da pessoa (o mesmo número ou a mesma ficha do CRM), e os retornos que o robô tinha parado
--    (relacoes.parados_por_robo_em) voltam, com a data calculada de novo (ml.agendar_retorno). O que o Jean parou, antes
--    ou depois do robô, não volta.
-- 2. O robô seguido (DEC-373): a contagem contatos.robo_seguidas sobe a cada mensagem automática nova (uma vez por
--    mensagem) e volta a 0 com a de
--    uma pessoa; da segunda seguida em diante, a resposta que ela acabou de gravar para o contato não sai (descartada,
--    motivo robo_seguido), em qualquer missão; a conversa volta ao normal quando uma pessoa responde.
-- 3. O "não incomodar" (DEC-374, sobre a do sql/151): quem só respondeu robô (ml.so_robo_na_pessoa) fica fora de
--    abordagem nova a frio, na iniciativa dela; a missão do Jean continua fora da regra (DEC-342).
-- Quem usa: o 21 (ml.marcar_so_robo, ml.desmarcar_so_robo); o 21 (a indicação) e o 78 (o lote) (ml.nao_incomodar).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS parados_por_robo_em timestamptz;
COMMENT ON COLUMN ml.relacoes.parados_por_robo_em IS 'Quando os retornos pararam porque só um robô respondeu (DEC-370): voltam quando uma pessoa responde, menos se o Jean pediu para parar depois disso (DEC-372); o que o Jean parou antes não tem a marca.';
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS robo_seguidas integer NOT NULL DEFAULT 0 CHECK (robo_seguidas >= 0);
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS robo_ultima_entrada bigint;
COMMENT ON COLUMN ml.contatos.robo_ultima_entrada IS 'A última mensagem do contato contada como automática: a mesma mensagem respondida de novo não conta duas vezes (DEC-373).';
COMMENT ON COLUMN ml.contatos.robo_seguidas IS 'Quantas respostas automáticas seguidas o contato mandou (o sinal so_robo do 21); volta a 0 com a resposta de uma pessoa. Da segunda em diante, ela não responde (DEC-373).';

-- A marca (sobre a do sql/155): conta a resposta automática seguida; na prospecção, para os retornos da pessoa com a
-- data parados_por_robo_em e tira o retorno da fila; da segunda seguida em diante, a resposta dela a essa mensagem não
-- sai (em qualquer missão). Volta se marcou agora.
CREATE OR REPLACE FUNCTION ml.marcar_so_robo(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_papel text; v_tipo text; v_seguidas integer; v_ultima timestamptz; v_entrada bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  -- Uma vez por mensagem do contato: a mesma respondida de novo (o 22, o 05) não conta duas vezes.
  v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
  UPDATE ml.contatos SET so_robo_em = COALESCE(so_robo_em, now()),
         robo_seguidas = robo_seguidas + CASE WHEN v_entrada IS NOT NULL AND v_entrada = robo_ultima_entrada THEN 0 ELSE 1 END,
         robo_ultima_entrada = v_entrada
  WHERE id = k.id RETURNING robo_seguidas INTO v_seguidas;
  SELECT mi.papel INTO v_papel FROM ml.missoes mi WHERE mi.id = k.missao_id;
  IF v_papel = 'prospeccao' THEN
    v_tipo := ml.tipo_do_contato(k.id);
    UPDATE ml.relacoes SET retornos_parados = true, parados_por_robo_em = now(), retorno_em = NULL
    WHERE NOT retornos_parados
      AND (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id AND tipo = v_tipo));
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'so_robo'
    WHERE m.retorno AND m.estado IN ('na_fila', 'retida')
      AND m.contato_id IN (SELECT x.id FROM ml.contatos x
                           WHERE x.id = k.id OR x.numero_hmac = k.numero_hmac
                              OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id));
  END IF;
  -- O robô seguido (DEC-373): a resposta dela à mensagem automática não sai. Só a dela a esta conversa (sem lote: o
  -- recado e a ordem do Jean ficam), gravada depois da última entrada do contato.
  IF v_seguidas >= 2 THEN
    v_ultima := (SELECT max(e.criada_em) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'robo_seguido'
    WHERE m.contato_id = k.id AND m.direcao = 'saida' AND NOT m.retorno AND m.lote_id IS NULL
      AND m.estado IN ('na_fila', 'retida') AND m.criada_em >= COALESCE(v_ultima, '-infinity'::timestamptz);
  END IF;
  RETURN k.so_robo_em IS NULL;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_so_robo(bigint) IS 'Workflow 21: grava que só um robô respondeu e conta a seguida; na prospecção, para os retornos dela para a pessoa e tira da fila o retorno; da segunda seguida em diante, a resposta dela não sai (DEC-370, DEC-373).';
REVOKE ALL ON FUNCTION ml.marcar_so_robo(bigint) FROM PUBLIC;

-- A marca sai (DEC-372): uma pessoa respondeu. Tira a marca de todos os contatos da pessoa, zera a contagem e devolve
-- os retornos que o robô parou, com a data calculada de novo. Volta se havia marca.
CREATE OR REPLACE FUNCTION ml.desmarcar_so_robo(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_tinha boolean; r record;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  v_tinha := ml.so_robo_na_pessoa(k.id);
  UPDATE ml.contatos x SET robo_seguidas = 0, robo_ultima_entrada = NULL WHERE x.id = k.id AND x.robo_seguidas <> 0;
  IF NOT v_tinha THEN RETURN false; END IF;
  UPDATE ml.contatos x SET so_robo_em = NULL
  WHERE x.so_robo_em IS NOT NULL
    AND (x.id = k.id OR x.numero_hmac = k.numero_hmac OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id));
  -- Os retornos que o robô parou voltam, menos onde o Jean pediu para parar depois (o "parar retornos" do CRM, que
  -- fica na linha do tempo da relação): esses só tiram a marca e continuam parados.
  FOR r IN SELECT rl.id,
                  EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = rl.id AND a.tipo = 'jean_contou'
                            AND a.texto = 'O Jean pediu: os retornos param' AND a.quando >= rl.parados_por_robo_em) AS jean_parou
           FROM ml.relacoes rl
           WHERE rl.parados_por_robo_em IS NOT NULL
             AND (rl.contato_id = k.id OR (k.pessoa_id IS NOT NULL AND rl.pessoa_id = k.pessoa_id))
  LOOP
    IF r.jean_parou THEN
      UPDATE ml.relacoes SET parados_por_robo_em = NULL WHERE id = r.id;
    ELSE
      UPDATE ml.relacoes SET retornos_parados = false, parados_por_robo_em = NULL WHERE id = r.id;
      PERFORM ml.agendar_retorno(r.id);
    END IF;
  END LOOP;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.desmarcar_so_robo(bigint) IS 'Workflow 21: uma pessoa respondeu depois do robô; a marca sai da pessoa, a contagem volta a 0 e os retornos que o robô parou voltam, com a data de novo (DEC-372).';
REVOKE ALL ON FUNCTION ml.desmarcar_so_robo(bigint) FROM PUBLIC;

-- O "não incomodar" (sobre a do sql/151), com quem só respondeu robô (DEC-374), em qualquer negócio.
CREATE OR REPLACE FUNCTION ml.nao_incomodar(p_hmac text, p_negocio text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_hmac IS NOT NULL AND (
    -- A relação de venda do negócio que chegou a lead, ou passou dele (o perdido e o "agora não" ficam de fora).
    EXISTS (SELECT 1 FROM ml.pessoas p JOIN ml.relacoes r ON r.pessoa_id = p.id JOIN ml.tipos_crm t ON t.chave = r.tipo
            WHERE p.numero_hmac = p_hmac AND (p_negocio IS NULL OR t.negocio = p_negocio)
              AND r.etapa IN ('lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho'))
    -- O cadastro concluído no site do negócio.
    OR EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.origens_do_contato o ON o.contato_id = k.id
               WHERE k.numero_hmac = p_hmac AND o.evento = 'ficha.concluida' AND (p_negocio IS NULL OR o.marca = p_negocio))
    -- Uma conversa com ela nas últimas 2 semanas, no negócio.
    OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE k.numero_hmac = p_hmac AND m.criada_em > now() - interval '14 days'
                 AND (m.direcao = 'entrada' OR m.estado IN ('na_fila', 'enviada'))
                 AND (p_negocio IS NULL OR k.marca = p_negocio OR mi.negocio = p_negocio OR k.negocio_interesse = p_negocio))
    -- Só um robô respondeu (DEC-374): por um contato com este número ou da pessoa dele no CRM, em qualquer negócio.
    OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = p_hmac AND ml.so_robo_na_pessoa(k.id))
    OR EXISTS (SELECT 1 FROM ml.pessoas p JOIN ml.contatos k ON k.pessoa_id = p.id
               WHERE p.numero_hmac = p_hmac AND k.so_robo_em IS NOT NULL));
$fn$;
COMMENT ON FUNCTION ml.nao_incomodar(text, text) IS 'Não incomodar (DEC-364, DEC-374): no negócio, a pessoa já é lead (ou passou dele), terminou o cadastro no site ou conversou com ela nas últimas 2 semanas; e, em qualquer negócio, quem só respondeu robô; vale só no que ela faz por iniciativa própria, nunca na missão do Jean.';
REVOKE ALL ON FUNCTION ml.nao_incomodar(text, text) FROM PUBLIC;
