-- 407_retornos_contam_todas.sql — O retorno da RXSync conta tudo o que ela já mandou sem resposta, e respeita os dias da Política (DEC-668; travas 52 e 165).
-- Quem usa: o 61 (ml.retornos_a_fazer), o 21 (ml.gravar_retorno) e os textos aprovados do link e da conta.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: a data do próximo retorno das vendas abertas da RXSync. Nada sai a contato e nada liga.
-- O que é: a conta era só dos retornos dela. O recado que o Jean mandou e o texto aprovado não entravam, e a pessoa podia receber a 4ª mensagem sem ter respondido.
--   A Política da RXSync (v48) promete até 3 vezes, no 1º, 3º e 7º dia, a quem recebeu o link do teste ou criou a conta e não conectou.
-- O que fica: a data que a pessoa pediu ou que o Jean marcou, o dia combinado com a clínica (também a volta do recesso, DEC-589), e a ordem dele de voltar os retornos, que recomeça a conta.
-- Funções recriadas a partir da última versão: retornos_maximos (343), agendar_retorno (357), para_o_retorno_fixo (315).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.iniciativas_sem_resposta(p_relacao bigint)
RETURNS integer LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Em quantos dias ela escreveu depois da última resposta, sem contar a própria resposta. O envio incerto conta como saído.
  WITH r AS (
    SELECT x.id, x.pessoa_id, x.ultima_resposta_em, GREATEST(x.ultima_resposta_em,
      (SELECT max(a.quando) FROM ml.atividades a WHERE a.relacao_id = x.id AND a.texto ILIKE '%os retornos volta%')) AS desde
    FROM ml.relacoes x WHERE x.id = p_relacao),
  m AS (
    SELECT COALESCE(s.enviada_em, s.enviando_em, s.criada_em) AS em, r.ultima_resposta_em, r.desde,
      s.retorno OR s.iniciativa IS NOT NULL OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = s.lote_id AND l.tipo IN ('recado', 'retomada')) AS dela
    FROM r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync' JOIN ml.mensagens s ON s.contato_id = k.id
    WHERE s.direcao = 'saida' AND (s.estado = 'enviada' OR s.estado = 'retida' AND s.motivo = 'envio_incerto')
      AND COALESCE(s.enviada_em, s.enviando_em, s.criada_em) > r.ultima_resposta_em),
  d AS (SELECT m.*, (m.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia, min((m.em AT TIME ZONE 'America/Sao_Paulo')::date) OVER () AS primeiro FROM m)
  SELECT count(DISTINCT dia)::integer FROM d WHERE em > desde AND (dela OR (dia > primeiro AND em > ultima_resposta_em + interval '24 hours'));
$fn$;
COMMENT ON FUNCTION ml.iniciativas_sem_resposta(bigint) IS 'Em quantos dias ela escreveu à pessoa da venda da RXSync depois da última resposta: o retorno, o recado do Jean e o texto aprovado (DEC-668).';
REVOKE ALL ON FUNCTION ml.iniciativas_sem_resposta(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.tem_dia_prometido(p_relacao bigint)
RETURNS boolean LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync'
    WHERE r.id = p_relacao AND r.tipo = 'venda_rxsync' AND r.ultima_resposta_em IS NOT NULL
      AND (ml.ja_criou_a_conta(k.id) OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada' AND ml.tem_o_link('rxsync', m.texto))));
$fn$;
COMMENT ON FUNCTION ml.tem_dia_prometido(bigint) IS 'A pessoa recebeu o link do teste ou criou a conta: a Política da RXSync promete até 3 vezes, no 1º, 3º e 7º dia (DEC-668).';
REVOKE ALL ON FUNCTION ml.tem_dia_prometido(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.dia_combinado(p_relacao bigint)
RETURNS timestamptz LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O dia combinado com a clínica depois da última resposta, também o que ainda não chegou: o que a pessoa deu, o que a Maria disse a ela e a volta do recesso.
  SELECT GREATEST((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo',
    (SELECT max((ml.dia_da_volta_prometida(m.texto, (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date) + time '10:00') AT TIME ZONE 'America/Sao_Paulo') FROM ml.mensagens m
      WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em > r.ultima_resposta_em),
    (SELECT max((d.dia + CASE WHEN d.dia < d.quando THEN interval '1 year' ELSE interval '0' END + time '10:00') AT TIME ZONE 'America/Sao_Paulo')
      FROM (SELECT (a.quando AT TIME ZONE 'America/Sao_Paulo')::date AS quando, to_date(right(a.texto, 5) || '/' || to_char(a.quando AT TIME ZONE 'America/Sao_Paulo', 'YYYY'), 'DD/MM/YYYY') AS dia
            FROM ml.atividades a WHERE a.relacao_id = r.id AND a.quando > r.ultima_resposta_em AND a.texto ~ '^A clínica está fechada: o retorno espera até (0[1-9]|[12][0-9]|3[01])/(0[1-9]|1[0-2])$' AND right(a.texto, 5) <> '29/02') d))
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.dia_combinado(bigint) IS 'O dia combinado com a clínica (o que ela deu, o que a Maria disse, a volta do recesso): o prazo do 7º dia conta a partir dele (DEC-668).';
REVOKE ALL ON FUNCTION ml.dia_combinado(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.conta_os_dias_de(p_relacao bigint)
RETURNS timestamptz LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A última resposta; depois dela, o dia combinado que já chegou e a ordem do Jean de voltar os retornos.
  SELECT GREATEST(r.ultima_resposta_em, CASE WHEN ml.dia_combinado(r.id) <= now() THEN ml.dia_combinado(r.id) END,
    (SELECT max(a.quando) FROM ml.atividades a WHERE a.relacao_id = r.id AND a.texto ILIKE '%os retornos volta%'))
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.conta_os_dias_de(bigint) IS 'De quando se contam o 1º, o 3º e o 7º dia do retorno (DEC-668).';
REVOKE ALL ON FUNCTION ml.conta_os_dias_de(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.teto_prometido(p_relacao bigint, p_maximo integer)
RETURNS integer LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_maximo <= 0 OR r.tipo <> 'venda_rxsync' OR r.retornos_parados OR r.ultima_resposta_em IS NULL OR ml.data_do_retorno_escolhida(r.id) THEN p_maximo
    -- Passou o 7º dia (ou o dia útil seguinte), contado da última resposta ou do dia combinado, o que for depois: nenhum outro.
    WHEN ml.tem_dia_prometido(r.id) AND (now() AT TIME ZONE 'America/Sao_Paulo')::date > (ml.dia_de_retorno(GREATEST(ml.conta_os_dias_de(r.id), ml.dia_combinado(r.id)) + interval '7 days') AT TIME ZONE 'America/Sao_Paulo')::date
      THEN LEAST(p_maximo, r.retornos_feitos)
    ELSE LEAST(p_maximo, r.retornos_feitos + GREATEST(0, 3 - ml.iniciativas_sem_resposta(r.id))) END
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.teto_prometido(bigint, integer) IS 'O máximo de retornos da venda da RXSync, com o que já saiu sem resposta e o 7º dia da Política (DEC-668).';
REVOKE ALL ON FUNCTION ml.teto_prometido(bigint, integer) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.retornos_maximos(p_relacao bigint)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.teto_prometido(r.id, CASE WHEN r.etapa = 'contatado' THEN 0
              -- Na prospecção, a missão encerrada só responde (DEC-434): nenhum retorno depois do fim, nem o combinado com
              -- quem tem a conversa aberta. Sem retorno, a relação chega ao fim (a ml.fim_dos_retornos); se a pessoa
              -- escrever, ela responde (DEC-178).
              WHEN EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)
                           AND mi.papel = 'prospeccao' AND mi.estado = 'encerrada') THEN 0
              WHEN r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada') THEN 0
              -- Depois do "não é comigo", o pedido de encaminhamento foi o único (DEC-364): quem indicou alguém não recebe retorno.
              WHEN EXISTS (SELECT 1 FROM ml.indicacoes i WHERE i.de_contato = r.contato_id) THEN 0
              -- A venda da RXSync, com quem já respondeu: até 3 (DEC-603); com o briefing sem retorno, nenhum.
              WHEN COALESCE((SELECT mi.retornos FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)), 1) > 0 AND ml.tem_tres_retornos(r.id) THEN
                -- O que pode ter saído (o envio incerto) depois da última resposta gasta uma vez: nunca mais de 3.
                3 - LEAST(2, (SELECT count(*) FROM ml.mensagens f WHERE f.contato_id = r.contato_id AND f.retorno AND f.parte_de IS NULL AND f.estado = 'retida' AND f.motivo = 'envio_incerto' AND f.criada_em > r.ultima_resposta_em))::integer
              -- Sem resposta, um retorno só (DEC-364), mesmo com o briefing pedindo 2.
              ELSE LEAST(COALESCE((SELECT mi.retornos FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)), 1), 1) END)
  FROM ml.relacoes r WHERE r.id = p_relacao;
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
  -- Quem recebeu o link do teste ou criou a conta (DEC-668): no 1º, 3º e 7º dia da última resposta, contando tudo o que já saiu sem resposta.
  ELSIF v_prev > 0 AND r.etapa <> 'agora_nao' AND ml.tem_dia_prometido(r.id) AND ml.iniciativas_sem_resposta(r.id) < 3 THEN
    v := ml.dia_de_retorno(GREATEST(ml.conta_os_dias_de(r.id) + CASE ml.iniciativas_sem_resposta(r.id) WHEN 0 THEN interval '1 day' WHEN 1 THEN interval '3 days' ELSE interval '7 days' END,
                                    r.retorno_base_em + interval '1 day', r.ultimo_retorno_em + interval '2 days'));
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

CREATE OR REPLACE FUNCTION ml.para_o_retorno_fixo(p_contato bigint, p_momento text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH rel AS (SELECT r.* FROM ml.contatos k JOIN ml.relacoes r ON r.pessoa_id = k.pessoa_id JOIN ml.tipos_crm t ON t.chave = r.tipo
               WHERE k.id = p_contato AND t.negocio = 'rxsync')
  SELECT CASE
    -- O texto do link e o da conta também param no 3º contato sem resposta, contando o recado e o retorno do CRM (DEC-668).
    WHEN p_momento ~ '^(link|conta)_' AND EXISTS (SELECT 1 FROM rel WHERE ultima_resposta_em IS NOT NULL AND ml.iniciativas_sem_resposta(rel.id) >= 3) THEN 'prazo'
    WHEN k.estado IN ('sem_interesse', 'nao_atende') OR EXISTS (SELECT 1 FROM rel WHERE etapa = 'perdido' OR parados_pelo_nao_em IS NOT NULL) THEN 'sem_interesse'
    -- A pessoa combinou outra data: vale a dela. E a que o Jean marcou, enquanto o retorno dela não acontece, vale igual (DEC-569).
    WHEN ml.retorno_pedido_aberto(k.id) IS NOT NULL
      OR EXISTS (SELECT 1 FROM rel WHERE etapa = 'agora_nao' OR volta_em >= (now() AT TIME ZONE 'America/Sao_Paulo')::date OR retorno_marcado_em IS NOT NULL) THEN 'resolvido'
    WHEN p_momento ~ '^link_' AND (ml.ja_criou_a_conta(k.id)
      OR EXISTS (SELECT 1 FROM rel WHERE etapa IN ('reuniao_marcada', 'reuniao_feita', 'ganho'))) THEN 'resolvido' END
  FROM ml.contatos k WHERE k.id = p_contato;
$fn$;

-- As vendas abertas da RXSync seguem a conta nova; nenhuma data é antecipada, nem a da conversa parada, segurada ou com a data escolhida.
DO $do$
DECLARE x record; v timestamptz;
BEGIN
  FOR x IN SELECT r.id, r.retorno_em FROM ml.relacoes r WHERE r.tipo = 'venda_rxsync' AND r.aberta AND NOT r.retornos_parados AND r.retorno_em IS NOT NULL
             AND r.ultima_resposta_em IS NOT NULL AND NOT ml.data_do_retorno_escolhida(r.id) ORDER BY r.id LOOP
    v := ml.agendar_retorno(x.id);
    IF v < x.retorno_em THEN UPDATE ml.relacoes SET retorno_em = x.retorno_em WHERE id = x.id; END IF;
  END LOOP;
END
$do$;
