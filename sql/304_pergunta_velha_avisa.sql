-- 304_pergunta_velha_avisa.sql — A pergunta de mais de 24 horas não é respondida sozinha: o Jean é avisado, num aviso só por retomada
-- (DEC-557; travas 104 e 159). E a pergunta, ou o "libera", com só uma automática da empresa depois também vira aviso.
-- Quem usa: o 21 (ml.contexto_da_resposta, que agora também grava, e ml.calar_resposta_automatica), o 22 (ml.reler_quentes,
--   ml.conferir_recados_do_jean), o 05 (ml.retomar_sem_resposta_ia) e o gatilho da retomada em ml.missoes.
-- Pode rodar de novo: sim.
-- Apaga dado: não; tira da lista o aviso dado há mais de 90 dias. Não muda dado nenhum ao ser aplicado.
-- O que é:
--   1. Velha é a de mais de 24 horas, contadas da mensagem da pessoa ou do "libera" do Jean, o que for mais novo. O 21 não responde a ela
--      por nenhum caminho (a retomada, a conversa solta, a fila, o 05).
--   2. Na retomada da missão, todas as velhas que esperavam entram juntas na ml.perguntas_ao_jean, e a resposta velha delas sai da fila.
--   3. O aviso espera 2 minutos sem outra (no máximo 10) e sai um só, com quantas e quais. A que já foi resolvida não entra nele.
-- Só a resposta a quem escreveu: a abertura, o lote, o retorno e a prospecção não mudam.
-- Funções recriadas a partir da última versão: contexto_da_resposta (291), retomar_sem_resposta_ia (291), conferir_recados_do_jean (291),
--   reler_quentes (298) e calar_resposta_automatica (237).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A lista do que espera o Jean ----------
CREATE TABLE IF NOT EXISTS ml.perguntas_ao_jean (
  mensagem_id bigint PRIMARY KEY REFERENCES ml.mensagens(id) ON DELETE CASCADE,
  contato_id  bigint NOT NULL REFERENCES ml.contatos(id) ON DELETE CASCADE,
  motivo      text NOT NULL CHECK (motivo IN ('velha', 'automatica')),
  guardada_em timestamptz NOT NULL DEFAULT now(),
  dito_em     timestamptz
);
COMMENT ON TABLE ml.perguntas_ao_jean IS 'As perguntas que ela não responde sozinha e que entram num aviso só ao Jean (DEC-557). Só números, nenhum texto.';
COMMENT ON COLUMN ml.perguntas_ao_jean.mensagem_id IS 'A mensagem da pessoa que ficou sem resposta.';
COMMENT ON COLUMN ml.perguntas_ao_jean.contato_id IS 'O contato.';
COMMENT ON COLUMN ml.perguntas_ao_jean.motivo IS 'velha (mais de 24 horas) ou automatica (só chegou uma automática da empresa depois dela).';
COMMENT ON COLUMN ml.perguntas_ao_jean.guardada_em IS 'Quando entrou na lista.';
COMMENT ON COLUMN ml.perguntas_ao_jean.dito_em IS 'Quando entrou no aviso, ou saiu da lista por já estar resolvida.';
REVOKE ALL ON ml.perguntas_ao_jean FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.pergunta_velha(p_entrada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT GREATEST(e.criada_em, (SELECT max(x.liberada_em) FROM ml.escaladas x WHERE x.contato_id = e.contato_id
                                                   AND x.estado IN ('liberada', 'usada') AND x.liberada_em >= e.criada_em)) < now() - interval '24 hours'
                   FROM ml.mensagens e WHERE e.id = p_entrada), false);
