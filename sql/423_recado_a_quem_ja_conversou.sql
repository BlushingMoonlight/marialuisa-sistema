-- 423_recado_a_quem_ja_conversou.sql — O recado do Jean a quem já conversou com ela numa missão que acabou (DEC-685, travado; travas 110 e 170).
-- Quem usa: o 10 (na hora ou marcado), o 22 (o marcado que chegou na hora) e o 20 (a resposta da pessoa).
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato ao rodar e nada liga.
-- O que é: até aqui, o recado a quem estava só numa missão encerrada era recusado. Agora ele sai, um contato por vez e só pelo contato_id, a quem já
-- escreveu a ela. A missão não reabre, o contato não volta a ficar ativo e os retornos não voltam. A resposta segue na conversa antiga, com a marca
-- dela, pelo caminho de quem volta depois da missão (DEC-178).
-- Funções recriadas a partir da última versão: contato_do_recado (331), criar_missao_pelo_comando (291), criar_missao_ou_agendar (349),
-- agendado_cai (314), agendado_segura (354) e receber_depois_da_missao (406).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.recados_agendados ADD COLUMN IF NOT EXISTS depois_da_missao boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.recados_agendados.depois_da_missao IS 'Marcado já com a missão da pessoa encerrada (DEC-685): o fim da missão não derruba este recado; o dos outros derruba.';

-- ---------- 1. Quem pode receber ----------
CREATE OR REPLACE FUNCTION ml.recusa_do_recado_depois(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR k.numero IS NULL OR ml.pediu_silencio(k.numero_hmac) THEN 'contato_nao_pode'
    WHEN mi.estado <> 'encerrada' OR mi.papel = 'secretaria' OR k.tipo = 'grupo' THEN 'contato_noutra_conversa'
    -- A conversa segurada e o que espera o Jean valem para o número, em qualquer missão.
    WHEN EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.segurada_em IS NOT NULL) THEN 'conversa_segurada'
    WHEN EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND (x.pausado_em IS NOT NULL
                   OR EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = x.id AND e.estado = 'esperando'))) THEN 'contato_pausado'
    -- Só quem já escreveu a ela nesta conversa; a resposta automática não conta.
    WHEN NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.automatica IS NULL
                       AND ml.resposta_automatica(e.texto) IS NULL) THEN 'nunca_conversou'
    -- A resposta tem de cair nesta mesma conversa: com outra ativa, ou outra mais nova do mesmo número, não vai por aqui.
    WHEN EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      OR ml.contato_depois_da_missao(k.numero_hmac) IS DISTINCT FROM k.id THEN 'contato_noutra_conversa' END
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.recusa_do_recado_depois(bigint) IS 'Por que o recado do Jean não pode ir a este contato de missão encerrada; vazio, pode (DEC-685).';
REVOKE ALL ON FUNCTION ml.recusa_do_recado_depois(bigint) FROM PUBLIC;

