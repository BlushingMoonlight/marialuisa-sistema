-- 342_a_maria_usa_o_crm.sql — A Maria usa de verdade o CRM da RXSync: o que ela faz aparece lá em menos de 1 minuto (DEC-602, trava 171).
-- Quem usa: os gatilhos de ml.mensagens, ml.contatos, ml.relacoes, ml.retomadas, ml.escaladas e ml.pessoas, o 63 (ml.crm_da_rodada), o 90 e o 22.
-- Pode rodar de novo: sim. Depende do 302, do 324, do 325 e do 337.
-- Apaga dado: não. Nenhuma mensagem entra na fila de envio, sai, é antecipada ou remarcada por causa deste arquivo: ele só conta o que já
--   aconteceu e, na hora de mandar, segura mais do que antes. Muda dado: a venda da RXSync que estava no fim dos retornos reabre para ela fechar.
-- O que é:
--   1. Sem nada marcado, a pessoa é dela, sem ação. O "é do Jean" vai só com um motivo, e a volta dele também é contada.
--   2. Os fatos que faltavam: o preço ou o link mostrado, o retorno marcado ou mudado, o interesse, a reunião, a perda anotada na relação, e o nome
--      ou a clínica descobertos depois. Só códigos e datas; o nome, só no registro.
--   3. O que é novo no contrato só vai depois de a RXSync mostrar, no retrato, que já o conhece. O campo que ela recusar deixa de ir por um dia,
--      e o fato vai sem ele.
--   4. A rodada leve do 63, de 20 em 20 segundos: sem nada na vez, duas consultas pequenas e fim. A limpeza segue de minuto em minuto.
--   5. O que a RXSync manda vale na chegada, e a mensagem por iniciativa dela é conferida de novo na hora de sair.
--   6. O fim dos retornos da venda da RXSync é dela: fecha como perdido, sem resposta, sem aviso ao Jean (seção 8).
-- Funções recriadas a partir da última versão: fim_dos_retornos (202), crm_anotar, crm_pela_mensagem, crm_pelo_estado,
--   crm_pela_escalada, crm_pelo_fim, crm_proxima, crm_corpo, crm_guardar_retrato, crm_resultado e crm_resultados (324), crm_a_enviar (337), api_receber_evento_da_marca (325), reservar_envio (302).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. As colunas ----------
ALTER TABLE ml.crm_pessoas ADD COLUMN IF NOT EXISTS quadro text CHECK (length(quadro) <= 40);
ALTER TABLE ml.crm_pessoas ADD COLUMN IF NOT EXISTS coluna text CHECK (length(coluna) <= 40);
ALTER TABLE ml.crm_pessoas ADD COLUMN IF NOT EXISTS precisa_jean text CHECK (length(precisa_jean) <= 40);
ALTER TABLE ml.crm_pessoas ADD COLUMN IF NOT EXISTS resolvida_em timestamptz;
ALTER TABLE ml.crm_pessoas ADD COLUMN IF NOT EXISTS virou_em timestamptz;
COMMENT ON COLUMN ml.crm_pessoas.quadro IS 'Retrato: em que quadro a RXSync a mostra, leads ou clientes (DEC-602).';
COMMENT ON COLUMN ml.crm_pessoas.coluna IS 'Retrato: a coluna do quadro, em código, também a que o Jean escolheu à mão (DEC-602).';
COMMENT ON COLUMN ml.crm_pessoas.precisa_jean IS 'Retrato: por que ela precisa do Jean, em código; vazio quando não precisa (DEC-602).';
COMMENT ON COLUMN ml.crm_pessoas.resolvida_em IS 'Quando o Jean devolveu a pessoa a ela pela Central: o que ela tinha passado antes disso não volta a marcar (DEC-602).';
COMMENT ON COLUMN ml.crm_pessoas.virou_em IS 'Quando o retrato passou a dizer que começou o teste ou que é cliente, ou o Jean mudou a data para a frente: a mensagem de venda escrita antes não sai (DEC-602).';
ALTER TABLE ml.crm_estado ADD COLUMN IF NOT EXISTS contrato_novo boolean NOT NULL DEFAULT false;
ALTER TABLE ml.crm_estado ADD COLUMN IF NOT EXISTS recusados text[] NOT NULL DEFAULT '{}';
ALTER TABLE ml.crm_estado ADD COLUMN IF NOT EXISTS recusado_em timestamptz;
ALTER TABLE ml.crm_estado ADD COLUMN IF NOT EXISTS limpeza_em timestamptz;
ALTER TABLE ml.crm_estado ADD COLUMN IF NOT EXISTS minuto_em timestamptz;
ALTER TABLE ml.crm_estado ADD COLUMN IF NOT EXISTS minuto_n integer NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.crm_estado.contrato_novo IS 'A RXSync já conhece os campos do quadro: liga sozinho, no primeiro retrato que traz um deles (DEC-602).';
COMMENT ON COLUMN ml.crm_estado.recusados IS 'Os campos e os fatos novos que a RXSync recusou: deixam de ir por um dia (DEC-602).';
COMMENT ON COLUMN ml.crm_estado.recusado_em IS 'Quando foi a última recusa.';
COMMENT ON COLUMN ml.crm_estado.limpeza_em IS 'A última rodada inteira do 63, com a limpeza, a ação vencida, a carga e o alerta.';
ALTER TABLE ml.crm_estado ADD COLUMN IF NOT EXISTS mostrado_em timestamptz;
COMMENT ON COLUMN ml.crm_estado.mostrado_em IS 'Quando ela contou, uma vez, quem já tinha recebido o preço ou o link antes disto (DEC-602).';
COMMENT ON COLUMN ml.crm_estado.minuto_em IS 'O começo do minuto da conta de envios.';
COMMENT ON COLUMN ml.crm_estado.minuto_n IS 'Quantos envios já foram neste minuto: até 60, a metade do limite da RXSync.';
ALTER TABLE ml.crm_fila ADD COLUMN IF NOT EXISTS repetida smallint NOT NULL DEFAULT 0 CHECK (repetida BETWEEN 0 AND 3);
COMMENT ON COLUMN ml.crm_fila.repetida IS 'Quantas vezes seguidas o "de quem é" já foi dito de novo depois de um 409: para na terceira (DEC-602).';
ALTER TABLE ml.crm_fila DROP CONSTRAINT IF EXISTS crm_fila_o_que_check;
ALTER TABLE ml.crm_fila ADD CONSTRAINT crm_fila_o_que_check CHECK (o_que IN ('escreveu', 'passou_ao_jean', 'fim_das_tentativas', 'respondeu', 'so_robo', 'sem_interesse', 'agora_nao',
  'resolvido', 'retorno_marcado', 'interesse', 'reuniao'));

