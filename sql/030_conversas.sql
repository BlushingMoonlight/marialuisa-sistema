-- 030_conversas.sql — A revisão ampla de 02/12/2026, 2: as conversas.
--
-- O que é: a DEC-145. Nenhuma mensagem de contato fica sem resposta para sempre: a que chega com a missão pausada fica
--   guardada para a volta; a mais nova que recebeu a resposta fixa não tira a vez da anterior; a resposta velha volta
--   ao 21 uma vez só por contato; o lembrete não envelhece esperando a janela. Na hora de mandar, o "parar tudo", o
--   bloqueio, a lista e a missão são conferidos de novo, e a parte 2 só sai depois da 1. O agradecimento do "esquecer"
--   sai com a missão pausada, e não vai a quem pediu para sair. Na secretária, quem volta começa de novo, e a limpeza
--   apaga o que a IA anotou antes do contato.
-- Quem usa: o 20 (ml.receber_e_atender, ml.entrar_na_secretaria), o 21 (ml.quem_responde, ml.contexto_da_resposta,
--   ml.gravar_resposta), o
--   22 (ml.fila_para_enviar, ml.liberar_envio, ml.reservar_envio), o 05 (ml.retomar_sem_resposta_ia), o 02
--   (ml.limpeza_diaria), o 17 e o 54 (ml.pedir_esquecer).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A entrada que recebeu a resposta fixa: a mensagem seguinte da conversa é a fixa dela.
CREATE OR REPLACE FUNCTION ml.tratada_pela_fixa(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT s.direcao = 'saida' AND s.tipo = 'fixa'
                   FROM ml.mensagens e JOIN ml.mensagens s ON s.contato_id = e.contato_id AND s.id > e.id
                   WHERE e.id = p_mensagem AND s.parte_de IS NULL ORDER BY s.id LIMIT 1), false);
$fn$;
COMMENT ON FUNCTION ml.tratada_pela_fixa(bigint) IS 'Workflow 21: a mensagem do contato que já recebeu a resposta fixa (DEC-145).';

-- A ml.quem_responde do 021, sem contar a mensagem já atendida pela fixa.
CREATE OR REPLACE FUNCTION ml.quem_responde(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; n ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
  IF NOT FOUND THEN RETURN jsonb_build_object('responder', false, 'motivo', 'mensagem_invalida'); END IF;
  -- A mais nova que a IA responde: a que recebeu a resposta fixa (a saída, o "é IA?", o fechar) já foi atendida, e não
  -- tira a vez da anterior (DEC-145).
  SELECT * INTO n FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND NOT ml.tratada_pela_fixa(x.id) ORDER BY x.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('responder', false, 'motivo', 'mais_nova'); END IF;
  IF n.id = m.id THEN
    IF m.tipo <> 'foto' AND EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = m.contato_id AND f.direcao = 'entrada'
                AND f.tipo = 'foto' AND f.id < m.id AND f.criada_em >= m.criada_em - interval '6 seconds'
                AND NOT ml.tratada_pela_fixa(f.id)) THEN
      RETURN jsonb_build_object('responder', false, 'motivo', 'a_foto_responde');
    END IF;
    RETURN jsonb_build_object('responder', true, 'mensagem_id', m.id, 'com_imagem', m.tipo = 'foto');
  END IF;
  IF m.tipo = 'foto' AND n.criada_em <= m.criada_em + interval '6 seconds'
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = m.contato_id AND f.direcao = 'entrada'
                       AND f.tipo = 'foto' AND f.id > m.id) THEN
    RETURN jsonb_build_object('responder', true, 'mensagem_id', n.id, 'com_imagem', true);
  END IF;
  RETURN jsonb_build_object('responder', false, 'motivo', 'mais_nova');
END
$fn$;

-- A ml.contexto_da_resposta do 028, com o mesmo critério da mais nova.
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m  ml.mensagens;
  k  ml.contatos;
  mi ml.missoes;
  g  ml.estado_geral;
  v_manual text;
