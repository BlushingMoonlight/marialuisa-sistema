-- 095_antes_de_ligar.sql. O que é: os ajustes antes de a primeira marca ligar (DEC-285): o teto de avisos de lead novo
-- por marca e por hora, um aviso por pessoa (o lead novo leva a vez da entrada), a mesma pessoa em dois contatos da
-- marca e o estado da mensagem pedida que saiu por outro caminho.
-- Quem usa: o 93 (ml.leads_para_avisar, ml.leads_avisados, ml.mensagens_pedidas_a_enfileirar pela
--   ml.api_trabalhar_eventos e ml.api_mensagem_pedida), o 30 (o aviso do lead com a vez e o resumo), o 61
--   (ml.retomadas_a_fazer e ml.retomada_vale), o 54 e o 17 (ml.esquecer) e o 93 de novo (ml.api_esquecer_pessoa, o
--   pessoa.esquecer de um negócio).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, DROP CONSTRAINT IF EXISTS, DROP INDEX IF EXISTS, CREATE INDEX IF NOT
--   EXISTS e CREATE OR REPLACE; a conferência das retomadas repetidas só lê.
-- O que é:
--   - O teto (trava 91): os 10 primeiros leads de uma marca numa hora (contada da chegada de cada um) avisam um por um;
--     o 11º em diante entra num resumo só por marca ("mais N leads da RXSync nesta hora", com a contagem por entrada e
--     quantos ela chama), no máximo um resumo por marca a cada hora. Nenhum lead se perde: a linha fica em
--     ml.leads_novos, e quem deixou o telefone segue o caminho dele (o contato, a vez da entrada). O resumo vai ao 30
--     como um "lead_novo" com o número do primeiro lead do grupo; a confirmação do 93 confirma o grupo inteiro (sem
--     mudar o 93).
--   - Um aviso por pessoa (trava 75): o lead novo leva a vez da entrada que já está aberta para a mesma pessoa e marca
--     (quando, quantas vezes, se espera outra conversa, a cidade da ficha da AVX), e o aviso do começo da vez não sai
--     quando o lead que a levou foi avisado (ou ainda vai ser). A vez que abre depois do aviso do lead avisa como antes.
--   - A mesma pessoa em dois contatos da marca (trava 75 e 92): o "nada na fila", a "uma vez por pessoa na rodada", a
--     vez já aberta, as boas-vindas uma vez só e o mesmo modelo em 7 dias olham o número (numero_hmac) dentro da marca,
--     não só o contato; e um índice único fecha "uma vez do site aberta por contato" também nas boas-vindas e no chat.
--   - A mensagem pedida conta o que aconteceu: a que foi à fila passa a "enviada", "descartada" (com o motivo da
--     mensagem) ou "retida", a cada minuto, quando a mensagem sai da fila por qualquer caminho.
--   - O "esquecer" (o 54 e o pessoa.esquecer) também tira a pessoa da fila do aviso do lead.
-- Apaga dado: não (só as linhas de ml.leads_novos da pessoa que o Jean ou o negócio mandou esquecer, como já se apaga o
--   resto dela). Se houver duas vezes do site abertas no mesmo contato, o arquivo para com erro, sem mudar nada.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. As colunas novas da fila do lead novo
-- ---------------------------------------------------------------------------------------------------------------

ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS aviso_saiu boolean NOT NULL DEFAULT false;
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS resumo_de bigint;
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS resumido_em timestamptz;
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS retomada_id bigint;
CREATE INDEX IF NOT EXISTS leads_novos_marca ON ml.leads_novos (marca, recebido_em);
CREATE INDEX IF NOT EXISTS leads_novos_retomada ON ml.leads_novos (retomada_id) WHERE retomada_id IS NOT NULL;
COMMENT ON COLUMN ml.leads_novos.aviso_saiu IS 'Se o aviso saiu de verdade (o 93 confirmou depois do 30); falso quando a fila desistiu (DEC-285).';
COMMENT ON COLUMN ml.leads_novos.resumo_de IS 'O lead passou do teto de 10 por marca na hora e foi no resumo: o número do primeiro lead do grupo, que vai ao 30 (DEC-285). Vazio no aviso de um por um.';
COMMENT ON COLUMN ml.leads_novos.resumido_em IS 'Quando o lead entrou no resumo; um resumo por marca a cada hora (DEC-285).';
COMMENT ON COLUMN ml.leads_novos.retomada_id IS 'A vez da entrada da mesma pessoa e marca que foi no aviso deste lead; o aviso do começo dela não sai de novo (DEC-285).';
COMMENT ON COLUMN ml.leads_novos.avisado_em IS 'Quando o aviso saiu (o 93 confirmou depois do 30), ou quando a fila desistiu (então aviso_saiu fica falso).';

