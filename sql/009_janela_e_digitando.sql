-- 009_janela_e_digitando.sql — A janela só limita a iniciativa dela, o tempo do "digitando..." e o comando "mudar janela".
--
-- O que é: (1) a resposta a quem escreveu sai a qualquer hora, com a missão em andamento: a janela do Jean e o horário
--   do contato passam a valer só para o que ela manda por iniciativa própria (a primeira mensagem, a rodada nova, o
--   recado, o agradecimento, o lembrete; DEC-093); as respostas que esperavam na fila só por causa disso saem na hora;
--   (2) o tempo que ela espera, com o "digitando...", antes de mandar cada mensagem, proporcional ao tamanho (DEC-093);
--   (3) o comando 19, "mudar janela", que muda a janela de uma missão e reavalia a fila dela na hora (DEC-094).
-- Quem usa: o 22 (ml.fila_para_enviar, uma mensagem por contato em cada rodada, e ml.liberar_envio; ml.tempo_digitando),
--   o 21 (ml.gravar_resposta: o lembrete só a quem nunca escreveu), o 19 (ml.mudar_janela) e o 17 (a
--   ordem "mudar_janela" espera o "pode" com o código, trava 29).
-- Pode rodar de novo: sim. Tudo é CREATE OR REPLACE ou IF NOT EXISTS, e a restrição das ordens é refeita com o mesmo
--   texto.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A resposta e a iniciativa (DEC-093)
-- ---------------------------------------------------------------------------------------------------------------
-- É resposta a mensagem que não é de lote e foi escrita depois de o contato ter escrito para ela: a resposta da IA e a
-- resposta fixa. A iniciativa dela é sempre um lote (a primeira mensagem, a rodada nova, o recado, o agradecimento) ou
-- o lembrete do 23, que só vai a quem nunca escreveu.
CREATE OR REPLACE FUNCTION ml.e_resposta(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT m.lote_id IS NULL AND m.direcao = 'saida'
                     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                   AND e.id < m.id)
                   FROM ml.mensagens m WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.e_resposta(bigint) IS 'A mensagem é resposta a quem escreveu (fora de lote, depois de uma mensagem do contato)? A janela não vale para ela (DEC-093).';

-- A mesma ml.liberar_envio do 002, com uma mudança só: a janela do Jean e o horário do contato não seguram a resposta.
-- Todo o resto continua igual e na mesma ordem: o parar tudo, o número no ar, o bloqueio, a lista, a missão em
-- andamento (pausada ou aguardando, a resposta espera) e o lote liberado.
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
  ELSIF mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu sai a qualquer hora (DEC-093).
  IF NOT ml.e_resposta(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'Workflow 22: parar tudo, número no ar, bloqueio, lista, missão, lote liberado; a janela do Jean e o horário do contato só para a iniciativa dela, nunca para a resposta (travas 1, 2, 7, 12, 13 e 28; DEC-093).';

-- O lembrete do 23 que perdeu a corrida (o contato escreveu enquanto a IA pensava) não entra: a mesma
-- ml.gravar_resposta do 005, com essa conferência a mais. Assim, a resposta fora de lote é sempre resposta.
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
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  IF p_mensagem IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  END IF;
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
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

  -- O estado, de uma lista fixa; a IA nunca marca "saiu" nem "sem resposta" e nunca rebaixa: "quer fechar" e
  -- "precisa do Jean" só o Jean tira, e "proposta recebida" não volta a "respondeu".
  IF p_mensagem IS NOT NULL AND p_estado IN ('respondeu', 'proposta_recebida', 'quer_fechar', 'precisa_do_jean')
     AND p_estado <> k.estado
     AND NOT (k.estado IN ('quer_fechar', 'precisa_do_jean') AND p_estado IN ('respondeu', 'proposta_recebida'))
     AND NOT (k.estado = 'proposta_recebida' AND p_estado = 'respondeu') THEN
    UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
    IF p_estado IN ('quer_fechar', 'precisa_do_jean') THEN v_aviso := p_estado; END IF;
  END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) IS 'Workflow 21: a resposta na fila, os campos (trava 10) e o estado do contato, de uma lista fixa; o lembrete só a quem nunca escreveu; diz quando avisar o Jean (DEC-083, DEC-093).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A fila: uma mensagem por contato em cada rodada (DEC-093)
-- ---------------------------------------------------------------------------------------------------------------
-- Com o "digitando...", cada envio leva de 4 a 20 segundos, e o 22 manda as da rodada ao mesmo tempo. Para a ordem de
-- um contato não trocar, a rodada pega uma mensagem por contato, e nada do contato que tem uma sendo enviada. A coluna
-- enviando_em marca quando a mensagem foi entregue ao 22.
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS enviando_em timestamptz;
COMMENT ON COLUMN ml.mensagens.enviando_em IS 'Quando a mensagem foi entregue ao 22 para sair: por 2 minutos, ela conta como sendo enviada; por 5, segura as outras do mesmo contato (DEC-093).';

