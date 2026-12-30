-- 065_abertura_inteira.sql — A abertura da prospecção sai inteira, num balão só (DEC-234, substitui a parte da DEC-195
-- que a separava em duas), e a pergunta da abertura que ficou de fora na missão 6 vai na próxima resposta.
--
-- Quem usa: o workflow 22 (a fila, pela ml.fila_para_enviar, que chama a ml.separar_abertura) e o 21 (o "Ler o
--   contexto" lê a ml.pergunta_da_abertura_que_ficou, e o "Montar o pedido" põe a pergunta no pedido à IA); o 01 (a
--   ml.registrar_falha e a ml.vigiar_falhas_e_comandos).
-- Pode rodar de novo: sim. CREATE OR REPLACE; o primeiro UPDATE só pega a mensagem que ainda está "recebida"; o segundo
--   só adianta o aviso da falha do 21 que está aberta.
-- O que é:
--   - ml.separar_abertura: não separa mais. A abertura com quebra de linha sai como o Jean aprovou, num balão só, com a
--     saudação e a pergunta (como na missão 5). Separada, a pessoa respondia à saudação antes de a pergunta sair, e a
--     pergunta era descartada (ml.parte_pode_sair, "respondeu_a_primeira"): a abertura ficava cortada.
--   - ml.pergunta_da_abertura_que_ficou(contato): o texto da pergunta da abertura que foi descartada porque a pessoa
--     respondeu antes, enquanto nenhuma mensagem dela saiu depois; senão, NULL. O 21 pede à IA que faça essa pergunta,
--     uma vez, como continuação natural, sem cumprimentar nem se apresentar de novo.
--   - A mensagem que ficou sem resposta (o 21 falhou, DEC-234) volta para a espera da IA (sem_resposta_ia): quando o
--     Jean retomar a missão, o 05 manda o 21 responder, como em toda mensagem que esperou. Só a última mensagem de cada
--     contato com a pergunta da abertura descartada e nenhuma saída depois dela; na missão 6, os dois contatos.
--   - A falha diz o nó: a repetição guarda o último nó que falhou, e os avisos da falha que continua e da que voltou o
--     dizem; a falha do 21 aberta é avisada de novo na próxima rodada do 01, com o nó.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.separar_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A abertura sai inteira (DEC-234): nada é separado. A função fica para a ml.fila_para_enviar, que a chama.
  SELECT false;
$fn$;
COMMENT ON FUNCTION ml.separar_abertura(bigint) IS 'Workflow 22: não separa mais; a abertura da prospecção sai inteira, num balão só, como o Jean aprovou (DEC-234, substitui a abertura em duas da DEC-195).';
REVOKE ALL ON FUNCTION ml.separar_abertura(bigint) FROM PUBLIC;

-- A pergunta da abertura que não saiu: a parte 2 descartada porque a pessoa respondeu à saudação, e nenhuma mensagem
-- dela saiu depois (a primeira resposta que sair já leva a pergunta; depois disso, nunca mais).
CREATE OR REPLACE FUNCTION ml.pergunta_da_abertura_que_ficou(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p.texto FROM ml.mensagens p
    JOIN ml.mensagens a ON a.id = p.parte_de AND a.estado = 'enviada' AND a.lote_id IS NOT NULL
  WHERE p.contato_id = p_contato AND p.direcao = 'saida' AND p.lote_id IS NOT NULL AND NOT p.retorno
    AND p.estado = 'descartada' AND p.motivo = 'respondeu_a_primeira'
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida'
                      AND s.estado = 'enviada' AND s.id > p.id)
  ORDER BY p.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.pergunta_da_abertura_que_ficou(bigint) IS 'Workflow 21: a pergunta da abertura descartada porque a pessoa respondeu à saudação, até a primeira mensagem dela sair depois; o 21 pede à IA que a faça uma vez, sem repetir a saudação (DEC-234).';
REVOKE ALL ON FUNCTION ml.pergunta_da_abertura_que_ficou(bigint) FROM PUBLIC;

-- A última mensagem de quem ficou com a abertura cortada e não recebeu resposta volta para a espera da IA: o 05 a manda
-- ao 21 quando a missão estiver em andamento (DEC-145), uma vez por rodada, até 3 tentativas.
UPDATE ml.mensagens m SET estado = 'sem_resposta_ia', tentativas = 0
WHERE m.direcao = 'entrada' AND m.estado = 'recebida'
  AND ml.pergunta_da_abertura_que_ficou(m.contato_id) IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id)
  -- Só o que chegou desde a publicação da Revisora (o 21 falhando, DEC-234), e nunca a que tem resposta na fila, que
  -- saiu ou que está retida esperando o Jean.
  AND m.criada_em >= timestamptz '2026-12-04 00:00:00-03'
  AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND s.id > m.id
                    AND s.estado IN ('na_fila', 'enviada', 'retida'));