-- A chave da pessoa na fila do lead novo (a mesma conta da ml.anotar_lead_novo do 086).
CREATE OR REPLACE FUNCTION ml.chave_do_lead(p_marca text, p_pessoa text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT encode(sha256(convert_to(p_marca || ':' || p_pessoa, 'UTF8')), 'hex');
$fn$;
COMMENT ON FUNCTION ml.chave_do_lead(text, text) IS 'O SHA-256 da marca e da pessoa, a chave de ml.leads_novos (DEC-272, DEC-285).';
REVOKE ALL ON FUNCTION ml.chave_do_lead(text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O teto: 10 avisos de lead por marca e por hora; o resto num resumo
-- ---------------------------------------------------------------------------------------------------------------

-- O lead que passou do teto: já tinham chegado 10 leads da mesma marca na hora antes dele. Conta pela chegada, e não
-- pela hora do aviso, para a conta não depender de quando o 93 roda.
CREATE OR REPLACE FUNCTION ml.lead_passou_do_teto(p_lead bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT count(*) >= 10 FROM ml.leads_novos x
                   WHERE x.marca = l.marca AND x.id < l.id AND x.recebido_em > l.recebido_em - interval '1 hour'), false)
  FROM ml.leads_novos l WHERE l.id = p_lead;
$fn$;
COMMENT ON FUNCTION ml.lead_passou_do_teto(bigint) IS 'Se o lead chegou depois de outros 10 da mesma marca na hora: vai no resumo, não sozinho (DEC-285, trava 91).';
REVOKE ALL ON FUNCTION ml.lead_passou_do_teto(bigint) FROM PUBLIC;

-- A vez da entrada aberta da mesma pessoa e marca, que ainda não avisou o Jean (a ficha iniciada, o formulário e o mini
-- teste, os que avisam no começo). A pessoa é o HMAC do telefone, como na chave do lead que veio do site.
CREATE OR REPLACE FUNCTION ml.vez_do_lead(p_marca text, p_chave text)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT r.id FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
  WHERE r.marca = p_marca AND r.estado IN ('esperando', 'ativa') AND r.avisada_em IS NULL
    AND r.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido')
    AND k.numero_hmac IS NOT NULL AND ml.chave_do_lead(p_marca, k.numero_hmac) = p_chave
  ORDER BY r.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.vez_do_lead(text, text) IS 'A vez da entrada aberta da mesma pessoa e marca que ainda não avisou o Jean, para ir no aviso do lead novo (DEC-285).';
REVOKE ALL ON FUNCTION ml.vez_do_lead(text, text) FROM PUBLIC;

-- O que o aviso do lead diz da vez: o gatilho, quantas vezes ela escreve, se o número espera outra conversa e a cidade
-- da ficha da AVX; os mesmos campos do aviso do começo (ml.detalhe_do_aviso). Nada, se a vez já acabou. A avisada_em
-- não conta aqui: no reenvio (o 30 falhou), o 61 já marcou a vez como avisada pelo lead, e a vez segue no aviso; quem
-- garante um aviso só é o retomada_id preso ao lead.
CREATE OR REPLACE FUNCTION ml.vez_no_lead(p_retomada bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_strip_nulls(jsonb_build_object('gatilho', r.gatilho, 'vezes', ml.vezes_do_caso(r.marca, r.gatilho),
           'espera', NOT k.ativo, 'cidade', r.detalhe->'cidade'))
  FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
  WHERE r.id = p_retomada AND r.estado IN ('esperando', 'ativa');
$fn$;
COMMENT ON FUNCTION ml.vez_no_lead(bigint) IS 'A vez da entrada no aviso do lead novo: o gatilho, as vezes, a espera e a cidade (DEC-285).';
REVOKE ALL ON FUNCTION ml.vez_no_lead(bigint) FROM PUBLIC;

-- Se o aviso do começo da vez já foi (ou vai) no aviso do lead novo: o lead que a levou foi avisado ou ainda está na fila.
CREATE OR REPLACE FUNCTION ml.vez_no_aviso_do_lead(p_retomada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.leads_novos l WHERE l.retomada_id = p_retomada AND (l.aviso_saiu OR l.avisado_em IS NULL));
$fn$;
COMMENT ON FUNCTION ml.vez_no_aviso_do_lead(bigint) IS 'Se a vez já foi no aviso do lead novo da mesma pessoa e marca: o aviso do começo dela não sai (DEC-285).';
REVOKE ALL ON FUNCTION ml.vez_no_aviso_do_lead(bigint) FROM PUBLIC;

-- A do 086, com o teto e a vez. Em três partes, uma rodada por vez: (1) os leads um por um, até 10 por marca na hora,
-- com a vez da entrada;
-- (2) os que passaram do teto entram num resumo da marca, se não houve resumo dela na última hora (senão esperam);
-- (3) cada resumo que não foi confirmado vai ao 30 como um "lead_novo" com o número do primeiro lead do grupo. As
-- reservas, as 5 tentativas e a confirmação são as de antes; o resumo reserva e confirma o grupo inteiro.
CREATE OR REPLACE FUNCTION ml.leads_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l ml.leads_novos; g record; v jsonb := '[]'; v_vez jsonb;
BEGIN
  -- Uma rodada por vez: duas rodadas do 93 juntas mandariam o mesmo resumo duas vezes.
  PERFORM pg_advisory_xact_lock(hashtext('leads_para_avisar'));
  DELETE FROM ml.leads_novos WHERE recebido_em < now() - interval '30 days';
  FOR l IN SELECT * FROM ml.leads_novos WHERE avisado_em IS NULL AND (reservado_em IS NULL OR reservado_em < now() - interval '10 minutes')
           ORDER BY id LIMIT 500 FOR UPDATE SKIP LOCKED LOOP
    -- O lead do resumo vai com o grupo (parte 3).
    CONTINUE WHEN l.resumo_de IS NOT NULL;
    IF l.tentativas >= 5 THEN
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE id = l.id;
      CONTINUE;
    END IF;
    -- Passou do teto: vai no resumo (parte 2).
    CONTINUE WHEN ml.lead_passou_do_teto(l.id);
    -- A vez da entrada aberta da mesma pessoa e marca fica presa ao lead que avisa sozinho: o aviso do começo dela não
    -- sai de novo (DEC-285). O lead do resumo não leva vez (o resumo não diz quem é), e o começo dela avisa como antes.
    IF l.retomada_id IS NULL THEN
      l.retomada_id := ml.vez_do_lead(l.marca, l.chave);
      IF l.retomada_id IS NOT NULL THEN UPDATE ml.leads_novos SET retomada_id = l.retomada_id WHERE id = l.id; END IF;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE id = l.id;
    v_vez := CASE WHEN l.retomada_id IS NOT NULL THEN ml.vez_no_lead(l.retomada_id) END;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', l.id, 'detalhe', jsonb_strip_nulls(jsonb_build_object(
      'marca', CASE l.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'entrada', l.entrada, 'nome', l.nome, 'final', l.final,
      'empresa', l.empresa, 'origem', l.origem, 'frase', l.frase, 'ela_chama', l.ela_chama OR v_vez IS NOT NULL, 'vez', v_vez))::text));
  END LOOP;
  -- O resumo novo: os que passaram do teto e ainda não estão num resumo, um grupo por marca, se a marca não teve resumo
  -- na última hora. O primeiro lead do grupo é o número do resumo.
  FOR g IN
    SELECT x.marca, array_agg(x.id ORDER BY x.id) AS ids FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NULL AND x.tentativas < 5 AND ml.lead_passou_do_teto(x.id)
      AND NOT EXISTS (SELECT 1 FROM ml.leads_novos y WHERE y.marca = x.marca AND y.resumido_em > now() - interval '1 hour')
    GROUP BY x.marca
  LOOP
    UPDATE ml.leads_novos SET resumo_de = g.ids[1], resumido_em = now() WHERE id = ANY (g.ids);
  END LOOP;
  -- Os resumos a mandar: o grupo sem reserva (ou com a reserva vencida, o 30 falhou), até 5 tentativas.
  FOR g IN
    SELECT x.resumo_de AS id, min(x.marca) AS marca, count(*)::int AS n, count(*) FILTER (WHERE x.ela_chama)::int AS chama,
           max(x.tentativas) AS tentativas
    FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NOT NULL
    GROUP BY x.resumo_de
    HAVING bool_and(x.reservado_em IS NULL OR x.reservado_em < now() - interval '10 minutes')
    ORDER BY x.resumo_de
  LOOP
    IF g.tentativas >= 5 THEN
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE resumo_de = g.id;
      CONTINUE;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE resumo_de = g.id AND avisado_em IS NULL;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', g.id, 'detalhe', jsonb_build_object(
      'resumo', true, 'marca', CASE g.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'n', g.n, 'chama', g.chama,
      'entradas', (SELECT jsonb_object_agg(e.entrada, e.n) FROM (SELECT x.entrada, count(*)::int AS n FROM ml.leads_novos x
                   WHERE x.resumo_de = g.id AND x.avisado_em IS NULL GROUP BY x.entrada) e))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.leads_para_avisar() IS 'Workflow 93: os leads novos para o aviso ao Jean pelo 30, na hora (DEC-272, trava 91), reservados por 10 minutos; até 10 por marca na hora um por um, com a vez da entrada aberta da mesma pessoa (DEC-285); o resto num resumo por marca, um por hora (DEC-285); os dados da pessoa só saem na confirmação (ml.leads_avisados).';
