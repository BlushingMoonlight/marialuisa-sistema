-- 309_prova_do_estado.sql — Uma prova por dia do caminho até o estado da clínica na RXSync (DEC-562; travas 125 e 132; seção 3.22 de
-- docs/fluxo/negocios.md): a mesma pergunta do 97, com um código que não é de ninguém, esperando o "desconhecido" (404). Assim a chave,
-- o endereço ou o lado da RXSync com defeito aparecem antes do primeiro caso de verdade.
-- Quem usa: o 97 (a ml.rxsync_a_consultar e a ml.rxsync_resposta).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não; a prova grava só a linha dela (ml.estado_workflows, 97, prova_do_estado).
-- O que é: a prova que a pergunta do 97 e a chave de leitura funcionam. Não cria evento, contato, caso nem mensagem, e não chama a IA. Só com o rxsync.estado ligado. A primeira sai na primeira rodada
--   do 97 depois da publicação.
-- Funções recriadas a partir da última versão: rxsync_a_consultar e rxsync_resposta (279).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.prova_do_estado_a_pedir()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_em timestamptz; v_pedir boolean;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.estado') THEN RETURN '[]'; END IF;
  SELECT e.valor::jsonb INTO v FROM ml.estado_workflows e WHERE e.workflow = 97 AND e.chave = 'prova_do_estado' FOR UPDATE;
  v_em := (v->>'em')::timestamptz;
  v_pedir := CASE v->>'estado'
    -- A que espera a resposta pergunta de novo a cada rodada, como as outras; a que ficou para trás (o touch point desligado no
    -- meio, o n8n parado) recomeça.
    WHEN 'esperando' THEN v_em <= now() - interval '1 hour'
    -- A que deu certo: a próxima é a partir das 9h do dia seguinte.
    WHEN 'boa' THEN now() >= (((v_em AT TIME ZONE 'America/Sao_Paulo')::date + 1) + time '09:00') AT TIME ZONE 'America/Sao_Paulo'
    -- A que falhou: de novo em 6 horas, o intervalo do aviso da falha que continua (DEC-162), até dar certo.
    WHEN 'ruim' THEN v_em <= now() - interval '6 hours'
    ELSE true END;
  IF v_pedir THEN
    v := jsonb_strip_nulls(jsonb_build_object('estado', 'esperando', 'em', now(), 'ruim_desde', v->'ruim_desde', 'ruins', v->'ruins'));
    INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em) VALUES (97, 'prova_do_estado', v::text, now())
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em;
  ELSIF v->>'estado' <> 'esperando' THEN
    RETURN '[]';
  END IF;
  -- O código não pode ser de ninguém: os da RXSync são CLI-, CHAT- e os números do mini teste e do pedido.
  RETURN '[{"id": "prova", "corpo": {"tipo": "lead", "ref": "prova-do-caminho"}}]';
EXCEPTION WHEN others THEN
  -- Um erro na prova nunca segura as perguntas de verdade.
  RAISE WARNING 'a prova do estado não saiu: %', SQLSTATE;
  RETURN '[]';