BEGIN
  IF p_mensagem IS NOT NULL THEN
    SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
    IF NOT FOUND OR m.estado NOT IN ('recebida', 'sem_resposta_ia') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mensagem_invalida'); END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
               AND NOT ml.tratada_pela_fixa(x.id)) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');                    -- a mais nova responde pelas duas
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  ELSE
    SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
    IF NOT FOUND OR k.estado <> 'contatado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_lembrar'); END IF;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao'); END IF;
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

-- A ml.gravar_resposta do 028, com o mesmo critério da mais nova.
CREATE OR REPLACE FUNCTION ml.gravar_resposta(p_mensagem bigint, p_contato bigint, p_texto text, p_preco text,
                                              p_prazo text, p_condicoes text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k        ml.contatos;
  mi       ml.missoes;
  v_preco  numeric;
  v_prazo  date;
  v_cond   text := NULLIF(left(btrim(COALESCE(p_condicoes, '')), 200), '');
  v_texto  text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_aviso  text;
  v_fila   bigint;
  v_teto   boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT FOUND OR NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- O lembrete (sem a mensagem) só vale para quem nunca escreveu: se o contato escreveu enquanto a IA pensava, o
  -- lembrete não entra, e a mensagem dele é respondida pelo caminho de sempre (DEC-093).
  IF p_mensagem IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_escreveu');
  END IF;
  -- Chegou outra mensagem enquanto a IA respondia: vale só a resposta à mais nova (DEC-083).
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem
                                     AND NOT ml.tratada_pela_fixa(x.id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  IF p_mensagem IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  END IF;
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- O teto de respostas (DEC-115), de novo aqui: a resposta que a IA escreveu enquanto o contato passava do teto não sai.
  -- O aviso do teto vai no fim, só se não houver outro (o "quer fechar" vem antes, e o do teto sai na vez seguinte).
  IF v_texto IS NOT NULL AND ml.passou_do_teto(k.id) THEN
    v_texto := NULL;
    v_teto := true;
  END IF;
  IF v_texto IS NOT NULL THEN v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto'); END IF;

  -- Os campos (trava 10): só o que veio certo; o resto fica como estava.
  IF replace(btrim(COALESCE(p_preco, '')), ',', '.') ~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' THEN
    v_preco := replace(btrim(p_preco), ',', '.')::numeric;
  END IF;
  IF btrim(COALESCE(p_prazo, '')) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    BEGIN v_prazo := btrim(p_prazo)::date; EXCEPTION WHEN others THEN v_prazo := NULL; END;
  END IF;
  IF p_mensagem IS NOT NULL AND (v_preco IS NOT NULL OR v_prazo IS NOT NULL OR v_cond IS NOT NULL) THEN
    INSERT INTO ml.campos_extraidos (contato_id, preco, prazo, condicoes) VALUES (k.id, v_preco, v_prazo, v_cond)
    ON CONFLICT (contato_id) DO UPDATE SET preco = COALESCE(EXCLUDED.preco, ml.campos_extraidos.preco),
      prazo = COALESCE(EXCLUDED.prazo, ml.campos_extraidos.prazo),
      condicoes = COALESCE(EXCLUDED.condicoes, ml.campos_extraidos.condicoes), atualizado_em = now();
  END IF;

  -- O estado, de uma lista fixa por papel; a IA nunca marca "saiu" nem "sem resposta" e nunca rebaixa: "quer fechar",
  -- "precisa do Jean" e "lead" só o Jean tira, e "proposta recebida" e "interessado" não voltam a "respondeu".
  IF p_mensagem IS NOT NULL AND p_estado <> k.estado
     AND ((mi.papel = 'prospeccao' AND p_estado IN ('respondeu', 'interessado', 'lead', 'sem_interesse', 'precisa_do_jean'))
          OR (mi.papel = 'secretaria' AND p_estado IN ('respondeu', 'precisa_do_jean'))
          -- Na secretária, quem chegou por indicação para um negócio também vira lead (DEC-141).
          OR (mi.papel = 'secretaria' AND p_estado = 'lead' AND k.negocio_interesse IS NOT NULL)
          OR (mi.papel = 'orcamento' AND p_estado IN ('respondeu', 'proposta_recebida', 'quer_fechar', 'precisa_do_jean')))
     AND NOT (k.estado IN ('quer_fechar', 'precisa_do_jean', 'lead') AND p_estado IN ('respondeu', 'proposta_recebida', 'interessado', 'sem_interesse'))
     AND NOT (k.estado IN ('proposta_recebida', 'interessado') AND p_estado = 'respondeu') THEN
    UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
    IF p_estado IN ('quer_fechar', 'precisa_do_jean', 'lead') THEN v_aviso := p_estado; END IF;
    -- Mudou de ideia (interessado ou lead depois de dizer não): sai da lista do não.
    IF p_estado IN ('interessado', 'lead') AND mi.negocio IS NOT NULL THEN
      DELETE FROM ml.sem_interesse WHERE numero_hmac = k.numero_hmac AND negocio = mi.negocio;
    END IF;
    -- "Não tenho interesse" não volta numa prospecção do mesmo negócio por 6 meses (DEC-103).
    IF p_estado = 'sem_interesse' AND mi.negocio IS NOT NULL THEN
      INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, mi.negocio, now() + interval '6 months')
      ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
    END IF;
  END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) IS 'Workflow 21: a resposta na fila, os campos (trava 10) e o estado do contato, de uma lista fixa por papel (orçamento, prospecção, secretária); diz quando avisar o Jean; o teto de respostas (DEC-083, DEC-093, DEC-104, DEC-110, DEC-115); na secretária, o lead de quem chegou por indicação para um negócio (DEC-141); a mais nova que recebeu a fixa não conta (DEC-145).';