REVOKE ALL ON FUNCTION ml.leads_para_avisar() FROM PUBLIC;

-- A do 086: a confirmação também confirma o grupo do resumo e marca que o aviso saiu.
CREATE OR REPLACE FUNCTION ml.leads_avisados(p_ids jsonb)
RETURNS integer
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH i AS (
    SELECT (x #>> '{}')::bigint AS id FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_ids) = 'array' THEN p_ids ELSE '[]' END) x
    WHERE (x #>> '{}') ~ '^[0-9]{1,18}$'
  ), u AS (
    UPDATE ml.leads_novos SET avisado_em = now(), aviso_saiu = true, nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL
    WHERE avisado_em IS NULL AND reservado_em IS NOT NULL
      AND (id IN (SELECT id FROM i) OR resumo_de IN (SELECT id FROM i))
    RETURNING 1)
  SELECT count(*)::int FROM u;
$fn$;
COMMENT ON FUNCTION ml.leads_avisados(jsonb) IS 'Workflow 93, depois do 30: os leads avisados (e o grupo do resumo, DEC-285) saem da fila com os dados da pessoa (DEC-272, trava 91).';
REVOKE ALL ON FUNCTION ml.leads_avisados(jsonb) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O "esquecer" também limpa a fila do aviso do lead
-- ---------------------------------------------------------------------------------------------------------------

-- Tira da fila do lead novo as linhas da pessoa nas marcas dadas, por cada jeito de chegar à chave (o HMAC do
-- telefone, o código no negócio, o contato). Só com uma marca (o pessoa.esquecer): o código de uma marca cruzado com a
-- outra seria outra pessoa.
CREATE OR REPLACE FUNCTION ml.limpar_leads_da_pessoa(p_marcas text[], p_pessoas text[])
RETURNS integer
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH d AS (
    DELETE FROM ml.leads_novos l
    WHERE l.chave IN (SELECT ml.chave_do_lead(m, p) FROM unnest(p_marcas) m, unnest(p_pessoas) p WHERE COALESCE(p, '') <> '')
    RETURNING 1)
  SELECT count(*)::int FROM d;
$fn$;
COMMENT ON FUNCTION ml.limpar_leads_da_pessoa(text[], text[]) IS 'O pessoa.esquecer de um negócio: a pessoa sai da fila do aviso do lead novo daquela marca (DEC-285); o 54 (ml.esquecer) monta as chaves por par de marca e pessoa.';
REVOKE ALL ON FUNCTION ml.limpar_leads_da_pessoa(text[], text[]) FROM PUBLIC;

-- A do 090, com a fila do lead novo: as chaves da pessoa saem antes (os contatos somem com o esquecer), e só se o
-- esquecer der certo.
CREATE OR REPLACE FUNCTION ml.esquecer(p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; res jsonb; v_hmac text; v_alvos jsonb; v_chaves text[];
BEGIN
  r := ml.conferir_esquecer(p_campos);
  IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
  -- O final do número vem junto com o contato e precisa bater: a aprovação mostra quem vai ser apagado, e um contato
  -- trocado (um número interno errado, ou de um texto de terceiro) é recusado.
  IF regexp_replace(COALESCE(p_campos->>'final', ''), '\D', '', 'g') IS DISTINCT FROM COALESCE(r->'previa'->>'final', '') THEN
    RETURN ml.recusar_comando('esquecer', NULL, 'contato_nao_confere');
  END IF;
  v_hmac := (SELECT k.numero_hmac FROM ml.contatos k WHERE k.id = (r->>'contato_id')::bigint);
  v_alvos := ml.alvos_da_saida(v_hmac);
  -- Quem a pessoa é na fila do lead novo (DEC-285), por par de marca e pessoa: o HMAC do telefone nas duas marcas, o
  -- código no negócio só na marca do próprio contato (o mesmo código noutra marca é outra pessoa) e o contato (único).
  v_chaves := ARRAY(SELECT ml.chave_do_lead(m, v_hmac) FROM unnest(ARRAY['rxsync', 'avx']) m WHERE v_hmac IS NOT NULL)
    || ARRAY(SELECT ml.chave_do_lead(k.marca, k.ref_externa) FROM ml.contatos k
             WHERE k.numero_hmac = v_hmac AND k.ref_externa IS NOT NULL AND k.marca IN ('rxsync', 'avx'))
    || ARRAY(SELECT ml.chave_do_lead(m, 'contato:' || k.id) FROM ml.contatos k, unnest(ARRAY['rxsync', 'avx']) m WHERE k.numero_hmac = v_hmac);
  res := ml.esquecer_contato((r->>'contato_id')::bigint, (r->>'nao_responder')::boolean, (r->>'agradecer')::boolean, r->>'mensagem');
  IF COALESCE((res->>'ok')::boolean, false) THEN
    PERFORM ml.enfileirar_saida(v_alvos, v_hmac, 'esquecer');
    DELETE FROM ml.leads_novos WHERE chave = ANY (v_chaves);
  END IF;
  RETURN res;
END
$fn$;
COMMENT ON FUNCTION ml.esquecer(jsonb) IS 'Workflow 54: o "esquecer" confirmado como os outros comandos (pelo "pode" do Jean ou pela aprovação dele a cada uso); confere de novo, com o final do número que precisa bater com o contato, e apaga (trava 43, DEC-142, DEC-170); avisa as marcas de origem com o pessoa.saiu (DEC-279); tira a pessoa da fila do aviso do lead novo (DEC-285).';
REVOKE ALL ON FUNCTION ml.esquecer(jsonb) FROM PUBLIC;

-- A do 090, com a fila do lead novo daquela marca (também quando não há contato: o lead entra com a entrada desligada).
CREATE OR REPLACE FUNCTION ml.api_esquecer_pessoa(p_marca text, p_ref text, p_tel text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; v_numeros text[]; v_missoes bigint[]; r jsonb; n text;
BEGIN
  v_ids := ARRAY(SELECT k.id FROM ml.contatos k WHERE k.marca = p_marca AND k.esquecido_em IS NULL
                 AND ((p_ref IS NOT NULL AND k.ref_externa = p_ref) OR (p_tel IS NOT NULL AND k.numero_hmac = p_tel)) ORDER BY k.id);
  -- Os outros eventos da pessoa naquela marca perdem o que a identifica.
  UPDATE ml.api_eventos SET corpo = NULL, ref_externa = NULL, telefone_hmac = NULL
  WHERE marca = p_marca AND ((p_ref IS NOT NULL AND ref_externa = p_ref) OR (p_tel IS NOT NULL AND telefone_hmac = p_tel));
  -- O pessoa.saiu ainda na fila para este negócio sai também: nunca volta a quem pediu para esquecer (DEC-279).
  DELETE FROM ml.saidas_negocio
  WHERE marca = p_marca AND estado = 'pendente' AND ((p_ref IS NOT NULL AND ref_externa = p_ref) OR (p_tel IS NOT NULL AND telefone_hmac = p_tel));
  -- A fila do aviso do lead novo daquela marca (DEC-285): pelo telefone, pelo código e pelos contatos.
  PERFORM ml.limpar_leads_da_pessoa(ARRAY[p_marca], ARRAY[p_tel, p_ref]
    || ARRAY(SELECT k.numero_hmac FROM ml.contatos k WHERE k.id = ANY (v_ids))
    || ARRAY(SELECT 'contato:' || k.id FROM ml.contatos k WHERE k.id = ANY (v_ids)));
  IF cardinality(v_ids) = 0 THEN RETURN 'nada_a_apagar'; END IF;
  v_numeros := ARRAY(SELECT DISTINCT k.numero_hmac FROM ml.contatos k WHERE k.id = ANY (v_ids));
  IF NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = ANY (v_numeros) AND x.esquecido_em IS NULL AND x.marca <> p_marca) THEN
    -- Só esta marca conhece o número: o mesmo "esquecer" do 54, sem agradecimento e sem a lista do não.
    FOREACH n IN ARRAY v_numeros LOOP
      r := ml.esquecer_contato((SELECT min(k.id) FROM ml.contatos k WHERE k.id = ANY (v_ids) AND k.numero_hmac = n), false, false, NULL);
      IF NOT COALESCE((r->>'ok')::boolean, false) THEN RETURN 'esquecer_recusado'; END IF;
    END LOOP;
    RETURN 'esquecido';
  END IF;
  -- O número também está em outra marca: sai só o que é desta.
  v_missoes := ARRAY(SELECT DISTINCT k.missao_id FROM ml.contatos k WHERE k.id = ANY (v_ids));
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado porque um negócio pediu para esquecer um contato desta missão (DEC-256).'
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) c
                WHERE (c->>'contato_id') ~ '^[0-9]{1,18}$' AND (c->>'contato_id')::bigint = ANY (v_ids));
  DELETE FROM ml.mensagens WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.campos_extraidos WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.recados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.fichas_passagem WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.tetos_avisados WHERE contato_id = ANY (v_ids);
  UPDATE ml.ordens_pendentes SET campos = '{"feito": true}'
  WHERE (campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (campos->>'contato_id')::bigint = ANY (v_ids);
  -- O CRM daquela marca: a relação de venda do negócio e a linha do tempo das missões dela.
  DELETE FROM ml.atividades a USING ml.pessoas p WHERE a.pessoa_id = p.id AND p.numero_hmac = ANY (v_numeros)
    AND (a.missao_id = ANY (v_missoes) OR a.relacao_id IN (SELECT r.id FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo
                                                          WHERE r.pessoa_id = p.id AND t.negocio = p_marca));
  DELETE FROM ml.relacoes r USING ml.pessoas p, ml.tipos_crm t
  WHERE r.pessoa_id = p.id AND p.numero_hmac = ANY (v_numeros) AND t.chave = r.tipo AND t.negocio = p_marca;
  DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND mi.estado <> 'encerrada'
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.missao_id = mi.id AND x.esquecido_em IS NULL);
  PERFORM ml.anotar_comando('esquecer', NULL, true, 'pedido_do_negocio');
  RETURN 'esquecido_na_marca';
END
$fn$;
COMMENT ON FUNCTION ml.api_esquecer_pessoa(text, text, text) IS 'O pessoa.esquecer de um negócio (seção 8.4 do plano, DEC-256): esquece a pessoa naquela marca, como o workflow 54; se o número também está em outra marca, apaga só o desta; tira da fila o pessoa.saiu dela para este negócio (DEC-279) e a fila do aviso do lead novo daquela marca (DEC-285).';
REVOKE ALL ON FUNCTION ml.api_esquecer_pessoa(text, text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A mesma pessoa em dois contatos da marca: o número dentro da marca
-- ---------------------------------------------------------------------------------------------------------------

-- Se a pessoa (o número, dentro da marca do contato) tem alguma mensagem na fila, em qualquer contato.
CREATE OR REPLACE FUNCTION ml.numero_tem_fila(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.contatos x ON x.numero_hmac = k.numero_hmac AND x.marca IS NOT DISTINCT FROM k.marca
                 JOIN ml.mensagens f ON f.contato_id = x.id
                 WHERE k.id = p_contato AND f.estado = 'na_fila');
$fn$;
COMMENT ON FUNCTION ml.numero_tem_fila(bigint) IS 'Se o número do contato tem mensagem na fila em algum contato da mesma marca (DEC-285): a mesma pessoa em dois contatos da marca não recebe duas coisas juntas.';
REVOKE ALL ON FUNCTION ml.numero_tem_fila(bigint) FROM PUBLIC;

-- A do 094: a vez aberta, as boas-vindas uma vez só e o chat que para a outra vez olham o número dentro da marca, não
-- só o contato (DEC-285); um lock pelo número serializa duas aberturas da mesma pessoa.
CREATE OR REPLACE FUNCTION ml.abrir_retomada(p_contato bigint, p_gatilho text, p_evento_em timestamptz)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_em timestamptz := LEAST(COALESCE(p_evento_em, now()), now()); v_comeca timestamptz; v_id bigint;
BEGIN
  IF ml.caso_de_cliente(p_gatilho) THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.marca NOT IN ('rxsync', 'avx') OR k.numero IS NULL THEN RETURN NULL; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('retomada:' || k.marca || ':' || COALESCE(k.numero_hmac, k.id::text)));
  -- O evento velho (mais de 5 dias) não abre nada: o prazo já passou.
  IF v_em < now() - interval '5 days' THEN RETURN NULL; END IF;
  -- As boas-vindas só do RXSync e uma vez por pessoa na marca, em qualquer estado (DEC-276, DEC-285).
  IF p_gatilho = 'ficha.concluida' AND (k.marca <> 'rxsync'
     OR EXISTS (SELECT 1 FROM ml.retomadas b JOIN ml.contatos x ON x.id = b.contato_id
                WHERE x.marca = k.marca AND x.numero_hmac = k.numero_hmac AND b.gatilho = 'ficha.concluida')) THEN RETURN NULL; END IF;
  -- O chat do site do RXSync (DEC-284): a pessoa perguntou agora. Só no RXSync e dentro do prazo (1 dia); a outra vez
  -- aberta do site da mesma pessoa na marca (a retomada, as boas-vindas, outro chat) para, como quando a pessoa
  -- responde, e a do chat abre já, ativa, sem aviso ao Jean (o lead novo já avisou, com a dúvida, DEC-272) e sem
  -- esperar a janela.
  IF p_gatilho = 'chat.iniciado' THEN
    IF k.marca <> 'rxsync' OR v_em < now() - ml.prazo_do_caso(p_gatilho) THEN RETURN NULL; END IF;
    -- O 'respondeu' aqui quer dizer "o chat parou a outra vez": sem motivo novo (o painel de TV não ganha chave).
    UPDATE ml.retomadas r SET estado = 'parada', motivo = 'respondeu', acabou_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND x.marca = k.marca AND x.numero_hmac = k.numero_hmac
      AND r.estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(r.gatilho);
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado)
    VALUES (k.id, k.marca, p_gatilho, v_em, v_em, v_em, 'ativa')
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
  -- A vez já aberta da mesma pessoa na marca vale, em qualquer contato dela que segue de pé (DEC-285): o contato
  -- esquecido, apagado ou numa missão que não está em andamento não segura a vez do contato novo.
  SELECT r.id INTO v_id FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = k.marca AND x.numero_hmac = k.numero_hmac AND r.estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(r.gatilho)
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
  ORDER BY r.id LIMIT 1;
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  v_comeca := CASE WHEN p_gatilho = 'ficha.iniciada' THEN v_em + interval '30 minutes' ELSE v_em END;
  -- As boas-vindas saem 10 minutos depois da ficha concluída; o resto, 1 hora depois do começo.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em)
  VALUES (k.id, k.marca, p_gatilho, v_em, v_comeca,
          v_comeca + CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '10 minutes' ELSE interval '1 hour' END)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) IS 'O 93: abre a retomada do contato pelo evento do site (seção 7.6, trava 75, DEC-260); a que já está aberta para a mesma pessoa na marca vale (DEC-285); nunca um caso de clínica (DEC-266); as boas-vindas do RXSync em 10 minutos, uma vez por pessoa (DEC-276); o chat do site já, ativo, parando a outra vez aberta do site da pessoa (DEC-284).';
