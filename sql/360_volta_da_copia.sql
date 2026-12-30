-- 360_volta_da_copia.sql
-- O que é: quem pediu para sair ou foi esquecido depois da cópia não volta com ela, e nada sai sozinho do banco que voltou (DEC-625; travas 1 e 43).
--   1. ml.copia_saidas: a lista que o contêiner maria-copia guarda ao lado das cópias, de hora em hora. Só números embaralhados, o final e o
--      rótulo da lista "Números que ela não responde".
--   2. ml.copia_voltar: no banco da volta, refaz as saídas, apaga de novo os esquecidos, liga o "parar tudo" e descarta a fila que podia já ter saído.
--   3. O gatilho esquecido_de_novo: quem é esquecido pela segunda vez fica com a data nova, que diz se foi antes ou depois da cópia.
-- Quem usa: o contêiner maria-copia (instalacao/copia.sh). Pode rodar de novo: sim.
-- Apaga dado: não aqui; a ml.copia_voltar só roda num banco chamado ml_volta_ e 14 números.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.esquecido_de_novo()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- Quem grava aqui usa ON CONFLICT DO NOTHING: sem isto, ficaria a data da primeira vez.
  UPDATE ml.esquecidos SET em = NEW.em WHERE numero_hmac = NEW.numero_hmac AND marca = NEW.marca AND em < NEW.em;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.esquecido_de_novo() IS 'Gatilho da ml.esquecidos: o segundo "esquecer" da mesma pessoa atualiza a data (DEC-625).';
REVOKE ALL ON FUNCTION ml.esquecido_de_novo() FROM PUBLIC;
DROP TRIGGER IF EXISTS esquecido_de_novo ON ml.esquecidos;
CREATE TRIGGER esquecido_de_novo BEFORE INSERT ON ml.esquecidos FOR EACH ROW EXECUTE FUNCTION ml.esquecido_de_novo();

CREATE OR REPLACE FUNCTION ml.copia_saidas()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'bloqueios', (SELECT COALESCE(jsonb_agg(to_jsonb(b)), '[]') FROM ml.bloqueios b),
    'nao_responder', (SELECT COALESCE(jsonb_agg(to_jsonb(n)), '[]') FROM ml.nao_responder n),
    'sem_interesse', (SELECT COALESCE(jsonb_agg(to_jsonb(s)), '[]') FROM ml.sem_interesse s WHERE s.ate > now()),
    'esquecidos', (SELECT COALESCE(jsonb_agg(to_jsonb(e)), '[]') FROM ml.esquecidos e));