$fn$;
COMMENT ON FUNCTION ml.pergunta_velha(bigint) IS 'A mensagem da pessoa, e o "libera" do Jean depois dela, têm mais de 24 horas: a IA não responde sozinha (DEC-557).';
REVOKE ALL ON FUNCTION ml.pergunta_velha(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.guardar_para_o_jean(p_entrada bigint, p_motivo text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos;
BEGIN
  SELECT c.* INTO k FROM ml.contatos c JOIN ml.mensagens m ON m.contato_id = c.id WHERE m.id = p_entrada AND m.direcao = 'entrada';
  -- Quem saiu, quem pediu para sair e a lista de quem ela não responde não viram aviso; a segurada e a pausada esperam a vez delas.
  IF NOT FOUND OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN RETURN false; END IF;
  UPDATE ml.mensagens SET estado = 'recebida' WHERE contato_id = k.id AND direcao = 'entrada' AND estado = 'sem_resposta_ia' AND id <= p_entrada;
  -- A mesma pergunta só volta ao aviso se o Jean a liberou depois dele.
  INSERT INTO ml.perguntas_ao_jean AS p (mensagem_id, contato_id, motivo) VALUES (p_entrada, k.id, p_motivo)
  ON CONFLICT (mensagem_id) DO UPDATE SET motivo = EXCLUDED.motivo, guardada_em = now(), dito_em = NULL
    WHERE p.dito_em < (SELECT max(x.liberada_em) FROM ml.escaladas x WHERE x.contato_id = p.contato_id);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.guardar_para_o_jean(bigint, text) IS 'Põe a pergunta na lista do aviso ao Jean, uma vez, e a tira da espera do 05 (DEC-557).';
REVOKE ALL ON FUNCTION ml.guardar_para_o_jean(bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.perguntas_para_avisar()
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE v_todas bigint[]; v_vale bigint[]; v_velhas text; v_auto text; v_n integer; v_missao bigint; v_sep text;
BEGIN
  DELETE FROM ml.perguntas_ao_jean WHERE dito_em < now() - interval '90 days';
  -- Espera 2 minutos sem outra, no máximo 10, para as retomadas seguidas virarem um aviso só.
  IF NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p WHERE p.dito_em IS NULL HAVING max(p.guardada_em) <= now() - interval '2 minutes'
                    OR min(p.guardada_em) <= now() - interval '10 minutes') THEN RETURN; END IF;
  v_todas := ARRAY(SELECT p.mensagem_id FROM ml.perguntas_ao_jean p WHERE p.dito_em IS NULL ORDER BY p.mensagem_id FOR UPDATE SKIP LOCKED);
  UPDATE ml.perguntas_ao_jean SET dito_em = now() WHERE mensagem_id = ANY (v_todas);
  -- Fora a que já se resolveu: a pessoa escreveu de novo (vale a mensagem nova), o Jean respondeu, algo saiu depois do aviso guardado, ou saiu da missão.
  v_vale := ARRAY(SELECT p.mensagem_id FROM ml.perguntas_ao_jean p JOIN ml.contatos k ON k.id = p.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE p.mensagem_id = ANY (v_todas) AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- quem escreveu depois de a missão acabar também espera resposta
      AND (mi.estado <> 'encerrada' OR (SELECT d.depois_da_missao FROM ml.mensagens d WHERE d.id = p.mensagem_id))
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k.id AND y.id > p.mensagem_id AND y.criada_em >= p.guardada_em
                        AND ((y.direcao = 'entrada' AND y.automatica IS NULL) OR (y.direcao = 'saida' AND y.tipo <> 'fixa' AND y.estado IN ('na_fila', 'enviada'))))
      -- o "libera" dado depois de entrar na lista
      AND (p.motivo <> 'velha' OR ml.pergunta_velha(p.mensagem_id))
      AND COALESCE(ml.jean_ja_respondeu(p.mensagem_id), '') NOT IN ('saiu', 'saindo'));
  v_n := cardinality(v_vale);
  IF v_n = 0 THEN RETURN; END IF;
  -- O nome e há quanto tempo, por missão quando são várias (com uma só, o 30 já diz qual); o 30 limpa o texto e corta o que passar.
  v_missao := (SELECT CASE WHEN count(DISTINCT k.missao_id) = 1 THEN max(k.missao_id) END FROM ml.perguntas_ao_jean p JOIN ml.contatos k ON k.id = p.contato_id WHERE p.mensagem_id = ANY (v_vale));
  SELECT string_agg(g.linha, '. ' ORDER BY g.nova DESC) FILTER (WHERE g.motivo = 'velha'), string_agg(g.linha, '. ' ORDER BY g.nova DESC) FILTER (WHERE g.motivo = 'automatica')
    INTO v_velhas, v_auto
  FROM (SELECT x.motivo, max(x.criada_em) AS nova, CASE WHEN v_missao IS NULL THEN COALESCE((SELECT upper(left(n.t, 1)) || substr(n.t, 2) FROM (SELECT ml.texto_do_aviso(replace(ml.nome_da_missao(x.missao_id), '.', ' '), 60) AS t) n), 'Uma missão') || ', ' ELSE '' END
          || string_agg(x.quem, ', ' ORDER BY x.criada_em DESC) AS linha
  FROM (SELECT p.motivo, k.missao_id, m.criada_em, COALESCE(NULLIF(ml.texto_do_aviso(replace(k.nome, ',', ' '), 40), ''), 'um contato') || ' ('
               || CASE WHEN m.criada_em < now() - interval '48 hours' THEN floor(extract(epoch FROM now() - m.criada_em) / 86400)::text || ' dias'
                       WHEN m.criada_em < now() - interval '24 hours' THEN '1 dia' ELSE 'hoje' END || ')' AS quem
        FROM ml.perguntas_ao_jean p JOIN ml.mensagens m ON m.id = p.mensagem_id JOIN ml.contatos k ON k.id = p.contato_id WHERE p.mensagem_id = ANY (v_vale)) x
        GROUP BY x.motivo, x.missao_id) g;
  v_sep := CASE WHEN v_missao IS NULL THEN '. ' ELSE ', ' END;
  RETURN QUERY SELECT v_vale[1], 'conferir_resposta'::text, NULL::text, NULL::text, 'perguntas_ao_jean ' || v_n || '. '
      || concat_ws('. ', 'Pergunta de mais de 24 horas' || v_sep || v_velhas, 'Só chegou uma resposta automática depois da pergunta' || v_sep || v_auto),
    v_missao, NULL::bigint, NULL::bigint;
END
$fn$;
COMMENT ON FUNCTION ml.perguntas_para_avisar() IS 'O 22, pela ml.reler_quentes: as perguntas que esperam o Jean, num aviso só, com quantas e quais (DEC-557).';
REVOKE ALL ON FUNCTION ml.perguntas_para_avisar() FROM PUBLIC;

-- ---------- 2. A retomada da missão ----------
CREATE OR REPLACE FUNCTION ml.velhas_na_retomada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r record; v_fila bigint[];
BEGIN
  FOR r IN SELECT k.id AS contato, e.id AS entrada, e.estado FROM ml.contatos k
             CROSS JOIN LATERAL (SELECT x.id, x.estado FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.automatica IS NULL
                                   AND NOT ml.tratada_pela_fixa(x.id) ORDER BY x.id DESC LIMIT 1) e
           WHERE k.missao_id = NEW.id AND k.ativo AND k.estado <> 'saiu' AND ml.pergunta_velha(e.id) AND ml.jean_ja_respondeu(e.id) IS NULL LOOP
    -- As respostas a ela que ficaram na fila, menos a que já começou a sair.
    v_fila := ARRAY(SELECT q.id FROM ml.mensagens q WHERE q.contato_id = r.contato AND q.id > r.entrada AND q.direcao = 'saida' AND q.estado = 'na_fila' AND q.lote_id IS NULL
                      AND q.tipo = 'texto' AND q.parte_de IS NULL AND q.iniciativa IS NULL AND NOT q.retorno AND q.chamada_em IS NULL);
    CONTINUE WHEN r.estado <> 'sem_resposta_ia' AND cardinality(v_fila) = 0
      AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = r.contato AND x.estado = 'liberada' AND x.tipo IN ('pergunta', 'retida') AND x.orientacao IS NOT NULL);
    CONTINUE WHEN NOT ml.guardar_para_o_jean(r.entrada, 'velha');
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'pergunta_velha' WHERE (id = ANY (v_fila) OR parte_de = ANY (v_fila)) AND estado = 'na_fila';
  END LOOP;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.velhas_na_retomada() IS 'Gatilho da retomada: as perguntas de mais de 24 horas que esperavam vão juntas ao aviso do Jean (DEC-557).';
