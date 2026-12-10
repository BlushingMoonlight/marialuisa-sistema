-- 134: o lead novo dos sites e o Jean sem trava (DEC-346).
-- O que é: a segunda parte da decisão do Jean de 10/12/2026 (a Maria trabalha sozinha; o que o Jean manda ela faz, sem
-- trava contra ele; ficam os limites que protegem o terceiro por lei).
-- Quem usa: o 93 (o lead do site na hora, pela ml.chats_a_fazer), o 21 (a resposta, sem esperar o lead quente, e a
-- fila de balões cancelada quando o contato responde), o 22 (a fila: o recado do Jean sem as conferências de venda e
-- de saída; o aviso da retida com o motivo e o "pode"), o 17 (o "pode" que solta) e o 12 (soltar a mensagem e soltar
-- a conversa).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE, a regra das ordens só troca se faltar o tipo).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
-- O que entra:
--   - o lead novo do site (a ficha iniciada, o formulário, o mini teste) abre a conversa na hora, na janela, com
--     um aviso só ao Jean (o do lead novo): ml.abrir_retomada, ml.chats_a_fazer, ml.gravar_retomada;
--   - a resposta ao lead quente não espera mais 3 minutos (ml.esperar_o_lead_quente);
--   - quando o contato responde, os balões dela que ainda não saíram são cancelados e a resposta seguinte lê o que ele
--     disse (ml.baloes_saindo só para o recado do Jean, ml.tirar_respostas_na_fila); a correção que esperava o "pode"
--     dá lugar à resposta nova (nada de resposta em dobro);
--   - o recado do Jean e a mensagem que ele soltou saem como ele mandou (menos o "sou uma pessoa" e o emoji);
--   - a mensagem retida vai ao Jean com o motivo e o texto, e um "pode" na própria resposta a solta (a ordem
--     "soltar_mensagem"); a correção também (o "pode" aprova o lote, sem "aprovo o lote N");
--   - o comando 12 ganha "soltar_mensagem" e "soltar_conversa", separados de pausar a missão.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A mensagem que o Jean soltou
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS liberada_pelo_jean boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.mensagens.liberada_pelo_jean IS 'A mensagem retida que o Jean soltou (o "pode" no aviso, ou o comando 12, "soltar_mensagem"): sai como está, sem as conferências de venda e de saída, menos o "sou uma pessoa" e o emoji (DEC-346).';

-- A ordem "soltar_mensagem" espera o "pode" do Jean, como as outras (trava 29).
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.ordens_pendentes'::regclass AND conname = 'ordens_pendentes_comando_check'
                   AND pg_get_constraintdef(oid) LIKE '%soltar_mensagem%') THEN
    ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
    ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
      CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                         'desligar_parar_tudo','mudar_janela','esquecer','tirar_material','liberar_contato','mudar_touch_point',
                         'ok_do_jean','soltar_mensagem'));
  END IF;
END
$do$;

CREATE OR REPLACE FUNCTION ml.esperar_o_pode(p_comando text, p_campos jsonb)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- Uma de cada vez: dois 22 juntos (o de cada intervalo e o "Enviar agora") não criam duas ordens.
  PERFORM pg_advisory_xact_lock(hashtext('ml.ordens_pendentes'));
  -- O "pode" é sempre para o último aviso de mensagem retida: a ordem de uma retida anterior sai (a mensagem dela fica
  -- retida, e sai pelo Projeto), para o "pode" nunca soltar outra mensagem que não a do aviso que o Jean acabou de ler.
  IF p_comando = 'soltar_mensagem' THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE comando = 'soltar_mensagem' AND usada_em IS NULL AND NOT descartada;
  END IF;
  -- A ordem que já não tem o que fazer sai antes: a mensagem que já não está retida, o lote que já foi decidido.
  UPDATE ml.ordens_pendentes o SET descartada = true
  WHERE o.usada_em IS NULL AND NOT o.descartada
    AND ((o.comando = 'soltar_mensagem'
          AND NOT EXISTS (SELECT 1 FROM ml.mensagens x
                          WHERE (x.id = NULLIF(regexp_replace(COALESCE(o.campos->>'mensagem_id', ''), '[^0-9]', '', 'g'), '')::bigint
                                 OR x.parte_de = NULLIF(regexp_replace(COALESCE(o.campos->>'mensagem_id', ''), '[^0-9]', '', 'g'), '')::bigint)
                            AND x.estado = 'retida'))
      OR (o.comando = 'aprovar_lote'
          AND EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = NULLIF(regexp_replace(COALESCE(o.campos->>'lote_id', ''), '[^0-9]', '', 'g'), '')::bigint
                        AND (l.liberado OR l.recusado))));
  -- Uma ordem do Jean que ainda espera o "pode" vale mais: a dela não toma o lugar (o "pode" dele é para a dele).
  IF EXISTS (SELECT 1 FROM ml.ordens_pendentes o WHERE o.usada_em IS NULL AND NOT o.descartada AND o.expira_em > now()) THEN
    RETURN false;
  END IF;
  INSERT INTO ml.ordens_pendentes (comando, campos, expira_em) VALUES (p_comando, COALESCE(p_campos, '{}'),
          now() + CASE WHEN p_comando = 'soltar_mensagem' THEN interval '2 hours' ELSE interval '24 hours' END);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.esperar_o_pode(text, jsonb) IS 'O 22 e o 21: a mensagem retida (por 2 horas, e a ordem da retida anterior sai: o "pode" é do último aviso) ou a correção (por 24 horas) esperam o "pode" do Jean na própria resposta ao aviso, pela ordem pendente (trava 29); com outra ordem do Jean esperando, não; uma de cada vez (DEC-346).';