$fn$;
COMMENT ON FUNCTION ml.copia_saidas() IS 'Quem saiu, quem disse não, quem ela não responde e quem foi esquecido, só pelo número embaralhado: a lista guardada ao lado das cópias do banco (DEC-625).';
REVOKE ALL ON FUNCTION ml.copia_saidas() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.copia_voltar(p_saidas jsonb, p_copia_em timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; k record; r jsonb; v_ids bigint[]; v_numeros text[]; v_codigos text[]; v_nao jsonb; v_corte timestamptz; v_saidas integer := 0; v_esquecidos integer := 0; v_fila integer;
BEGIN
  IF current_database() !~ '^ml_volta_[0-9]{14}$' THEN RAISE EXCEPTION 'ml.copia_voltar: só roda no banco de uma volta'; END IF;
  IF jsonb_typeof(p_saidas->'bloqueios') IS DISTINCT FROM 'array' OR jsonb_typeof(p_saidas->'nao_responder') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_saidas->'sem_interesse') IS DISTINCT FROM 'array' OR jsonb_typeof(p_saidas->'esquecidos') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'ml.copia_voltar: a lista de quem saiu não está inteira';
  END IF;
  -- Dentro da cópia, o sinal é a hora em que ela começou; a folga cobre a gravação que estava no meio.
  SELECT c.sinal_em - interval '5 minutes' INTO v_corte FROM ml.copia_banco c WHERE c.id;
  IF v_corte IS NULL THEN RAISE EXCEPTION 'ml.copia_voltar: a cópia não diz quando começou'; END IF;
  -- Nada sai do banco que voltou até o Jean soltar (trava 13).
  UPDATE ml.estado_geral SET parado = true, parado_desde = COALESCE(parado_desde, now()) WHERE id;
  -- Quem foi esquecido antes da cópia já veio sem dado; se voltou a escrever antes dela, a conversa nova fica.
  FOR x IN SELECT e.numero_hmac, e.marca, CASE WHEN e.marca = 'todas' THEN ARRAY['rxsync', 'avx'] ELSE ARRAY[e.marca] END AS marcas
           FROM jsonb_to_recordset(p_saidas->'esquecidos') AS e(numero_hmac text, marca text, em timestamptz) WHERE e.em >= v_corte LOOP
    v_ids := ARRAY(SELECT c.id FROM ml.contatos c WHERE c.esquecido_em IS NULL AND c.tipo <> 'grupo' AND (x.marca = 'todas' OR c.marca = x.marca)
                     AND (c.numero_hmac = x.numero_hmac OR ml.marca_do_email(c.email) = x.numero_hmac) ORDER BY c.id);
    v_numeros := ARRAY(SELECT x.numero_hmac UNION SELECT c.numero_hmac FROM ml.contatos c WHERE c.id = ANY (v_ids));
    -- O código da pessoa em cada negócio, do contato e dos eventos com o telefone dela: vale só na marca dele.
    v_codigos := ARRAY(SELECT c.marca || ':' || c.ref_externa FROM ml.contatos c WHERE c.id = ANY (v_ids) AND c.ref_externa IS NOT NULL AND c.marca = ANY (x.marcas)
                       UNION SELECT a.marca || ':' || a.ref_externa FROM ml.api_eventos a WHERE a.telefone_hmac = ANY (v_numeros) AND a.ref_externa IS NOT NULL AND a.marca = ANY (x.marcas));
    -- O código é da clínica, e outra pessoa pode ter o mesmo: com outro número nele, num contato ou num evento, nada sai pelo código.
    v_codigos := ARRAY(SELECT c FROM unnest(v_codigos) c
      WHERE NOT EXISTS (SELECT 1 FROM ml.contatos o WHERE o.marca || ':' || o.ref_externa = c AND o.esquecido_em IS NULL AND o.numero_hmac <> ALL (v_numeros))
        AND NOT EXISTS (SELECT 1 FROM ml.api_eventos o WHERE o.marca || ':' || o.ref_externa = c AND o.telefone_hmac <> ALL (v_numeros)));
    -- A fila do lead novo, com as mesmas chaves da ml.esquecer: a ml.esquecer_contato não passa por ela. Também sem contato na cópia.
    DELETE FROM ml.leads_novos l WHERE l.chave IN (
      SELECT ml.chave_do_lead(m, p) FROM unnest(x.marcas) m, unnest(v_numeros || ARRAY(SELECT 'contato:' || i FROM unnest(v_ids) i)) p
      UNION ALL SELECT ml.chave_do_lead(split_part(c, ':', 1), substr(c, strpos(c, ':') + 1)) FROM unnest(v_codigos) c);
    -- O evento dela que ainda ia ser trabalhado a criaria de novo.
    UPDATE ml.api_eventos a SET corpo = NULL, ref_externa = NULL, telefone_hmac = NULL, estado = CASE WHEN a.estado = 'a_trabalhar' THEN 'guardado' ELSE a.estado END
    WHERE a.marca = ANY (x.marcas) AND (a.telefone_hmac = ANY (v_numeros) OR (a.telefone_hmac IS NULL AND a.marca || ':' || a.ref_externa = ANY (v_codigos)));
    FOR k IN SELECT c.id, c.numero_hmac FROM ml.contatos c WHERE c.id = ANY (v_ids) ORDER BY c.id LOOP
      CONTINUE WHEN NOT EXISTS (SELECT 1 FROM ml.contatos c WHERE c.id = k.id);   -- já saiu junto com outro contato dela
      IF x.marca = 'todas' THEN
        r := ml.esquecer_contato(k.id, false, false, NULL);
        IF NOT COALESCE((r->>'ok')::boolean, false) THEN RAISE EXCEPTION 'ml.copia_voltar: um esquecido não saiu (%)', r->>'motivo'; END IF;
      ELSIF ml.api_esquecer_pessoa(x.marca, NULL, k.numero_hmac) NOT IN ('esquecido', 'esquecido_na_marca') THEN
        RAISE EXCEPTION 'ml.copia_voltar: um esquecido da marca não saiu';
      END IF;
      v_esquecidos := v_esquecidos + 1;
    END LOOP;
    IF x.marca = 'todas' THEN
      DELETE FROM ml.mensagens m WHERE m.numero_hmac = x.numero_hmac AND (m.contato_id IS NULL OR m.direcao = 'entrada');
      DELETE FROM ml.pessoas p WHERE p.numero_hmac = x.numero_hmac;
    END IF;
  END LOOP;
  INSERT INTO ml.esquecidos (numero_hmac, marca, em)
    SELECT e.numero_hmac, e.marca, e.em FROM jsonb_to_recordset(p_saidas->'esquecidos') AS e(numero_hmac text, marca text, em timestamptz) ON CONFLICT DO NOTHING;
  -- As saídas somam: o que está na cópia ou na lista de agora continua valendo.
  FOR x IN SELECT b.numero_hmac, b.quando FROM jsonb_to_recordset(p_saidas->'bloqueios') AS b(numero_hmac text, quando timestamptz)
           WHERE NOT EXISTS (SELECT 1 FROM ml.bloqueios y WHERE y.numero_hmac = b.numero_hmac) LOOP
    INSERT INTO ml.bloqueios (numero_hmac, quando) VALUES (x.numero_hmac, x.quando) ON CONFLICT DO NOTHING;
    PERFORM ml.registrar_saida(x.numero_hmac);   -- o contato fica como "saiu", e a fila dele, descartada
    v_saidas := v_saidas + 1;
  END LOOP;
  INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo, incluido_em)
    SELECT n.numero_hmac, n.final_numero, n.rotulo, n.incluido_em
    FROM jsonb_to_recordset(p_saidas->'nao_responder') AS n(numero_hmac text, final_numero text, rotulo text, incluido_em timestamptz) ON CONFLICT DO NOTHING;
  v_nao := (SELECT COALESCE(jsonb_object_agg(s.numero_hmac || ':' || s.negocio, s.ate), '{}') FROM ml.sem_interesse s);
  INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate)
    SELECT s.numero_hmac, s.negocio, s.ate FROM jsonb_to_recordset(p_saidas->'sem_interesse') AS s(numero_hmac text, negocio text, ate timestamptz)
    ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = GREATEST(ml.sem_interesse.ate, EXCLUDED.ate);
  -- O retorno não lê essa lista: quem disse não depois da cópia tem os retornos parados, como quando disse. O "não" que já estava nela fica como
  -- veio, porque a pessoa pode ter voltado a querer antes da cópia.
  FOR k IN SELECT c.id FROM ml.contatos c JOIN ml.missoes mi ON mi.id = c.missao_id JOIN ml.sem_interesse s ON s.numero_hmac = c.numero_hmac AND s.negocio IN (c.marca, mi.negocio)
           WHERE s.ate > now() AND to_jsonb(s.ate) IS DISTINCT FROM v_nao->(s.numero_hmac || ':' || s.negocio) ORDER BY c.id LOOP
    PERFORM ml.parar_pelo_nao(k.id, 'sem_interesse');
  END LOOP;
  -- A fila da hora da cópia pode já ter saído: não sai de novo. O lote que ainda espera o Jean fica, porque só sai com ele.
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'voltou_da_copia'
  WHERE m.direcao = 'saida' AND m.estado = 'na_fila' AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND NOT l.liberado);
  GET DIAGNOSTICS v_fila = ROW_COUNT;
  UPDATE ml.copia_banco SET sinal_em = now(), copia_em = p_copia_em, falha = '', prova_falha_em = NULL WHERE id;
  RETURN jsonb_build_object('saidas', v_saidas, 'esquecidos', v_esquecidos, 'fila', v_fila);
END
$fn$;
COMMENT ON FUNCTION ml.copia_voltar(jsonb, timestamptz) IS 'No banco da volta (ml_volta_ e 14 números; no de verdade, recusa): refaz as saídas, apaga de novo os esquecidos depois da cópia, liga o parar tudo e descarta a fila (DEC-625, travas 1 e 43).';
REVOKE ALL ON FUNCTION ml.copia_voltar(jsonb, timestamptz) FROM PUBLIC;