REVOKE ALL ON FUNCTION ml.velhas_na_retomada() FROM PUBLIC;
DROP TRIGGER IF EXISTS velhas_na_retomada ON ml.missoes;
CREATE TRIGGER velhas_na_retomada AFTER UPDATE OF estado ON ml.missoes FOR EACH ROW
  WHEN (OLD.estado IN ('pausada', 'parecer_pronto') AND NEW.estado = 'em_andamento') EXECUTE FUNCTION ml.velhas_na_retomada();

-- ---------- 3. O 21, por qualquer caminho ----------
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m  ml.mensagens;
  k  ml.contatos;
  mi ml.missoes;
  g  ml.estado_geral;
  v_manual text;
  v_depois boolean := false;
  v_acomp  boolean := false;
BEGIN
  IF p_mensagem IS NOT NULL THEN
    SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
    IF NOT FOUND OR m.estado NOT IN ('recebida', 'sem_resposta_ia') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mensagem_invalida'); END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
               AND NOT ml.tratada_pela_fixa(x.id)) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');                    -- a mais nova responde pelas duas
    END IF;
    -- O Jean escreveu um recado depois desta mensagem (DEC-544): ele já respondeu, está respondendo, ou não a tinha visto, e a fila
    -- chama o 21 quando o recado sair. Se ele não sair, a fila devolve a mensagem.
    IF ml.jean_ja_respondeu(m.id) IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'jean_respondeu'); END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    v_depois := m.depois_da_missao;
    -- O acompanhamento aberto (DEC-184): a conversa segue como na missão, com o manual dela.
    v_acomp := v_depois AND ml.acompanhamento_aberto(k.id) IS NOT NULL;
  ELSE
    SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
    IF NOT FOUND OR k.estado <> 'contatado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_lembrar'); END IF;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem volta depois da missão (DEC-178) responde fora dela: a conversa é a da missão, e as regras do 21 são outras.
  IF k.estado = 'saiu' OR (NOT v_depois AND (NOT k.ativo OR mi.estado <> 'em_andamento')) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- A pergunta (ou o "libera" dela) de mais de 24 horas: ela não responde sozinha, e o Jean decide (DEC-557). Vale por qualquer caminho.
  -- O aviso é guardado aqui mesmo, e não num nó do 21: quem para a resposta guarda o aviso.
  IF p_mensagem IS NOT NULL AND ml.pergunta_velha(m.id) THEN
    PERFORM ml.guardar_para_o_jean(m.id, 'velha');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pergunta_velha');
  END IF;
  v_manual := ml.ler_manual(mi.papel);
  IF v_manual IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- Na prospecção, a base de vendas e o manual do negócio vão junto (DEC-128), quando existem.
  IF mi.papel = 'prospeccao' THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(mi.negocio, ''), '[^a-z0-9_]', '_', 'g')), '');
  -- Na secretária, quem chegou por indicação para a AVX ou o RXSync (DEC-141): o manual de vendas e o do negócio.
  ELSIF mi.papel = 'secretaria' AND k.negocio_interesse IS NOT NULL THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || k.negocio_interesse), '');
  END IF;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  RETURN jsonb_build_object(
    'ok', true, 'contato_id', k.id, 'missao_id', mi.id, 'reserva', g.ia_reserva, 'parada', g.ia_parada,
    'papel', mi.papel, 'negocio', mi.negocio,
    -- Depois da missão (DEC-178): se ela já respondeu uma vez a quem voltou, a próxima só passa ao Jean.
    'depois_da_missao', v_depois AND NOT v_acomp,
    'ja_respondeu_depois', v_depois AND NOT v_acomp AND ml.ja_respondeu_depois(k.id),
    -- O acompanhamento depois da missão (DEC-184): ela conversa como na missão, até um fim.
    'acompanhamento', v_acomp,
    'missao_encerrada', mi.estado = 'encerrada',
    -- O roteiro do nicho (prospecção), aprovado pelo Jean: a abertura que este contato recebeu, as objeções e quando
    -- chamar o Jean (DEC-105). Nunca vem de uma conversa.
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ro.objecoes,
                  'quando_chamar', ro.quando_chamar, 'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
      'prazo_decisao', mi.prazo_decisao, 'prazo_entrega', mi.prazo_entrega, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    -- O negócio de quem chegou por indicação (avx ou rxsync, um valor fixo) vai no contato (DEC-141).
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao, 'negocio_interesse', k.negocio_interesse)),
    -- Quem volta (DEC-140): na secretária, as conversas anteriores deste número noutras missões, nos 6 meses de guarda
    -- (ml.historico_do_numero). Texto de terceiro, como a conversa.
    'antes', CASE WHEN mi.papel = 'secretaria' THEN ml.historico_do_numero(k.numero_hmac, k.id) END,
    -- A ordem dos planos da RXSync (DEC-132), calculada aqui e não pela IA: com o teste de abertura rodando (o roteiro
    -- tem a abertura B), do maior para o menor para todos; sem ele, pelo número do contato, par do maior para o menor e
    -- ímpar do menor para o maior. A ordem que cada contato ouviu se refaz depois pelo número e pelo roteiro.
    'ordem_planos', CASE WHEN (mi.papel = 'prospeccao' AND mi.negocio = 'rxsync') OR k.negocio_interesse = 'rxsync' THEN
      CASE WHEN EXISTS (SELECT 1 FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id AND ro.abertura_b IS NOT NULL) OR k.id % 2 = 0
           THEN 'do maior para o menor (o Gestão Inteligente primeiro)' ELSE 'do menor para o maior (o Essencial primeiro)' END END,
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        -- O momento exato (DEC-139): quando chegou, ou quando saiu (a dela; vazio na que ainda não saiu), para o 21 dizer
        -- o dia da semana, o ano e o tempo entre uma e outra. A conversa vai na ordem em que as mensagens chegaram e saíram.
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END,
        'saiu', x.direcao = 'entrada' OR x.estado = 'enviada')
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado IN ('enviada', 'na_fila'))
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;