END
$fn$;
COMMENT ON FUNCTION ml.prova_do_estado_a_pedir() IS 'A pergunta da prova diária do caminho até o estado na RXSync, quando é a hora dela; vazia com o rxsync.estado desligado (DEC-562, trava 132).';
REVOKE ALL ON FUNCTION ml.prova_do_estado_a_pedir() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.prova_do_estado_resultado(p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_boa boolean;
BEGIN
  SELECT e.valor::jsonb INTO v FROM ml.estado_workflows e WHERE e.workflow = 97 AND e.chave = 'prova_do_estado' FOR UPDATE;
  IF v->>'estado' IS DISTINCT FROM 'esperando' THEN RETURN 'ignorado'; END IF;
  -- O 404 tem de ser o da RXSync: o do n8n, com o workflow de lá fora do ar, é outro.
  v_boa := COALESCE(p_codigo = 404 AND p_corpo->>'erro' = 'desconhecido', false);
  -- O que é passageiro tenta no minuto seguinte, até os 15 minutos, como nas outras perguntas. Depois de uma prova que falhou, não:
  -- as rodadas que só esperam terminam bem, o 01 as contaria como sucesso e fecharia a falha sem nada ter voltado (trava 125).
  IF NOT v_boa AND (COALESCE(p_codigo, 0) = 0 OR p_codigo = 429 OR (p_codigo >= 500 AND p_codigo <> 503))
     AND (v->>'em')::timestamptz > now() - interval '15 minutes' AND v->>'ruim_desde' IS NULL THEN RETURN 'tentar_de_novo'; END IF;
  IF v_boa THEN
    -- A falha que só as provas ruins abriram fecha pela regra de sempre (o 01, de hora em hora, trava 125). A que também veio de uma
    -- pergunta de verdade segue a conta dela.
    UPDATE ml.falhas f SET sucessos_seguidos = GREATEST(f.sucessos_seguidos, 3)
    WHERE f.resolvida_em IS NULL AND f.workflow_nome LIKE '97 - %' AND f.no = 'Conferir a decisão'
      AND f.primeira_em >= (v->>'ruim_desde')::timestamptz AND f.vezes <= (v->>'ruins')::integer;
    v := jsonb_build_object('estado', 'boa', 'em', now(), 'codigo', p_codigo);
  ELSE
    v := jsonb_build_object('estado', 'ruim', 'em', now(), 'codigo', COALESCE(p_codigo, 0),
      'ruim_desde', COALESCE((v->>'ruim_desde')::timestamptz, now()), 'ruins', COALESCE((v->>'ruins')::integer, 0) + 1);
  END IF;
  UPDATE ml.estado_workflows SET valor = v::text, atualizado_em = now() WHERE workflow = 97 AND chave = 'prova_do_estado';
  RETURN CASE WHEN v_boa THEN 'prova_boa' ELSE 'prova_falhou' END;
EXCEPTION WHEN others THEN
  -- Nem as respostas de verdade, que são gravadas na mesma consulta.
  RAISE WARNING 'a prova do estado não foi gravada: %', SQLSTATE;
  RETURN 'ignorado';
END
$fn$;
COMMENT ON FUNCTION ml.prova_do_estado_resultado(integer, jsonb) IS 'O resultado da prova diária: prova_boa (o 404 "desconhecido" da RXSync), tentar_de_novo (o passageiro, até 15 minutos) ou prova_falhou, que para o 97 com erro uma vez; guarda só o código HTTP (DEC-562, travas 125 e 132).';
REVOKE ALL ON FUNCTION ml.prova_do_estado_resultado(integer, jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.rxsync_a_consultar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v2 jsonb;
BEGIN
  PERFORM ml.pedir_situacoes();
  -- Os três casos da DEC-439 e da DEC-441 primeiro, pela porta deles; a resposta serve às duas.
  v := ml.estados_a_consultar();
  IF NOT ml.touch_point_ligado('rxsync.estado') THEN RETURN v; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', 's' || x.contato_id, 'corpo', jsonb_build_object(
           'tipo', CASE WHEN x.ref LIKE 'CLI-%' THEN 'clinica' ELSE 'lead' END, 'ref', x.ref)) ORDER BY x.contato_id), '[]'::jsonb) INTO v2
  FROM (SELECT DISTINCT ON (q.ref) q.* FROM (
          SELECT s.contato_id, s.pedida_em, ml.codigo_na_rxsync(s.contato_id) AS ref FROM ml.situacoes_rxsync s
          WHERE s.consultada_em IS NULL AND s.pedida_em > now() - interval '15 minutes'
            AND NOT EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = s.contato_id AND r.estado_rxsync = 'esperando' AND r.estado IN ('esperando', 'ativa'))
          ORDER BY s.pedida_em, s.contato_id LIMIT 20) q
        WHERE q.ref IS NOT NULL AND NOT v @> jsonb_build_array(jsonb_build_object('corpo', jsonb_build_object('ref', q.ref)))
        ORDER BY q.ref, q.pedida_em LIMIT 10) x;
  -- E a prova do caminho, uma vez por dia (DEC-562).
  RETURN v || v2 || ml.prova_do_estado_a_pedir();
END
$fn$;

CREATE OR REPLACE FUNCTION ml.rxsync_resposta(p_id text, p_ref text, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text; x record;
BEGIN
  -- A prova do caminho (DEC-562) não é de contato nenhum: só guarda se deu certo.
  IF p_id = 'prova' THEN RETURN ml.prova_do_estado_resultado(p_codigo, p_corpo); END IF;
  IF COALESCE(p_id, '') !~ '^s?[0-9]{1,18}$' THEN RETURN 'ignorado'; END IF;
  IF p_id LIKE 's%' THEN
    v := ml.guardar_situacao(substr(p_id, 2)::bigint, p_ref, p_codigo, p_corpo);
  ELSE
    v := ml.estado_rxsync_resultado(p_id::bigint, p_codigo, p_corpo);
  END IF;
  -- A mesma resposta serve aos outros contatos com o mesmo código, também os já respondidos: a nova vale mais.
  FOR x IN SELECT s.contato_id FROM ml.situacoes_rxsync s WHERE ml.codigo_na_rxsync(s.contato_id) = p_ref AND (p_id <> 's' || s.contato_id) ORDER BY 1 LOOP
    PERFORM ml.guardar_situacao(x.contato_id, p_ref, p_codigo, p_corpo);
  END LOOP;
  RETURN v;
END
$fn$;
