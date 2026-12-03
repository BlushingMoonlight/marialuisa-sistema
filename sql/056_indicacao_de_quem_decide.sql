-- O que é: a indicação de quem decide na prospecção (DEC-196, trava 55). Quando a empresa (a recepção, quase sempre)
--   diz que quem decide é outra pessoa e passa o número dela, ela:
--   - anota a indicação no CRM: a pessoa nova, ligada à mesma empresa, e uma linha na linha do tempo das duas;
--   - põe a pessoa indicada na mesma missão, com a primeira mensagem (que cita quem indicou) num lote que espera o ok
--     do Jean: ele aprova ou recusa pelo número do lote, como qualquer lote (o comando 11), aqui ou no Projeto;
--   - avisa o Jean na hora (o aviso "indicacao", pelo 30), com o nome, o final do número e a mensagem.
--   O número só vale se apareceu numa mensagem da própria empresa nesta conversa (nunca um que a IA inventou), e quem
--   não pode receber (bloqueado, na lista dos que ela não responde, noutra missão aberta, que disse não ou que
--   conversou com ela neste negócio nos 6 meses) fica de fora, com o porquê no aviso. A trava da mesma empresa e a do
--   número que só apareceu numa conversa não valem aqui, porque quem manda é o ok do Jean.
-- Quem usa: o workflow 21 (a resposta da prospecção, "Gravar a resposta"); o 30 monta o aviso.
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE, DROP ... IF EXISTS).
-- Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A origem nova: a pessoa indicada pela própria empresa, na conversa, que só recebe com o ok do Jean (travas 9, 21 e 55).
ALTER TABLE ml.contatos DROP CONSTRAINT IF EXISTS contatos_origem_check;
ALTER TABLE ml.contatos ADD CONSTRAINT contatos_origem_check
  CHECK (origem IN ('pesquisa','indicacao_jean','convite_pesquisa','convite_jean','procurou_o_jean','indicacao_terceiro',
                    'indicacao_empresa'));
COMMENT ON COLUMN ml.contatos.origem IS 'De onde veio: pesquisa, indicacao_jean, convite_pesquisa, convite_jean, procurou_o_jean (escreveu para o número dela, na secretária), indicacao_terceiro (escreveu dizendo que alguém indicou, DEC-141) ou indicacao_empresa (a empresa da prospecção indicou quem decide; só recebe com o ok do Jean ao lote, DEC-196). Fora a indicacao_empresa, nunca de uma conversa (travas 9, 21 e 55).';

-- A linha do tempo ganha o tipo "indicacao".
ALTER TABLE ml.atividades DROP CONSTRAINT IF EXISTS atividades_tipo_check;
ALTER TABLE ml.atividades ADD CONSTRAINT atividades_tipo_check
  CHECK (tipo IN ('etapa', 'retorno', 'jean_contou', 'pergunta', 'cotou', 'fim', 'indicacao'));
COMMENT ON COLUMN ml.atividades.tipo IS 'O que foi: etapa, retorno, jean_contou, pergunta, cotou, fim, indicacao (quem indicou e quem foi indicada, DEC-196).';

