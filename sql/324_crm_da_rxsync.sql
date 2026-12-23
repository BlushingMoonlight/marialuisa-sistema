-- 324_crm_da_rxsync.sql — A Maria conta à Central da RXSync cada pessoa com quem fala e guarda o retrato que volta (DEC-580, trava 171).
--
-- Quem usa: os gatilhos de ml.mensagens, ml.contatos, ml.relacoes, ml.escaladas e ml.precos_aprovados (põem na fila) e o workflow 63
--   ("CRM - Mandar à RXSync"), que lê a fila (ml.crm_a_enviar) e grava as respostas (ml.crm_resultados).
-- Pode rodar de novo: sim. Apaga dado: não. Nenhuma mensagem entra na fila de envio nem sai por causa deste arquivo.
--
-- O que é: o lado da Maria do contrato do CRM dos leads (docs/api/rxsync-maria.v1.json do rxsync-sistema, workflow 42 de lá). A fonte
--   da verdade é a RXSync; aqui ficam só o retrato que ela respondeu, com a versão, e a fila do que falta contar.
--   1. Duas chaves, desligadas: o rxsync.crm (quem veio até nós) e o rxsync.crm_procurados (quem ela procurou), que só vale com a
--      primeira também ligada. As duas pedem o rxsync.saida ligado: sem ele, o "pare" não chegaria lá.
--   2. Quem fica de fora: a AVX, a secretária do Jean, os orçamentos, os grupos, os testes nossos, o número da assistente da clínica, a
--      lista "Números que ela não responde", quem saiu e quem foi esquecido.
--   3. Um evento por fato, em ordem por pessoa, com o mesmo id e o mesmo corpo em todo reenvio. O nome e o telefone vão só no registro da
--      pessoa e saem da fila quando a RXSync confirma. O texto da conversa nunca vai.
--   4. O "pare" e o "esquecer" apagam o retrato e a fila daqui e vão à RXSync pelo pessoa.saiu, com o código LEAD-.
--   5. O que o Jean decide lá só segura ou muda a data de um retorno que já existe. Vencer uma ação não autoriza a escrever.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem) VALUES
  ('rxsync.crm', 'rxsync', 'contar à Central da RXSync, pela API, cada pessoa que veio até nós e o próximo passo, e seguir o que o Jean marcar lá (DEC-580)', false, true, 40),
  ('rxsync.crm_procurados', 'rxsync', 'o mesmo com quem ela procurou; só com o rxsync.crm ligado e depois da Política nova da RXSync no ar (DEC-580)', false, true, 41)
ON CONFLICT (nome) DO NOTHING;