-- A ml.retomar_sem_resposta_ia do 006, que guarda a da missão pausada e devolve só as das missões em andamento.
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
                   AND NOT ml.tratada_pela_fixa(x.id))
         -- o contato saiu ou a missão terminou: não há o que responder, e a mensagem sai da espera; a missão pausada
         -- guarda a mensagem para quando voltar (DEC-145)
         OR NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                        WHERE k.id = m.contato_id AND k.ativo AND k.estado <> 'saiu' AND mi.estado IN ('em_andamento', 'pausada')));
  -- Até 3 tentativas por mensagem: o que a IA recusa sempre (a imagem ruim, a recusa) não volta toda hora (DEC-145); a
  -- que passou disso fica para o Jean ver no Projeto.
  RETURN QUERY UPDATE ml.mensagens m SET tentativas = m.tentativas + 1
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE m.estado = 'sem_resposta_ia' AND k.id = m.contato_id AND mi.estado = 'em_andamento' AND m.tentativas < 3
    RETURNING m.id, m.contato_id;
END
$fn$;

-- A ml.receber_e_atender do 027, que guarda a mensagem da missão pausada.
CREATE OR REPLACE FUNCTION ml.receber_e_atender(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text,
                                                p_tipo text, p_citados text[], p_numero text, p_nome text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_antiga bigint;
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
    SELECT k.missao_id INTO v_antiga FROM ml.contatos k
    JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE k.numero_hmac = p_hmac_conversa AND k.apagado_em IS NULL AND k.estado <> 'saiu' AND mi.papel <> 'secretaria'
      -- Quem pediu para sair nunca vira aviso de quem voltou (trava 1).
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac_conversa)
      AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.criada_em > now() - interval '6 months')
    ORDER BY k.id DESC LIMIT 1;
    IF v_antiga IS NOT NULL THEN r := r || jsonb_build_object('aviso', 'voltou_a_escrever', 'missao_id', v_antiga); END IF;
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
  RETURN r;
END
$fn$;