REVOKE ALL ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) FROM PUBLIC;

-- Uma vez do site aberta por contato, no banco, também nas boas-vindas e no chat (trava 75, DEC-285). Os casos das
-- clínicas ficam de fora: podem ter vários abertos (um por gatilho, o índice do 081). Antes, a conferência: com duas
-- abertas no mesmo contato, o arquivo para, sem mudar nada (nenhuma linha é apagada nem fechada por aqui).
DO $chk$
BEGIN
  IF EXISTS (SELECT 1 FROM ml.retomadas
             WHERE estado IN ('esperando', 'ativa')
               AND gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado')
             GROUP BY contato_id HAVING count(*) > 1) THEN
    RAISE EXCEPTION 'há contato com duas vezes do site abertas: o Jean decide antes (nada foi mudado)';
  END IF;
END
$chk$;
DROP INDEX IF EXISTS ml.retomadas_site_uma_aberta;
CREATE UNIQUE INDEX IF NOT EXISTS retomadas_site_uma_aberta_todas ON ml.retomadas (contato_id)
  WHERE estado IN ('esperando', 'ativa')
    AND gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado');

-- A do 081: o "nada na fila" olha o número dentro da marca (DEC-285).
CREATE OR REPLACE FUNCTION ml.retomada_vale(p_retomada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT r.passo > 0 AND (r.estado = 'ativa' OR (r.estado = 'fim' AND r.motivo = 'tres_contatos'))
       AND r.gatilho <> 'cobranca.atrasada'
       AND COALESCE(r.acabou_em, now()) > now() - interval '2 hours'
       AND k.ativo AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pausado_em IS NULL
       AND mi.estado = 'em_andamento' AND ml.retomada_ligada(r.marca, r.gatilho)
       -- No check-in, a resposta ao 3º dia não para o 30º: conta só a resposta depois da vez de agora.
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada'
                         AND m.criada_em >= CASE WHEN r.gatilho = 'cliente.golive' THEN COALESCE(r.ultima_vez_em, r.evento_em) ELSE r.evento_em END)
       -- Nada na fila da pessoa, em qualquer contato dela na marca (DEC-285).
       AND NOT ml.numero_tem_fila(k.id)
    FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.id = p_retomada), false);
