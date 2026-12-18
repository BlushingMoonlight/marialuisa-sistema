-- 240_nome_para_fora_so_maria.sql — Para fora, só "Maria": as aberturas do bora trabalhar perdem o "Luísa" (DEC-484;
-- DEC-314 e DEC-347; trava 144; seção 3.2 do docs/fluxo/empresa.md).
-- O que é: as aberturas dos roteiros da RXSync (a A e a B, na ml.roteiros) saíam com "Sou a Maria Luísa" e "Maria Luísa
--   aqui". Pela DEC-314, o nome para fora é um só, a Maria; o "Maria Luísa" é o nome interno. Este arquivo:
--   1. troca só o nome ("Maria Luísa" por "Maria") nas aberturas que já estão no banco: os roteiros, as aberturas da
--      cerca, a escolha da Analista em cada frente e as primeiras mensagens que ainda estão na fila. O resto do texto
--      testado fica igual, e o roteiro guarda o mesmo número (a abertura continua testada, trava 126);
--   2. o gatilho ml.roteiro_nome_para_fora faz o mesmo em todo roteiro novo ou mudado, para o nome nunca voltar;
--   3. a ml.guardar_roteiro compara as aberturas já com o nome certo (o roteiro igual não vira versão nova);
--   4. a ml.abertura_vale passa a recusar a abertura com "Maria Luísa" (motivo abertura_nome), a última conferência
--      antes de qualquer abertura sair (a cerca, a Diretora, a Analista e o lote do dia).
-- Quem usa: o 10 (a ml.guardar_roteiro), o 74 (a cerca), o 76, o 78 e o 83 (pela ml.abertura_vale).
-- Pode rodar de novo: sim. CREATE OR REPLACE, DROP TRIGGER IF EXISTS e UPDATE só onde o nome ainda está. Apaga dado: não;
--   altera só o nome dentro dos textos das aberturas (o ok do Jean em 18/12/2026).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- O nome para fora ----------
-- Só o nome dela: "Maria Luísa", "Maria Luisa" ou "Maria Luiza", com qualquer espaço no meio, vira "Maria".
CREATE OR REPLACE FUNCTION ml.so_maria(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_texto IS NULL THEN NULL
              ELSE regexp_replace(p_texto, '\mMaria\s+Lu[ií][sz]a\M', 'Maria', 'g') END;
$fn$;
COMMENT ON FUNCTION ml.so_maria(text) IS 'Para fora, um nome só (DEC-314, DEC-484): troca "Maria Luísa" por "Maria" no texto de uma abertura e não muda mais nada.';
REVOKE ALL ON FUNCTION ml.so_maria(text) FROM PUBLIC;

-- ---------- 1. As aberturas que já estão no banco ----------
UPDATE ml.roteiros SET abertura_a = ml.so_maria(abertura_a), abertura_b = ml.so_maria(abertura_b)
WHERE abertura_a ~ '\mMaria\s+Lu[ií][sz]a\M' OR abertura_b ~ '\mMaria\s+Lu[ií][sz]a\M';

UPDATE ml.cerca SET aberturas = ml.so_maria(aberturas::text)::jsonb
WHERE aberturas::text ~ '\mMaria\s+Lu[ií][sz]a\M';

UPDATE ml.frentes SET abertura_escolhida = ml.so_maria(abertura_escolhida)
WHERE abertura_escolhida ~ '\mMaria\s+Lu[ií][sz]a\M';

-- As primeiras mensagens que ainda não saíram (na fila ou retidas), só as de um lote de abertura.
UPDATE ml.mensagens m SET texto = ml.so_maria(m.texto)
FROM ml.lotes l
WHERE l.id = m.lote_id AND l.tipo = 'primeiro' AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'retida')
  AND m.texto ~ '\mMaria\s+Lu[ií][sz]a\M';

-- ---------- 2. O roteiro novo ou mudado já entra com o nome certo ----------
CREATE OR REPLACE FUNCTION ml.roteiro_nome_para_fora()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  NEW.abertura_a := ml.so_maria(NEW.abertura_a);
  NEW.abertura_b := ml.so_maria(NEW.abertura_b);
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.roteiro_nome_para_fora() IS 'Gatilho da ml.roteiros: as aberturas A e B entram com o nome para fora, só "Maria" (DEC-484, trava 144).';
REVOKE ALL ON FUNCTION ml.roteiro_nome_para_fora() FROM PUBLIC;
DROP TRIGGER IF EXISTS roteiro_nome_para_fora ON ml.roteiros;
CREATE TRIGGER roteiro_nome_para_fora BEFORE INSERT OR UPDATE OF abertura_a, abertura_b ON ml.roteiros
  FOR EACH ROW EXECUTE FUNCTION ml.roteiro_nome_para_fora();