-- A ml.entrar_na_secretaria do 029, que começa de novo quem volta.
CREATE OR REPLACE FUNCTION ml.entrar_na_secretaria(p_hmac text, p_numero text, p_nome text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_mis bigint := ml.secretaria_ligada();
  v_id  bigint;
  v_num text := ml.normalizar_numero(p_numero);
BEGIN
  IF v_mis IS NULL OR COALESCE(p_hmac, '') !~ '^[0-9a-f]{64}$' OR v_num IS NULL THEN RETURN NULL; END IF;
  -- Duas mensagens seguidas do mesmo número não abrem dois contatos: uma espera a outra.
  PERFORM pg_advisory_xact_lock(hashtext('secretaria:' || p_hmac));
  -- Quem pediu para sair não volta pela secretária (trava 1): segue como mensagem de fora.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac) THEN RETURN NULL; END IF;
  -- Já está ativo na própria secretária (a mensagem anterior acabou de abrir o contato): segue nele.
  SELECT id INTO v_id FROM ml.contatos WHERE numero_hmac = p_hmac AND ativo AND missao_id = v_mis;
  IF FOUND THEN RETURN v_id; END IF;
  -- Já está numa missão aberta: não é da secretária.
  IF EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = p_hmac AND ativo) THEN RETURN NULL; END IF;
  -- O contato que o Jean mandou esquecer (que só espera o agradecimento sair) não reabre: quem escreve vira um contato
  -- novo (DEC-142).
  SELECT id INTO v_id FROM ml.contatos WHERE missao_id = v_mis AND numero_hmac = p_hmac AND esquecido_em IS NULL ORDER BY id DESC LIMIT 1;
  IF v_id IS NOT NULL THEN
    -- Quem volta depois dos 7 dias começa de novo: o estado volta a "respondeu", e o "precisa do Jean" e o lead avisam
    -- de novo (DEC-145).
    UPDATE ml.contatos SET ativo = true, numero = v_num, apagado_em = NULL, estado = 'respondeu' WHERE id = v_id;
  ELSE
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
    VALUES (v_mis, 'pessoa', COALESCE(NULLIF(left(regexp_replace(btrim(COALESCE(p_nome, '')), '[^[:alnum:] .''-]', '', 'g'), 80), ''), 'Quem escreveu'),
            v_num, p_hmac, 'procurou_o_jean',
            'escreveu para o número dela em ' || to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'),
            'legítimo interesse (LGPD, art. 7º, IX): atender o pedido que a própria pessoa fez ao escrever', 'respondeu')
    RETURNING id INTO v_id;
  END IF;
  RETURN v_id;
END
$fn$;

-- A ml.limpeza_diaria do 029, que apaga o que a IA anotou antes do contato da secretária.
CREATE OR REPLACE FUNCTION ml.limpeza_diaria()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_limite  timestamptz := now() - interval '6 months';
  v_textos  integer; v_campos integer; v_contatos integer; v_pessoas integer; v_ordens integer; v_citados integer; v_fechados integer;