-- ---------- 4. O 05: a pergunta de antes fica até a mais nova ter resposta ----------
CREATE OR REPLACE FUNCTION ml.retomar_sem_resposta_ia()
RETURNS TABLE (mensagem_id bigint, contato_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
BEGIN
  UPDATE ml.mensagens m SET estado = 'recebida'
  WHERE m.estado = 'sem_resposta_ia'
    AND (EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
                   -- com as duas esperando, a de antes fica até a mais nova ter resposta: esta pode ser só uma automática (DEC-557)
                   AND x.estado <> 'sem_resposta_ia' AND NOT ml.tratada_pela_fixa(x.id))
         -- o Jean já respondeu por recado (DEC-544)
         OR ml.jean_ja_respondeu(m.id) = 'saiu'
         -- o contato saiu ou a missão terminou: não há o que responder, e a mensagem sai da espera; a missão pausada
         -- guarda a mensagem para quando voltar (DEC-145)
         OR NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                        WHERE k.id = m.contato_id AND k.estado <> 'saiu'
                          AND ((k.ativo AND mi.estado IN ('em_andamento', 'pausada')) OR m.depois_da_missao)));
  -- Até 3 tentativas por mensagem: o que a IA recusa sempre (a imagem ruim, a recusa) não volta toda hora (DEC-145); a
  -- que passou disso fica para o Jean ver no Projeto.
  RETURN QUERY UPDATE ml.mensagens m SET tentativas = m.tentativas + 1
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE m.estado = 'sem_resposta_ia' AND k.id = m.contato_id AND m.tentativas < 3
      -- a mais nova responde pelas duas
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id AND NOT ml.tratada_pela_fixa(x.id))
      -- a que espera o recado do Jean sair não gasta a tentativa (DEC-544)
      AND ml.jean_ja_respondeu(m.id) IS NULL
      -- a de quem voltou depois da missão também (DEC-178), menos com a missão pausada
      AND (mi.estado = 'em_andamento' OR (m.depois_da_missao AND mi.estado <> 'pausada'))
    RETURNING m.id, m.contato_id;
