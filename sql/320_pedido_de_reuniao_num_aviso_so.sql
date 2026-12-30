-- 320_pedido_de_reuniao_num_aviso_so.sql — O pedido de reunião vira um aviso só ao Jean, com quem é a pessoa (DEC-575; travas 32 e 111).
--
-- O que é: o 21 junta o lead, a ficha de passagem e a reserva da mesma resposta e manda um aviso só ao 30, com o número do contato.
--   A ml.contexto_do_aviso passa a dizer quem é a pessoa também nesses avisos.
-- Quem usa: o 30 ("Ler o nome da missão").
-- Pode rodar de novo: sim.
-- Apaga dado: não. Só lê.
-- Função recriada a partir da última versão: contexto_do_aviso (201).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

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
                                    'voltou_a_escrever', 'mensagem_depois_do_parecer',
                                    -- O pedido de reunião num aviso só (DEC-575): o 21 manda o contato no JSON. O texto antigo (sem JSON) segue sem nada.
                                    'reuniao', 'ficha_de_passagem', 'ficha_secretaria') THEN RETURN NULL; END IF;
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
                  'voltou_a_escrever', 'mensagem_depois_do_parecer', 'reuniao', 'ficha_de_passagem', 'ficha_secretaria')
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