$fn$;
COMMENT ON FUNCTION ml.retomada_vale(bigint) IS 'Se a vez da retomada ou do caso da clínica ainda vale para escrever: contada há pouco, sem resposta da pessoa (no check-in, depois da vez de agora), nada na fila da pessoa na marca (DEC-285), o contato ativo e o touch point ligado; nunca a cobrança, que não passa pela IA (DEC-260, DEC-266).';
REVOKE ALL ON FUNCTION ml.retomada_vale(bigint) FROM PUBLIC;

-- A do 094: o aviso do começo não sai quando a vez já foi no aviso do lead novo (DEC-285); o "nada na fila" e a "uma
-- vez por rodada" olham o número dentro da marca (DEC-285). O resto, igual.
CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE (retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint;
BEGIN
  -- O que para: quem saiu (o "pare" vale para todas as marcas, trava 1), foi esquecido, respondeu depois do evento (menos
  -- o check-in, que continua até o 30º dia), tem reunião (a retomada), passou do prazo, ou o touch point desligou.
  -- A clínica que quer cancelar ou parou de usar e respondeu: o Jean é avisado (a conversa fica na "Ler conversa").
  FOR x IN
    WITH u AS (
  UPDATE ml.retomadas r SET estado = CASE WHEN s.motivo IN ('prazo', 'tres_contatos') THEN 'fim' ELSE 'parada' END, motivo = s.motivo, acabou_em = now()
  FROM (SELECT r2.id, CASE
          WHEN k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
            OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
            OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          WHEN now() > r2.evento_em + ml.prazo_do_caso(r2.gatilho) THEN 'prazo'
          -- A vez que já escreveu o que pode (o <marca>.retomada desligado depois da 1ª) acaba aqui (DEC-276).
          WHEN r2.passo >= ml.vezes_do_caso(r2.marca, r2.gatilho) THEN 'tres_contatos'
          WHEN NOT ml.retomada_ligada(r2.marca, r2.gatilho) THEN 'desligada'
        END AS motivo
        FROM ml.retomadas r2 LEFT JOIN ml.contatos k ON k.id = r2.contato_id
        WHERE r2.estado IN ('esperando', 'ativa')) s
  WHERE r.id = s.id AND s.motivo IS NOT NULL
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.motivo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, NULL) || '{"respondeu": true}')::text;
    RETURN NEXT;
  END LOOP;
  DELETE FROM ml.retomadas WHERE acabou_em < now() - interval '6 months';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- O contato da missão permanente que esperava a outra conversa do número acabar volta a ficar ativo quando o número
  -- fica livre (DEC-031): a outra conversa da permanente fica inativa depois de 7 dias sem mensagem (ml.limpar_permanente).
  UPDATE ml.contatos k SET ativo = true
  FROM ml.retomadas r, ml.missoes mi
  WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa') AND mi.id = k.missao_id AND mi.permanente AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id);
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam. A vez
  -- que já foi no aviso do lead novo da mesma pessoa e marca (ou vai, com o lead ainda na fila) não avisa de novo: o
  -- Jean recebe um aviso por pessoa (DEC-285). A avisada_em fica marcada nos dois casos.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada',
                                             'ficha.concluida', 'chat.iniciado')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL AND NOT ml.vez_no_aviso_do_lead(u.id) ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    -- Quantas vezes ela vai escrever (1 só com a entrada; 3 com a retomada), para o aviso dizer o certo (DEC-276).
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)
                || jsonb_build_object('vezes', ml.vezes_do_caso(x.marca, x.gatilho)))::text;
    RETURN NEXT;
  END LOOP;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- da pessoa na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        -- O chat do site tem a vez dele, de minuto em minuto e fora da janela (ml.chats_a_fazer, o 93, DEC-284).
        AND r.gatilho <> 'chat.iniciado'
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento'
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        -- Nada da pessoa na fila, em qualquer contato dela na marca (DEC-285).
        AND NOT ml.numero_tem_fila(k.id)
        -- Uma vez por pessoa na rodada (o número dentro da marca, DEC-285): a outra fica para a próxima (a primeira põe
        -- algo na fila). A vez do chat não conta aqui (DEC-285, correção): ela não sai por esta lista, e antes podia
        -- segurar a vez de outra entrada da pessoa até acabar.
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 JOIN ml.contatos k3 ON k3.id = r3.contato_id
                        WHERE k3.numero_hmac = k.numero_hmac AND k3.marca IS NOT DISTINCT FROM k.marca
                          AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.marca, r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho)
                          AND r3.gatilho <> 'chat.iniciado')
      ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET passo = r.passo + 1, ultima_vez_em = now(),
        estado = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'fim' ELSE r.estado END,
        motivo = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'tres_contatos' END,
        acabou_em = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN now() END,
        -- A retomada e o onboarding: o 2º no dia útil seguinte; o 3º, o último, no 4º dia depois do evento. O WhatsApp:
        -- o 2º 1 hora depois. O check-in: o 2º no 30º dia do go-live.
        proximo_em = CASE WHEN r.gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour'
                          WHEN r.gatilho = 'cliente.golive' THEN r.evento_em + interval '30 days'
                          ELSE CASE r.passo + 1 WHEN 1 THEN ml.somar_dias_uteis(now(), 1)
                                                WHEN 2 THEN GREATEST(ml.somar_dias_uteis(now(), 1), r.evento_em + interval '3 days') END END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.passo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
  LOOP
    retomada_id := x.id; contato_id := x.contato_id; missao_id := x.k_missao;
    IF x.gatilho = 'cobranca.atrasada' THEN
      -- A cobrança: só o texto aprovado, sem a IA (trava 85); sem ele, nada sai e o Jean é avisado.
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe);
      IF v_txt IS NULL THEN
        UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      ELSE
        v_fila := ml.enfileirar_resposta(x.contato_id, v_txt, 'texto');
        PERFORM ml.marcar_iniciativa(v_fila, 'cobranca');
      END IF;
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.retomadas_a_fazer(integer) IS 'Workflow 61 (DEC-267: as vezes pela marca; DEC-276: as entradas do RXSync e as boas-vindas, sem aviso, e quantas vezes no aviso; DEC-277: a cobrança marcada como iniciativa; DEC-284: o chat do site só para aqui, a vez dele é da ml.chats_a_fazer; DEC-285: o começo que já foi no aviso do lead novo não avisa de novo, e o "nada na fila" e a "uma por rodada" pelo número dentro da marca): para a retomada ou o caso que deve parar (sempre); com o touch point ligado, os avisos ao Jean e as vezes que saem agora, na janela: a retomada (até 3 em 5 dias, trava 75, DEC-260) e os casos das clínicas (seção 7.7, DEC-266), com a cobrança na fila pelo texto aprovado (trava 85).';
REVOKE ALL ON FUNCTION ml.retomadas_a_fazer(integer) FROM PUBLIC;
COMMENT ON COLUMN ml.retomadas.avisada_em IS 'Quando o Jean foi avisado do começo: pelo aviso da vez ou, quando ela foi junto, pelo aviso do lead novo da mesma pessoa e marca (DEC-285).';

