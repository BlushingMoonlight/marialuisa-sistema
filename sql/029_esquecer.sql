-- 029_esquecer.sql — "Esquece o fulano".
--
-- O que é: o pedido do Jean de 02/12/2026 (DEC-142). Um comando novo, pelo WhatsApp dele (o 17) e pelo Projeto (o 54):
--   ela mostra o que vai apagar e, com o "pode", encerra a conversa com a pessoa (sem agradecer, a não ser que ele
--   peça), apaga na hora as conversas e os dados dela (em todas as missões com o mesmo número) e, se ele quiser, põe o
--   número na lista dos que ela não responde. O bloqueio de quem pediu para sair, a lista do "não" da prospecção e os
--   números vistos em conversas (as travas) ficam: são só o número embaralhado, e protegem a pessoa.
-- Quem usa: o 17 (ml.pedir_esquecer, ml.confirmar_ultima_ordem, ml.criar_ordem_pendente, ml.descartar_pendentes,
--   ml.ordem_esperando), o 20 (ml.entrar_na_secretaria), o 54 (ml.pedir_esquecer, ml.esquecer_pelo_codigo) e o
--   02 (ml.limpeza_diaria).
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS esquecido_em timestamptz;
COMMENT ON COLUMN ml.contatos.esquecido_em IS 'Quando o Jean mandou esquecer: o contato fica só até o agradecimento sair, e a limpeza o apaga (DEC-142).';

ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
  CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                     'desligar_parar_tudo','mudar_janela','esquecer'));

-- O que vai ser apagado, para o Jean ver antes do "pode": a pessoa, as missões em que ela está e quanto há de cada coisa.
-- Conta tudo o que tem o mesmo número (a mesma pessoa noutras missões).
CREATE OR REPLACE FUNCTION ml.ver_esquecer(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_ids bigint[];
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato AND esquecido_em IS NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'contato_invalido'); END IF;
  IF k.tipo = 'grupo' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'grupo'); END IF;
  v_ids := ARRAY(SELECT x.id FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.esquecido_em IS NULL);
  RETURN jsonb_build_object('ok', true, 'contato_id', k.id, 'nome', k.nome, 'tipo', k.tipo,
    'final', NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4), ''),
    'missoes', (SELECT COALESCE(jsonb_agg(DISTINCT ml.nome_da_missao(x.missao_id)), '[]') FROM ml.contatos x WHERE x.id = ANY (v_ids)),
    -- As dele em qualquer conversa: as do contato, as de fora e as que ele escreveu num grupo.
    'mensagens', (SELECT count(*) FROM ml.mensagens m WHERE m.contato_id = ANY (v_ids) OR (m.contato_id IS NULL AND m.numero_hmac = k.numero_hmac)
                    OR (m.direcao = 'entrada' AND m.numero_hmac = k.numero_hmac)),
    'recados', (SELECT count(*) FROM ml.recados r WHERE r.contato_id = ANY (v_ids)),
    'fichas', (SELECT count(*) FROM ml.fichas_passagem f WHERE f.contato_id = ANY (v_ids)),
    'combinados', (SELECT count(*) FROM ml.campos_extraidos c WHERE c.contato_id = ANY (v_ids)),
    'pareceres', (SELECT count(*) FROM ml.pareceres p WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) e
                    WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$' AND (e->>'contato_id')::bigint = ANY (v_ids))),
    'ja_nao_responde', EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac));
END
$fn$;
COMMENT ON FUNCTION ml.ver_esquecer(bigint) IS 'Workflows 17 e 54: o que o "esquecer" vai apagar, para o Jean ver antes do "pode" (DEC-142). Não apaga nada.';

-- O pedido: confere, mostra o que vai apagar e guarda a ordem, que espera o "pode" com o código, em 15 minutos (trava 29).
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
COMMENT ON FUNCTION ml.pedir_esquecer(jsonb) IS 'Workflows 17 e 54: o pedido de esquecer uma pessoa; mostra o que vai apagar e guarda a ordem com o código (trava 29, DEC-142).';