-- ---------- 3. A abertura aprovada (DEC-214), agora sem o nome interno ----------
-- De 1 a 3 linhas, até 300 letras, uma pergunta só, sem emoji, sem link, sem citar a IA nem o Jean, e sem o "Maria Luísa".
CREATE OR REPLACE FUNCTION ml.abertura_vale(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := btrim(COALESCE(p_texto, ''));
BEGIN
  IF t = '' OR length(t) > 300 THEN RETURN 'abertura_tamanho'; END IF;
  IF array_length(regexp_split_to_array(t, E'\n'), 1) > 3 THEN RETURN 'abertura_linhas'; END IF;
  IF length(t) - length(replace(t, '?', '')) <> 1 THEN RETURN 'abertura_pergunta'; END IF;
  -- Os emojis da trava 6 e os símbolos que o WhatsApp mostra como emoji (setas, relógio, estrela, marca registrada).
  IF t ~ '[\U0001F000-\U0001FAFF\u2190-\u21FF\u2300-\u23FF\u2460-\u27BF\u2900-\u297F\u2B00-\u2BFF\u3030\u303D\u3297\u3299\uFE0F\u200D\u00A9\u00AE\u2122]' THEN
    RETURN 'abertura_emoji';
  END IF;
  IF t ~* '(https?://|www\.)' THEN RETURN 'abertura_link'; END IF;
  -- "IA" só em maiúsculas (ou "I.A."): "eu ia perguntar" não é a IA.
  IF t ~ '(\mIA\M|\mI\.A\.?)' OR t ~* '(intelig[eê]ncia artificial|\mrob[oô]|assistente virtual|\mjean\M)' THEN RETURN 'abertura_cita_ia'; END IF;
  -- Para fora, um nome só: a Maria (DEC-314, DEC-484, trava 144).
  IF t ~* '\mMaria\s+Lu[ií][sz]a\M' THEN RETURN 'abertura_nome'; END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.abertura_vale(text) IS 'A abertura que a cerca aceita (DEC-214, DEC-484): 1 a 3 linhas, até 300 letras, uma pergunta, sem emoji, link, IA nem o Jean, e só com o nome "Maria" (nunca "Maria Luísa"); devolve o motivo da recusa ou nada.';
REVOKE ALL ON FUNCTION ml.abertura_vale(text) FROM PUBLIC;

-- ---------- 4. O roteiro igual continua a mesma versão ----------
-- A ml.guardar_roteiro do 011, que compara as aberturas já com o nome para fora: o roteiro que só difere no "Luísa"
-- não vira uma versão nova (a abertura testada continua a mesma, trava 126). O resto fica igual.
CREATE OR REPLACE FUNCTION ml.guardar_roteiro(p_missao bigint, p_roteiro jsonb, p_abertura_a text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_neg  text;
  v_nic  text := left(btrim(p_roteiro->>'nicho'), 120);
  v_ult  ml.roteiros;
  v_b    text := ml.so_maria(NULLIF(left(btrim(COALESCE(p_roteiro->>'abertura_b', '')), 4000), ''));
  v_a    text := ml.so_maria(p_abertura_a);
  v_obj  text := NULLIF(left(btrim(COALESCE(p_roteiro->>'objecoes', '')), 8000), '');
  v_qc   text := NULLIF(left(btrim(COALESCE(p_roteiro->>'quando_chamar', '')), 2000), '');
  v_id   bigint;
BEGIN
  SELECT negocio INTO v_neg FROM ml.missoes WHERE id = p_missao;
  SELECT * INTO v_ult FROM ml.roteiros WHERE negocio = v_neg AND nicho = v_nic ORDER BY versao DESC LIMIT 1;
  IF FOUND AND v_ult.abertura_a = v_a AND v_ult.abertura_b IS NOT DISTINCT FROM v_b
     AND v_ult.objecoes IS NOT DISTINCT FROM v_obj AND v_ult.quando_chamar IS NOT DISTINCT FROM v_qc THEN
    RETURN v_ult.id;
  END IF;
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, motivo)
  VALUES (v_neg, v_nic, COALESCE(v_ult.versao, 0) + 1, left(v_a, 4000), v_b, v_obj, v_qc,
          NULLIF(left(btrim(COALESCE(p_roteiro->>'pesquisa', '')), 20000), ''),
          NULLIF(left(btrim(COALESCE(p_roteiro->>'motivo', '')), 2000), ''))
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.guardar_roteiro(bigint, jsonb, text) IS 'Workflow 10: guarda o roteiro do nicho que o Jean aprovou; mudou, vira a versão seguinte (DEC-105, trava 37); as aberturas só com o nome "Maria", antes de comparar com a versão anterior (DEC-484).';
