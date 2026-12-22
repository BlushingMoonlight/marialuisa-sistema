-- 275_escalada_que_fecha_sozinha.sql — A pergunta que o Jean já respondeu e a que só tem resposta automática não esperam mais por
-- ele (DEC-526, trava 159).
--
-- O que é: (1) o fechada_por ganha "jean_respondeu" e "so_automatica". (2) A ml.so_automatica diz se, até uma mensagem, o contato
--   só mandou resposta automática. (3) A ml.recado_responde diz se um recado do Jean (ou o que ele escreveu à mão pelo
--   WhatsApp dela) responde a uma escalada: só a que não pausa (a pergunta e a retida), do mesmo número e da mesma marca, e só
--   depois da mensagem dela. O gatilho ml.jean_respondeu_o_contato (a do sql/133) fecha a escalada quando o recado sai. (4) A
--   ml.perguntar_ao_jean, a ml.escalar_contato, a ml.registrar_retida e a ml.aviso_de_negocio não abrem escalada nem avisam só com
--   resposta automática. (5) No
--   Merge, as que já esperam fecham pela mesma regra. Nada disso põe mensagem na fila.
-- Quem usa: o 21 (Gravar a resposta, Registrar a retida), o 72 (Decidir), o 20 e o 22 (pelo gatilho).
-- Pode rodar de novo: sim (na segunda vez, o acerto não acha nada para fechar).
-- Apaga dado: não. Muda dado de produção: a marca do lote da reserva recusada (ml.reservas.lote_recusa_id) e o estado das escaladas que a regra fecha, a pausa que elas puseram e a marca de robô
--   do contato que só tem resposta automática.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Os motivos de fechar ----------
ALTER TABLE ml.escaladas DROP CONSTRAINT IF EXISTS escaladas_fechada_por_check;
ALTER TABLE ml.escaladas ADD CONSTRAINT escaladas_fechada_por_check CHECK (fechada_por IN ('missao_encerrada', 'jean_respondeu', 'so_automatica'));
COMMENT ON COLUMN ml.escaladas.fechada_por IS 'Por que a escalada fechou sem o "libera": missao_encerrada (DEC-427), jean_respondeu (por recado ou à mão pelo WhatsApp dela) ou so_automatica (nenhuma pessoa na conversa) (DEC-526).';

-- ---------- 2. Só resposta automática, e nenhuma pessoa ----------
CREATE OR REPLACE FUNCTION ml.so_automatica(p_contato bigint, p_ate bigint DEFAULT NULL)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Toda entrada do contato, até a mensagem, já marcada como automática, com o texto pronto de ausência ou chegada antes de
  -- uma pessoa conseguir escrever (DEC-500, DEC-515). Uma só que não seja, ou nenhuma entrada, e a resposta é não. O áudio e a
  -- foto são de pessoa.
  SELECT COALESCE(bool_and(COALESCE(m.automatica IS NOT NULL OR (m.tipo = 'texto'
           AND (ml.mensagem_automatica(m.id) IS NOT NULL OR ml.automatica_da_abertura(m.id))), false)), false)
  FROM ml.mensagens m
  WHERE m.contato_id = p_contato AND m.direcao = 'entrada' AND (p_ate IS NULL OR m.id <= p_ate);
$fn$;
COMMENT ON FUNCTION ml.so_automatica(bigint, bigint) IS 'Até a mensagem (ou até agora), o contato só mandou resposta automática, e nenhuma pessoa escreveu? (DEC-526, trava 159). Na dúvida, não.';
REVOKE ALL ON FUNCTION ml.so_automatica(bigint, bigint) FROM PUBLIC;

