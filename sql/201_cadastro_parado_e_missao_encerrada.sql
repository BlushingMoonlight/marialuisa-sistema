-- 201_cadastro_parado_e_missao_encerrada.sql — O cadastro parado no meio, meia hora e 24 horas depois (DEC-433, a
-- Q-159); na prospecção, nenhum retorno depois do fim da missão (DEC-434, a Q-160); e o contato do banco nos avisos ao
-- Jean que diziam só "um contato" ou o apelido (DEC-435).
-- Quem usa: o 93 (a ml.abrir_retomada), o 61 (a ml.retomadas_a_fazer, que lê a ml.vezes_do_caso, e a
--   ml.retornos_a_fazer e a ml.fim_dos_retornos, que leem a ml.retornos_maximos), o 21 (a ml.retorno_vale), o 30 (a
--   ml.contexto_do_aviso) e o 20 (a ml.receber_e_atender).
-- Pode rodar de novo: sim. CREATE OR REPLACE e DROP TRIGGER IF EXISTS.
-- Apaga dado: não. Muda dado de produção: só funções e um gatilho, mas, na primeira rodada do 61 depois dele, a relação
--   aberta de uma prospecção já encerrada com o retorno vencido chega ao fim de uma vez (a ml.fim_dos_retornos): antes do
--   lead, vira perdido sem aviso; do lead em diante, um aviso de fim dos retornos ao Jean por relação (DEC-434). A vez do
--   cadastro parado já aberta segue a regra nova na próxima rodada.
--
-- O que é: em 6 partes.
--   1. A ml.abrir_retomada (sobre a do sql/140): o cadastro que parou no meio abre a vez meia hora depois (eram 2 horas).
--   2. A ml.vezes_do_caso (sobre a do sql/151): o cadastro parado escreve 2 vezes (era 1).
--   3. O gatilho ml.cadastro_parado_24_horas: a 2ª do cadastro parado sai 24 horas depois da 1ª (a ml.retomadas_a_fazer
--      do sql/095 marcaria o dia útil seguinte), na janela; se a pessoa responder ou terminar o cadastro, a vez para,
--      como antes. Depois da 2ª, nada mais.
--   4. A ml.retornos_maximos (sobre a do sql/151): na prospecção, a missão encerrada não tem retorno nenhum, nem o
--      combinado com quem tem a conversa aberta; a relação chega ao fim pela ml.fim_dos_retornos (trava 52), e quem
--      escrever tem a resposta (DEC-178).
--   5. A ml.contexto_do_aviso (sobre a do sql/177): aceita a escalada, a pausa da Supervisora, o "voltou depois da
--      missão", o teto de respostas, o fim dos retornos, o "voltou a escrever" e a mensagem depois do parecer, e, com o
--      contato achado pelo número dele ou da escalada, devolve também quem é (o nome, o negócio e o final do número).
--   6. A ml.receber_e_atender (sobre a do sql/147): o "voltou a escrever" leva o contato antigo, e a mensagem depois do
--      parecer, o contato dela, para o aviso dizer quem é.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O cadastro parado: meia hora depois (sobre a do sql/140, DEC-433) ----------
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
  -- As entradas do site (DEC-350): a vez começa na hora (o pedido de demonstração, o mini teste, a ficha da AVX), e o
  -- 1º contato sai junto, na janela, sem a hora de espera de antes; o cadastro que parou no meio (a ficha.iniciada), meia
  -- hora depois, e a 2ª 24 horas depois da 1ª, se a pessoa não responder (DEC-433, que substitui as 2 horas da DEC-351). Um aviso só ao Jean: a vez vai no aviso do lead novo (a ml.vez_do_lead), e o
  -- aviso do começo dela não sai (a ml.vez_no_aviso_do_lead, DEC-285); ele só sai quando o aviso do lead não a levou
  -- (o lead que desistiu, o resumo do teto). As boas-vindas: 10 minutos depois da ficha concluída, como antes.
  v_comeca := v_em + CASE WHEN p_gatilho = 'ficha.iniciada' THEN interval '30 minutes' ELSE interval '0' END;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em)
  VALUES (k.id, k.marca, p_gatilho, v_em, v_comeca,
          v_comeca + CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '10 minutes' ELSE interval '0' END)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) IS 'O 93: abre a vez do contato pelo evento do site (seção 7.6, trava 75, DEC-260); a que já está aberta para a mesma pessoa na marca vale (DEC-285); nunca um caso de clínica (DEC-266); as boas-vindas do RXSync em 10 minutos, uma vez por pessoa (DEC-276); o chat do site já, ativo (DEC-284); o pedido de demonstração, o mini teste e a ficha da AVX na hora, e a vez vai no aviso do lead novo (DEC-350); o cadastro parado meia hora depois, e uma 2ª 24 horas depois da 1ª sem resposta (DEC-433); nada para o evento com mais de 72 horas nem para quem já conversa com ela na marca (DEC-315, trava 97).';