-- ---------- 2. O recado na hora ----------
CREATE OR REPLACE FUNCTION ml.contato_do_recado(p_contatos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c jsonb; k ml.contatos; k2 ml.contatos; v_nome text; v_ops jsonb; v_mot text;
BEGIN
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' OR jsonb_array_length(p_contatos) <> 1 THEN RETURN NULL; END IF;
  c := p_contatos->0;
  IF jsonb_typeof(c) IS DISTINCT FROM 'object' OR COALESCE(btrim(c->>'numero'), '') <> '' THEN RETURN NULL; END IF;
  IF COALESCE(c->>'contato_id', '') ~ '^[0-9]{1,18}$' THEN
    SELECT * INTO k FROM ml.contatos WHERE id = (c->>'contato_id')::bigint;
    IF NOT FOUND THEN RETURN ml.recusar_comando('criar_missao', NULL, 'contato_nao_existe'); END IF;
  ELSIF length(btrim(COALESCE(c->>'nome', ''))) >= 3 THEN
    v_nome := ml.simplificar(btrim(c->>'nome'));
    -- O nome igual primeiro; senão, o que contém o nome. Só as pessoas com um contato que ainda vale.
    WITH p AS (
      SELECT p.id, p.nome, (ml.simplificar(p.nome) = v_nome) AS igual FROM ml.pessoas p
      WHERE ml.simplificar(p.nome) LIKE '%' || replace(replace(v_nome, '%', ''), '_', '') || '%'
        AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id AND x.esquecido_em IS NULL AND x.apagado_em IS NULL)
    ), q AS (SELECT * FROM p WHERE igual OR NOT EXISTS (SELECT 1 FROM p WHERE igual))
    SELECT jsonb_agg(jsonb_build_object('contato_id', (SELECT x.id FROM ml.contatos x WHERE x.pessoa_id = q.id
                       AND x.esquecido_em IS NULL AND x.apagado_em IS NULL ORDER BY x.ativo DESC, x.id DESC LIMIT 1),
                     'nome', left(q.nome, 80),
                     'marca', (SELECT x.marca FROM ml.contatos x WHERE x.pessoa_id = q.id AND x.esquecido_em IS NULL
                               AND x.apagado_em IS NULL ORDER BY x.ativo DESC, x.id DESC LIMIT 1)) ORDER BY q.id)
    INTO v_ops FROM q;
    IF v_ops IS NULL THEN RETURN ml.recusar_comando('criar_missao', NULL, 'contato_nao_existe'); END IF;
    -- Só o nome igual escolhe sozinho; o que só contém o nome volta como opções, mesmo quando é uma pessoa só, para o
    -- recado nunca ir a quem o Jean não escolheu.
    IF jsonb_array_length(v_ops) > 1 OR NOT EXISTS (SELECT 1 FROM ml.pessoas p0 WHERE p0.id IN
         (SELECT x.pessoa_id FROM ml.contatos x WHERE x.id = (v_ops->0->>'contato_id')::bigint) AND ml.simplificar(p0.nome) = v_nome) THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'nome_ambiguo')
             || jsonb_build_object('opcoes', (SELECT jsonb_agg(o) FROM (SELECT o FROM jsonb_array_elements(v_ops) o LIMIT 5) z));
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = (v_ops->0->>'contato_id')::bigint;
  ELSE
    RETURN NULL;
  END IF;
  IF k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
     OR ml.pediu_silencio(k.numero_hmac) THEN
    RETURN ml.recusar_comando('criar_missao', k.missao_id, 'contato_nao_pode');
  END IF;
  -- O contato que já não está ativo: o recado vai à conversa ativa do mesmo número, se houver; senão, só à secretária
  -- aberta, que o comando reabre (DEC-114). Só na mesma marca: o recado não muda de papel (trava 82). O resto (a missão encerrada) é recusado.
  IF NOT k.ativo THEN
    SELECT x.* INTO k2 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo
      AND x.marca IS NOT DISTINCT FROM k.marca ORDER BY x.id DESC LIMIT 1;
    IF FOUND THEN
      k := k2;
    -- A missão que acabou (DEC-685): só pelo contato_id, a quem já escreveu a ela.
    ELSIF COALESCE(c->>'contato_id', '') <> '' AND EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.estado = 'encerrada' AND mi.papel <> 'secretaria') THEN
      v_mot := ml.recusa_do_recado_depois(k.id);
      IF v_mot IS NOT NULL THEN RETURN ml.recusar_comando('criar_missao', k.missao_id, v_mot); END IF;
      RETURN jsonb_build_object('ok', true, 'missao_id', k.missao_id, 'contato_id', k.id, 'depois_da_missao', true,
        'nome', left(COALESCE(ml.nome_no_crm(k.pessoa_id), k.nome, ''), 80));
    ELSIF NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND mi.estado <> 'encerrada') THEN
      RETURN ml.recusar_comando('criar_missao', k.missao_id, 'contato_noutra_conversa');
    END IF;
  END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', k.missao_id, 'contato_id', k.id,
    'nome', left(COALESCE(ml.nome_no_crm(k.pessoa_id), k.nome, ''), 80));
END
$fn$;