BEGIN
  -- Na secretária, o contato fica ativo 7 dias depois da última mensagem; depois, o número fica livre para outra missão
  -- (DEC-110). Os recados saem em 6 meses, como as conversas.
  UPDATE ml.contatos k SET ativo = false
  FROM ml.missoes mi
  WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id
                    AND (m.criada_em > now() - interval '7 days' OR m.estado = 'na_fila'));
  DELETE FROM ml.recados WHERE criado_em < now() - interval '6 months';
  -- A secretária não encerra: as conversas dela saem pela idade de cada mensagem (6 meses, trava 19), e quem não
  -- escreve há 6 meses sai por inteiro (é sempre pessoa física).
  UPDATE ml.mensagens m SET texto = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.papel = 'secretaria' AND m.criada_em < v_limite AND m.texto IS NOT NULL;
  UPDATE ml.mensagens m SET contato_id = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.papel = 'secretaria' AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  -- O que a IA anotou desses contatos sai antes deles (sem isto, a chave estrangeira derrubava a limpeza inteira, DEC-145).
  DELETE FROM ml.campos_extraidos c USING ml.contatos k, ml.missoes mi WHERE c.contato_id = k.id AND k.missao_id = mi.id
    AND mi.papel = 'secretaria' AND NOT k.ativo AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = k.id);
  DELETE FROM ml.contatos k USING ml.missoes mi WHERE k.missao_id = mi.id AND mi.papel = 'secretaria' AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = k.id);
  -- A busca de empresas pelo WhatsApp sai em 7 dias (trava 38, DEC-109).
  DELETE FROM ml.buscas WHERE criada_em < now() - interval '7 days';
  v_fechados := ml.fechar_encerradas();
  -- O que o Jean mandou esquecer e esperava só o agradecimento sair (DEC-142).
  PERFORM ml.terminar_esquecimentos();
  UPDATE ml.mensagens m SET texto = NULL
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.encerrada_em < v_limite AND m.texto IS NOT NULL;
  GET DIAGNOSTICS v_textos = ROW_COUNT;
  DELETE FROM ml.campos_extraidos c USING ml.contatos k, ml.missoes mi
  WHERE c.contato_id = k.id AND k.missao_id = mi.id AND mi.encerrada_em < v_limite;
  GET DIAGNOSTICS v_campos = ROW_COUNT;
  -- O parecer inteiro sai do texto (pode ter o nome de uma pessoa física): fica só que houve um parecer.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado pelos 6 meses (DEC-025).' FROM ml.missoes mi
  WHERE p.missao_id = mi.id AND mi.encerrada_em < v_limite AND p.texto <> 'Parecer apagado pelos 6 meses (DEC-025).';
  -- Pessoa física sai por inteiro (menos o bloqueio, que é outra tabela); empresa e grupo ficam só com o nome.
  UPDATE ml.mensagens m SET contato_id = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND k.tipo = 'pessoa' AND mi.encerrada_em < v_limite;
  DELETE FROM ml.contatos k USING ml.missoes mi WHERE k.missao_id = mi.id AND k.tipo = 'pessoa' AND mi.encerrada_em < v_limite;
  GET DIAGNOSTICS v_pessoas = ROW_COUNT;
  UPDATE ml.contatos k SET numero = NULL, horario_atendimento = NULL, apagado_em = now() FROM ml.missoes mi
  WHERE k.missao_id = mi.id AND mi.encerrada_em < v_limite AND k.apagado_em IS NULL;
  GET DIAGNOSTICS v_contatos = ROW_COUNT;
  DELETE FROM ml.numeros_citados WHERE visto_em < v_limite;
  GET DIAGNOSTICS v_citados = ROW_COUNT;
  DELETE FROM ml.ordens_pendentes WHERE criada_em < now() - interval '1 day';
  -- A ficha de passagem sai em 6 meses (DEC-137), e os pedaços de ordem do Jean, em um dia (DEC-122).
  DELETE FROM ml.fichas_passagem WHERE criada_em < v_limite;
  DELETE FROM ml.pedacos_do_jean WHERE recebido_em < now() - interval '1 day';
  GET DIAGNOSTICS v_ordens = ROW_COUNT;
  PERFORM ml.marcar_rodada(2::smallint);
  RETURN jsonb_build_object('apagados', jsonb_build_object('textos', v_textos, 'campos', v_campos, 'pessoas', v_pessoas,
    'contatos', v_contatos, 'citados', v_citados, 'ordens', v_ordens), 'contatos_fechados', v_fechados);
END
$fn$;

-- A ml.fila_para_enviar do 028: uma resposta velha por contato, o lembrete fora da regra das 24 horas e o agradecimento
-- com a missão pausada.
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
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
           ORDER BY (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    CONTINUE WHEN m.contato_id IS NOT NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
    -- (DEC-145).
    IF m.lote_id IS NULL AND m.tipo = 'texto'
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
       AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
            OR m.criada_em < now() - interval '7 days') THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
      CONTINUE;
    END IF;
    -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145).
    IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.criada_em < now() - interval '24 hours'
       AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id) THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
      -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
        AND criada_em < now() - interval '24 hours';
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
    v_venda := ml.conferir_venda(m.texto, k.missao_id, k.id);
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;