-- A conversa que só tem resposta automática fica como as outras do robô (DEC-370, DEC-424): marcada, sem resposta dela na fila, sem
-- os retornos, e a mensagem não volta à IA (o 05). A pessoa que escrever depois tira a marca (ml.desmarcar_so_robo).
CREATE OR REPLACE FUNCTION ml.anotar_so_automatica(p_contato bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NOT ml.so_automatica(p_contato) THEN RETURN; END IF;
  UPDATE ml.mensagens SET automatica = COALESCE(automatica, ml.resposta_automatica(texto), 'saudacao'),
         estado = CASE WHEN estado = 'sem_resposta_ia' THEN 'recebida' ELSE estado END
  WHERE contato_id = p_contato AND direcao = 'entrada' AND (automatica IS NULL OR estado = 'sem_resposta_ia');
  PERFORM ml.marcar_so_robo(p_contato, false);
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = p_contato AND estado IN ('respondeu', 'precisa_do_jean');
END
$fn$;
COMMENT ON FUNCTION ml.anotar_so_automatica(bigint) IS 'Marca como robô a conversa em que só chegou resposta automática, sem pôr nada na fila (DEC-526, trava 159).';
REVOKE ALL ON FUNCTION ml.anotar_so_automatica(bigint) FROM PUBLIC;

-- ---------- 3. Fechar, e o que responde ----------
-- O "Esse horário não vai dar" da reserva recusada também vai num lote de recado: a marca diz qual é. O que já existe ganha a
-- marca pelo texto fixo dele.
ALTER TABLE ml.reservas ADD COLUMN IF NOT EXISTS lote_recusa_id bigint REFERENCES ml.lotes ON DELETE SET NULL;
COMMENT ON COLUMN ml.reservas.lote_recusa_id IS 'O lote da mensagem que disse à pessoa que o horário recusado pelo Jean não dá (DEC-526); a confirmação está no lote_id.';
UPDATE ml.reservas rs SET lote_recusa_id = (SELECT min(m.lote_id) FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
    WHERE m.contato_id = rs.contato_id AND l.tipo = 'recado' AND m.criada_em >= rs.decidida_em
      AND COALESCE(m.texto_aprovado, m.texto) = 'Esse horário não vai dar, que outro dia e horário ficam bons pra você?')
WHERE rs.estado = 'recusada' AND rs.lote_recusa_id IS NULL;

-- A do sql/118, com a marca.
CREATE OR REPLACE FUNCTION ml.reserva_decidida()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r      ml.reservas;
  v_lote bigint;
  v_txt  text := 'Esse horário não vai dar, que outro dia e horário ficam bons pra você?';
BEGIN
  IF NEW.liberado AND NOT OLD.liberado THEN
    UPDATE ml.reservas SET estado = 'confirmada', decidida_em = now() WHERE lote_id = NEW.id AND estado = 'esperando'
    RETURNING * INTO r;
    IF r.id IS NOT NULL THEN
      UPDATE ml.mensagens SET depois_da_missao = true WHERE lote_id = NEW.id AND estado = 'na_fila';
      -- Só agora, com o ok do Jean, a reunião está marcada no CRM, e o acompanhamento dela acaba (DEC-184).
      PERFORM ml.marcar_reuniao_pela_ficha(r.contato_id);
    END IF;
  END IF;
  IF NEW.recusado AND NOT OLD.recusado THEN
    UPDATE ml.reservas SET estado = 'recusada', decidida_em = now() WHERE lote_id = NEW.id AND estado = 'esperando'
    RETURNING * INTO r;
    IF r.id IS NOT NULL THEN
      INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (r.missao_id, 'recado', true, now()) RETURNING id INTO v_lote;
      -- O contato que ficou fora da missão aberta (ela acabou) recebe do mesmo jeito, menos quem saiu ou foi apagado.
      IF ml.enfileirar_lote(v_lote, v_txt, ARRAY[r.contato_id]) = 0 THEN
        INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
        SELECT k.id, k.numero_hmac, v_lote, 'saida', v_txt, 'texto', 'na_fila' FROM ml.contatos k
        WHERE k.id = r.contato_id AND k.estado <> 'saiu' AND k.apagado_em IS NULL AND k.esquecido_em IS NULL;
      END IF;
      -- A marca (DEC-526): este recado é do horário, e não a resposta do Jean a outra pergunta.
      UPDATE ml.reservas SET lote_recusa_id = v_lote WHERE id = r.id;
      UPDATE ml.mensagens SET depois_da_missao = true WHERE lote_id = v_lote AND estado = 'na_fila';
    END IF;
  END IF;
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.fechar_escaladas(p_ids bigint[], p_por text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_contatos bigint[]; n integer;
BEGIN
  WITH f AS (UPDATE ml.escaladas e SET estado = 'fechada', fechada_em = now(), fechada_por = p_por
             WHERE e.id = ANY (COALESCE(p_ids, '{}')) AND e.estado = 'esperando' RETURNING e.contato_id)
  SELECT array_agg(DISTINCT contato_id), count(*) INTO v_contatos, n FROM f;
  -- A pausa que a escalada pôs sai com a última que esperava (como na DEC-432); a conversa segurada pelo Projeto fica.
  UPDATE ml.contatos k SET pausado_em = NULL, pausa = NULL
  WHERE k.id = ANY (COALESCE(v_contatos, '{}')) AND k.pausado_em IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando');
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.fechar_escaladas(bigint[], text) IS 'Fecha as escaladas que esperavam, com o motivo e a hora, e tira a pausa que elas puseram; nenhuma mensagem sai (DEC-526, trava 159).';
REVOKE ALL ON FUNCTION ml.fechar_escaladas(bigint[], text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.recado_responde(p_recado bigint, p_escalada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.mensagens r JOIN ml.lotes l ON l.id = r.lote_id JOIN ml.contatos kr ON kr.id = r.contato_id
                  -- O segundo balão nasce só na hora de sair (ml.separar_abertura): vale a hora do recado de origem.
                  JOIN ml.mensagens o ON o.id = COALESCE(r.parte_de, r.id),
                  ml.escaladas e JOIN ml.contatos ke ON ke.id = e.contato_id
    WHERE r.id = p_recado AND e.id = p_escalada
      AND r.direcao = 'saida' AND r.estado = 'enviada' AND l.tipo = 'recado' AND l.liberado AND NOT l.recusado
      -- A correção que a Maria escreveu também vai num lote de recado: não é resposta do Jean.
      AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id)
      -- Nem a confirmação e a recusa do horário de uma reunião: o "pode" foi ao horário, e não a outra pergunta.
      AND NOT EXISTS (SELECT 1 FROM ml.reservas rs WHERE rs.lote_id = l.id OR rs.lote_recusa_id = l.id)
      -- Só a que não pausa: a pausa (a LGPD, o desconto, a exceção) sai só com o "libera".
      AND e.saida = 'perguntar' AND e.tipo IN ('pergunta', 'retida')
      AND (ke.id = kr.id OR (ke.numero_hmac = kr.numero_hmac AND ke.marca = kr.marca))
      -- Escrito depois da pergunta: o recado que já estava na fila quando ela chegou não a responde.
      AND o.criada_em >= e.criada_em AND o.id > COALESCE(e.mensagem_id, 0));
$fn$;
COMMENT ON FUNCTION ml.recado_responde(bigint, bigint) IS 'O recado do Jean que saiu (ou o que ele escreveu à mão pelo WhatsApp dela) responde a esta pergunta ou retida? O mesmo número, a mesma marca e escrito depois dela (DEC-526, trava 159).';
REVOKE ALL ON FUNCTION ml.recado_responde(bigint, bigint) FROM PUBLIC;

-- A do sql/133 (o recado tira o "precisa do Jean"), que agora também fecha a pergunta.
CREATE OR REPLACE FUNCTION ml.jean_respondeu_o_contato()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND NEW.contato_id IS NOT NULL AND NEW.lote_id IS NOT NULL
     AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada')
     AND EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = NEW.lote_id AND l.tipo = 'recado' AND l.liberado AND NOT l.recusado
                   AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id)) THEN
    UPDATE ml.contatos SET estado = 'respondeu' WHERE id = NEW.contato_id AND estado = 'precisa_do_jean';
    -- E a pergunta que esperava por ele fecha (DEC-526, trava 159).
    PERFORM ml.fechar_escaladas(ARRAY(SELECT e.id FROM ml.escaladas e WHERE e.estado = 'esperando' AND ml.recado_responde(NEW.id, e.id)), 'jean_respondeu');
  END IF;
  RETURN NULL;