-- ---------- 1. As tabelas ----------
CREATE TABLE IF NOT EXISTS ml.crm_pessoas (
  id              bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  numero_hmac     text        NOT NULL UNIQUE CHECK (numero_hmac ~ '^[0-9a-f]{64}$'),
  contato_id      bigint      REFERENCES ml.contatos ON DELETE SET NULL,
  quem            text        NOT NULL CHECK (quem IN ('veio', 'procurada')),
  carga           boolean     NOT NULL DEFAULT false,
  estado          text        NOT NULL DEFAULT 'a_registrar' CHECK (estado IN ('a_registrar', 'registrada', 'recusada', 'erro', 'a_sair', 'saiu')),
  motivo_saida    text        CHECK (motivo_saida IN ('pare', 'esquecer')),
  evento_id       uuid        NOT NULL DEFAULT gen_random_uuid(),
  corpo           jsonb,
  tentativas      integer     NOT NULL DEFAULT 0 CHECK (tentativas >= 0),
  proxima_em      timestamptz NOT NULL DEFAULT now(),
  ultimo_codigo   integer     CHECK (ultimo_codigo BETWEEN 0 AND 999),
  mudou_em        timestamptz NOT NULL DEFAULT now(),
  lead            text        UNIQUE CHECK (lead ~ '^LEAD-[0-9]{6,18}$'),
  versao          bigint      CHECK (versao >= 0),
  relacao         text        CHECK (length(relacao) <= 40),
  etapa_codigo    text        CHECK (length(etapa_codigo) <= 40),
  motivo_codigo   text        CHECK (length(motivo_codigo) <= 40),
  temperatura     text        CHECK (length(temperatura) <= 40),
  dono            text        CHECK (length(dono) <= 40),
  acao_id         bigint,
  acao            text        CHECK (length(acao) <= 40),
  acao_em         date,
  teste_fim       date,
  preco_combinado numeric,
  cliente_id      text        CHECK (cliente_id ~ '^CLI-[A-Za-z0-9_.:-]{1,56}$'),
  desconhecido    boolean     NOT NULL DEFAULT false,
  passada_acao_id bigint,
  diferente_desde timestamptz,
  recebido_em     timestamptz,
  CHECK (corpo IS NULL OR estado IN ('a_registrar', 'a_sair')),
  CHECK (estado <> 'registrada' OR lead IS NOT NULL),
  CHECK ((estado = 'a_sair') = (motivo_saida IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS crm_pessoas_contato ON ml.crm_pessoas (contato_id);
COMMENT ON TABLE  ml.crm_pessoas IS 'Uma linha por pessoa da RXSync que está, ou vai estar, no CRM da Central (DEC-580, trava 171): o registro dela e o último retrato que a RXSync respondeu. A fonte da verdade é a RXSync; ela nunca muda o retrato sozinha.';
COMMENT ON COLUMN ml.crm_pessoas.id IS 'O número da linha.';
COMMENT ON COLUMN ml.crm_pessoas.numero_hmac IS 'O número embaralhado: uma pessoa por número.';
COMMENT ON COLUMN ml.crm_pessoas.contato_id IS 'O contato mais novo dela na RXSync.';
COMMENT ON COLUMN ml.crm_pessoas.quem IS 'veio (chegou sozinha) ou procurada (a Maria escreveu primeiro): diz qual das duas chaves vale.';
COMMENT ON COLUMN ml.crm_pessoas.carga IS 'Entrou pela carga de quem já existia: a RXSync não avisa nada.';
COMMENT ON COLUMN ml.crm_pessoas.estado IS 'a_registrar (falta mandar o registro), registrada (tem o código LEAD-), recusada (a chave de lá está desligada), erro (o contrato recusou), a_sair (saiu com o registro sem resposta: descobre o código e apaga lá) ou saiu (a RXSync disse que ela pediu para sair: nada mais vai).';
COMMENT ON COLUMN ml.crm_pessoas.motivo_saida IS 'Só no a_sair: pare ou esquecer.';
COMMENT ON COLUMN ml.crm_pessoas.evento_id IS 'O id do registro (crm.contato), o mesmo em todo reenvio.';
COMMENT ON COLUMN ml.crm_pessoas.corpo IS 'O registro como foi mandado, com o nome e o telefone, só até a RXSync responder: o reenvio leva o mesmo conteúdo.';
COMMENT ON COLUMN ml.crm_pessoas.tentativas IS 'Quantas vezes o registro foi mandado.';
COMMENT ON COLUMN ml.crm_pessoas.proxima_em IS 'Quando o registro pode ser mandado (a espera dobra, até 1 hora).';
COMMENT ON COLUMN ml.crm_pessoas.ultimo_codigo IS 'O código HTTP da última resposta ao registro. 0: alguma tentativa ficou sem resposta e pode ter chegado lá; as respostas seguintes não apagam isso. Vazio: a tentativa está no ar.';
COMMENT ON COLUMN ml.crm_pessoas.mudou_em IS 'Quando o estado mudou.';
COMMENT ON COLUMN ml.crm_pessoas.lead IS 'O código da pessoa na RXSync.';
COMMENT ON COLUMN ml.crm_pessoas.versao IS 'A versão do retrato: só entra uma maior.';
COMMENT ON COLUMN ml.crm_pessoas.relacao IS 'Retrato: lead ou cliente.';
COMMENT ON COLUMN ml.crm_pessoas.etapa_codigo IS 'Retrato: a etapa, em código.';
COMMENT ON COLUMN ml.crm_pessoas.motivo_codigo IS 'Retrato: o motivo, no perdido.';
COMMENT ON COLUMN ml.crm_pessoas.temperatura IS 'Retrato: quente, morno ou frio.';
COMMENT ON COLUMN ml.crm_pessoas.dono IS 'Retrato: quem cuida, maria ou jean.';
COMMENT ON COLUMN ml.crm_pessoas.acao_id IS 'Retrato: o número da próxima ação.';
COMMENT ON COLUMN ml.crm_pessoas.acao IS 'Retrato: a próxima ação.';
COMMENT ON COLUMN ml.crm_pessoas.acao_em IS 'Retrato: o dia da próxima ação.';
COMMENT ON COLUMN ml.crm_pessoas.teste_fim IS 'Retrato: o fim do teste.';
COMMENT ON COLUMN ml.crm_pessoas.preco_combinado IS 'Retrato: o preço combinado que ela mesma contou.';
COMMENT ON COLUMN ml.crm_pessoas.cliente_id IS 'Retrato: o código da clínica.';
COMMENT ON COLUMN ml.crm_pessoas.desconhecido IS 'O retrato traz um código que ela não conhece: nada sai por iniciativa dela, e o 63 avisa.';
COMMENT ON COLUMN ml.crm_pessoas.passada_acao_id IS 'A ação do Jean que nasceu dela (a que ela passou, ou a do registro da carga): com ela, a conversa que anda volta a ser dela; com outra, quem cuida é o Jean.';
COMMENT ON COLUMN ml.crm_pessoas.diferente_desde IS 'Desde quando a conferência do dia vê outra versão na RXSync.';
COMMENT ON COLUMN ml.crm_pessoas.recebido_em IS 'Quando o último retrato chegou.';
REVOKE ALL ON ml.crm_pessoas FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.crm_fila (
  id             bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  pessoa_id      bigint      NOT NULL REFERENCES ml.crm_pessoas ON DELETE CASCADE,
  evento_id      uuid        NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  tipo           text        NOT NULL CHECK (tipo IN ('crm.atividade', 'crm.adiada', 'crm.preco')),
  o_que          text        CHECK (o_que IN ('escreveu', 'passou_ao_jean', 'fim_das_tentativas', 'respondeu', 'so_robo', 'sem_interesse', 'agora_nao')),
  assunto        text        CHECK (assunto IN ('abertura', 'retorno', 'duvida', 'preco', 'link', 'teste', 'configuracao', 'fim_do_teste', 'outro')),
  mensagem_id    bigint,
  tentativa      smallint    CHECK (tentativa BETWEEN 1 AND 20),
  tentativas_max smallint    CHECK (tentativas_max BETWEEN 1 AND 20),
  acao_id        bigint,
  motivo         text        CHECK (motivo ~ '^[a-z_]{1,40}$'),
  carga          boolean     NOT NULL DEFAULT false,
  ocorrido_em    timestamptz NOT NULL DEFAULT now(),
  criado_em      timestamptz NOT NULL DEFAULT now(),
  corpo          jsonb,
  estado         text        NOT NULL DEFAULT 'pendente' CHECK (estado IN ('pendente', 'entregue', 'dispensado', 'erro', 'desistiu')),
  tentativas     integer     NOT NULL DEFAULT 0 CHECK (tentativas >= 0),
  sem_lead       smallint    NOT NULL DEFAULT 0,
  proxima_em     timestamptz NOT NULL DEFAULT now(),
  ultimo_codigo  integer     CHECK (ultimo_codigo BETWEEN 0 AND 999),
  terminada_em   timestamptz,
  CHECK ((tipo = 'crm.atividade') = (o_que IS NOT NULL)),
  CHECK (tipo <> 'crm.adiada' OR (acao_id IS NOT NULL AND motivo IS NOT NULL)),
  CHECK ((estado = 'pendente') = (terminada_em IS NULL)),
  CHECK (estado = 'pendente' OR corpo IS NULL)
);
CREATE INDEX IF NOT EXISTS crm_fila_pendentes ON ml.crm_fila (pessoa_id, id) WHERE estado = 'pendente';
CREATE UNIQUE INDEX IF NOT EXISTS crm_fila_mensagem ON ml.crm_fila (mensagem_id) WHERE mensagem_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS crm_fila_adiada ON ml.crm_fila (acao_id, motivo) WHERE tipo = 'crm.adiada';
COMMENT ON TABLE  ml.crm_fila IS 'O que falta contar à Central da RXSync sobre cada pessoa (DEC-580, trava 171), em ordem por pessoa: só códigos e datas, nunca o texto, o nome nem o telefone. A linha terminada fica 6 meses, para o mesmo fato não ir duas vezes.';
COMMENT ON COLUMN ml.crm_fila.id IS 'O número da linha, e a ordem.';
COMMENT ON COLUMN ml.crm_fila.pessoa_id IS 'A pessoa (ml.crm_pessoas); a linha sai com ela.';
COMMENT ON COLUMN ml.crm_fila.evento_id IS 'O id do evento, o mesmo em todo reenvio.';
COMMENT ON COLUMN ml.crm_fila.tipo IS 'crm.atividade, crm.adiada ou crm.preco.';
COMMENT ON COLUMN ml.crm_fila.o_que IS 'O que aconteceu, da lista do contrato.';
COMMENT ON COLUMN ml.crm_fila.assunto IS 'Sobre o quê, da lista do contrato.';
COMMENT ON COLUMN ml.crm_fila.mensagem_id IS 'A mensagem do fato: única, para não contar duas vezes.';
COMMENT ON COLUMN ml.crm_fila.tentativa IS 'Qual tentativa sem resposta foi esta.';
COMMENT ON COLUMN ml.crm_fila.tentativas_max IS 'Quantas ela faz no máximo.';
COMMENT ON COLUMN ml.crm_fila.acao_id IS 'No crm.adiada, a ação que não pôde ser feita; na atividade, a que esta mensagem fez.';
COMMENT ON COLUMN ml.crm_fila.motivo IS 'Por que a ação foi adiada, ou o motivo do sem_interesse.';
COMMENT ON COLUMN ml.crm_fila.carga IS 'Um fato antigo, da carga.';
COMMENT ON COLUMN ml.crm_fila.ocorrido_em IS 'Quando aconteceu.';
COMMENT ON COLUMN ml.crm_fila.criado_em IS 'Quando entrou na fila: os 7 dias contam daqui.';
COMMENT ON COLUMN ml.crm_fila.corpo IS 'O evento como foi mandado, montado na primeira tentativa: o reenvio leva o mesmo conteúdo.';
COMMENT ON COLUMN ml.crm_fila.estado IS 'pendente, entregue, dispensado (não há mais o que contar), erro (o contrato recusou) ou desistiu (7 dias).';
COMMENT ON COLUMN ml.crm_fila.tentativas IS 'Quantas vezes foi mandado.';
COMMENT ON COLUMN ml.crm_fila.sem_lead IS 'Quantas vezes a RXSync disse que não conhece o código: a segunda é erro.';
COMMENT ON COLUMN ml.crm_fila.proxima_em IS 'Quando pode ser mandado (a espera dobra, até 1 hora).';
COMMENT ON COLUMN ml.crm_fila.ultimo_codigo IS 'O código HTTP da última resposta (0: sem resposta).';
COMMENT ON COLUMN ml.crm_fila.terminada_em IS 'Quando terminou.';
REVOKE ALL ON ml.crm_fila FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.crm_estado (
  id             boolean     PRIMARY KEY DEFAULT true CHECK (id),
  avisado_em     timestamptz,
  leitura_falhas integer     NOT NULL DEFAULT 0,
  agenda_em      timestamptz,
  conferida_em   timestamptz,
  conferir_de    text
);
INSERT INTO ml.crm_estado (id) VALUES (true) ON CONFLICT DO NOTHING;
COMMENT ON TABLE  ml.crm_estado IS 'O andamento da troca com o CRM da RXSync (DEC-580): uma linha só, sem dado de pessoa.';
COMMENT ON COLUMN ml.crm_estado.id IS 'Sempre verdadeiro.';
COMMENT ON COLUMN ml.crm_estado.avisado_em IS 'A última vez que uma falha que continuou virou aviso: no máximo uma a cada 6 horas.';
COMMENT ON COLUMN ml.crm_estado.leitura_falhas IS 'Quantas leituras seguidas falharam.';
COMMENT ON COLUMN ml.crm_estado.agenda_em IS 'A última leitura da agenda que deu certo.';
COMMENT ON COLUMN ml.crm_estado.conferida_em IS 'A última conferência do dia que chegou ao fim.';
COMMENT ON COLUMN ml.crm_estado.conferir_de IS 'De que código a conferência do dia continua.';
REVOKE ALL ON ml.crm_estado FROM PUBLIC;

-- ---------- 2. Quem entra, e com que chave ----------
CREATE OR REPLACE FUNCTION ml.crm_quem(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.marca = 'rxsync' AND x.esquecido_em IS NULL
                AND (x.origem IN ('site', 'cliente', 'pedido_demonstracao', 'procurou_o_jean', 'indicacao_terceiro')
                     OR EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = x.id))) THEN 'veio' ELSE 'procurada' END
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato AND k.marca = 'rxsync' AND k.papel_negocio <> 1 AND k.tipo <> 'grupo' AND mi.papel NOT IN ('orcamento')
    AND k.numero ~ '^55[0-9]{10,11}$' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.nao_conta_em IS NULL AND k.numero_da_assistente_em IS NULL
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac);
$fn$;
COMMENT ON FUNCTION ml.crm_quem(bigint) IS 'Como a pessoa entra no CRM da RXSync (DEC-580, trava 171): veio (chegou sozinha), procurada (ela escreveu primeiro; também na falta de prova do contrário) ou vazio, quando fica de fora: a AVX, o que é pessoal do Jean, o grupo, o teste nosso, o número da assistente, quem ela não responde, quem saiu e quem foi esquecido.';
REVOKE ALL ON FUNCTION ml.crm_quem(bigint) FROM PUBLIC;

-- Não depende do "parar tudo": contar à Central não manda mensagem a ninguém, e parar aqui perderia o que as pessoas escreverem.
CREATE OR REPLACE FUNCTION ml.crm_ligado(p_quem text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_quem IS NOT NULL AND (SELECT count(*) = CASE WHEN p_quem = 'procurada' THEN 4 ELSE 3 END FROM ml.touch_points t
    WHERE t.ligado AND t.construido AND (t.nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm') OR (t.nome = 'rxsync.crm_procurados' AND p_quem = 'procurada')));
$fn$;
COMMENT ON FUNCTION ml.crm_ligado(text) IS 'Se o CRM da RXSync está ligado para quem veio ou para quem ela procurou (DEC-580, trava 171): o rxsync.crm, com o rxsync.tudo e o rxsync.saida; e, para a procurada, também o rxsync.crm_procurados. O "parar tudo" não para a contagem.';
REVOKE ALL ON FUNCTION ml.crm_ligado(text) FROM PUBLIC;

-- ---------- 3. O que entra na fila ----------
-- A linha da pessoa. Vazio: não entra (a chave desligada, fora do CRM, recusada, com erro ou que saiu).
CREATE OR REPLACE FUNCTION ml.crm_pessoa(p_contato bigint, p_carga boolean DEFAULT false)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_quem text := ml.crm_quem(p_contato); v_hmac text; p ml.crm_pessoas;
BEGIN
  IF v_quem IS NULL OR NOT ml.crm_ligado(v_quem) THEN RETURN NULL; END IF;
  v_hmac := (SELECT k.numero_hmac FROM ml.contatos k WHERE k.id = p_contato);
  INSERT INTO ml.crm_pessoas (numero_hmac, contato_id, quem, carga) VALUES (v_hmac, p_contato, v_quem, p_carga) ON CONFLICT (numero_hmac) DO NOTHING;
  SELECT * INTO p FROM ml.crm_pessoas WHERE numero_hmac = v_hmac FOR UPDATE;
  IF p.estado IN ('saiu', 'a_sair') THEN RETURN NULL; END IF;
  -- A recusada e a com erro voltam só pela carga, ou quando a procurada passa a ser alguém que veio: assim não ficam batendo na porta.
  IF p.estado IN ('recusada', 'erro') THEN
    IF NOT (p_carga OR p.quem <> v_quem) THEN RETURN NULL; END IF;
    UPDATE ml.crm_pessoas SET estado = 'a_registrar', evento_id = gen_random_uuid(), corpo = NULL, tentativas = 0, proxima_em = now(), ultimo_codigo = NULL,
      carga = p_carga, mudou_em = now() WHERE id = p.id;
  END IF;
  UPDATE ml.crm_pessoas SET contato_id = GREATEST(p_contato, contato_id), quem = v_quem WHERE id = p.id AND (contato_id IS DISTINCT FROM GREATEST(p_contato, contato_id) OR quem <> v_quem);
  RETURN p.id;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pessoa(bigint, boolean) IS 'A linha da pessoa no CRM da RXSync, criada na primeira vez, só com a chave dela ligada (DEC-580, trava 171); vazio quando não entra.';
REVOKE ALL ON FUNCTION ml.crm_pessoa(bigint, boolean) FROM PUBLIC;

-- Nunca quebra quem chamou: se a fila falhar, a mensagem, o estado ou o preço ficam.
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
    v_pessoa := ml.crm_pessoa(p_contato, p_carga);
    IF v_pessoa IS NULL THEN RETURN NULL; END IF;
    -- As mensagens seguidas da pessoa, antes de o primeiro "respondeu" sair, são um fato só.
    IF p_o_que = 'respondeu' AND NOT p_carga AND EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = v_pessoa AND f.o_que = 'respondeu' AND f.estado = 'pendente' AND f.corpo IS NULL
         AND f.id = (SELECT max(y.id) FROM ml.crm_fila y WHERE y.pessoa_id = v_pessoa)) THEN RETURN NULL; END IF;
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
COMMENT ON FUNCTION ml.crm_anotar(bigint, text, timestamptz, bigint, text, integer, integer, interval, boolean) IS 'Põe na fila o que aconteceu com a pessoa (DEC-580, trava 171), uma vez por mensagem e só com a chave dela ligada; nunca quebra quem chamou.';
REVOKE ALL ON FUNCTION ml.crm_anotar(bigint, text, timestamptz, bigint, text, integer, integer, interval, boolean) FROM PUBLIC;

-- Sobre o quê foi a mensagem dela: só o código; o texto não sai daqui.
CREATE OR REPLACE FUNCTION ml.crm_assunto(p_mensagem bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN m.texto ~* '/contratar\M' THEN 'link'
    WHEN NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.numero_hmac = m.numero_hmac AND x.contato_id IS NOT NULL AND x.id < m.id AND (x.direcao = 'entrada' OR x.estado = 'enviada')) THEN 'abertura'
    WHEN g.gatilho = 'teste.acabando' THEN 'fim_do_teste'
    WHEN g.gatilho IN ('onboarding.parado', 'whatsapp.caiu') THEN 'configuracao'
    WHEN g.gatilho IN ('teste.abertura', 'cliente.golive') THEN 'teste'
    WHEN m.retorno OR m.iniciativa IS NOT NULL THEN 'retorno'
    WHEN m.texto ~ 'R\$ ?[0-9]' THEN 'preco'
    WHEN ml.responde_a_quem_escreveu(m.id) THEN 'duvida'
    ELSE 'outro' END
  FROM ml.mensagens m
    LEFT JOIN LATERAL (SELECT r.gatilho FROM ml.retomadas r WHERE m.iniciativa = 'retomada' AND r.contato_id = m.contato_id ORDER BY r.id DESC LIMIT 1) g ON true
  WHERE m.id = p_mensagem;
$fn$;
COMMENT ON FUNCTION ml.crm_assunto(bigint) IS 'O assunto da mensagem dela para o CRM da RXSync, da lista do contrato (DEC-580): lê o texto aqui e devolve só o código.';
REVOKE ALL ON FUNCTION ml.crm_assunto(bigint) FROM PUBLIC;

-- Quantas vezes ela escreveu por iniciativa própria desde a última resposta da pessoa, com esta.
CREATE OR REPLACE FUNCTION ml.crm_tentativa(p_mensagem bigint)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.responde_a_quem_escreveu(m.id) OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado') THEN NULL
    ELSE (SELECT count(*)::integer FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'saida' AND x.parte_de IS NULL AND x.id <= m.id
            AND (x.estado = 'enviada' OR x.id = m.id) AND x.tipo NOT IN ('confirmacao_saida', 'fixa')
            AND x.id > COALESCE((SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.automatica IS NULL AND e.id < m.id), 0)) END
  FROM ml.mensagens m WHERE m.id = p_mensagem;
$fn$;
COMMENT ON FUNCTION ml.crm_tentativa(bigint) IS 'Qual tentativa sem resposta é esta mensagem por iniciativa dela (DEC-580); vazio na resposta e no recado do Jean.';
REVOKE ALL ON FUNCTION ml.crm_tentativa(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_pela_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_n integer; v_max integer; v_assunto text;
BEGIN
  IF NEW.contato_id IS NULL OR NOT ml.crm_ligado('veio') THEN RETURN NULL; END IF;
  IF NEW.direcao = 'entrada' AND TG_OP = 'INSERT' THEN
    -- Espera 5 minutos: até lá o 21 já viu se quem respondeu foi um robô.
    PERFORM ml.crm_anotar(NEW.contato_id, 'respondeu', NEW.criada_em, NEW.id, NULL, NULL, NULL, interval '5 minutes');
  ELSIF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada')
        AND NEW.parte_de IS NULL AND NEW.tipo <> 'confirmacao_saida' THEN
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
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pela_mensagem() IS 'Gatilho da ml.mensagens (DEC-580): a mensagem dela que saiu e a que a pessoa mandou vão à fila do CRM da RXSync, sem o texto.';
REVOKE ALL ON FUNCTION ml.crm_pela_mensagem() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_pela_mensagem ON ml.mensagens;
CREATE TRIGGER zz_crm_pela_mensagem AFTER INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION ml.crm_pela_mensagem();

CREATE OR REPLACE FUNCTION ml.crm_pelo_estado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.estado IS DISTINCT FROM OLD.estado AND NEW.estado IN ('sem_interesse', 'agora_nao', 'precisa_do_jean', 'quer_fechar') THEN
    PERFORM ml.crm_anotar(NEW.id, CASE WHEN NEW.estado IN ('precisa_do_jean', 'quer_fechar') THEN 'passou_ao_jean' ELSE NEW.estado END, now());
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pelo_estado() IS 'Gatilho da ml.contatos (DEC-580): o não, o "agora não" e o que ela passou ao Jean vão ao CRM da RXSync.';
REVOKE ALL ON FUNCTION ml.crm_pelo_estado() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_pelo_estado ON ml.contatos;
CREATE TRIGGER zz_crm_pelo_estado AFTER UPDATE OF estado ON ml.contatos FOR EACH ROW EXECUTE FUNCTION ml.crm_pelo_estado();

CREATE OR REPLACE FUNCTION ml.crm_pela_escalada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.crm_anotar(NEW.contato_id, 'passou_ao_jean', NEW.criada_em);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pela_escalada() IS 'Gatilho da ml.escaladas (DEC-580): a conversa que espera o Jean vai ao CRM da RXSync.';
REVOKE ALL ON FUNCTION ml.crm_pela_escalada() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_pela_escalada ON ml.escaladas;
CREATE TRIGGER zz_crm_pela_escalada AFTER INSERT ON ml.escaladas FOR EACH ROW EXECUTE FUNCTION ml.crm_pela_escalada();

CREATE OR REPLACE FUNCTION ml.crm_pelo_fim()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.contato_id IS NOT NULL AND NEW.tipo = 'venda_rxsync' AND NEW.fim IN ('sem_resposta', 'fim_dos_retornos') AND NEW.fim IS DISTINCT FROM OLD.fim THEN
    -- Quem respondeu um dia e já era lead fica com o Jean; quem nunca respondeu, ou esfriou antes disso, é o fim das tentativas.
    PERFORM ml.crm_anotar(NEW.contato_id, CASE NEW.fim WHEN 'fim_dos_retornos' THEN 'passou_ao_jean' ELSE 'fim_das_tentativas' END, now());
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pelo_fim() IS 'Gatilho da ml.relacoes (DEC-580): o fim dos retornos vai ao CRM da RXSync; do lead em diante, a vez é do Jean.';
REVOKE ALL ON FUNCTION ml.crm_pelo_fim() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_pelo_fim ON ml.relacoes;
CREATE TRIGGER zz_crm_pelo_fim AFTER UPDATE OF fim ON ml.relacoes FOR EACH ROW EXECUTE FUNCTION ml.crm_pelo_fim();

-- O preço que o Jean combinou: ela é a fonte, e a Central só mostra. Com mais de um valor, ou por unidade, não dá para dizer o do mês.
CREATE OR REPLACE FUNCTION ml.crm_preco(p_hmac text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT CASE WHEN cardinality(p.valores) = 1 AND COALESCE(p.combinado, '') !~* 'por unidade'
                THEN jsonb_strip_nulls(jsonb_build_object('valor', p.valores[1], 'plano', p.plano)) END
    FROM ml.precos_aprovados p JOIN ml.contatos k ON k.id = p.contato_id
    WHERE k.numero_hmac = p_hmac AND k.marca = 'rxsync' AND p.retirado_em IS NULL
      AND COALESCE(p.vale_ate, CASE WHEN p.prazo_a_confirmar THEN (p.criado_em AT TIME ZONE 'America/Sao_Paulo')::date + 60 END, 'infinity'::date) >= (now() AT TIME ZONE 'America/Sao_Paulo')::date
    ORDER BY p.criado_em DESC, p.id DESC LIMIT 1), '{"valor": null}'::jsonb);
$fn$;
COMMENT ON FUNCTION ml.crm_preco(text) IS 'O preço por mês que o Jean combinou com esta pessoa e que ainda vale, para o crm.preco (DEC-580); valor nulo quando não há um, ou quando não dá para dizer qual é o do mês.';
REVOKE ALL ON FUNCTION ml.crm_preco(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_anotar_preco(p_contato bigint, p_carga boolean DEFAULT false)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_pessoa bigint;
BEGIN
  IF NOT ml.crm_ligado('veio') THEN RETURN; END IF;
  BEGIN
    v_pessoa := ml.crm_pessoa(p_contato, p_carga);
    -- Um pendente ainda não montado já leva o preço de agora.
    INSERT INTO ml.crm_fila (pessoa_id, tipo, carga) SELECT v_pessoa, 'crm.preco', p_carga
    WHERE v_pessoa IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = v_pessoa AND f.tipo = 'crm.preco' AND f.estado = 'pendente' AND f.corpo IS NULL);
  EXCEPTION WHEN others THEN
    RAISE WARNING 'o preço para o CRM da RXSync falhou (%); o preço ficou (DEC-580)', SQLSTATE;
  END;
END
$fn$;
COMMENT ON FUNCTION ml.crm_anotar_preco(bigint, boolean) IS 'Põe o crm.preco na fila; o valor é lido na hora de mandar (DEC-580).';
REVOKE ALL ON FUNCTION ml.crm_anotar_preco(bigint, boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_pelo_preco()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.crm_anotar_preco(NEW.contato_id);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pelo_preco() IS 'Gatilho da ml.precos_aprovados (DEC-580): o preço combinado, corrigido ou retirado vai ao CRM da RXSync.';
REVOKE ALL ON FUNCTION ml.crm_pelo_preco() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_pelo_preco ON ml.precos_aprovados;
CREATE TRIGGER zz_crm_pelo_preco AFTER INSERT OR UPDATE OF retirado_em, valores, vale_ate ON ml.precos_aprovados FOR EACH ROW EXECUTE FUNCTION ml.crm_pelo_preco();

-- ---------- 4. O que cada evento leva ----------
CREATE OR REPLACE FUNCTION ml.crm_hora(p timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT to_char(p AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS"-03:00"'); $fn$;
COMMENT ON FUNCTION ml.crm_hora(timestamptz) IS 'A hora no formato do contrato, no fuso de Brasília (DEC-580).';
REVOKE ALL ON FUNCTION ml.crm_hora(timestamptz) FROM PUBLIC;

-- O registro da pessoa (crm.contato): o único com o nome e o telefone.
CREATE OR REPLACE FUNCTION ml.crm_corpo_do_registro(p_pessoa bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p ml.crm_pessoas; k ml.contatos; v_origem text; v_base text; v_det text; v_clinica text; v_cidade text; v_nicho text; v_ref text; v_junto text; v_em timestamptz; o record;
BEGIN
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = p_pessoa;
  SELECT * INTO k FROM ml.contatos WHERE id = p.contato_id;
  IF k.id IS NULL THEN RETURN NULL; END IF;
  SELECT x.evento, x.consentimento INTO o FROM ml.origens_do_contato x JOIN ml.contatos c ON c.id = x.contato_id
  WHERE c.numero_hmac = p.numero_hmac AND c.marca = 'rxsync' ORDER BY x.em, x.id LIMIT 1;
  IF p.quem = 'procurada' THEN
    v_origem := 'procurada'; v_base := 'legitimo_interesse';
    v_det := CASE WHEN k.origem LIKE 'indicacao%' THEN 'indicacao' WHEN k.origem = 'pesquisa' THEN 'google' END;
  ELSE
    v_origem := CASE WHEN o.evento = 'formulario.enviado' OR k.origem = 'pedido_demonstracao' THEN 'demonstracao' WHEN o.evento = 'mini_teste.concluido' THEN 'teste_ao_vivo'
      WHEN o.evento LIKE 'ficha.%' OR k.origem = 'cliente' THEN 'cadastro' WHEN o.evento = 'chat.iniciado' THEN 'chat' WHEN o.evento IS NOT NULL OR k.origem = 'site' THEN 'site'
      WHEN k.origem = 'indicacao_terceiro' THEN 'indicacao' ELSE 'escreveu_primeiro' END;
    v_base := CASE WHEN k.origem = 'cliente' THEN 'contrato' WHEN o.consentimento THEN 'consentimento' ELSE 'pedido_do_titular' END;
    v_det := CASE v_origem WHEN 'indicacao' THEN 'indicacao' WHEN 'escreveu_primeiro' THEN NULL ELSE 'site' END;
  END IF;
  SELECT e.nome INTO v_clinica FROM ml.pessoas x JOIN ml.empresas e ON e.id = x.empresa_id WHERE x.id = k.pessoa_id AND COALESCE(x.empresa_negocio, 'rxsync') = 'rxsync';
  SELECT l.cidade, ml.crm_especialidade(l.nicho), COALESCE(v_clinica, l.nome) INTO v_cidade, v_nicho, v_clinica FROM ml.leads l WHERE l.numero_hmac = p.numero_hmac AND l.negocio = 'rxsync';
  IF NOT FOUND THEN v_clinica := COALESCE((SELECT e.nome FROM ml.pessoas x JOIN ml.empresas e ON e.id = x.empresa_id WHERE x.id = k.pessoa_id AND COALESCE(x.empresa_negocio, 'rxsync') = 'rxsync'),
                                           CASE WHEN k.tipo = 'empresa' THEN k.nome END); END IF;
  -- O código que a RXSync mandou, só deste número. O que já é de outra pessoa registrada não vai: a RXSync devolveria o LEAD- da outra.
  SELECT u.ref INTO v_ref FROM ml.contatos x CROSS JOIN LATERAL (VALUES (x.ref_externa, 1), (x.ref_clinica, 2)) u(ref, ordem)
  WHERE x.numero_hmac = p.numero_hmac AND x.marca = 'rxsync' AND x.esquecido_em IS NULL AND u.ref IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM ml.contatos y JOIN ml.crm_pessoas q ON q.numero_hmac = y.numero_hmac AND q.id <> p.id
                    WHERE y.marca = 'rxsync' AND u.ref IN (y.ref_externa, y.ref_clinica) AND (q.lead IS NOT NULL OR q.id < p.id))
  ORDER BY u.ordem, x.id DESC LIMIT 1;
  -- A outra pessoa da mesma clínica, só na certeza (DEC-570): a conta do dinheiro usa só a primeira.
  SELECT q.lead INTO v_junto FROM ml.contatos_da_clinica(k.id) c JOIN ml.contatos y ON y.id = c.contato_id JOIN ml.crm_pessoas q ON q.numero_hmac = y.numero_hmac
  WHERE c.certeza = 'sim' AND q.id <> p.id AND q.estado = 'registrada' AND ml.mesma_clinica(k.id, y.id) = 'sim' ORDER BY q.id LIMIT 1;
  v_em := COALESCE((SELECT min(COALESCE(m.enviada_em, m.criada_em)) FROM ml.mensagens m JOIN ml.contatos x ON x.id = m.contato_id
                    WHERE x.numero_hmac = p.numero_hmac AND x.marca = 'rxsync' AND m.estado NOT IN ('na_fila', 'retida', 'descartada')), now());
  RETURN jsonb_build_object('versao', 1, 'tipo', 'crm.contato', 'evento_id', p.evento_id, 'ocorrido_em', ml.crm_hora(v_em),
    'pessoa', jsonb_build_object('telefone', k.numero, 'nome', CASE WHEN k.tipo = 'pessoa' THEN left(NULLIF(btrim(k.nome), ''), 120) END, 'clinica', left(NULLIF(btrim(v_clinica), ''), 120), 'cidade', v_cidade, 'especialidade', v_nicho),
    'dados', jsonb_build_object('origem', v_origem, 'origem_detalhe', v_det, 'base_legal', v_base, 'ref_externa', v_ref, 'junto_de', v_junto, 'carga', p.carga));
END
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_especialidade(p_nicho text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT left(NULLIF(btrim(replace(COALESCE(p_nicho, ''), '_', ' ')), ''), 60); $fn$;
COMMENT ON FUNCTION ml.crm_especialidade(text) IS 'A especialidade da clínica para o CRM da RXSync: o nicho da busca, por extenso (DEC-580).';
REVOKE ALL ON FUNCTION ml.crm_especialidade(text) FROM PUBLIC;
COMMENT ON FUNCTION ml.crm_corpo_do_registro(bigint) IS 'O corpo do crm.contato (DEC-580, trava 171): o telefone, o nome, a clínica, a cidade e a especialidade, com a origem, a base legal, o código que a RXSync já conhece e a outra pessoa da mesma clínica. Nunca a conversa nem o que foi pesquisado.';
REVOKE ALL ON FUNCTION ml.crm_corpo_do_registro(bigint) FROM PUBLIC;

-- A próxima ação, do que ela já tem marcado. Vazio: ela não tem nada marcado, e a RXSync fica com o que já tinha.
CREATE OR REPLACE FUNCTION ml.crm_proxima(p_pessoa bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p ml.crm_pessoas; r ml.relacoes; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; v_em timestamptz; v_gat text;
BEGIN
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = p_pessoa;
  IF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync' AND k.ativo AND (k.estado IN ('precisa_do_jean', 'quer_fechar') OR k.pausado_em IS NOT NULL)) THEN
    RETURN jsonb_build_object('acao', 'responder', 'dono', 'jean', 'em', v_hoje);
  END IF;
  SELECT x.* INTO r FROM ml.relacoes x JOIN ml.contatos k ON k.id = x.contato_id WHERE k.numero_hmac = p.numero_hmac AND x.tipo = 'venda_rxsync' ORDER BY x.id DESC LIMIT 1;
  IF r.fim = 'fim_dos_retornos' THEN RETURN jsonb_build_object('acao', 'voltar_a_falar', 'dono', 'jean', 'em', v_hoje); END IF;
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
COMMENT ON FUNCTION ml.crm_proxima(bigint) IS 'A próxima ação que ela já tem marcada com a pessoa (o retorno, a retomada, o que espera o Jean ou o dia de encerrar), no formato do contrato (DEC-580); vazio quando não há. Só lê: nada é marcado por aqui.';
REVOKE ALL ON FUNCTION ml.crm_proxima(bigint) FROM PUBLIC;

-- As mensagens seguidas da pessoa, até a próxima dela: foram só de um robô? Vale o que o 21 marcou (travas 80 e 129).
CREATE OR REPLACE FUNCTION ml.crm_so_robo(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT bool_or(m.automatica IS NOT NULL OR m.id = k.robo_ultima_entrada OR (k.so_robo_em IS NOT NULL AND k.robo_seguidas > 1 AND m.id <= k.robo_ultima_entrada))
           AND NOT bool_or(m.automatica IS NULL AND m.id > COALESCE(k.robo_ultima_entrada, 0))
    FROM ml.mensagens a JOIN ml.contatos k ON k.id = a.contato_id JOIN ml.mensagens m ON m.contato_id = a.contato_id AND m.direcao = 'entrada' AND m.id >= a.id
    WHERE a.id = p_mensagem AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = a.contato_id AND s.direcao = 'saida' AND s.estado = 'enviada' AND s.id > a.id AND s.id < m.id)), false);
$fn$;
COMMENT ON FUNCTION ml.crm_so_robo(bigint) IS 'Se quem respondeu, desta mensagem até a próxima dela, foi só um robô, pelo que o 21 marcou (DEC-580).';
REVOKE ALL ON FUNCTION ml.crm_so_robo(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_corpo(p_fila bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE f ml.crm_fila; p ml.crm_pessoas; v_env jsonb; v_o_que text; v_prox jsonb; v_feita bigint; v_motivo text; v_ultimo boolean; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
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
  v_ultimo := NOT EXISTS (SELECT 1 FROM ml.crm_fila y WHERE y.pessoa_id = p.id AND y.id > f.id AND y.tipo = 'crm.atividade');
  -- A próxima ação vai só no último fato, e nunca toma do Jean o que ele pegou para si.
  IF v_ultimo AND v_o_que NOT IN ('sem_interesse', 'fim_das_tentativas') AND p.versao IS NOT NULL AND (p.dono IS DISTINCT FROM 'jean' OR p.acao_id = p.passada_acao_id) THEN
    v_prox := ml.crm_proxima(p.id);
    IF v_o_que = 'passou_ao_jean' AND v_prox->>'dono' IS DISTINCT FROM 'jean' THEN v_prox := jsonb_build_object('acao', 'responder', 'dono', 'jean', 'em', v_hoje); END IF;
    IF v_prox IS NULL AND f.carga THEN v_prox := jsonb_build_object('acao', 'outra', 'dono', 'jean', 'em', v_hoje); END IF;
  END IF;
  -- A ação dela que já venceu e que esta mensagem fez, uma vez só.
  IF v_o_que = 'escreveu' AND NOT f.carga AND p.dono = 'maria' AND p.acao_em <= v_hoje AND NOT EXISTS (SELECT 1 FROM ml.crm_fila y WHERE y.pessoa_id = p.id AND y.tipo = 'crm.atividade' AND y.acao_id = p.acao_id) THEN
    v_feita := p.acao_id;
    UPDATE ml.crm_fila SET acao_id = v_feita WHERE id = f.id;
  END IF;
  -- A mesma ação que já está lá não ganha outro número; o "agora não" leva sempre, porque sem ela a RXSync tira a que havia.
  IF v_feita IS NULL AND v_o_que <> 'agora_nao' AND v_prox->>'acao' = p.acao AND v_prox->>'dono' = p.dono AND v_prox->>'em' = p.acao_em::text THEN v_prox := NULL; END IF;
  IF v_o_que = 'sem_interesse' THEN
    v_motivo := COALESCE((SELECT CASE r.motivo_perda WHEN 'preco' THEN 'preco' WHEN 'sem_orcamento' THEN 'preco' WHEN 'ja_tem_outro' THEN 'ja_tem_outro' WHEN 'nao_decide' THEN 'nao_e_o_publico' WHEN 'nao_atende' THEN 'nao_e_o_publico' END
                          FROM ml.relacoes r JOIN ml.contatos k ON k.id = r.contato_id WHERE k.numero_hmac = p.numero_hmac AND r.tipo = 'venda_rxsync' ORDER BY r.id DESC LIMIT 1), 'nao_quis');
  END IF;
  RETURN v_env || jsonb_build_object('dados', jsonb_strip_nulls(jsonb_build_object(
    'quem', CASE WHEN v_o_que IN ('escreveu', 'passou_ao_jean', 'fim_das_tentativas') THEN 'maria' ELSE 'pessoa' END, 'o_que', v_o_que, 'assunto', f.assunto,
    'tentativa', f.tentativa, 'tentativas_max', f.tentativas_max, 'acao_feita', v_feita, 'proxima', v_prox, 'motivo', v_motivo, 'versao_lida', p.versao, 'carga', f.carga)));
END
$fn$;
COMMENT ON FUNCTION ml.crm_corpo(bigint) IS 'O corpo do crm.atividade, do crm.adiada ou do crm.preco, montado uma vez, na primeira tentativa (DEC-580, trava 171): só códigos, datas e o preço combinado; nunca o nome, o telefone nem o texto. Vazio: não há mais o que contar.';
REVOKE ALL ON FUNCTION ml.crm_corpo(bigint) FROM PUBLIC;

-- ---------- 5. O retrato ----------
CREATE OR REPLACE FUNCTION ml.crm_conhecido(r jsonb)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(CASE r->>'relacao' WHEN 'lead' THEN r->>'etapa_codigo' IN ('perdido', 'fechando', 'teste', 'conversa', 'chegou', 'procurado')
                                     WHEN 'cliente' THEN r->>'etapa_codigo' IN ('em_dia', 'atrasada', 'suspensa', 'pausada', 'congelada', 'saindo') END, false)
    AND COALESCE(r->>'dono' IN ('maria', 'jean'), r->>'dono' IS NULL)
    AND COALESCE(r->>'acao' IN ('abrir', 'responder', 'retorno', 'mandar_link', 'ajudar_a_configurar', 'voltar_a_falar', 'conferir_pagamento', 'ligar', 'outra'), true);
$fn$;
COMMENT ON FUNCTION ml.crm_conhecido(jsonb) IS 'Se ela conhece os códigos do retrato (DEC-580, trava 171): o que não conhece vale "não sei", e nada sai por iniciativa dela.';
REVOKE ALL ON FUNCTION ml.crm_conhecido(jsonb) FROM PUBLIC;

-- A data que o Jean marcou na Central vira a do retorno que já existe, pela mesma função do "atualizar o CRM" (DEC-569): ela confere tudo,
-- não cria retorno, não solta quem está parado e não põe mensagem na fila.
CREATE OR REPLACE FUNCTION ml.crm_seguir_a_acao(p_pessoa bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p ml.crm_pessoas; r ml.relacoes;
BEGIN
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = p_pessoa;
  IF p.dono IS DISTINCT FROM 'maria' OR p.desconhecido OR p.acao_em IS NULL OR p.acao NOT IN ('retorno', 'voltar_a_falar', 'mandar_link', 'ajudar_a_configurar') THEN RETURN; END IF;
  SELECT x.* INTO r FROM ml.relacoes x JOIN ml.contatos k ON k.id = x.contato_id WHERE k.numero_hmac = p.numero_hmac AND x.tipo = 'venda_rxsync' ORDER BY x.id DESC LIMIT 1;
  IF NOT FOUND OR NOT r.aberta OR r.retornos_parados OR r.retornos_feitos >= ml.retornos_maximos(r.id) OR (r.retorno_em AT TIME ZONE 'America/Sao_Paulo')::date IS NOT DISTINCT FROM p.acao_em THEN RETURN; END IF;
  PERFORM ml.marcar_o_retorno(r.id, to_char(GREATEST(p.acao_em, (now() AT TIME ZONE 'America/Sao_Paulo')::date), 'YYYY-MM-DD'));
END
$fn$;
COMMENT ON FUNCTION ml.crm_seguir_a_acao(bigint) IS 'A data da próxima ação marcada pelo Jean na Central vira a data do retorno que ela já ia fazer (DEC-580, trava 171); sem retorno por vir, nada muda. Não escreve a ninguém.';
REVOKE ALL ON FUNCTION ml.crm_seguir_a_acao(bigint) FROM PUBLIC;

-- p_passei: a resposta a um fato em que ela mesma passou a pessoa ao Jean. p_de_fora: o retrato traz o que outro mudou.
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
    desconhecido = NOT ml.crm_conhecido(p_retrato), diferente_desde = NULL, recebido_em = now()
  WHERE id = p.id;
  -- O que ela mesma passou ao Jean volta a ser dela quando a conversa anda. O que ele muda ganha outro número, e é dele.
  IF p_passei THEN UPDATE ml.crm_pessoas SET passada_acao_id = acao_id WHERE id = p.id AND dono = 'jean'; END IF;
  SELECT x.acao_id IS DISTINCT FROM p.acao_id OR x.acao_em IS DISTINCT FROM p.acao_em OR x.dono IS DISTINCT FROM p.dono INTO v_mudou FROM ml.crm_pessoas x WHERE x.id = p.id;
  IF p_de_fora AND v_mudou THEN PERFORM ml.crm_seguir_a_acao(p.id); END IF;
  RETURN 'guardado';
END
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_dia(p text)
RETURNS date
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  RETURN CASE WHEN p ~ '^\d{4}-\d{2}-\d{2}$' THEN make_date(left(p, 4)::integer, substr(p, 6, 2)::integer, right(p, 2)::integer) END;
EXCEPTION WHEN others THEN RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_dia(text) IS 'O dia do contrato (AAAA-MM-DD), ou vazio quando não é um dia de verdade (DEC-580).';
REVOKE ALL ON FUNCTION ml.crm_dia(text) FROM PUBLIC;
COMMENT ON FUNCTION ml.crm_guardar_retrato(bigint, jsonb, boolean, boolean) IS 'Guarda o retrato inteiro que a RXSync respondeu, só se a versão for maior (DEC-580, trava 171); o que outro mudou na próxima ação passa à ml.crm_seguir_a_acao.';
REVOKE ALL ON FUNCTION ml.crm_guardar_retrato(bigint, jsonb, boolean, boolean) FROM PUBLIC;

-- O que o CRM segura: quem o Jean pegou para si, quem ele deu por perdido, quem saiu lá e o código desconhecido. Quem escreve é atendido.
CREATE OR REPLACE FUNCTION ml.crm_segura(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT ml.crm_ligado(p.quem) AND (p.estado IN ('saiu', 'a_sair') OR p.desconhecido OR p.etapa_codigo IS NOT DISTINCT FROM 'perdido'
                      OR (p.dono = 'jean' AND (p.acao_id IS NULL OR p.acao_id IS DISTINCT FROM p.passada_acao_id)))
                   FROM ml.contatos k JOIN ml.crm_pessoas p ON p.numero_hmac = k.numero_hmac WHERE k.id = p_contato AND k.marca = 'rxsync'), false);
$fn$;
COMMENT ON FUNCTION ml.crm_segura(bigint) IS 'Se o CRM da RXSync segura a iniciativa dela com esta pessoa (DEC-580, trava 171): o Jean cuida, está em perdidos, saiu ou o código é desconhecido. Só segura; nunca solta. Com a chave desligada, não segura nada.';
REVOKE ALL ON FUNCTION ml.crm_segura(bigint) FROM PUBLIC;

-- A porta de toda iniciativa com a RXSync (DEC-530) passa a olhar também o CRM; o resto é igual ao sql/279.
CREATE OR REPLACE FUNCTION ml.situacao_pronta(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT NOT ml.crm_segura(p_contato) AND (NOT ml.touch_point_ligado('rxsync.estado') OR ml.codigo_na_rxsync(p_contato) IS NULL
      OR EXISTS (SELECT 1 FROM ml.situacoes_rxsync s WHERE s.contato_id = p_contato
                   AND CASE WHEN s.consultada_em IS NULL THEN s.pedida_em <= now() - interval '15 minutes'
                            ELSE ml.situacao_vale(s.contato_id, s.consultada_em) END));
$fn$;
COMMENT ON FUNCTION ml.situacao_pronta(bigint) IS 'Se a iniciativa pode seguir: a RXSync respondeu há até 45 minutos, passaram 15 minutos sem resposta, não há código ou a pergunta está desligada (DEC-530, trava 162); e o CRM da RXSync não a segura (DEC-580, trava 171).';
REVOKE ALL ON FUNCTION ml.situacao_pronta(bigint) FROM PUBLIC;

-- O texto aprovado (DEC-531) entra na fila sem passar pela porta de cima: o que o CRM segura não entra.
CREATE OR REPLACE FUNCTION ml.crm_na_fila()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.estado = 'na_fila' AND NEW.direcao = 'saida' AND NEW.contato_id IS NOT NULL AND NEW.parte_de IS NULL AND ml.crm_segura(NEW.contato_id) THEN
    NEW.estado := 'descartada'; NEW.motivo := 'crm_segura';
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.crm_na_fila() IS 'Gatilho da ml.mensagens (DEC-580, trava 171): a vez da retomada e o texto aprovado a quem o CRM da RXSync segura saem da fila na hora em que entram. A resposta a quem escreveu e o recado do Jean não passam por aqui.';
REVOKE ALL ON FUNCTION ml.crm_na_fila() FROM PUBLIC;
DROP TRIGGER IF EXISTS zy_crm_na_fila ON ml.mensagens;
CREATE TRIGGER zy_crm_na_fila BEFORE INSERT OR UPDATE OF iniciativa ON ml.mensagens FOR EACH ROW WHEN (NEW.iniciativa = 'retomada') EXECUTE FUNCTION ml.crm_na_fila();

-- ---------- 6. O "pare" e o "esquecer" ----------
-- Tira daqui o retrato e a fila. O registro que saiu e ficou sem resposta pode ter chegado: a linha espera o código, só para apagar lá.
CREATE OR REPLACE FUNCTION ml.crm_apagar(p_hmac text, p_motivo text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  DELETE FROM ml.crm_fila f USING ml.crm_pessoas p WHERE p.id = f.pessoa_id AND p.numero_hmac = p_hmac;
  UPDATE ml.crm_pessoas SET estado = 'a_sair', motivo_saida = p_motivo, contato_id = NULL, proxima_em = now(), mudou_em = now()
  WHERE numero_hmac = p_hmac AND estado = 'a_registrar' AND corpo IS NOT NULL AND lead IS NULL AND COALESCE(ultimo_codigo, 0) NOT IN (401, 429, 503);
  DELETE FROM ml.crm_pessoas WHERE numero_hmac = p_hmac AND estado <> 'a_sair';
END
$fn$;
COMMENT ON FUNCTION ml.crm_apagar(text, text) IS 'O "pare" e o "esquecer" no CRM da RXSync (DEC-580, trava 171): apaga o retrato e a fila; o registro sem resposta fica só até a RXSync dizer o código, para o pessoa.saiu apagar lá também.';
REVOKE ALL ON FUNCTION ml.crm_apagar(text, text) FROM PUBLIC;

-- A quem avisar (DEC-279): também a RXSync, pelo código LEAD-, para quem ela procurou e não tem outro código.
CREATE OR REPLACE FUNCTION ml.alvos_da_saida(p_hmac text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(DISTINCT a.x), '[]') FROM (
    SELECT jsonb_build_object('marca', k.marca, 'ref_externa', k.ref_externa) AS x
    FROM ml.contatos k
    WHERE p_hmac IS NOT NULL AND k.numero_hmac = p_hmac AND k.ref_externa IS NOT NULL AND k.esquecido_em IS NULL
      AND ml.saida_ligada(k.marca)
    UNION ALL
    SELECT jsonb_build_object('marca', 'rxsync', 'ref_externa', p.lead) FROM ml.crm_pessoas p
    WHERE p_hmac IS NOT NULL AND p.numero_hmac = p_hmac AND p.lead IS NOT NULL AND p.estado <> 'saiu') a;
$fn$;
COMMENT ON FUNCTION ml.alvos_da_saida(text) IS 'As marcas de origem do número com o código do negócio, só as que têm a saída ligada (DEC-279, trava 93), e o código LEAD- de quem está no CRM da RXSync, sempre (DEC-580, trava 171): com a saída desligada, ele espera na fila.';
REVOKE ALL ON FUNCTION ml.alvos_da_saida(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_do_pare()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.crm_apagar(NEW.numero_hmac, 'pare');
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_do_pare() IS 'Gatilho da ml.bloqueios (DEC-580, trava 171): depois de o pessoa.saiu entrar na fila, apaga o que é do CRM da RXSync.';
REVOKE ALL ON FUNCTION ml.crm_do_pare() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_do_pare ON ml.bloqueios;
CREATE TRIGGER zz_crm_do_pare AFTER INSERT ON ml.bloqueios FOR EACH ROW EXECUTE FUNCTION ml.crm_do_pare();

-- O "esquecer" (do Jean ou do negócio), a limpeza dos 6 meses e o número da lista "não responde": sem contato, nada do CRM fica.
CREATE OR REPLACE FUNCTION ml.crm_do_esquecer()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF OLD.marca <> 'rxsync' THEN RETURN NULL; END IF;
  -- O número trocado (DEC-446) leva a linha junto: a pessoa é a mesma.
  IF TG_OP = 'UPDATE' AND NEW.numero_hmac <> OLD.numero_hmac AND NOT EXISTS (SELECT 1 FROM ml.crm_pessoas p WHERE p.numero_hmac = NEW.numero_hmac) THEN
    UPDATE ml.crm_pessoas SET numero_hmac = NEW.numero_hmac WHERE numero_hmac = OLD.numero_hmac AND contato_id = NEW.id;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = OLD.numero_hmac AND x.marca = 'rxsync' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL) THEN
    PERFORM ml.crm_apagar(OLD.numero_hmac, 'esquecer');
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_do_esquecer() IS 'Gatilho da ml.contatos (DEC-580, trava 171): quando o último contato da pessoa na RXSync sai, o retrato e a fila dela saem junto; o número trocado leva a linha.';
REVOKE ALL ON FUNCTION ml.crm_do_esquecer() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_crm_do_esquecer ON ml.contatos;
CREATE TRIGGER zz_crm_do_esquecer AFTER DELETE OR UPDATE OF esquecido_em, apagado_em, numero_hmac ON ml.contatos FOR EACH ROW EXECUTE FUNCTION ml.crm_do_esquecer();

-- Com o CRM ligado, o mesmo fato vai só pelo crm.atividade: o lead.atualizado do 96 para (o resto é igual ao sql/180).
CREATE OR REPLACE FUNCTION ml.enfileirar_lead(p_contato bigint, p_estado text, p_quando timestamptz)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := 0;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.lead') OR NOT ml.lead_da_rxsync(p_contato) OR ml.crm_ligado('veio') THEN RETURN 0; END IF;
  BEGIN
    INSERT INTO ml.leads_negocio (marca, contato_id, estado_lead, ref_externa, ocorrido_em)
    SELECT 'rxsync', k.id, p_estado, k.ref_externa, LEAST(COALESCE(p_quando, now()), now())
    FROM ml.contatos k WHERE k.id = p_contato
    ON CONFLICT (contato_id, estado_lead) DO NOTHING;
    GET DIAGNOSTICS n = ROW_COUNT;
  EXCEPTION WHEN others THEN
    RAISE WARNING 'a fila do lead.atualizado falhou (%); o resto ficou (DEC-396)', SQLSTATE;
  END;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.enfileirar_lead(bigint, text, timestamptz) IS 'Põe o lead.atualizado na fila, um por lead e estado, só com o rxsync.lead ligado e só do lead da RXSync; nunca quebra quem chamou (DEC-396, trava 113). Com o rxsync.crm ligado, não: o mesmo fato vai pelo crm.atividade (DEC-580).';
REVOKE ALL ON FUNCTION ml.enfileirar_lead(bigint, text, timestamptz) FROM PUBLIC;

-- ---------- 7. A ação que venceu e ela não pode fazer ----------
CREATE OR REPLACE FUNCTION ml.crm_por_que_nao(p_pessoa bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN g.parado THEN 'parar_tudo'
    WHEN k.numero_da_assistente_em IS NOT NULL THEN 'numero_da_assistente'
    WHEN k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL THEN 'segurada'
    WHEN g.retornos_pausados OR mi.pausada_pela IS NOT NULL OR mi.estado = 'pausada'
      OR (p.quem = 'procurada' AND NOT EXISTS (SELECT 1 FROM ml.cerca c WHERE c.id AND c.estado = 'ligada')) THEN 'prospeccao_pausada'
    WHEN ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'recesso'
    WHEN NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now()) THEN 'fora_do_horario'
    WHEN (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
          AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) >= 10 THEN 'limite_do_dia' END
  FROM ml.crm_pessoas p JOIN ml.contatos k ON k.id = p.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
  WHERE p.id = p_pessoa AND g.id;
$fn$;
COMMENT ON FUNCTION ml.crm_por_que_nao(bigint) IS 'O que hoje impede a iniciativa dela com esta pessoa, na lista do contrato (DEC-580); vazio quando nada disto impede. Só lê.';
REVOKE ALL ON FUNCTION ml.crm_por_que_nao(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_adiar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  INSERT INTO ml.crm_fila (pessoa_id, tipo, acao_id, motivo)
  SELECT p.id, 'crm.adiada', p.acao_id, x.m
  FROM ml.crm_pessoas p CROSS JOIN LATERAL (SELECT ml.crm_por_que_nao(p.id) AS m) x
  WHERE p.estado = 'registrada' AND p.dono = 'maria' AND p.acao_id IS NOT NULL AND p.acao <> 'outra' AND p.acao_em <= (now() AT TIME ZONE 'America/Sao_Paulo')::date AND ml.crm_ligado(p.quem) AND x.m IS NOT NULL
    -- Com um fato dela ainda por contar, a ação já pode estar feita.
    AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = p.id AND (f.estado = 'pendente' OR (f.tipo = 'crm.atividade' AND f.acao_id = p.acao_id)))
  ON CONFLICT (acao_id, motivo) WHERE tipo = 'crm.adiada' DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.crm_adiar() IS 'A ação dela que venceu e que uma trava segura vira o crm.adiada, uma vez por ação e motivo (DEC-580): nada é escrito à pessoa.';
REVOKE ALL ON FUNCTION ml.crm_adiar() FROM PUBLIC;

-- ---------- 8. O envio ----------
-- O aviso da falha que continua: no máximo um a cada 6 horas, sem dado de pessoa.
CREATE OR REPLACE FUNCTION ml.crm_alerta()
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.crm_estado; v_desde timestamptz; n_erro integer; n_presa integer; n_recusada integer; n_cod integer; n_dif integer; v text[] := '{}';
BEGIN
  SELECT * INTO e FROM ml.crm_estado WHERE id FOR UPDATE;
  IF e.avisado_em > now() - interval '6 hours' THEN RETURN NULL; END IF;
  v_desde := COALESCE(e.avisado_em, '-infinity');
  SELECT count(*) INTO n_erro FROM (SELECT 1 FROM ml.crm_fila WHERE estado IN ('erro', 'desistiu') AND terminada_em > v_desde UNION ALL SELECT 1 FROM ml.crm_pessoas WHERE estado = 'erro' AND mudou_em > v_desde) x;
  SELECT count(*) INTO n_recusada FROM ml.crm_pessoas WHERE estado = 'recusada' AND mudou_em > v_desde;
  -- O "não chamar" da Central que não achou uma pessoa só aqui: vai com o código LEAD-, que é da RXSync, para o Jean resolver (DEC-581).
  IF EXISTS (SELECT 1 FROM ml.api_eventos ev WHERE ev.tipo = 'crm.saiu' AND ev.estado = 'precisa_do_jean' AND ev.trabalhado_em > v_desde) THEN
    v := v || ('um "não chamar" da Central não foi aplicado aqui (' || (SELECT string_agg(ev.ref_externa, ', ' ORDER BY ev.id) FROM ml.api_eventos ev WHERE ev.tipo = 'crm.saiu' AND ev.estado = 'precisa_do_jean' AND ev.trabalhado_em > v_desde) || ')');
  END IF;
  -- 6 tentativas dão meia hora de espera: a queda curta não chega aqui.
  SELECT count(*) INTO n_presa FROM (SELECT 1 FROM ml.crm_fila f JOIN ml.crm_pessoas p ON p.id = f.pessoa_id WHERE f.estado = 'pendente' AND f.tentativas >= 6 AND ml.crm_ligado(p.quem)
    UNION ALL SELECT 1 FROM ml.crm_pessoas WHERE estado IN ('a_registrar', 'a_sair') AND tentativas >= 6 AND (estado = 'a_sair' OR ml.crm_ligado(quem))) x;
  SELECT count(*) FILTER (WHERE desconhecido AND recebido_em > v_desde), count(*) FILTER (WHERE diferente_desde < now() - interval '20 hours') INTO n_cod, n_dif FROM ml.crm_pessoas WHERE estado = 'registrada';
  IF n_erro > 0 THEN v := v || (n_erro || ' recusado(s) pelo contrato ou sem entrega em 7 dias'); END IF;
  IF n_recusada > 0 THEN v := v || (n_recusada || ' pessoa(s) recusada(s): a chave crm_procurados da RXSync está desligada'); END IF;
  IF n_presa > 0 THEN v := v || (n_presa || ' esperando há mais de meia hora: a RXSync não responde, está desligada ou recusa a chave'); END IF;
  IF n_cod > 0 THEN v := v || (n_cod || ' com um código que ela não conhece'); END IF;
  IF n_dif > 0 THEN v := v || (n_dif || ' com versão diferente da RXSync há um dia'); END IF;
  IF e.leitura_falhas >= 6 THEN v := v || ('a agenda falhou ' || e.leitura_falhas || ' vezes seguidas'); END IF;
  IF cardinality(v) = 0 THEN RETURN NULL; END IF;
  UPDATE ml.crm_estado SET avisado_em = now() WHERE id;
  RETURN 'O CRM da RXSync não está em dia: ' || array_to_string(v, '; ') || ' (DEC-580).';
END
$fn$;
COMMENT ON FUNCTION ml.crm_alerta() IS 'O que o 63 e o 64 avisam, só quando a falha continua (DEC-580, trava 171): o recusado, o que está preso há mais de meia hora, o código desconhecido, a versão diferente, a agenda que não responde e o "não chamar" da Central que não foi aplicado, com o código LEAD-; no máximo um aviso a cada 6 horas, sem dado de pessoa.';
REVOKE ALL ON FUNCTION ml.crm_alerta() FROM PUBLIC;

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
COMMENT ON FUNCTION ml.crm_a_enviar(integer, text) IS 'Workflow 63 (DEC-580, trava 171): os registros e os fatos da vez, um por pessoa, em ordem, com o corpo pronto e a próxima tentativa já marcada (1, 2, 4... até 60 minutos); limpa o que venceu. Com as chaves desligadas, só sai o que apaga alguém lá.';
REVOKE ALL ON FUNCTION ml.crm_a_enviar(integer, text) FROM PUBLIC;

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
    -- A ação que nasceu com o registro (a "decidir o próximo passo" da carga) não é escolha do Jean: ela pode trocar pela que já tem marcada.
    PERFORM ml.crm_guardar_retrato(p.id, p_corpo->'retrato', true, COALESCE((p_corpo->>'novo') = 'true', p.carga AND p_corpo->'retrato'->>'acao' = 'outra'));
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
  END IF;
  UPDATE ml.crm_fila SET estado = 'erro', corpo = NULL, ultimo_codigo = v_cod, terminada_em = now() WHERE id = f.id;
  RETURN 'erro';
END
$fn$;
COMMENT ON FUNCTION ml.crm_resultado(text, integer, jsonb) IS 'O que fazer com cada resposta da RXSync, pelo contrato (DEC-580, trava 171): 2xx e o 409 versao_velha terminam e guardam o retrato; sem resposta, 401, 429 e 5xx tentam de novo; 404 registra a pessoa e repete uma vez; 403 procurados_desligado espera a carga; 410 apaga e nunca mais manda; o resto é erro.';
REVOKE ALL ON FUNCTION ml.crm_resultado(text, integer, jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_resultados(p_lista jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x jsonb; v text; v_todos boolean := true;
BEGIN
  FOR x IN SELECT e FROM jsonb_array_elements(COALESCE(p_lista, '[]')) e LOOP
    v := ml.crm_resultado(x->>'id', (x->>'codigo')::integer, x->'corpo');
    v_todos := v_todos AND v IN ('entregue', 'saiu', 'nada', 'registrar');
  END LOOP;
  -- "bem": tudo foi entregue nesta rodada. Só ele conta como sucesso para fechar uma falha aberta.
  RETURN jsonb_build_object('bem', v_todos, 'alerta', ml.crm_alerta());
END
$fn$;
COMMENT ON FUNCTION ml.crm_resultados(jsonb) IS 'Workflow 63: grava as respostas da rodada e devolve {bem, alerta} (DEC-580).';
REVOKE ALL ON FUNCTION ml.crm_resultados(jsonb) FROM PUBLIC;

-- ---------- 9. O "atualizar o CRM" inteiro ----------
-- O sql/315 (a data do retorno e o preço combinado) e o sql/319 (a mesma empresa com a palavra do Jean) recriam a mesma função, cada um a partir
-- da versão de antes: o que roda por último apagaria o do outro. Esta tem os dois, em qualquer ordem de Merge deles.
CREATE OR REPLACE FUNCTION ml.comando_atualizar_crm(p_pedido jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao   text := lower(btrim(COALESCE(p_pedido->>'acao', '')));
  v_tipo   text;
  v_ids    bigint[];
  v_pes    ml.pessoas;
  v_outra  ml.pessoas;
  r        ml.relacoes;
  v_etapa  text;
  v_motivo text;
  v_data   timestamptz;
  v_txt    text;
  v_rec    text;
  v_emp    bigint;
  v_vel    bigint;
  v_lista  text[];
  v_falta  text;
  v_n      integer;
  v_certo  boolean;
  v_dtxt   text;
  -- Acha uma pessoa pelo id que o Jean escolheu ou pelo nome e o final; devolve os ids achados.
BEGIN
  IF v_acao NOT IN ('etapa', 'proximo_passo', 'nota', 'parar_retornos', 'voltar_retornos', 'pausar_todos', 'voltar_todos',
                    'mesma_empresa', 'mudar_retorno') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'acao_invalida');
  END IF;

  -- Todos os retornos param ou voltam (DEC-185): sem pessoa.
  IF v_acao IN ('pausar_todos', 'voltar_todos') THEN
    UPDATE ml.estado_geral SET retornos_pausados = (v_acao = 'pausar_todos');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  -- O tipo, se o Jean disse o negócio.
  IF NULLIF(btrim(COALESCE(p_pedido->>'negocio', '')), '') IS NOT NULL THEN
    v_tipo := ml.tipo_pelo_nome(p_pedido->>'negocio');
    IF v_tipo IS NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'negocio_invalido'); END IF;
  END IF;

  -- A pessoa: pelo id escolhido, ou pelo nome (e o final do número).
  IF COALESCE(p_pedido->>'pessoa_id', '') ~ '^[0-9]{1,18}$' THEN
    v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'pessoa_id')::bigint);
    v_certo := true;
  ELSE
    SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
    FROM ml.achar_pessoas(p_pedido->>'pessoa', NULLIF(regexp_replace(COALESCE(p_pedido->>'final', ''), '\D', '', 'g'), ''), v_tipo) a;
    v_ids := COALESCE(v_ids, '{}');
  END IF;
  IF cardinality(v_ids) = 0 THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'pessoa_nao_achada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_achada', 'acao', v_acao, 'candidatos', '[]'::jsonb);
  ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
    -- Mais de uma, ou uma só por um pedaço do nome: não grava e pergunta qual.
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_pessoa');
    RETURN jsonb_build_object('ok', false, 'motivo', 'qual_pessoa', 'acao', v_acao, 'candidatos', ml.candidatos_crm(v_ids[1:5]));
  END IF;
  SELECT * INTO v_pes FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;

  -- A nota é da pessoa, não da relação.
  IF v_acao = 'nota' THEN
    v_rec := ml.anotar_nota(v_pes.id, 'jean', p_pedido->>'nota');
    IF v_rec = 'ja_era' THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'ja_era', true);
    END IF;
    IF v_rec IS NOT NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, v_rec); END IF;
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES (v_pes.id, 'jean', 'jean_contou', 'O Jean anotou uma nota');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- "A A e a B são a mesma empresa" (DEC-188: o Jean dá a certeza).
  IF v_acao = 'mesma_empresa' THEN
    IF COALESCE(p_pedido->>'outra_id', '') ~ '^[0-9]{1,18}$' THEN
      v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'outra_id')::bigint);
      v_certo := true;
    ELSE
      SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
      FROM ml.achar_pessoas(p_pedido->>'outra', NULLIF(regexp_replace(COALESCE(p_pedido->>'outra_final', ''), '\D', '', 'g'), ''), NULL) a
      WHERE a.id <> v_pes.id;
      v_ids := COALESCE(v_ids, '{}');
    END IF;
    v_ids := array_remove(v_ids, v_pes.id);
    IF cardinality(v_ids) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'outra_nao_achada');
      RETURN jsonb_build_object('ok', false, 'motivo', 'outra_nao_achada', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', '[]'::jsonb);
    ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_outra');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_outra', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', ml.candidatos_crm(v_ids[1:5]));
    END IF;
    SELECT * INTO v_outra FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;
    IF v_pes.empresa_id IS NOT NULL AND v_pes.empresa_id = v_outra.empresa_id THEN
      -- Já eram, pela busca: agora com a palavra do Jean, que tira a dúvida da ml.mesma_clinica (DEC-574).
      INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto)
      SELECT u.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM' FROM unnest(ARRAY[v_pes.id, v_outra.id]) u(id)
      WHERE NOT EXISTS (SELECT 1 FROM ml.atividades a WHERE a.pessoa_id = u.id AND a.quem = 'jean' AND a.texto = 'O Jean contou: é a mesma empresa de outra pessoa do CRM');
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80), 'ja_era', true);
    END IF;
    v_emp := COALESCE(v_pes.empresa_id, v_outra.empresa_id);
    IF v_emp IS NULL THEN
      INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(p_pedido->>'empresa'), ''), v_pes.nome), 200)) RETURNING id INTO v_emp;
    END IF;
    -- As duas empresas viram uma: quem estava na outra vem para esta, e a outra sai, deixando o CNPJ, o site e o lugar
    -- que esta não tinha.
    v_vel := CASE WHEN v_outra.empresa_id IS DISTINCT FROM v_emp THEN v_outra.empresa_id
                  WHEN v_pes.empresa_id IS DISTINCT FROM v_emp THEN v_pes.empresa_id END;
    IF v_vel IS NOT NULL THEN
      UPDATE ml.pessoas SET empresa_id = v_emp WHERE empresa_id = v_vel;
      WITH velha AS (DELETE FROM ml.empresas WHERE id = v_vel RETURNING cnpj, site_dominio, place_id)
      UPDATE ml.empresas e SET cnpj = COALESCE(e.cnpj, velha.cnpj), site_dominio = COALESCE(e.site_dominio, velha.site_dominio),
        place_id = COALESCE(e.place_id, velha.place_id)
      FROM velha WHERE e.id = v_emp;
    END IF;
    -- O negócio que o Jean disse vai junto (DEC-393); sem ele, o que a empresa já tinha, e senão vazio.
    UPDATE ml.pessoas SET empresa_id = v_emp,
      empresa_negocio = COALESCE(CASE WHEN p_pedido->>'negocio' IN ('avx', 'rxsync') THEN p_pedido->>'negocio' END,
                                 v_pes.empresa_negocio, v_outra.empresa_negocio)
    WHERE id IN (v_pes.id, v_outra.id);
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES
      (v_pes.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM'),
      (v_outra.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80));
  END IF;

  -- A relação: a do tipo que o Jean disse; senão, a única de venda (ou a única que houver).
  IF v_tipo IS NULL THEN
    v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                     WHERE r2.pessoa_id = v_pes.id AND (t.funil OR v_acao IN ('parar_retornos', 'voltar_retornos', 'proximo_passo')) ORDER BY r2.id);
    IF cardinality(v_lista) > 1 AND v_acao IN ('parar_retornos', 'voltar_retornos', 'mudar_retorno') THEN
      v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                       WHERE r2.pessoa_id = v_pes.id AND t.retornos ORDER BY r2.id);
    END IF;
    IF cardinality(v_lista) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    ELSIF cardinality(v_lista) > 1 AND v_acao NOT IN ('parar_retornos', 'voltar_retornos') THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_negocio');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_negocio', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80),
        'candidatos', ml.candidatos_crm(ARRAY[v_pes.id]));
    END IF;
  ELSE
    v_lista := ARRAY[v_tipo];
  END IF;

  -- Parar ou voltar os retornos de uma pessoa: em todas as relações dela com retornos (ou na do negócio dito). Não
  -- bloqueia o número: se ela escrever, ela responde.
  IF v_acao IN ('parar_retornos', 'voltar_retornos') THEN
    -- A marca do Jean (DEC-385): o "parar" grava a data em parados_pelo_jean_em, que o robô nunca tira; o "voltar" tira
    -- a marca dele e a do robô.
    UPDATE ml.relacoes SET retornos_parados = (v_acao = 'parar_retornos'),
           parados_pelo_jean_em = CASE WHEN v_acao = 'parar_retornos' THEN now() END,
           parados_por_robo_em = CASE WHEN v_acao = 'parar_retornos' THEN parados_por_robo_em END
    WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista);
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    END IF;
    FOR r IN SELECT * FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista) LOOP
      PERFORM ml.ajustar_acompanhamento(r.id);
      INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
      VALUES (v_pes.id, r.id, 'jean', 'jean_contou', CASE WHEN v_acao = 'parar_retornos' THEN 'O Jean pediu: os retornos param' ELSE 'O Jean pediu: os retornos voltam' END);
    END LOOP;
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = v_lista[1] FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- A data do próximo retorno (DEC-569).
  IF v_acao = 'mudar_retorno' THEN
    RETURN ml.marcar_o_retorno(r.id, p_pedido->>'data') || jsonb_build_object('acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- O próximo passo do Jean (até 120 letras) e, se ele disse, a data.
  IF v_acao = 'proximo_passo' THEN
    v_txt := btrim(regexp_replace(COALESCE(p_pedido->>'passo', ''), '\s+', ' ', 'g'));
    IF v_txt = '' THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_passo'); END IF;
    IF length(v_txt) > 120 THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'passo_longo'); END IF;
    IF ml.nota_sensivel(v_txt) THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'nota_sensivel'); END IF;
    v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
    v_data := ml.data_do_jean(v_dtxt);
    -- A data que veio e não vale (ou já passou) não some calada: ela pergunta de novo.
    IF v_dtxt IS NOT NULL AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
      RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
    END IF;
    UPDATE ml.relacoes SET proximo_passo = v_txt, proximo_passo_em = (v_data AT TIME ZONE 'America/Sao_Paulo')::date WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) VALUES (v_pes.id, r.id, 'jean', 'jean_contou', left('Próximo passo do Jean: ' || v_txt, 200));
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo,
      'data', to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'));
  END IF;

  -- A etapa (DEC-185): só nos tipos com funil.
  IF NOT (SELECT funil FROM ml.tipos_crm WHERE chave = r.tipo) THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_funil');
  END IF;
  v_etapa := lower(btrim(COALESCE(p_pedido->>'etapa', '')));
  IF v_etapa NOT IN ('interessado', 'lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho', 'perdido', 'agora_nao') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'etapa_invalida');
  END IF;
  IF v_etapa = 'perdido' THEN
    v_motivo := lower(btrim(COALESCE(p_pedido->>'motivo', '')));
    IF v_motivo NOT IN ('sem_interesse', 'sem_resposta', 'sem_decisao', 'preco', 'ja_tem_outro', 'sem_orcamento', 'nao_decide',
                        'nao_atende', 'pediu_para_sair', 'outro') THEN
      v_motivo := 'outro';
    END IF;
  END IF;
  v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
  v_data := ml.data_do_jean(v_dtxt);
  IF v_dtxt IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao')
     AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    -- A data que veio e não vale, ou a reunião no passado: não grava calado (o Jean diz de novo).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;
  IF v_data IS NOT NULL AND v_etapa = 'agora_nao'
     AND ((v_data AT TIME ZONE 'America/Sao_Paulo')::date <= (now() AT TIME ZONE 'America/Sao_Paulo')::date
          OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150) THEN
    -- Até 5 meses, como a da conversa (DEC-181, DEC-189).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;

  UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'jean', atualizada_em = now(),
    -- O fim que veio do fim dos retornos sai: a etapa nova é do Jean.
    fim = NULL,
    reuniao_em = CASE WHEN v_etapa = 'reuniao_marcada' THEN COALESCE(v_data, reuniao_em) ELSE reuniao_em END,
    volta_em = CASE WHEN v_etapa = 'agora_nao' THEN (v_data AT TIME ZONE 'America/Sao_Paulo')::date END,
    -- A etapa dada pelo Jean recomeça a contagem dos retornos a partir de agora (DEC-186: a proposta enviada; o "agora
    -- não" com data, até a volta): reabrir uma relação parada nunca faz um retorno ou o fim sair na hora (trava 53).
    -- A data que ele tinha marcado para o retorno sai junto (DEC-569): vale a etapa nova.
    retorno_base_em = now(), retornos_feitos = 0, ultimo_retorno_em = NULL, retorno_marcado_em = NULL, retorno_marcado_no = NULL
  WHERE id = r.id;
  PERFORM ml.ajustar_acompanhamento(r.id);
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  VALUES (v_pes.id, r.id, 'jean', 'jean_contou', 'O Jean contou: ' || CASE v_etapa
      WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead' WHEN 'reuniao_marcada' THEN 'reunião marcada'
      WHEN 'reuniao_feita' THEN 'reunião feita' WHEN 'proposta_enviada' THEN 'proposta enviada' WHEN 'negociacao' THEN 'negociação'
      WHEN 'ganho' THEN 'fechou' WHEN 'perdido' THEN 'perdido (' || replace(v_motivo, '_', ' ') || ')' ELSE 'agora não' END
      || CASE WHEN v_data IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao') THEN ', ' || to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') ELSE '' END);
  PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo, 'etapa', v_etapa,
    'data', CASE WHEN v_etapa IN ('reuniao_marcada', 'agora_nao') THEN to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD') END);
END
$fn$;
COMMENT ON FUNCTION ml.comando_atualizar_crm(jsonb) IS 'Workflow 60 (DEC-185): o Jean conta e ela anota a etapa, o próximo passo, a reunião, a nota, os retornos parados ou voltando e a mesma empresa. Nunca manda mensagem e nunca cria pessoa; com nenhuma ou várias pessoas, devolve as achadas para ela perguntar qual (trava 53). A data do próximo retorno: DEC-569.';
REVOKE ALL ON FUNCTION ml.comando_atualizar_crm(jsonb) FROM PUBLIC;