CREATE TABLE IF NOT EXISTS ml.indicacoes (
  id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  missao_id    bigint      NOT NULL REFERENCES ml.missoes ON DELETE CASCADE,
  de_contato   bigint      NOT NULL UNIQUE REFERENCES ml.contatos ON DELETE CASCADE,
  contato_id   bigint      REFERENCES ml.contatos ON DELETE SET NULL,
  lote_id      bigint      REFERENCES ml.lotes ON DELETE SET NULL,
  motivo       text        CHECK (motivo ~ '^[a-z_]{1,40}$'),
  criada_em    timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.indicacoes IS 'A indicação de quem decide na prospecção (DEC-196): uma por contato que indicou. Sem o texto da conversa nem o número (o número fica só no contato novo).';
COMMENT ON COLUMN ml.indicacoes.id IS 'O número da indicação.';
COMMENT ON COLUMN ml.indicacoes.missao_id IS 'A prospecção.';
COMMENT ON COLUMN ml.indicacoes.de_contato IS 'O contato que indicou (a empresa).';
COMMENT ON COLUMN ml.indicacoes.contato_id IS 'O contato novo, a pessoa indicada, na mesma missão; vazio quando ela não pôde entrar.';
COMMENT ON COLUMN ml.indicacoes.lote_id IS 'O lote da primeira mensagem à pessoa indicada, que espera o ok do Jean.';
COMMENT ON COLUMN ml.indicacoes.motivo IS 'Por que a pessoa indicada não entrou (sem_numero, numero_fora_da_conversa, bloqueado, nao_responder, ja_em_missao_ativa, sem_interesse_recente, no_crm_recente, sem_mensagem); vazio quando entrou.';
COMMENT ON COLUMN ml.indicacoes.criada_em IS 'Quando a empresa indicou.';
REVOKE ALL ON ml.indicacoes FROM PUBLIC;

-- O número que a IA leu precisa estar numa mensagem da própria empresa nesta conversa, nos últimos 7 dias: os 8 últimos
-- dígitos, no texto sem os sinais (trava 55).
CREATE OR REPLACE FUNCTION ml.numero_na_conversa(p_contato bigint, p_numero text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT length(COALESCE(p_numero, '')) >= 10 AND EXISTS (
    SELECT 1 FROM ml.mensagens m
    WHERE m.contato_id = p_contato AND m.direcao = 'entrada' AND m.criada_em > now() - interval '7 days'
      AND position(right(p_numero, 8) IN regexp_replace(COALESCE(m.texto, ''), '[^0-9]', '', 'g')) > 0);
$fn$;
COMMENT ON FUNCTION ml.numero_na_conversa(bigint, text) IS 'O número indicado apareceu numa mensagem da empresa nesta conversa, nos últimos 7 dias (trava 55, DEC-196).';
REVOKE ALL ON FUNCTION ml.numero_na_conversa(bigint, text) FROM PUBLIC;

-- O texto que vai no aviso: sem quebra de linha e curto.
CREATE OR REPLACE FUNCTION ml.texto_do_aviso(p_texto text, p_max integer)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT left(btrim(regexp_replace(COALESCE(p_texto, ''), '\s+', ' ', 'g')), p_max);
$fn$;
COMMENT ON FUNCTION ml.texto_do_aviso(text, integer) IS 'O texto numa linha só e cortado, para o detalhe de um aviso (DEC-196).';
REVOKE ALL ON FUNCTION ml.texto_do_aviso(text, integer) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.registrar_indicacao(p_contato bigint, p_nome text, p_numero text, p_normalizado text,
                                                  p_hmac text, p_papel text, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k      ml.contatos;
  mi     ml.missoes;
  v_nome text := ml.texto_do_aviso(p_nome, 80);
  v_pap  text := ml.texto_do_aviso(p_papel, 80);
  v_msg  text := btrim(COALESCE(p_mensagem, ''));
  v_norm text := ml.normalizar_numero(p_numero);
  v_mot  text;
  v_neg  text;
  v_novo bigint;
  v_lote bigint;
  v_emp  bigint;
  v_de   bigint;
  v_pes  bigint;
  v_txt  text;
  v_ant  ml.indicacoes;
BEGIN
  IF v_nome = '' THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR NOT k.ativo THEN RETURN NULL; END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Só na prospecção em andamento, e uma indicação por contato: a IA marca de novo nas respostas seguintes. A que
  -- falhou só por não ter número (ou por um número que não estava na conversa) ganha nova chance quando o número vem.
  IF mi.papel IS DISTINCT FROM 'prospeccao' OR mi.estado <> 'em_andamento' THEN RETURN NULL; END IF;
  SELECT * INTO v_ant FROM ml.indicacoes WHERE de_contato = k.id;
  IF FOUND AND (v_ant.contato_id IS NOT NULL
                OR v_ant.motivo IS NULL OR v_ant.motivo NOT IN ('sem_numero', 'numero_fora_da_conversa')) THEN
    RETURN NULL;
  END IF;
  v_neg := mi.negocio;
  -- O número: o que o banco normaliza (o mesmo que o 21 embaralhou), e que apareceu na conversa (trava 55).
  IF v_norm IS NULL OR v_norm IS DISTINCT FROM p_normalizado OR COALESCE(p_hmac, '') !~ '^[0-9a-f]{64}$' THEN
    v_mot := 'sem_numero';
  ELSIF NOT ml.numero_na_conversa(k.id, v_norm) THEN
    v_mot := 'numero_fora_da_conversa';
  ELSIF p_hmac = k.numero_hmac THEN
    RETURN NULL;
  ELSIF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac) THEN v_mot := 'bloqueado';
  ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = p_hmac) THEN v_mot := 'nao_responder';
  ELSIF EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = p_hmac AND x.ativo) THEN v_mot := 'ja_em_missao_ativa';
  ELSIF EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = p_hmac AND s.negocio = v_neg AND s.ate > now()) THEN
    v_mot := 'sem_interesse_recente';
  ELSIF ml.no_crm_recente(p_hmac, v_neg) THEN v_mot := 'no_crm_recente';
  ELSIF v_msg = '' OR length(v_msg) > 600 THEN v_mot := 'sem_mensagem';
  END IF;
  -- A nova chance: se o número ainda não veio (ou não está na conversa), nada muda e nenhum aviso repete.
  IF v_ant.id IS NOT NULL THEN
    IF v_mot IN ('sem_numero', 'numero_fora_da_conversa') THEN RETURN NULL; END IF;
    DELETE FROM ml.indicacoes WHERE id = v_ant.id;
  END IF;

  v_de := k.pessoa_id;
  IF v_mot IS NULL THEN
    -- A pessoa indicada entra na mesma missão, com o horário da empresa; a origem e a base legal dizem de onde veio.
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, horario_atendimento)
    VALUES (k.missao_id, 'pessoa', v_nome, v_norm, p_hmac, 'indicacao_empresa',
            left('indicada por ' || k.nome || ' na conversa da missão ' || k.missao_id || ' como quem decide', 500),
            'legítimo interesse: indicada pela própria empresa como o contato para propostas comerciais',
            k.horario_atendimento)
    RETURNING id, pessoa_id INTO v_novo, v_pes;
    -- A primeira mensagem espera o ok do Jean (o lote não liberado): ele aprova ou recusa pelo número do lote.
    INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'retomada', false) RETURNING id INTO v_lote;
    PERFORM ml.enfileirar_lote(v_lote, v_msg, ARRAY[v_novo]);
    -- A mesma empresa (DEC-188): a indicação é a certeza. Sem empresa ainda, ela nasce com o nome do contato.
    IF v_de IS NOT NULL AND v_pes IS NOT NULL THEN
      SELECT empresa_id INTO v_emp FROM ml.pessoas WHERE id = v_de;
      IF v_emp IS NULL THEN
        INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(k.nome), ''), 'sem nome'), 200)) RETURNING id INTO v_emp;
        UPDATE ml.pessoas SET empresa_id = v_emp WHERE id = v_de;
      END IF;
      UPDATE ml.pessoas SET empresa_id = v_emp WHERE id = v_pes AND empresa_id IS NULL;
    END IF;
    IF v_pes IS NOT NULL THEN
      INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto)
      VALUES (v_pes, k.missao_id, 'pessoa', 'indicacao', left('Indicada por ' || k.nome || ' como quem decide', 200));
    END IF;
  END IF;
  -- O nome de quem está bloqueado ou na lista dos que ela não responde não fica na linha do tempo (só no aviso).
  IF v_de IS NOT NULL AND v_ant.id IS NULL THEN
    INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto)
    VALUES (v_de, k.missao_id, 'pessoa', 'indicacao',
            CASE WHEN v_mot IN ('bloqueado', 'nao_responder') THEN 'Indicou alguém como quem decide'
                 ELSE left('Indicou ' || v_nome || ' como quem decide', 200) END);
  END IF;
  INSERT INTO ml.indicacoes (missao_id, de_contato, contato_id, lote_id, motivo)
  VALUES (k.missao_id, k.id, v_novo, v_lote, v_mot);

  -- O detalhe do aviso, que o 30 completa com o que o Jean faz.
  v_txt := ml.texto_do_aviso(k.nome, 80) || ' indicou ' || v_nome || CASE WHEN v_pap <> '' THEN ' (' || v_pap || ')' ELSE '' END
    || ' como quem decide' || CASE WHEN v_norm IS NOT NULL AND v_mot IS DISTINCT FROM 'sem_numero' THEN ', final ' || right(v_norm, 4) ELSE '' END;
  IF v_mot IS NULL THEN
    v_txt := v_txt || '. A primeira mensagem para ' || v_nome || ', que só sai com o seu ok, é esta, ' || ml.texto_do_aviso(v_msg, 600)
      || ' (o lote ' || v_lote || ')';
  ELSE
    v_txt := v_txt || '. Não posso chamar, porque ' || CASE v_mot
      WHEN 'sem_numero' THEN 'não veio um número que dê para usar'
      WHEN 'numero_fora_da_conversa' THEN 'o número não está na conversa'
      WHEN 'bloqueado' THEN 'esse número pediu para não receber mais mensagens'
      WHEN 'nao_responder' THEN 'esse número está na lista dos que eu não respondo'
      WHEN 'ja_em_missao_ativa' THEN 'esse número já está numa missão aberta'
      WHEN 'sem_interesse_recente' THEN 'esse número disse que não tinha interesse há menos de 6 meses'
      WHEN 'no_crm_recente' THEN 'já conversei com esse número neste negócio nos últimos 6 meses'
      ELSE 'não consegui escrever a primeira mensagem' END;
  END IF;
  RETURN jsonb_build_object('aviso', 'indicacao', 'missao_id', k.missao_id, 'detalhe', v_txt, 'lote_id', v_lote);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text) IS 'Workflow 21: a empresa indicou quem decide na prospecção; anota no CRM, põe a pessoa indicada na missão com a primeira mensagem num lote que espera o ok do Jean e devolve o aviso "indicacao" (DEC-196, trava 55).';
REVOKE ALL ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text) FROM PUBLIC;

-- O lote da indicação recusado: a pessoa indicada sai da missão (não fica ativa sem nada para receber).
CREATE OR REPLACE FUNCTION ml.indicacao_recusada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.recusado AND NOT OLD.recusado THEN
    UPDATE ml.contatos k SET ativo = false
    FROM ml.indicacoes i
    WHERE i.lote_id = NEW.id AND k.id = i.contato_id AND k.ativo
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND (m.direcao = 'entrada' OR m.estado = 'enviada'));
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.indicacao_recusada() IS 'Gatilho da ml.lotes: o Jean recusou o lote da indicação, e a pessoa indicada sai da missão (DEC-196).';
REVOKE ALL ON FUNCTION ml.indicacao_recusada() FROM PUBLIC;
DROP TRIGGER IF EXISTS indicacao_recusada ON ml.lotes;
CREATE TRIGGER indicacao_recusada AFTER UPDATE OF recusado ON ml.lotes FOR EACH ROW EXECUTE FUNCTION ml.indicacao_recusada();