END
$fn$;

-- ---------- 5. Só uma automática depois da pergunta (o 21) ----------
CREATE OR REPLACE FUNCTION ml.calar_resposta_automatica(p_mensagem bigint, p_contato bigint, p_humano boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_tipo text; v_ultima bigint; v_pergunta bigint;
BEGIN
  IF p_mensagem IS NULL OR p_contato IS NULL THEN RETURN jsonb_build_object('calar', false); END IF;
  v_ultima := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada');
  IF v_ultima IS DISTINCT FROM p_mensagem THEN RETURN jsonb_build_object('calar', false); END IF;
  v_tipo := ml.entrada_automatica(p_contato, COALESCE(p_humano, false));
  IF v_tipo IS NULL THEN RETURN jsonb_build_object('calar', false); END IF;
  UPDATE ml.mensagens SET automatica = v_tipo WHERE id = p_mensagem AND direcao = 'entrada';
  PERFORM ml.marcar_so_robo(p_contato, false);
  -- A pergunta que esperava a volta, ou o "libera" do Jean, com só esta automática depois (DEC-557): ninguém mais responderia, e ele é avisado.
  v_pergunta := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND e.id < p_mensagem
                   AND e.automatica IS NULL AND NOT ml.tratada_pela_fixa(e.id)
                   AND (e.estado = 'sem_resposta_ia' OR EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = p_contato AND x.estado = 'liberada'
                                                                  AND x.tipo IN ('pergunta', 'retida') AND x.orientacao IS NOT NULL)));
  IF v_pergunta IS NOT NULL AND NOT ml.ia_ja_respondeu(v_pergunta) AND ml.jean_ja_respondeu(v_pergunta) IS NULL THEN
    PERFORM ml.guardar_para_o_jean(v_pergunta, 'automatica');
  END IF;
  UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND estado = 'sem_resposta_ia';
  -- O "respondeu" que a mensagem automática trouxe (a ml.receber_mensagem) não conta: sem nenhuma entrada de pessoa, volta.
  UPDATE ml.contatos k SET estado = 'contatado'
  WHERE k.id = p_contato AND k.estado = 'respondeu'
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.automatica IS NULL);
  RETURN jsonb_build_object('calar', true, 'tipo', v_tipo);