-- ---------- 2. O que a RXSync já aceita ----------
CREATE OR REPLACE FUNCTION ml.crm_aceita(p_campo text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT COALESCE((SELECT e.contrato_novo AND NOT p_campo = ANY (e.recusados) FROM ml.crm_estado e WHERE e.id), false) $fn$;
COMMENT ON FUNCTION ml.crm_aceita(text) IS 'Se este campo ou fato novo já pode ir à RXSync (DEC-602, trava 171): ela mostrou no retrato que conhece o quadro e não o recusou. Antes disso, o envio é o de sempre.';
REVOKE ALL ON FUNCTION ml.crm_aceita(text) FROM PUBLIC;

-- Por que ela precisa do Jean, da mesma lista da ml.escaladas. O que ele já devolveu pela Central não conta de novo.
CREATE OR REPLACE FUNCTION ml.crm_precisa_jean(p_pessoa bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p ml.crm_pessoas; v text;
BEGIN
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = p_pessoa;
  SELECT e.tipo INTO v FROM ml.escaladas e JOIN ml.contatos k ON k.id = e.contato_id
  WHERE k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync' AND k.ativo AND e.estado = 'esperando' ORDER BY e.id DESC LIMIT 1;
  IF v IS NULL THEN
    SELECT CASE WHEN bool_or(k.estado = 'quer_fechar') THEN 'quer_fechar'
                WHEN bool_or(k.estado = 'precisa_do_jean') THEN COALESCE((SELECT e.tipo FROM ml.escaladas e JOIN ml.contatos x ON x.id = e.contato_id
                       WHERE x.numero_hmac = p.numero_hmac AND x.marca = 'rxsync' ORDER BY e.id DESC LIMIT 1), 'excecao')
                WHEN bool_or(k.pausado_em IS NOT NULL) THEN 'outro' END INTO v
    FROM ml.contatos k WHERE k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync' AND k.ativo;
  END IF;
  -- A escalada fechou sem mensagem e o estado do contato ficou: não espera mais o Jean, a menos que ela tenha passado de novo depois.
  IF v IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync' AND k.ativo AND (k.estado = 'quer_fechar' OR k.pausado_em IS NOT NULL))
     AND EXISTS (SELECT 1 FROM (SELECT e.estado, e.fechada_em FROM ml.escaladas e JOIN ml.contatos k ON k.id = e.contato_id WHERE k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync' ORDER BY e.estado = 'esperando' DESC, e.id DESC LIMIT 1) u
                 WHERE u.estado = 'fechada' AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = p.id AND f.o_que = 'passou_ao_jean' AND f.criado_em > u.fechada_em)) THEN v := NULL; END IF;
  IF v IS NOT NULL AND p.resolvida_em IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = p.id AND f.o_que = 'passou_ao_jean' AND f.criado_em >= p.resolvida_em) THEN RETURN NULL; END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.crm_precisa_jean(bigint) IS 'Por que esta pessoa precisa do Jean agora, em código (DEC-602): a escalada que espera, o "quer fechar", ou a conversa pausada; vazio quando é dela. O fim dos retornos não é do Jean: quem fecha é ela. Só lê, e não solta nada: a pausa e a escalada daqui continuam valendo.';
REVOKE ALL ON FUNCTION ml.crm_precisa_jean(bigint) FROM PUBLIC;

-- O que ela mostrou na mensagem, com os balões que já saíram: só o código.
CREATE OR REPLACE FUNCTION ml.crm_mostrou(p_mensagem bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (SELECT jsonb_agg(c.x ORDER BY c.x DESC) FROM (SELECT 'preco' AS x WHERE t.texto ~ 'R\$ ?[0-9]' UNION ALL SELECT 'link' WHERE t.texto ~* '/contratar\M') c)
  FROM (SELECT string_agg(m.texto, ' ') AS texto FROM ml.mensagens m WHERE m.id = p_mensagem OR (m.parte_de = p_mensagem AND m.estado = 'enviada')) t;
$fn$;
COMMENT ON FUNCTION ml.crm_mostrou(bigint) IS 'Se a mensagem dela, com os balões que já saíram, levou o preço ou o link do teste (DEC-602): lê o texto aqui e devolve só os códigos; vazio quando nenhum.';
REVOKE ALL ON FUNCTION ml.crm_mostrou(bigint) FROM PUBLIC;

-- ---------- 3. O que entra na fila ----------
CREATE OR REPLACE FUNCTION ml.crm_anotar(p_contato bigint, p_o_que text, p_quando timestamptz, p_mensagem bigint DEFAULT NULL, p_assunto text DEFAULT NULL,
  p_tentativa integer DEFAULT NULL, p_max integer DEFAULT NULL, p_espera interval DEFAULT '0', p_carga boolean DEFAULT false)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_pessoa bigint; v_id bigint;
BEGIN
  IF NOT ml.crm_ligado('veio') THEN RETURN NULL; END IF;
  BEGIN
    -- O fato novo do contrato (DEC-602) só vai com a RXSync já o conhecendo e de quem já está lá: ele nunca registra ninguém.
    IF p_o_que IN ('resolvido', 'retorno_marcado', 'interesse', 'reuniao') AND (NOT ml.crm_aceita('o_que.' || p_o_que)
       OR NOT EXISTS (SELECT 1 FROM ml.crm_pessoas p JOIN ml.contatos k ON k.numero_hmac = p.numero_hmac WHERE k.id = p_contato AND p.lead IS NOT NULL AND p.estado IN ('registrada', 'a_registrar'))) THEN RETURN NULL; END IF;
    v_pessoa := ml.crm_pessoa(p_contato, p_carga);
    IF v_pessoa IS NULL THEN RETURN NULL; END IF;
    -- As mensagens seguidas da pessoa, antes de o primeiro "respondeu" sair, são um fato só.
    IF p_o_que = 'respondeu' AND NOT p_carga AND EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = v_pessoa AND f.o_que = 'respondeu' AND f.estado = 'pendente' AND f.corpo IS NULL
         AND f.id = (SELECT max(y.id) FROM ml.crm_fila y WHERE y.pessoa_id = v_pessoa)) THEN RETURN NULL; END IF;
    -- A volta nunca some dentro do "passou ao Jean" que ainda não saiu: ele vai marcar, e é ela que tira a marca.
    -- O último fato que ainda não saiu já vai levar a data e a volta de agora; o não contado pelo contato e pela relação é um só.
    IF p_mensagem IS NULL AND NOT p_carga THEN
      UPDATE ml.crm_fila f SET criado_em = now() WHERE f.pessoa_id = v_pessoa AND f.estado = 'pendente' AND f.corpo IS NULL AND f.tipo = 'crm.atividade'
        AND (f.o_que = p_o_que OR p_o_que = 'retorno_marcado' OR (p_o_que = 'resolvido' AND f.o_que <> 'passou_ao_jean')) AND f.id = (SELECT max(y.id) FROM ml.crm_fila y WHERE y.pessoa_id = v_pessoa AND y.tipo = 'crm.atividade');
      IF FOUND THEN RETURN NULL; END IF;
    END IF;
    -- E o fato novo já leva a volta e a data que ainda não saíram: elas não ocupam a vez dele.
    IF p_espera <= '0' AND p_o_que NOT IN ('resolvido', 'retorno_marcado') THEN
      DELETE FROM ml.crm_fila f WHERE f.pessoa_id = v_pessoa AND f.estado = 'pendente' AND f.corpo IS NULL AND f.tentativas = 0 AND f.o_que IN ('resolvido', 'retorno_marcado');
    END IF;
    INSERT INTO ml.crm_fila (pessoa_id, tipo, o_que, assunto, mensagem_id, tentativa, tentativas_max, ocorrido_em, proxima_em, carga)
    VALUES (v_pessoa, 'crm.atividade', p_o_que, p_assunto, p_mensagem, CASE WHEN p_tentativa > 0 THEN LEAST(p_tentativa, 20) END, CASE WHEN p_max > 0 THEN LEAST(p_max, 20) END, LEAST(COALESCE(p_quando, now()), now()), now() + p_espera, p_carga)
    ON CONFLICT (mensagem_id) WHERE mensagem_id IS NOT NULL DO NOTHING RETURNING id INTO v_id;
  EXCEPTION WHEN others THEN
    RAISE WARNING 'a fila do CRM da RXSync falhou (%); o resto ficou (DEC-580)', SQLSTATE;
    RETURN NULL;
  END;
  RETURN v_id;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_soltar_a_resposta(p_contato bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.crm_fila f SET proxima_em = now() FROM ml.crm_pessoas p, ml.contatos k
  WHERE k.id = p_contato AND p.numero_hmac = k.numero_hmac AND f.pessoa_id = p.id AND f.estado = 'pendente' AND f.o_que = 'respondeu' AND f.tentativas = 0 AND f.proxima_em > now();
EXCEPTION WHEN others THEN RAISE WARNING 'a resposta não foi solta para o CRM da RXSync (%) (DEC-602)', SQLSTATE;
END
$fn$;
COMMENT ON FUNCTION ml.crm_soltar_a_resposta(bigint) IS 'O "respondeu" deixa de esperar os 5 minutos quando já se sabe se foi um robô (DEC-602): só a fila do CRM, nunca a das mensagens.';
REVOKE ALL ON FUNCTION ml.crm_soltar_a_resposta(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_pela_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_n integer; v_max integer; v_assunto text;
BEGIN
  IF NEW.contato_id IS NULL OR NOT ml.crm_ligado('veio') THEN RETURN NULL; END IF;
  IF NEW.direcao = 'entrada' AND TG_OP = 'INSERT' THEN
    -- Espera até 5 minutos, para o 21 ver se quem respondeu foi um robô; sai antes, quando ela responde ou a marca chega (abaixo).
    PERFORM ml.crm_anotar(NEW.contato_id, 'respondeu', NEW.criada_em, NEW.id, NULL, NULL, NULL, interval '5 minutes');
  ELSIF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada')
        AND NEW.parte_de IS NULL AND NEW.tipo <> 'confirmacao_saida' THEN
    IF ml.responde_a_quem_escreveu(NEW.id) THEN PERFORM ml.crm_soltar_a_resposta(NEW.contato_id); END IF;
    BEGIN
      v_assunto := ml.crm_assunto(NEW.id); v_n := ml.crm_tentativa(NEW.id);
      IF v_n IS NOT NULL THEN
        v_max := GREATEST(v_n, CASE WHEN NEW.iniciativa = 'retomada' THEN 3
          ELSE 1 + COALESCE((SELECT ml.retornos_maximos(r.id) FROM ml.relacoes r WHERE r.contato_id = NEW.contato_id ORDER BY r.id DESC LIMIT 1), 0) END);
      END IF;
    EXCEPTION WHEN others THEN
      RAISE WARNING 'o assunto para o CRM da RXSync falhou (%) (DEC-580)', SQLSTATE; v_assunto := 'outro';
    END;
    PERFORM ml.crm_anotar(NEW.contato_id, 'escreveu', COALESCE(NEW.enviada_em, now()), NEW.id, v_assunto, v_n, v_max);
  ELSIF NEW.direcao = 'entrada' AND TG_OP = 'UPDATE' AND NEW.automatica IS NOT NULL AND OLD.automatica IS NULL THEN
    PERFORM ml.crm_soltar_a_resposta(NEW.contato_id);
  ELSIF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND TG_OP = 'UPDATE' AND OLD.estado IS DISTINCT FROM 'enviada' AND NEW.parte_de IS NOT NULL
        AND (NEW.texto ~ 'R\$ ?[0-9]' OR NEW.texto ~* '/contratar\M')
        AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.mensagem_id = NEW.parte_de AND f.estado = 'pendente' AND f.corpo IS NULL) THEN
    -- O preço ou o link num balão que saiu depois de o fato da primeira parte já ter ido.
    PERFORM ml.crm_anotar(NEW.contato_id, 'escreveu', COALESCE(NEW.enviada_em, now()), NEW.id, CASE WHEN NEW.texto ~* '/contratar\M' THEN 'link' ELSE 'preco' END);
  END IF;
  RETURN NULL;
END
$fn$;
DROP TRIGGER IF EXISTS zz_crm_pela_mensagem ON ml.mensagens;
CREATE TRIGGER zz_crm_pela_mensagem AFTER INSERT OR UPDATE OF estado, automatica ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION ml.crm_pela_mensagem();

CREATE OR REPLACE FUNCTION ml.crm_pelo_estado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.estado IS DISTINCT FROM OLD.estado AND NEW.estado IN ('sem_interesse', 'agora_nao', 'precisa_do_jean', 'quer_fechar') THEN
    IF NEW.estado IN ('precisa_do_jean', 'quer_fechar') THEN PERFORM ml.crm_soltar_a_resposta(NEW.id); END IF;
    PERFORM ml.crm_anotar(NEW.id, CASE WHEN NEW.estado IN ('precisa_do_jean', 'quer_fechar') THEN 'passou_ao_jean' ELSE NEW.estado END, now());
  END IF;
  -- A volta: não espera mais o Jean, ou a pausa saiu. Na hora de mandar, a ml.crm_corpo confere se voltou mesmo (DEC-602).
  IF (OLD.estado IN ('precisa_do_jean', 'quer_fechar') AND NEW.estado NOT IN ('precisa_do_jean', 'quer_fechar')) OR (OLD.pausado_em IS NOT NULL AND NEW.pausado_em IS NULL) THEN
    PERFORM ml.crm_anotar(NEW.id, 'resolvido', now());
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pelo_estado() IS 'Gatilho da ml.contatos (DEC-580, DEC-602): o não, o "agora não", o que ela passou ao Jean e a volta dele vão ao CRM da RXSync.';
DROP TRIGGER IF EXISTS zz_crm_pelo_estado ON ml.contatos;
CREATE TRIGGER zz_crm_pelo_estado AFTER UPDATE OF estado, pausado_em ON ml.contatos FOR EACH ROW EXECUTE FUNCTION ml.crm_pelo_estado();

CREATE OR REPLACE FUNCTION ml.crm_pela_escalada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_OP = 'INSERT' THEN
    -- O "respondeu" que esperava não prende a escalada atrás dele; o robô continua conferido ao montar o corpo.
    PERFORM ml.crm_soltar_a_resposta(NEW.contato_id);
    PERFORM ml.crm_anotar(NEW.contato_id, 'passou_ao_jean', NEW.criada_em);
  ELSIF OLD.estado = 'esperando' AND NEW.estado <> 'esperando' THEN PERFORM ml.crm_anotar(NEW.contato_id, 'resolvido', now()); END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pela_escalada() IS 'Gatilho da ml.escaladas (DEC-580, DEC-602): a conversa que espera o Jean, e a que deixou de esperar, vão ao CRM da RXSync.';
DROP TRIGGER IF EXISTS zz_crm_pela_escalada ON ml.escaladas;
CREATE TRIGGER zz_crm_pela_escalada AFTER INSERT OR UPDATE OF estado ON ml.escaladas FOR EACH ROW EXECUTE FUNCTION ml.crm_pela_escalada();

CREATE OR REPLACE FUNCTION ml.crm_pelo_fim()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c_dia constant text := 'America/Sao_Paulo';
BEGIN
  IF NEW.contato_id IS NULL OR NEW.tipo <> 'venda_rxsync' THEN RETURN NULL; END IF;
  IF NEW.fim = 'sem_resposta' AND NEW.fim IS DISTINCT FROM OLD.fim THEN
    PERFORM ml.crm_anotar(NEW.contato_id, 'fim_das_tentativas', now());
  ELSIF NEW.etapa IS DISTINCT FROM OLD.etapa THEN
    -- A etapa da relação (DEC-602): a perda anotada aqui, o interesse, uma vez, e a reunião marcada.
    IF NEW.etapa = 'perdido' THEN PERFORM ml.crm_anotar(NEW.contato_id, CASE WHEN NEW.motivo_perda = 'sem_resposta' THEN 'fim_das_tentativas' ELSE 'sem_interesse' END, now());
    ELSIF NEW.etapa = 'reuniao_marcada' THEN PERFORM ml.crm_anotar(NEW.contato_id, 'reuniao', now());
    ELSIF NEW.etapa IN ('interessado', 'lead') AND OLD.etapa IN ('contatado', 'conversando', 'agora_nao', 'perdido') THEN PERFORM ml.crm_anotar(NEW.contato_id, 'interesse', now());
    END IF;
  END IF;
  -- O dia do retorno mudou, ou ele parou.
  IF (OLD.retorno_em AT TIME ZONE c_dia)::date IS DISTINCT FROM (NEW.retorno_em AT TIME ZONE c_dia)::date OR OLD.retornos_parados IS DISTINCT FROM NEW.retornos_parados THEN
    PERFORM ml.crm_anotar(NEW.contato_id, 'retorno_marcado', now());
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pelo_fim() IS 'Gatilho da ml.relacoes (DEC-580, DEC-602): o fim dos retornos, a perda, o interesse, a reunião e o dia do retorno que mudou vão ao CRM da RXSync.';
DROP TRIGGER IF EXISTS zz_crm_pelo_fim ON ml.relacoes;
CREATE TRIGGER zz_crm_pelo_fim AFTER UPDATE OF fim, etapa, retorno_em, retornos_parados ON ml.relacoes FOR EACH ROW EXECUTE FUNCTION ml.crm_pelo_fim();

CREATE OR REPLACE FUNCTION ml.crm_pela_retomada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.crm_anotar(NEW.contato_id, 'retorno_marcado', now());
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pela_retomada() IS 'Gatilho da ml.retomadas (DEC-602): a vez marcada, mudada ou parada vai ao CRM da RXSync, só de quem já está lá.';
REVOKE ALL ON FUNCTION ml.crm_pela_retomada() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_pela_retomada ON ml.retomadas;
CREATE TRIGGER zz_crm_pela_retomada AFTER UPDATE OF proximo_em, estado ON ml.retomadas FOR EACH ROW
  WHEN (NEW.marca = 'rxsync' AND NEW.contato_id IS NOT NULL AND (NEW.estado IS DISTINCT FROM OLD.estado OR NEW.proximo_em IS DISTINCT FROM OLD.proximo_em)) EXECUTE FUNCTION ml.crm_pela_retomada();
DROP TRIGGER IF EXISTS zz_crm_pela_retomada_nova ON ml.retomadas;
CREATE TRIGGER zz_crm_pela_retomada_nova AFTER INSERT ON ml.retomadas FOR EACH ROW
  WHEN (NEW.marca = 'rxsync' AND NEW.contato_id IS NOT NULL AND NEW.proximo_em IS NOT NULL) EXECUTE FUNCTION ml.crm_pela_retomada();

-- O nome ou a clínica que ela descobriu depois: o registro vai de novo, inteiro, e a RXSync só preenche o que estava vazio lá.
CREATE OR REPLACE FUNCTION ml.crm_registrar_de_novo(p_hmac text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.crm_pessoas SET estado = 'a_registrar', evento_id = gen_random_uuid(), tentativas = 0, ultimo_codigo = NULL, proxima_em = now(), mudou_em = now()
  WHERE numero_hmac = p_hmac AND estado = 'registrada' AND lead IS NOT NULL AND ml.crm_ligado(quem);
EXCEPTION WHEN others THEN RAISE WARNING 'o nome novo não foi à fila do CRM da RXSync (%) (DEC-602)', SQLSTATE;
END
$fn$;
COMMENT ON FUNCTION ml.crm_registrar_de_novo(text) IS 'Manda de novo o registro (crm.contato) de quem já está na RXSync, quando ela descobre o nome ou a clínica (DEC-602).';
REVOKE ALL ON FUNCTION ml.crm_registrar_de_novo(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_pelo_nome()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_TABLE_NAME = 'contatos' AND TG_OP = 'INSERT' THEN
    -- Chegou de novo, agora com o nome (o formulário do site depois do WhatsApp): só se o de antes não tinha.
    UPDATE ml.crm_pessoas p SET contato_id = NEW.id WHERE p.numero_hmac = NEW.numero_hmac AND p.estado = 'registrada' AND ml.crm_quem(NEW.id) IS NOT NULL
      AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = p.contato_id AND btrim(k.nome) = '');
    IF FOUND THEN PERFORM ml.crm_registrar_de_novo(NEW.numero_hmac); END IF;
  ELSIF TG_TABLE_NAME = 'contatos' THEN PERFORM ml.crm_registrar_de_novo(NEW.numero_hmac);
  ELSE PERFORM ml.crm_registrar_de_novo(h) FROM (SELECT DISTINCT k.numero_hmac AS h FROM ml.contatos k WHERE k.pessoa_id = NEW.id AND k.marca = 'rxsync') x; END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN RAISE WARNING 'o nome novo não foi à fila do CRM da RXSync (%) (DEC-602)', SQLSTATE; RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pelo_nome() IS 'Gatilho da ml.contatos e da ml.pessoas (DEC-602): o nome que estava vazio, ou a empresa que ela descobriu, leva o registro de novo à RXSync.';
REVOKE ALL ON FUNCTION ml.crm_pelo_nome() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_pelo_nome ON ml.contatos;
CREATE TRIGGER zz_crm_pelo_nome AFTER UPDATE OF nome ON ml.contatos FOR EACH ROW
  WHEN (NEW.marca = 'rxsync' AND COALESCE(btrim(OLD.nome), '') = '' AND COALESCE(btrim(NEW.nome), '') <> '' AND NEW.esquecido_em IS NULL AND NEW.apagado_em IS NULL) EXECUTE FUNCTION ml.crm_pelo_nome();
DROP TRIGGER IF EXISTS zz_crm_pelo_nome_novo ON ml.contatos;
CREATE TRIGGER zz_crm_pelo_nome_novo AFTER INSERT ON ml.contatos FOR EACH ROW
  WHEN (NEW.marca = 'rxsync' AND COALESCE(btrim(NEW.nome), '') <> '' AND NEW.esquecido_em IS NULL) EXECUTE FUNCTION ml.crm_pelo_nome();
DROP TRIGGER IF EXISTS zz_crm_pela_empresa ON ml.pessoas;
CREATE TRIGGER zz_crm_pela_empresa AFTER UPDATE OF empresa_id ON ml.pessoas FOR EACH ROW
  WHEN (OLD.empresa_id IS NULL AND NEW.empresa_id IS NOT NULL) EXECUTE FUNCTION ml.crm_pelo_nome();

-- ---------- 4. O que cada evento leva ----------
CREATE OR REPLACE FUNCTION ml.crm_proxima(p_pessoa bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p ml.crm_pessoas; r ml.relacoes; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; v_em timestamptz; v_gat text; v_jean text := ml.crm_precisa_jean(p_pessoa);
BEGIN
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = p_pessoa;
  IF v_jean IS NOT NULL THEN RETURN jsonb_build_object('acao', 'responder', 'dono', 'jean', 'em', v_hoje); END IF;
  SELECT x.* INTO r FROM ml.relacoes x JOIN ml.contatos k ON k.id = x.contato_id WHERE k.numero_hmac = p.numero_hmac AND x.tipo = 'venda_rxsync' ORDER BY x.id DESC LIMIT 1;
  SELECT t.proximo_em, t.gatilho INTO v_em, v_gat FROM ml.retomadas t JOIN ml.contatos k ON k.id = t.contato_id
  WHERE k.numero_hmac = p.numero_hmac AND t.marca = 'rxsync' AND t.estado IN ('esperando', 'ativa') AND t.proximo_em IS NOT NULL ORDER BY t.id DESC LIMIT 1;
  IF r.aberta AND NOT r.retornos_parados AND r.retorno_em IS NOT NULL AND r.retornos_feitos < ml.retornos_maximos(r.id) AND (v_em IS NULL OR r.retorno_em < v_em) THEN
    RETURN jsonb_build_object('acao', CASE WHEN r.etapa = 'agora_nao' OR r.volta_em IS NOT NULL THEN 'voltar_a_falar' ELSE 'retorno' END, 'dono', 'maria',
                              'em', GREATEST((r.retorno_em AT TIME ZONE 'America/Sao_Paulo')::date, v_hoje));
  END IF;
  IF v_em IS NOT NULL THEN
    RETURN jsonb_build_object('acao', CASE WHEN v_gat = 'onboarding.parado' THEN 'ajudar_a_configurar' ELSE 'retorno' END, 'dono', 'maria', 'em', GREATEST((v_em AT TIME ZONE 'America/Sao_Paulo')::date, v_hoje));
  END IF;
  -- Quem ela procurou e ainda não respondeu: nenhuma outra mensagem vai, só o dia de encerrar.
  IF r.aberta AND r.etapa = 'contatado' AND r.retorno_em IS NOT NULL THEN
    RETURN jsonb_build_object('acao', 'outra', 'dono', 'maria', 'em', GREATEST((r.retorno_em AT TIME ZONE 'America/Sao_Paulo')::date, v_hoje));
  END IF;
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_corpo(p_fila bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE f ml.crm_fila; p ml.crm_pessoas; v_env jsonb; v_o_que text; v_prox jsonb; v_feita bigint; v_motivo text; v_ultimo boolean; v_dele boolean; v_jean text; v_mostrou jsonb; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  SELECT * INTO f FROM ml.crm_fila WHERE id = p_fila;
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = f.pessoa_id;
  v_env := jsonb_build_object('versao', 1, 'tipo', f.tipo, 'evento_id', f.evento_id, 'ocorrido_em', ml.crm_hora(f.ocorrido_em), 'lead', p.lead);
  IF f.tipo = 'crm.preco' THEN RETURN v_env || jsonb_build_object('dados', ml.crm_preco(p.numero_hmac)); END IF;
  IF f.tipo = 'crm.adiada' THEN
    -- A ação já mudou: não há mais o que adiar.
    IF p.acao_id IS DISTINCT FROM f.acao_id THEN RETURN NULL; END IF;
    RETURN v_env || jsonb_build_object('dados', jsonb_build_object('acao_id', f.acao_id, 'motivo', f.motivo));
  END IF;
  v_o_que := f.o_que;
  IF v_o_que = 'respondeu' AND ml.crm_so_robo(f.mensagem_id) THEN v_o_que := 'so_robo'; END IF;
  v_ultimo := NOT EXISTS (SELECT 1 FROM ml.crm_fila y WHERE y.pessoa_id = p.id AND y.id > f.id AND y.tipo = 'crm.atividade'
    -- A resposta que ainda espera para ver se foi um robô não atrasa o que já se sabe (DEC-602).
    AND NOT (y.tentativas = 0 AND y.estado = 'pendente' AND y.proxima_em > now()));
  -- O que o Jean pegou para si, na Central: nada daqui muda. O fim dos retornos nunca foi escolha dele.
  v_dele := COALESCE(p.dono = 'jean' AND (p.acao_id IS NULL OR p.acao_id IS DISTINCT FROM p.passada_acao_id) AND p.precisa_jean IS DISTINCT FROM 'retornos_acabaram', false);
  -- O que só diz como ficou (a volta e o dia do retorno) não vai sozinho: com um fato depois dele, é esse que leva; no que é do Jean, nada há a dizer.
  IF v_o_que IN ('resolvido', 'retorno_marcado') AND (NOT v_ultimo OR v_dele OR p.versao IS NULL) THEN RETURN NULL; END IF;
  -- A próxima ação vai só no último fato, e nunca toma do Jean o que ele pegou para si.
  IF v_ultimo AND v_o_que NOT IN ('sem_interesse', 'fim_das_tentativas') AND p.versao IS NOT NULL AND (p.dono IS DISTINCT FROM 'jean' OR p.acao_id = p.passada_acao_id) THEN
    v_prox := ml.crm_proxima(p.id);
    IF v_o_que = 'passou_ao_jean' AND v_prox->>'dono' IS DISTINCT FROM 'jean' THEN v_prox := jsonb_build_object('acao', 'responder', 'dono', 'jean', 'em', v_hoje); END IF;
    -- Sem nada marcado, a pessoa é dela, sem ação (DEC-602): nenhuma ação do Jean é inventada, nem na carga.
  END IF;
  -- A ação dela que já venceu e que esta mensagem fez, uma vez só.
  IF v_o_que = 'escreveu' AND NOT f.carga AND p.dono = 'maria' AND p.acao_em <= v_hoje AND NOT EXISTS (SELECT 1 FROM ml.crm_fila y WHERE y.pessoa_id = p.id AND y.tipo = 'crm.atividade' AND y.acao_id = p.acao_id) THEN
    v_feita := p.acao_id;
    UPDATE ml.crm_fila SET acao_id = v_feita WHERE id = f.id;
  END IF;
  -- A mesma ação que já está lá não ganha outro número; o "agora não" leva sempre, porque sem ela a RXSync tira a que havia.
  IF v_feita IS NULL AND v_o_que <> 'agora_nao' AND v_prox->>'acao' = p.acao AND v_prox->>'dono' = p.dono AND v_prox->>'em' = p.acao_em::text THEN v_prox := NULL; END IF;
  -- O "precisa de você" (DEC-602): o motivo, ou "nao" quando o que ela tinha passado voltou a ser dela.
  -- O não e o fim das tentativas já tiram tudo lá.
  IF NOT v_dele AND v_o_que NOT IN ('sem_interesse', 'fim_das_tentativas') AND ml.crm_aceita('dados.precisa_jean') AND (v_ultimo OR v_o_que = 'passou_ao_jean') THEN
    v_jean := ml.crm_precisa_jean(p.id);
    IF v_jean IS NULL AND v_ultimo AND v_o_que = 'passou_ao_jean' THEN
      v_jean := COALESCE((SELECT e.tipo FROM ml.escaladas e JOIN ml.contatos k ON k.id = e.contato_id WHERE k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync' ORDER BY e.id DESC LIMIT 1), 'excecao');
    END IF;
    IF v_jean IS NULL AND v_ultimo AND (p.dono = 'jean' OR p.precisa_jean NOT IN ('so_jean', 'eu_quis') OR (f.carga AND v_o_que <> 'agora_nao')) THEN v_jean := 'nao'; END IF;
  END IF;
  IF v_o_que = 'escreveu' AND f.mensagem_id IS NOT NULL AND ml.crm_aceita('dados.mostrou') THEN v_mostrou := ml.crm_mostrou(f.mensagem_id); END IF;
  -- O retorno que parou sem outro no lugar: a ação dele sai de lá. Nada mudou lá: não há o que contar.
  -- A volta e o dia podem ter virado um fato só, na fila: vale o que mudou de verdade. Ainda espera o Jean: nenhum dos dois é verdade.
  IF v_o_que IN ('resolvido', 'retorno_marcado') THEN
    IF v_jean IS NULL AND ml.crm_precisa_jean(p.id) IS NOT NULL OR v_jean <> 'nao' THEN RETURN NULL; END IF;
    IF v_jean = 'nao' THEN v_o_que := 'resolvido';
    ELSIF v_prox IS NOT NULL THEN v_o_que := 'retorno_marcado';
    ELSIF p.dono = 'maria' AND p.acao IN ('retorno', 'voltar_a_falar') AND ml.crm_proxima(p.id) IS NULL THEN v_o_que := 'retorno_marcado'; v_feita := p.acao_id;
    ELSE RETURN NULL; END IF;
    IF NOT ml.crm_aceita('o_que.' || v_o_que) THEN RETURN NULL; END IF;
  END IF;
  IF v_o_que = 'sem_interesse' THEN
    v_motivo := COALESCE((SELECT CASE r.motivo_perda WHEN 'preco' THEN 'preco' WHEN 'sem_orcamento' THEN 'preco' WHEN 'ja_tem_outro' THEN 'ja_tem_outro' WHEN 'nao_decide' THEN 'nao_e_o_publico' WHEN 'nao_atende' THEN 'nao_e_o_publico' END
                          FROM ml.relacoes r JOIN ml.contatos k ON k.id = r.contato_id WHERE k.numero_hmac = p.numero_hmac AND r.tipo = 'venda_rxsync' ORDER BY r.id DESC LIMIT 1), 'nao_quis');
  END IF;
  RETURN v_env || jsonb_build_object('dados', jsonb_strip_nulls(jsonb_build_object(
    'quem', CASE WHEN v_o_que IN ('escreveu', 'passou_ao_jean', 'fim_das_tentativas', 'resolvido', 'retorno_marcado', 'reuniao') THEN 'maria' ELSE 'pessoa' END, 'o_que', v_o_que, 'assunto', f.assunto,
    'tentativa', f.tentativa, 'tentativas_max', f.tentativas_max, 'acao_feita', v_feita, 'proxima', v_prox, 'precisa_jean', v_jean, 'mostrou', v_mostrou, 'motivo', v_motivo, 'versao_lida', p.versao, 'carga', f.carga)));
END
$fn$;
COMMENT ON FUNCTION ml.crm_corpo(bigint) IS 'O corpo do crm.atividade, do crm.adiada ou do crm.preco, montado uma vez, na primeira tentativa (DEC-580, DEC-602, trava 171): só códigos, datas e o preço combinado; nunca o nome, o telefone nem o texto. Vazio: não há mais o que contar.';

-- ---------- 5. O retrato e as respostas ----------
CREATE OR REPLACE FUNCTION ml.crm_guardar_retrato(p_pessoa bigint, p_retrato jsonb, p_de_fora boolean DEFAULT true, p_passei boolean DEFAULT false)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p ml.crm_pessoas; v bigint; v_mudou boolean;
BEGIN
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = p_pessoa FOR UPDATE;
  IF NOT FOUND OR jsonb_typeof(p_retrato) IS DISTINCT FROM 'object' OR p_retrato->>'lead' IS DISTINCT FROM p.lead OR COALESCE(p_retrato->>'versao', '') !~ '^[0-9]{1,15}$' THEN RETURN 'invalido'; END IF;
  v := (p_retrato->>'versao')::bigint;
  -- Só uma versão maior entra: a ordem de chegada não importa.
  IF p.versao IS NOT NULL AND v <= p.versao THEN RETURN 'velho'; END IF;
  UPDATE ml.crm_pessoas SET versao = v, relacao = left(p_retrato->>'relacao', 40), etapa_codigo = left(p_retrato->>'etapa_codigo', 40), motivo_codigo = left(p_retrato->>'motivo_codigo', 40),
    temperatura = left(p_retrato->>'temperatura', 40), dono = left(p_retrato->>'dono', 40), acao = left(p_retrato->>'acao', 40),
    acao_id = CASE WHEN p_retrato->>'acao_id' ~ '^[0-9]{1,18}$' THEN (p_retrato->>'acao_id')::bigint END,
    acao_em = ml.crm_dia(p_retrato->>'acao_em'), teste_fim = ml.crm_dia(p_retrato->>'teste_fim'),
    preco_combinado = CASE WHEN p_retrato->>'preco_combinado' ~ '^[0-9]{1,9}(\.[0-9]{1,4})?$' THEN (p_retrato->>'preco_combinado')::numeric END,
    cliente_id = CASE WHEN p_retrato->>'cliente_id' ~ '^CLI-[A-Za-z0-9_.:-]{1,56}$' THEN p_retrato->>'cliente_id' END,
    quadro = left(p_retrato->>'quadro', 40), coluna = left(p_retrato->>'coluna', 40), precisa_jean = left(COALESCE(p_retrato->>'precisa_jean', p_retrato->>'jean_motivo'), 40),
    desconhecido = NOT ml.crm_conhecido(p_retrato), diferente_desde = NULL, recebido_em = now()
  WHERE id = p.id;
  -- A RXSync conhece o quadro: os campos novos podem ir (DEC-602).
  IF p_retrato ? 'quadro' OR p_retrato ? 'coluna' THEN UPDATE ml.crm_estado SET contrato_novo = true WHERE id AND NOT contrato_novo; END IF;
  -- O que muda a conversa: o Jean devolveu; começou o teste ou virou cliente; ele mudou a data para a frente.
  UPDATE ml.crm_pessoas x SET resolvida_em = CASE WHEN p_de_fora AND p.dono = 'jean' AND x.dono = 'maria' THEN now() ELSE x.resolvida_em END,
    virou_em = CASE WHEN (x.relacao = 'cliente' AND p.relacao IS DISTINCT FROM 'cliente') OR (x.teste_fim IS NOT NULL AND p.teste_fim IS NULL)
      OR (p_de_fora AND x.acao_id IS DISTINCT FROM p.acao_id AND x.acao_em > (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN now() ELSE x.virou_em END
  WHERE x.id = p.id;
  -- O que ela mesma passou ao Jean volta a ser dela quando a conversa anda. O que ele muda ganha outro número, e é dele.
  IF p_passei THEN UPDATE ml.crm_pessoas SET passada_acao_id = acao_id WHERE id = p.id AND dono = 'jean'; END IF;
  SELECT x.acao_id IS DISTINCT FROM p.acao_id OR x.acao_em IS DISTINCT FROM p.acao_em OR x.dono IS DISTINCT FROM p.dono INTO v_mudou FROM ml.crm_pessoas x WHERE x.id = p.id;
  IF p_de_fora AND v_mudou THEN PERFORM ml.crm_seguir_a_acao(p.id); END IF;
  RETURN 'guardado';
END
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_resultado(p_id text, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint; v_cod integer := CASE WHEN p_codigo BETWEEN 100 AND 999 THEN p_codigo ELSE 0 END; p ml.crm_pessoas; f ml.crm_fila; v_lead text; v_erro text := COALESCE(p_corpo->>'erro', ''); v_espera boolean;
BEGIN
  IF COALESCE(p_id, '') !~ '^[pf][0-9]{1,18}$' THEN RETURN 'nada'; END IF;
  v_id := substr(p_id, 2)::bigint;
  -- Fora do ar, desligado, no limite ou com a chave errada: nada se perde, tenta de novo.
  v_espera := v_cod IN (0, 401, 408, 429) OR v_cod >= 500;
  IF left(p_id, 1) = 'p' THEN
    SELECT * INTO p FROM ml.crm_pessoas WHERE id = v_id AND estado IN ('a_registrar', 'a_sair') FOR UPDATE;
    IF NOT FOUND THEN RETURN 'nada'; END IF;
    IF v_espera THEN UPDATE ml.crm_pessoas SET ultimo_codigo = CASE WHEN ultimo_codigo = 0 THEN 0 ELSE v_cod END WHERE id = p.id; RETURN 'reenvia'; END IF;
    v_lead := CASE WHEN v_cod BETWEEN 200 AND 299 AND p_corpo->>'lead' ~ '^LEAD-[0-9]{6,18}$' THEN p_corpo->>'lead' END;
    IF p.estado = 'a_sair' THEN
      IF v_lead IS NOT NULL THEN
        INSERT INTO ml.saidas_negocio (marca, motivo, ref_externa, telefone_hmac) VALUES ('rxsync', p.motivo_saida, v_lead, p.numero_hmac) ON CONFLICT (marca, ref_externa, motivo) DO NOTHING;
      END IF;
      DELETE FROM ml.crm_pessoas WHERE id = p.id;
      RETURN 'saiu';
    END IF;
    IF v_cod = 410 THEN
      DELETE FROM ml.crm_fila WHERE pessoa_id = p.id;
      UPDATE ml.crm_pessoas SET estado = 'saiu', corpo = NULL, ultimo_codigo = v_cod, mudou_em = now() WHERE id = p.id;
      RETURN 'saiu';
    END IF;
    IF v_lead IS NULL OR EXISTS (SELECT 1 FROM ml.crm_pessoas q WHERE q.lead = v_lead AND q.id <> p.id) THEN
      UPDATE ml.crm_pessoas SET estado = CASE WHEN v_erro = 'procurados_desligado' THEN 'recusada' ELSE 'erro' END, corpo = NULL, ultimo_codigo = v_cod, mudou_em = now() WHERE id = p.id;
      -- O que esperava por ela volta pela carga.
      DELETE FROM ml.crm_fila WHERE pessoa_id = p.id AND estado = 'pendente';
      RETURN CASE WHEN v_erro = 'procurados_desligado' THEN 'recusada' ELSE 'erro' END;
    END IF;
    UPDATE ml.crm_pessoas SET estado = 'registrada', lead = v_lead, versao = NULL, corpo = NULL, ultimo_codigo = v_cod, mudou_em = now() WHERE id = p.id;
    -- Só no primeiro registro (DEC-602): no de novo, a "outra" pode ser do Jean.
    -- A ação que nasceu com o registro (a "decidir o próximo passo" da carga) não é escolha do Jean: ela pode trocar pela que já tem marcada.
    PERFORM ml.crm_guardar_retrato(p.id, p_corpo->'retrato', true, COALESCE((p_corpo->>'novo') = 'true', p.carga AND p.lead IS NULL AND p_corpo->'retrato'->>'acao' = 'outra'));
    RETURN 'entregue';
  END IF;

  SELECT * INTO f FROM ml.crm_fila WHERE id = v_id AND estado = 'pendente' FOR UPDATE;
  IF NOT FOUND THEN RETURN 'nada'; END IF;
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = f.pessoa_id FOR UPDATE;
  IF v_espera THEN UPDATE ml.crm_fila SET ultimo_codigo = v_cod WHERE id = f.id; RETURN 'reenvia'; END IF;
  IF v_cod BETWEEN 200 AND 299 OR (v_cod = 409 AND v_erro = 'versao_velha') THEN
    UPDATE ml.crm_fila SET estado = 'entregue', corpo = NULL, ultimo_codigo = v_cod, terminada_em = now() WHERE id = f.id;
    -- O que ela mesma passou ao Jean não é um "Eu cuido" dele, também quando o fato foi sem a próxima ação (não era o último) e foi a RXSync que
    -- criou a "responder". Se ele já era o dono, a ação é dele.
    PERFORM ml.crm_guardar_retrato(p.id, p_corpo->'retrato', v_cod = 409, v_cod <> 409 AND (COALESCE(f.corpo->'dados'->'proxima'->>'dono' = 'jean', false)
      OR (f.corpo->'dados'->>'o_que' = 'passou_ao_jean' AND p.dono IS DISTINCT FROM 'jean' AND p_corpo->'retrato'->>'acao' = 'responder')));
    -- No 409, o fato ficou, mas o "de quem é" foi recusado: o Jean tinha mexido antes de ela saber. Com o retrato novo, ela diz de novo, se ainda for
    -- verdade, no máximo 3 vezes seguidas; o que ele pegou para si fica dele.
    IF v_cod = 409 AND f.repetida < 3 THEN
      SELECT * INTO p FROM ml.crm_pessoas WHERE id = f.pessoa_id;
      IF p.dono = 'maria' AND ml.crm_precisa_jean(p.id) IS NOT NULL THEN v_id := ml.crm_anotar(p.contato_id, 'passou_ao_jean', now());
      ELSIF p.dono = 'jean' AND p.acao_id = p.passada_acao_id AND COALESCE(p.precisa_jean, '') NOT IN ('so_jean', 'eu_quis') AND ml.crm_precisa_jean(p.id) IS NULL THEN v_id := ml.crm_anotar(p.contato_id, 'resolvido', now());
      ELSE v_id := NULL; END IF;
      UPDATE ml.crm_fila SET repetida = f.repetida + 1 WHERE id = v_id;
    END IF;
    RETURN 'entregue';
  ELSIF v_cod = 410 THEN
    DELETE FROM ml.crm_fila WHERE pessoa_id = p.id;
    UPDATE ml.crm_pessoas SET estado = 'saiu', lead = NULL, versao = NULL, relacao = NULL, etapa_codigo = NULL, motivo_codigo = NULL, temperatura = NULL, dono = NULL, acao_id = NULL, acao = NULL,
      acao_em = NULL, teste_fim = NULL, preco_combinado = NULL, cliente_id = NULL, passada_acao_id = NULL, desconhecido = false, diferente_desde = NULL, mudou_em = now() WHERE id = p.id;
    RETURN 'saiu';
  ELSIF v_cod = 404 AND f.sem_lead = 0 THEN
    -- A RXSync não conhece o código: registra de novo e repete este fato uma vez, com outro id, porque o corpo muda.
    UPDATE ml.crm_fila SET sem_lead = 1, corpo = NULL, evento_id = gen_random_uuid(), tentativas = 0, proxima_em = now(), ultimo_codigo = v_cod WHERE id = f.id;
    UPDATE ml.crm_pessoas SET estado = 'a_registrar', lead = NULL, versao = NULL, evento_id = gen_random_uuid(), corpo = NULL, tentativas = 0, proxima_em = now(), ultimo_codigo = NULL, mudou_em = now() WHERE id = p.id;
    RETURN 'registrar';
  ELSIF v_cod = 400 AND v_erro = 'campo' AND (p_corpo->>'campo' IN ('dados.precisa_jean', 'dados.mostrou') OR (p_corpo->>'campo' = 'dados.o_que' AND f.o_que IN ('resolvido', 'retorno_marcado', 'interesse', 'reuniao'))) THEN
    -- A RXSync ainda não conhece este campo novo (DEC-602): ele deixa de ir por um dia, e o fato vai sem ele. O fato que é todo novo é dispensado.
    UPDATE ml.crm_estado SET recusado_em = now(), recusados = recusados || CASE p_corpo->>'campo' WHEN 'dados.o_que' THEN 'o_que.' || COALESCE(f.corpo->'dados'->>'o_que', f.o_que) ELSE p_corpo->>'campo' END WHERE id
      AND NOT CASE p_corpo->>'campo' WHEN 'dados.o_que' THEN 'o_que.' || COALESCE(f.corpo->'dados'->>'o_que', f.o_que) ELSE p_corpo->>'campo' END = ANY (recusados);
    IF p_corpo->>'campo' = 'dados.o_que' THEN UPDATE ml.crm_fila SET estado = 'dispensado', corpo = NULL, ultimo_codigo = v_cod, terminada_em = now() WHERE id = f.id;
    ELSE UPDATE ml.crm_fila SET corpo = NULL, evento_id = gen_random_uuid(), tentativas = 0, proxima_em = now(), ultimo_codigo = v_cod WHERE id = f.id; END IF;
    RETURN 'sem_o_campo';
  END IF;
  UPDATE ml.crm_fila SET estado = 'erro', corpo = NULL, ultimo_codigo = v_cod, terminada_em = now() WHERE id = f.id;
  RETURN 'erro';
END
$fn$;

-- A pergunta leve: há algum registro ou fato na vez? É o que o 63 lê antes de tudo e depois de cada resposta.
CREATE OR REPLACE FUNCTION ml.crm_tem_na_vez()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.crm_fila f JOIN ml.crm_pessoas p ON p.id = f.pessoa_id WHERE f.estado = 'pendente' AND f.proxima_em <= now() AND p.estado = 'registrada'
      AND NOT EXISTS (SELECT 1 FROM ml.crm_fila y WHERE y.pessoa_id = f.pessoa_id AND y.estado = 'pendente' AND y.id < f.id))
    OR EXISTS (SELECT 1 FROM ml.crm_pessoas p WHERE p.estado IN ('a_registrar', 'a_sair') AND p.proxima_em <= now());
$fn$;
COMMENT ON FUNCTION ml.crm_tem_na_vez() IS 'Se há registro ou fato na vez de ir à RXSync (DEC-602): duas consultas pequenas, só na fila do CRM. Só lê.';
REVOKE ALL ON FUNCTION ml.crm_tem_na_vez() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_resultados(p_lista jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x jsonb; v text; v_todos boolean := true;
BEGIN
  FOR x IN SELECT e FROM jsonb_array_elements(COALESCE(p_lista, '[]')) e LOOP
    v := ml.crm_resultado(x->>'id', (x->>'codigo')::integer, x->'corpo');
    v_todos := v_todos AND v IN ('entregue', 'saiu', 'nada', 'registrar', 'sem_o_campo');
  END LOOP;
  -- "bem": tudo foi entregue nesta rodada. Só ele conta como sucesso para fechar uma falha aberta.
  RETURN jsonb_build_object('bem', v_todos, 'alerta', ml.crm_alerta(), 'mais', ml.crm_tem_na_vez());
END
$fn$;
COMMENT ON FUNCTION ml.crm_resultados(jsonb) IS 'Workflow 63: grava as respostas da rodada e devolve {bem, alerta, mais} (DEC-580, DEC-602); "mais" diz que ainda há fato na vez.';

-- ---------- 6. O envio: a rodada inteira, de minuto em minuto, e a leve ----------
-- Quem já tinha recebido o preço ou o link e a carga não disse (ela levava só a primeira mensagem de cada vez): uma vez só, com a data de quando foi.
CREATE OR REPLACE FUNCTION ml.crm_contar_o_mostrado()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; n integer := 0;
BEGIN
  UPDATE ml.crm_estado SET mostrado_em = now() WHERE id AND contrato_novo AND mostrado_em IS NULL;
  IF NOT FOUND THEN RETURN 0; END IF;
  FOR x IN SELECT DISTINCT ON (p.id) p.id, m.contato_id, m.enviada_em, m.texto FROM ml.crm_pessoas p JOIN ml.contatos k ON k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync'
             JOIN ml.mensagens m ON m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada' AND (m.texto ~ 'R\$ ?[0-9]' OR m.texto ~* '/contratar\M')
           WHERE p.estado = 'registrada' AND ml.crm_ligado(p.quem) AND m.enviada_em > now() - interval '5 months'
             AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = p.id AND f.assunto IN ('preco', 'link')) ORDER BY p.id, m.id DESC LOOP
    IF ml.crm_anotar(x.contato_id, 'escreveu', x.enviada_em, NULL, CASE WHEN x.texto ~* '/contratar\M' THEN 'link' ELSE 'preco' END, NULL, NULL, '0', true) IS NOT NULL THEN n := n + 1; END IF;
  END LOOP;
  -- E quem está marcado como do Jean sem precisar dele (o fim dos retornos de antes): volta a ser dela.
  PERFORM ml.crm_anotar(p.contato_id, 'resolvido', now()) FROM ml.crm_pessoas p WHERE p.estado = 'registrada' AND p.dono = 'jean' AND p.contato_id IS NOT NULL
    AND (p.acao_id = p.passada_acao_id OR p.precisa_jean = 'retornos_acabaram') AND ml.crm_precisa_jean(p.id) IS NULL;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.crm_contar_o_mostrado() IS 'Conta à RXSync, uma vez, quem já tinha recebido o preço ou o link do teste (DEC-602): só o código e a data da mensagem que já saiu; nenhuma mensagem nasce daqui.';
REVOKE ALL ON FUNCTION ml.crm_contar_o_mostrado() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_montar(p_limite integer, p_jean text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_lim integer := GREATEST(0, LEAST(COALESCE(p_limite, 20), 50)); v jsonb := '[]'; x record; c jsonb; v_jean text := ml.normalizar_numero(p_jean);
BEGIN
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
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.crm_montar(integer, text) IS 'Os registros e os fatos da vez, um por pessoa, em ordem, com o corpo pronto e a próxima tentativa já marcada (DEC-580, DEC-602): a parte do envio, sem a limpeza. Com as chaves desligadas, só sai o que apaga alguém lá.';
REVOKE ALL ON FUNCTION ml.crm_montar(integer, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_a_enviar(p_limite integer, p_jean text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb;
BEGIN
  -- A limpeza: o terminado há 6 meses, o registro que ninguém respondeu em 7 dias e a pessoa que deixou de entrar no CRM.
  DELETE FROM ml.crm_fila WHERE estado <> 'pendente' AND terminada_em < now() - interval '6 months';
  DELETE FROM ml.crm_pessoas WHERE estado = 'a_sair' AND mudou_em < now() - interval '7 days';
  UPDATE ml.crm_fila SET estado = 'desistiu', corpo = NULL, terminada_em = now() WHERE estado = 'pendente' AND criado_em < now() - interval '7 days';
  UPDATE ml.crm_pessoas SET estado = 'erro', corpo = NULL, mudou_em = now() WHERE estado = 'a_registrar' AND mudou_em < now() - interval '7 days';
  -- O campo que a RXSync recusou é tentado de novo depois de um dia.
  UPDATE ml.crm_estado SET recusados = '{}' WHERE id AND recusados <> '{}' AND recusado_em < now() - interval '1 day';
  BEGIN PERFORM ml.crm_contar_o_mostrado(); EXCEPTION WHEN others THEN RAISE WARNING 'o preço já mostrado não foi contado: %', SQLSTATE; END;
  PERFORM ml.crm_adiar();
  -- A carga de quem já existia começa quando a chave liga e termina com um aviso ao Jean (DEC-597). Um erro nela não segura o envio.
  BEGIN PERFORM ml.crm_cargas_da_rodada(); EXCEPTION WHEN others THEN RAISE WARNING 'a carga do CRM da RXSync falhou: %', SQLSTATE; END;
  v := ml.crm_montar(p_limite, p_jean);
  RETURN jsonb_build_object('envios', v, 'alerta', CASE WHEN jsonb_array_length(v) = 0 THEN ml.crm_alerta() END);
END
$fn$;
COMMENT ON FUNCTION ml.crm_a_enviar(integer, text) IS 'A rodada inteira do CRM (DEC-580, DEC-597, DEC-602, trava 171), pela ml.crm_da_rodada, de minuto em minuto: limpa o que venceu, conta a ação que não pôde ser feita, cuida da carga e devolve os envios da ml.crm_montar.';

CREATE OR REPLACE FUNCTION ml.crm_da_rodada(p_jean text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_cabe integer; v_n integer;
BEGIN
  -- Sem nada na vez e com a limpeza em dia, acaba aqui.
  IF NOT ml.crm_tem_na_vez() AND EXISTS (SELECT 1 FROM ml.crm_estado WHERE id AND limpeza_em > now() - interval '55 seconds') THEN RETURN '{"envios": [], "alerta": null}'; END IF;
  -- Até 60 envios por minuto: a RXSync aceita 120.
  UPDATE ml.crm_estado SET minuto_n = CASE WHEN minuto_em > now() - interval '1 minute' THEN minuto_n ELSE 0 END, minuto_em = CASE WHEN minuto_em > now() - interval '1 minute' THEN minuto_em ELSE now() END
  WHERE id RETURNING 60 - minuto_n INTO v_cabe;
  UPDATE ml.crm_estado SET limpeza_em = now() WHERE id AND (limpeza_em IS NULL OR limpeza_em <= now() - interval '55 seconds');
  IF FOUND THEN v := ml.crm_a_enviar(LEAST(20, v_cabe), p_jean); ELSE v := jsonb_build_object('envios', ml.crm_montar(LEAST(20, v_cabe), p_jean), 'alerta', NULL); END IF;
  v_n := jsonb_array_length(v->'envios');
  IF v_n > 0 THEN UPDATE ml.crm_estado SET minuto_n = minuto_n + v_n WHERE id; END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.crm_da_rodada(text) IS 'Workflow 63, de 20 em 20 segundos (DEC-602, trava 171): sem nada na vez, sai na hora; senão, devolve até 20 envios, no máximo 60 por minuto. A limpeza, a ação vencida, a carga e o alerta, uma vez por minuto.';
REVOKE ALL ON FUNCTION ml.crm_da_rodada(text) FROM PUBLIC;

-- ---------- 7. Antes de agir ----------
CREATE OR REPLACE FUNCTION ml.api_receber_evento_da_marca(p_marca text, p_corpo jsonb, p_tamanho integer, p_telefone_hmac text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text; v_tipo text; v_id uuid; v_hash text; v_ref text; v_tel text; v_tp text; v_ligado boolean;
  v_campo text; e ml.api_eventos; v_res text; v_espera text;
BEGIN
  -- A marca vem de quem chama: a chave do negócio (a ml.api_receber_evento) ou a ficha do site da AVX (DEC-331).
  v_marca := p_marca;
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = v_marca) THEN RETURN ml.api_resposta(401, '{"erro": "chave"}'); END IF;
  IF COALESCE(p_tamanho, 0) > 16384 THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tamanho"}'); END IF;
  IF jsonb_typeof(p_corpo) IS DISTINCT FROM 'object' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "corpo"}'); END IF;
  -- A marca vem da chave: o campo "marca" no corpo é recusado (trava 71), como qualquer campo fora do envelope.
  SELECT k INTO v_campo FROM jsonb_object_keys(p_corpo) k
  WHERE k NOT IN ('versao', 'evento_id', 'tipo', 'ocorrido_em', 'ref_externa', 'pessoa', 'empresa', 'origem', 'consentimento', 'dados')
  ORDER BY k = 'marca' DESC, k LIMIT 1;
  IF v_campo IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', left(v_campo, 40))); END IF;
  IF p_corpo->'versao' IS DISTINCT FROM '1'::jsonb THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "versao"}'); END IF;
  IF COALESCE(p_corpo->>'evento_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "evento_id"}');
  END IF;
  v_id := (p_corpo->>'evento_id')::uuid;
  v_tipo := COALESCE(p_corpo->>'tipo', '');
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = 'teste' AND v_tipo = ANY (m.tipos)) THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tipo"}');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = v_marca AND v_tipo = ANY (m.tipos)) THEN
    RETURN ml.api_resposta(403, '{"erro": "tipo_nao_permitido"}');
  END IF;
  IF COALESCE(p_corpo->>'ocorrido_em', '') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}:\d{2})$' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ocorrido_em"}');
  END IF;
  -- A data precisa existir (o 30 de fevereiro passa no formato): senão, o 93 travaria a fila inteira (DEC-260).
  BEGIN
    PERFORM (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ocorrido_em"}');
  END;
  v_ref := p_corpo->>'ref_externa';
  IF v_ref IS NOT NULL AND v_ref !~ '^[A-Za-z0-9_.:-]{1,60}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}'); END IF;
  FOREACH v_campo IN ARRAY ARRAY['pessoa', 'empresa', 'origem', 'consentimento', 'dados'] LOOP
    IF p_corpo ? v_campo AND jsonb_typeof(p_corpo->v_campo) NOT IN ('object', 'null') THEN
      RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', v_campo));
    END IF;
  END LOOP;
  -- O telefone vem só com dígitos e precisa virar um número de verdade (o 90 manda o HMAC, ou vazio se não normalizou).
  IF COALESCE(p_corpo->'pessoa'->>'telefone', '') <> '' THEN
    IF (p_corpo->'pessoa'->>'telefone') !~ '^[0-9]{8,15}$' OR COALESCE(p_telefone_hmac, '') !~ '^[0-9a-f]{64}$' THEN
      -- Na importação dos contatos antigos da AVX (DEC-331), o telefone que não vira número sai do evento, e o contato
      -- entra pelo e-mail (ou volta 422, sem contato): o contato antigo nunca fica parado num 400.
      IF v_tipo <> 'contato.importacao' THEN
        RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "pessoa.telefone"}');
      END IF;
      p_corpo := p_corpo #- '{pessoa,telefone}';
    ELSE
      v_tel := p_telefone_hmac;
    END IF;
  END IF;
  IF v_tipo = 'pessoa.esquecer' AND v_ref IS NULL AND v_tel IS NULL THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}');
  END IF;
  -- Os dois do CRM da RXSync (DEC-581): o código LEAD- é obrigatório.
  IF v_tipo IN ('crm.mudou', 'crm.saiu') AND COALESCE(v_ref, '') !~ '^LEAD-[0-9]{6,18}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}'); END IF;
  v_hash := encode(sha256(convert_to(p_corpo::text, 'UTF8')), 'hex');
  -- O reenvio: o mesmo evento com o mesmo conteúdo é recebido de novo sem fazer nada; com outro conteúdo, é erro.
  SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
  IF FOUND THEN
    IF e.conteudo_hash = v_hash THEN
      -- A importação reenviada responde o mesmo que da primeira vez (gravado ou recusado), nunca um ok que não houve.
      IF e.tipo = 'contato.importacao' THEN RETURN ml.api_resposta_da_importacao(e.motivo, v_id::text, true); END IF;
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true));
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O limite por chave: 60 eventos por minuto por marca.
  IF (SELECT count(*) FROM ml.api_eventos WHERE marca = v_marca AND recebido_em > now() - interval '1 minute') >= 60 THEN
    RETURN ml.api_resposta(429, '{"erro": "limite", "tente_depois_min": 1}');
  END IF;
  -- Com o touch point desligado, fica só o id e o tipo: ligar depois não age sobre o que já passou (seção 8.5).
  -- Os eventos da retomada também são guardados inteiros com o <marca>.retomada ligado (DEC-260).
  v_tp := ml.api_touch_point(v_marca, v_tipo);
  v_ligado := CASE WHEN v_tipo IN ('pessoa.esquecer', 'contato.importacao', 'crm.mudou', 'crm.saiu') THEN true
                   ELSE ml.touch_point_ligado(v_tp) OR ml.api_evento_da_retomada(v_marca, v_tipo) END;
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, corpo, estado, motivo)
  VALUES (v_marca, v_id, v_tipo, v_hash,
          CASE WHEN v_ligado THEN v_ref END, CASE WHEN v_ligado THEN v_tel END,
          CASE WHEN v_ligado AND v_tipo <> 'pessoa.esquecer' THEN p_corpo END,
          CASE WHEN v_ligado THEN 'a_trabalhar' ELSE 'guardado' END,
          CASE WHEN v_ligado THEN NULL WHEN v_tp IS NULL THEN 'sem_touch_point' ELSE 'desligado' END)
  ON CONFLICT (marca, evento_id) DO NOTHING;
  IF NOT FOUND THEN
    -- Dois envios do mesmo evento ao mesmo tempo: o segundo confere com o primeiro.
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    IF e.conteudo_hash = v_hash THEN
      -- A importação reenviada responde o mesmo que da primeira vez (gravado ou recusado), nunca um ok que não houve.
      IF e.tipo = 'contato.importacao' THEN RETURN ml.api_resposta_da_importacao(e.motivo, v_id::text, true); END IF;
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true));
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O lead novo (DEC-272, trava 91): o evento de lead vai à fila do aviso ao Jean, mesmo com o touch point da entrada
  -- desligado; o reenvio não chega aqui.
  IF ml.entrada_do_lead(v_marca, v_tipo) IS NOT NULL THEN
    PERFORM ml.anotar_lead_do_evento(v_marca, v_tipo, p_corpo, v_tel, v_ligado);
  END IF;
  -- A importação dos contatos antigos da AVX (DEC-331): vai ao CRM na hora, sem conversa nenhuma, nesta mesma
  -- transação; o 90 só responde depois de o banco gravar, e só o que foi gravado (ou juntado) responde 200: é a
  -- confirmação de recebimento que a AVX conta antes de apagar o banco dela. O evento fica trabalhado e sem o corpo.
  IF v_tipo = 'contato.importacao' THEN
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    v_res := ml.api_importar_contato(e);
    UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = v_res, trabalhado_em = now(), corpo = NULL,
      ref_externa = NULL, telefone_hmac = NULL
    WHERE id = e.id;
    RETURN ml.api_resposta_da_importacao(v_res, v_id::text, false);
  END IF;
  -- O que o Jean fez no CRM da RXSync vale na chegada (DEC-602), antes da próxima mensagem dela. O que falhar ou for para o Jean fica com o 93.
  IF v_marca = 'rxsync' AND v_tipo IN ('crm.mudou', 'crm.saiu') THEN
    v_espera := current_setting('lock_timeout');
    BEGIN
      PERFORM set_config('lock_timeout', '3s', true);
      SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id AND estado = 'a_trabalhar' FOR UPDATE SKIP LOCKED;
      IF FOUND THEN
        v_res := ml.crm_evento(e);
        IF v_res NOT IN ('retrato_falhou', 'esquecer_recusado') THEN
          UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = v_res, trabalhado_em = now(), corpo = NULL, ref_externa = NULL, telefone_hmac = NULL WHERE id = e.id;
        END IF;
      END IF;
    EXCEPTION WHEN others THEN RAISE WARNING 'o evento do CRM ficou para o 93: %', SQLSTATE;
    END;
    PERFORM set_config('lock_timeout', v_espera, true);
  END IF;
  RETURN ml.api_resposta(202, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', false));
END
$fn$;
COMMENT ON FUNCTION ml.api_receber_evento_da_marca(text, jsonb, integer, text) IS 'A entrada de um evento de uma marca (o envelope, o reenvio, o limite, o touch point, o lead novo; o contato antigo da AVX vai ao CRM na hora, com o resultado na resposta): a ml.api_receber_evento, depois de conferir a chave, e a ml.site_avx_ficha, com a marca avx (DEC-256, DEC-272, DEC-331). O crm.mudou e o crm.saiu são sempre guardados, com o código LEAD- (DEC-581), e valem na chegada (DEC-602).';

CREATE OR REPLACE FUNCTION ml.crm_deixa_sair(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT NOT ml.iniciativa_na_rxsync(m.id) OR (NOT ml.crm_segura(m.contato_id)
      -- A abertura, o retorno e o lembrete (a venda) escritos antes de ela saber: o teste começou, já é cliente ou o Jean pôs outra data.
      AND NOT (m.iniciativa IS NULL AND EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.crm_pessoas p ON p.numero_hmac = k.numero_hmac
                 WHERE k.id = m.contato_id AND ml.crm_ligado(p.quem) AND p.virou_em > m.criada_em)))
    FROM ml.mensagens m WHERE m.id = p_mensagem), true);
