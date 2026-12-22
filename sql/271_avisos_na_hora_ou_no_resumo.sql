-- 271_avisos_na_hora_ou_no_resumo.sql — O que chega ao WhatsApp do Jean na hora e o que espera o resumo do dia (DEC-522,
-- trava 155; decisão do Jean em 22/12/2026).
--
-- Quem usa: o 30 (o nó "Ver o canal", ml.guardar_para_o_resumo, e os dois "Anotar", ml.registrar_aviso), o 31
--   (ml.resumos_a_mandar) e o 93 (ml.escaladas_para_lembrar).
-- Pode rodar de novo: sim (CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE).
-- O que é:
--   - ml.avisos_do_resumo: o aviso que não vai na hora vira uma linha, só com o tipo e os números (o contato, a missão, a
--     escalada), nunca texto de conversa; sai no resumo do dia e só conta como dito quando o resumo saiu de verdade.
--   - ml.avisos_na_hora: de quem o Jean já soube na hora, para a mesma conversa não voltar no resumo.
--   - ml.aviso_para_o_resumo: a regra, num lugar só. O que ela não reconhece vai na hora.
--   - ml.so_resposta_automatica e ml.escalada_so_automatica: a escalada que nasceu só de resposta automática.
--   - ml.novidades_do_resumo: o que está guardado, agrupado por tipo, com o total.
--   - ml.registrar_aviso (a do 003): o resumo do dia que saiu marca como dito o que levou.
--   - ml.resumos_a_mandar (a do 253): leva as novidades guardadas.
--   - ml.escaladas_para_lembrar (a do 197): as que nasceram só de resposta automática vão num lembrete à parte.
-- Com o geral.resumo_dia desligado, nada é guardado: tudo vai na hora, como antes.
-- Apaga dado: não no ar. Daqui em diante, a linha já dita há mais de 30 dias sai sozinha.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O que espera o resumo ----------
CREATE TABLE IF NOT EXISTS ml.avisos_do_resumo (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  evento      text        NOT NULL CHECK (evento ~ '^[a-z_0-9]{1,40}$'),
  missao_id   bigint      REFERENCES ml.missoes(id) ON DELETE SET NULL,
  contato_id  bigint      REFERENCES ml.contatos(id) ON DELETE CASCADE,
  escalada_id bigint      REFERENCES ml.escaladas(id) ON DELETE CASCADE,
  relacao_id  bigint      REFERENCES ml.relacoes(id) ON DELETE CASCADE,
  detalhe     text        NOT NULL DEFAULT '' CHECK (detalhe ~ '^[a-z0-9_ ().-]{0,200}$'),
  criado_em   timestamptz NOT NULL DEFAULT now(),
  resumo_em   timestamptz,
  dito_em     timestamptz
);
CREATE INDEX IF NOT EXISTS avisos_do_resumo_esperando ON ml.avisos_do_resumo (id) WHERE dito_em IS NULL;
CREATE INDEX IF NOT EXISTS avisos_do_resumo_contato ON ml.avisos_do_resumo (contato_id);
COMMENT ON TABLE  ml.avisos_do_resumo IS 'Os avisos ao Jean que não vão na hora e esperam o resumo do dia (DEC-522, trava 155). Só o tipo e os números, nunca texto de conversa nem nome. O dito há mais de 30 dias sai sozinho; o que ainda não foi dito nunca sai por idade.';
COMMENT ON COLUMN ml.avisos_do_resumo.evento IS 'O evento do 30 (contato_respondeu, missao_parada...).';
COMMENT ON COLUMN ml.avisos_do_resumo.missao_id IS 'A missão do aviso, se houver.';
COMMENT ON COLUMN ml.avisos_do_resumo.contato_id IS 'De quem é, se houver; o esquecido leva a linha junto.';
COMMENT ON COLUMN ml.avisos_do_resumo.escalada_id IS 'A escalada do aviso, se houver.';
COMMENT ON COLUMN ml.avisos_do_resumo.relacao_id IS 'A relação do CRM, na pergunta sobre ela.';
COMMENT ON COLUMN ml.avisos_do_resumo.detalhe IS 'Só códigos e números fixos do banco (os dias parada, o motivo do retorno preso, quantas ficaram).';
COMMENT ON COLUMN ml.avisos_do_resumo.criado_em IS 'Quando o aviso aconteceu.';
COMMENT ON COLUMN ml.avisos_do_resumo.resumo_em IS 'Quando entrou num resumo do dia que ia sair.';
COMMENT ON COLUMN ml.avisos_do_resumo.dito_em IS 'Quando esse resumo saiu de verdade (o 30 anotou); vazio, volta no próximo.';