END
$fn$;

-- ---------- 6. A conferência do recado (o 22) ----------
CREATE OR REPLACE FUNCTION ml.conferir_recados_do_jean()
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE h ml.mensagens; e ml.mensagens; k ml.contatos; v_preso boolean; v_troca boolean; v_auto boolean; v_fila bigint[]; v_pode text; v_feitas bigint[] := '{}';
BEGIN
  -- 1 minuto depois de escrito, para a resposta que a IA já estava escrevendo chegar à fila.
  FOR h IN SELECT x.* FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
           WHERE l.tipo = 'recado' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno AND x.baloes_conferidos_em IS NULL
             AND x.criada_em < now() - interval '1 minute' AND ml.situacao_do_recado(x.id) IS NOT NULL
             AND ((x.estado <> 'na_fila' AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila'))
                  -- O preso: a fila tentou de novo depois de 2 horas, e ele não saiu nem está saindo. Com tudo parado, ele só espera.
                  OR (x.estado = 'na_fila' AND x.tentou_em > x.criada_em + interval '2 hours' AND x.tentou_em <> 'infinity'::timestamptz
                      AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes')))
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    v_preso := h.estado = 'na_fila';
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A última mensagem da pessoa, fora a que a resposta fixa atendeu e a automática.
    SELECT x.* INTO e FROM ml.mensagens x WHERE x.direcao = 'entrada' AND ml.mesma_conversa(x.contato_id, h.contato_id)
      AND NOT ml.tratada_pela_fixa(x.id) AND x.automatica IS NULL ORDER BY x.id DESC LIMIT 1;
    CONTINUE WHEN NOT FOUND OR e.id = ANY (v_feitas);
    -- A que chegou depois do recado de um balão só é do 21, que não esperou por ele.
    CONTINUE WHEN e.id > h.id AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id);
    -- Um recado que o Jean escreveu depois de ver a mensagem a respondeu; e, com outro recado ainda por conferir, é ele que decide.
    CONTINUE WHEN ml.jean_ja_respondeu(e.id, CASE WHEN v_preso THEN h.id END) IS NOT NULL;
    -- As respostas que a IA escreveu e que ainda não começaram a sair.
    v_fila := ARRAY(SELECT x.id FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.id > e.id AND x.estado = 'na_fila' AND ml.resposta_da_ia(x.id)
                      AND x.tentou_em IS DISTINCT FROM 'infinity'::timestamptz AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes'));
    -- Já respondida: a resposta dela que saiu, está saindo, ou é do Jean (a que ele soltou, as palavras dele), e a correção.
    CONTINUE WHEN EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.direcao = 'saida' AND x.id > e.id
                            AND (x.estado IN ('na_fila', 'enviada') OR (x.estado = 'retida' AND x.motivo = 'envio_incerto')) AND x.tipo <> 'fixa' AND NOT x.retorno AND x.iniciativa IS NULL
                            AND CASE WHEN x.lote_id IS NULL THEN NOT COALESCE(x.parte_de, x.id) = ANY (v_fila)
                                     ELSE EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = x.lote_id) END);
    v_pode := ml.ia_pode_escrever(e.id);
    CONTINUE WHEN v_pode = 'nao';
    IF v_pode = 'espera' THEN
      UPDATE ml.mensagens SET baloes_conferidos_em = NULL WHERE id = h.id;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = e.contato_id;
    -- Com uma automática depois da pergunta, o 21 não escreve outra resposta (ele só responde à mais nova).
    v_auto := EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.direcao = 'entrada' AND x.id > e.id AND x.automatica IS NOT NULL);
    -- Nesse caso, ou com mais de 24 horas, e sem resposta escrita, ninguém fica calado: o Jean é avisado e decide.
    IF cardinality(v_fila) = 0 AND (v_auto OR e.criada_em < now() - interval '24 hours') THEN
      -- Junto com as outras, num aviso só (DEC-557).
      PERFORM ml.guardar_para_o_jean(e.id, CASE WHEN v_auto THEN 'automatica' ELSE 'velha' END);
      CONTINUE;
    END IF;
    -- O recado preso não sai mais por cima da resposta: fica retido, e o Jean é avisado, com o "pode".
    IF v_preso THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = CASE WHEN id = h.id THEN 'recado_preso' ELSE 'parte_retida' END
      WHERE (id = h.id OR parte_de = h.id) AND estado = 'na_fila';
      RETURN QUERY SELECT h.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(h.id, 'recado_preso'),
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, NULL::bigint;
    END IF;
    -- A resposta que ela já tinha na fila foi escrita sem ler o recado: se algo dele saiu, ela dá lugar a outra; se nada
    -- saiu, ou se o 21 não escreveria outra, ela vale.
    v_troca := EXISTS (SELECT 1 FROM ml.mensagens o JOIN ml.mensagens p ON p.id = o.id OR p.parte_de = o.id
                       WHERE o.id > e.id AND o.parte_de IS NULL AND ml.mesma_conversa(o.contato_id, e.contato_id)
                         AND (p.estado = 'enviada' OR (p.estado = 'retida' AND p.motivo = 'envio_incerto')) AND ml.situacao_do_recado(o.id) IS NOT NULL);
    IF cardinality(v_fila) > 0 AND (v_auto OR NOT v_troca) THEN
      UPDATE ml.mensagens SET reler = false WHERE id = ANY (v_fila) OR parte_de = ANY (v_fila);
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE (id = ANY (v_fila) OR parte_de = ANY (v_fila)) AND estado = 'na_fila';
    -- A que a IA não conseguiu responder antes é respondida por aqui, e o 05 não a chama também.
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = e.id AND estado = 'sem_resposta_ia';
    v_feitas := v_feitas || e.id;
    RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_do_recado'::text, k.missao_id, k.id, e.id;
  END LOOP;
