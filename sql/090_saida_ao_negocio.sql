-- 090_saida_ao_negocio.sql. O que é: o caminho de volta da API dos negócios (DEC-279, trava 93). Quando a pessoa sai
-- (o "pare", que grava o bloqueio) ou o Jean manda esquecer (o comando 54), a Maria avisa o negócio de onde a pessoa
-- veio com um evento `pessoa.saiu`, para ele parar de contatá-la lá também. Quem usa: o gatilho da `ml.bloqueios`, a
-- `ml.esquecer` (o 54 e o 17) e o 94 ("API - Avisar a saída"), que entra no PR que liga cada negócio.
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE e DROP TRIGGER IF EXISTS.
--   - Só a marca de origem recebe: o contato daquela marca com o código do negócio (`ref_externa`), que é a única chave
--     que o negócio conhece. O contato da prospecção, sem código, não gera nada: o negócio não o conhece.
--   - Leva só o código do negócio e o HMAC do telefone, nunca o nome, o número nem o texto (trava 93).
--   - Nasce desligada: o touch point `<marca>.saida` continua "não construído", e com ele desligado nada entra na
--     fila. O PR que liga cada negócio (com o endereço do webhook dele e a chave da Maria para ele) traz o 94 e marca o
--     touch point como construído; o Jean liga pelo comando 81.
--   - Ligada, vale também com o "parar tudo" e com o "tudo" da empresa desligado: avisar que a pessoa saiu protege a
--     pessoa, como o `pessoa.esquecer` do negócio, que está sempre ligado.
--   - O `pessoa.esquecer` que vem do próprio negócio não volta a ele: a `ml.api_esquecer_pessoa` não passa pela
--     `ml.esquecer` nem grava o bloqueio.
--   - O reenvio é o da seção 8.6 do plano: espera dobrada (1, 2, 4, 8 minutos... até 24 horas), por até 7 dias. 2xx é
--     entregue; 400, 401, 403 e 409 são erro definitivo; o resto (sem rede, 404, 429, 5xx) reenvia. Entregue, com erro
--     ou desistido, o código e o HMAC saem na hora e fica só o id, por 30 dias.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.saidas_negocio (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  marca         text        NOT NULL REFERENCES ml.marcas,
  evento_id     uuid        NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  tipo          text        NOT NULL DEFAULT 'pessoa.saiu' CHECK (tipo = 'pessoa.saiu'),
  motivo        text        NOT NULL CHECK (motivo IN ('pare', 'esquecer')),
  ref_externa   text        CHECK (ref_externa ~ '^[A-Za-z0-9_.:-]{1,60}$'),
  telefone_hmac text        CHECK (telefone_hmac ~ '^[0-9a-f]{64}$'),
  ocorrido_em   timestamptz NOT NULL DEFAULT now(),
  estado        text        NOT NULL DEFAULT 'pendente' CHECK (estado IN ('pendente', 'entregue', 'erro', 'desistiu')),
  tentativas    integer     NOT NULL DEFAULT 0 CHECK (tentativas >= 0),
  proxima_em    timestamptz NOT NULL DEFAULT now(),
  ultimo_codigo integer     CHECK (ultimo_codigo BETWEEN 0 AND 999),
  terminada_em  timestamptz,
  UNIQUE (marca, ref_externa, motivo),
  -- Só a pendente guarda o código e o HMAC (trava 93).
  CHECK ((estado = 'pendente') = (ref_externa IS NOT NULL)),
  CHECK (estado = 'pendente' OR telefone_hmac IS NULL),
  CHECK ((estado = 'pendente') = (terminada_em IS NULL))
);
CREATE INDEX IF NOT EXISTS saidas_negocio_pendentes ON ml.saidas_negocio (marca, proxima_em) WHERE estado = 'pendente';
COMMENT ON TABLE  ml.saidas_negocio IS 'A fila do pessoa.saiu de volta ao negócio de origem (DEC-279, trava 93, seção 8.4 do plano): só o código do negócio e o HMAC, que saem quando termina; o id fica 30 dias.';
COMMENT ON COLUMN ml.saidas_negocio.marca IS 'O negócio de origem, a marca do contato.';
COMMENT ON COLUMN ml.saidas_negocio.evento_id IS 'O id do evento, o mesmo em todo reenvio: o negócio ignora o repetido.';
COMMENT ON COLUMN ml.saidas_negocio.tipo IS 'Sempre pessoa.saiu.';
COMMENT ON COLUMN ml.saidas_negocio.motivo IS 'pare (a pessoa pediu para sair) ou esquecer (o Jean mandou esquecer).';
COMMENT ON COLUMN ml.saidas_negocio.ref_externa IS 'O código da pessoa no negócio (o CLI-NNN da RXSync, o id do contato da AVX); só enquanto pendente.';
COMMENT ON COLUMN ml.saidas_negocio.telefone_hmac IS 'O HMAC do telefone, com a chave da Maria (trava 1); só enquanto pendente.';
COMMENT ON COLUMN ml.saidas_negocio.ocorrido_em IS 'Quando a pessoa saiu ou o Jean mandou esquecer.';
COMMENT ON COLUMN ml.saidas_negocio.estado IS 'pendente, entregue (2xx), erro (400, 401, 403 ou 409) ou desistiu (7 dias sem entregar).';
COMMENT ON COLUMN ml.saidas_negocio.tentativas IS 'Quantas vezes o 94 tentou.';
COMMENT ON COLUMN ml.saidas_negocio.proxima_em IS 'Quando pode tentar de novo (espera dobrada, até 24 horas).';
COMMENT ON COLUMN ml.saidas_negocio.ultimo_codigo IS 'O código HTTP da última tentativa (0: sem resposta).';
COMMENT ON COLUMN ml.saidas_negocio.terminada_em IS 'Quando terminou; a linha sai 30 dias depois.';
REVOKE ALL ON ml.saidas_negocio FROM PUBLIC;

