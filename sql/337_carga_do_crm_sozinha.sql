-- 337_carga_do_crm_sozinha.sql — A carga de quem já existia começa sozinha quando o Jean liga o CRM da RXSync (DEC-597, trava 171).
-- Quem usa: o 63 (ml.crm_a_enviar), o gatilho da ml.touch_points e o 01, que manda o aviso do fim pela fila do envio confirmado.
-- Pode rodar de novo: sim. Depende do 324, do 325 e do 336.
-- Apaga dado: não. Muda dado de produção: a descrição das duas chaves. Nenhuma mensagem a contato entra na fila nem sai por causa deste arquivo.
-- O que é: antes, depois de ligar o rxsync.crm e o rxsync.crm_procurados, o Jean ainda rodava a ml.crm_carga_comecar no terminal do banco. Agora ligar
--   a chave pede a carga daquela parte, e o 63 a começa na rodada seguinte. O ritmo e as travas são os de sempre: até 20 envios por minuto, um por
--   pessoa. Quando tudo daquela parte teve resposta, o Jean recebe um aviso com a quantidade, sem nome. Religar só leva o que faltou.
-- Funções recriadas a partir da última versão: crm_a_enviar (324), crm_carga_comecar (325), aviso_com_confirmacao (336).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.crm_cargas (
  quem         text        PRIMARY KEY CHECK (quem IN ('veio', 'procurada')),
  pedida_em    timestamptz NOT NULL DEFAULT now(),
  tentativas   integer     NOT NULL DEFAULT 0 CHECK (tentativas >= 0),
  proxima_em   timestamptz NOT NULL DEFAULT now(),
  comecou_em   timestamptz,
  terminou_em  timestamptz,
  avisada_em   timestamptz
);
COMMENT ON TABLE  ml.crm_cargas IS 'A carga do CRM da RXSync de cada grupo (DEC-597, trava 171): uma linha por chave, sem dado de pessoa.';
COMMENT ON COLUMN ml.crm_cargas.quem IS 'veio (o rxsync.crm) ou procurada (o rxsync.crm_procurados).';
COMMENT ON COLUMN ml.crm_cargas.pedida_em IS 'Quando a chave foi ligada pela última vez.';
COMMENT ON COLUMN ml.crm_cargas.tentativas IS 'Quantas vezes o começo falhou.';
COMMENT ON COLUMN ml.crm_cargas.proxima_em IS 'Quando tentar o começo de novo (1, 2, 4... até 60 minutos).';
COMMENT ON COLUMN ml.crm_cargas.comecou_em IS 'Quando todos entraram na fila do 63; vazio, ainda falta.';
COMMENT ON COLUMN ml.crm_cargas.terminou_em IS 'Quando tudo da carga teve resposta da RXSync.';
COMMENT ON COLUMN ml.crm_cargas.avisada_em IS 'Quando o fim entrou na fila do aviso ao Jean.';
REVOKE ALL ON ml.crm_cargas FROM PUBLIC;

