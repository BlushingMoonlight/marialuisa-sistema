-- 160_aviso_com_contexto.sql — Os avisos ao Jean como uma pessoa contando: o contexto de quem é a pessoa antes da
-- novidade (DEC-375, trava 111).
--
-- O que é: o pedido do Jean de 08/12/2026, passado pelo orquestrador em 10/12. O Jean não tem o banco na cabeça, e o
--   aviso de um contato precisa dizer quem é a pessoa e o que já aconteceu antes de dizer o que houve.
--   - a coluna numero_trocado_em da ml.contatos e o gatilho que a marca quando o número do contato muda (a mesma pessoa
--     que voltou com outro número, DEC-356): o aviso diz "desta vez com outro número";
--   - ml.quando_foi (nova): a data como uma pessoa diz ("hoje", "ontem", "na semana passada");
--   - ml.contexto_do_aviso (nova): o 30, antes de montar o aviso, acha o contato do aviso (pelo número dele no banco,
--     pela escalada, ou pela marca, o final do número e o primeiro nome) e devolve só fatos do banco: se a pessoa já era
--     conhecida e desde quando, a última coisa que aconteceu (conversou comigo, eu escrevi sem resposta, passou pelo
--     site), a etapa do CRM, a empresa do CRM e se o número mudou. Nunca texto de conversa nem o número inteiro.
-- Quem usa: o 30 (o nó "Ler o nome da missão").
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE e DROP TRIGGER IF EXISTS.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS numero_trocado_em timestamptz;
COMMENT ON COLUMN ml.contatos.numero_trocado_em IS 'Quando o número do contato mudou para outro (a mesma pessoa que voltou com outro número, DEC-356): o aviso diz "desta vez com outro número" (DEC-375).';

CREATE OR REPLACE FUNCTION ml.marcar_numero_trocado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF OLD.numero_hmac IS NOT NULL AND NEW.numero_hmac IS DISTINCT FROM OLD.numero_hmac AND NEW.apagado_em IS NULL
     AND NEW.esquecido_em IS NULL THEN
    NEW.numero_trocado_em := now();
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_numero_trocado() IS 'Gatilho da ml.contatos: marca quando o número do contato muda para outro (DEC-356, DEC-375); o esquecer e o apagar não contam.';
REVOKE ALL ON FUNCTION ml.marcar_numero_trocado() FROM PUBLIC;
DROP TRIGGER IF EXISTS contatos_numero_trocado ON ml.contatos;
CREATE TRIGGER contatos_numero_trocado BEFORE UPDATE OF numero_hmac ON ml.contatos
  FOR EACH ROW EXECUTE FUNCTION ml.marcar_numero_trocado();

-- A data como uma pessoa diz, no horário de Brasília.
CREATE OR REPLACE FUNCTION ml.quando_foi(p_em timestamptz, p_agora timestamptz DEFAULT now())
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_em IS NULL THEN NULL
    WHEN d <= 0 THEN 'hoje'
    WHEN d = 1 THEN 'ontem'
    WHEN d < 7 THEN 'há ' || d || ' dias'
    WHEN d < 14 THEN 'na semana passada'
    WHEN d < 60 THEN 'há ' || (d / 7) || ' semanas'
    WHEN d < 365 THEN 'há ' || (d / 30) || CASE WHEN d / 30 = 1 THEN ' mês' ELSE ' meses' END
    ELSE 'há mais de um ano' END
  FROM (SELECT (p_agora AT TIME ZONE 'America/Sao_Paulo')::date - (p_em AT TIME ZONE 'America/Sao_Paulo')::date AS d) x;
$fn$;
COMMENT ON FUNCTION ml.quando_foi(timestamptz, timestamptz) IS 'A data como uma pessoa diz ("hoje", "ontem", "há 3 dias", "na semana passada"), para os avisos ao Jean (DEC-375).';
REVOKE ALL ON FUNCTION ml.quando_foi(timestamptz, timestamptz) FROM PUBLIC;

-- O contexto do aviso. O contato: o "contato" do detalhe (o aviso da resposta), o da escalada (a pergunta e a resposta
-- retida), senão o da marca com o mesmo final de número e o mesmo primeiro nome (o lead novo, a retomada, o lead, o
-- "quer fechar" e o "precisa de você"), com a prova de que é ele; mais de um, ou faltando algo, nenhum (não chuta).
-- Tudo o que conta como antes é da marca do contato (trava 82): a relação de outro negócio nunca entra. O que conta
-- como antes: o que aconteceu até 15 minutos atrás (a novidade do aviso não é o passado dela).
CREATE OR REPLACE FUNCTION ml.contexto_do_aviso(p_evento text, p_missao text, p_detalhe text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  d jsonb; k ml.contatos; v_id bigint; v_marca text; v_final text; v_nome text; v_ids bigint[];
  v_evento timestamptz := now(); v_corte timestamptz;
  v_primeira timestamptz; v_entrada timestamptz; v_saida timestamptz; v_etapa text; v_empresa text; v_ultima text;
BEGIN
  IF COALESCE(p_evento, '') NOT IN ('lead_novo', 'retomada', 'contato_respondeu', 'lead', 'quer_fechar', 'precisa_do_jean',
                                    'pergunta_ao_jean', 'resposta_retida') THEN RETURN NULL; END IF;
  BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN NULL; END;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  IF COALESCE(d->>'contato', '') ~ '^[0-9]{1,18}$' THEN
    v_id := (d->>'contato')::bigint;
  ELSIF COALESCE(d->>'escalada', '') ~ '^[0-9]{1,18}$' THEN
    SELECT e.contato_id INTO v_id FROM ml.escaladas e WHERE e.id = (d->>'escalada')::bigint;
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
  SELECT left(ml.frase_limpa(e.nome, 60), 60) INTO v_empresa
  FROM ml.pessoas p JOIN ml.empresas e ON e.id = p.empresa_id WHERE p.id = k.pessoa_id;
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
    'outro_numero', CASE WHEN k.numero_trocado_em > now() - interval '1 day' THEN true END));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_do_aviso(text, text, text) IS 'Workflow 30: o contexto do aviso de um contato (DEC-375, trava 111): se a pessoa já era conhecida e desde quando, a última coisa que aconteceu, a etapa do CRM, a empresa do CRM e se o número mudou; só fatos do banco, nunca texto de conversa nem o número; sem achar um contato só, nada.';
REVOKE ALL ON FUNCTION ml.contexto_do_aviso(text, text, text) FROM PUBLIC;