-- O esquecer em si: só pela ml.esquecer_pelo_codigo, nunca direto.
CREATE OR REPLACE FUNCTION ml.esquecer_contato(p_contato bigint, p_nao_responder boolean, p_agradecer boolean, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v jsonb; v_ids bigint[]; v_missoes bigint[]; v_lids text[]; v_lote bigint; v_final text; v_lista boolean := false;
BEGIN
  v := ml.ver_esquecer(p_contato);
  IF NOT (v->>'ok')::boolean THEN RETURN ml.recusar_comando('esquecer', NULL, v->>'motivo'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  v_ids := ARRAY(SELECT x.id FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.esquecido_em IS NULL ORDER BY x.id);
  v_missoes := ARRAY(SELECT DISTINCT x.missao_id FROM ml.contatos x WHERE x.id = ANY (v_ids));
  v_lids := ARRAY(SELECT x.lid_hmac FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.lid_hmac IS NOT NULL);
  v_final := NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4), '');
  -- O parecer que cita a pessoa sai inteiro (o texto pode ter o nome e o que ela disse); o Jean pode pedir outro.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado porque o Jean pediu para esquecer um contato desta missão (DEC-142).'
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) e
                WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$' AND (e->>'contato_id')::bigint = ANY (v_ids));
  -- As conversas, o combinado, os recados, as fichas e o teto, de todas as missões com o mesmo número; as mensagens de
  -- fora do mesmo número (que já não têm texto) e o que ele escreveu num grupo.
  DELETE FROM ml.mensagens WHERE contato_id = ANY (v_ids) OR (contato_id IS NULL AND numero_hmac = k.numero_hmac)
    OR (direcao = 'entrada' AND numero_hmac = k.numero_hmac);
  DELETE FROM ml.campos_extraidos WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.recados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.fichas_passagem WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.tetos_avisados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.sem_numero_avisados WHERE lid_hmac = ANY (v_lids);
  IF p_agradecer THEN
    -- Fica só o contato (o número, sem o resto), fora das conversas, até o agradecimento sair; a limpeza o apaga.
    DELETE FROM ml.contatos WHERE id = ANY (v_ids) AND id <> k.id;
    UPDATE ml.contatos SET ativo = false, apagado_em = now(), esquecido_em = now(), nome = 'esquecido a pedido do Jean',
      horario_atendimento = NULL, negocio_interesse = NULL WHERE id = k.id;
    INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado, decidido_em)
    VALUES (k.missao_id, ml.novo_codigo_lote(), 'agradecimento', true, now()) RETURNING id INTO v_lote;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
    VALUES (k.id, k.numero_hmac, v_lote, 'saida', p_mensagem, 'texto', 'na_fila');
  ELSE
    DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  END IF;
  -- A missão que ficou sem ninguém (fora a secretária, que não encerra) termina.
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND mi.estado <> 'encerrada'
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.missao_id = mi.id AND x.esquecido_em IS NULL);
  IF p_nao_responder AND v_final IS NOT NULL THEN
    INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (k.numero_hmac, v_final, 'esquecido a pedido')
    ON CONFLICT (numero_hmac) DO NOTHING;
    v_lista := true;
  END IF;
  PERFORM ml.anotar_comando('esquecer', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'apagados', v - 'ok' - 'nome' - 'contato_id' - 'tipo', 'nao_responder', v_lista, 'agradecer', p_agradecer);
END
$fn$;
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer_pelo_codigo.';

