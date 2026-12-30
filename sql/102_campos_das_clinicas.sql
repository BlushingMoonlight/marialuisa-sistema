-- 102_campos_das_clinicas.sql — Os campos dos avisos das clínicas, como o RXSync manda (DEC-297; o PR 17 do plano
-- docs/planos/maria-funcionaria.md; rxsync-sistema#382; trava 84). A conferência campo a campo com o sql/135 do
-- rxsync-sistema achou dois campos que a Maria jogava fora sem erro: a etapa (o status do cadastro, como "Em teste") e o
-- plano (como "Gestão"), porque a ml.detalhe_do_caso só aceitava letras minúsculas e sublinhado. Agora cada um passa
-- por uma lista fixa e vira a palavra curta de sempre; o que não está na lista continua fora (nenhum texto livre da
-- clínica, trava 84).
-- Quem usa: o 93, pela ml.api_evento_do_cliente (a de sempre), que chama a ml.detalhe_do_caso.
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- O que é:
--   - ml.detalhe_do_caso: a etapa ("Em teste", "Aguardando dados", "Em implantação", "Pago") vira em_teste,
--     aguardando_dados, em_implantacao e pago; o plano ("Essencial", "Gestão", "Enterprise", com ou sem acento, em
--     qualquer caixa) vira essencial, gestao e enterprise; o motivo escolhido e o resto, como antes;
--   - ml.api_evento_do_cliente: a mesma do sql/081, com uma mudança só: o RXSync não manda o dados.contato (só manda o
--     WhatsApp do responsável pela conta, com o canal "cliente"), e sem ele todo caso ficava "sem_dono". O canal
--     "cliente" vale como o dono; o "contato" com outro valor continua fechando a porta (trava 84).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.detalhe_do_caso(p_tipo text, p_dados jsonb)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE d jsonb := CASE WHEN jsonb_typeof(p_dados) = 'object' THEN p_dados ELSE '{}'::jsonb END; v jsonb := '{}'::jsonb;
  v_n text; v_x text;
BEGIN
  -- Os dias (parado, sem uso, de atraso): um número inteiro pequeno.
  FOREACH v_n IN ARRAY ARRAY['dias_parado', 'dias_sem_uso', 'dias'] LOOP
    IF (d->>v_n) ~ '^[0-9]{1,3}$' THEN v := v || jsonb_build_object(v_n, (d->>v_n)::integer); END IF;
  END LOOP;
  -- A etapa e o plano: o texto do cadastro do RXSync, sem acento e em minúsculas, só se estiver na lista fixa.
  v_x := lower(translate(btrim(COALESCE(d->>'etapa', '')), 'ãâáàçéêíóôõúÃÂÁÀÇÉÊÍÓÔÕÚ ', 'aaaaceeiooouaaaaceeiooou_'));
  IF v_x IN ('em_teste', 'aguardando_dados', 'em_implantacao', 'pago') THEN v := v || jsonb_build_object('etapa', v_x); END IF;
  v_x := lower(translate(btrim(COALESCE(d->>'plano', '')), 'ãâáàçéêíóôõúÃÂÁÀÇÉÊÍÓÔÕÚ ', 'aaaaceeiooouaaaaceeiooou_'));
  IF v_x IN ('essencial', 'gestao', 'enterprise') THEN v := v || jsonb_build_object('plano', v_x); END IF;
  -- O motivo escolhido numa lista: palavras curtas, sem número nem pontuação.
  IF (d->>'motivo_escolhido') ~ '^[a-z_]{1,40}$' THEN v := v || jsonb_build_object('motivo_escolhido', d->>'motivo_escolhido'); END IF;
  -- As datas: só a data, no formato do envelope.
  FOREACH v_n IN ARRAY ARRAY['termina_em', 'golive_em', 'caiu_em'] LOOP
    IF (d->>v_n) ~ '^\d{4}-\d{2}-\d{2}' THEN
      BEGIN
        v := v || jsonb_build_object(v_n, ((d->>v_n)::timestamptz)::text);
      EXCEPTION WHEN others THEN NULL;
      END;
    END IF;
  END LOOP;
  -- O link de pagamento, só na cobrança: https, sem espaço, curto (o endereço é conferido com o conhecimento no envio).
  IF p_tipo = 'cobranca.atrasada' AND (d->>'link_pagamento') ~ '^https://[A-Za-z0-9.-]+\.[a-z]{2,}(/[A-Za-z0-9/_.~%-]*)?$'
     AND length(d->>'link_pagamento') <= 200 THEN
    v := v || jsonb_build_object('link_pagamento', d->>'link_pagamento');
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.detalhe_do_caso(text, jsonb) IS 'Os campos fixos do evento da clínica que ficam no caso: os dias, a etapa e o plano por lista fixa (como o RXSync manda, DEC-297), o motivo escolhido, as datas e o link de pagamento; o resto do "dados" nunca entra (trava 84, DEC-266).';
REVOKE ALL ON FUNCTION ml.detalhe_do_caso(text, jsonb) FROM PUBLIC;

-- O evento da clínica cliente: o caso, no contato do dono (trava 84), agora também pelo canal "cliente" do RXSync.
CREATE OR REPLACE FUNCTION ml.api_evento_do_cliente(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_missao bigint; v_tel text; v_num text; v_nome text; v_em timestamptz; v_comeca timestamptz;
  v_tipo text := e.tipo; v_det jsonb; v_id bigint; n integer;
BEGIN
  IF e.marca <> 'rxsync' THEN RETURN 'sem_trabalho_construido'; END IF;
  IF v_tipo = 'whatsapp.voltou' THEN
    WITH x AS (UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
               FROM ml.contatos c
               WHERE r.contato_id = c.id AND r.gatilho = 'whatsapp.caiu' AND r.estado IN ('esperando', 'ativa') AND c.marca = e.marca
                 AND ((e.ref_externa IS NOT NULL AND c.ref_externa = e.ref_externa) OR (e.telefone_hmac IS NOT NULL AND c.numero_hmac = e.telefone_hmac))
               RETURNING 1)
    SELECT count(*) INTO n FROM x;
    RETURN CASE WHEN n > 0 THEN 'caso_resolvido' ELSE 'sem_caso' END;
  END IF;
  IF NOT ml.caso_de_cliente(v_tipo) THEN RETURN 'sem_trabalho_construido'; END IF;
  IF NOT ml.retomada_ligada(e.marca, v_tipo) THEN RETURN 'caso_desligado'; END IF;
  -- Só o WhatsApp que o dono deu para falar com a RXSync; nunca o número que a assistente da clínica atende (trava 84).
  -- O RXSync manda o aviso da clínica com o canal "cliente" e só com o WhatsApp do responsável pela conta (o
  -- rx_maria_telefone_dono do sql/135 de lá devolve nulo se for o da assistente), sem o "contato": esse canal vale como o
  -- dono (DEC-297). O "contato" que vier com outro valor continua fechando a porta.
  IF COALESCE(e.corpo->'dados'->>'contato', CASE WHEN e.corpo->'origem'->>'canal' = 'cliente' THEN 'dono' END)
     IS DISTINCT FROM 'dono' THEN RETURN 'sem_dono'; END IF;
  v_tel := e.corpo->'pessoa'->>'telefone';
  IF e.telefone_hmac IS NULL OR COALESCE(v_tel, '') = '' THEN RETURN 'sem_telefone'; END IF;
  -- O "pare" vale para todas as marcas, para sempre (trava 1), e a lista do Jean também.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = e.telefone_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n2 WHERE n2.numero_hmac = e.telefone_hmac) THEN RETURN 'nao_responder'; END IF;
  v_num := ml.normalizar_numero(v_tel);
  IF v_num IS NULL THEN RETURN 'sem_telefone'; END IF;
  BEGIN
    v_em := LEAST((e.corpo->>'ocorrido_em')::timestamptz, now());
  EXCEPTION WHEN others THEN
    v_em := e.recebido_em;
  END;
  v_em := COALESCE(v_em, e.recebido_em);
  v_det := ml.detalhe_do_caso(v_tipo, e.corpo->'dados');
  -- O go-live conta do dia do go-live; os outros, do evento. O evento velho não abre nada.
  IF v_tipo = 'cliente.golive' THEN
    v_em := LEAST(COALESCE((v_det->>'golive_em')::timestamptz, v_em), now());
    IF v_em < now() - interval '25 days' THEN RETURN 'evento_velho'; END IF;
  ELSIF v_em < now() - interval '2 days' THEN RETURN 'evento_velho';
  END IF;
  IF v_tipo = 'cobranca.atrasada' AND NOT v_det ? 'link_pagamento' THEN RETURN 'sem_link'; END IF;
  -- A mesma clínica é a mesma pessoa na marca (trava 73): o contato numa missão em andamento, o ativo primeiro.
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = e.marca AND x.numero_hmac = e.telefone_hmac AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND mi.estado = 'em_andamento'
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    -- Quem era lead vira cliente: o papel 2 e a origem de cliente (a conversa passa ao manual de clientes).
    UPDATE ml.contatos SET papel_negocio = 2, origem = 'cliente',
      base_legal = 'execução do contrato: a clínica é cliente da RXSync e deu este WhatsApp para falar com a RXSync (DEC-266)',
      ref_externa = COALESCE(ref_externa, e.ref_externa)
    WHERE id = k.id;
    IF k.papel_negocio = 4 THEN INSERT INTO ml.passagens_de_papel (contato_id, marca, de, para) VALUES (k.id, e.marca, 4, 2); END IF;
    -- A origem de antes não se perde (DEC-010): fica nas origens do contato, com a base legal de antes.
    IF k.origem IS DISTINCT FROM 'cliente' THEN
      INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal)
      VALUES (k.id, e.marca, e.tipo, 'cliente', false, left('antes de virar cliente: ' || COALESCE(k.origem, '') || '; ' || COALESCE(k.base_legal, ''), 300));
    END IF;
  ELSE
    v_missao := ml.missao_permanente(e.marca);
    v_nome := COALESCE(NULLIF(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 200), ''), 'O dono de uma clínica cliente da RXSync');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
    VALUES (v_missao, 'pessoa', left(v_nome, 200), v_num, e.telefone_hmac, 'cliente',
            left('A RXSync, pelo evento ' || v_tipo || ' de ' || to_char(e.recebido_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'), 500),
            'execução do contrato: a clínica é cliente da RXSync e deu este WhatsApp para falar com a RXSync (DEC-266)',
            'a_contatar', NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.ativo),
            e.ref_externa, e.marca, 2)
    RETURNING * INTO k;
  END IF;
  -- O ritmo de cada caso (seção 7.7): o check-in no 3º dia do go-live; os outros, na hora (sempre na janela).
  v_comeca := CASE WHEN v_tipo = 'cliente.golive' THEN v_em + interval '3 days' ELSE now() END;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe)
  VALUES (k.id, k.marca, v_tipo, v_em, v_comeca, v_comeca, v_det)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN CASE WHEN v_id IS NULL THEN 'caso_ja_aberto' ELSE 'caso_aberto' END;
END
$fn$;
COMMENT ON FUNCTION ml.api_evento_do_cliente(ml.api_eventos) IS 'Workflow 93: o evento da clínica cliente do RXSync vira o caso (seção 7.7, DEC-266), só com o touch point dele e o rxsync.conhecimento ligados, só para o WhatsApp do dono (trava 84), com os campos fixos; o whatsapp.voltou fecha a queda.';
REVOKE ALL ON FUNCTION ml.api_evento_do_cliente(ml.api_eventos) FROM PUBLIC;