END
$fn$;

-- ---------- 4. A escalada que não nasce ----------
CREATE OR REPLACE FUNCTION ml.perguntar_ao_jean(p_contato bigint, p_mensagem bigint, p_tipo text, p_retido text, p_motivo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_id bigint; v_frase text; v_motivo text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND OR k.marca = 'jean' OR p_tipo NOT IN ('pergunta', 'retida') OR p_mensagem IS NULL
     OR k.estado = 'saiu' OR k.apagado_em IS NOT NULL OR k.esquecido_em IS NOT NULL
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
  -- Só resposta automática até aqui, e nenhuma pessoa (DEC-526, trava 159): não há pergunta de ninguém para o Jean.
  IF ml.so_automatica(k.id, p_mensagem) THEN RETURN NULL; END IF;
  v_motivo := NULLIF(left(btrim(regexp_replace(COALESCE(p_motivo, ''), '[^a-z_ ]', '', 'g')), 200), '');
  -- A Revisora segurou por pedido para sair: a resposta não vai, e a pessoa não espera nada.
  IF p_tipo = 'retida' AND v_motivo ~ '\mopt_out\M' THEN RETURN NULL; END IF;
  UPDATE ml.escaladas SET estado = 'usada', usada_em = now()
  WHERE contato_id = k.id AND estado = 'esperando' AND saida = 'perguntar' AND criada_em < now() - interval '14 days';
  IF EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k.id AND estado = 'esperando' AND saida <> 'perguntar') THEN RETURN NULL; END IF;
  v_frase := ml.frase_da_pessoa(k.id, p_mensagem);
  SELECT id INTO v_id FROM ml.escaladas WHERE contato_id = k.id AND estado = 'esperando' AND saida = 'perguntar' ORDER BY id DESC LIMIT 1;
  IF v_id IS NULL THEN
    INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase, frase_pessoa, texto_retido, motivo_retida)
    VALUES (k.id, p_mensagem, 'perguntar', p_tipo, CASE p_tipo WHEN 'pergunta' THEN 'Uma pergunta que o arquivo oficial não responde.' ELSE 'Uma resposta que não passou na conferência.' END,
            v_frase, CASE WHEN p_tipo = 'retida' THEN ml.frase_limpa(p_retido, 600) END, CASE WHEN p_tipo = 'retida' THEN v_motivo END)
    RETURNING id INTO v_id;
  ELSE
    -- A mesma escalada, com o que vale agora: a frase, o texto e o motivo de agora (a retida sobre a pergunta vira retida).
    UPDATE ml.escaladas SET mensagem_id = p_mensagem, tipo = p_tipo, frase_pessoa = v_frase,
      frase = CASE p_tipo WHEN 'pergunta' THEN 'Uma pergunta que o arquivo oficial não responde.' ELSE 'Uma resposta que não passou na conferência.' END,
      texto_retido = CASE WHEN p_tipo = 'retida' THEN ml.frase_limpa(p_retido, 600) END,
      motivo_retida = CASE WHEN p_tipo = 'retida' THEN v_motivo END
    WHERE id = v_id;
  END IF;
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  VALUES ('maria', 'reter', 'maria', 'jean', k.missao_id, ml.apelido_do_contato(k.id), 'perguntar', p_tipo);
  RETURN jsonb_build_object('evento', CASE p_tipo WHEN 'pergunta' THEN 'pergunta_ao_jean' ELSE 'resposta_retida' END,
    'missao_id', k.missao_id,
    'detalhe', jsonb_build_object('escalada', v_id, 'apelido', COALESCE(ml.apelido_do_contato(k.id), 'um contato'),
      'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca), 'frase', COALESCE(v_frase, ''),
      -- De quem é (trava 76): o primeiro nome da pessoa, ou o nome da empresa, e o final do número.
      'nome', CASE WHEN k.tipo = 'empresa' THEN left(COALESCE(ml.frase_limpa(k.nome, 60), ''), 60)
                   ELSE left(COALESCE(split_part(ml.frase_limpa(k.nome, 60), ' ', 1), ''), 30) END,
      'final', right(regexp_replace(COALESCE(k.numero, ''), '[^0-9]', '', 'g'), 4),
      'retido', COALESCE(ml.frase_limpa(p_retido, 600), ''), 'motivo', COALESCE(v_motivo, ''))::text);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.escalar_contato(p_contato bigint, p_mensagem bigint, p_saida text, p_tipo text, p_frase text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint; v_missao bigint; v_apelido text;
BEGIN
  -- Uma escalada por vez por contato, mesmo com duas respostas ao mesmo tempo: a linha do contato fica presa até o fim.
  PERFORM 1 FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  -- Só resposta automática até aqui, e nenhuma pessoa (DEC-526, trava 159): nada responde ao robô, e nada espera o Jean. O preço,
  -- o desconto, a LGPD, a hostil e o risco de bloqueio escalam sempre, como na DEC-522.
  IF p_tipo IN ('excecao', 'interessado_quente') AND ml.so_automatica(p_contato, p_mensagem) THEN
    PERFORM ml.anotar_so_automatica(p_contato);
    RETURN jsonb_build_object('caminho', 'parar', 'avisar', false, 'motivo', 'so_automatica',
                              'missao_id', (SELECT missao_id FROM ml.contatos WHERE id = p_contato));
  END IF;
  -- A orientação de uma escalada liberada que não chegou a ser usada sai: a escalada nova vale.
  UPDATE ml.escaladas SET estado = 'usada', usada_em = now() WHERE contato_id = p_contato AND estado = 'liberada';
  -- A pergunta ou a retida que espera não segura a escalada que pausa (DEC-259).
  UPDATE ml.escaladas SET estado = 'usada', usada_em = now() WHERE contato_id = p_contato AND estado = 'esperando' AND saida = 'perguntar';
  -- O contato que já espera o Jean não ganha outra escalada: a mesma vale.
  SELECT id INTO v_id FROM ml.escaladas WHERE contato_id = p_contato AND estado = 'esperando' ORDER BY id DESC LIMIT 1;
  IF v_id IS NULL THEN
    INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase)
    VALUES (p_contato, p_mensagem, p_saida, p_tipo, ml.frase_limpa(p_frase, 200)) RETURNING id INTO v_id;
  ELSE
    UPDATE ml.escaladas SET mensagem_id = COALESCE(p_mensagem, mensagem_id) WHERE id = v_id;
  END IF;
  PERFORM ml.pausar_contato(p_contato, CASE WHEN p_saida = 'escalar' THEN 'escalada' ELSE 'supervisora' END);
  SELECT missao_id INTO v_missao FROM ml.contatos WHERE id = p_contato;
  v_apelido := COALESCE(ml.apelido_do_contato(p_contato), 'um contato');
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  VALUES ('supervisora', 'reter', 'supervisora', 'jean', v_missao, ml.apelido_do_contato(p_contato), p_saida, p_tipo);
  RETURN jsonb_build_object('caminho', 'parar', 'avisar', true, 'evento', CASE WHEN p_saida = 'escalar' THEN 'escalada' ELSE 'contato_pausado' END,
    'missao_id', v_missao, 'escalada_id', v_id,
    'detalhe', 'escalada ' || v_id || ' ' || regexp_replace(v_apelido, '[^[:alnum:] ._-]', '', 'g') || ' (' || p_tipo || ')');