-- ---------------------------------------------------------------------------------------------------------------
-- 5. A mensagem pedida: a mesma pessoa pelo número e o estado que conta o que aconteceu
-- ---------------------------------------------------------------------------------------------------------------

ALTER TABLE ml.mensagens_pedidas DROP CONSTRAINT IF EXISTS mensagens_pedidas_estado_check;
ALTER TABLE ml.mensagens_pedidas ADD CONSTRAINT mensagens_pedidas_estado_check
  CHECK (estado IN ('esperando', 'na_fila', 'parada', 'enviada', 'descartada', 'retida'));
ALTER TABLE ml.mensagens_pedidas DROP CONSTRAINT IF EXISTS mensagens_pedidas_motivo_check;
ALTER TABLE ml.mensagens_pedidas ADD CONSTRAINT mensagens_pedidas_motivo_check CHECK (motivo ~ '^[a-z_]{1,40}$');
CREATE INDEX IF NOT EXISTS mensagens_pedidas_na_fila ON ml.mensagens_pedidas (id) WHERE estado = 'na_fila';
COMMENT ON COLUMN ml.mensagens_pedidas.estado IS 'esperando (a janela, o contato livre), na_fila (foi à fila do 22), enviada, descartada ou retida (a mensagem saiu da fila por um desses caminhos, conferido a cada minuto, DEC-285) ou parada (nem foi à fila, ou ficou velha nela).';
COMMENT ON COLUMN ml.mensagens_pedidas.motivo IS 'Por que parou: prazo (2 dias, ou 24 horas na fila), desligada (o touch point desligou), saiu (o "pare", a lista do Jean, esquecido), sem_texto (o modelo saiu do arquivo); na descartada e na retida, o motivo da mensagem (DEC-285), ou apagada, se a mensagem sumiu.';
COMMENT ON COLUMN ml.mensagens_pedidas.acabou_em IS 'Quando foi à fila ou parou; na enviada, na descartada e na retida, quando o estado foi conferido (DEC-285).';