CREATE OR REPLACE FUNCTION ml.recado_depois_da_missao(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_id bigint; v_mis bigint; v_lote bigint; n integer; v_rep text; v_fora jsonb;
BEGIN
  -- Vazio quando não é este o caso: o "criar missão" segue o caminho de sempre.
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' OR p_briefing ? 'origem' OR p_briefing->>'tipo_lote' IS DISTINCT FROM 'recado'
     OR COALESCE(btrim(p_mensagem), '') = '' OR length(p_mensagem) > 4000
     OR jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' OR jsonb_array_length(p_contatos) <> 1
     OR COALESCE(p_contatos->0->>'contato_id', '') !~ '^[0-9]{1,18}$' OR COALESCE(btrim(p_contatos->0->>'numero'), '') <> '' THEN RETURN NULL; END IF;
  v_id := (p_contatos->0->>'contato_id')::bigint;
  -- Uma ordem de cada vez para a mesma pessoa.
  PERFORM 1 FROM ml.contatos WHERE id = v_id FOR UPDATE;
  IF ml.recusa_do_recado_depois(v_id) IS NOT NULL THEN RETURN NULL; END IF;
  r := ml.contato_do_recado(p_contatos);
  IF (r->>'depois_da_missao')::boolean IS NOT TRUE THEN RETURN NULL; END IF;
  v_mis := (r->>'missao_id')::bigint;
  v_rep := ml.mensagem_repetida(p_contatos, p_mensagem);                                          -- trava 35
  IF v_rep IS NOT NULL THEN RETURN ml.recusar_comando('criar_missao', v_mis, CASE v_rep WHEN 'enviada' THEN 'mensagem_repetida' ELSE 'mensagem_ja_na_fila' END); END IF;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (v_mis, 'recado', true, now()) RETURNING id INTO v_lote;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, depois_da_missao)
  SELECT k.id, k.numero_hmac, v_lote, 'saida', p_mensagem, 'texto', 'na_fila', true FROM ml.contatos k WHERE k.id = v_id;
  GET DIAGNOSTICS n = ROW_COUNT;
  PERFORM ml.anotar_comando('criar_missao', v_mis, true, NULL);
  v_fora := ml.descartadas_do_lote(v_lote, p_contatos);
  IF jsonb_array_length(v_fora) > 0 THEN
    UPDATE ml.comandos SET feito = false, motivo = 'contato_recusado', recusas = v_fora WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'missao_id', v_mis, 'na_fila', 0, 'recusas', v_fora, 'explicacao', v_fora->0->>'explicacao');
  END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', v_mis, 'lote_id', v_lote, 'aprovar_antes', false, 'na_fila', n, 'depois_da_missao', true,
    'para', jsonb_build_object('contato_id', v_id, 'nome', r->>'nome'));