-- A ml.liberar_envio do 011, com o agradecimento na missão pausada.
CREATE OR REPLACE FUNCTION ml.liberar_envio(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  g ml.estado_geral;
  m ml.mensagens;
  k ml.contatos;
  mi ml.missoes;
  l ml.lotes;
  v_descartar text;
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem FOR UPDATE;
  IF NOT FOUND OR m.estado <> 'na_fila' OR m.direcao <> 'saida' THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'nao_esta_na_fila'); END IF;
  IF g.parado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'parar_tudo'); END IF;              -- trava 13
  IF NOT g.numero_no_ar THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'numero_fora'); END IF;   -- trava 12
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac) THEN v_descartar := 'bloqueado';      -- trava 1
  ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN v_descartar := 'nao_responder'; -- trava 28
  ELSIF m.contato_id IS NULL THEN v_descartar := 'sem_contato';
  END IF;
  IF v_descartar IS NULL THEN
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
    IF k.estado = 'saiu' THEN v_descartar := 'saiu';
    ELSIF l.recusado THEN v_descartar := 'lote_recusado';
    ELSIF mi.estado = 'encerrada' AND COALESCE(l.tipo, '') <> 'agradecimento' THEN v_descartar := 'missao_encerrada';
    END IF;
  END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  IF mi.estado = 'encerrada' THEN NULL;                                                  -- só o agradecimento chega aqui
  -- O recado do Jean sai com a missão pausada ou com o parecer pronto (DEC-097); na que ainda espera a aprovação do
  -- primeiro lote, espera com ela, para não chegar antes da primeira mensagem.
  -- O agradecimento também (o do "esquecer", DEC-145).
  ELSIF mi.estado <> 'em_andamento' AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  IF NOT ml.sai_na_hora(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  -- O ritmo da prospecção, o que o Jean mandou no briefing (trava 30, DEC-101): só a iniciativa dela.
  IF mi.papel = 'prospeccao' AND NOT ml.sai_na_hora(m.id) THEN
    v_descartar := ml.ritmo_segura(mi.id);
    IF v_descartar IS NOT NULL THEN RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar); END IF;
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;

-- A ml.reservar_envio do 019, que confere de novo na hora de mandar (sem a janela e o ritmo, que a fila já conferiu).
CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; g ml.estado_geral; k ml.contatos; mi ml.missoes; l ml.lotes; p ml.mensagens;
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  -- Na hora de mandar, confere de novo o que pode ter mudado desde a fila (DEC-145), sem refazer a janela nem o ritmo
  -- (a fila já fez, e a própria mensagem contaria no ritmo): o "parar tudo", o número, o bloqueio, a lista dos que ela
  -- não responde, quem saiu e a missão.
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'bloqueado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF k.estado = 'saiu' THEN RETURN false; END IF;
  IF mi.estado <> 'em_andamento'
     AND NOT (mi.estado = 'encerrada' AND COALESCE(l.tipo, '') = 'agradecimento')
     AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN false;
  END IF;
  -- A parte 2 ou 3 só sai depois da 1; se a 1 não vai sair (retida, descartada), a irmã fica retida junto.
  IF m.parte_de IS NOT NULL THEN
    SELECT * INTO p FROM ml.mensagens WHERE id = m.parte_de;
    IF p.estado IN ('retida', 'descartada') THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida' WHERE id = m.id AND estado = 'na_fila';
      RETURN false;
    END IF;
    IF p.estado <> 'enviada' THEN RETURN false; END IF;
  END IF;
  UPDATE ml.mensagens SET tentou_em = 'infinity', enviando_em = now()
  WHERE id = p_mensagem AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.reservar_envio(bigint) IS 'Workflow 22: reserva a mensagem para o envio, conferindo de novo o parar tudo, o número, o bloqueio, a lista, a missão e a parte 1 (DEC-145).';

