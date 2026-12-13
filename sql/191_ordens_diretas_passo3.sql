-- 191_ordens_diretas_passo3.sql — A Maria só conversa, passo 3 (o banco): a pergunta de até 3 opções vale só para a
-- resposta seguinte do Jean, por 15 minutos (trava 117); a entrada do que só protege no Projeto, a "Proteger" do 18
-- (DEC-411); e os consertos do revisor do passo 2 (o número sem o HMAC, o "esquecer" pelo primeiro nome e o "já está
-- assim" com o parar tudo ligado). DEC-415; docs/fluxo/conversa.md, seções 2.2, 2.3 e 6.
-- O que é: a tabela ml.perguntas_de_ordem (a última pergunta com opções do 17: só os itens do catálogo, sem texto do
--   Jean nem de terceiro) e as funções ml.guardar_pergunta_de_ordem e ml.tomar_pergunta_de_ordem; a
--   ml.ordens_diretas_pelo_jean (o touch point ligado pelo Jean, mesmo com o parar tudo ligado); a ml.cita_nome (o nome
--   inteiro ou o primeiro nome, como palavra inteira); a ml.guardar_ordem de novo (recusa o "pôr nos Números que ela
--   não responde" sem o numero_hmac; o "já está assim" vale com o parar tudo ligado); a ml.esquecer_contato de novo (o
--   registro da consulta livre e o das ordens diretas saem também pelo primeiro nome); e a ml.proteger_pelo_projeto, a
--   única escrita nova do 18, que só pausa uma missão, liga o parar tudo ou desliga um touch point do grupo direto,
--   com as ordens diretas ligadas, registrada e com o limite de 20 por hora (travas 116 e 119).
-- Quem usa: o 17 (a pergunta e a tradução pelo WhatsApp), o 18 (a "Proteger", pelo ml_leitura) e o 54 (o "esquecer").
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE FUNCTION.
-- Apaga dado: não (a pergunta tomada sai da tabela, que só guarda a última).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A última pergunta com opções que o 17 fez ao Jean (trava 117). Só os itens do catálogo, nunca a frase dele.
CREATE TABLE IF NOT EXISTS ml.perguntas_de_ordem (
  id        bigserial   PRIMARY KEY,
  opcoes    text[]      NOT NULL CHECK (cardinality(opcoes) BETWEEN 2 AND 3
                                        AND array_to_string(opcoes, ',') ~ '^[a-z_]{2,40}(,[a-z_]{2,40}){1,2}$'),
  criada_em timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.perguntas_de_ordem IS 'A última pergunta com até 3 opções que o 17 fez ao Jean (trava 117): a resposta vale só para ela, por 15 minutos, e a mensagem seguinte dele a tira daqui. Só os itens do catálogo.';
COMMENT ON COLUMN ml.perguntas_de_ordem.id IS 'O número da pergunta.';
COMMENT ON COLUMN ml.perguntas_de_ordem.opcoes IS 'Os itens do catálogo das ordens, na ordem das opções numeradas (2 ou 3).';
COMMENT ON COLUMN ml.perguntas_de_ordem.criada_em IS 'Quando ela perguntou (a resposta vale por 15 minutos).';

-- O 17, depois de a pergunta sair ao Jean: guarda a pergunta nova no lugar da de antes (só a última vale).
CREATE OR REPLACE FUNCTION ml.guardar_pergunta_de_ordem(p_opcoes jsonb)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text[];
BEGIN
  IF p_opcoes IS NULL OR jsonb_typeof(p_opcoes) <> 'array' THEN RETURN false; END IF;
  v := ARRAY(SELECT jsonb_array_elements_text(p_opcoes));
  IF cardinality(v) NOT BETWEEN 2 AND 3 OR array_to_string(v, ',') !~ '^[a-z_]{2,40}(,[a-z_]{2,40}){1,2}$' THEN RETURN false; END IF;
  DELETE FROM ml.perguntas_de_ordem;
  INSERT INTO ml.perguntas_de_ordem (opcoes) VALUES (v);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.guardar_pergunta_de_ordem(jsonb) IS 'Workflow 17: guarda a pergunta com até 3 opções que saiu ao Jean, no lugar da de antes (trava 117).';

-- O 17, a cada mensagem do Jean que vai à IA: tira a pergunta guardada e diz se ela ainda vale (até 15 minutos). A
-- resposta vale uma vez: a mensagem seguinte, respondendo ou não, encerra a pergunta. Sem pergunta, NULL.
CREATE OR REPLACE FUNCTION ml.tomar_pergunta_de_ordem()
RETURNS jsonb
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (DELETE FROM ml.perguntas_de_ordem RETURNING opcoes, criada_em)
  SELECT jsonb_build_object('opcoes', to_jsonb(t.opcoes), 'vale', t.criada_em > now() - interval '15 minutes')
  FROM t ORDER BY t.criada_em DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.tomar_pergunta_de_ordem() IS 'Workflow 17: tira a última pergunta com opções e diz se ela vale (até 15 minutos); a resposta vale só para ela, uma vez (trava 117).';

-- O geral.ordens_diretas ligado pelo Jean, mesmo com o parar tudo ligado (a ml.touch_point_ligado o dá como desligado
-- enquanto o parar tudo segura): é o que decide o "já está assim" e o número sem o HMAC.
CREATE OR REPLACE FUNCTION ml.ordens_diretas_pelo_jean()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.ordens_diretas'), false);
$fn$;
COMMENT ON FUNCTION ml.ordens_diretas_pelo_jean() IS 'Se o Jean ligou o geral.ordens_diretas, mesmo com o parar tudo ligado (o "já está assim" e o número sem o HMAC, sql/191).';

-- O nome da pessoa num texto do registro (trava 121): o nome inteiro em qualquer lugar, ou o primeiro nome como palavra
-- inteira (com 3 letras ou mais, para "Li" ou "Bia" de 2 letras não pegarem pedaço de outra palavra). Pode pegar a linha
-- de outra pessoa com o mesmo primeiro nome: no "esquecer", sai a mais, nunca a menos (o registro, não a pessoa).
CREATE OR REPLACE FUNCTION ml.cita_nome(p_texto text, p_nome text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN NULLIF(btrim(COALESCE(p_nome, '')), '') IS NULL OR p_texto IS NULL THEN false
    ELSE position(lower(btrim(p_nome)) IN lower(p_texto)) > 0
      OR (split_part(btrim(p_nome), ' ', 1) ~ '^[[:alpha:]]{3,40}$'
          -- O nome dela e o do Jean ficam de fora: "Maria, pausa a missão" não cita a contato Maria (S2 do PR #244).
          AND translate(lower(split_part(btrim(p_nome), ' ', 1)), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc')
              NOT IN ('maria', 'luisa', 'jean')
          AND lower(p_texto) ~ ('(^|[^[:alnum:]_])' || lower(split_part(btrim(p_nome), ' ', 1)) || '($|[^[:alnum:]_])'))
  END;
$fn$;
COMMENT ON FUNCTION ml.cita_nome(text, text) IS 'Se o texto cita a pessoa: o nome inteiro, ou o primeiro nome como palavra inteira (só letras, 3 ou mais; nunca Maria, Luísa nem Jean). O "esquecer" tira por ela o registro da consulta livre e o das ordens diretas (travas 119 e 121).';

-- A tradução no 17 (sql/190), com dois consertos do revisor: o número sem o HMAC e o "já está assim" com o parar tudo.
CREATE OR REPLACE FUNCTION ml.guardar_ordem(p_comando text, p_campos jsonb, p_frase text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c text := p_comando; k jsonb := COALESCE(p_campos, '{}'::jsonb); d jsonb; x jsonb; r jsonb; v_desfaz bigint; v_desfeito text;
BEGIN
  IF c = 'desfazer' THEN
    d := ml.desfazer_ultima_ordem();
    IF NOT COALESCE((d->>'ok')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'desfazer_' || COALESCE(d->>'motivo', 'nada_a_desfazer'), 'item', d->>'item');
    END IF;
    x := ml.comando_do_item(d->>'item', d->'campos');
    c := x->>'comando'; k := x->'campos'; v_desfaz := (d->>'desfaz')::bigint; v_desfeito := d->>'item_desfeito';
  END IF;
  IF c = 'esquecer' THEN RETURN ml.pedir_esquecer(k) || jsonb_build_object('direta', false, 'comando', c); END IF;
  -- O touch point confere antes, sem mudar (o ensaio da ml.pedir_mudar_touch_point): o que não muda não registra.
  IF c = 'mudar_touch_point' THEN
    BEGIN
      x := ml.mudar_touch_point(jsonb_build_object('acao', k->>'acao', 'nome', k->>'nome'));
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ensaio';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    IF NOT COALESCE((x->>'ok')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'touch_point_' || COALESCE(x->>'motivo', 'nao_deu'), 'comando', c, 'campos', k);
    END IF;
  END IF;
  -- O número da lista vai só pelo HMAC (trava 119): ligadas as ordens diretas, o "pôr nos Números que ela não responde"
  -- sem o numero_hmac é recusado (o 17 o calcula como o 16; sem ele, o registro e o "desfaz" não acham o número).
  IF ml.ordens_diretas_pelo_jean() AND ml.item_da_ordem(c, k) = 'nao_responder_incluir' AND COALESCE(k->>'numero_hmac', '') !~ '^[0-9a-f]{64}$' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_numero_hmac', 'item', 'nao_responder_incluir', 'comando', c);
  END IF;
  -- Já está assim (conversa.md, seção 2.2, passo 6): ela diz que já está, sem registrar nada e sem mudar o rótulo do
  -- número que já está na lista (o "esquecido a pedido" continua). Só com as ordens diretas ligadas pelo Jean, mesmo
  -- com o parar tudo ligado (sql/191: o "parar tudo" já ligado é dito, não vira ordem); desligadas, como hoje.
  IF ml.ordens_diretas_pelo_jean() AND (CASE ml.item_da_ordem(c, k)
      WHEN 'pausar_missao' THEN EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id::text = k->>'missao_id' AND m.estado = 'pausada')
      WHEN 'retomar_missao' THEN EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id::text = k->>'missao_id' AND m.estado = 'em_andamento')
      WHEN 'parar_tudo' THEN COALESCE((SELECT g.parado FROM ml.estado_geral g WHERE g.id), false)
      WHEN 'desligar_parar_tudo' THEN NOT COALESCE((SELECT g.parado FROM ml.estado_geral g WHERE g.id), false)
      WHEN 'nao_responder_incluir' THEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k->>'numero_hmac')
      WHEN 'nao_responder_tirar' THEN k ? 'numero_hmac' AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k->>'numero_hmac')
      ELSE false END) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_esta', 'item', ml.item_da_ordem(c, k), 'comando', c, 'campos', k);
  END IF;
  r := ml.registrar_ordem_direta(ml.item_da_ordem(c, k), k, p_frase, 'whatsapp', v_desfaz);
  IF COALESCE((r->>'direta')::boolean, false) THEN
    PERFORM ml.descartar_pendentes();
    RETURN jsonb_build_object('ok', true, 'direta', true, 'id', r->'id', 'comando', c, 'campos', k, 'desfaz', v_desfeito,
                              'desfazivel', COALESCE((ml.desfazer_ultima_ordem()->>'ok')::boolean, false));
  END IF;
  -- Desligado e fora do catálogo: a ordem pendente de sempre. O tipo que hoje roda direto só chega aqui ligado (a 21ª).
  RETURN ml.criar_ordem_pendente(c, k)
    || jsonb_build_object('direta', false, 'comando', c, 'campos', k, 'limite', r->>'motivo' = 'limite', 'desfaz', v_desfeito);
END
$fn$;
COMMENT ON FUNCTION ml.guardar_ordem(text, jsonb, text) IS 'Workflow 17: a ordem traduzida sai direta (o geral.ordens_diretas ligado, o grupo direto pelo catálogo, menos de 20 na hora) ou espera o "pode" como sempre; o "desfazer" vira o contrário da última ordem direta, com o grupo dele; ligadas, o "pôr nos Números que ela não responde" sem o HMAC é recusado, e o "já está assim" vale também com o parar tudo ligado (DEC-404, DEC-406, DEC-407, DEC-415; travas 116 e 119).';

-- O "esquecer" (a ml.esquecer_contato do sql/190, com o mesmo texto): o registro da consulta livre e o das ordens
-- diretas saem também pelo primeiro nome da pessoa (trava 121).
CREATE OR REPLACE FUNCTION ml.esquecer_contato(p_contato bigint, p_nao_responder boolean, p_agradecer boolean, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v jsonb; v_ids bigint[]; v_missoes bigint[]; v_lids text[]; v_lote bigint; v_final text; v_lista boolean := false;
BEGIN
  v := ml.ver_esquecer(p_contato);
  IF NOT (v->>'ok')::boolean THEN RETURN ml.recusar_comando('esquecer', NULL, v->>'motivo'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  v_ids := ARRAY(SELECT x.id FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.esquecido_em IS NULL ORDER BY x.id);
  -- Fica só o número embaralhado (e o resumo do e-mail), para a importação dos contatos antigos da AVX nunca trazer a
  -- pessoa de volta (DEC-331): de todas as marcas no "esquecer" do Jean; só da marca que pediu quando vem do
  -- pessoa.esquecer de um negócio (a ml.api_esquecer_pessoa marca isso na transação).
  INSERT INTO ml.esquecidos (numero_hmac, marca)
  SELECT DISTINCT h, COALESCE(NULLIF(current_setting('ml.esquecer_marca', true), ''), 'todas') FROM unnest(ARRAY[k.numero_hmac]
    || ARRAY(SELECT ml.marca_do_email(x.email) FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.email IS NOT NULL)) h
  ON CONFLICT DO NOTHING;
  v_missoes := ARRAY(SELECT DISTINCT x.missao_id FROM ml.contatos x WHERE x.id = ANY (v_ids));
  v_lids := ARRAY(SELECT x.lid_hmac FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.lid_hmac IS NOT NULL);
  v_final := NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4), '');
  -- O parecer que cita a pessoa sai inteiro (o texto pode ter o nome e o que ela disse); o Jean pode pedir outro.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado porque o Jean pediu para esquecer um contato desta missão (DEC-142).'
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) e
                WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$' AND (e->>'contato_id')::bigint = ANY (v_ids));
  -- O registro da consulta livre que cita a pessoa (na pergunta do Jean ou na consulta) sai junto (trava 121): pelo nome
  -- inteiro ou pelo primeiro nome, a palavra inteira (sql/191, ml.cita_nome).
  DELETE FROM ml.consultas_livres c
  WHERE EXISTS (SELECT 1 FROM (SELECT x.nome FROM ml.contatos x WHERE x.id = ANY (v_ids)
                              UNION SELECT p.nome FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac OR p.lid_hmac = ANY (v_lids)) n
                WHERE ml.cita_nome(c.pergunta, n.nome) OR ml.cita_nome(c.consulta, n.nome));
  -- O registro das ordens diretas que cita a pessoa (o contato, o número embaralhado ou o nome inteiro ou o primeiro
  -- nome, na frase ou nos campos)
  -- sai junto (trava 119): guarda até 30 dias e sai antes a pedido.
  DELETE FROM ml.ordens_diretas o
  WHERE (o.campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (o.campos->>'contato_id')::bigint = ANY (v_ids)
     OR o.campos->>'numero_hmac' = k.numero_hmac
     OR EXISTS (SELECT 1 FROM (SELECT x.nome FROM ml.contatos x WHERE x.id = ANY (v_ids)
                               UNION SELECT p.nome FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac OR p.lid_hmac = ANY (v_lids)) n
                WHERE ml.cita_nome(o.frase, n.nome) OR ml.cita_nome(o.campos::text, n.nome));
  -- As conversas, o combinado, os recados, as fichas e o teto, de todas as missões com o mesmo número; as mensagens de
  -- fora do mesmo número (que já não têm texto) e o que ele escreveu num grupo.
  DELETE FROM ml.mensagens WHERE contato_id = ANY (v_ids) OR (contato_id IS NULL AND numero_hmac = k.numero_hmac)
    OR (direcao = 'entrada' AND numero_hmac = k.numero_hmac);
  DELETE FROM ml.campos_extraidos WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.recados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.fichas_passagem WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.tetos_avisados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.sem_numero_avisados WHERE lid_hmac = ANY (v_lids);
  -- O CRM da pessoa (a pessoa, as relações, a linha do tempo) sai junto (DEC-142, DEC-181).
  DELETE FROM ml.pessoas WHERE numero_hmac = k.numero_hmac OR lid_hmac = ANY (v_lids);
  -- A ordem de esquecer usada não guarda mais nada da pessoa (o agradecimento, o final do número): só "feito".
  UPDATE ml.ordens_pendentes SET campos = '{"feito": true}'
  WHERE comando = 'esquecer' AND (campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (campos->>'contato_id')::bigint = ANY (v_ids);
  IF p_agradecer THEN
    -- Fica só o contato (o número, sem o resto), fora das conversas, até o agradecimento sair; a limpeza o apaga.
    DELETE FROM ml.contatos WHERE id = ANY (v_ids) AND id <> k.id;
    UPDATE ml.contatos SET ativo = false, apagado_em = now(), esquecido_em = now(), nome = 'esquecido a pedido do Jean',
      horario_atendimento = NULL, negocio_interesse = NULL WHERE id = k.id;
    INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em)
    VALUES (k.missao_id, 'agradecimento', true, now()) RETURNING id INTO v_lote;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
    VALUES (k.id, k.numero_hmac, v_lote, 'saida', p_mensagem, 'texto', 'na_fila');
  ELSE
    DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  END IF;
  -- A missão que ficou sem ninguém termina, fora a secretária e a permanente da marca (DEC-387), que nunca encerram.
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND NOT mi.permanente AND mi.estado <> 'encerrada'
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.missao_id = mi.id AND x.esquecido_em IS NULL);
  IF p_nao_responder AND v_final IS NOT NULL THEN
    INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (k.numero_hmac, v_final, 'esquecido a pedido')
    ON CONFLICT (numero_hmac) DO NOTHING;
    v_lista := true;
  END IF;
  PERFORM ml.anotar_comando('esquecer', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'apagados', v - 'ok' - 'nome' - 'contato_id' - 'tipo', 'nao_responder', v_lista, 'agradecer', p_agradecer);
END
$fn$;
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, e o CRM dela, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer (DEC-170, DEC-181); fica só o número embaralhado em ml.esquecidos, para a importação da AVX recusar (DEC-331). A permanente da marca não encerra quando fica vazia (DEC-387). O registro da consulta livre e o das ordens diretas que citam a pessoa (o nome inteiro ou o primeiro nome) saem junto (travas 119 e 121).';

-- A entrada do que só protege no Projeto (DEC-411, trava 116): a "Proteger" do 18, sem a aprovação do app, como a
-- "Segurar a conversa" (trava 104). Só três itens do catálogo, todos do grupo direto: pausar uma missão, ligar o parar
-- tudo e desligar um touch point (menos os da lista pode_ao_desligar, que pedem o "pode"). Qualquer outro item é
-- recusado e vai pelo comando dele, com a aprovação. Só com o geral.ordens_diretas ligado; cada ordem é registrada
-- (de "projeto"), conta no limite de 20 por hora e se desfaz pelo contrário, com o grupo dele (DEC-407).
CREATE OR REPLACE FUNCTION ml.proteger_pelo_projeto(p_item text, p_campos jsonb, p_frase text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  i text := lower(btrim(COALESCE(p_item, '')));
  k jsonb := CASE WHEN jsonb_typeof(p_campos) = 'object' THEN p_campos ELSE '{}'::jsonb END;
  v_missao bigint; v_nome text; r jsonb; g jsonb; x jsonb; v_feito boolean;
BEGIN
  IF i NOT IN ('pausar_missao', 'parar_tudo', 'desligar_touch_point') THEN
    RETURN ml.recusar_comando('proteger', NULL, 'nao_so_protege');
  END IF;
  IF NOT ml.ordens_diretas_pelo_jean() THEN RETURN ml.recusar_comando('proteger', NULL, 'desligado'); END IF;
  IF i = 'pausar_missao' THEN
    IF COALESCE(btrim(k->>'missao_id'), '') !~ '^[0-9]{1,18}$' THEN RETURN ml.recusar_comando('proteger', NULL, 'missao_invalida'); END IF;
    v_missao := btrim(k->>'missao_id')::bigint;
    IF NOT EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id = v_missao AND m.estado <> 'encerrada' AND NOT m.da_empresa) THEN
      RETURN ml.recusar_comando('proteger', v_missao, 'nao_achei');
    END IF;
    k := jsonb_build_object('missao_id', v_missao);
    IF EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id = v_missao AND m.estado = 'pausada') THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'ja_esta', 'item', i, 'missao_id', v_missao);
    END IF;
  ELSIF i = 'parar_tudo' THEN
    k := '{}'::jsonb;
    IF COALESCE((SELECT g0.parado FROM ml.estado_geral g0 WHERE g0.id), false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'ja_esta', 'item', i);
    END IF;
  ELSE
    v_nome := lower(btrim(COALESCE(k->>'nome', '')));
    IF v_nome !~ '^[a-z]{2,20}\.[a-z_]{2,40}$' THEN RETURN ml.recusar_comando('proteger', NULL, 'nome_invalido'); END IF;
    k := jsonb_build_object('nome', v_nome);
    -- O desligar que tira uma proteção (a saída do "pare", os avisos ao Jean) pede o "pode": vai pelo comando.
    IF ml.grupo_da_ordem(i, k) IS DISTINCT FROM 'direto' THEN RETURN ml.recusar_comando('proteger', NULL, 'pede_o_pode'); END IF;
    -- O ensaio, como na ml.guardar_ordem: o que não muda não registra.
    BEGIN
      x := ml.mudar_touch_point(jsonb_build_object('acao', 'desligar', 'nome', v_nome));
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ensaio';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    IF NOT COALESCE((x->>'ok')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', CASE WHEN x->>'motivo' = 'nada_muda' THEN 'ja_esta' ELSE 'touch_point_' || COALESCE(x->>'motivo', 'nao_deu') END,
                                'item', i, 'nome', v_nome);
    END IF;
  END IF;
  -- O registro e o limite (trava 119): com o parar tudo ligado, ou a 21ª da hora, vai pelo comando, com a aprovação.
  g := ml.registrar_ordem_direta(i, k, p_frase, 'projeto');
  IF NOT COALESCE((g->>'direta')::boolean, false) THEN
    RETURN ml.recusar_comando('proteger', v_missao, CASE g->>'motivo' WHEN 'limite' THEN 'limite_hora' WHEN 'desligado' THEN 'parar_tudo_ligado' ELSE 'pede_o_pode' END);
  END IF;
  r := CASE i
    WHEN 'pausar_missao' THEN ml.comando_pausar_missao(v_missao, 'pausar', NULL, ARRAY[]::bigint[], NULL)
    WHEN 'parar_tudo' THEN ml.parar_tudo(true)
    ELSE ml.mudar_touch_point(jsonb_build_object('acao', 'desligar', 'nome', v_nome)) END;
  v_feito := COALESCE((r->>'ok')::boolean, false);
  -- A que não mudou nada fica sem efeito e não se desfaz (ml.anotar_ordem_direta, trava 119).
  RETURN r || jsonb_build_object('item', i, 'ordem_direta', g->'id',
    'desfazivel', ml.anotar_ordem_direta(g->>'id', jsonb_build_object('feito', v_feito)),
    'para_desfazer', 'pedir o desfazer pelo WhatsApp, ou o comando contrário aqui, com a aprovação');
END
$fn$;
COMMENT ON FUNCTION ml.proteger_pelo_projeto(text, jsonb, text) IS 'O 18 (o Projeto, sem a aprovação do execute_workflow): só pausa uma missão, liga o parar tudo ou desliga um touch point do grupo direto, com o geral.ordens_diretas ligado; registra a ordem direta (de "projeto"), com o limite de 20 por hora; qualquer outro item é recusado (DEC-411, DEC-415; travas 116 e 119).';

REVOKE ALL ON FUNCTION ml.guardar_pergunta_de_ordem(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.tomar_pergunta_de_ordem() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.ordens_diretas_pelo_jean() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.cita_nome(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.guardar_ordem(text, jsonb, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.proteger_pelo_projeto(text, jsonb, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.proteger_pelo_projeto(text, jsonb, text) TO ml_leitura;