-- Só com o código da ordem que o Jean confirmou (pelo WhatsApp, o 17 já confirmou; pelo Projeto, o código que a prévia
-- deu), uma vez só, em 15 minutos (trava 43).
CREATE OR REPLACE FUNCTION ml.esquecer_pelo_codigo(p_codigo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes; r jsonb;
BEGIN
  SELECT * INTO o FROM ml.ordens_pendentes WHERE codigo = COALESCE(p_codigo, '') AND comando = 'esquecer' FOR UPDATE;
  IF NOT FOUND OR o.descartada OR o.campos ? 'feito' THEN RETURN ml.recusar_comando('esquecer', NULL, 'codigo_invalido'); END IF;
  IF o.usada_em IS NULL THEN
    IF o.expira_em < now() THEN RETURN ml.recusar_comando('esquecer', NULL, 'codigo_vencido'); END IF;
    UPDATE ml.ordens_pendentes SET usada_em = now() WHERE id = o.id;
  ELSIF o.usada_em < now() - interval '15 minutes' THEN
    RETURN ml.recusar_comando('esquecer', NULL, 'codigo_vencido');
  END IF;
  r := ml.esquecer_contato((o.campos->>'contato_id')::bigint, COALESCE((o.campos->>'nao_responder')::boolean, false),
                           COALESCE((o.campos->>'agradecer')::boolean, false), o.campos->>'mensagem');
  -- Uma vez só; e a ordem não guarda mais nada da pessoa.
  UPDATE ml.ordens_pendentes SET campos = jsonb_build_object('feito', true) WHERE id = o.id;
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.esquecer_pelo_codigo(text) IS 'Workflow 54: o "esquecer" só com o código da ordem confirmada, uma vez, em 15 minutos (trava 43, DEC-142).';

-- O contato esquecido que esperava o agradecimento: sai quando ele saiu (ou não vai sair), e em até 2 dias de todo jeito.
CREATE OR REPLACE FUNCTION ml.terminar_esquecimentos()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; n integer;
BEGIN
  v_ids := ARRAY(SELECT k.id FROM ml.contatos k WHERE k.esquecido_em IS NOT NULL
                   AND (k.esquecido_em < now() - interval '2 days'
                        OR NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.estado = 'na_fila')));
  DELETE FROM ml.mensagens WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.campos_extraidos WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.recados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.terminar_esquecimentos() IS 'Workflow 02: apaga o contato esquecido que esperava o agradecimento sair (DEC-142).';

-- A ml.confirmar_ultima_ordem do 010, com o código.
CREATE OR REPLACE FUNCTION ml.confirmar_ultima_ordem()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  -- A última ordem, qualquer que seja: se foi descartada (por uma mensagem nova do Jean ou uma ordem nova), não há o que
  -- confirmar.
  -- A ordem de esquecer pedida pelo Projeto só vale com o código, nunca com um "sim" no WhatsApp (DEC-142).
  SELECT * INTO o FROM ml.ordens_pendentes WHERE COALESCE(campos->>'origem', '') <> 'projeto' ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR o.descartada THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
  IF o.usada_em IS NOT NULL THEN
    IF o.usada_em <= now() - interval '30 minutes' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'ja_confirmada',
                              'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  IF o.expira_em < now() THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'motivo', 'vencida');
  END IF;
  -- A mensagem já saiu (ou está para sair) enquanto a ordem esperava (trava 35): não roda de novo.
  IF ml.ordem_repetida(o.comando, o.campos) IS NOT NULL THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'repetida', 'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  UPDATE ml.ordens_pendentes SET usada_em = now() WHERE id = o.id;
  -- O código vai junto: o "esquecer" só apaga com ele (DEC-142).
  RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'campos', o.campos, 'codigo', o.codigo);
END
$fn$;
COMMENT ON FUNCTION ml.confirmar_ultima_ordem() IS 'Workflow 17: o "pode" sem código confirma a última ordem que espera, em 15 minutos; já confirmada ou repetida, não roda de novo, e diz a situação da mensagem (trava 29, trava 35, DEC-097, DEC-099). Devolve também o código (DEC-142).';