REVOKE ALL ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) FROM PUBLIC;

-- ---------- 2. O cadastro parado: 2 vezes (sobre a do sql/151, DEC-433) ----------
CREATE OR REPLACE FUNCTION ml.vezes_do_caso(p_marca text, p_gatilho text)
RETURNS smallint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A ficha do site da AVX: uma vez só, a resposta a quem pediu (DEC-331, trava 108); a retomada da AVX saiu.
  SELECT CASE WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado' THEN 1::smallint
              -- As boas-vindas do RXSync: uma vez só (DEC-276).
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.concluida' THEN 1::smallint
              -- O chat do site: uma vez só, a resposta à dúvida (DEC-284); a conversa segue pelo 21, como as outras.
              WHEN p_marca = 'rxsync' AND p_gatilho = 'chat.iniciado' THEN 1::smallint
              -- O cadastro que parou no meio: 2 vezes, meia hora depois e 24 horas depois da 1ª, e nada mais sem resposta
              -- (DEC-433, que substitui a vez só da DEC-351), com ou sem o rxsync.retomada.
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.iniciada' THEN 2::smallint
              -- O pedido de demonstração e o mini teste: a 1ª pela entrada; a 2ª e a 3ª com o rxsync.retomada.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('formulario.enviado', 'mini_teste.concluido')
              -- A resposta e uma retomada só (DEC-364; eram 3).
              THEN (CASE WHEN ml.touch_point_ligado('rxsync.retomada') THEN 2 ELSE 1 END)::smallint
              -- O caso de quem ainda não é cliente: a resposta e uma retomada só (DEC-364); o caso de cliente fica igual.
              WHEN NOT ml.caso_de_cliente(p_gatilho) THEN LEAST(ml.vezes_do_caso(p_gatilho), 2)::smallint
              ELSE ml.vezes_do_caso(p_gatilho) END;
$fn$;
COMMENT ON FUNCTION ml.vezes_do_caso(text, text) IS 'Quantas vezes a vez pode escrever, pela marca: na ficha da AVX, 1 (DEC-267, DEC-331); no cadastro parado do RXSync, 2 (DEC-433); no pedido de demonstração e no mini teste, 1, ou 2 com o rxsync.retomada (a resposta e uma retomada, DEC-364); 1 nas boas-vindas (DEC-276) e no chat (DEC-284); o resto, pelo gatilho (no máximo 2 para quem ainda não é cliente).';
REVOKE ALL ON FUNCTION ml.vezes_do_caso(text, text) FROM PUBLIC;