-- A do 087: o mesmo modelo à mesma pessoa em 7 dias olha o número dentro da marca, e só conta o pedido que saiu ou ainda
-- pode sair (o parado, o descartado e o retido não contam) (DEC-285).
CREATE OR REPLACE FUNCTION ml.api_mensagem_pedida(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_modelo text := e.corpo->'dados'->>'modelo'; v_em timestamptz; v_id bigint;
BEGIN
  -- O texto vem do arquivo oficial: os dois ligados, o da mensagem pedida e o do conhecimento da marca (trava 87).
  IF NOT ml.touch_point_ligado(e.marca || '.mensagem_pedido') OR NOT ml.touch_point_ligado(e.marca || '.conhecimento') THEN
    RETURN 'desligado';
  END IF;
  IF v_modelo IS NULL OR v_modelo !~ '^[a-z0-9][a-z0-9-]{0,39}$' THEN RETURN 'sem_modelo'; END IF;
  IF ml.texto_do_modelo(e.marca, v_modelo) IS NULL THEN RETURN 'modelo_sem_texto'; END IF;
  BEGIN
    v_em := LEAST((e.corpo->>'ocorrido_em')::timestamptz, now());
  EXCEPTION WHEN others THEN
    v_em := e.recebido_em;
  END;
  IF COALESCE(v_em, e.recebido_em) < now() - interval '2 days' THEN RETURN 'evento_velho'; END IF;
  IF e.ref_externa IS NULL AND e.telefone_hmac IS NULL THEN RETURN 'sem_pessoa'; END IF;
  -- Só quem já conversa com ela na marca: o contato numa missão em andamento que já escreveu a ela. Nunca cria contato.
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = e.marca AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
    AND ((e.ref_externa IS NOT NULL AND x.ref_externa = e.ref_externa) OR (e.telefone_hmac IS NOT NULL AND x.numero_hmac = e.telefone_hmac))
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = x.id AND m.direcao = 'entrada')
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN 'sem_conversa'; END IF;
  -- O "pare" vale para todas as marcas, para sempre (trava 1), e a lista do Jean também.
  IF k.estado = 'saiu' OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN RETURN 'nao_responder'; END IF;
  -- O mesmo modelo à mesma pessoa (o número, em qualquer contato dela na marca), uma vez em 7 dias (DEC-285).
  IF EXISTS (SELECT 1 FROM ml.mensagens_pedidas p JOIN ml.contatos x ON x.id = p.contato_id
             WHERE p.marca = e.marca AND x.numero_hmac = k.numero_hmac AND p.modelo = v_modelo
               AND p.recebida_em > now() - interval '7 days' AND p.estado IN ('esperando', 'na_fila', 'enviada')) THEN RETURN 'repetida'; END IF;
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo) VALUES (e.marca, k.id, v_modelo)
  ON CONFLICT DO NOTHING RETURNING id INTO v_id;
  RETURN CASE WHEN v_id IS NULL THEN 'repetida' ELSE 'mensagem_guardada' END;
