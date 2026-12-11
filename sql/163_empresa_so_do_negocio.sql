-- 163_empresa_so_do_negocio.sql — No contexto do aviso ao Jean, a empresa do CRM só quando a pessoa tem relação no
-- negócio do contato (DEC-378, trava 111).
--
-- O que é: a nota do revisor do #212. A pessoa do CRM é uma só nas duas marcas, e a empresa dela pode ter sido ligada
--   numa prospecção da AVX; o nome aparecia num aviso da RXSync. A DEC-375 diz "só da marca do contato".
--   - ml.contexto_do_aviso (sobre a do sql/160): a empresa só entra quando a pessoa tem uma relação do CRM no negócio
--     do contato (ml.tipos_crm.negocio = a marca do contato) e nenhuma noutro negócio; o banco não guarda qual negócio
--     ligou a empresa, e na dúvida ela fica de fora. Nada mais muda.
-- Quem usa: o 30 (o nó "Ler o nome da missão").
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A do sql/160, com a empresa só do negócio do contato.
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
  -- A empresa do CRM é da pessoa, que é uma só nas duas marcas, e o banco não guarda qual negócio a ligou: só entra
  -- quando a pessoa tem relação no negócio do contato e nenhuma relação noutro negócio (DEC-378, trava 82). Na dúvida,
  -- fica de fora: a empresa ligada numa prospecção da AVX nunca aparece num aviso da RXSync.
  SELECT left(ml.frase_limpa(e.nome, 60), 60) INTO v_empresa
  FROM ml.pessoas p JOIN ml.empresas e ON e.id = p.empresa_id
  WHERE p.id = k.pessoa_id
    AND EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.negocio = k.marca
                WHERE r.pessoa_id = p.id)
    AND NOT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo
                    WHERE r.pessoa_id = p.id AND COALESCE(t.negocio, '') <> '' AND t.negocio IS DISTINCT FROM k.marca);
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
COMMENT ON FUNCTION ml.contexto_do_aviso(text, text, text) IS 'Workflow 30: o contexto do aviso de um contato (DEC-375, trava 111): se a pessoa já era conhecida e desde quando, a última coisa que aconteceu, a etapa do CRM, a empresa do CRM (só com relação no negócio do contato e nenhuma noutro, DEC-378) e se o número mudou; só fatos do banco, nunca texto de conversa nem o número; sem achar um contato só, nada.';
REVOKE ALL ON FUNCTION ml.contexto_do_aviso(text, text, text) FROM PUBLIC;