$fn$;
COMMENT ON FUNCTION ml.crm_deixa_sair(bigint) IS 'Na hora de mandar (DEC-602, trava 171): a mensagem por iniciativa dela a quem o CRM da RXSync segura, ou escrita antes de o teste começar, de a pessoa virar cliente ou de o Jean mudar a data, não sai. A resposta a quem escreveu e o que o Jean mandou ou soltou saem sempre. Só segura.';
REVOKE ALL ON FUNCTION ml.crm_deixa_sair(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; g ml.estado_geral; k ml.contatos; mi ml.missoes; l ml.lotes; p ml.mensagens;
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  -- O texto aprovado só sai se ninguém escreveu desde que ele entrou na fila (DEC-540).
  IF NOT ml.texto_fixo_ainda_vale(p_mensagem) THEN RETURN false; END IF;
  -- E o check-in, se o WhatsApp da clínica não caiu nesse tempo (DEC-546).
  IF NOT ml.checkin_ainda_vale(p_mensagem) THEN RETURN false; END IF;
  -- E o pós-venda, se nada mudou: a clínica não pagou nem escreveu, e o Jean não entrou na conversa (DEC-555).
  IF NOT ml.pos_venda_ainda_vale(p_mensagem) THEN RETURN false; END IF;
  -- E a iniciativa dela, se o CRM da RXSync não a segura agora (DEC-602).
  IF NOT ml.crm_deixa_sair(p_mensagem) THEN
    -- Fica na fila sem ocupar a vez: a resposta a quem escreve não espera por ela.
    UPDATE ml.mensagens SET enviando_em = NULL, tentativas = GREATEST(tentativas - 1, 0) WHERE id = p_mensagem AND estado = 'na_fila';
    RETURN false;
  END IF;
  -- Na hora de mandar, confere de novo o que pode ter mudado desde a fila (DEC-145), sem refazer a janela nem o ritmo
  -- (a fila já fez, e a própria mensagem contaria no ritmo): o "parar tudo", o número, o bloqueio, a lista dos que ela
  -- não responde, quem saiu e a missão.
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'bloqueado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF k.estado = 'saiu' THEN RETURN false; END IF;
  -- O contato pausado (DEC-241, trava 69): nada sai, nem a mensagem que tinha começado a sair antes da pausa e vai
  -- tentar de novo; só o recado do Jean.
  IF k.pausado_em IS NOT NULL AND COALESCE(l.tipo, '') <> 'recado' THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'contato_pausado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  -- A missão da empresa (DEC-242): só com a frente trabalhando (a cerca ligada, a frente ativa, sem o "parar tudo"),
  -- em qualquer estado da missão; o recado do Jean passa. Com a cerca pausada pelo Jean, passa também a resposta a quem
  -- escreveu, e só ela (DEC-518, trava 153).
  IF mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT (ml.cerca_so_responde(mi.frente_id) AND ml.responde_a_quem_escreveu(m.id)) THEN RETURN false; END IF;
  IF mi.estado <> 'em_andamento' AND NOT (m.depois_da_missao AND mi.estado <> 'pausada')
     AND NOT (mi.estado = 'encerrada' AND COALESCE(l.tipo, '') = 'agradecimento')
     AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN false;
  END IF;
  -- Os dias em que ela não toma a iniciativa (DEC-521, trava 154): a fila já segura, e aqui de novo.
  IF ml.espera_o_dia(m.id) THEN RETURN false; END IF;
  -- A parte 2 ou 3 só sai depois da 1; se a 1 não vai sair (retida, descartada), a irmã fica retida junto.
  IF m.parte_de IS NOT NULL THEN
    SELECT * INTO p FROM ml.mensagens WHERE id = m.parte_de;
    IF p.estado IN ('retida', 'descartada') THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida' WHERE id = m.id AND estado = 'na_fila';
      RETURN false;
    END IF;
    IF p.estado <> 'enviada' THEN RETURN false; END IF;
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa a um contato novo, por último,
  -- para contar só a que vai sair agora; fora da cota, espera na fila.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = p_mensagem AND estado = 'na_fila'
                   AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz) THEN
      RETURN false;
    END IF;
    IF NOT ml.contar_abordagem(m.id) THEN RETURN false; END IF;
  END IF;
  UPDATE ml.mensagens SET tentou_em = 'infinity', enviando_em = now()
  WHERE id = p_mensagem AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  RETURN FOUND;