END
$fn$;

-- ---------- 7. A conversa solta (o 22) ----------
CREATE OR REPLACE FUNCTION ml.reler_quentes()
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE m ml.mensagens; k ml.contatos; v_andou boolean; v_entrada bigint; v_jean text; v_lib boolean;
BEGIN
  -- As perguntas que esperam o Jean, num aviso só (DEC-557).
  RETURN QUERY SELECT * FROM ml.perguntas_para_avisar();
  FOR k IN SELECT * FROM ml.contatos x WHERE x.responder_ao_soltar IS NOT NULL AND x.segurada_em IS NULL
             ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    -- O "libera" do Jean que ainda não virou resposta (DEC-551): o "vou confirmar" de antes não conta como resposta, e, com um
    -- recado dele por terminar, a mensagem espera a conferência em vez de se perder.
    v_lib := EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada');
    v_jean := ml.jean_ja_respondeu(k.responder_ao_soltar);
    CONTINUE WHEN v_lib AND v_jean IN ('saindo', 'depois');
    UPDATE ml.contatos SET responder_ao_soltar = NULL, relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = k.id)
    WHERE id = k.id;
    -- A que um recado do Jean respondeu, ou que a conferência dele vai olhar, não volta por aqui (DEC-544).
    IF v_jean IS NULL AND (v_lib OR NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                     AND s.id > k.responder_ao_soltar AND s.estado IN ('na_fila', 'enviada'))) THEN
      -- Os recados que já terminaram contam como conferidos: a mensagem volta à IA por aqui, e não duas vezes (DEC-544).
      UPDATE ml.mensagens x SET baloes_conferidos_em = now()
      WHERE x.contato_id = k.id AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND x.estado <> 'na_fila' AND x.baloes_conferidos_em IS NULL AND ml.situacao_do_recado(x.id) IS NOT NULL;
      -- Com uma automática da empresa por último, o 21 não escreveria a resposta liberada: o Jean é avisado (DEC-551).
      IF v_lib AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k.id AND y.direcao = 'entrada' AND y.id >= k.responder_ao_soltar AND y.automatica IS NOT NULL) THEN
        PERFORM ml.guardar_para_o_jean((SELECT COALESCE(max(y.id), k.responder_ao_soltar) FROM ml.mensagens y WHERE y.contato_id = k.id AND y.direcao = 'entrada'
          AND y.automatica IS NULL AND NOT ml.tratada_pela_fixa(y.id)), 'automatica');
        CONTINUE;
      END IF;
      RETURN QUERY SELECT k.responder_ao_soltar, 'reescrever'::text, NULL::text, NULL::text, 'conversa_solta'::text,
        k.missao_id, k.id, k.responder_ao_soltar;
    END IF;
  END LOOP;
  FOR m IN SELECT * FROM ml.mensagens x WHERE x.reler AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now()) ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    IF m.lote_id IS NOT NULL THEN
      UPDATE ml.mensagens SET reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Com um recado do Jean depois da mensagem dela (DEC-544): respondida, esta sai da fila; por conferir, a conferência decide.
    v_jean := ml.jean_ja_respondeu((SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                      AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL));
    IF v_jean = 'saiu' THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'jean_respondeu', reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
    END IF;
    CONTINUE WHEN v_jean IS NOT NULL;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    SELECT max(e.id) INTO v_entrada FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada';
    v_andou := EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                         AND e.id > COALESCE(m.reler_desde, m.id))
            OR EXISTS (SELECT 1 FROM ml.mensagens s JOIN ml.lotes l ON l.id = s.lote_id
                       WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND l.tipo = 'recado' AND l.liberado
                         AND s.id > GREATEST(COALESCE(m.reler_desde, m.id), COALESCE(k.relido_ate, 0))
                         AND s.estado IN ('na_fila', 'enviada'));
    IF v_andou THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'conversa_andou', reler = false
      WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      -- O recado até aqui já vai estar no pedido novo: não conta de novo (senão, o 21 reescreveria sem fim).
      UPDATE ml.contatos SET relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = m.contato_id)
      WHERE id = m.contato_id;
      -- Os recados que já terminaram contam como conferidos: a mensagem volta à IA por aqui, e não duas vezes (DEC-544).
      UPDATE ml.mensagens x SET baloes_conferidos_em = now()
      WHERE x.contato_id = k.id AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND x.estado <> 'na_fila' AND x.baloes_conferidos_em IS NULL AND ml.situacao_do_recado(x.id) IS NOT NULL;
      IF v_entrada IS NOT NULL THEN
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, 'conversa_andou'::text,
          k.missao_id, m.contato_id, v_entrada;
      END IF;
    ELSE
      UPDATE ml.mensagens SET reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
    END IF;
  END LOOP;
END
$fn$;
