-- 042_recado_avulso_pelo_projeto.sql — O recado avulso a um número novo também pelo Projeto.
--
-- O que é: a resposta do Jean à Q-065 (DEC-169). O recado a um número que não está em nenhuma missão (DEC-125) vale
--   pelo Projeto também, não só pelo WhatsApp dele. O comando é o mesmo "criar missão" (o 10), que já está na lista
--   fechada do MCP (ADR 0009); nada de comando novo. O que muda aqui:
--   - ml.preparar_recado_avulso (a do 023, com isto a mais): o detalhe da origem diz por onde o Jean pediu, "pelo
--     Projeto" ou "pelo WhatsApp dele", pelo campo via que o 10 põe em cada contato (decidido pelo 10, pelo gatilho
--     que rodou, nunca pelo pedido); e, pelo Projeto, recusa o número que apareceu numa conversa (numero_de_conversa,
--     ml.numeros_citados), porque o Projeto lê texto de terceiro.
-- Quem usa: o 10 (criar missão), pela ml.comando_criar_missao.
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A mesma ml.preparar_recado_avulso do 023, com o detalhe da origem que diz por onde o Jean pediu (DEC-169).
CREATE OR REPLACE FUNCTION ml.preparar_recado_avulso(p_contatos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_mis  bigint := ml.secretaria_ligada();
  c      jsonb;
  v_num  text;
  v_hmac text;
  v_id   bigint;
  v_mot  text;
BEGIN
  IF v_mis IS NULL THEN RETURN ml.recusar_comando('criar_missao', NULL, 'secretaria_desligada'); END IF;
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' OR jsonb_array_length(p_contatos) = 0 THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_contatos');
  END IF;
  IF jsonb_array_length(p_contatos) > 1 THEN RETURN ml.recusar_comando('criar_missao', NULL, 'um_numero_por_recado'); END IF;
  c := p_contatos->0;
  v_num := ml.normalizar_numero(c->>'numero');
  v_hmac := c->>'numero_hmac';
  PERFORM pg_advisory_xact_lock(hashtext('secretaria:' || COALESCE(v_hmac, '')));
  v_mot := CASE
    WHEN COALESCE(c->>'tipo', 'pessoa') NOT IN ('empresa', 'pessoa') THEN 'tipo_invalido'
    WHEN v_num IS NULL OR COALESCE(v_hmac, '') !~ '^[0-9a-f]{64}$' THEN 'numero_invalido'
    WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_hmac) THEN 'bloqueado'
    WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = v_hmac) THEN 'nao_responder'
    WHEN EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = v_hmac AND k.ativo AND k.missao_id <> v_mis) THEN 'ja_em_missao_ativa'
    -- Pelo Projeto, que lê texto de terceiro, o número que apareceu numa conversa não entra (DEC-169); pelo WhatsApp,
    -- o 17 já conferiu que o Jean o escreveu (DEC-147).
    WHEN c->>'via' = 'projeto' AND EXISTS (SELECT 1 FROM ml.numeros_citados x WHERE x.numero_hmac = v_hmac) THEN 'numero_de_conversa'
  END;
  IF v_mot IS NOT NULL THEN
    PERFORM ml.anotar_comando('criar_missao', v_mis, false, 'contato_recusado');
    UPDATE ml.comandos SET recusas = jsonb_build_array(jsonb_build_object('posicao', 0, 'motivo', v_mot))
    WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado',
                              'recusas', jsonb_build_array(jsonb_build_object('posicao', 0, 'motivo', v_mot)));
  END IF;
  SELECT id INTO v_id FROM ml.contatos WHERE missao_id = v_mis AND numero_hmac = v_hmac AND estado <> 'saiu' ORDER BY id DESC LIMIT 1;
  IF v_id IS NOT NULL THEN
    UPDATE ml.contatos SET ativo = true, numero = v_num, apagado_em = NULL WHERE id = v_id;
  ELSE
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
    VALUES (v_mis, COALESCE(c->>'tipo', 'pessoa'),
            COALESCE(NULLIF(left(regexp_replace(btrim(COALESCE(c->>'nome', '')), '[^[:alnum:] .''&-]', '', 'g'), 80), ''), 'Recado do Jean'),
            v_num, v_hmac, 'indicacao_jean',
            'recado avulso que o Jean pediu ' || CASE WHEN c->>'via' = 'projeto' THEN 'pelo Projeto' ELSE 'pelo WhatsApp dele' END
              || ' em ' || to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'),
            'legítimo interesse (LGPD, art. 7º, IX): o recado que o Jean pediu para mandar a quem ele indicou', 'a_contatar')
    RETURNING id INTO v_id;
  END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', v_mis, 'contato_id', v_id);
END
$fn$;
COMMENT ON FUNCTION ml.preparar_recado_avulso(jsonb) IS 'Workflow 10: o contato do recado avulso do Jean a um número novo (pelo WhatsApp dele ou pelo Projeto, DEC-169), na secretária, com a origem "indicação do Jean"; recusa o bloqueado, o da lista e o que está noutra missão (DEC-125).';
REVOKE ALL ON FUNCTION ml.preparar_recado_avulso(jsonb) FROM PUBLIC;