-- A saída daquela marca está ligada? Ligada e construída; sem o "parar tudo" e sem o "tudo" da empresa (ver o cabeçalho).
CREATE OR REPLACE FUNCTION ml.saida_ligada(p_marca text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = p_marca || '.saida'), false);
$fn$;
COMMENT ON FUNCTION ml.saida_ligada(text) IS 'O touch point <marca>.saida ligado e construído (DEC-279): vale também com o "parar tudo", porque protege a pessoa.';
REVOKE ALL ON FUNCTION ml.saida_ligada(text) FROM PUBLIC;

-- A quem avisar: as marcas de origem do número, cada uma com o código do negócio, só com a saída daquela marca ligada.
CREATE OR REPLACE FUNCTION ml.alvos_da_saida(p_hmac text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(DISTINCT jsonb_build_object('marca', k.marca, 'ref_externa', k.ref_externa)), '[]')
  FROM ml.contatos k
  WHERE p_hmac IS NOT NULL AND k.numero_hmac = p_hmac AND k.ref_externa IS NOT NULL AND k.esquecido_em IS NULL
    AND ml.saida_ligada(k.marca);
$fn$;
COMMENT ON FUNCTION ml.alvos_da_saida(text) IS 'As marcas de origem do número com o código do negócio, só as que têm a saída ligada (DEC-279, trava 93).';
REVOKE ALL ON FUNCTION ml.alvos_da_saida(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.enfileirar_saida(p_alvos jsonb, p_hmac text, p_motivo text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  INSERT INTO ml.saidas_negocio (marca, motivo, ref_externa, telefone_hmac)
  SELECT a->>'marca', p_motivo, a->>'ref_externa', p_hmac FROM jsonb_array_elements(COALESCE(p_alvos, '[]')) a
  ON CONFLICT (marca, ref_externa, motivo) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.enfileirar_saida(jsonb, text, text) IS 'Põe o pessoa.saiu na fila, um por marca de origem; o repetido (mesma marca, código e motivo) não entra (DEC-279).';
REVOKE ALL ON FUNCTION ml.enfileirar_saida(jsonb, text, text) FROM PUBLIC;

-- O "pare": o bloqueio novo (a ml.registrar_saida grava uma vez só) avisa as marcas de origem.
CREATE OR REPLACE FUNCTION ml.saida_do_pare()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.enfileirar_saida(ml.alvos_da_saida(NEW.numero_hmac), NEW.numero_hmac, 'pare');
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.saida_do_pare() IS 'Gatilho da ml.bloqueios: o "pare" põe o pessoa.saiu na fila de cada marca de origem com a saída ligada (DEC-279).';
REVOKE ALL ON FUNCTION ml.saida_do_pare() FROM PUBLIC;
DROP TRIGGER IF EXISTS saida_do_pare ON ml.bloqueios;
CREATE TRIGGER saida_do_pare AFTER INSERT ON ml.bloqueios FOR EACH ROW EXECUTE FUNCTION ml.saida_do_pare();

-- A ml.esquecer do 043, com o pessoa.saiu: os alvos são lidos antes de apagar e só entram na fila se o "esquecer" deu
-- certo. A ml.api_esquecer_pessoa (o pedido do próprio negócio) chama a ml.esquecer_contato direto e não volta a ele.
CREATE OR REPLACE FUNCTION ml.esquecer(p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; res jsonb; v_hmac text; v_alvos jsonb;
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
  res := ml.esquecer_contato((r->>'contato_id')::bigint, (r->>'nao_responder')::boolean, (r->>'agradecer')::boolean, r->>'mensagem');
  IF COALESCE((res->>'ok')::boolean, false) THEN PERFORM ml.enfileirar_saida(v_alvos, v_hmac, 'esquecer'); END IF;
  RETURN res;
END
$fn$;
COMMENT ON FUNCTION ml.esquecer(jsonb) IS 'Workflow 54: o "esquecer" confirmado como os outros comandos (pelo "pode" do Jean ou pela aprovação dele a cada uso); confere de novo, com o final do número que precisa bater com o contato, e apaga (trava 43, DEC-142, DEC-170); avisa as marcas de origem com o pessoa.saiu (DEC-279).';
REVOKE ALL ON FUNCTION ml.esquecer(jsonb) FROM PUBLIC;

-- O envelope do pessoa.saiu (seção 8.3 do plano): o mesmo da entrada, sem o nome, o telefone, a empresa, a origem e o
-- consentimento. É o contrato que o webhook /webhook/maria/saida de cada negócio aceita.
CREATE OR REPLACE FUNCTION ml.envelope_da_saida(s ml.saidas_negocio)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'versao', 1,
    'evento_id', s.evento_id,
    'tipo', s.tipo,
    'ocorrido_em', to_char(s.ocorrido_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS"-03:00"'),
    'ref_externa', s.ref_externa,
    'pessoa', jsonb_build_object('telefone_hmac', s.telefone_hmac),
    'dados', jsonb_build_object('motivo', s.motivo));
$fn$;
COMMENT ON FUNCTION ml.envelope_da_saida(ml.saidas_negocio) IS 'O corpo do pessoa.saiu (DEC-279, trava 93): versao, evento_id, tipo, ocorrido_em, ref_externa, pessoa.telefone_hmac e dados.motivo; nada mais.';
REVOKE ALL ON FUNCTION ml.envelope_da_saida(ml.saidas_negocio) FROM PUBLIC;

-- O 94, de minuto em minuto, por marca: limpa o que terminou há 30 dias, desiste do que passou de 7 dias e devolve as
-- pendentes da vez, já com a próxima tentativa marcada (assim, uma rodada que cai no meio não manda duas vezes antes da
-- espera). Com a saída desligada, nada sai: as pendentes esperam e desistem em 7 dias.
CREATE OR REPLACE FUNCTION ml.saidas_a_enviar(p_marca text, p_limite integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb;
BEGIN
  DELETE FROM ml.saidas_negocio WHERE estado <> 'pendente' AND terminada_em < now() - interval '30 days';
  UPDATE ml.saidas_negocio SET estado = 'desistiu', ref_externa = NULL, telefone_hmac = NULL, terminada_em = now()
  WHERE estado = 'pendente' AND ocorrido_em < now() - interval '7 days';
  IF NOT ml.saida_ligada(p_marca) THEN RETURN '[]'; END IF;
  WITH vez AS (
    SELECT s.id FROM ml.saidas_negocio s
    WHERE s.marca = p_marca AND s.estado = 'pendente' AND s.proxima_em <= now()
    ORDER BY s.id LIMIT GREATEST(1, LEAST(COALESCE(p_limite, 20), 50)) FOR UPDATE SKIP LOCKED
  ), marcadas AS (
    UPDATE ml.saidas_negocio s SET tentativas = s.tentativas + 1,
      proxima_em = now() + LEAST(interval '1 minute' * power(2, LEAST(s.tentativas, 11)), interval '24 hours')
    FROM vez WHERE s.id = vez.id
    RETURNING s.id
  )
  -- O envelope não usa as colunas que a marcação mudou: a linha de antes serve.
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', x.id, 'corpo', ml.envelope_da_saida(x)) ORDER BY x.id), '[]') INTO v
  FROM ml.saidas_negocio x JOIN marcadas m ON m.id = x.id;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.saidas_a_enviar(text, integer) IS 'Workflow 94: as pendentes da marca na vez, com o envelope, e a próxima tentativa já marcada (1, 2, 4, 8 minutos... até 24 horas); limpa as terminadas de 30 dias e desiste das de 7 (DEC-279).';
REVOKE ALL ON FUNCTION ml.saidas_a_enviar(text, integer) FROM PUBLIC;

-- O 94, depois de cada envio: o código HTTP decide (seção 8.5 do plano). Devolve o estado: entregue, erro, desistiu ou
-- reenvia (fica pendente, na espera já marcada).
CREATE OR REPLACE FUNCTION ml.saida_resultado(p_id bigint, p_codigo integer)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.saidas_negocio; v_cod integer := CASE WHEN p_codigo BETWEEN 100 AND 999 THEN p_codigo ELSE 0 END; v_estado text;
BEGIN
  SELECT * INTO s FROM ml.saidas_negocio WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR s.estado <> 'pendente' THEN RETURN 'nada'; END IF;
  v_estado := CASE WHEN v_cod BETWEEN 200 AND 299 THEN 'entregue'
                   WHEN v_cod IN (400, 401, 403, 409) THEN 'erro'
                   WHEN s.ocorrido_em < now() - interval '7 days' THEN 'desistiu'
                   ELSE 'reenvia' END;
  IF v_estado = 'reenvia' THEN
    UPDATE ml.saidas_negocio SET ultimo_codigo = v_cod WHERE id = p_id;
  ELSE
    UPDATE ml.saidas_negocio SET estado = v_estado, ultimo_codigo = v_cod, ref_externa = NULL, telefone_hmac = NULL,
      terminada_em = now() WHERE id = p_id;
  END IF;
  RETURN v_estado;
END
$fn$;
COMMENT ON FUNCTION ml.saida_resultado(bigint, integer) IS 'Workflow 94: 2xx entregue; 400, 401, 403 e 409 erro definitivo; o resto reenvia, até 7 dias; o código e o HMAC saem quando termina (DEC-279, trava 93).';
REVOKE ALL ON FUNCTION ml.saida_resultado(bigint, integer) FROM PUBLIC;

-- O touch point continua "não construído" (o 074 o criou assim): só o PR que liga cada negócio o marca.
UPDATE ml.touch_points SET o_que = 'o "pessoa.saiu" de volta à RXSync (o "pare" e o "esquecer"; liga com o endereço e a chave, DEC-279)'
WHERE nome = 'rxsync.saida' AND NOT construido;
UPDATE ml.touch_points SET o_que = 'o "pessoa.saiu" de volta à AVX (o "pare" e o "esquecer"; liga com o endereço e a chave, DEC-279)'
WHERE nome = 'avx.saida' AND NOT construido;