-- A ml.pedir_esquecer do 029, sem agradecimento a quem pediu para sair.
CREATE OR REPLACE FUNCTION ml.pedir_esquecer(p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; o jsonb; v_id bigint; v_nr boolean; v_ag boolean; v_msg text; v_cod text;
BEGIN
  v_id  := CASE WHEN COALESCE(p_campos->>'contato_id', '') ~ '^[0-9]{1,18}$' THEN (p_campos->>'contato_id')::bigint END;
  v_nr  := COALESCE(p_campos->>'nao_responder', 'false') IN ('true', 'sim');
  v_ag  := COALESCE(p_campos->>'agradecer', 'false') IN ('true', 'sim');
  v_msg := btrim(COALESCE(p_campos->>'mensagem', ''));
  v := ml.ver_esquecer(v_id);
  IF NOT (v->>'ok')::boolean THEN RETURN ml.recusar_comando('esquecer', NULL, v->>'motivo'); END IF;
  -- O agradecimento precisa do texto, que o Jean vê no "pode"; e não vai a quem entra na lista dos que ela não responde.
  IF v_ag AND v_msg = '' THEN RETURN ml.recusar_comando('esquecer', NULL, 'sem_mensagem'); END IF;
  -- O agradecimento cabe inteiro no aviso que o Jean vê (trava 29).
  IF v_ag AND length(v_msg) > 300 THEN RETURN ml.recusar_comando('esquecer', NULL, 'mensagem_longa'); END IF;
  IF v_ag AND v_nr THEN RETURN ml.recusar_comando('esquecer', NULL, 'agradecer_e_nao_responder'); END IF;
  -- Quem pediu para sair não recebe agradecimento (sairia descartado em silêncio, DEC-145).
  IF v_ag AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = v_id AND (k.estado = 'saiu'
                      OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac))) THEN
    RETURN ml.recusar_comando('esquecer', NULL, 'agradecer_saiu');
  END IF;
  IF (v_nr OR v_ag) AND v->>'final' IS NULL THEN RETURN ml.recusar_comando('esquecer', NULL, 'sem_numero'); END IF;
  IF COALESCE(p_campos->>'origem', '') = 'projeto' THEN
    -- Pelo Projeto: a ordem fica à parte, sem descartar a que espera o "pode" no WhatsApp, e só vale com o código.
    LOOP
      v_cod := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))::bit(32)::bigint % 1000000)::text, 6, '0');
      EXIT WHEN NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE codigo = v_cod);
    END LOOP;
    INSERT INTO ml.ordens_pendentes (comando, campos, codigo, expira_em)
    VALUES ('esquecer', jsonb_build_object('contato_id', v_id, 'nao_responder', v_nr, 'agradecer', v_ag,
                                           'mensagem', CASE WHEN v_ag THEN v_msg ELSE '' END, 'origem', 'projeto'),
            v_cod, now() + interval '15 minutes');
    o := jsonb_build_object('ok', true, 'codigo', v_cod);
  ELSE
    o := ml.criar_ordem_pendente('esquecer', jsonb_build_object('contato_id', v_id, 'nao_responder', v_nr, 'agradecer', v_ag,
                                                                'mensagem', CASE WHEN v_ag THEN v_msg ELSE '' END));
  END IF;
  IF NOT (o->>'ok')::boolean THEN RETURN o; END IF;
  RETURN jsonb_build_object('ok', true, 'codigo', o->>'codigo', 'previa', v,
                            'nao_responder', v_nr, 'agradecer', v_ag, 'mensagem', CASE WHEN v_ag THEN v_msg ELSE '' END);
END
$fn$;

COMMENT ON FUNCTION ml.retomar_sem_resposta_ia() IS 'Workflow 05: as mensagens que ficaram sem a resposta da IA (a IA que falhou, a missão que voltou da pausa), até 3 tentativas cada, das missões em andamento (DEC-069, DEC-145).';
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'Workflow 22: se a mensagem pode sair agora (as travas, a missão, a janela e o ritmo); o recado e o agradecimento saem com a missão pausada ou com o parecer pronto (DEC-097, DEC-145).';
COMMENT ON FUNCTION ml.quem_responde(bigint) IS 'Workflow 21: qual mensagem do contato a IA responde depois do silêncio, sem contar a que já recebeu a resposta fixa (DEC-122, DEC-145).';
COMMENT ON FUNCTION ml.receber_e_atender(text, text, boolean, text, text, text[], text, text) IS 'Workflow 20: a ml.receber_mensagem, a secretária (DEC-110), o aviso de quem voltou (DEC-140) e a mensagem guardada da missão pausada (DEC-145).';
COMMENT ON FUNCTION ml.entrar_na_secretaria(text, text, text) IS 'Workflow 20: abre ou reabre o contato de quem escreveu na secretária, com a origem e a base legal (trava 18, DEC-110); o esquecido não reabre (DEC-142); quem volta começa de novo, em respondeu (DEC-145).';
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora, com as conferências; a resposta velha volta ao 21 uma vez por contato, e o lembrete espera a janela até 7 dias (DEC-145).';
REVOKE ALL ON FUNCTION ml.tratada_pela_fixa(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.quem_responde(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.contexto_da_resposta(bigint, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.retomar_sem_resposta_ia() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.receber_e_atender(text, text, boolean, text, text, text[], text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.entrar_na_secretaria(text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.limpeza_diaria() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.reservar_envio(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.pedir_esquecer(jsonb) FROM PUBLIC;