-- ---------- 3. A 2ª do cadastro parado, 24 horas depois da 1ª (DEC-433) ----------
-- A ml.retomadas_a_fazer (sql/095) anda o passo e marca a próxima vez no dia útil seguinte; no cadastro parado, a 2ª é 24
-- horas depois da 1ª. A janela, a resposta, o cadastro concluído, o "pare" e a lista do não continuam valendo (a
-- ml.retomadas_a_fazer confere tudo de novo na hora da 2ª).
CREATE OR REPLACE FUNCTION ml.cadastro_parado_24_horas()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.gatilho = 'ficha.iniciada' AND NEW.marca = 'rxsync' AND NEW.passo = 1 AND OLD.passo = 0 AND NEW.estado = 'ativa' THEN
    NEW.proximo_em := COALESCE(NEW.ultima_vez_em, now()) + interval '24 hours';
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.cadastro_parado_24_horas() IS 'Gatilho da ml.retomadas: no cadastro parado do RXSync, a 2ª vez sai 24 horas depois da 1ª (DEC-433, trava 109).';
REVOKE ALL ON FUNCTION ml.cadastro_parado_24_horas() FROM PUBLIC;
DROP TRIGGER IF EXISTS cadastro_parado_24_horas ON ml.retomadas;
CREATE TRIGGER cadastro_parado_24_horas BEFORE UPDATE OF passo ON ml.retomadas
  FOR EACH ROW EXECUTE FUNCTION ml.cadastro_parado_24_horas();

-- ---------- 4. Na prospecção, a missão encerrada só responde (sobre a do sql/151, DEC-434) ----------
CREATE OR REPLACE FUNCTION ml.retornos_maximos(p_relacao bigint)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN r.etapa = 'contatado' THEN 0
              -- Na prospecção, a missão encerrada só responde (DEC-434): nenhum retorno depois do fim, nem o combinado com
              -- quem tem a conversa aberta. Sem retorno, a relação chega ao fim (a ml.fim_dos_retornos); se a pessoa
              -- escrever, ela responde (DEC-178).
              WHEN EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)
                           AND mi.papel = 'prospeccao' AND mi.estado = 'encerrada') THEN 0
              WHEN r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada') THEN 0
              -- Depois do "não é comigo", o pedido de encaminhamento foi o único (DEC-364): quem indicou alguém não recebe retorno.
              WHEN EXISTS (SELECT 1 FROM ml.indicacoes i WHERE i.de_contato = r.contato_id) THEN 0
              -- Sem resposta, um retorno só (DEC-364), mesmo com o briefing pedindo 2.
              ELSE LEAST(COALESCE((SELECT mi.retornos FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)), 1), 1) END
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.retornos_maximos(bigint) IS 'Quantos retornos a relação pode receber: nenhum no contatado (DEC-183, DEC-228), no lead do site que ainda não respondeu (DEC-350) e em quem já recebeu o pedido de encaminhamento; nenhum depois do fim da missão de prospecção (DEC-434); o do briefing, no máximo 1 (DEC-182, DEC-364).';
REVOKE ALL ON FUNCTION ml.retornos_maximos(bigint) FROM PUBLIC;