-- ---------- A falha diz o nó (DEC-234) ----------
-- Na missão 6, o 21 falhou ("NodeOperationError") e o aviso não dizia em que nó: as execuções não são guardadas
-- (DEC-039). O 01 já grava o nó (ml.falhas.no, só o nome do nó, nunca a mensagem do erro); agora a repetição guarda o
-- último nó que falhou, e o aviso da falha que continua e o da que voltou dizem o nó.
CREATE OR REPLACE FUNCTION ml.registrar_falha(p_workflow_nome text, p_no text, p_tipo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_nome text := left(COALESCE(NULLIF(trim(p_workflow_nome), ''), '(sem nome)'), 120);
  v_no   text := left(COALESCE(trim(p_no), ''), 120);
  v_tipo text := left(COALESCE(NULLIF(trim(p_tipo), ''), 'Erro'), 200);
  v_id   bigint;
  v_nova boolean;
BEGIN
  INSERT INTO ml.falhas (workflow_nome, no, tipo)
  VALUES (v_nome, v_no, v_tipo)
  ON CONFLICT (workflow_nome, tipo) WHERE resolvida_em IS NULL
  DO UPDATE SET vezes = ml.falhas.vezes + 1, ultima_em = now(),
                no = CASE WHEN EXCLUDED.no <> '' THEN EXCLUDED.no ELSE ml.falhas.no END
  RETURNING id, (xmax = 0) INTO v_id, v_nova;
  RETURN jsonb_build_object('id', v_id, 'nova', v_nova);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_falha(text, text, text) IS 'Workflow 01: grava a falha só com onde (o workflow e o último nó que falhou) e o tipo; diz se ela abriu agora (nova) (DEC-234).';
REVOKE ALL ON FUNCTION ml.registrar_falha(text, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vigiar_falhas_e_comandos()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f       record;
  v_qtos  integer;
BEGIN
  -- A que não se repete há 6 horas voltou a funcionar (DEC-162).
  FOR f IN UPDATE ml.falhas SET resolvida_em = now()
           WHERE resolvida_em IS NULL AND ultima_em <= now() - interval '5 hours 55 minutes'
           RETURNING workflow_nome, tipo, no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_voltou';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- A que se repetiu depois do último aviso, que foi há 6 horas ou mais, continua (DEC-162), com o nó (DEC-234).
  FOR f IN UPDATE ml.falhas SET avisada_em = now()
           WHERE resolvida_em IS NULL AND ultima_em > COALESCE(avisada_em, primeira_em)
             AND COALESCE(avisada_em, primeira_em) <= now() - interval '5 hours 55 minutes'
           RETURNING workflow_nome, tipo, vezes, no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_continua';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ') ' || f.vezes || ' vezes'
                      || CASE WHEN f.no <> '' THEN ', no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- Os comandos da última hora: passou de 20, avisa no máximo uma vez por hora (DEC-163).
  SELECT count(*) INTO v_qtos FROM ml.comandos c WHERE c.quando > now() - interval '1 hour';
  IF v_qtos > 20 THEN
    INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
    VALUES (1, 'aviso_comandos', v_qtos::text, now())
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em
      WHERE ml.estado_workflows.atualizado_em <= now() - interval '55 minutes';
    IF FOUND THEN evento := 'comandos_demais'; detalhe := v_qtos::text; RETURN NEXT; END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_falhas_e_comandos() IS 'Workflow 01, de hora em hora: a falha que continua (a cada 6 horas) e a que voltou a funcionar, com o nó (DEC-162, DEC-234), e os comandos demais numa hora (DEC-163).';
REVOKE ALL ON FUNCTION ml.vigiar_falhas_e_comandos() FROM PUBLIC;

-- A falha do 21 que está aberta (a da missão 6) é avisada de novo na próxima rodada do 01, já com o nó, em vez de
-- esperar as 6 horas: só muda a hora do último aviso dela, nada mais.
UPDATE ml.falhas SET avisada_em = now() - interval '6 hours'
WHERE resolvida_em IS NULL AND workflow_nome LIKE '21 - %' AND ultima_em > now() - interval '5 hours 55 minutes';