-- ---------- 1. Ligar a chave pede a carga ----------
CREATE OR REPLACE FUNCTION ml.crm_pedir_carga(p_quem text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NOT ml.crm_ligado(p_quem) THEN RETURN false; END IF;
  INSERT INTO ml.crm_cargas (quem) VALUES (p_quem)
  ON CONFLICT (quem) DO UPDATE SET pedida_em = now(), tentativas = 0, proxima_em = now(), comecou_em = NULL, terminou_em = NULL;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pedir_carga(text) IS 'Pede a carga de um grupo ao 63, só com a chave dele ligada (DEC-597, trava 171). Pedir de novo só leva o que faltou.';
REVOKE ALL ON FUNCTION ml.crm_pedir_carga(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_pela_chave()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  BEGIN
    IF NEW.nome <> 'rxsync.crm_procurados' THEN PERFORM ml.crm_pedir_carga('veio'); END IF;
    PERFORM ml.crm_pedir_carga('procurada');
  EXCEPTION WHEN others THEN
    RAISE WARNING 'a carga do CRM da RXSync não foi pedida (%); a chave ficou ligada (DEC-597)', SQLSTATE;
  END;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pela_chave() IS 'Gatilho da ml.touch_points (DEC-597): a chave do CRM da RXSync que passa a valer pede a carga do grupo dela; nunca impede de ligar.';
REVOKE ALL ON FUNCTION ml.crm_pela_chave() FROM PUBLIC;
DROP TRIGGER IF EXISTS crm_pela_chave ON ml.touch_points;
CREATE TRIGGER crm_pela_chave AFTER UPDATE OF ligado ON ml.touch_points FOR EACH ROW
  WHEN (NEW.ligado AND NOT OLD.ligado AND NEW.nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm', 'rxsync.crm_procurados')) EXECUTE FUNCTION ml.crm_pela_chave();

-- ---------- 2. O começo, sem que uma pessoa pare as outras ----------
CREATE OR REPLACE FUNCTION ml.crm_carga_comecar(p_quem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c record; x record; v_estado text; v_pessoa bigint; n integer := 0; n_fatos integer := 0; n_falhas integer := 0; v_ja boolean; v_soma integer;
BEGIN
  IF p_quem IS NULL OR p_quem NOT IN ('veio', 'procurada') THEN RETURN '{"ok": false, "motivo": "quem_invalido"}'; END IF;
  IF NOT ml.crm_ligado(p_quem) THEN RETURN '{"ok": false, "motivo": "chave_desligada"}'; END IF;
  FOR c IN SELECT * FROM ml.crm_da_carga() d WHERE d.quem = p_quem ORDER BY d.contato_id LOOP
  -- O erro com uma pessoa não para as outras (DEC-597): ela conta em "falhas", e a rodada seguinte tenta de novo só o que faltou.
  BEGIN
    v_soma := 0;
    -- Sem conversa há 5 meses: a RXSync apaga no prazo de 6, e a carga não a leva de volta (como na conferência do dia, DEC-581).
    CONTINUE WHEN NOT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id WHERE k.numero_hmac = c.numero_hmac AND k.marca = 'rxsync'
      AND m.estado NOT IN ('na_fila', 'retida', 'descartada') AND COALESCE(m.enviada_em, m.criada_em) > now() - interval '5 months');
    -- Quem já estava lá: a fila só lembra 6 meses do que contou, e o mais antigo não vai outra vez.
    v_ja := EXISTS (SELECT 1 FROM ml.crm_pessoas q WHERE q.numero_hmac = c.numero_hmac AND q.lead IS NOT NULL);
    v_pessoa := ml.crm_pessoa(c.contato_id, true);
    CONTINUE WHEN v_pessoa IS NULL;
    FOR x IN SELECT * FROM ml.crm_fatos_da_carga(c.numero_hmac) f WHERE NOT v_ja OR f.em > now() - interval '5 months' LOOP
      IF ml.crm_anotar(x.contato_id, x.o_que, x.em, x.mensagem_id, CASE WHEN x.o_que = 'escreveu' THEN ml.crm_assunto(x.mensagem_id) END, NULL, NULL, '0', true) IS NOT NULL THEN v_soma := v_soma + 1; END IF;
    END LOOP;
    -- Como terminou, uma vez: o não, o "agora não" e o fim das tentativas.
    SELECT k.estado INTO v_estado FROM ml.contatos k WHERE k.id = c.contato_id;
    IF v_estado NOT IN ('sem_interesse', 'agora_nao') THEN
      v_estado := (SELECT 'fim_das_tentativas' FROM ml.relacoes r JOIN ml.contatos k ON k.id = r.contato_id WHERE k.numero_hmac = c.numero_hmac AND r.tipo = 'venda_rxsync' AND r.fim = 'sem_resposta' LIMIT 1);
    END IF;
    IF v_estado IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = v_pessoa AND f.o_que = v_estado) THEN
      PERFORM ml.crm_anotar(c.contato_id, v_estado, (SELECT max(COALESCE(m.enviada_em, m.criada_em)) FROM ml.mensagens m WHERE m.contato_id = c.contato_id), NULL, NULL, NULL, NULL, '0', true);
      v_soma := v_soma + 1;
    END IF;
    IF ml.crm_preco(c.numero_hmac)->>'valor' IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = v_pessoa AND f.tipo = 'crm.preco') THEN PERFORM ml.crm_anotar_preco(c.contato_id, true); END IF;
    n := n + 1; n_fatos := n_fatos + v_soma;
  EXCEPTION WHEN others THEN
    RAISE WARNING 'a carga de uma pessoa falhou: %', SQLSTATE;
    n_falhas := n_falhas + 1;
  END;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'quem', p_quem, 'pessoas', n, 'fatos', n_fatos) || CASE WHEN n_falhas > 0 THEN jsonb_build_object('falhas', n_falhas) ELSE '{}' END;