CREATE TABLE IF NOT EXISTS ml.avisos_na_hora (
  id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  evento     text        NOT NULL CHECK (evento ~ '^[a-z_0-9]{1,40}$'),
  contato_id bigint      NOT NULL REFERENCES ml.contatos(id) ON DELETE CASCADE,
  em         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS avisos_na_hora_contato ON ml.avisos_na_hora (contato_id, em DESC);
COMMENT ON TABLE  ml.avisos_na_hora IS 'De quem o Jean foi avisado na hora (DEC-522, trava 155), para a mesma conversa não aparecer de novo no resumo do dia. Só o tipo do aviso e o contato. Sai em 30 dias.';
COMMENT ON COLUMN ml.avisos_na_hora.evento IS 'O evento do 30.';
COMMENT ON COLUMN ml.avisos_na_hora.contato_id IS 'De quem é; o esquecido leva a linha junto.';
COMMENT ON COLUMN ml.avisos_na_hora.em IS 'Quando foi.';

CREATE OR REPLACE FUNCTION ml.contato_do_aviso(p_evento text, p_detalhe text)
RETURNS bigint
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE d jsonb; v_ids bigint[];
BEGIN
  IF p_evento IN ('escalada', 'contato_pausado') THEN
    RETURN (SELECT e.contato_id FROM ml.escaladas e WHERE e.id = substring(p_detalhe FROM '^escalada ([0-9]{1,9}) ')::bigint);
  END IF;
  BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN NULL; END;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  IF COALESCE(d->>'escalada', '') ~ '^[0-9]{1,18}$' THEN RETURN (SELECT e.contato_id FROM ml.escaladas e WHERE e.id = (d->>'escalada')::bigint); END IF;
  IF COALESCE(d->>'contato', '') ~ '^[0-9]{1,18}$' THEN RETURN (SELECT k.id FROM ml.contatos k WHERE k.id = (d->>'contato')::bigint); END IF;
  -- O lead novo, o quer fechar e parecidos trazem o final, o nome e a marca: só quando um contato só bate com os três.
  IF COALESCE(d->>'final', '') !~ '^[0-9]{4}$' OR COALESCE(btrim(d->>'nome'), '') = '' THEN RETURN NULL; END IF;
  v_ids := ARRAY(SELECT k.id FROM ml.contatos k JOIN ml.marcas ma ON ma.marca = k.marca
                 WHERE k.ativo AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND ma.nome = d->>'marca'
                   AND right(regexp_replace(COALESCE(k.numero, ''), '[^0-9]', '', 'g'), 4) = d->>'final'
                   AND (ml.simplificar(split_part(btrim(k.nome), ' ', 1)) = ml.simplificar(split_part(btrim(d->>'nome'), ' ', 1))) LIMIT 2);
  RETURN CASE WHEN cardinality(v_ids) = 1 THEN v_ids[1] END;
END
$fn$;
COMMENT ON FUNCTION ml.contato_do_aviso(text, text) IS 'De que contato é o aviso, pelo número da escalada, do contato ou pelo final, o nome e a marca juntos (DEC-522); na dúvida, nenhum.';

CREATE OR REPLACE FUNCTION ml.resumo_do_dia_ligado()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Lido direto, como na ml.aviso_vai_agora: o "parar tudo" não solta de uma vez o que está guardado.
  SELECT EXISTS (SELECT 1 FROM ml.touch_points t WHERE t.nome = 'geral.resumo_dia' AND t.ligado AND t.construido);
$fn$;
COMMENT ON FUNCTION ml.resumo_do_dia_ligado() IS 'O geral.resumo_dia está ligado e construído? Sem ele, nenhum aviso é guardado para o resumo (DEC-522).';

-- ---------- 2. A escalada que nasceu só de resposta automática ----------
CREATE OR REPLACE FUNCTION ml.so_resposta_automatica(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Todas as mensagens que chegaram do contato, e ao menos uma, cada uma pelo próprio texto: o que a Supervisora escreveu
  -- sobre a conversa nunca basta. Áudio, imagem e texto vazio contam como de pessoa.
  -- O "não sei" (NULL) conta como de pessoa: o bool_and o pularia.
  SELECT COALESCE(bool_and(COALESCE(
    e.automatica IS NOT NULL
    OR (e.tipo = 'texto' AND btrim(COALESCE(e.texto, '')) <> '' AND NOT COALESCE(ml.pessoa_leu_a_abertura(e.texto), true)
        -- Só o texto pronto, sem nada além dele; ou a fórmula de empresa que chegou antes de uma pessoa conseguir escrever.
        AND (ml.so_texto_pronto(e.texto)
             OR (ml.texto_plano(e.texto) ~ ('\m(bem ?-? ?vind[oa]s?|agradecemos|obrigad[oa]s? (por|pel[oa]) (entrar|seu contato|sua mensagem|contato|mensagem)|recebemos (a )?sua mensagem'
                     || '|(assim|logo) que (possivel|puder\w*|pudermos)|em (breve|instantes)|aguarde|(retornamos|retornaremos|retornarei|responderemos|responderei|entraremos em contato)'
                     || '|(resposta|mensagem) automatica|(informe|digite|escolha|selecione) (o|a|seu|sua|uma|um)|horario de (atendimento|funcionamento)|estamos (em recesso|de ferias|fechad[oa]s))\M')
                 AND EXISTS (SELECT 1 FROM ml.mensagens s
                             WHERE s.contato_id = e.contato_id AND s.direcao = 'saida' AND s.estado = 'enviada' AND s.enviada_em <= e.criada_em
                               AND ml.rapido_demais(e.texto, extract(epoch FROM e.criada_em - s.enviada_em)::numeric))))), false)), false)
  FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada';
$fn$;
COMMENT ON FUNCTION ml.so_resposta_automatica(bigint) IS 'Tudo o que chegou deste contato é resposta automática (DEC-522, trava 155)? Cada mensagem pelo próprio texto: a marcada, a que só tem texto pronto ou a fórmula de empresa rápida demais para uma pessoa; na dúvida, é pessoa.';

CREATE OR REPLACE FUNCTION ml.escalada_so_automatica(p_escalada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O preço, o desconto, a LGPD, a resposta hostil e o risco de bloqueio vão sempre na hora.
  SELECT COALESCE((SELECT e.tipo IN ('excecao', 'interessado_quente', 'pergunta', 'retida')
                     AND ml.so_resposta_automatica(e.contato_id)
                   FROM ml.escaladas e WHERE e.id = p_escalada), false);
$fn$;
COMMENT ON FUNCTION ml.escalada_so_automatica(bigint) IS 'A escalada nasceu só de resposta automática, sem nenhuma pessoa na conversa (DEC-522, trava 155)? Quando uma pessoa escreve, deixa de ser.';

-- ---------- 3. A regra ----------
CREATE OR REPLACE FUNCTION ml.aviso_para_o_resumo(p_evento text, p_missao bigint, p_detalhe text)
RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_pref text; d jsonb; v_esc bigint;
BEGIN
  IF NOT ml.resumo_do_dia_ligado() THEN RETURN false; END IF;
  -- O alarme do sistema e o que vai pelos dois canais têm o caminho deles (DEC-300, DEC-341, DEC-514, DEC-519).
  IF ml.aviso_do_sistema(p_evento, p_detalhe) OR ml.aviso_nos_dois(p_evento, p_detalhe) THEN RETURN false; END IF;
  -- A preferência da missão manda (o "mudar avisos").
  v_pref := (SELECT ml.simplificar(p.preferencia) FROM ml.avisos_preferencias p WHERE p.missao_id = p_missao);
  IF p_evento IN ('quer_fechar', 'precisa_do_jean', 'mensagem_depois_do_parecer', 'parecer_pronto', 'lead', 'recado') THEN
    -- O "não me avise" segura e não vai a resumo nenhum (a ml.aviso_vai_agora); o "só no resumo" vai ao resumo.
    IF v_pref ~ '(nao (me )?avis|nao precisa (me )?avis|sem avis)' THEN RETURN false; END IF;
    IF v_pref ~ '(so (no |pelo |por )?resumo|apenas (no |pelo |por )?resumo)' THEN RETURN true; END IF;
  END IF;
  -- O "me avise na hora" da missão deixa na hora também o que iria ao resumo.
  IF v_pref ~ '\mna hora\M' AND v_pref !~ '\m(nao|nem|nada|sem|so|apenas)\M' THEN RETURN false; END IF;
  IF p_evento IN ('missao_parada', 'fim_dos_retornos', 'sem_receber', 'abertura_adiada', 'parecer_pronto', 'pergunta_crm',
                  'esquecido', 'parte_da_verba', 'frente_voltou') THEN RETURN true; END IF;
  -- O plano que já vale e a análise da Analista; o plano que espera o "pode" vai na hora.
  IF p_evento = 'plano' THEN RETURN COALESCE(p_detalhe, '') ~ '^plano [0-9]{1,9} semana [0-9]{1,4} valendo( |$)'; END IF;
  IF p_evento = 'analise' THEN RETURN COALESCE(p_detalhe, '') ~ '^analise [0-9]{1,9} frente [0-9]{1,9} '; END IF;
  -- As escaladas: só a que nasceu de resposta automática.
  IF p_evento IN ('escalada', 'contato_pausado') THEN
    RETURN ml.escalada_so_automatica(substring(p_detalhe FROM '^escalada ([0-9]{1,9}) ')::bigint);
  END IF;
  IF p_evento NOT IN ('contato_respondeu', 'pergunta_ao_jean', 'resposta_retida', 'escaladas_esperando', 'retomada') THEN RETURN false; END IF;
  -- Daqui em diante, o detalhe é o JSON do banco; o que não se lê vai na hora.
  BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN false; END;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
  IF p_evento = 'contato_respondeu' THEN
    -- Só com ela seguindo a conversa; quem ficou sem resposta vai na hora.
    RETURN COALESCE(d->>'contato', '') ~ '^[0-9]{1,18}$' AND COALESCE(d->>'parada', '') = '' AND COALESCE(d->>'sem_resposta', '') <> 'true';
  ELSIF p_evento = 'retomada' THEN
    -- A segunda novidade sobre um lead que já foi avisado (o lead novo é sempre na hora); o caso de cliente, na hora.
    RETURN COALESCE(d->>'gatilho', '') IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado', 'cliente.golive')
       AND EXISTS (SELECT 1 FROM ml.touch_points t WHERE t.nome = 'geral.lead_novo' AND t.ligado AND t.construido);
  ELSIF p_evento = 'escaladas_esperando' THEN
    RETURN jsonb_typeof(d->'escaladas') = 'array' AND jsonb_array_length(d->'escaladas') > 0
       AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(d->'escaladas') x
                       WHERE NOT ml.escalada_so_automatica(CASE WHEN x->>'esc' ~ '^[0-9]{1,18}$' THEN (x->>'esc')::bigint END));
  END IF;
  -- A retida que já teve o texto pronto ou a frase do roteiro no lugar não espera o Jean.
  IF p_evento = 'resposta_retida' AND (COALESCE(btrim(d->>'resposta_pronta'), '') <> '' OR COALESCE(btrim(d->>'frase_roteiro'), '') <> '') THEN RETURN true; END IF;
  v_esc := CASE WHEN COALESCE(d->>'escalada', '') ~ '^[0-9]{1,18}$' THEN (d->>'escalada')::bigint END;
  RETURN ml.escalada_so_automatica(v_esc);
END
$fn$;
COMMENT ON FUNCTION ml.aviso_para_o_resumo(text, bigint, text) IS 'Este aviso espera o resumo do dia (DEC-522, trava 155)? A regra inteira, num lugar só; o que ela não reconhece, ou não consegue ler, vai na hora. A tabela: docs/fluxo/negocios.md, seção 1.4.';

CREATE OR REPLACE FUNCTION ml.guardar_para_o_resumo(p_evento text, p_missao bigint, p_detalhe text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE d jsonb; v_contato bigint; v_esc bigint; v_rel bigint; v_det text := ''; x record;
BEGIN
  IF NOT ml.aviso_para_o_resumo(p_evento, p_missao, p_detalhe) THEN
    -- Vai na hora: a conversa dessa pessoa não entra de novo no resumo do dia.
    IF ml.resumo_do_dia_ligado() AND ml.aviso_vai_agora(p_evento, p_missao) THEN
      DELETE FROM ml.avisos_na_hora WHERE em < now() - interval '30 days';
      IF p_evento = 'escaladas_esperando' THEN
        BEGIN
          INSERT INTO ml.avisos_na_hora (evento, contato_id)
          SELECT p_evento, e.contato_id FROM jsonb_array_elements(p_detalhe::jsonb->'escaladas') i JOIN ml.escaladas e ON e.id::text = i->>'esc';
        EXCEPTION WHEN OTHERS THEN NULL; END;
      ELSE
        v_contato := ml.contato_do_aviso(p_evento, p_detalhe);
        IF v_contato IS NOT NULL THEN INSERT INTO ml.avisos_na_hora (evento, contato_id) VALUES (p_evento, v_contato); END IF;
      END IF;
    END IF;
    RETURN false;
  END IF;
  DELETE FROM ml.avisos_do_resumo WHERE dito_em < now() - interval '30 days';
  BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN d := NULL; END;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' THEN d := '{}'; END IF;
  IF p_evento = 'escaladas_esperando' THEN
    -- Uma linha por escalada, com o contato dela.
    FOR x IN SELECT e.id, e.contato_id FROM jsonb_array_elements(d->'escaladas') i JOIN ml.escaladas e ON e.id = (i->>'esc')::bigint LOOP
      INSERT INTO ml.avisos_do_resumo (evento, contato_id, escalada_id) VALUES (p_evento, x.contato_id, x.id);
    END LOOP;
    RETURN true;
  END IF;
  v_esc := CASE WHEN p_evento IN ('escalada', 'contato_pausado') THEN substring(p_detalhe FROM '^escalada ([0-9]{1,9}) ')::bigint
                WHEN COALESCE(d->>'escalada', '') ~ '^[0-9]{1,18}$' THEN (d->>'escalada')::bigint END;
  v_esc := (SELECT e.id FROM ml.escaladas e WHERE e.id = v_esc);
  v_contato := COALESCE((SELECT e.contato_id FROM ml.escaladas e WHERE e.id = v_esc),
                        (SELECT k.id FROM ml.contatos k WHERE k.id = CASE WHEN COALESCE(d->>'contato', '') ~ '^[0-9]{1,18}$' THEN (d->>'contato')::bigint END));
  IF p_evento = 'pergunta_crm' THEN
    -- A pergunta fica no CRM (a atividade dela); aqui, só de que relação é. Sem achar, vai na hora.
    v_rel := (SELECT a.relacao_id FROM ml.atividades a
              WHERE a.tipo = 'pergunta' AND a.relacao_id IS NOT NULL AND a.texto = left('Perguntei ao Jean: ' || p_detalhe, 200)
              ORDER BY a.id DESC LIMIT 1);
    IF v_rel IS NULL THEN RETURN false; END IF;
  ELSIF p_evento = 'resposta_retida' THEN
    -- Por que saiu da hora, guardado agora: depois, uma pessoa pode ter escrito.
    v_det := CASE WHEN COALESCE(btrim(d->>'resposta_pronta'), '') <> '' OR COALESCE(btrim(d->>'frase_roteiro'), '') <> '' THEN 'outra_no_lugar' ELSE '' END;
  ELSIF p_evento = 'fim_dos_retornos' THEN
    v_det := CASE WHEN COALESCE(d->>'preso', '') ~ '^[a-z_]{1,40}$' THEN 'preso ' || (d->>'preso')
                  WHEN COALESCE(d->>'missao_encerrada', '') = 'true' THEN 'missao_encerrada' ELSE '' END;
  ELSIF p_evento IN ('sem_receber', 'abertura_adiada', 'missao_parada') THEN
    v_det := left(regexp_replace(COALESCE(p_detalhe, ''), '[^0-9]', '', 'g'), 6);
  ELSIF p_evento IN ('plano', 'analise', 'parte_da_verba', 'frente_voltou') THEN
    v_det := left(regexp_replace(COALESCE(p_detalhe, ''), '[^a-z0-9_ ().-]', '', 'g'), 200);
  END IF;
  INSERT INTO ml.avisos_do_resumo (evento, missao_id, contato_id, escalada_id, relacao_id, detalhe)
  VALUES (p_evento, (SELECT mi.id FROM ml.missoes mi WHERE mi.id = p_missao), v_contato, v_esc, v_rel, v_det);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.guardar_para_o_resumo(text, bigint, text) IS 'Workflow 30: guarda para o resumo do dia o aviso que não vai na hora, sem texto de conversa, e diz se guardou (DEC-522, trava 155).';

-- ---------- 4. O que o resumo leva ----------
CREATE OR REPLACE FUNCTION ml.novidades_do_resumo()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O que é da conversa de uma pessoa diz como ela está agora, e não como estava quando o aviso foi guardado.
  WITH b AS (
    SELECT v.*, k.nome, k.tipo AS tipo_contato, (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca AND m.marca <> 'jean') AS marca,
           v.evento IN ('contato_respondeu', 'escalada', 'contato_pausado', 'pergunta_ao_jean', 'resposta_retida', 'escaladas_esperando') AS da_conversa,
           ml.so_resposta_automatica(v.contato_id) AS so_robo,
           -- Parada: pausada, segurada, na missão pausada ou com uma escalada que espera o Jean.
           ml.por_que_nao_responde(v.contato_id) IS NOT NULL
             OR EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = v.contato_id AND e.estado = 'esperando') AS parada,
           EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = v.contato_id AND s.direcao = 'saida'
                   AND s.estado IN ('na_fila', 'enviando', 'enviada') AND s.criada_em > v.criado_em - interval '5 minutes') AS saiu_outra
    FROM ml.avisos_do_resumo v LEFT JOIN ml.contatos k ON k.id = v.contato_id
    WHERE v.dito_em IS NULL AND k.esquecido_em IS NULL AND k.apagado_em IS NULL),
  c AS (
    SELECT b.id, b.missao_id, b.contato_id, b.escalada_id, b.relacao_id, b.detalhe, b.nome, b.tipo_contato, b.marca, b.da_conversa,
           CASE WHEN b.evento = 'fim_dos_retornos' AND b.detalhe LIKE 'preso %' THEN 'preso'
                WHEN b.evento = 'fim_dos_retornos' AND b.detalhe = 'missao_encerrada' THEN 'fim_encerrada'
                WHEN b.evento = 'fim_dos_retornos' THEN 'fim'
                WHEN NOT b.da_conversa THEN b.evento
                WHEN b.evento = 'resposta_retida' AND b.detalhe = 'outra_no_lugar' AND b.saiu_outra AND NOT b.parada THEN 'resolvida'
                WHEN b.evento <> 'contato_respondeu' AND b.detalhe <> 'outra_no_lugar' AND b.so_robo THEN 'automatica'
                WHEN b.parada THEN 'conversa_parada'
                WHEN b.evento = 'contato_respondeu' OR b.detalhe <> 'outra_no_lugar' THEN 'respondeu'
                ELSE 'retida' END AS grupo
    FROM b
    -- A conversa de quem o Jean já soube na hora, até um dia antes ou depois, não entra de novo. O fim dos retornos e o
    -- resto são outra notícia, e entram.
    WHERE NOT (b.da_conversa AND EXISTS (SELECT 1 FROM ml.avisos_na_hora h WHERE h.contato_id = b.contato_id AND h.em > b.criado_em - interval '1 day'))),
  -- Uma linha por conversa: a que mais pede o Jean.
  a AS (
    SELECT c.* FROM c WHERE NOT c.da_conversa OR c.id = (
      SELECT o.id FROM c o WHERE o.da_conversa AND o.contato_id IS NOT DISTINCT FROM c.contato_id AND (c.contato_id IS NOT NULL OR o.id = c.id)
      ORDER BY array_position(ARRAY['conversa_parada', 'retida', 'automatica', 'resolvida', 'respondeu'], o.grupo), o.id DESC LIMIT 1)),
  -- A mesma coisa duas vezes conta uma: o contato que respondeu duas vezes, a escalada e o lembrete dela.
  u AS (
    SELECT DISTINCT ON (a.grupo, chave) a.*, chave
    FROM a CROSS JOIN LATERAL (SELECT CASE
      WHEN a.grupo IN ('missao_parada', 'parecer_pronto') THEN COALESCE('m' || a.missao_id, 'i' || a.id)
      WHEN a.grupo IN ('sem_receber', 'abertura_adiada', 'plano', 'analise', 'parte_da_verba', 'frente_voltou', 'esquecido', 'recado') THEN 'i' || a.id
      WHEN a.grupo = 'pergunta_crm' THEN 'r' || a.relacao_id
      ELSE COALESCE('k' || a.contato_id, 'i' || a.id) END AS chave) c
    ORDER BY a.grupo, chave, a.id DESC),
  g AS (
    SELECT u.grupo,
      CASE WHEN u.grupo IN ('sem_receber', 'abertura_adiada') THEN sum(GREATEST(1, COALESCE(substring(u.detalhe FROM '^[0-9]{1,6}$')::int, 1))) ELSE count(*) END AS n,
      (array_agg(jsonb_strip_nulls(jsonb_build_object(
         'nome', NULLIF(CASE WHEN u.tipo_contato = 'empresa' THEN left(COALESCE(ml.frase_limpa(u.nome, 60), ''), 40)
                             ELSE left(COALESCE(split_part(ml.frase_limpa(u.nome, 60), ' ', 1), ''), 30) END, ''),
         'marca', u.marca, 'esc', CASE WHEN u.grupo = 'automatica' THEN u.escalada_id END,
         'missao', CASE WHEN u.contato_id IS NULL AND u.missao_id IS NOT NULL THEN ml.nome_da_missao(u.missao_id) END,
         'pergunta', CASE WHEN u.grupo = 'pergunta_crm' THEN (SELECT regexp_replace(t.texto, '^Perguntei ao Jean: ', '') FROM ml.atividades t
                          WHERE t.relacao_id = u.relacao_id AND t.tipo = 'pergunta' ORDER BY t.id DESC LIMIT 1) END,
         'detalhe', CASE WHEN u.grupo NOT IN ('sem_receber', 'abertura_adiada', 'fim_encerrada', 'resolvida', 'retida', 'conversa_parada') THEN NULLIF(u.detalhe, '') END)) ORDER BY u.id))[1:10] AS itens
    FROM u GROUP BY u.grupo)
  SELECT jsonb_build_object('total', COALESCE(sum(g.n), 0),
    'grupos', COALESCE(jsonb_agg(jsonb_build_object('grupo', g.grupo, 'n', g.n, 'itens', to_jsonb(g.itens)) ORDER BY g.grupo), '[]'::jsonb)) FROM g;
$fn$;
COMMENT ON FUNCTION ml.novidades_do_resumo() IS 'O que saiu da hora e ainda não foi dito (DEC-522): por tipo, quantos e até 10 (o primeiro nome ou a empresa, o negócio, a missão, a escalada); o 30 mostra os primeiros e o total. Nunca texto de conversa.';

CREATE OR REPLACE FUNCTION ml.registrar_aviso(p_evento text, p_canal text, p_missao bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint;
BEGIN
  INSERT INTO ml.avisos (missao_id, evento, canal) VALUES (p_missao, p_evento, p_canal) RETURNING id INTO v_id;
  -- O resumo do dia saiu: o que ele levou está dito (DEC-522, trava 155). O que chegou depois dele espera o próximo.
  IF p_evento = 'resumo_dia' THEN
    UPDATE ml.avisos_do_resumo SET dito_em = now() WHERE dito_em IS NULL AND resumo_em IS NOT NULL;
  END IF;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.registrar_aviso(text, text, bigint) IS 'Workflow 30: anota o aviso que saiu, só o evento e o canal; no resumo do dia, marca como dito o que ele levou (DEC-522).';

-- ---------- 5. O resumo do dia leva as novidades (a do 253, com o resto igual) ----------
CREATE OR REPLACE FUNCTION ml.resumos_a_mandar(p_agora timestamp with time zone DEFAULT now())
RETURNS TABLE(tipo text, detalhe text, frases jsonb)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_agora timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
  v_dia date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_dow int := extract(isodow FROM (p_agora AT TIME ZONE 'America/Sao_Paulo'))::int;
  v_dados jsonb;
  v_chegou jsonb;
  v_chat jsonb;
  v_novas jsonb;
BEGIN
  DELETE FROM ml.resumos WHERE criado_em < p_agora - interval '90 days';
  IF v_dow = 5 AND v_agora::time >= time '17:40' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_semana') THEN
    v_dados := ml.resumo_da_semana(v_dia);
    -- Como chegaram, pela boca deles, na semana (DEC-455): por marca, a contagem, quantas batem com o link e a "outra".
    v_chegou := ml.como_chegou_da_semana(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_semana', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      tipo := 'resumo_semana'; detalhe := v_dados::text; frases := ml.frases_da_semana(v_dia);
      RETURN NEXT;
    END IF;
  END IF;
  IF v_dow BETWEEN 1 AND 5 AND v_agora::time >= time '17:50' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_dia') THEN
    v_dados := ml.resumo_do_dia(v_dia);
    IF ml.touch_point_ligado('geral.melhorias') THEN v_dados := v_dados || jsonb_build_object('melhorias', ml.melhorias_do_dia(v_dia)); END IF;
    -- Como chegaram, pela boca deles, hoje (DEC-455): por marca, quantos disseram cada fonte.
    v_chegou := ml.como_chegou_do_dia(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    -- O chat do site da AVX (DEC-456, DEC-502): as conversas e quantas deixaram o contato, só com conversa no dia.
    v_chat := ml.chat_site_do_dia(v_dia);
    IF COALESCE((v_chat->>'conversas')::int, 0) > 0 THEN v_dados := v_dados || jsonb_build_object('chat_site', v_chat); END IF;
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_dia', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      -- O que saiu da hora (DEC-522, trava 155) vai junto, agrupado, e fica marcado; só conta como dito quando o 30 anota
      -- o aviso (a ml.registrar_aviso). Os nomes vão só ao 30, nunca à ml.resumos, que guarda números.
      UPDATE ml.avisos_do_resumo SET resumo_em = now() WHERE dito_em IS NULL;
      v_novas := ml.novidades_do_resumo();
      IF (v_novas->>'total')::int > 0 THEN v_dados := v_dados || jsonb_build_object('novidades', v_novas); END IF;
      tipo := 'resumo_dia'; detalhe := v_dados::text; frases := '[]'::jsonb;
      RETURN NEXT;
    END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.resumos_a_mandar(timestamptz) IS 'Workflow 31 (sem argumento, agora; o teste passa a hora): o resumo do dia (dias úteis, a partir das 17h50), com o que saiu da hora (DEC-522), e o da semana (sexta, a partir das 17h40), até as 23h, uma vez por dia, com o touch point ligado (seção 7.10, DEC-247, DEC-262).';

-- ---------- 6. O lembrete das escaladas (a do 197, com o resto igual) ----------
CREATE OR REPLACE FUNCTION ml.escaladas_para_lembrar(p_agora timestamp with time zone DEFAULT now())
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_local timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
  v_hoje  date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_ids   bigint[];
  v_lista jsonb;
  v_auto  bigint[];
  v_parte bigint[];
  v_vez   integer;
  v_saida jsonb := '[]'::jsonb;
BEGIN
  -- Duas execuções do 93 ao mesmo tempo não mandam o lembrete duas vezes: a segunda espera a primeira gravar.
  PERFORM pg_advisory_xact_lock(hashtext('ml.escaladas_para_lembrar'));
  -- Só na faixa de 9h às 18h de Brasília, como o lembrete dos Alertas do RXSync (rxsync-sistema DEC-386).
  IF extract(hour FROM v_local) < 9 OR extract(hour FROM v_local) >= 18 THEN RETURN '[]'::jsonb; END IF;
  -- Uma vez por dia: se alguma já foi lembrada hoje, o lembrete do dia já saiu (todas vão juntas).
  IF EXISTS (SELECT 1 FROM ml.escaladas WHERE estado = 'esperando'
               AND (lembrada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje) THEN
    RETURN '[]'::jsonb;
  END IF;
  -- As que esperam desde um dia anterior (no dia em que abriu, o aviso da hora já saiu), do contato que ainda existe.
  SELECT array_agg(e.id ORDER BY e.id) INTO v_ids
  FROM ml.escaladas e JOIN ml.contatos c ON c.id = e.contato_id
  WHERE e.estado = 'esperando' AND (e.criada_em AT TIME ZONE 'America/Sao_Paulo')::date < v_hoje
    AND c.esquecido_em IS NULL AND c.apagado_em IS NULL;
  IF v_ids IS NULL THEN RETURN '[]'::jsonb; END IF;
  UPDATE ml.escaladas SET lembrada_em = p_agora WHERE id = ANY (v_ids);
  -- As que nasceram só de resposta automática vão num lembrete à parte, que o 30 guarda para o resumo do dia (DEC-522):
  -- as de uma pessoa de verdade continuam na hora. Com o resumo do dia desligado, um lembrete só, como antes.
  v_auto := CASE WHEN ml.resumo_do_dia_ligado() THEN ARRAY(SELECT x FROM unnest(v_ids) x WHERE ml.escalada_so_automatica(x) ORDER BY x) ELSE '{}' END;
  v_ids := ARRAY(SELECT x FROM unnest(v_ids) x WHERE x <> ALL (v_auto) ORDER BY x);
  FOR v_vez IN 1..2 LOOP
    v_parte := CASE v_vez WHEN 1 THEN v_ids ELSE v_auto END;
    CONTINUE WHEN cardinality(v_parte) = 0;
    -- Sem o texto do contato: o número da escalada, o negócio, desde quando e como o Jean destrava; até 10 na lista.
    SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'esc', e.id,
             'marca', CASE c.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
             'desde', ml.quando_foi(e.criada_em, p_agora),
             'como', CASE WHEN ml.resposta_do_jean_literal(e.id) THEN 'resposta' ELSE 'orientacao' END)) ORDER BY e.id)
    INTO v_lista
    FROM (SELECT x.* FROM ml.escaladas x WHERE x.id = ANY (v_parte) ORDER BY x.id LIMIT 10) e
    JOIN ml.contatos c ON c.id = e.contato_id;
    v_saida := v_saida || jsonb_build_array(jsonb_build_object('evento', 'escaladas_esperando',
      'detalhe', jsonb_build_object('total', cardinality(v_parte), 'escaladas', v_lista)::text));
  END LOOP;
  RETURN v_saida;
END
$fn$;
COMMENT ON FUNCTION ml.escaladas_para_lembrar(timestamptz) IS 'Workflow 93: as escaladas que esperam o Jean desde um dia anterior, uma vez por dia, entre 9h e 18h de Brasília (DEC-426, trava 130); as que nasceram só de resposta automática, à parte, para o resumo do dia (DEC-522).';

REVOKE ALL ON FUNCTION ml.resumo_do_dia_ligado() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.contato_do_aviso(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.so_resposta_automatica(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.escalada_so_automatica(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.aviso_para_o_resumo(text, bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.guardar_para_o_resumo(text, bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.novidades_do_resumo() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.registrar_aviso(text, text, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.resumos_a_mandar(timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.escaladas_para_lembrar(timestamptz) FROM PUBLIC;