END
$fn$;
COMMENT ON FUNCTION ml.recado_depois_da_missao(jsonb, jsonb, text) IS 'O recado do Jean a quem já conversou com ela numa missão encerrada, sem reabrir nada (DEC-685); vazio, não é este o caso.';
REVOKE ALL ON FUNCTION ml.recado_depois_da_missao(jsonb, jsonb, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.criar_missao_pelo_comando(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_msg text := p_mensagem; v_br jsonb; v_ordem text := p_briefing->>'ordem_em'; v_b text; v_marca text; v_aj jsonb; v_id text; v_antes bigint;
        v_alvos bigint[]; v_perguntou boolean; v_escreveu boolean;
BEGIN
  -- A hora da ordem (DEC-544) vai só ao recado, no fim: o briefing segue sem ela.
  p_briefing := p_briefing - 'ordem_em'; v_br := p_briefing;
  v_b := p_briefing->'roteiro'->>'abertura_b';
  IF ml.se_apresenta_como_ia(p_mensagem) OR ml.se_apresenta_como_ia(v_b) OR ml.declara_ser_ia(p_mensagem) OR ml.declara_ser_ia(v_b) THEN
    -- A marca: a do negócio, a que o texto cita, a do contato ou a da missão de origem.
    v_marca := CASE
      WHEN lower(btrim(p_briefing->>'negocio')) IN ('rxsync', 'avx') THEN lower(btrim(p_briefing->>'negocio'))
      WHEN concat_ws(' ', p_mensagem, v_b) ~* '\mrxsync\M' THEN 'rxsync'
      WHEN concat_ws(' ', p_mensagem, v_b) ~* '\mavx\M' THEN 'avx' END;
    -- Quem recebe, pelo número no banco, pelo número de telefone ou, no recado pelo nome, por todos com esse nome (na dúvida,
    -- basta um ter perguntado).
    IF jsonb_typeof(p_contatos) = 'array' THEN
      v_alvos := ARRAY(SELECT DISTINCT k.id FROM jsonb_array_elements(p_contatos) c JOIN ml.contatos k ON
          k.id = CASE WHEN c->>'contato_id' ~ '^[0-9]{1,18}$' THEN (c->>'contato_id')::bigint END
          OR k.numero_hmac = NULLIF(c->>'numero_hmac', '')
          OR (COALESCE(c->>'contato_id', '') = '' AND COALESCE(c->>'numero_hmac', '') = '' AND length(btrim(COALESCE(c->>'nome', ''))) >= 2
              AND ' ' || ml.simplificar(k.nome) || ' ' LIKE '% ' || replace(replace(ml.simplificar(btrim(c->>'nome')), '%', ''), '_', '') || ' %')
        WHERE jsonb_typeof(c) = 'object');
      v_id := p_contatos->0->>'contato_id';
      IF v_marca IS NULL AND v_id ~ '^[0-9]{1,18}$' THEN v_marca := ml.marca_do_contato(v_id::bigint); END IF;
    END IF;
    IF v_marca IS NULL AND p_briefing->>'origem' ~ '^[0-9]{1,18}$' THEN
      SELECT mi.marca INTO v_marca FROM ml.missoes mi WHERE mi.id = (p_briefing->>'origem')::bigint;
    END IF;
    v_perguntou := EXISTS (SELECT 1 FROM unnest(COALESCE(v_alvos, '{}')) a WHERE ml.perguntou_se_e_ia(a));
    IF v_marca IN ('rxsync', 'avx') AND NOT v_perguntou THEN
      v_escreveu := EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = ANY (COALESCE(v_alvos, '{}')) AND m.direcao = 'entrada');
      v_msg := ml.consertar_apresentacao(p_mensagem, v_marca);
      IF ml.se_apresenta_como_ia(v_b) THEN
        v_b := ml.consertar_apresentacao(v_b, v_marca);
        v_br := jsonb_set(p_briefing, '{roteiro,abertura_b}', to_jsonb(v_b));
      END IF;
      IF EXISTS (SELECT 1 FROM unnest(ARRAY[v_msg, v_b]) t
                 WHERE CASE WHEN ml.declara_ser_ia(t) THEN NOT v_escreveu ELSE ml.se_apresenta_como_ia(t) END) THEN
        RETURN ml.recusar_comando('criar_missao', NULL, 'apresenta_como_ia')
          || jsonb_build_object('explicacao', 'a mensagem apresenta a Maria como assistente virtual sem ninguém ter perguntado; escreva "Aqui é a Maria, da ' || CASE v_marca WHEN 'avx' THEN 'AVX' ELSE 'RXSync' END || '" e fale do produto noutra frase');
      END IF;
      IF v_msg IS DISTINCT FROM p_mensagem OR v_br IS DISTINCT FROM p_briefing THEN
        v_aj := jsonb_build_array(jsonb_build_object('motivo', 'apresentacao_ajustada',
                  'explicacao', 'tirei o "assistente virtual" da apresentação da Maria, e o resto da mensagem ficou como veio'));
      END IF;
    END IF;
  END IF;
  v_antes := (SELECT max(id) FROM ml.comandos);
  r := COALESCE(ml.recado_depois_da_missao(v_br, p_contatos, v_msg), ml.comando_criar_missao(v_br, p_contatos, v_msg));
  IF (r->>'ok')::boolean IS TRUE AND r->>'lote_id' IS NOT NULL AND v_ordem ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]{8,15}[+-][0-9:]{2,5}$' THEN
    -- O "pode" vale 15 minutos: uma hora de fora disso não conta.
    UPDATE ml.lotes SET visto_ate = v_ordem::timestamptz
    WHERE id = (r->>'lote_id')::bigint AND tipo = 'recado' AND v_ordem::timestamptz BETWEEN now() - interval '1 hour' AND now();
  END IF;
  IF v_aj IS NOT NULL AND (r->>'ok')::boolean IS TRUE THEN
    -- No comando feito, para a "Ler estado" e o 17 dizerem (a transação só vê o dela).
    UPDATE ml.comandos c SET recusas = COALESCE(c.recusas, '[]'::jsonb) || v_aj
    WHERE c.id = (SELECT max(x.id) FROM ml.comandos x WHERE x.comando = 'criar_missao' AND x.feito AND x.id > COALESCE(v_antes, 0) AND x.quando = now());
    r := r || jsonb_build_object('ajustes', v_aj, 'mensagem_que_sai', v_msg);
  END IF;
  RETURN r;