REVOKE ALL ON FUNCTION ml.esperar_o_pode(text, jsonb) FROM PUBLIC;

-- O que nem o Jean solta assim: os limites que protegem o terceiro (o "sou uma pessoa", DEC-033) e o tom (o emoji), a
-- conversa segurada (sai pelo "soltar_conversa"), a apresentação em dobro (a fila a retém de novo), o envio incerto ou
-- que falhou (pode já ter chegado: sairia em dobro) e o que ficou velho.
CREATE OR REPLACE FUNCTION ml.nao_se_solta(p_motivo text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_motivo, '') IN ('se_diz_humana', 'emoji', 'segurada', 'apresentacao_repetida', 'envio_incerto', 'falha_no_envio',
                                    'resposta_velha', 'iniciativa_velha', 'chamada_velha', 'parte_retida');
$fn$;
COMMENT ON FUNCTION ml.nao_se_solta(text) IS 'O motivo de retenção que nem o "pode" nem o "soltar_mensagem" soltam (DEC-346).';
REVOKE ALL ON FUNCTION ml.nao_se_solta(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.aviso_da_retida(p_mensagem bigint, p_motivo text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; k ml.contatos; v_cab bigint; v_txt text; v_msg text; v_pode boolean := false;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND THEN RETURN p_motivo; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  v_cab := COALESCE(m.parte_de, m.id);
  SELECT string_agg(x.texto, ' / ' ORDER BY x.id) INTO v_msg FROM ml.mensagens x WHERE x.id = v_cab OR x.parte_de = v_cab;
  -- O motivo em palavras de gente (DEC-346).
  v_txt := CASE p_motivo
    WHEN 'preco_fora_da_tabela' THEN 'porque citava um preço que não está na tabela nem no que você disse'
    WHEN 'desconto' THEN 'porque oferecia um desconto ou uma condição que você não disse'
    WHEN 'valor_na_avx' THEN 'porque dizia um valor da AVX'
    WHEN 'comissao_por_escrito' THEN 'porque falava de comissão por escrito'
    WHEN 'claim_proibido' THEN 'porque tinha uma frase que a marca não diz'
    WHEN 'promessa_de_resultado' THEN 'porque prometia um resultado com número'
    WHEN 'numero_sem_fonte' THEN 'porque citava um número sem fonte'
    WHEN 'fechar_ou_pagar' THEN 'porque falava de fechar ou de pagamento'
    WHEN 'se_diz_humana' THEN 'porque dizia que eu sou uma pessoa, e isso eu não digo'
    WHEN 'emoji' THEN 'porque tinha emoji'
    WHEN 'dado_do_jean' THEN 'porque tinha um dado seu'
    WHEN 'cnpj_ou_cpf' THEN 'porque tinha um CPF ou um CNPJ'
    WHEN 'cita_o_jean' THEN 'porque citava o seu nome numa conversa da marca'
    WHEN 'marcador' THEN 'porque tinha um campo por preencher'
    WHEN 'link_fora_do_arquivo' THEN 'porque tinha um link que não está no conhecimento'
    WHEN 'outra_marca' THEN 'porque falava de outra marca'
    WHEN 'nome_fora_do_dado' THEN 'porque tinha um nome que não está na conversa'
    WHEN 'nome_fora_do_em_nome_de' THEN 'porque tinha um nome que não está na conversa'
    WHEN 'data_fora_do_dado' THEN 'porque tinha uma data que não confere'
    WHEN 'apresentacao_repetida' THEN 'porque eu me apresentaria duas vezes'
    WHEN 'resposta_velha' THEN 'porque era o resto de uma resposta antiga'
    WHEN 'iniciativa_velha' THEN 'porque ficou mais de um dia na fila'
    WHEN 'chamada_velha' THEN 'porque ficou mais de um dia na fila'
    ELSE 'porque a conferência segurou (' || COALESCE(p_motivo, 'sem motivo') || ')' END;
  -- O "pode" solta o que pode sair: não o "sou uma pessoa" nem o emoji (os limites ficam), nem o que já ficou velho.
  IF NOT ml.nao_se_solta(p_motivo)
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND ml.nao_se_solta(x.motivo))
     AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida') THEN
    v_pode := ml.esperar_o_pode('soltar_mensagem', jsonb_build_object('missao_id', k.missao_id::text, 'mensagem_id', v_cab::text));
  END IF;
  RETURN 'para ' || COALESCE(ml.texto_do_aviso(k.nome, 80), 'um contato') || ', ' || v_txt
    || '. A mensagem era esta, ' || COALESCE(ml.texto_do_aviso(v_msg, 300), '(vazia)')
    || CASE WHEN v_pode THEN '. Se puder sair assim, me responda pode'
            WHEN ml.nao_se_solta(p_motivo) THEN '. Essa não sai assim'
            ELSE '. Pelo Projeto, ela sai com o comando de pausa, a ação soltar_mensagem, mensagem ' || v_cab END;
END
$fn$;
COMMENT ON FUNCTION ml.aviso_da_retida(bigint, text) IS 'Workflow 22: o detalhe do aviso da mensagem retida ao Jean, com o motivo em palavras de gente, o texto e o "pode" que a solta (a ordem soltar_mensagem, quando não há outra esperando); o "sou uma pessoa" e o emoji não saem assim (DEC-346).';
REVOKE ALL ON FUNCTION ml.aviso_da_retida(bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.soltar_mensagem(p_missao bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_cab bigint; n integer;
BEGIN
  IF p_mensagem IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE x.id = p_mensagem AND x.direcao = 'saida' AND (p_missao IS NULL OR k.missao_id = p_missao)
  FOR UPDATE OF x;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  v_cab := COALESCE(m.parte_de, m.id);
  -- Os limites que ficam: o "sou uma pessoa" (DEC-033) e o emoji (trava 6) não saem nem soltos.
  -- A conversa segurada se solta inteira, com o "soltar_conversa".
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND x.motivo = 'segurada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_segurada');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND ml.nao_se_solta(x.motivo)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_sai_assim');
  END IF;
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, liberada_pelo_jean = true, tentou_em = NULL, enviando_em = NULL,
                          sai_depois_de = NULL, reler = false
  WHERE (id = v_cab OR parte_de = v_cab) AND estado = 'retida';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n = 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_esta_retida'); END IF;
  RETURN jsonb_build_object('ok', true, 'soltas', n, 'mensagem_id', v_cab, 'contato_id', m.contato_id);
END
$fn$;
COMMENT ON FUNCTION ml.soltar_mensagem(bigint, bigint) IS 'Comando 12 ("soltar_mensagem") e o "pode" do Jean ao aviso da retida: a mensagem retida (e as partes dela) volta à fila e sai como está, sem as conferências de venda e de saída; o "sou uma pessoa", o emoji e a conversa segurada não (DEC-346).';
REVOKE ALL ON FUNCTION ml.soltar_mensagem(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.comando_ajustar_missao(p_missao bigint, p_acao text, p_escolhidos bigint[], p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer; r jsonb; v_novo jsonb;
BEGIN
  IF p_missao IS NULL OR NOT EXISTS (SELECT 1 FROM ml.missoes WHERE id = p_missao) THEN
    RETURN ml.recusar_comando(COALESCE(p_acao, 'ajustar_missao'), NULL, 'nao_achei');
  END IF;
  IF p_acao = 'tirar_marca' THEN
    UPDATE ml.contatos SET estado = 'respondeu'
    WHERE missao_id = p_missao AND estado = 'precisa_do_jean'
      AND (COALESCE(cardinality(p_escolhidos), 0) = 0 OR id = ANY (p_escolhidos));
    GET DIAGNOSTICS n = ROW_COUNT;
    PERFORM ml.anotar_comando('tirar_marca', p_missao, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', 'tirar_marca', 'missao_id', p_missao, 'tirados', n);
  ELSIF p_acao = 'trocar_briefing' THEN
    BEGIN v_novo := p_mensagem::jsonb; EXCEPTION WHEN others THEN v_novo := NULL; END;
    IF v_novo IS NULL THEN RETURN ml.recusar_comando('trocar_briefing', p_missao, 'briefing_invalido'); END IF;
    r := ml.trocar_briefing(p_missao, v_novo);
    IF NOT (r->>'ok')::boolean THEN RETURN ml.recusar_comando('trocar_briefing', p_missao, r->>'motivo'); END IF;
    PERFORM ml.anotar_comando('trocar_briefing', p_missao, true, NULL);
    RETURN r || jsonb_build_object('acao', 'trocar_briefing');
  END IF;
  -- Soltar uma mensagem retida e soltar a conversa segurada, separados de pausar a missão (DEC-346).
  IF p_acao = 'soltar_mensagem' THEN
    r := ml.soltar_mensagem(p_missao, p_escolhidos[1]);
    IF NOT (r->>'ok')::boolean THEN RETURN ml.recusar_comando('soltar_mensagem', p_missao, r->>'motivo'); END IF;
    PERFORM ml.anotar_comando('soltar_mensagem', p_missao, true, NULL);
    RETURN r || jsonb_build_object('acao', 'soltar_mensagem', 'missao_id', p_missao);
  ELSIF p_acao = 'soltar_conversa' THEN
    r := ml.soltar_conversas(p_missao, p_escolhidos);
    PERFORM ml.anotar_comando('soltar_conversa', p_missao, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', 'soltar_conversa', 'missao_id', p_missao) || r;
  END IF;
  RETURN ml.recusar_comando('ajustar_missao', p_missao, 'acao_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.comando_ajustar_missao(bigint, text, bigint[], text) IS 'Workflow 12: o "tirar_marca" e o "trocar_briefing" (DEC-345), o "soltar_mensagem" (a mensagem retida sai como está, pela ml.soltar_mensagem) e o "soltar_conversa" (a conversa segurada volta, pela ml.soltar_conversas), separados de pausar a missão (DEC-346).';
REVOKE ALL ON FUNCTION ml.comando_ajustar_missao(bigint, text, bigint[], text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O lead novo do site, na hora
-- ---------------------------------------------------------------------------------------------------------------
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
  -- O evento atrasado (mais de 72 horas) não abre nada (DEC-315, trava 97): nada sai por iniciativa dela.
  IF v_em < now() - interval '72 hours' THEN RETURN NULL; END IF;
  -- Quem já conversa com ela na marca (a missão do Jean aberta, ou uma mensagem nos últimos 7 dias) não ganha vez nova
  -- (DEC-315); o chat, a resposta a um pedido, segue.
  IF p_gatilho <> 'chat.iniciado' AND ml.em_conversa_na_marca(k.marca, k.numero_hmac) THEN RETURN NULL; END IF;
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
  -- O lead novo do site (a ficha iniciada, o formulário, o mini teste) abre a conversa na hora (DEC-346): a vez
  -- já começa ativa (o 61 só avisa o começo da que espera: o único aviso ao Jean é o do lead novo, que leva a vez), e a
  -- primeira mensagem sai pela ml.chats_a_fazer, de minuto em minuto, na janela. O resto (os casos das clínicas) segue
  -- como antes.
  IF p_gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido') THEN
    -- A ficha iniciada espera 30 minutos pela concluída (as boas-vindas tomam o lugar dela); o resto, na hora.
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado)
    VALUES (k.id, k.marca, p_gatilho, v_em, v_em,
            v_em + CASE WHEN p_gatilho = 'ficha.iniciada' THEN interval '30 minutes' ELSE interval '0' END, 'ativa')
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
  v_comeca := v_em;
  -- As boas-vindas (a ficha concluída, que já é cliente) saem 10 minutos depois; o resto, 1 hora depois do começo.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em)
  VALUES (k.id, k.marca, p_gatilho, v_em, v_comeca,
          v_comeca + CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '10 minutes' ELSE interval '1 hour' END)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) IS 'O 93 (ml.api_evento_da_pessoa): abre a vez da pessoa na marca. O chat do site abre ativa, sem aviso (DEC-284); o lead novo do site (a ficha iniciada, o formulário, o mini teste) também abre ativa, com o aviso do lead novo só, e a primeira mensagem sai na hora pela ml.chats_a_fazer, na janela (DEC-346); o evento de mais de 72 horas não abre nada (DEC-315).';
REVOKE ALL ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chats_a_fazer(p_limite integer)
RETURNS TABLE (retomada_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v record;
BEGIN
  -- A dúvida que já não serve sai: a vez parada; a acabada de outro jeito; a de mais de 7 dias; a que passou do prazo
  -- sem nada ter saído (a apresentação descartada conta como nada); a de quem saiu, foi esquecido, apagado, bloqueado
  -- ou está na lista do não.
  UPDATE ml.retomadas r SET detalhe = r.detalhe - 'duvida'
  WHERE r.gatilho = 'chat.iniciado' AND r.detalhe ? 'duvida'
    AND (r.estado = 'parada'
      OR (r.estado = 'fim' AND (r.motivo IS DISTINCT FROM 'tres_contatos' OR r.acabou_em < now() - interval '7 days'))
      OR (r.estado = 'fim' AND now() > r.evento_em + ml.prazo_do_caso(r.gatilho)
          AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em
                            AND m.estado IN ('na_fila', 'enviada')))
      OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = r.contato_id
                   AND (k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
                        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
                        OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac))));
  -- Com o "parar tudo" ou o número fora, nada (travas 12 e 13).
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- A vez cujo 21 falhou volta (DEC-287), com as mesmas conferências da saída (o contato e a missão, o bloqueio, a lista
  -- do não), só a mais nova da pessoa na marca e com nenhuma outra vez do site dela aberta, olhando o número, como a
  -- ml.abrir_retomada, e com a mesma trava dela.
  FOR v IN
    SELECT q.id, q.marca, k.numero_hmac, k.id AS contato FROM ml.retomadas q
      JOIN ml.contatos k ON k.id = q.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE q.gatilho = 'chat.iniciado' AND q.estado = 'fim' AND q.motivo = 'tres_contatos' AND q.detalhe ? 'duvida'
      AND q.chat_tentativas < 2 AND q.acabou_em < now() - interval '10 minutes'
      AND now() <= q.evento_em + ml.prazo_do_caso(q.gatilho)
      AND ml.retomada_ligada(q.marca, q.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.chamada_em = q.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= q.evento_em)
    ORDER BY q.evento_em, q.id
  LOOP
    PERFORM pg_advisory_xact_lock(hashtext('retomada:' || v.marca || ':' || COALESCE(v.numero_hmac, v.contato::text)));
    UPDATE ml.retomadas r SET estado = 'ativa', passo = 0, motivo = NULL, acabou_em = NULL, proximo_em = now(),
                              chat_tentativas = r.chat_tentativas + 1
    WHERE r.id = v.id AND r.estado = 'fim'
      -- Nenhuma outra vez do site da pessoa aberta, nem um chat mais novo, em nenhum contato do número na marca.
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas o JOIN ml.contatos ko ON ko.id = o.contato_id
                      WHERE o.id <> v.id AND o.marca = v.marca
                        AND (ko.id = v.contato OR ko.numero_hmac = v.numero_hmac)
                        AND ((o.estado IN ('esperando', 'ativa')
                              AND o.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado'))
                          OR (o.gatilho = 'chat.iniciado' AND (o.evento_em, o.id) > (r.evento_em, r.id))));
  END LOOP;
  RETURN QUERY
  WITH c AS (
    SELECT r.id FROM ml.retomadas r
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE (r.gatilho = 'chat.iniciado'
           -- O lead novo do site (DEC-346): a primeira vez sai daqui, de minuto em minuto, na janela da missão e do contato,
           -- e sem nada da pessoa na fila em nenhum contato dela na marca.
           OR (r.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido')
               AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
               AND NOT ml.numero_tem_fila(k.id)))
      AND r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now()
      AND now() <= r.evento_em + ml.prazo_do_caso(r.gatilho)
      AND ml.retomada_ligada(r.marca, r.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
  ), u AS (
    -- O chat acaba aqui; o lead do site segue a retomada de sempre depois da primeira (o 61, no dia útil seguinte),
    -- quando o caso tem mais de uma vez.
    UPDATE ml.retomadas r SET passo = 1, ultima_vez_em = now(),
      estado = CASE WHEN r.gatilho = 'chat.iniciado' OR ml.vezes_do_caso(r.marca, r.gatilho) <= 1 THEN 'fim' ELSE 'ativa' END,
      motivo = CASE WHEN r.gatilho = 'chat.iniciado' OR ml.vezes_do_caso(r.marca, r.gatilho) <= 1 THEN 'tres_contatos' END,
      acabou_em = CASE WHEN r.gatilho = 'chat.iniciado' OR ml.vezes_do_caso(r.marca, r.gatilho) <= 1 THEN now() END,
      proximo_em = CASE WHEN r.gatilho = 'chat.iniciado' THEN r.proximo_em ELSE ml.somar_dias_uteis(now(), 1) END
    FROM c WHERE r.id = c.id
    RETURNING r.id, r.contato_id
  )
  SELECT u.id, k.missao_id FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id;
END
$fn$;
COMMENT ON FUNCTION ml.chats_a_fazer(integer) IS 'Workflow 93, a cada minuto: a vez do chat do site (DEC-284, a qualquer hora) e a primeira vez do lead novo do site (DEC-346, na janela); a vez conta aqui, e o 21 escreve. A vez do chat que falhou volta (DEC-287).';
REVOKE ALL ON FUNCTION ml.chats_a_fazer(integer) FROM PUBLIC;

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
        -- A primeira vez do lead novo do site também sai pelo 93, na hora (ml.chats_a_fazer, DEC-346); a 2ª e a 3ª, aqui.
        AND NOT (r.passo = 0 AND r.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido'))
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

CREATE OR REPLACE FUNCTION ml.gravar_retomada(p_retomada bigint, p_texto text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), ''); v_fila bigint; v_chat boolean; v_jean boolean; v_espera text; v_pedido boolean;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  v_chat := r.gatilho = 'chat.iniciado';
  -- A resposta à ficha do site da AVX (DEC-331, trava 108): a pessoa pediu; sai uma vez, como a resposta do chat.
  v_pedido := v_chat OR (r.marca = 'avx' AND r.gatilho = 'formulario.enviado' AND COALESCE(r.detalhe->>'pedido', '') = 'true');
  -- A resposta deste chat já entrou (um 21 atrasado e a volta, ao mesmo tempo): nada entra de novo (DEC-287).
  IF v_pedido AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_saiu');
  END IF;
  IF NOT ml.retomada_vale(p_retomada) THEN
    -- A vez já não vale: a dúvida sai.
    IF v_chat AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale');
  END IF;
  -- Ela responde sozinha, pelo conhecimento (DEC-346): a apresentação fixa com o "vou confirmar" saiu, e o que sai é o
  -- texto dela. Quando ela marca que depende da equipe, a dúvida fica até 7 dias, para a conversa seguir (DEC-287).
  v_jean := v_chat AND lower(btrim(COALESCE(p_estado, ''))) = 'precisa_do_jean';
  -- O lead novo do site também é a resposta a um pedido (DEC-346): sai uma vez, como a do chat.
  v_pedido := v_pedido OR (r.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido') AND r.passo = 1);
  -- Longa demais: nada entra e a dúvida fica, para a vez voltar (DEC-287).
  IF length(v_texto) > 1500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- Ela respondeu (ou não valia escrever): a dúvida sai, e fica só o que ela respondeu na conversa. Quando ela não
  -- sabe, a dúvida fica até 7 dias (DEC-287).
  IF v_chat AND NOT v_jean AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
  IF v_texto IS NULL THEN RETURN jsonb_build_object('ok', true, 'na_fila', NULL); END IF;
  v_fila := ml.enfileirar_resposta(r.contato_id, v_texto, 'texto');
  IF v_pedido THEN
    PERFORM ml.marcar_chamada(v_fila, r.evento_em);
  ELSE
    PERFORM ml.marcar_iniciativa(v_fila, 'retomada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'na_fila', v_fila, 'missao_id', (SELECT k.missao_id FROM ml.contatos k WHERE k.id = r.contato_id));
END
$fn$;
COMMENT ON FUNCTION ml.gravar_retomada(bigint, text, text) IS 'Workflow 21, no modo "retomada": grava a vez escrita pela IA; o chat do site, a ficha do site da AVX e a primeira vez do lead novo do site são resposta a um pedido (DEC-284, DEC-331, DEC-346), e ela responde sozinha, sem a apresentação fixa do "vou confirmar" (DEC-346).';
REVOKE ALL ON FUNCTION ml.gravar_retomada(bigint, text, text) FROM PUBLIC;

-- O aviso ao Jean é um só, o do lead novo (DEC-285): a vez do site já abre ativa e pode sair pelo 93 antes do aviso do
-- lead (DEC-346), então a vez da pessoa vai no aviso também quando ela já escreveu (a que acabou na primeira, dentro
-- do prazo de 72 horas do evento).
CREATE OR REPLACE FUNCTION ml.vez_do_lead(p_marca text, p_chave text)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT r.id FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
  WHERE r.marca = p_marca AND r.avisada_em IS NULL
    AND (r.estado IN ('esperando', 'ativa') OR (r.estado = 'fim' AND r.motivo = 'tres_contatos' AND r.evento_em > now() - interval '72 hours'))
    AND r.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido')
    AND k.numero_hmac IS NOT NULL AND ml.chave_do_lead(p_marca, k.numero_hmac) = p_chave
  ORDER BY r.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.vez_do_lead(text, text) IS 'A vez da entrada da mesma pessoa e marca que ainda não avisou o Jean (aberta, ou a que já escreveu nas últimas 72 horas), para ir no aviso do lead novo (DEC-285, DEC-346).';
REVOKE ALL ON FUNCTION ml.vez_do_lead(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vez_no_lead(p_retomada bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_strip_nulls(jsonb_build_object('gatilho', r.gatilho, 'vezes', ml.vezes_do_caso(r.marca, r.gatilho),
           'espera', NOT k.ativo, 'cidade', r.detalhe->'cidade'))
  FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
  WHERE r.id = p_retomada
    AND (r.estado IN ('esperando', 'ativa') OR (r.estado = 'fim' AND r.motivo = 'tres_contatos' AND r.evento_em > now() - interval '72 hours'));
$fn$;
COMMENT ON FUNCTION ml.vez_no_lead(bigint) IS 'A vez da entrada no aviso do lead novo: o gatilho, as vezes, a espera e a cidade; também a que já escreveu (DEC-285, DEC-346).';
REVOKE ALL ON FUNCTION ml.vez_no_lead(bigint) FROM PUBLIC;

-- A resposta ao lead quente não espera mais (DEC-346, substitui a espera de 3 minutos da DEC-324): a fila de balões é
-- que é cancelada quando ele responde, e a resposta seguinte lê o que ele disse.
CREATE OR REPLACE FUNCTION ml.esperar_o_lead_quente(p_contato bigint, p_entrada text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  RETURN 0;
END
$fn$;
COMMENT ON FUNCTION ml.esperar_o_lead_quente(bigint, text) IS 'Workflow 21: não espera mais (DEC-346); fica para o 21 não mudar de forma.';
REVOKE ALL ON FUNCTION ml.esperar_o_lead_quente(bigint, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A fila de balões cancelada quando o contato responde
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.baloes_saindo(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Só o recado do Jean segura a resposta enquanto sai (DEC-346): os balões dela são cancelados quando o contato
  -- responde (ml.tirar_respostas_na_fila), e a resposta sai na hora.
  SELECT EXISTS (SELECT 1 FROM ml.mensagens p JOIN ml.mensagens h ON h.id = p.parte_de JOIN ml.lotes l ON l.id = p.lote_id
                 WHERE p.contato_id = p_contato AND p.direcao = 'saida' AND p.estado = 'na_fila' AND l.tipo = 'recado'
                   AND NOT p.retorno AND p.criada_em > now() - interval '2 hours'
                   AND (h.estado = 'enviada' OR h.enviando_em > now() - interval '5 minutes'))
      OR EXISTS (SELECT 1 FROM ml.mensagens h JOIN ml.lotes l ON l.id = h.lote_id
                 WHERE h.contato_id = p_contato AND h.direcao = 'saida' AND l.tipo = 'recado' AND h.parte_de IS NULL
                   AND NOT h.retorno AND h.estado = 'enviada' AND h.baloes_conferidos_em IS NULL
                   AND h.enviada_em > now() - interval '1 day'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id));
$fn$;
COMMENT ON FUNCTION ml.baloes_saindo(bigint) IS 'Workflow 21 (ml.quem_responde): só o recado do Jean em balões segura a resposta enquanto sai; os balões dela são cancelados quando o contato responde (DEC-346, substitui em parte a DEC-271).';
REVOKE ALL ON FUNCTION ml.baloes_saindo(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.tirar_respostas_na_fila(p_contato bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := 0; m integer;
BEGIN
  -- A resposta dela que ainda não saiu, inteira (também a parte cuja primeira já saiu: a nova lê o que ele disse).
  -- A que está saindo agora (o "digitando...") não volta atrás.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto'
    AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
    AND (enviando_em IS NULL OR enviando_em < now() - interval '5 minutes');
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- Os balões dela (a abertura, a rodada nova) que ainda não saíram: cancelados; o recado do Jean sai inteiro.
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'respondeu_a_primeira'
  FROM ml.lotes l
  WHERE l.id = x.lote_id AND l.tipo <> 'recado' AND x.contato_id = p_contato AND x.direcao = 'saida'
    AND x.estado = 'na_fila' AND x.parte_de IS NOT NULL
    AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes');
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- E a fila não reescreve depois deles: quem responde é o 21, agora (nada em dobro).
  UPDATE ml.mensagens h SET baloes_conferidos_em = now()
  FROM ml.lotes l
  WHERE l.id = h.lote_id AND l.tipo <> 'recado' AND h.contato_id = p_contato AND h.direcao = 'saida'
    AND h.parte_de IS NULL AND h.baloes_conferidos_em IS NULL AND h.estado = 'enviada';
  -- A correção que esperava o "pode" dá lugar à resposta nova (DEC-346): as duas não saem.
  UPDATE ml.ordens_pendentes o SET descartada = true
  WHERE o.comando = 'aprovar_lote' AND o.usada_em IS NULL AND NOT o.descartada
    AND EXISTS (SELECT 1 FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
                WHERE c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado AND l.id::text = o.campos->>'lote_id');
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  FROM ml.correcoes c WHERE c.lote_id = l.id AND c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado;
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'substituida'
  FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE x.lote_id = c.lote_id AND c.contato_id = p_contato AND l.recusado AND x.estado = 'na_fila';
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.tirar_respostas_na_fila(bigint) IS 'Workflow 21, ao gravar a resposta nova: tira o que dela ainda não saiu ao contato (a resposta inteira, os balões dela, a correção que esperava o "pode"), para a nova ler o que ele disse e nada sair em dobro; o recado do Jean, a pedida e a cobrança ficam (DEC-346).';
REVOKE ALL ON FUNCTION ml.tirar_respostas_na_fila(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.parte_pode_sair(p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; a ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND OR m.parte_de IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO a FROM ml.mensagens p
  WHERE (p.id = m.parte_de OR p.parte_de = m.parte_de) AND p.id < m.id ORDER BY p.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF a.estado IN ('descartada', 'retida') THEN RETURN 'parte_sem_a_anterior'; END IF;
  IF a.estado <> 'enviada' THEN RETURN 'esperar'; END IF;
  a.enviada_em := COALESCE(a.enviada_em, a.criada_em);
  -- O contato escreveu depois da anterior: o resto dela (os balões da abertura, da rodada nova, as partes da resposta)
  -- não sai, e a resposta seguinte lê o que ele disse (DEC-346; o retorno já era assim). O recado do Jean e o material
  -- que ela prometeu ("te mando a apresentação") saem inteiros.
  IF m.tipo <> 'material' AND (m.retorno OR NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'))
     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                   AND e.criada_em >= a.enviada_em) THEN
    RETURN 'respondeu_a_primeira';
  END IF;
  IF (m.lote_id IS NOT NULL OR m.retorno) AND a.enviada_em < now() - interval '2 hours' THEN RETURN 'parte_velha'; END IF;
  IF a.enviada_em > now() - ml.intervalo_entre_partes(m.texto, m.id) THEN RETURN 'esperar'; END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.parte_pode_sair(bigint) IS 'Workflow 22 (ml.fila_para_enviar): a parte 2 ou 3 espera a anterior sair e o intervalo de pessoa; quando o contato escreve depois da anterior, o resto dela não sai (respondeu_a_primeira), menos o recado do Jean e o material prometido (DEC-195, DEC-271, DEC-346).';
REVOKE ALL ON FUNCTION ml.parte_pode_sair(bigint) FROM PUBLIC;

-- A pergunta da abertura que ficou na fila quando o contato escreveu também vai ao 21 (DEC-346): a parte que a fila vai
-- cancelar (o primeiro balão saiu, e a pessoa escreveu depois) conta como a que ficou, para a resposta já a levar.
CREATE OR REPLACE FUNCTION ml.pergunta_da_abertura_que_ficou(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p.texto FROM ml.mensagens p
    JOIN ml.mensagens a ON a.id = p.parte_de AND a.estado = 'enviada' AND a.lote_id IS NOT NULL
  WHERE p.contato_id = p_contato AND p.direcao = 'saida' AND p.lote_id IS NOT NULL AND NOT p.retorno
    AND ((p.estado = 'descartada' AND p.motivo = 'respondeu_a_primeira')
      OR (p.estado = 'na_fila' AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = p.lote_id AND l.tipo = 'recado')
          AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada'
                        AND e.criada_em >= COALESCE(a.enviada_em, a.criada_em))))
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida'
                      AND s.estado = 'enviada' AND s.id > p.id)
  ORDER BY p.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.pergunta_da_abertura_que_ficou(bigint) IS 'Workflow 21: a parte da primeira mensagem que não saiu porque a pessoa escreveu antes (a descartada e a que a fila vai cancelar), até uma mensagem dela sair (DEC-234, DEC-346).';
REVOKE ALL ON FUNCTION ml.pergunta_da_abertura_que_ficou(bigint) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A fila: o recado do Jean sai como ele mandou, a retida vai com o motivo e o "pode"
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
  h   ml.mensagens;
  v_entrada bigint;
  v_jean boolean;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Os balões de um envio acabaram de sair (DEC-271): se a pessoa escreveu no meio, a resposta a ela é escrita agora,
  -- uma vez, com a conversa inteira (o 22 chama o 21, como na resposta velha). Enquanto os balões saíam, o 21 não
  -- respondia (ml.quem_responde, "baloes_saindo").
  FOR h IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND NOT x.retorno
             AND x.baloes_conferidos_em IS NULL AND x.estado = 'enviada' AND x.enviada_em > now() - interval '1 day'
             -- Só o recado do Jean segurou o 21 enquanto saía (DEC-346): os balões dela não pedem outra resposta.
             AND EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = x.lote_id AND l.tipo = 'recado')
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id));
    IF v_entrada IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = h.contato_id AND s.direcao = 'saida'
                         AND s.lote_id IS NULL AND s.tipo <> 'fixa' AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_dos_baloes'::text,
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, v_entrada;
    END IF;
  END LOOP;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             -- A resposta ao lead quente que ainda vai ser relida não sai por aqui (DEC-324): a ml.reler_quentes, que
             -- roda antes, solta ou tira; e nada sai ao contato segurado, menos o recado do Jean (DEC-323).
             AND NOT x.reler
             AND (kk.segurada_em IS NULL OR ll.tipo = 'recado')
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo IN ('recado', 'agradecimento') AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) não é resposta (DEC-277): a de mais de 24
    -- horas só sai da fila, com as partes dela, e o 21 não é chamado. A mais nova sai como antes, também depois de uma
    -- pausa, porque não responde a nada.
    -- A resposta ao chat do site (DEC-284) também: passadas 24 horas da pergunta, ela só sai da fila (chamada_velha).
    IF (m.iniciativa IS NOT NULL AND m.criada_em < now() - interval '24 hours')
       OR (m.chamada_em IS NOT NULL AND m.chamada_em < now() - interval '24 hours') THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END
      WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = 'prazo', acabou_em = now()
      WHERE mensagem_id = COALESCE(m.parte_de, m.id) AND estado = 'na_fila';
      -- O Jean é avisado quando é a cobrança (o caso já fechou) ou a parte cuja primeira já saiu (meia mensagem).
      IF m.iniciativa = 'cobranca'
         OR (m.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text,
          (CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END)::text, k.missao_id, k.id, NULL::bigint;
      END IF;
      CONTINUE;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.iniciativa IS NULL AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno AND iniciativa IS NULL
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
        -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
        -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
        IF m.parte_de IS NOT NULL THEN
          IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
            RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
          END IF;
          CONTINUE;
        END IF;
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
          (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
        CONTINUE;
      END IF;
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    -- O recado do Jean e a mensagem que ele soltou (DEC-346) saem como ele mandou: as conferências de venda e de saída não
    -- seguram, menos o "sou uma pessoa" (DEC-033) e o emoji (trava 6).
    v_jean := m.liberada_pelo_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'
                                                AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id));
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto, x.estado, x.motivo INTO m.texto, m.estado, m.motivo FROM ml.mensagens x WHERE x.id = m.id;
      -- A primeira mensagem que ainda se apresentaria duas vezes fica retida (DEC-314, trava 96): não sai.
      IF m.estado = 'retida' THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, m.motivo), k.missao_id, k.id, NULL::bigint;
        CONTINUE;
      END IF;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    -- Os balões e as partes também aqui, juntos (DEC-271): o que a conferência pega no quarto balão retém o primeiro.
    v_venda := ml.conferir_venda(CASE WHEN m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id))
                                      THEN (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                            WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                              AND p.estado IN ('na_fila', 'enviada'))
                                      ELSE m.texto END, k.missao_id, k.id);
    IF v_jean THEN
      v_venda := '{}';
      cs := CASE WHEN COALESCE(cs->'motivos', '[]'::jsonb) ?| ARRAY['se_diz_humana', 'emoji']
                 THEN jsonb_build_object('ok', false, 'motivos', (SELECT jsonb_agg(x) FROM jsonb_array_elements_text(cs->'motivos') x
                                                                  WHERE x IN ('se_diz_humana', 'emoji')))
                 ELSE '{"ok": true}'::jsonb END;
    END IF;
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END) WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      -- O aviso leva o motivo, a mensagem e o "pode" que a solta (DEC-346).
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END)), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;

COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: a fila, uma de cada vez, com as conferências de saída e de venda; o recado do Jean e a mensagem que ele soltou saem como ele mandou, menos o "sou uma pessoa" e o emoji, e a retida vai ao Jean com o motivo, a mensagem e o "pode" que a solta (DEC-346); o resto como na DEC-323 e na DEC-324.';
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.segurar_desmentido(p_g jsonb, p_contato bigint, p_desdiz text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_fila   bigint := CASE WHEN (p_g->>'na_fila') ~ '^[0-9]{1,18}$' THEN (p_g->>'na_fila')::bigint END;
  v_sinal  text := lower(btrim(COALESCE(p_desdiz, '')));
  k        ml.contatos;
  v_ids    bigint[];
  v_txt    text;
  v_lote   bigint;
  v_nome   text;
BEGIN
  IF v_fila IS NULL THEN RETURN '{}'::jsonb; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN '{}'::jsonb; END IF;
  SELECT array_agg(m.id ORDER BY m.id), string_agg(m.texto, ' / ' ORDER BY m.id) INTO v_ids, v_txt
  FROM ml.mensagens m
  WHERE m.contato_id = p_contato AND (m.id = v_fila OR m.parte_de = v_fila) AND m.direcao = 'saida'
    AND m.estado = 'na_fila' AND m.lote_id IS NULL AND m.enviando_em IS NULL;
  IF v_ids IS NULL THEN RETURN '{}'::jsonb; END IF;
  -- Só desdiz quem já disse alguma coisa: sem mensagem dela que já saiu, a resposta segue o caminho de sempre.
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado = 'enviada') THEN
    RETURN '{}'::jsonb;
  END IF;
  IF NOT (v_sinal IN ('true', 'sim') OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = ANY (v_ids) AND ml.desmente(m.texto))) THEN
    RETURN '{}'::jsonb;
  END IF;
  v_nome := ml.texto_do_aviso(k.nome, 80);
  v_txt := ml.texto_do_aviso(v_txt, 300);
  -- A correção anterior que ainda esperava fica velha: dá lugar a esta.
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  FROM ml.correcoes c WHERE c.lote_id = l.id AND c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado;
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'substituida'
  FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE m.lote_id = c.lote_id AND c.contato_id = p_contato AND l.recusado AND m.estado = 'na_fila';
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'recado', false) RETURNING id INTO v_lote;
  UPDATE ml.mensagens SET lote_id = v_lote, sai_depois_de = NULL WHERE id = ANY (v_ids);
  INSERT INTO ml.correcoes (lote_id, contato_id, motivo) VALUES (v_lote, p_contato, 'desdiz');
  RETURN jsonb_build_object('aviso', 'correcao', 'motivo', 'desdiz', 'missao_id', k.missao_id, 'lote_id', v_lote, 'detalhe',
    'A resposta para ' || COALESCE(v_nome, 'um contato') || ' desdizia o que já tinha sido dito na conversa, e eu segurei'
    || '. O texto é este, ' || v_txt
    -- O "pode" na própria mensagem solta (DEC-346); com outra ordem esperando, o número do lote.
    || CASE WHEN ml.esperar_o_pode('aprovar_lote', jsonb_build_object('lote_id', v_lote::text, 'decisao', 'aprovar'))
            THEN '. Se puder sair assim, me responda pode' ELSE ' (o lote ' || v_lote || ')' END);
END
$fn$;
COMMENT ON FUNCTION ml.segurar_desmentido(jsonb, bigint, text) IS 'Workflows 21 e 22: só a resposta que desdiz o que já foi dito (a frase ou o sinal da IA) vai inteira para um lote que espera o "pode" do Jean, com o aviso "correcao" (DEC-322, trava 103); a reescrita e a primeira resposta depois de um recado do Jean seguem sozinhas (DEC-345).';
REVOKE ALL ON FUNCTION ml.segurar_desmentido(jsonb, bigint, text) FROM PUBLIC;