END
$fn$;

-- A do sql/272.
CREATE OR REPLACE FUNCTION ml.aviso_de_negocio(p_g jsonb, p_contato bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_precisa text;
BEGIN
  -- Quem voltou com interesse (DEC-523): o aviso de lead diz que voltou, e se o perdido é do Jean e fica como ele deixou.
  IF p_g->>'aviso' = 'lead' AND ml.voltou_agora(p_contato) IS NOT NULL THEN
    RETURN p_g || jsonb_build_object('detalhe', (COALESCE(ml.quem_do_aviso(p_contato, p_mensagem), '{}'::jsonb)
                                                 || jsonb_build_object('voltou', ml.voltou_agora(p_contato)))::text);
  END IF;
  IF p_g IS NULL OR p_g->>'aviso' IS DISTINCT FROM 'precisa_do_jean' OR NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN
    RETURN ml.com_quem_do_aviso(p_g, p_contato, p_mensagem);
  END IF;
  r := ml.perguntar_ao_jean(p_contato, p_mensagem, 'pergunta', NULL, NULL);
  -- O robô que a IA tomou por pessoa (DEC-526, trava 159): sem escalada, sem aviso e sem a resposta.
  IF r IS NULL AND ml.so_automatica(p_contato, p_mensagem) THEN
    PERFORM ml.anotar_so_automatica(p_contato);
    RETURN p_g || jsonb_build_object('aviso', NULL);
  END IF;
  IF r IS NULL THEN RETURN ml.com_quem_do_aviso(p_g, p_contato, p_mensagem); END IF;
  -- A necessidade resumida (DEC-523): o período, o volume, a tarefa, tirados do que a pessoa escreveu.
  v_precisa := ml.necessidade_aberta(p_contato, p_mensagem);
  RETURN p_g || jsonb_build_object('aviso', r->>'evento', 'missao_id', r->'missao_id', 'detalhe',
    CASE WHEN v_precisa IS NULL OR NOT ml.e_contato_de_venda(p_contato) THEN r->>'detalhe'
         ELSE ((r->>'detalhe')::jsonb || jsonb_build_object('precisa', v_precisa))::text END);
END
$fn$;

-- A do sql/266, sem a retida do robô.
CREATE OR REPLACE FUNCTION ml.registrar_retida(p_contato bigint, p_mensagem bigint, p_evento text, p_detalhe text, p_retido text, p_motivo text, p_retido_antes text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_espera text := ''; v_esc bigint; v_antes text; v_prosp boolean; v_frase jsonb; v_pronta text; k ml.contatos; v_simples boolean := false;
BEGIN
  -- Só resposta automática, e nenhuma pessoa (DEC-526, trava 159): nem escalada, nem espera, nem o aviso da retenção (o 21).
  IF p_mensagem IS NOT NULL AND ml.so_automatica(p_contato, p_mensagem) THEN
    PERFORM ml.anotar_so_automatica(p_contato);
    RETURN jsonb_build_object('calar', true, 'espera', '');
  END IF;
  IF p_mensagem IS NOT NULL AND COALESCE(p_motivo, '') !~ '\mopt_out\M' THEN
    v_pronta := ml.resposta_pronta(p_contato, p_mensagem);
    IF v_pronta IS NOT NULL THEN
      SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
      INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
      VALUES ('n8n', 'reter', 'maria', 'contato', k.missao_id, ml.apelido_do_contato(k.id), 'resposta_pronta',
              left(regexp_replace(COALESCE(p_motivo, ''), '[^a-z_ ]', '', 'g'), 100));
      -- Vai no lugar da resposta, pelo mesmo caminho da espera curta (o "Voltar à resposta" do 21); nada espera o Jean.
      RETURN jsonb_build_object('evento', 'resposta_retida', 'espera', v_pronta, 'missao_id', k.missao_id,
        'detalhe', jsonb_build_object('contato', k.id, 'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca),
          'nome', CASE WHEN k.tipo = 'empresa' THEN left(COALESCE(ml.frase_limpa(k.nome, 60), ''), 60)
                       ELSE left(COALESCE(split_part(ml.frase_limpa(k.nome, 60), ' ', 1), ''), 30) END,
          'final', right(regexp_replace(COALESCE(k.numero, ''), '[^0-9]', '', 'g'), 4),
          'frase', COALESCE(ml.frase_da_pessoa(k.id, p_mensagem), ''), 'motivo', COALESCE(p_motivo, ''), 'resposta_pronta', v_pronta)::text);
    END IF;
    v_simples := EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = p_mensagem AND ml.pergunta_simples(m.texto) IS NOT NULL);
  END IF;
  IF p_mensagem IS NOT NULL AND ml.touch_point_ligado('geral.avisos_de_negocio') THEN
    r := ml.perguntar_ao_jean(p_contato, p_mensagem, 'retida', p_retido, p_motivo);
    IF r IS NOT NULL THEN
      v_esc := NULLIF((r->>'detalhe')::jsonb->>'escalada', '')::bigint;
      v_antes := ml.frase_limpa(p_retido_antes, 600);
      IF v_antes IS NOT DISTINCT FROM ml.frase_limpa(p_retido, 600) THEN v_antes := NULL; END IF;
      v_prosp := ml.contato_na_prospeccao(p_contato);
      UPDATE ml.escaladas SET texto_retido_antes = v_antes, retida_em = now(), espera_em = NULL WHERE id = v_esc;
      IF NOT v_prosp AND NOT v_simples THEN v_espera := ml.espera_curta(p_contato); END IF;
      -- A frase do roteiro (DEC-491, trava 143): só na prospecção, na retenção da Revisora depois das reescritas (a
      -- primeira resposta veio junto).
      IF v_prosp AND p_evento = 'revisora_reteve' AND COALESCE(btrim(p_retido_antes), '') <> '' THEN v_frase := ml.frase_do_roteiro_na_retida(p_contato, p_mensagem, v_esc); END IF;
      RETURN jsonb_set(r, '{detalhe}', to_jsonb(((r->>'detalhe')::jsonb
               || jsonb_build_object('espera', v_espera <> '', 'espera_em_2h', v_prosp AND v_frase IS NULL, 'retido_antes', COALESCE(v_antes, ''),
                                     'frase_roteiro', COALESCE(v_frase->>'frase', ''), 'momento', COALESCE(v_frase->>'momento', '')))::text))
             || jsonb_build_object('espera', v_espera);
    END IF;
  END IF;
  RETURN jsonb_build_object('evento', p_evento, 'detalhe', COALESCE(p_detalhe, ''), 'espera', '');
END
$fn$;

-- ---------- 5. As que já esperam ----------
-- Pela mesma regra, sem número escrito aqui. A que pausa só fecha se até agora nenhuma pessoa escreveu (quem escreveu durante a
-- pausa ainda espera o Jean); a que não pausa, se até a mensagem dela só havia resposta automática (a conversa seguiu depois).
DO $do$
DECLARE v_auto bigint[]; v_jean bigint[]; v_contatos bigint[]; c bigint;
BEGIN
  SELECT array_agg(e.id), array_agg(DISTINCT e.contato_id) INTO v_auto, v_contatos FROM ml.escaladas e
  WHERE e.estado = 'esperando' AND e.tipo IN ('excecao', 'interessado_quente', 'pergunta', 'retida') AND e.mensagem_id IS NOT NULL
    AND ml.so_automatica(e.contato_id, CASE WHEN e.saida = 'perguntar' THEN e.mensagem_id END);
  PERFORM ml.fechar_escaladas(v_auto, 'so_automatica');
  FOREACH c IN ARRAY COALESCE(v_contatos, '{}') LOOP PERFORM ml.anotar_so_automatica(c); END LOOP;
  SELECT array_agg(e.id) INTO v_jean FROM ml.escaladas e
  WHERE e.estado = 'esperando' AND EXISTS (SELECT 1 FROM ml.mensagens r WHERE r.numero_hmac = (SELECT k.numero_hmac FROM ml.contatos k WHERE k.id = e.contato_id)
                                             AND r.direcao = 'saida' AND r.estado = 'enviada' AND r.lote_id IS NOT NULL AND ml.recado_responde(r.id, e.id));
  PERFORM ml.fechar_escaladas(v_jean, 'jean_respondeu');
END
$do$;
