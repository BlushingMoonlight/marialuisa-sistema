-- 357_a_data_que_ela_prometeu.sql
-- O que é: a promessa com data vence nela, e o retorno nunca sai antes do dia que a pessoa deu (DEC-618; travas 52 e 160).
--   1. O dia na frase (ml.dias_citados, ml.dia_prometido, ml.dia_da_volta_prometida), só com os leitores de data que já existiam.
--   2. O prazo da promessa (ml.prazo_da_promessa): o fim do expediente desse dia; sem dia na frase, 1 dia útil, como antes.
--   3. O dia que a pessoa deu (ml.combinar_a_volta) é a data do próximo retorno. O que a Maria disse (ml.piso_do_retorno) só adia o que já viria.
--      Nenhum dos dois muda a contagem nem a data do Jean, nem leva retorno de venda a quem já testa ou é cliente.
--   4. De duas promessas, fica a que vence antes; o retorno que saiu fecha o "volto a falar no dia", nunca o "vou confirmar". O aviso leva o dia.
--   5. As promessas já abertas que trazem um dia: só o prazo muda. Nenhum aviso ou mensagem sai por causa disto, nem de novo.
-- Quem usa: o 21, o 22, o 30 e o 61. Pode rodar de novo: sim. Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O dia na frase ----------
CREATE OR REPLACE FUNCTION ml.dias_citados(p_texto text, p_base date)
RETURNS date[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH d AS (SELECT ml.data_perto(x, p_base) AS dia FROM unnest(ml.datas_do_texto(p_texto) || ml.dias_do_texto(p_texto)) x),
  -- O dia da semana só quando a frase não traz a data ("na segunda, dia 18/01" é o dia 18/01).
  s AS (SELECT p_base + n AS dia FROM unnest(ml.semana_do_texto(p_texto)) x, generate_series(1, 7) n
        WHERE NOT EXISTS (SELECT 1 FROM d) AND extract(isodow FROM p_base + n) = array_position(ARRAY['segunda', 'terca', 'quarta', 'quinta', 'sexta', 'sabado', 'domingo'], x))
  SELECT COALESCE(array_agg(DISTINCT q.dia ORDER BY q.dia), '{}') FROM (SELECT dia FROM d UNION ALL SELECT dia FROM s) q WHERE q.dia > p_base AND q.dia <= p_base + 150;
$fn$;
COMMENT ON FUNCTION ml.dias_citados(text, date) IS 'Os dias que a frase cita, depois do dia-base e em até 5 meses, com os leitores de sempre: a data, o "dia 6" e o dia da semana (DEC-618).';
REVOKE ALL ON FUNCTION ml.dias_citados(text, date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.dia_prometido(p_texto text, p_base date, p_so_a_volta boolean DEFAULT false)
RETURNS date
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f text; g text; x text[]; v date; v_menor date;
  -- O dia, sem nada no meio: "no dia 18/01", "em 18 de janeiro", "na segunda, dia 18/01", "depois do dia 6".
  c_quando CONSTANT text := '((?:(?:no|na|em|ate|depois|apos|a partir|la|pra|pro|para|nessa|nesta) (?:(?:no|na|o|a|do|da|de|pra|pro|para|nessa|nesta|proxima|proximo) ){0,3})?(?:dia )?(?:[0-9]{1,2}(?:/[0-9/]+| de [a-z]+)?|(?:segunda|terca|quarta|quinta|sexta|sabado|domingo)(?:-feira| feira)?)(?:,? (?:no )?dia [0-9]{1,2}(?:/[0-9/]+| de [a-z]+)?)?)';
  -- Só o futuro: "falamos no dia 20" e "voltamos no dia 20" podem ser o passado, e não prometem.
  -- O "volto a falar com você", que o retorno dela cumpre; o "te respondo" e o "te mando" pedem a resposta ou a entrega.
  c_volta CONSTANT text := '(?:(?:volto|retomo)(?: a (?:te |lhe )?(?:falar|chamar|escrever|procurar|conversar)| o contato| a conversa)?|vamos (?:falar|conversar|retomar)|(?:te|lhe) (?:chamo|procuro|escrevo)|retorno o contato|entro em contato|falo (?:de novo )?(?:com voces?|contigo)|(?:vou|vai) (?:voltar a |te |lhe )(?:falar|chamar|escrever|procurar)|a gente (?:volta a (?:falar|conversar)|se fala|retoma))';
  c_resto CONSTANT text := '(?:(?:retorno|respondo|confirmo|aviso|ligo|falo|mando|envio|encaminho|trago|conto|passo|retorna|responde|confirma|avisa|liga|manda|envia|encaminha|fala)|dou (?:um )?retorno|(?:vou|vai) (?:te |lhe )?(?:retornar|responder|confirmar|avisar|ligar|mandar|enviar|encaminhar|dar (?:um )?retorno))';
  -- Entre o verbo e o dia, nada que mostre que o dia é de outra coisa ("te aviso se a gerente atende no dia 18/01", "a reunião do dia 18/01").
  c_meio CONSTANT text := '(?: (?!(?:sobre|se|que|quando|como|qual|quem|do|da|de|dos|das|reuniao|consulta|atende|abre)\M)[^ ,;]+){0,6}?,? ';
  c_verbo CONSTANT text := CASE WHEN p_so_a_volta THEN c_volta ELSE '(?:' || c_volta || '|' || c_resto || ')' END;
BEGIN
  IF p_base IS NULL THEN RETURN NULL; END IF;
  FOR x IN SELECT regexp_matches(COALESCE(p_texto, ''), '[^.!?\n]+[.!?]*', 'g') LOOP
    f := ml.texto_plano(x[1]);
    -- A pergunta, a oferta, a condição e o "não" não prometem um dia.
    f := regexp_replace(f, ',? (combinado|tudo bem|ta bom|certo|ok)\?$', '');
    CONTINUE WHEN f ~ '\?$' OR f ~ '\mse\M(?! fala)' OR f ~ '\m(caso|quer|posso|podemos|poderia|nao|nem|talvez)\M' OR (p_so_a_volta AND f ~ '\m(equipe|resposta|confirmar|verificar|conferir|proposta|material|valor|documento|arquivo)\M');
    g := COALESCE((regexp_match(f, '\m' || c_verbo || c_meio || c_quando || '(?![0-9/])'))[1],
                  (regexp_match(f, '(?:^|, |\me |\mentao )' || c_quando || ',?(?: (?:eu|ja|ai|entao|a equipe)){0,2} ' || c_verbo || '\M'))[1]);
    CONTINUE WHEN g IS NULL;
    v := (ml.dias_citados(g, p_base))[1];
    -- "Depois do dia 6" é a partir do dia 7.
    IF g ~ '^(depois|apos)\M' THEN v := v + 1; END IF;
    v_menor := LEAST(v_menor, v);
  END LOOP;
  RETURN v_menor;
END
$fn$;
COMMENT ON FUNCTION ml.dia_prometido(text, date, boolean) IS 'O dia em que ela disse que volta, responde ou manda, quando a frase traz um (DEC-618); com o último campo, só o "volto a falar com você". Na dúvida, nada.';
REVOKE ALL ON FUNCTION ml.dia_prometido(text, date, boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.dia_da_volta_prometida(p_texto text, p_base date)
RETURNS date
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT ml.dia_prometido(p_texto, p_base, true) $fn$;
COMMENT ON FUNCTION ml.dia_da_volta_prometida(text, date) IS 'O dia do "volto a falar com você no dia", a promessa que o próprio retorno dela cumpre (DEC-618).';
REVOKE ALL ON FUNCTION ml.dia_da_volta_prometida(text, date) FROM PUBLIC;

-- ---------- 2. O prazo ----------
DROP FUNCTION IF EXISTS ml.prazo_da_promessa(timestamptz);
CREATE OR REPLACE FUNCTION ml.prazo_da_promessa(p_quando timestamptz, p_prometido text DEFAULT NULL)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v timestamptz := p_quando; v_dia date := ml.dia_de_falar(ml.dia_prometido(p_prometido, (p_quando AT TIME ZONE 'America/Sao_Paulo')::date));
BEGIN
  -- O dia que a frase traz (DEC-618): o fim do expediente dela (a janela padrão, até as 19h), nesse dia ou no próximo em que ela escreve.
  IF v_dia IS NOT NULL THEN RETURN (v_dia + time '19:00') AT TIME ZONE 'America/Sao_Paulo'; END IF;
  LOOP
    v := v + interval '1 day';
    EXIT WHEN extract(isodow FROM v AT TIME ZONE 'America/Sao_Paulo') < 6
      AND NOT ml.feriado_nacional((v AT TIME ZONE 'America/Sao_Paulo')::date);
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.prazo_da_promessa(timestamptz, text) IS 'O prazo de uma promessa: o fim do expediente do dia que a frase traz (DEC-618) ou, sem dia, 1 dia útil, sem fim de semana nem feriado nacional (DEC-527).';
REVOKE ALL ON FUNCTION ml.prazo_da_promessa(timestamptz, text) FROM PUBLIC;
ALTER TABLE ml.promessas DROP CONSTRAINT IF EXISTS promessas_fechada_por_check;
ALTER TABLE ml.promessas ADD CONSTRAINT promessas_fechada_por_check CHECK (fechada_por IN ('recado', 'resposta', 'material', 'jean', 'saiu', 'retorno'));

-- ---------- 3. O retorno espera o dia ----------
CREATE OR REPLACE FUNCTION ml.pessoa_deu_o_dia(p_contato bigint, p_entrada bigint, p_dia date)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O dia que a IA leu tem de ser o da frase, ou até 5 dias depois dele (o fim de semana e o dia em que ela não chama), nunca antes.
  SELECT COALESCE(bool_or(d.dia BETWEEN p_dia - 5 AND p_dia), false)
  FROM ml.mensagens e JOIN ml.mensagens x ON x.contato_id = e.contato_id AND x.direcao = 'entrada' AND x.id <= e.id AND x.criada_em >= e.criada_em - interval '30 minutes',
    unnest(ml.dias_citados(x.texto, (x.criada_em AT TIME ZONE 'America/Sao_Paulo')::date)) d(dia)
  WHERE e.id = p_entrada AND e.contato_id = p_contato AND e.direcao = 'entrada';
$fn$;
COMMENT ON FUNCTION ml.pessoa_deu_o_dia(bigint, bigint, date) IS 'O dia está nas mensagens da pessoa dos últimos 30 minutos (DEC-618)? A conferência do servidor sobre a data que a IA leu.';
REVOKE ALL ON FUNCTION ml.pessoa_deu_o_dia(bigint, bigint, date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.combinar_a_volta(p_contato bigint, p_dia date)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; r ml.relacoes; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  IF p_dia IS NULL OR p_dia <= v_hoje OR p_dia > v_hoje + 150 THEN RETURN false; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.pessoa_id IS NULL OR k.estado = 'saiu' THEN RETURN false; END IF;
  SELECT x.* INTO r FROM ml.relacoes x JOIN ml.tipos_crm t ON t.chave = x.tipo AND t.funil
  WHERE x.pessoa_id = k.pessoa_id AND x.tipo = ml.tipo_do_contato(k.id) AND x.aberta AND NOT x.retornos_parados
    AND x.etapa IN ('conversando', 'interessado', 'lead', 'proposta_enviada') FOR UPDATE OF x;
  -- A data que o Jean marcou fica: gravar a volta aqui a apagaria (ml.data_do_jean_acaba).
  IF NOT FOUND OR r.retorno_marcado_em IS NOT NULL THEN RETURN false; END IF;
  IF r.volta_em = p_dia THEN RETURN true; END IF;
  -- Só adia: o dia que cairia antes do retorno de sempre não o antecipa.
  IF (p_dia + time '10:00') AT TIME ZONE 'America/Sao_Paulo' <= ml.somar_dias_uteis(now(), CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END) THEN RETURN false; END IF;
  UPDATE ml.relacoes SET volta_em = p_dia, atualizada_em = now() WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, r.id, k.missao_id, 'pessoa', 'etapa', 'Volta a falar em ' || to_char(p_dia, 'DD/MM') || ', o dia que a pessoa deu');
  PERFORM ml.agendar_retorno(r.id);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.combinar_a_volta(bigint, date) IS 'O dia que a pessoa deu na conversa vira a data do próximo retorno, em qualquer etapa antes da reunião (DEC-618). Só adia; não muda a contagem nem a data do Jean.';
REVOKE ALL ON FUNCTION ml.combinar_a_volta(bigint, date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.piso_do_retorno(p_contato bigint)
RETURNS timestamptz
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A última vez que ela disse um dia a este contato. Só é lido: nada fica gravado.
  SELECT ml.dia_de_retorno((d.dia + time '10:00') AT TIME ZONE 'America/Sao_Paulo')
  FROM (SELECT m.id, ml.dia_da_volta_prometida(m.texto, (COALESCE(m.enviada_em, m.criada_em) AT TIME ZONE 'America/Sao_Paulo')::date) AS dia
        FROM ml.mensagens m WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado = 'enviada' ORDER BY m.id DESC LIMIT 20) d
  WHERE d.dia IS NOT NULL ORDER BY d.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.piso_do_retorno(bigint) IS 'O dia em que a Maria disse que volta a falar: o próximo retorno não sai antes dele (DEC-618). Só um piso: não cria retorno, não muda a contagem nem a data do Jean.';
REVOKE ALL ON FUNCTION ml.piso_do_retorno(bigint) FROM PUBLIC;

-- O dia que a pessoa deu não leva retorno de venda a quem já está em teste ou é cliente.
CREATE OR REPLACE FUNCTION ml.data_do_retorno_escolhida(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O pedido da pessoa (também com o retorno dele já na fila: escrito, ele deixa de contar como aberto), o dia que ela deu para voltar a falar
  -- ou a data do Jean (a coluna do sql/315; lida assim, a ordem dos dois SQL não
  -- importa).
  SELECT COALESCE((SELECT ml.retorno_pedido_aberto(r.contato_id) IS NOT NULL
                          OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p JOIN ml.mensagens f ON f.id = p.mensagem_id
                                     WHERE p.contato_id = r.contato_id AND p.cancelado_em IS NULL AND f.estado = 'na_fila')
                          OR (r.volta_em IS NOT NULL AND r.retornos_feitos = 0 AND NOT ml.ja_passou_da_venda(r.id))
                          OR to_jsonb(r)->>'retorno_marcado_em' IS NOT NULL FROM ml.relacoes r WHERE r.id = p_relacao), false);
$fn$;

CREATE OR REPLACE FUNCTION ml.anotar_retorno_pedido(p_entrada bigint, p_contato bigint, p_quando text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.mensagens; v_q text := btrim(COALESCE(p_quando, '')); v_dia date; v_hora time; v_em timestamptz; v_id bigint; v_so boolean;
BEGIN
  IF v_q = '' OR p_entrada IS NULL THEN RETURN NULL; END IF;
  v_so := ml.so_responder_na_marca(p_contato);
  IF NOT v_so AND NOT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
       WHERE k.id = p_contato AND r.tipo = ml.tipo_do_contato(k.id) AND (r.etapa = 'perdido' OR r.parados_pelo_nao_em IS NOT NULL)) THEN
    -- Quem está em conversa e deu um dia (DEC-618): o retorno do CRM não sai antes dele. O dia tem de estar na frase da própria pessoa.
    IF v_q ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}([T ][0-9]{2}:[0-9]{2})?$' AND ml.pessoa_deu_o_dia(p_contato, p_entrada, (ml.data_do_jean(left(v_q, 10)) AT TIME ZONE 'America/Sao_Paulo')::date)
       AND ml.combinar_a_volta(p_contato, left(v_q, 10)::date) THEN
      RETURN jsonb_build_object('ok', true, 'para_em', (SELECT r.retorno_em FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
        WHERE k.id = p_contato AND r.tipo = ml.tipo_do_contato(k.id)));
    END IF;
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_e_so_responder');
  END IF;
  SELECT * INTO e FROM ml.mensagens WHERE id = p_entrada AND contato_id = p_contato AND direcao = 'entrada';
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_a_mensagem'); END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = p_contato AND x.direcao = 'entrada' AND x.id <= e.id
                   AND x.criada_em >= e.criada_em - interval '30 minutes' AND ml.pede_para_chamar(x.texto)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_o_pedido_na_frase');
  END IF;
  IF v_q !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}([T ][0-9]{2}:[0-9]{2})?$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'data_invalida'); END IF;
  BEGIN
    v_dia := left(v_q, 10)::date;
    v_hora := CASE WHEN length(v_q) > 10 THEN substr(v_q, 12, 5)::time ELSE time '10:00' END;
  EXCEPTION WHEN others THEN RETURN jsonb_build_object('ok', false, 'motivo', 'data_invalida');
  END;
  v_em := (v_dia + v_hora) AT TIME ZONE 'America/Sao_Paulo';
  IF v_em < now() + interval '5 minutes' OR v_dia > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_do_prazo');
  END IF;
  -- De quem tinha dito não (DEC-524): deixa de ser perdido, com a data. Quem não é "só responder" para aqui: o retorno é o da relação.
  IF ml.reabrir_pelo_pedido(p_contato, v_dia) THEN
    UPDATE ml.contatos SET estado = 'agora_nao' WHERE id = p_contato AND estado = 'sem_interesse';
  END IF;
  IF NOT v_so THEN RETURN jsonb_build_object('ok', true, 'para_em', (SELECT r.retorno_em FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
    WHERE k.id = p_contato AND r.tipo = ml.tipo_do_contato(k.id))); END IF;
  UPDATE ml.retornos_pedidos SET cancelado_em = now()
  WHERE contato_id = p_contato AND cancelado_em IS NULL
    AND (mensagem_id IS NULL OR EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.id = mensagem_id AND f.estado IN ('na_fila', 'descartada')));
  INSERT INTO ml.retornos_pedidos (contato_id, entrada_id, para_em, com_hora) VALUES (p_contato, e.id, v_em, length(v_q) > 10)
  RETURNING id INTO v_id;
  -- O "agora não" com o pedido volta no dia pedido (a volta da DEC-189, também no mesmo dia), e o acompanhamento do
  -- contato agenda o retorno na hora pedida.
  UPDATE ml.relacoes SET volta_em = v_dia, retornos_feitos = 0, ultimo_retorno_em = NULL
  WHERE contato_id = p_contato AND etapa = 'agora_nao' AND volta_em IS DISTINCT FROM v_dia;
  PERFORM ml.ajustar_acompanhamento(r.id) FROM ml.relacoes r WHERE r.contato_id = p_contato;
  RETURN jsonb_build_object('ok', true, 'pedido', v_id, 'para_em', v_em);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.agendar_retorno(p_relacao bigint)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_prev integer; v timestamptz; v_pedido timestamptz;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_prev := COALESCE((SELECT retornos FROM ml.missoes WHERE id = ml.missao_dos_retornos(r.id)), 2);
  v_pedido := (SELECT p.para_em FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(r.contato_id));
  -- A mensagem antiga dela espera o Jean (DEC-606): sem data, até ele responder.
  IF NOT r.aberta OR r.retorno_base_em IS NULL OR ml.velha_espera_o_jean(r.contato_id) THEN
    v := NULL;
  -- O retorno que a pessoa pediu, a quem só pediu a resposta (DEC-327): na hora pedida.
  ELSIF v_pedido IS NOT NULL THEN
    v := v_pedido;
  -- Quem nunca respondeu à abertura não recebe retorno dela (DEC-183; o retorno a frio é o lembrete do 23): o fim
  -- vem 5 dias úteis depois da última mensagem dela (DEC-228).
  -- O lead que chegou pelo site e ainda não respondeu (DEC-350, trava 109): como o contatado, sem retorno do CRM; a
  -- vez da entrada é a mensagem dela, e o fim vem 5 dias úteis depois.
  ELSIF r.etapa = 'contatado' OR (r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada')) THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, 5);
  ELSIF r.etapa = 'agora_nao' AND r.retornos_feitos = 0 AND r.volta_em IS NOT NULL THEN
    v := GREATEST((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo', r.retorno_base_em);
  -- O dia que a pessoa deu ("a gerente só volta dia 18/01"), em qualquer etapa da conversa: nunca antes dele (DEC-618).
  ELSIF r.etapa IN ('conversando', 'interessado', 'lead', 'proposta_enviada') AND r.retornos_feitos = 0 AND v_prev > 0 AND (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo' > r.retorno_base_em THEN
    v := ml.dia_de_retorno((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo');
  ELSIF r.retornos_feitos = 0 AND v_prev > 0 THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END);
  -- O 2º e o 3º da venda da RXSync (DEC-603): 6 e 14 dias depois da última conversa, com 3 e 6 dias, no mínimo, depois do anterior.
  ELSIF r.retornos_feitos IN (1, 2) AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    v := GREATEST(r.retorno_base_em + CASE r.retornos_feitos WHEN 1 THEN interval '6 days' ELSE interval '14 days' END,
                  COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + CASE r.retornos_feitos WHEN 1 THEN interval '3 days' ELSE interval '6 days' END);
  ELSIF r.retornos_feitos = 1 AND v_prev >= 2 THEN
    -- 7 dias depois da última mensagem dela, e nunca menos de 5 dias depois do primeiro retorno (o do "agora não" e o da
    -- proposta saem bem depois da base).
    v := GREATEST(r.retorno_base_em + interval '7 days', COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + interval '5 days');
  ELSE
    v := ml.somar_dias_uteis(COALESCE(r.ultimo_retorno_em, r.retorno_base_em), 3);
  END IF;
  -- O dia que a Maria disse é só um piso (DEC-618): adia o retorno que já viria, sem tocar na data do Jean nem no pedido da pessoa.
  IF v IS NOT NULL AND v_pedido IS NULL AND r.retorno_marcado_em IS NULL AND r.etapa IN ('conversando', 'interessado', 'lead', 'proposta_enviada')
     AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    v := GREATEST(v, ml.piso_do_retorno(r.contato_id));
  END IF;
  -- A data que o Jean marcou (DEC-569): vale ela. Se ela e a pessoa se falaram depois de ele marcar, o retorno também espera o
  -- intervalo da regra, e nunca sai antes da data dele. O que a própria pessoa pediu fica na hora pedida.
  IF v IS NOT NULL AND v_pedido IS NULL AND r.retorno_marcado_em IS NOT NULL AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    v := CASE WHEN r.retorno_base_em > r.retorno_marcado_no THEN GREATEST(v, r.retorno_marcado_em) ELSE r.retorno_marcado_em END;
  END IF;
  -- O 2º e o 3º, em dia útil, sem feriado. O 1º fica na data de sempre, e no feriado a ml.retorno_vale o segura.
  IF v_pedido IS NULL AND r.retorno_marcado_em IS NULL AND r.retornos_feitos IN (1, 2) AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN v := ml.dia_de_retorno(v); END IF;
  UPDATE ml.relacoes SET retorno_em = v WHERE id = p_relacao;
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.mover_etapa_pela_conversa(p_contato bigint, p_estado text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; r ml.relacoes; v_tipo text; v_etapa text; v_motivo text; v_rel bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF k.pessoa_id IS NULL THEN RETURN NULL; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF v_tipo IS NULL OR NOT COALESCE((SELECT funil FROM ml.tipos_crm WHERE chave = v_tipo), false) THEN RETURN NULL; END IF;
  v_etapa := CASE p_estado WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead'
                           WHEN 'sem_interesse' THEN 'perdido' WHEN 'nao_atende' THEN 'perdido' WHEN 'agora_nao' THEN 'agora_nao' END;
  v_motivo := CASE p_estado WHEN 'sem_interesse' THEN 'sem_interesse' WHEN 'nao_atende' THEN 'nao_atende' END;
  IF v_etapa IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = v_tipo FOR UPDATE;
  IF NOT FOUND THEN
    IF v_etapa IN ('perdido', 'agora_nao') THEN RETURN NULL; END IF;
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, missao_origem_id, ultima_conversa_em)
    VALUES (k.pessoa_id, v_tipo, v_etapa, k.id, k.missao_id, now()) RETURNING id INTO v_rel;
  ELSE
    -- O ganho e o que o Jean decidiu (o perdido, o "agora não") só mudam por frase dele.
    IF r.etapa = 'ganho' OR (r.etapa_por = 'jean' AND r.etapa IN ('perdido', 'agora_nao')) THEN RETURN NULL; END IF;
    -- O perdido que ela marcou e que volta com interesse volta a lead (DEC-523, trava 156).
    IF r.etapa = 'perdido' AND v_etapa = 'interessado' THEN v_etapa := 'lead'; END IF;
    IF v_etapa = 'perdido' THEN
      -- Na venda da RXSync, o "não" que o servidor reconhece fecha também o lead e a proposta (DEC-607), menos quem já está em teste ou é cliente. A volta que a IA ainda não leu
      -- é da ml.desfazer_volta. Nas outras vendas, o lead continua lead (DEC-104).
      IF NOT (r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao')
              OR (r.tipo = 'venda_rxsync' AND r.etapa IN ('lead', 'proposta_enviada') AND r.antes_da_volta IS NULL AND NOT ml.ja_passou_da_venda(r.id) 
                  AND (ml.nao_reconhecido(k.id, NULL) OR COALESCE(current_setting('ml.nao_certo', true), '') = k.id::text))) THEN RETURN NULL; END IF;
    -- O "agora não" pela conversa só no interessado (DEC-189): do lead em diante, a IA não rebaixa (DEC-104).
    ELSIF v_etapa = 'agora_nao' THEN
      IF r.etapa NOT IN ('contatado', 'conversando', 'interessado') THEN RETURN NULL; END IF;
    ELSIF NOT (r.etapa IN ('perdido', 'agora_nao') OR ml.ordem_da_etapa(r.etapa) < ml.ordem_da_etapa(v_etapa)) THEN
      RETURN NULL;
    END IF;
    UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'ela', contato_id = k.id,
      missao_origem_id = k.missao_id, atualizada_em = now(),
      fim = NULL, volta_em = CASE WHEN v_etapa = 'agora_nao'
        -- O dia que a pessoa deu, no meio da conversa, passa para a etapa nova (DEC-618). O do "agora não" acaba quando ela volta com interesse.
        OR (r.etapa IN ('conversando', 'interessado', 'lead') AND v_etapa IN ('interessado', 'lead') AND volta_em > (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN volta_em END
    WHERE id = r.id;
    v_rel := r.id;
  END IF;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, v_rel, k.missao_id, 'ela', 'etapa',
          'Etapa: ' || replace(v_etapa, '_', ' ') || COALESCE(' (' || replace(v_motivo, '_', ' ') || ')', '') || ', pela conversa');
  -- O acompanhamento abre ou fecha com a etapa (DEC-184).
  PERFORM ml.ajustar_acompanhamento(v_rel);
  RETURN v_rel;
END
$fn$;

-- ---------- 4. A promessa ----------
CREATE OR REPLACE FUNCTION ml.promessa_da_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_raiz bigint := COALESCE(NEW.parte_de, NEW.id); v_quando timestamptz := COALESCE(NEW.enviada_em, now());
  p record; v_tipo text; v_ditas text; v_email text; v_pedido text; v_por text; v_antes boolean; r ml.mensagens;
BEGIN
  IF NEW.contato_id IS NULL THEN RETURN NULL; END IF;

  -- Chegou o endereço depois da promessa (ou a pessoa corrigiu): entra na pendência aberta, e o Jean recebe o certo.
  IF NEW.direcao = 'entrada' THEN
    IF TG_OP = 'INSERT' AND position('@' IN COALESCE(NEW.texto, '')) > 0 THEN
      v_email := ml.email_no_texto(NEW.texto);
      UPDATE ml.promessas SET email = v_email, email_avisado_em = NULL
      WHERE contato_id = NEW.contato_id AND tipo = 'email' AND fechada_em IS NULL AND v_email IS NOT NULL AND email IS DISTINCT FROM v_email;
    END IF;
    RETURN NULL;
  END IF;

  -- Só o que saiu de verdade: a retida, a descartada e a da fila não prometem nada a ninguém.
  IF NEW.direcao <> 'saida' OR NEW.estado <> 'enviada' OR (TG_OP = 'UPDATE' AND OLD.estado IS NOT DISTINCT FROM 'enviada') THEN RETURN NULL; END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.tipo <> 'grupo' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL) THEN RETURN NULL; END IF;

  -- Cumprida: o recado do Jean, a resposta dele (a liberada ou a escrita com a orientação da escalada) ou o material.
  SELECT * INTO r FROM ml.mensagens WHERE id = v_raiz;
  v_por := CASE
    WHEN EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = COALESCE(NEW.lote_id, r.lote_id) AND l.tipo = 'recado') THEN 'recado'
    WHEN NEW.tipo = 'material' THEN 'material'
    WHEN NEW.liberada_pelo_jean OR NEW.palavras_do_jean OR r.liberada_pelo_jean OR r.palavras_do_jean
      OR EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = NEW.contato_id AND e.estado = 'usada'
                   -- A frase do roteiro que saiu no lugar da resposta (sql/244) não é resposta do Jean.
                   AND e.frase_roteiro_em IS NULL AND e.usada_em BETWEEN r.criada_em - interval '2 seconds' AND r.criada_em + interval '2 seconds') THEN 'resposta' END;
  IF v_por IS NOT NULL THEN
    UPDATE ml.promessas x SET fechada_em = v_quando, fechada_por = v_por, email = NULL
    WHERE x.contato_id = NEW.contato_id AND x.fechada_em IS NULL
      -- O material cumpre o "te mando", nunca o "vou confirmar". A resposta do Jean cumpre o "vou confirmar", e o "te mando"
      -- só se ela mesma entrega ou conta a entrega: a resposta sobre outro assunto não fecha. O pedido por e-mail só o recado
      -- ou o Jean pelo CRM fecham.
      AND CASE WHEN x.tipo = 'agenda' THEN false WHEN v_por = 'recado' THEN true WHEN v_por = 'material' THEN x.tipo = 'mandar'
          ELSE x.tipo = 'retorno' OR (x.tipo = 'mandar' AND 'mandar' = ANY (ml.promessas_cumpridas(NEW.texto))) END
      -- A outra parte da mesma mensagem não cumpre o que a primeira prometeu.
      AND (v_por = 'material' OR x.mensagem_id IS NULL
           OR NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.id = x.mensagem_id AND COALESCE(y.parte_de, y.id) = v_raiz));
  END IF;

  -- O "volto a falar no dia 18/01" (DEC-618): o retorno dela que saiu cumpre, se ela não prometeu também uma resposta, na mesma
  -- mensagem ou depois.
  IF NEW.retorno OR r.retorno THEN
    UPDATE ml.promessas x SET fechada_em = v_quando, fechada_por = 'retorno'
    WHERE x.contato_id = NEW.contato_id AND x.tipo = 'retorno' AND x.fechada_em IS NULL
      AND ml.dia_da_volta_prometida(x.prometido, (x.prometida_em AT TIME ZONE 'America/Sao_Paulo')::date) IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.id = x.mensagem_id AND COALESCE(y.parte_de, y.id) = v_raiz)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens y, ml.promessas_no_texto(y.texto) n
        WHERE y.contato_id = x.contato_id AND y.direcao = 'saida' AND y.estado = 'enviada' AND COALESCE(y.enviada_em, y.criada_em) >= x.prometida_em AND COALESCE(y.parte_de, y.id) <> v_raiz
          AND n.tipo = 'retorno' AND ml.dia_da_volta_prometida(n.prometido, (COALESCE(y.enviada_em, y.criada_em) AT TIME ZONE 'America/Sao_Paulo')::date) IS NULL);
  END IF;

  -- A da agenda em foto (DEC-596) só a mensagem que conta à clínica que está lançado, com o Jean já tendo confirmado, fecha.
  IF EXISTS (SELECT 1 FROM ml.promessas x WHERE x.contato_id = NEW.contato_id AND x.tipo = 'agenda' AND x.fechada_em IS NULL)
     AND ml.agenda_no_texto(NEW.texto) && ARRAY['lancou_a_agenda', 'pode_conectar'] AND NOT ml.espera_a_agenda(NEW.contato_id) THEN
    UPDATE ml.promessas x SET fechada_em = v_quando, fechada_por = CASE WHEN v_por = 'recado' THEN 'recado' ELSE 'resposta' END
    WHERE x.contato_id = NEW.contato_id AND x.tipo = 'agenda' AND x.fechada_em IS NULL;
  END IF;

  -- O texto do material é só o nome do arquivo.
  IF NEW.tipo = 'material' THEN RETURN NULL; END IF;

  -- Prometida: uma pendência por tipo. A promessa repetida não muda a data da primeira.
  FOR p IN SELECT q.tipo, (array_agg(q.prometido ORDER BY ml.prazo_da_promessa(v_quando, q.prometido), q.prometido))[1] AS prometido -- a que vence antes
           FROM (SELECT CASE WHEN n.tipo = 'retorno' AND ml.promessa_da_agenda(NEW.contato_id, n.prometido) THEN 'agenda' ELSE n.tipo END AS tipo, n.prometido
                 FROM ml.promessas_no_texto(NEW.texto) n) q GROUP BY q.tipo LOOP
    v_tipo := p.tipo; v_email := NULL; v_pedido := NULL;
    IF v_tipo = 'mandar' THEN
      -- O pedido por e-mail: a pessoa pediu ou passou o endereço nas últimas mensagens, ou a própria promessa fala em e-mail.
      SELECT string_agg(ml.simplificar(q.texto), ' ' ORDER BY q.id), (array_agg(q.e ORDER BY q.id DESC) FILTER (WHERE q.e IS NOT NULL))[1] INTO v_ditas, v_email
      FROM (SELECT m.id, m.texto, ml.email_no_texto(m.texto) AS e FROM ml.mensagens m WHERE m.contato_id = NEW.contato_id AND m.direcao = 'entrada'
              AND m.criada_em > v_quando - interval '2 days' ORDER BY m.id DESC LIMIT 6) q;
      IF v_email IS NOT NULL OR ml.simplificar(p.prometido) ~ '\me-?mail\M'
         OR COALESCE(v_ditas, '') ~ '\m(por|no|pro|para o|pelo|via|meu|ao) (meu )?e-?mail\M' THEN
        v_tipo := 'email';
        v_ditas := COALESCE(v_ditas, '') || ' ' || ml.simplificar(p.prometido);
        v_pedido := CASE WHEN v_ditas ~ '\mproposta' THEN 'proposta' WHEN v_ditas ~ '\morcamento' THEN 'orcamento'
          WHEN v_ditas ~ '\mapresentacao' THEN 'apresentacao' WHEN v_ditas ~ '\mcontrato' THEN 'contrato'
          WHEN v_ditas ~ '\m(material|materiais|catalogo|folder|portfolio|pdf)' THEN 'material' END;
        v_email := COALESCE(v_email, (SELECT ml.email_no_texto(k.email) FROM ml.contatos k WHERE k.id = NEW.contato_id));
      END IF;
    END IF;
    v_antes := v_tipo <> 'agenda' AND ml.dia_da_volta_prometida(p.prometido, (v_quando AT TIME ZONE 'America/Sao_Paulo')::date) IS NULL
      AND EXISTS (SELECT 1 FROM ml.promessas x WHERE x.contato_id = NEW.contato_id AND x.tipo = v_tipo AND x.fechada_em IS NULL AND x.prazo_em > ml.prazo_da_promessa(v_quando, p.prometido));
    INSERT INTO ml.promessas (contato_id, mensagem_id, tipo, prometido, pedido, email, prometida_em, prazo_em)
    VALUES (NEW.contato_id, NEW.id, v_tipo, p.prometido, v_pedido, v_email, v_quando,
      -- A da agenda não vence antes de as fotos chegarem.
      CASE WHEN v_tipo = 'agenda' AND NOT ml.chegou_a_agenda(NEW.contato_id) THEN 'infinity' ELSE ml.prazo_da_promessa(v_quando, p.prometido) END)
    ON CONFLICT (contato_id, tipo) WHERE fechada_em IS NULL
    DO UPDATE SET email = COALESCE(ml.promessas.email, EXCLUDED.email), pedido = COALESCE(ml.promessas.pedido, EXCLUDED.pedido),
      -- A promessa de resposta que vence antes da que já esperava ("volto dia 18/01" e, depois, "vou confirmar") passa a valer (DEC-618).
      prazo_em = CASE WHEN v_antes THEN EXCLUDED.prazo_em ELSE ml.promessas.prazo_em END,
      prometido = CASE WHEN v_antes THEN EXCLUDED.prometido ELSE ml.promessas.prometido END,
      mensagem_id = CASE WHEN v_antes THEN EXCLUDED.mensagem_id ELSE ml.promessas.mensagem_id END,
      prometida_em = CASE WHEN v_antes THEN EXCLUDED.prometida_em ELSE ml.promessas.prometida_em END;
  END LOOP;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  -- A pendência nunca impede a mensagem de ficar marcada como enviada (senão ela sairia de novo). Só o tipo do erro.
  RAISE WARNING 'ml.promessa_da_mensagem: %', SQLSTATE;
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.promessas_a_avisar()
RETURNS TABLE (aviso text, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_agora timestamp := now() AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar OR extract(isodow FROM v_agora) > 5 OR ml.feriado_nacional(v_agora::date)
     OR NOT ml.dentro_da_janela(ml.janela_padrao(), now()) THEN RETURN; END IF;
  RETURN QUERY
  WITH u AS (
    UPDATE ml.promessas p SET email_avisado_em = now()
    WHERE p.id IN (SELECT x.id FROM ml.promessas x WHERE x.tipo = 'email' AND x.fechada_em IS NULL AND x.email IS NOT NULL AND x.email_avisado_em IS NULL
                   ORDER BY x.id LIMIT 5 FOR UPDATE SKIP LOCKED)
    RETURNING p.*)
  SELECT 'promessa_email'::text, k.missao_id, jsonb_strip_nulls(jsonb_build_object('contato', k.id, 'nome', k.nome, 'final', right(k.numero, 4),
           'marca', (SELECT ma.nome FROM ml.marcas ma WHERE ma.marca = k.marca AND ma.marca <> 'jean'), 'email', u.email, 'pedido', u.pedido))::text
  FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id;
  RETURN QUERY
  WITH quem AS (
    SELECT x.contato_id FROM ml.promessas x WHERE x.fechada_em IS NULL AND x.avisada_em IS NULL AND x.prazo_em <= now()
      -- O pedido por e-mail avisado agora não avisa duas vezes na mesma rodada.
      AND x.email_avisado_em IS DISTINCT FROM now()
    GROUP BY x.contato_id ORDER BY min(x.prazo_em), x.contato_id LIMIT 5
  ), u AS (
    UPDATE ml.promessas p SET avisada_em = now() FROM quem
    WHERE p.contato_id = quem.contato_id AND p.fechada_em IS NULL AND p.avisada_em IS NULL AND p.prazo_em <= now()
      AND p.email_avisado_em IS DISTINCT FROM now()
    RETURNING p.*)
  SELECT 'promessa_vencida'::text, k.missao_id, jsonb_strip_nulls(jsonb_build_object('contato', k.id, 'nome', k.nome, 'final', right(k.numero, 4),
           'marca', (SELECT ma.nome FROM ml.marcas ma WHERE ma.marca = k.marca AND ma.marca <> 'jean'),
           'desde', ml.quando_foi(min(u.prometida_em)), 'quantas', count(*), 'prometido', (array_agg(u.prometido ORDER BY u.prometida_em, u.id))[1],
           -- O dia que ela mesma disse, quando a frase traz um (DEC-618).
           'dia', to_char((array_agg(ml.dia_prometido(u.prometido, (u.prometida_em AT TIME ZONE 'America/Sao_Paulo')::date) ORDER BY u.prometida_em, u.id))[1], 'DD/MM')))::text
  FROM u JOIN ml.contatos k ON k.id = u.contato_id GROUP BY k.id ORDER BY min(u.prazo_em), k.id;
END
$fn$;

-- ---------- 5. As que já esperam: só o prazo ----------
-- A avisada continua avisada: o prazo novo não gera outro aviso.
UPDATE ml.promessas p SET prazo_em = ml.prazo_da_promessa(p.prometida_em, p.prometido)
WHERE p.fechada_em IS NULL AND p.tipo <> 'agenda' AND ml.dia_prometido(p.prometido, (p.prometida_em AT TIME ZONE 'America/Sao_Paulo')::date) IS NOT NULL
  AND p.prazo_em < ml.prazo_da_promessa(p.prometida_em, p.prometido)
  -- Com outra promessa do mesmo tipo, sem dia, na mesma mensagem ou depois, o prazo de antes fica: é o dela.
  AND NOT EXISTS (SELECT 1 FROM ml.mensagens y, ml.promessas_no_texto(y.texto) n
    WHERE y.contato_id = p.contato_id AND y.direcao = 'saida' AND y.estado = 'enviada' AND COALESCE(y.enviada_em, y.criada_em) >= p.prometida_em
      AND n.tipo = CASE p.tipo WHEN 'email' THEN 'mandar' ELSE p.tipo END
      AND ml.dia_prometido(n.prometido, (COALESCE(y.enviada_em, y.criada_em) AT TIME ZONE 'America/Sao_Paulo')::date) IS NULL);