END
$fn$;

-- ---------- 3. O recado marcado ----------
CREATE OR REPLACE FUNCTION ml.criar_missao_ou_agendar(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; k ml.contatos; a ml.recados_agendados; v_quando timestamptz; v_txt text; v_mot text; v_marca text; v_seg text; v_id bigint; v_mis bigint; cs jsonb;
BEGIN
  -- Quem apagou a conta no teste (DEC-610): o aviso antes, uma vez.
  r := ml.avisar_da_conta_apagada(COALESCE(p_briefing, '{}'::jsonb), p_contatos);
  IF r IS NOT NULL THEN RETURN r; END IF;
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' OR NOT (p_briefing ?| ARRAY['quando', 'so_se_nao_responder', 'cancelar_agendado']) THEN
    RETURN ml.criar_missao_pelo_comando(p_briefing, p_contatos, p_mensagem);
  END IF;
  -- Daqui em diante nada sai agora: o pedido com hora que tem algo errado é recusado, nunca vira um recado na hora.
  IF COALESCE(p_briefing->>'tipo_lote', '') <> 'recado' THEN
    RETURN ml.recusar_agendado(NULL, 'agenda_so_recado', 'só o recado pode ter dia e hora marcados');
  END IF;
  IF p_briefing ? 'cancelar_agendado' THEN
    SELECT * INTO a FROM ml.recados_agendados x WHERE x.id = CASE WHEN p_briefing->>'cancelar_agendado' ~ '^[0-9]{1,18}$' THEN (p_briefing->>'cancelar_agendado')::bigint END FOR UPDATE;
    IF NOT FOUND THEN RETURN ml.recusar_agendado(NULL, 'agendado_nao_existe', 'não achei esse recado marcado; veja o número nos recados_agendados da "Ler estado"'); END IF;
    SELECT missao_id INTO v_mis FROM ml.contatos WHERE id = a.contato_id;
    IF a.estado = 'na_fila' AND ml.tirar_agendado_da_fila(a.lote_id, 'agendado_cancelado') THEN a.estado := 'esperando'; END IF;
    IF a.estado <> 'esperando' THEN
      RETURN ml.recusar_agendado(v_mis, 'agendado_ja_acabou', CASE a.estado WHEN 'cancelado' THEN 'esse recado já estava cancelado' WHEN 'nao_saiu' THEN 'esse recado já não ia sair' ELSE 'esse recado já saiu ou está saindo agora' END);
    END IF;
    UPDATE ml.recados_agendados SET estado = 'cancelado', acabou_em = now(), texto = NULL WHERE id = a.id;
    PERFORM ml.anotar_comando('criar_missao', v_mis, true, 'agendado_cancelado');
    RETURN jsonb_build_object('ok', true, 'cancelado', a.id, 'na_fila', 0);
  END IF;
  IF p_briefing ? 'so_se_nao_responder' AND jsonb_typeof(p_briefing->'so_se_nao_responder') <> 'boolean' THEN
    RETURN ml.recusar_agendado(NULL, 'opcao_invalida', 'o so_se_nao_responder é true ou false');
  END IF;
  -- A hora de Brasília.
  IF COALESCE(p_briefing->>'quando', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[ T]([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RETURN ml.recusar_agendado(NULL, 'hora_invalida', 'o quando é o dia e a hora de Brasília, como 2027-01-05 09:00');
  END IF;
  BEGIN v_quando := replace(p_briefing->>'quando', 'T', ' ')::timestamp AT TIME ZONE 'America/Sao_Paulo';
  EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RETURN ml.recusar_agendado(NULL, 'hora_invalida', 'esse dia não existe'); END;
  IF v_quando <= now() THEN RETURN ml.recusar_agendado(NULL, 'hora_passada', 'essa hora já passou; agora são ' || ml.hora_falada(now()) || ', em Brasília'); END IF;
  IF v_quando > now() + interval '90 days' THEN RETURN ml.recusar_agendado(NULL, 'longe_demais', 'o recado pode ser marcado para até 90 dias'); END IF;
  IF COALESCE(btrim(p_mensagem), '') = '' THEN RETURN ml.recusar_agendado(NULL, 'sem_mensagem', 'faltou o texto do recado'); END IF;
  IF length(p_mensagem) > 4000 THEN RETURN ml.recusar_agendado(NULL, 'mensagem_longa', 'o texto passa de 4000 letras'); END IF;
  -- Um contato só, que já está no banco: o número novo precisa entrar pelo recado na hora.
  r := ml.contato_do_recado(p_contatos);
  IF r IS NULL THEN RETURN ml.recusar_agendado(NULL, 'agendado_um_conhecido', 'o recado marcado vai a uma pessoa de cada vez, que já esteja no banco (o contato_id ou o nome do CRM)'); END IF;
  IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = (r->>'contato_id')::bigint; v_mis := k.missao_id;
  IF (r->>'depois_da_missao')::boolean IS NOT TRUE AND EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = v_mis AND mi.estado = 'encerrada') THEN RETURN ml.recusar_agendado(v_mis, 'missao_encerrada', 'a missão desse contato já acabou'); END IF;
  -- O texto que sai é este, limpo já aqui como na hora do envio; e o que não poderia sair é dito agora.
  SELECT string_agg(ml.limpar_sinais(l), E'\n' ORDER BY o) INTO v_txt FROM regexp_split_to_table(btrim(p_mensagem), E'\\n') WITH ORDINALITY z(l, o) WHERE btrim(l) <> '';
  IF COALESCE(btrim(v_txt), '') = '' THEN RETURN ml.recusar_agendado(v_mis, 'sem_mensagem', 'faltou o texto do recado'); END IF;
  v_marca := ml.marca_do_contato(k.id);
  IF v_marca IN ('rxsync', 'avx') AND (ml.se_apresenta_como_ia(v_txt) OR ml.declara_ser_ia(v_txt)) AND NOT ml.perguntou_se_e_ia(k.id) THEN
    RETURN ml.recusar_agendado(v_mis, 'apresenta_como_ia', 'a mensagem apresenta a Maria como assistente virtual sem ninguém ter perguntado');
  END IF;
  cs := ml.conferir_saida(v_txt, v_mis, ARRAY['', '']);
  IF COALESCE(cs->'motivos', '[]'::jsonb) ?| ARRAY['se_diz_humana', 'emoji'] THEN
    RETURN ml.recusar_agendado(v_mis, 'texto_nao_sai', CASE WHEN cs->'motivos' ? 'emoji' THEN 'o texto tem emoji' ELSE 'o texto diz que ela é uma pessoa' END);
  END IF;
  v_mot := ml.texto_do_agendado(v_txt, v_quando, now());
  IF v_mot IS NOT NULL THEN
    RETURN ml.recusar_agendado(v_mis, v_mot, 'o texto é lido em ' || ml.hora_falada(v_quando) || CASE v_mot
      WHEN 'saudacao_da_hora' THEN ', e a saudação é de outra hora do dia'
      WHEN 'dia_sem_data' THEN ', e tem um dia sem a data (hoje, amanhã, sexta, semana que vem); escreva com a data, como "amanhã, dia ' || to_char(v_quando AT TIME ZONE 'America/Sao_Paulo' + interval '1 day', 'DD/MM') || '"'
      WHEN 'data_nao_bate' THEN ', e o dia e a data escritos não batem com esse dia'
      ELSE ', e tem uma data que já terá passado' END);
  END IF;
  v_seg := ml.agendado_segura(k.id, v_quando);
  IF v_seg = 'dia_sem_iniciativa' THEN RETURN ml.recusar_agendado(v_mis, v_seg, 'nesse dia ela não toma a iniciativa (24, 25 e 31/12 e 1º/01)'); END IF;
  IF v_seg = 'fora_do_horario' THEN RETURN ml.recusar_agendado(v_mis, v_seg, 'é fora do horário desse contato ou da missão dele; escolha outra hora'); END IF;
  -- Um por pessoa: o segundo não toma o lugar do primeiro sozinho.
  PERFORM pg_advisory_xact_lock(hashtext('recados_agendados'));
  SELECT x.* INTO a FROM ml.recados_agendados x JOIN ml.contatos o ON o.id = x.contato_id
  WHERE x.estado IN ('esperando', 'na_fila') AND (o.id = k.id OR o.numero_hmac = k.numero_hmac OR o.pessoa_id = k.pessoa_id) LIMIT 1;
  IF FOUND THEN
    RETURN ml.recusar_agendado(v_mis, 'ja_tem_agendado', 'essa pessoa já tem o recado marcado ' || a.id || ', para ' || ml.hora_falada(a.quando) || '; cancele esse antes de marcar outro') || jsonb_build_object('agendado_id', a.id);
  END IF;
  INSERT INTO ml.recados_agendados (contato_id, texto, quando, so_sem_resposta, depois_da_missao)
  VALUES (k.id, v_txt, v_quando, COALESCE((p_briefing->>'so_se_nao_responder')::boolean, false), COALESCE((r->>'depois_da_missao')::boolean, false)) RETURNING id INTO v_id;
  PERFORM ml.anotar_comando('criar_missao', v_mis, true, 'agendado');
  RETURN jsonb_strip_nulls(jsonb_build_object('ok', true, 'agendado_id', v_id, 'missao_id', v_mis, 'na_fila', 0, 'quando', ml.hora_falada(v_quando),
    'so_se_nao_responder', COALESCE((p_briefing->>'so_se_nao_responder')::boolean, false), 'para', jsonb_build_object('contato_id', k.id, 'nome', r->>'nome'),
    'mensagem_que_sai', v_txt, 'hoje_seguraria', v_seg));
END
$fn$;

CREATE OR REPLACE FUNCTION ml.agendado_cai(p_agendado bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.estado = 'saiu' OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) THEN 'pediu_para_sair'
    WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'nao_responder'
    WHEN mi.estado = 'encerrada' AND NOT a.depois_da_missao THEN 'missao_encerrada'
    -- A automática da empresa não é a pessoa escrevendo. Até 2 minutos antes, o Jean podia não ter visto (DEC-544).
    WHEN a.so_sem_resposta AND EXISTS (SELECT 1 FROM ml.mensagens e LEFT JOIN ml.contatos o ON o.id = e.contato_id
           WHERE e.direcao = 'entrada' AND e.criada_em > a.criado_em - interval '2 minutes' AND e.automatica IS NULL AND ml.resposta_automatica(e.texto) IS NULL
             AND (e.contato_id = k.id OR e.numero_hmac = k.numero_hmac OR o.numero_hmac = k.numero_hmac OR o.pessoa_id = k.pessoa_id)) THEN 'escreveu_antes'
    WHEN EXISTS (SELECT 1 FROM ml.mensagens s JOIN ml.contatos o ON o.id = s.contato_id
           WHERE s.direcao = 'saida' AND s.parte_de IS NULL AND s.lote_id IS NOT NULL AND s.lote_id IS DISTINCT FROM a.lote_id AND s.criada_em > a.criado_em
             AND s.motivo IS DISTINCT FROM 'agendado_voltou'
             AND (o.id = k.id OR o.numero_hmac = k.numero_hmac OR o.pessoa_id = k.pessoa_id) AND ml.situacao_do_recado(s.id) IN ('saiu', 'saindo')) THEN 'jean_mandou' END
  FROM ml.recados_agendados a JOIN ml.contatos k ON k.id = a.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id WHERE a.id = p_agendado;
$fn$;

CREATE OR REPLACE FUNCTION ml.agendado_segura(p_contato bigint, p_quando timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN ml.dia_sem_iniciativa((p_quando AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'dia_sem_iniciativa'
    WHEN NOT ml.dentro_da_janela(COALESCE(mi.janela, ml.janela_padrao()), p_quando) OR NOT ml.dentro_da_janela(k.horario_atendimento, p_quando) THEN 'fora_do_horario'
    WHEN g.parado THEN 'parar_tudo'
    WHEN NOT g.numero_no_ar THEN 'numero_fora'
    WHEN k.segurada_em IS NOT NULL THEN 'conversa_segurada'
    WHEN k.pausado_em IS NOT NULL THEN 'contato_pausado'
    -- A encerrada não segura: quem a derruba, ou não, é a ml.agendado_cai (DEC-685).
    WHEN mi.estado NOT IN ('em_andamento', 'parecer_pronto', 'encerrada') THEN 'missao_pausada' END
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id CROSS JOIN ml.estado_geral g WHERE k.id = p_contato AND g.id;
$fn$;

-- ---------- 4. A resposta ----------
CREATE OR REPLACE FUNCTION ml.recado_espera_resposta(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A última fala dela foi um recado do Jean, depois da missão, com uma pergunta.
  SELECT COALESCE((SELECT l.tipo = 'recado' AND s.depois_da_missao
                     AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.lote_id = s.lote_id AND p.contato_id = p_contato AND p.texto LIKE '%?%')
                   FROM ml.mensagens s LEFT JOIN ml.lotes l ON l.id = s.lote_id
                   WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada' ORDER BY s.id DESC LIMIT 1), false);
$fn$;
COMMENT ON FUNCTION ml.recado_espera_resposta(bigint) IS 'O recado do Jean a quem já saiu da missão terminou com uma pergunta ainda sem resposta (DEC-685).';
REVOKE ALL ON FUNCTION ml.recado_espera_resposta(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.receber_depois_da_missao(p_contato bigint, p_pessoa text, p_texto text, p_tipo text,
                                                       p_citados text[], p_c jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k      ml.contatos;
  mi     ml.missoes;
  v_msg  bigint;
  v_fila bigint;
  v_fixa text;
  v_ja   boolean;
  v_pend boolean;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- O teto de respostas (DEC-115) vale aqui também.
  IF ml.passou_do_teto(k.id) THEN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, depois_da_missao)
    VALUES (k.id, p_pessoa, 'entrada', p_texto, p_tipo, 'recebida', true);
    PERFORM ml.anotar_citados(p_citados);                                                       -- travas 9 e 24
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN ml.avisar_teto(k.id) THEN 'teto_de_respostas' END);
  END IF;
  -- O áudio é transcrito antes (o 20 chama de novo, com o texto).
  IF p_tipo = 'audio' AND p_texto IS NULL THEN
    RETURN jsonb_build_object('acao', 'transcrever', 'contato_id', k.id);
  END IF;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, depois_da_missao)
  VALUES (k.id, p_pessoa, 'entrada', p_texto, p_tipo, 'recebida', true) RETURNING id INTO v_msg;
  PERFORM ml.anotar_citados(p_citados);                                                         -- travas 9 e 24
  v_ja := ml.ja_respondeu_depois(k.id);
  -- Uma mensagem anterior com algo novo (ou foto) que ainda espera a resposta, dos últimos 30 minutos: a execução dela
  -- para pela mais nova (mais_nova), então esta responde pelas duas, mesmo que seja só cortesia.
  v_pend := EXISTS (SELECT 1 FROM ml.mensagens x
                    WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.depois_da_missao AND x.id < v_msg
                      AND COALESCE(x.chegou_em, x.criada_em) > now() - interval '30 minutes'
                      AND NOT (x.texto IS NOT NULL AND ml.so_cortesia(x.texto)) AND NOT ml.tratada_pela_fixa(x.id)
                      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                                        AND s.depois_da_missao AND s.id > x.id));

  -- As palavras fixas de sempre (travas 4 e 5): é IA, para quem e o fechar, que vai ao Jean.
  IF (p_c->>'robo')::boolean AND NOT ml.robo_de_outra_coisa(p_texto, k.marca) THEN v_fixa := 'robo';
  ELSIF (p_c->>'para_quem')::boolean THEN v_fixa := 'para_quem';
  ELSIF (p_c->>'fechar')::boolean THEN v_fixa := 'fechar';
  END IF;
  IF v_fixa IS NOT NULL THEN
    v_fila := ml.enfileirar_resposta(k.id, ml.texto_fixo_da_missao(v_fixa, mi.id), 'fixa');
    UPDATE ml.mensagens SET depois_da_missao = true WHERE id = v_fila OR parte_de = v_fila;
    RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN v_fixa = 'fechar' THEN 'quer_fechar' END);
  END IF;
  -- Depois da resposta dela (ou do agradecimento), a cortesia fica sem resposta e sem aviso. A foto vai à IA: pode ser
  -- um orçamento novo, que vai ao Jean.
  -- O "sim" à pergunta de um recado do Jean não é cortesia: vai à IA (DEC-685).
  IF v_ja AND NOT v_pend AND NOT ml.recado_espera_resposta(k.id) AND p_texto IS NOT NULL AND ml.so_cortesia(p_texto) THEN
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id);
  END IF;
  RETURN jsonb_build_object('acao', 'ia', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id, 'depois_da_missao', true);
END
$fn$;