-- A mesma ml.fila_para_enviar do 005, com a uma por contato e a enviando_em.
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
  v_contatos bigint[] := '{}';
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
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo)
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           ORDER BY x.tentou_em NULLS FIRST, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem por contato em cada rodada: as do mesmo contato saem uma por minuto, na ordem (DEC-093).
    CONTINUE WHEN m.contato_id = ANY (v_contatos);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    v_contatos := v_contatos || m.contato_id;
    IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.criada_em < now() - interval '24 hours' THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
      RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
        (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
      CONTINUE;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: as mensagens que podem sair agora, já liberadas (ml.liberar_envio) e conferidas (ml.conferir_saida), uma por contato em cada rodada; a retida não sai (DEC-083, DEC-093).';

-- A mensagem que pode ser reavaliada na hora: na fila e não entregue ao 22 nos últimos 2 minutos (a que está sendo
-- enviada não volta para a frente, para não sair duas vezes).
CREATE OR REPLACE FUNCTION ml.pode_reavaliar(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT m.estado = 'na_fila' AND m.direcao = 'saida'
                     AND (m.enviando_em IS NULL OR m.enviando_em < now() - interval '2 minutes')
                   FROM ml.mensagens m WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.pode_reavaliar(bigint) IS 'A mensagem está na fila e não está sendo enviada: pode voltar para a frente da fila (DEC-093, DEC-094).';

-- As respostas que esperavam na fila só pela janela voltam para a frente da fila: o 22 as pega na rodada seguinte, com
-- todas as travas (DEC-093). Vale também para a missão 1, que estava em andamento quando a regra mudou. A resposta que
-- ficou mais de 24 horas na fila não sai: a fila a descarta e o 21 escreve outra, com a conversa atual (DEC-083).
UPDATE ml.mensagens m SET tentou_em = NULL
WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.tentou_em IS NOT NULL AND ml.e_resposta(m.id) AND ml.pode_reavaliar(m.id)
  -- a que o 22 antigo pode estar mandando agora (já entregue, sem a enviando_em) fica como está
  AND (m.tentativas = 0 OR m.tentou_em < now() - interval '2 minutes');

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O "digitando..." (DEC-093)
-- ---------------------------------------------------------------------------------------------------------------
-- Quanto tempo ela fica "digitando..." antes de mandar: 3 segundos mais 1 segundo a cada 20 letras, nunca menos de 4
-- nem mais de 20 segundos. O 22 passa esse tempo à Evolution, que mostra o "digitando..." e só então manda.
CREATE OR REPLACE FUNCTION ml.tempo_digitando(p_texto text)
RETURNS integer
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT LEAST(20000, GREATEST(4000, 3000 + 50 * char_length(COALESCE(p_texto, ''))));
$fn$;
COMMENT ON FUNCTION ml.tempo_digitando(text) IS 'Workflow 22: os milissegundos de "digitando..." antes de mandar, proporcionais ao tamanho: 3 s mais 1 s a cada 20 letras, de 4 a 20 s (DEC-093).';

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O comando 19, "mudar janela" (DEC-094)
-- ---------------------------------------------------------------------------------------------------------------
-- A ordem pelo WhatsApp do Jean espera o "pode" com o código, como as outras que fazem mensagem sair (trava 29).
ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
  CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                     'desligar_parar_tudo','mudar_janela'));

-- Muda a janela de uma missão: início e fim em HH:MM (o início antes do fim) e, se vierem, os dias de 1 a 7. A missão
-- precisa existir e não estar encerrada. As mensagens da missão na fila são reavaliadas na hora: o 22 as pega na rodada
-- seguinte, e o que couber na janela nova sai pela fila normal, com todas as travas.
CREATE OR REPLACE FUNCTION ml.mudar_janela(p_missao bigint, p_janela jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_m ml.missoes;
  n   integer;
BEGIN
  SELECT * INTO v_m FROM ml.missoes WHERE id = p_missao FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('mudar_janela', NULL, false, 'missao_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'missao_invalida');
  END IF;
  IF v_m.estado = 'encerrada' THEN
    PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'missao_encerrada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'missao_encerrada');
  END IF;
  -- Em dois passos: a hora só é lida como hora depois de conferida a forma.
  IF NOT ml.janela_valida(p_janela) OR NOT (p_janela ? 'inicio' AND p_janela ? 'fim') THEN
    PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'janela_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'janela_invalida');
  END IF;
  IF (p_janela->>'inicio')::time >= (p_janela->>'fim')::time THEN
    PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'janela_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'janela_invalida');
  END IF;
  UPDATE ml.missoes SET janela = jsonb_strip_nulls(jsonb_build_object('inicio', p_janela->'inicio', 'fim', p_janela->'fim',
                                                                       'dias', p_janela->'dias'))
  WHERE id = p_missao;
  UPDATE ml.mensagens m SET tentou_em = NULL
  FROM ml.contatos k WHERE m.contato_id = k.id AND k.missao_id = p_missao AND ml.pode_reavaliar(m.id);
  GET DIAGNOSTICS n = ROW_COUNT;
  PERFORM ml.anotar_comando('mudar_janela', p_missao, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', p_missao, 'na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.mudar_janela(bigint, jsonb) IS 'Workflow 19: a janela nova de uma missão (início antes do fim, dias opcionais); a fila dela é reavaliada na hora (DEC-094).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