END
$fn$;

-- ---------- 8. O fim dos retornos na venda da RXSync é dela ----------
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS antes_do_fim jsonb;
COMMENT ON COLUMN ml.relacoes.antes_do_fim IS 'A etapa e de quem ela era antes de os retornos acabarem e ela fechar como perdido, sem resposta (DEC-602): se a pessoa escrever, volta a ela.';

-- O teste começou ou já é cliente, pelo retrato do CRM ou pela situação que a RXSync respondeu: a venda acabou.
CREATE OR REPLACE FUNCTION ml.ja_passou_da_venda(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync'
      LEFT JOIN ml.crm_pessoas p ON p.numero_hmac = k.numero_hmac LEFT JOIN ml.situacoes_rxsync s ON s.contato_id = k.id
    WHERE r.id = p_relacao AND r.tipo = 'venda_rxsync'
      AND (p.relacao = 'cliente' OR p.teste_fim IS NOT NULL OR s.situacao IN ('em_teste', 'em_implantacao', 'no_ar', 'contratou', 'suspensa')));
$fn$;
COMMENT ON FUNCTION ml.ja_passou_da_venda(bigint) IS 'Se a RXSync diz, pelo retrato do CRM ou pela situação, que o teste começou ou que a pessoa é cliente (DEC-602): a venda acabou, e ela não vira perdido.';
REVOKE ALL ON FUNCTION ml.ja_passou_da_venda(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.fim_que_nao_fecha(p_relacao bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN ml.ja_passou_da_venda(r.id) THEN 'cliente'
    -- O que o Jean pegou para si na Central. A marca antiga do fim dos retornos ("voltar a falar", sem o motivo) nunca foi escolha dele.
    WHEN EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.crm_pessoas p ON p.numero_hmac = k.numero_hmac WHERE k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync' AND ml.crm_ligado(p.quem)
      AND p.dono = 'jean' AND (p.acao_id IS NULL OR p.acao_id IS DISTINCT FROM p.passada_acao_id)
      AND COALESCE(p.precisa_jean, CASE WHEN p.acao = 'voltar_a_falar' THEN 'retornos_acabaram' END) IS DISTINCT FROM 'retornos_acabaram') THEN 'do_jean'
    WHEN r.etapa IN ('reuniao_marcada', 'reuniao_feita', 'negociacao') OR r.reuniao_em > now() THEN 'reuniao'
    WHEN EXISTS (SELECT 1 FROM ml.precos_aprovados p JOIN ml.contatos k ON k.id = p.contato_id WHERE k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync' AND p.retirado_em IS NULL
      AND COALESCE(p.vale_ate, CASE WHEN p.prazo_a_confirmar THEN (p.criado_em AT TIME ZONE 'America/Sao_Paulo')::date + 60 END, 'infinity'::date) >= (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'preco'
    WHEN EXISTS (SELECT 1 FROM ml.contatos k WHERE k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync' AND k.ativo AND (k.estado IN ('precisa_do_jean', 'quer_fechar') OR k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL))
      OR EXISTS (SELECT 1 FROM ml.escaladas e JOIN ml.contatos k ON k.id = e.contato_id WHERE k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync' AND e.estado = 'esperando') THEN 'espera_o_jean'
    -- Um texto aprovado ainda por sair (os de 1, 3 e 7 dias, o fim do teste): o fim espera por ele, para não o tirar.
    WHEN EXISTS (SELECT 1 FROM ml.retomadas t JOIN ml.contatos k ON k.id = t.contato_id WHERE k.pessoa_id = r.pessoa_id AND t.marca = 'rxsync' AND t.estado IN ('esperando', 'ativa') AND t.proximo_em IS NOT NULL) THEN 'texto_por_vir' END
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.fim_que_nao_fecha(bigint) IS 'Por que o fim dos retornos da venda da RXSync não vira perdido (DEC-602): o teste que começou ou o cliente, o que o Jean pegou para si, a reunião, o preço combinado que ainda vale, a conversa que espera o Jean ou um texto aprovado ainda por sair; vazio quando ela fecha.';
REVOKE ALL ON FUNCTION ml.fim_que_nao_fecha(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.fim_dos_retornos(p_relacao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_encerrada boolean; v_fica text;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false); END IF;
  v_encerrada := ml.prospeccao_encerrada(r.id);
  -- Na prospecção encerrada, não espera a data de um retorno que não vem mais, só a janela de silêncio (DEC-437).
  IF NOT r.aberta OR (r.retorno_em > now() AND NOT ml.fim_da_prospeccao_encerrada(r.id))
     OR r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    RETURN jsonb_build_object('ok', false);
  END IF;
  -- Quem já está em teste, quem é cliente e quem o Jean pegou para si não viram perdido em nenhuma etapa (DEC-602).
  IF r.tipo = 'venda_rxsync' THEN v_fica := ml.fim_que_nao_fecha(r.id); END IF;
  IF r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao') AND COALESCE(v_fica, '') NOT IN ('cliente', 'do_jean') THEN
    UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', aberta = false,
      fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
            CASE WHEN r.etapa = 'contatado' THEN 'Fim: perdido, sem resposta à abertura' ELSE 'Fim dos retornos: perdido, sem resposta' END
            || CASE WHEN v_encerrada THEN ' (a missão acabou)' ELSE '' END);
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  -- A venda da RXSync é toda dela (DEC-602): do lead em diante, também é ela que fecha, sem aviso ao Jean.
  IF r.tipo = 'venda_rxsync' THEN
    IF v_fica = 'texto_por_vir' THEN RETURN jsonb_build_object('ok', false); END IF;
    IF v_fica IS NULL THEN
      UPDATE ml.relacoes SET antes_do_fim = jsonb_build_object('etapa', r.etapa, 'etapa_por', r.etapa_por, 'em', now()), etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela',
        aberta = false, fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    ELSE UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id; END IF;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim', 'Fim dos retornos (era ' || replace(r.etapa, '_', ' ') || CASE WHEN v_encerrada THEN ', a missão acabou' ELSE '' END || '): '
      || CASE v_fica WHEN 'cliente' THEN 'a etapa fica, o teste começou ou já é cliente' WHEN 'do_jean' THEN 'a etapa fica, a conversa está com o Jean' WHEN 'reuniao' THEN 'a etapa fica, por causa da reunião' WHEN 'preco' THEN 'a etapa fica, com o preço combinado' WHEN 'espera_o_jean' THEN 'a etapa fica, a conversa espera o Jean' ELSE 'perdido, sem resposta' END);
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
          'Fim dos retornos (' || replace(r.etapa, '_', ' ') || CASE WHEN v_encerrada THEN ', a missão acabou' ELSE '' END
          || '): o próximo passo é do Jean');
  RETURN jsonb_build_object('ok', true, 'aviso', 'fim_dos_retornos', 'missao_id', ml.missao_dos_retornos(r.id),
                            'missao_encerrada', v_encerrada);
END
$fn$;
COMMENT ON FUNCTION ml.fim_dos_retornos(bigint) IS 'Workflow 61: o fim dos retornos; antes do lead (o contatado e o conversando também), perdido sem resposta; do lead em diante, na venda da RXSync, também é ela que fecha, sem aviso, menos com o teste começado, o cliente, o que o Jean pegou para si, a reunião, o preço combinado ou a conversa que espera o Jean (DEC-602); nas outras vendas, o aviso ao Jean (DEC-182, DEC-187, DEC-228); na prospecção encerrada, depois da janela de silêncio, e o aviso diz que a missão acabou (DEC-437).';

-- Quem volta a escrever volta à etapa de antes do fim, e não a uma mais atrás.
CREATE OR REPLACE FUNCTION ml.volta_a_etapa_de_antes()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.etapa IN ('conversando', 'interessado') AND NEW.etapa_por = 'ela' AND NEW.fim IS NULL THEN
    NEW.etapa := OLD.antes_do_fim->>'etapa'; NEW.etapa_por := COALESCE(OLD.antes_do_fim->>'etapa_por', 'ela');
  END IF;
  NEW.antes_do_fim := NULL;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.volta_a_etapa_de_antes() IS 'Gatilho da ml.relacoes (DEC-602): a pessoa que escreve depois do fim dos retornos volta à etapa em que estava; o que o Jean contar depois do fim vale como ele disse.';
REVOKE ALL ON FUNCTION ml.volta_a_etapa_de_antes() FROM PUBLIC;
DROP TRIGGER IF EXISTS volta_a_etapa_de_antes ON ml.relacoes;
CREATE TRIGGER volta_a_etapa_de_antes BEFORE UPDATE OF etapa ON ml.relacoes FOR EACH ROW
  WHEN (OLD.antes_do_fim IS NOT NULL AND OLD.etapa = 'perdido' AND NEW.etapa <> 'perdido') EXECUTE FUNCTION ml.volta_a_etapa_de_antes();

-- Quem já estava nesse fim: o acompanhamento reabre só para ela fechar, com o antes guardado. O dia é o de decidir, e não de escrever: os
-- retornos já foram feitos. Quem tem a reunião, o preço ou a conversa que espera o Jean fica como está.
WITH u AS (UPDATE ml.relacoes r SET antes_do_fim = jsonb_build_object('etapa', r.etapa, 'etapa_por', r.etapa_por, 'fim', r.fim, 'em', r.atualizada_em), aberta = true, fim = NULL,
             retorno_em = GREATEST(now(), timestamptz '2027-01-05 10:00-03')
           WHERE r.tipo = 'venda_rxsync' AND r.fim = 'fim_dos_retornos' AND NOT r.aberta AND COALESCE(ml.fim_que_nao_fecha(r.id), 'texto_por_vir') = 'texto_por_vir'
           RETURNING r.id, r.pessoa_id, r.etapa)
INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
SELECT u.pessoa_id, u.id, ml.missao_dos_retornos(u.id), 'ela', 'fim', 'Fim dos retornos revisto (' || replace(u.etapa, '_', ' ') || '): quem decide é ela, em 05/01/2027' FROM u;
-- A RXSync já mostra o quadro: o registro de novo de quem está marcado como do Jean traz o retrato novo, e a marca que não é dele sai.
SELECT ml.crm_registrar_de_novo(p.numero_hmac) FROM ml.crm_pessoas p WHERE p.dono = 'jean' AND p.estado = 'registrada' AND NOT (SELECT contrato_novo FROM ml.crm_estado WHERE id);