-- A ml.criar_ordem_pendente e a ml.descartar_pendentes do 010 e a ml.ordem_esperando do 022, sem a ordem de esquecer
-- pedida pelo Projeto.
CREATE OR REPLACE FUNCTION ml.criar_ordem_pendente(p_comando text, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c text;
BEGIN
  -- A ordem de esquecer pedida pelo Projeto fica (DEC-142): ela só vale com o código.
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL AND NOT descartada AND COALESCE(campos->>'origem', '') <> 'projeto';
  -- A mesma mensagem aos mesmos contatos, nos últimos 30 minutos: não volta a esperar o "pode" (DEC-099, trava 35).
  c := ml.ordem_repetida(p_comando, p_campos);
  IF c IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'repetida', 'situacao', c); END IF;
  LOOP
    c := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))::bit(32)::bigint % 1000000)::text, 6, '0');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE codigo = c);
  END LOOP;
  INSERT INTO ml.ordens_pendentes (comando, campos, codigo, expira_em)
  VALUES (p_comando, COALESCE(p_campos, '{}'), c, now() + interval '15 minutes');
  RETURN jsonb_build_object('ok', true, 'codigo', c);
END
$fn$;
COMMENT ON FUNCTION ml.criar_ordem_pendente(text, jsonb) IS 'Workflow 17: a ordem que espera o "pode", por 15 minutos, uma de cada vez (fora a de esquecer pedida pelo Projeto, DEC-142); a que repete uma mensagem dos últimos 30 minutos é recusada (repetida, com a situação) (trava 29, trava 35, DEC-097, DEC-099).';

CREATE OR REPLACE FUNCTION ml.descartar_pendentes()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL AND NOT descartada AND COALESCE(campos->>'origem', '') <> 'projeto';
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.descartar_pendentes() IS 'Workflow 17: descarta a ordem que esperava o "pode" quando o Jean manda outra mensagem (DEC-097); a de esquecer pedida pelo Projeto fica (DEC-142).';

CREATE OR REPLACE FUNCTION ml.ordem_esperando()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN o.id IS NOT NULL AND o.usada_em IS NULL AND NOT o.descartada AND o.expira_em >= now()
              THEN jsonb_build_object('comando', o.comando, 'campos', o.campos) END
  FROM (SELECT NULL::bigint AS x) z
  LEFT JOIN LATERAL (SELECT * FROM ml.ordens_pendentes WHERE COALESCE(campos->>'origem', '') <> 'projeto' ORDER BY id DESC LIMIT 1) o ON true;
$fn$;
COMMENT ON FUNCTION ml.ordem_esperando() IS 'Workflow 17: a ordem que espera o "pode" agora, para o ajuste do Jean ("sim, mas..."), sem descartá-la (DEC-124); a de esquecer pedida pelo Projeto não conta (DEC-142).';

-- A ml.entrar_na_secretaria do 013, que não reabre o contato esquecido.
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
    UPDATE ml.contatos SET ativo = true, numero = v_num, apagado_em = NULL WHERE id = v_id;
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
COMMENT ON FUNCTION ml.entrar_na_secretaria(text, text, text) IS 'Workflow 20: abre ou reabre o contato de quem escreveu na secretária, com a origem e a base legal (trava 18, DEC-110); o contato esquecido não reabre (DEC-142).';

-- A ml.limpeza_diaria do 025, que termina o "esquecer" que esperava o agradecimento.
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
COMMENT ON FUNCTION ml.limpeza_diaria() IS 'Workflow 02: os 6 meses (o texto, os campos, o parecer, o número, a pessoa física, os recados), as ordens pendentes de um dia, as buscas de 7 dias e o contato da secretária inativo depois de 7 dias, as fichas de passagem de 6 meses e os pedaços de ordem de um dia (DEC-109, DEC-110, DEC-122, DEC-137). Termina o "esquecer" que esperava o agradecimento (DEC-142).';

REVOKE ALL ON FUNCTION ml.ver_esquecer(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.pedir_esquecer(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.esquecer_pelo_codigo(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.terminar_esquecimentos() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.confirmar_ultima_ordem() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.limpeza_diaria() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.criar_ordem_pendente(text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.descartar_pendentes() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.ordem_esperando() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.entrar_na_secretaria(text, text, text) FROM PUBLIC;