-- ---------- 5. Quem é, nos avisos que diziam só "um contato" (sobre a do sql/177, DEC-435) ----------
CREATE OR REPLACE FUNCTION ml.contexto_do_aviso(p_evento text, p_missao text, p_detalhe text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  d jsonb; k ml.contatos; v_id bigint; v_marca text; v_final text; v_nome text; v_ids bigint[];
  v_evento timestamptz := now(); v_pelo_id boolean := false; v_corte timestamptz;
  v_primeira timestamptz; v_entrada timestamptz; v_saida timestamptz; v_etapa text; v_empresa text; v_ultima text;
BEGIN
  IF COALESCE(p_evento, '') NOT IN ('lead_novo', 'retomada', 'contato_respondeu', 'lead', 'quer_fechar', 'precisa_do_jean',
                                    'pergunta_ao_jean', 'resposta_retida',
                                    -- Os avisos que diziam só "um contato" ou o apelido (DEC-435): com o contato do banco.
                                    'escalada', 'contato_pausado', 'depois_da_missao', 'teto_de_respostas', 'fim_dos_retornos',
                                    'voltou_a_escrever', 'mensagem_depois_do_parecer') THEN RETURN NULL; END IF;
  -- A escalada e a pausa da Supervisora (DEC-435): o detalhe é o texto fixo "escalada N apelido (tipo)" do 72; o contato
  -- vem pelo número da escalada, nunca pelo apelido.
  IF p_evento IN ('escalada', 'contato_pausado') THEN
    IF COALESCE(p_detalhe, '') !~ '^escalada [0-9]{1,9} ' THEN RETURN NULL; END IF;
    d := jsonb_build_object('escalada', substring(p_detalhe FROM '^escalada ([0-9]{1,9}) '));
  ELSE
    BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN NULL; END;
  END IF;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  -- Os avisos novos da DEC-435 só valem pelo número do contato ou da escalada: sem ele, nada (não chuta).
  IF p_evento IN ('escalada', 'contato_pausado', 'depois_da_missao', 'teto_de_respostas', 'fim_dos_retornos',
                  'voltou_a_escrever', 'mensagem_depois_do_parecer')
     AND COALESCE(d->>'contato', '') !~ '^[0-9]{1,18}$' AND COALESCE(d->>'escalada', '') !~ '^[0-9]{1,18}$' THEN RETURN NULL; END IF;
  IF COALESCE(d->>'contato', '') ~ '^[0-9]{1,18}$' THEN
    v_pelo_id := true;
    v_id := (d->>'contato')::bigint;
  ELSIF COALESCE(d->>'escalada', '') ~ '^[0-9]{1,18}$' THEN
    SELECT e.contato_id INTO v_id FROM ml.escaladas e WHERE e.id = (d->>'escalada')::bigint;
    v_pelo_id := true;
  ELSE
    -- Sem o número do contato, só com tudo junto (não chuta): o final, o primeiro nome e a marca conhecida, e mais a
    -- prova de que é este contato: no lead novo, um evento do site do mesmo número na última hora; na retomada, a vez
    -- dele que começou agora; nos outros, a missão do aviso.
    v_final := CASE WHEN COALESCE(d->>'final', '') ~ '^[0-9]{4}$' THEN d->>'final' END;
    SELECT ma.marca INTO v_marca FROM ml.marcas ma WHERE ma.nome = d->>'marca' AND ma.marca <> 'jean';
    v_nome := NULLIF(ml.simplificar(split_part(btrim(COALESCE(d->>'nome', '')), ' ', 1)), '');
    IF v_final IS NULL OR v_marca IS NULL OR v_nome IS NULL THEN RETURN NULL; END IF;
    IF p_evento NOT IN ('lead_novo', 'retomada') AND COALESCE(p_missao, '') !~ '^[0-9]{1,18}$' THEN RETURN NULL; END IF;
    v_ids := ARRAY(
      SELECT x.id FROM ml.contatos x
      WHERE x.apagado_em IS NULL AND x.esquecido_em IS NULL
        AND right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4) = v_final
        AND x.marca = v_marca
        AND (COALESCE(p_missao, '') !~ '^[0-9]{1,18}$' OR x.missao_id = p_missao::bigint)
        AND (ml.simplificar(split_part(btrim(x.nome), ' ', 1)) = v_nome OR ml.simplificar(x.nome) = ml.simplificar(btrim(d->>'nome')))
        AND (p_evento <> 'lead_novo' OR EXISTS (SELECT 1 FROM ml.api_eventos ev WHERE ev.telefone_hmac = x.numero_hmac
                                                AND ev.marca = v_marca AND ev.recebido_em > now() - interval '1 hour'))
        AND (p_evento <> 'retomada' OR EXISTS (SELECT 1 FROM ml.retomadas rt WHERE rt.contato_id = x.id
                                               AND rt.avisada_em > now() - interval '15 minutes'))
      ORDER BY x.ativo DESC, x.id DESC LIMIT 2);
    IF cardinality(v_ids) <> 1 THEN RETURN NULL; END IF;
    v_id := v_ids[1];
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = v_id AND apagado_em IS NULL AND esquecido_em IS NULL;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- A hora do evento do aviso: o "antes" conta a partir dela (o cadastro parado avisa 2 horas depois, e quem chegou na
  -- mesma visita não "voltou"). Na retomada, a hora do evento do site que a abriu; no lead novo, o primeiro evento do
  -- site daquele número na última hora; nos outros, agora.
  IF p_evento = 'retomada' THEN
    v_evento := COALESCE((SELECT rt.evento_em FROM ml.retomadas rt WHERE rt.contato_id = k.id AND rt.avisada_em > now() - interval '15 minutes'
                          ORDER BY rt.avisada_em DESC LIMIT 1), now());
  ELSIF p_evento = 'lead_novo' THEN
    v_evento := COALESCE((SELECT min(ev.recebido_em) FROM ml.api_eventos ev WHERE ev.telefone_hmac = k.numero_hmac AND ev.marca = k.marca
                          AND ev.recebido_em > now() - interval '1 hour'), now());
  END IF;
  v_corte := v_evento - interval '15 minutes';
  -- O que aconteceu antes, só na marca do contato (trava 82): as mensagens do contato (que é de uma marca só), a
  -- relação do CRM do negócio dele e os eventos do site dele naquela marca.
  SELECT max(m.criada_em) FILTER (WHERE m.direcao = 'entrada'),
         max(m.criada_em) FILTER (WHERE m.direcao = 'saida' AND m.estado = 'enviada'),
         min(m.criada_em)
  INTO v_entrada, v_saida, v_primeira
  FROM ml.mensagens m WHERE m.contato_id = k.id AND m.criada_em < v_corte;
  SELECT r.etapa INTO v_etapa FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.negocio = k.marca
  WHERE r.pessoa_id = k.pessoa_id AND r.criada_em < v_corte
  ORDER BY r.aberta DESC, r.atualizada_em DESC LIMIT 1;
  v_primeira := least(v_primeira,
    (SELECT min(r.criada_em) FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.negocio = k.marca
     WHERE r.pessoa_id = k.pessoa_id AND r.criada_em < v_corte),
    (SELECT min(ev.recebido_em) FROM ml.api_eventos ev WHERE ev.telefone_hmac = k.numero_hmac AND ev.marca = k.marca
     AND ev.recebido_em < v_corte));
  -- A empresa do CRM é da pessoa, que é uma só nas duas marcas, e o banco não guarda qual negócio a ligou: só entra
  -- quando a pessoa tem relação no negócio do contato e nenhuma relação noutro negócio (DEC-378, trava 82). Na dúvida,
  -- fica de fora: a empresa ligada numa prospecção da AVX nunca aparece num aviso da RXSync.
  SELECT left(ml.frase_limpa(e.nome, 60), 60) INTO v_empresa
  FROM ml.pessoas p JOIN ml.empresas e ON e.id = p.empresa_id
  WHERE p.id = k.pessoa_id
    -- Com o negócio que ligou a empresa guardado (DEC-393), vale ele: só no aviso daquele negócio. No vazio (o que já
    -- existia, ou um caminho sem negócio), a regra da DEC-378.
    AND (p.empresa_negocio = k.marca
         OR (p.empresa_negocio IS NULL
             AND EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.negocio = k.marca
                         WHERE r.pessoa_id = p.id)
             AND NOT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo
                             WHERE r.pessoa_id = p.id AND COALESCE(t.negocio, '') <> '' AND t.negocio IS DISTINCT FROM k.marca)));
  v_ultima := CASE
    WHEN v_etapa = 'ganho' THEN 'cliente'
    WHEN v_etapa = 'reuniao_marcada' THEN 'reuniao_marcada'
    WHEN v_etapa = 'reuniao_feita' THEN 'reuniao_feita'
    WHEN v_entrada IS NOT NULL THEN 'conversou'
    WHEN v_saida IS NOT NULL THEN 'sem_resposta'
    WHEN v_primeira IS NOT NULL AND k.origem = 'site' THEN 'site'
    WHEN v_primeira IS NOT NULL THEN 'conhecida' END;
  RETURN jsonb_strip_nulls(jsonb_build_object(
    -- Conhecida: alguma coisa dela, na marca, aconteceu mais de 2 horas antes do evento.
    'conhecida', COALESCE(v_primeira < v_evento - interval '2 hours', false),
    'desde', CASE WHEN v_primeira < v_evento - interval '2 hours' THEN ml.quando_foi(v_primeira) END,
    'ultima', CASE WHEN v_primeira < v_evento - interval '2 hours' THEN v_ultima END,
    'quando', CASE v_ultima WHEN 'conversou' THEN ml.quando_foi(v_entrada) WHEN 'sem_resposta' THEN ml.quando_foi(v_saida) END,
    'empresa', NULLIF(v_empresa, ''),
    'outro_numero', CASE WHEN k.numero_trocado_em > now() - interval '1 day' THEN true END,
    -- Quem é (DEC-435): com o contato achado pelo número dele ou da escalada, o nome do contato (texto de terceiro, limpo),
    -- o nome do negócio (nunca o "jean") e o final do número, para o aviso contar quem é quando o detalhe não traz. Pelo
    -- final e pelo nome (o caminho de cima), nada disso: o detalhe já trazia.
    'nome', CASE WHEN v_pelo_id THEN NULLIF(left(ml.frase_limpa(k.nome, 60), 60), '') END,
    'marca', CASE WHEN v_pelo_id THEN (SELECT ma.nome FROM ml.marcas ma WHERE ma.marca = k.marca AND ma.marca <> 'jean') END,
    'final', CASE WHEN v_pelo_id THEN NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '[^0-9]', '', 'g'), 4), '') END));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_do_aviso(text, text, text) IS 'Workflow 30: o contexto do aviso de um contato (DEC-375, trava 111): se a pessoa já era conhecida e desde quando, a última coisa que aconteceu, a etapa do CRM, a empresa do CRM (só com relação no negócio do contato e nenhuma noutro, DEC-378) e se o número mudou; pelo número do contato ou da escalada, também quem é (o nome, o negócio e o final do número, DEC-435), nos avisos que diziam só "um contato" ou o apelido; só fatos do banco, nunca texto de conversa nem o número inteiro; sem achar um contato só, nada.';