END
$fn$;
COMMENT ON FUNCTION ml.api_mensagem_pedida(ml.api_eventos) IS 'Workflow 93: o mensagem.pedido (DEC-274), com o <marca>.mensagem_pedido ligado: guarda o nome do modelo para quem já conversa com ela na marca, sem o "pare", sem a lista do Jean e sem repetir o modelo à mesma pessoa (o número na marca) em 7 dias (DEC-285); nunca cria contato nem leva texto do negócio.';
REVOKE ALL ON FUNCTION ml.api_mensagem_pedida(ml.api_eventos) FROM PUBLIC;

-- A do 089: primeiro, o pedido na fila cuja mensagem já saiu dela conta o que aconteceu (enviada, descartada com o
-- motivo, retida); depois, como antes, com o "nada na fila" pelo número dentro da marca (DEC-285).
CREATE OR REPLACE FUNCTION ml.mensagens_pedidas_a_enfileirar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; p ml.mensagens_pedidas; k ml.contatos; mi ml.missoes; v_txt text; v_motivo text; n integer := 0;
BEGIN
  -- O que aconteceu com a mensagem que foi à fila: saiu (enviada), foi tirada (descartada, com o motivo dela: o "pare",
  -- a iniciativa velha, a missão encerrada...) ou ficou retida; a que sumiu (o contato apagado) conta como descartada.
  UPDATE ml.mensagens_pedidas q SET
    estado = CASE WHEN f.id IS NULL THEN 'descartada' WHEN f.estado = 'enviada' THEN 'enviada' WHEN f.estado = 'retida' THEN 'retida' ELSE 'descartada' END,
    motivo = CASE WHEN f.id IS NULL THEN 'apagada' WHEN f.estado = 'enviada' THEN NULL ELSE COALESCE(f.motivo, 'sem_motivo') END,
    acabou_em = now()
  FROM ml.mensagens_pedidas q2 LEFT JOIN ml.mensagens f ON f.id = q2.mensagem_id
  WHERE q.id = q2.id AND q2.estado = 'na_fila' AND (f.id IS NULL OR f.estado <> 'na_fila');
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  FOR p IN SELECT * FROM ml.mensagens_pedidas WHERE estado = 'esperando' ORDER BY id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    SELECT * INTO k FROM ml.contatos WHERE id = p.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    v_txt := ml.texto_do_modelo(p.marca, p.modelo);
    v_motivo := CASE
      WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
        OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.estado = 'saiu')
        OR EXISTS (SELECT 1 FROM ml.nao_responder x WHERE x.numero_hmac = k.numero_hmac) THEN 'saiu'
      -- O desligado para (também o "parar tudo" e o "tudo" da empresa, que desligam os touch points dela).
      WHEN NOT ml.touch_point_ligado(p.marca || '.mensagem_pedido') OR NOT ml.touch_point_ligado(p.marca || '.conhecimento') THEN 'desligada'
      WHEN v_txt IS NULL THEN 'sem_texto'
      WHEN p.recebida_em < now() - interval '2 days' THEN 'prazo'
    END;
    IF v_motivo IS NOT NULL THEN
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = v_motivo, acabou_em = now() WHERE id = p.id;
      CONTINUE;
    END IF;
    -- Espera: o número fora do ar, a janela da missão e do contato, o contato ativo e livre, nada da pessoa na fila em
    -- nenhum contato dela na marca (nem os balões de um envio saindo, DEC-285). O que ela faz porque o negócio pediu é
    -- iniciativa dela (DEC-026).
    CONTINUE WHEN NOT g.numero_no_ar OR NOT k.ativo OR k.pausado_em IS NOT NULL OR mi.estado <> 'em_andamento'
      OR NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())
      OR ml.numero_tem_fila(k.id);
    UPDATE ml.mensagens_pedidas SET estado = 'na_fila', acabou_em = now(),
      mensagem_id = ml.enfileirar_resposta(k.id, v_txt, 'texto') WHERE id = p.id;
    PERFORM ml.marcar_iniciativa((SELECT x.mensagem_id FROM ml.mensagens_pedidas x WHERE x.id = p.id), 'pedida');
    n := n + 1;
  END LOOP;
  DELETE FROM ml.mensagens_pedidas WHERE recebida_em < now() - interval '30 days';
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.mensagens_pedidas_a_enfileirar() IS 'Workflow 93, a cada minuto: o pedido na fila conta o que aconteceu com a mensagem (enviada, descartada com o motivo, retida, DEC-285); a mensagem pedida (DEC-274) vai à fila na janela da missão e do contato, com o contato ativo e nada da pessoa na fila na marca (DEC-285); a de mais de 2 dias, a do touch point desligado, a sem o modelo e a de quem saiu param; o 22 manda com as conferências de sempre; a mensagem vai marcada como iniciativa (DEC-277).';
REVOKE ALL ON FUNCTION ml.mensagens_pedidas_a_enfileirar() FROM PUBLIC;