END
$fn$;
COMMENT ON FUNCTION ml.crm_carga_comecar(text) IS 'A carga dos contatos que já existem (DEC-581, DEC-597, trava 171), de quem veio ou de quem ela procurou: põe na fila, e o 63 manda pela API, até 20 por minuto. Só com a chave daquele grupo ligada; a ml.crm_cargas_da_rodada a chama sozinha. Pode rodar de novo: o que já foi contado não vai outra vez, e a pessoa com erro ou recusada volta.';
REVOKE ALL ON FUNCTION ml.crm_carga_comecar(text) FROM PUBLIC;

-- ---------- 3. Cada rodada do 63 ----------
CREATE OR REPLACE FUNCTION ml.crm_cargas_da_rodada()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.crm_cargas; r jsonb; n integer := 0;
BEGIN
  FOR c IN SELECT * FROM ml.crm_cargas WHERE terminou_em IS NULL ORDER BY quem DESC FOR UPDATE SKIP LOCKED LOOP
    -- Desligada no meio: espera. Religar pede de novo e só leva o que faltou.
    CONTINUE WHEN NOT ml.crm_ligado(c.quem) OR (c.comecou_em IS NULL AND c.proxima_em > now());
    IF c.comecou_em IS NULL THEN
      BEGIN r := ml.crm_carga_comecar(c.quem); EXCEPTION WHEN others THEN RAISE WARNING 'a carga do CRM da RXSync não começou: %', SQLSTATE; r := NULL; END;
      IF COALESCE((r->>'ok')::boolean, false) AND NOT r ? 'falhas' THEN
        UPDATE ml.crm_cargas SET comecou_em = now() WHERE quem = c.quem;
      ELSE
        UPDATE ml.crm_cargas SET tentativas = tentativas + 1, proxima_em = now() + LEAST(interval '1 minute' * power(2, LEAST(tentativas, 6)), interval '1 hour') WHERE quem = c.quem;
        -- A quinta falha, uns 15 minutos depois: o Jean sabe, uma vez só; as tentativas continuam.
        IF c.tentativas = 4 THEN PERFORM ml.por_na_fila('carga_do_crm', jsonb_build_object('quem', c.quem, 'parada', true)::text); END IF;
        CONTINUE;
      END IF;
    END IF;
    CONTINUE WHEN EXISTS (SELECT 1 FROM ml.crm_pessoas p WHERE p.quem = c.quem AND p.carga AND p.estado = 'a_registrar')
      OR EXISTS (SELECT 1 FROM ml.crm_fila f JOIN ml.crm_pessoas p ON p.id = f.pessoa_id WHERE p.quem = c.quem AND f.carga AND f.estado = 'pendente');
    n := n + 1;
    -- Religou e não faltava nada: não há o que contar de novo. Se o aviso não entrar na fila, a rodada seguinte tenta outra vez.
    IF (c.comecou_em IS NULL AND c.avisada_em IS NOT NULL)
       OR ml.por_na_fila('carga_do_crm', (SELECT jsonb_build_object('quem', c.quem, 'foram', count(*) FILTER (WHERE p.estado = 'registrada'),
            'recusadas', count(*) FILTER (WHERE p.estado = 'recusada'), 'erros', count(*) FILTER (WHERE p.estado = 'erro')) FROM ml.crm_pessoas p WHERE p.quem = c.quem)::text) THEN
      UPDATE ml.crm_cargas SET terminou_em = now(), avisada_em = COALESCE(avisada_em, now()) WHERE quem = c.quem;
    END IF;
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.crm_cargas_da_rodada() IS 'Workflow 63, pela ml.crm_a_enviar (DEC-597, trava 171): começa a carga pedida, tenta de novo a que falhou e, quando tudo teve resposta, avisa o Jean uma vez, só com quantidades. Nenhuma mensagem a contato nasce daqui.';
REVOKE ALL ON FUNCTION ml.crm_cargas_da_rodada() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_a_enviar(p_limite integer, p_jean text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_lim integer := GREATEST(1, LEAST(COALESCE(p_limite, 20), 50)); v jsonb := '[]'; x record; c jsonb; v_jean text := ml.normalizar_numero(p_jean);
BEGIN
  -- A limpeza: o terminado há 6 meses, o registro que ninguém respondeu em 7 dias e a pessoa que deixou de entrar no CRM.
  DELETE FROM ml.crm_fila WHERE estado <> 'pendente' AND terminada_em < now() - interval '6 months';
  DELETE FROM ml.crm_pessoas WHERE estado = 'a_sair' AND mudou_em < now() - interval '7 days';
  UPDATE ml.crm_fila SET estado = 'desistiu', corpo = NULL, terminada_em = now() WHERE estado = 'pendente' AND criado_em < now() - interval '7 days';
  UPDATE ml.crm_pessoas SET estado = 'erro', corpo = NULL, mudou_em = now() WHERE estado = 'a_registrar' AND mudou_em < now() - interval '7 days';
  PERFORM ml.crm_adiar();
  -- A carga de quem já existia começa quando a chave liga e termina com um aviso ao Jean (DEC-597). Um erro nela não segura o envio.
  BEGIN PERFORM ml.crm_cargas_da_rodada(); EXCEPTION WHEN others THEN RAISE WARNING 'a carga do CRM da RXSync falhou: %', SQLSTATE; END;
  -- O registro vem antes. O a_sair sai também com a chave desligada: é o que apaga a pessoa lá.
  FOR x IN SELECT p.* FROM ml.crm_pessoas p
           WHERE p.estado IN ('a_registrar', 'a_sair') AND p.proxima_em <= now() AND (p.estado = 'a_sair' OR ml.crm_ligado(p.quem))
             -- A segunda pessoa da mesma clínica espera a primeira ter o código, para irem juntas (DEC-570).
             AND (p.corpo IS NOT NULL OR NOT EXISTS (SELECT 1 FROM ml.contatos_da_clinica(p.contato_id) c JOIN ml.contatos y ON y.id = c.contato_id
                    JOIN ml.crm_pessoas q ON q.numero_hmac = y.numero_hmac WHERE c.certeza = 'sim' AND q.id < p.id AND q.estado = 'a_registrar'))
           ORDER BY p.estado = 'a_sair' DESC, p.carga, p.id LIMIT v_lim FOR UPDATE SKIP LOCKED LOOP
    -- O número do Jean, com ou sem o 9, nunca vai (o banco não o conhece: vem do n8n). Sem ele para comparar, nenhum registro novo sai.
    CONTINUE WHEN x.estado = 'a_registrar' AND v_jean IS NULL;
    -- Ficou de fora entre a fila e o envio (entrou na lista do não, virou teste nosso), ou é o Jean testando: não vai.
    IF x.estado = 'a_registrar' AND (ml.crm_quem(x.contato_id) IS NULL
         OR (SELECT left(k.numero, 4) || right(k.numero, 8) FROM ml.contatos k WHERE k.id = x.contato_id) = left(v_jean, 4) || right(v_jean, 8)) THEN DELETE FROM ml.crm_pessoas WHERE id = x.id; CONTINUE; END IF;
    c := COALESCE(x.corpo, ml.crm_corpo_do_registro(x.id));
    CONTINUE WHEN c IS NULL;
    -- A tentativa de antes que pode ter chegado lá (sem resposta, ou com um erro que não diz que nada foi gravado) vale 0 até o fim: um 503 depois
    -- dela não a apaga, e o "pare" vai buscar o código (a ml.crm_apagar).
    UPDATE ml.crm_pessoas SET corpo = c, tentativas = tentativas + 1, ultimo_codigo = CASE WHEN tentativas > 0 AND COALESCE(ultimo_codigo, 0) NOT IN (401, 429, 503) THEN 0 END, proxima_em = now() + LEAST(interval '1 minute' * power(2, LEAST(tentativas, 6)), interval '1 hour') WHERE id = x.id;
    v := v || jsonb_build_object('id', 'p' || x.id, 'corpo', c);
  END LOOP;
  -- Um fato por pessoa em cada rodada, o mais antigo: a ordem nunca troca.
  FOR x IN SELECT f.*, p.quem FROM ml.crm_pessoas p CROSS JOIN LATERAL (SELECT y.* FROM ml.crm_fila y WHERE y.pessoa_id = p.id AND y.estado = 'pendente' ORDER BY y.id LIMIT 1) f
           WHERE p.estado = 'registrada' AND f.proxima_em <= now() AND ml.crm_ligado(p.quem) ORDER BY f.carga, f.id LIMIT GREATEST(v_lim - jsonb_array_length(v), 0) LOOP
    -- Outra rodada pode ter pegado a mesma linha.
    CONTINUE WHEN NOT EXISTS (SELECT 1 FROM ml.crm_fila y WHERE y.id = x.id AND y.estado = 'pendente' AND y.proxima_em <= now() FOR UPDATE SKIP LOCKED);
    c := CASE WHEN x.corpo IS NOT NULL THEN x.corpo WHEN ml.crm_quem((SELECT p.contato_id FROM ml.crm_pessoas p WHERE p.id = x.pessoa_id)) IS NOT NULL THEN ml.crm_corpo(x.id) END;
    IF c IS NULL THEN UPDATE ml.crm_fila SET estado = 'dispensado', terminada_em = now() WHERE id = x.id; CONTINUE; END IF;
    UPDATE ml.crm_fila SET corpo = c, tentativas = tentativas + 1, proxima_em = now() + LEAST(interval '1 minute' * power(2, LEAST(tentativas, 6)), interval '1 hour') WHERE id = x.id;
    v := v || jsonb_build_object('id', 'f' || x.id, 'corpo', c);
  END LOOP;
  RETURN jsonb_build_object('envios', v, 'alerta', CASE WHEN jsonb_array_length(v) = 0 THEN ml.crm_alerta() END);
END
$fn$;
COMMENT ON FUNCTION ml.crm_a_enviar(integer, text) IS 'Workflow 63 (DEC-580, DEC-597, trava 171): os registros e os fatos da vez, um por pessoa, em ordem, com o corpo pronto e a próxima tentativa já marcada (1, 2, 4... até 60 minutos); limpa o que venceu e cuida da carga. Com as chaves desligadas, só sai o que apaga alguém lá.';
REVOKE ALL ON FUNCTION ml.crm_a_enviar(integer, text) FROM PUBLIC;

-- ---------- 4. O aviso do fim, pela fila do envio confirmado ----------
CREATE OR REPLACE FUNCTION ml.aviso_com_confirmacao(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT COALESCE(p_evento, '') IN ('lembrete', 'freio', 'frente_voltou', 'frente_nao_voltou', 'pergunta_crm', 'reuniao_vencida', 'correcao_vencida', 'arquivos_recebidos', 'carga_do_crm') $fn$;
COMMENT ON FUNCTION ml.aviso_com_confirmacao(text) IS 'O aviso que não é alarme, mas sai uma vez só e por isso vai pela fila do envio confirmado (DEC-582, DEC-596, DEC-597, trava 167).';

-- ---------- 5. O que o Jean lê ao ligar, e a chave que já estivesse ligada ----------
UPDATE ml.touch_points SET o_que = 'contar à Central da RXSync cada pessoa que veio até nós, começando por quem já existe, e seguir o que o Jean marcar lá (DEC-580, DEC-597)' WHERE nome = 'rxsync.crm';
UPDATE ml.touch_points SET o_que = 'o mesmo com quem ela procurou, começando por quem já existe; só com o rxsync.crm ligado e a Política nova da RXSync no ar (DEC-580, DEC-597)' WHERE nome = 'rxsync.crm_procurados';
SELECT ml.crm_pedir_carga(q) FROM unnest(ARRAY['veio', 'procurada']) q WHERE NOT EXISTS (SELECT 1 FROM ml.crm_cargas c WHERE c.quem = q);