REVOKE ALL ON FUNCTION ml.contexto_do_aviso(text, text, text) FROM PUBLIC;

-- ---------- 6. O contato antigo no "voltou a escrever" (sobre a do sql/147, DEC-435) ----------
CREATE OR REPLACE FUNCTION ml.receber_e_atender(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text,
                                                p_tipo text, p_citados text[], p_numero text, p_nome text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_antiga bigint; v_contato_antigo bigint;
BEGIN
  r := ml.receber_mensagem(p_hmac_pessoa, p_hmac_conversa, p_grupo, p_texto, p_tipo, p_citados);
  IF r->>'acao' = 'secretaria' THEN
    IF ml.entrar_na_secretaria(p_hmac_conversa, p_numero, p_nome) IS NULL THEN
      -- Sem o número, ou quem pediu para sair: como antes, a mensagem de fora (o Jean fica sabendo uma vez por dia).
      IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = p_hmac_conversa AND m.contato_id IS NULL
                     AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
        INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
        VALUES (NULL, p_hmac_conversa, 'entrada', NULL, CASE WHEN p_tipo IN ('texto', 'foto', 'audio') THEN p_tipo ELSE 'texto' END, 'recebida');
        RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_de_fora');
      END IF;
      RETURN jsonb_build_object('acao', 'nada');
    END IF;
    r := ml.receber_mensagem(p_hmac_pessoa, p_hmac_conversa, p_grupo, p_texto, p_tipo, p_citados);
  END IF;
  -- Quem volta (DEC-140): o número de fora que já esteve numa missão, nos 6 meses de guarda, vira o aviso "voltou a
  -- escrever", com a missão antiga (o 30 diz o nome dela), em vez da mensagem de fora sem contexto. O texto continua
  -- não guardado, e o aviso continua um por dia por número.
  IF r->>'aviso' = 'mensagem_de_fora' THEN
    SELECT k.missao_id, k.id INTO v_antiga, v_contato_antigo FROM ml.contatos k
    JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE k.numero_hmac = p_hmac_conversa AND k.apagado_em IS NULL AND k.estado <> 'saiu' AND mi.papel <> 'secretaria'
      -- Quem pediu para sair nunca vira aviso de quem voltou (trava 1).
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac_conversa)
      AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.criada_em > now() - interval '6 months')
    ORDER BY k.id DESC LIMIT 1;
    -- O contato antigo vai junto (DEC-435), só para o aviso dizer quem é: nada mais no 20 lê esta chave.
    IF v_antiga IS NOT NULL THEN r := r || jsonb_build_object('aviso', 'voltou_a_escrever', 'missao_id', v_antiga, 'contato_antigo', v_contato_antigo); END IF;
  END IF;
  -- A mensagem que chega com a missão pausada fica guardada para quando ela voltar (DEC-145): o 05 responde a ela
  -- depois do "retomar", como a que ficou sem a IA.
  IF r->>'acao' = 'nada' AND COALESCE(r->>'aviso', '') = '' THEN
    UPDATE ml.mensagens m SET estado = 'sem_resposta_ia'
    WHERE m.id = (SELECT max(x.id) FROM ml.mensagens x WHERE x.numero_hmac IN (p_hmac_conversa, p_hmac_pessoa) AND x.direcao = 'entrada'
                    AND x.contato_id IS NOT NULL AND x.criada_em > now() - interval '1 minute')
      AND m.estado = 'recebida'
      AND EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                  WHERE k.id = m.contato_id AND k.ativo AND k.estado <> 'saiu' AND mi.estado = 'pausada');
  END IF;
  -- O áudio que vai ser transcrito (DEC-357): fica marcado no contato até a linha dele entrar no banco, e a resposta a
  -- um texto que chegue nesse meio tempo espera por ele (a ml.quem_responde).
  IF r->>'acao' = 'transcrever' AND (r->>'contato_id') ~ '^[0-9]{1,18}$' THEN
    UPDATE ml.contatos SET audio_chegou_em = now() WHERE id = (r->>'contato_id')::bigint;
  END IF;
  -- A mensagem depois do parecer (DEC-435): a ml.receber_mensagem não devolve o contato nesse ramo; ele vai junto, pelo
  -- número que escreveu e pela missão do aviso, só para o aviso dizer quem é. Nada mais no 20 lê esta chave.
  IF r->>'aviso' = 'mensagem_depois_do_parecer' AND r->>'contato_id' IS NULL AND COALESCE(r->>'missao_id', '') ~ '^[0-9]{1,18}$' THEN
    SELECT k.id INTO v_contato_antigo FROM ml.contatos k
    WHERE k.numero_hmac IN (p_hmac_pessoa, p_hmac_conversa) AND k.missao_id = (r->>'missao_id')::bigint AND k.apagado_em IS NULL
    ORDER BY k.ativo DESC, k.id DESC LIMIT 1;
    IF v_contato_antigo IS NOT NULL THEN r := r || jsonb_build_object('contato_do_aviso', v_contato_antigo); END IF;
  END IF;
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.receber_e_atender(text, text, boolean, text, text, text[], text, text) IS 'Workflow 20: a ml.receber_mensagem, a secretária (DEC-110), o aviso de quem voltou, com o contato antigo, e a mensagem depois do parecer, com o contato (DEC-140, DEC-435), a mensagem guardada da missão pausada (DEC-145) e a marca do áudio na transcrição (DEC-357).';
REVOKE ALL ON FUNCTION ml.receber_e_atender(text, text, boolean, text, text, text[], text, text) FROM PUBLIC;
