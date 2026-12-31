-- 382_sai_o_que_a_api_nao_usa.sql — Sai o que a API dos negócios tinha e ninguém usa (DEC-637, travado; travas 92, 108 e 116).
-- O que é:
--   1. A mensagem que o negócio pedia (mensagem.pedido): 3 funções, a tabela ml.mensagens_pedidas, os 2 touch points e a iniciativa "pedida".
--   2. A importação dos contatos antigos da AVX (contato.importacao): 2 funções e a coluna ml.contatos.guardar_ate.
--   3. O pedido de orçamento da AVX (orcamento.pedido): o que sobrava dele na porta.
--   4. Os 4 touch points que já não ligavam (rxsync.aviso_ia, avx.aviso_ia, avx.retomada e avx.saida) e a coluna "aposentado", que só servia a eles.
--   5. O repositório da AVX com o nome de hoje, para o 99.
-- Os três tipos saem da RXSync e da AVX: a porta responde 403 (tipo_nao_permitido). Continuam na lista da marca de teste, que é a do contrato (dentro
-- da v1 nada some, ADR 0026).
-- Quem usa: o 90 (a porta), o 93 (os eventos), o 21 e o 22 (a fila), o 02 (a limpeza), o 18 (o estado) e o 99. Nada muda para quem conversa.
-- Recomeço: os arquivos de antes criam o que este tira, e não rodam mais depois dele (o testar_banco.sh aplica cada grupo duas vezes).
-- Apaga dado: SIM, com o ok do Jean de 31/12/2026: as 6 linhas da ml.touch_points e o registro de liga e desliga delas. A tabela e a coluna só saem
-- vazias: com qualquer linha, este arquivo para inteiro, diz onde, e nada muda.
-- Pode rodar de novo: sim (a segunda vez não acha mais nada para tirar).
-- Função recriada a partir da última versão: anotar_a_clinica (348), api_receber_evento_da_marca (361), api_touch_point (281), api_trabalhar_eventos (352),
-- como_chegou_da_conversa (234), fila_para_enviar (345), limpar_permanente (124), limpeza_diaria (124), painel_touch_points (329),
-- repositorio_da_marca (256), tirar_respostas_na_fila (350).
-- Sai de propósito: api_touch_point — a importação e a mensagem pedida saíram.
-- Sai de propósito: api_trabalhar_eventos — a mensagem pedida saiu.
-- Sai de propósito: limpar_permanente — a importação saiu.
-- Sai de propósito: limpeza_diaria — a importação saiu.
-- Sai de propósito: painel_touch_points — a coluna "aposentado" saiu.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Antes: o que tem de estar vazio ou desligado ----------
DO $do$
DECLARE v_onde text[] := '{}'; n bigint; v_seis CONSTANT text[] := ARRAY['rxsync.mensagem_pedido', 'avx.mensagem_pedido', 'rxsync.aviso_ia', 'avx.aviso_ia', 'avx.retomada', 'avx.saida'];
BEGIN
  IF to_regclass('ml.mensagens_pedidas') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM ml.mensagens_pedidas' INTO n;
    IF n > 0 THEN v_onde := v_onde || format('ml.mensagens_pedidas com %s linha(s)', n); END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'contatos' AND column_name = 'guardar_ate') THEN
    EXECUTE 'SELECT count(*) FROM ml.contatos WHERE guardar_ate IS NOT NULL' INTO n;
    IF n > 0 THEN v_onde := v_onde || format('ml.contatos.guardar_ate em %s contato(s)', n); END IF;
  END IF;
  SELECT count(*) INTO n FROM ml.origens_do_contato WHERE evento IN ('contato.importacao', 'mensagem.pedido', 'orcamento.pedido');
  IF n > 0 THEN v_onde := v_onde || format('ml.origens_do_contato com %s origem(ns) destes tipos', n); END IF;
  SELECT count(*) INTO n FROM ml.mensagens WHERE iniciativa = 'pedida';
  IF n > 0 THEN v_onde := v_onde || format('ml.mensagens com %s mensagem(ns) pedida(s)', n); END IF;
  SELECT count(*) INTO n FROM ml.api_eventos WHERE marca <> 'teste' AND tipo IN ('contato.importacao', 'mensagem.pedido', 'orcamento.pedido');
  IF n > 0 THEN v_onde := v_onde || format('ml.api_eventos com %s evento(s) destes tipos', n); END IF;
  SELECT count(*) INTO n FROM ml.touch_points WHERE nome = ANY (v_seis) AND ligado;
  IF n > 0 THEN v_onde := v_onde || format('%s touch point(s) dos seis ligado(s)', n); END IF;
  IF cardinality(v_onde) > 0 THEN RAISE EXCEPTION 'nada mudou: há uso do que este arquivo tira (%)', array_to_string(v_onde, '; '); END IF;
END
$do$;

-- ---------- 2. As funções que ficam, sem o que sai ----------
CREATE OR REPLACE FUNCTION ml.api_receber_evento_da_marca(p_marca text, p_corpo jsonb, p_tamanho integer, p_telefone_hmac text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text; v_tipo text; v_id uuid; v_hash text; v_ref text; v_tel text; v_tp text; v_ligado boolean;
  v_campo text; e ml.api_eventos; v_res text; v_espera text; v_avisa boolean;
  v_em_teste boolean := COALESCE(p_corpo->'dados'->'em_teste' = 'true'::jsonb, false);
BEGIN
  -- A marca vem de quem chama: a chave do negócio (a ml.api_receber_evento) ou a ficha do site da AVX (DEC-331).
  v_marca := p_marca;
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = v_marca) THEN RETURN ml.api_resposta(401, '{"erro": "chave"}'); END IF;
  IF COALESCE(p_tamanho, 0) > 16384 THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tamanho"}'); END IF;
  IF jsonb_typeof(p_corpo) IS DISTINCT FROM 'object' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "corpo"}'); END IF;
  -- A marca vem da chave: o campo "marca" no corpo é recusado (trava 71), como qualquer campo fora do envelope.
  SELECT k INTO v_campo FROM jsonb_object_keys(p_corpo) k
  WHERE k NOT IN ('versao', 'evento_id', 'tipo', 'ocorrido_em', 'ref_externa', 'pessoa', 'empresa', 'origem', 'consentimento', 'dados')
  ORDER BY k = 'marca' DESC, k LIMIT 1;
  IF v_campo IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', left(v_campo, 40))); END IF;
  IF p_corpo->'versao' IS DISTINCT FROM '1'::jsonb THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "versao"}'); END IF;
  IF COALESCE(p_corpo->>'evento_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "evento_id"}');
  END IF;
  v_id := (p_corpo->>'evento_id')::uuid;
  v_tipo := COALESCE(p_corpo->>'tipo', '');
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = 'teste' AND v_tipo = ANY (m.tipos)) THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tipo"}');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = v_marca AND v_tipo = ANY (m.tipos)) THEN
    RETURN ml.api_resposta(403, '{"erro": "tipo_nao_permitido"}');
  END IF;
  IF COALESCE(p_corpo->>'ocorrido_em', '') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}:\d{2})$' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ocorrido_em"}');
  END IF;
  -- A data precisa existir (o 30 de fevereiro passa no formato): senão, o 93 travaria a fila inteira (DEC-260).
  BEGIN
    PERFORM (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ocorrido_em"}');
  END;
  v_ref := p_corpo->>'ref_externa';
  IF v_ref IS NOT NULL AND v_ref !~ '^[A-Za-z0-9_.:-]{1,60}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}'); END IF;
  FOREACH v_campo IN ARRAY ARRAY['pessoa', 'empresa', 'origem', 'consentimento', 'dados'] LOOP
    IF p_corpo ? v_campo AND jsonb_typeof(p_corpo->v_campo) NOT IN ('object', 'null') THEN
      RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', v_campo));
    END IF;
  END LOOP;
  -- O telefone vem só com dígitos e precisa virar um número de verdade (o 90 manda o HMAC, ou vazio se não normalizou).
  IF COALESCE(p_corpo->'pessoa'->>'telefone', '') <> '' THEN
    IF (p_corpo->'pessoa'->>'telefone') !~ '^[0-9]{8,15}$' OR COALESCE(p_telefone_hmac, '') !~ '^[0-9a-f]{64}$' THEN
      RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "pessoa.telefone"}');
    ELSE
      v_tel := p_telefone_hmac;
    END IF;
  END IF;
  IF v_tipo = 'pessoa.esquecer' AND v_ref IS NULL AND v_tel IS NULL THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}');
  END IF;
  -- Os dois do CRM da RXSync (DEC-581): o código LEAD- é obrigatório.
  IF v_tipo IN ('crm.mudou', 'crm.saiu') AND COALESCE(v_ref, '') !~ '^LEAD-[0-9]{6,18}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}'); END IF;
  -- O aviso que o negócio pede para levar ao Jean (DEC-626): a lista fechada e os quatro campos, conferidos antes de tudo.
  IF v_tipo = 'aviso.negocio' THEN
    v_campo := ml.aviso_do_negocio_invalido(p_corpo->'dados');
    IF v_campo IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', v_campo)); END IF;
  END IF;
  v_hash := encode(sha256(convert_to(p_corpo::text, 'UTF8')), 'hex');
  -- O reenvio: o mesmo evento com o mesmo conteúdo é recebido de novo sem fazer nada; com outro conteúdo, é erro.
  SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
  IF FOUND THEN
    IF e.conteudo_hash = v_hash THEN
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true)
        || CASE WHEN v_tipo IN ('cliente.cancelamento', 'whatsapp.caiu', 'aviso.negocio') THEN jsonb_build_object('jean_avisado', COALESCE(e.jean_avisado, false) AND NOT v_em_teste) ELSE '{}'::jsonb END);
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O limite por chave: 60 eventos por minuto por marca.
  IF (SELECT count(*) FROM ml.api_eventos WHERE marca = v_marca AND recebido_em > now() - interval '1 minute') >= 60 THEN
    RETURN ml.api_resposta(429, '{"erro": "limite", "tente_depois_min": 1}');
  END IF;
  -- Entra na fila do envio confirmado nesta mesma gravação: a resposta de recebido só sai com o aviso guardado (DEC-626).
  IF v_tipo = 'aviso.negocio' THEN RETURN ml.aviso_do_negocio(v_marca, v_id, v_hash, p_corpo->'dados'); END IF;
  -- Com o touch point desligado, fica só o id e o tipo: ligar depois não age sobre o que já passou (seção 8.5).
  -- Os eventos da retomada também são guardados inteiros com o <marca>.retomada ligado (DEC-260).
  v_tp := ml.api_touch_point(v_marca, v_tipo);
  v_ligado := CASE WHEN v_tipo IN ('pessoa.esquecer', 'crm.mudou', 'crm.saiu') THEN true
                   ELSE ml.touch_point_ligado(v_tp) OR ml.api_evento_da_retomada(v_marca, v_tipo) END;
  -- Quem avisa o Jean da conta apagada no teste (DEC-610): decidido aqui, uma vez, e guardado; a resposta repetida diz o mesmo.
  -- E a clínica a quem ela não pode escrever: o aviso entra na fila aqui (DEC-626). O da conta apagada só abre a pergunta à pessoa.
  v_avisa := CASE WHEN v_tipo = 'cliente.cancelamento' AND v_em_teste THEN v_ligado AND ml.avisa_da_conta_apagada(v_marca, v_tipo, p_corpo, now()) END;
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, corpo, jean_avisado, estado, motivo)
  VALUES (v_marca, v_id, v_tipo, v_hash,
          CASE WHEN v_ligado THEN v_ref END, CASE WHEN v_ligado THEN v_tel END,
          CASE WHEN v_ligado AND v_tipo <> 'pessoa.esquecer' THEN p_corpo END, v_avisa,
          CASE WHEN v_ligado THEN 'a_trabalhar' ELSE 'guardado' END,
          CASE WHEN v_ligado THEN NULL WHEN v_tp IS NULL THEN 'sem_touch_point' ELSE 'desligado' END)
  ON CONFLICT (marca, evento_id) DO NOTHING;
  IF NOT FOUND THEN
    -- Dois envios do mesmo evento ao mesmo tempo: o segundo confere com o primeiro.
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    IF e.conteudo_hash = v_hash THEN
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true)
        || CASE WHEN v_tipo IN ('cliente.cancelamento', 'whatsapp.caiu', 'aviso.negocio') THEN jsonb_build_object('jean_avisado', COALESCE(e.jean_avisado, false) AND NOT v_em_teste) ELSE '{}'::jsonb END);
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O WhatsApp voltou: a próxima queda é outra, e avisa de novo.
  IF v_marca = 'rxsync' AND v_tipo = 'whatsapp.voltou' AND v_ref IS NOT NULL THEN
    DELETE FROM ml.avisos_do_negocio WHERE marca = v_marca AND aviso = 'whatsapp_caiu' AND clinica = v_ref;
  END IF;
  IF v_marca = 'rxsync' AND v_ligado AND NOT v_em_teste AND v_tipo IN ('cliente.cancelamento', 'whatsapp.caiu') THEN
    v_avisa := ml.avisar_cliente_sem_contato(v_marca, v_tipo, v_ref, v_tel, p_corpo);
    UPDATE ml.api_eventos SET jean_avisado = v_avisa WHERE marca = v_marca AND evento_id = v_id;
  END IF;
  -- O lead novo (DEC-272, trava 91): o evento de lead vai à fila do aviso ao Jean, mesmo com o touch point da entrada
  -- desligado; o reenvio não chega aqui.
  IF ml.entrada_do_lead(v_marca, v_tipo) IS NOT NULL THEN
    PERFORM ml.anotar_lead_do_evento(v_marca, v_tipo, p_corpo, v_tel, v_ligado);
  END IF;
  -- O que o Jean fez no CRM da RXSync vale na chegada (DEC-602), antes da próxima mensagem dela. O que falhar ou for para o Jean fica com o 93.
  IF v_marca = 'rxsync' AND v_tipo IN ('crm.mudou', 'crm.saiu') THEN
    v_espera := current_setting('lock_timeout');
    BEGIN
      PERFORM set_config('lock_timeout', '3s', true);
      SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id AND estado = 'a_trabalhar' FOR UPDATE SKIP LOCKED;
      IF FOUND THEN
        v_res := ml.crm_evento(e);
        IF v_res NOT IN ('retrato_falhou', 'esquecer_recusado') THEN
          UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = v_res, trabalhado_em = now(), corpo = NULL, ref_externa = NULL, telefone_hmac = NULL WHERE id = e.id;
        END IF;
      END IF;
    EXCEPTION WHEN others THEN RAISE WARNING 'o evento do CRM ficou para o 93: %', SQLSTATE;
    END;
    PERFORM set_config('lock_timeout', v_espera, true);
  END IF;
  RETURN ml.api_resposta(202, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', false)
    || CASE WHEN v_tipo IN ('cliente.cancelamento', 'whatsapp.caiu') THEN jsonb_build_object('jean_avisado', COALESCE(v_avisa, false) AND NOT v_em_teste) ELSE '{}'::jsonb END);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.api_touch_point(p_marca text, p_tipo text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_tipo = 'pessoa.esquecer' THEN NULL
    WHEN p_marca = 'teste' THEN 'teste.eventos'
    WHEN p_marca = 'avx' THEN CASE p_tipo WHEN 'formulario.enviado' THEN 'avx.ficha' END
    WHEN p_marca = 'rxsync' THEN CASE p_tipo
      WHEN 'ficha.iniciada' THEN 'rxsync.ficha' WHEN 'ficha.concluida' THEN 'rxsync.ficha'
      WHEN 'formulario.enviado' THEN 'rxsync.demonstracao' WHEN 'mini_teste.concluido' THEN 'rxsync.mini_teste'
      WHEN 'chat.iniciado' THEN 'rxsync.chat' WHEN 'onboarding.parado' THEN 'rxsync.onboarding'
      WHEN 'teste.acabando' THEN 'rxsync.teste_acabando' WHEN 'whatsapp.caiu' THEN 'rxsync.whatsapp_caiu'
      WHEN 'whatsapp.voltou' THEN 'rxsync.whatsapp_caiu' WHEN 'cliente.golive' THEN 'rxsync.checkin'
      WHEN 'cliente.cancelamento' THEN 'rxsync.retencao' WHEN 'cliente.parou' THEN 'rxsync.retencao'
      WHEN 'cobranca.atrasada' THEN 'rxsync.cobranca'
      -- O primeiro pagamento só para o texto do fim do teste (DEC-531).
      WHEN 'cliente.pagou' THEN 'rxsync.textos_fixos'
      -- O teste de abertura (DEC-532): a vez que ela mesma abre no go-live; nenhum evento chega com este tipo.
      WHEN 'teste.abertura' THEN 'rxsync.teste_abertura' END
  END;
$fn$;
COMMENT ON FUNCTION ml.api_touch_point(text, text) IS 'O touch point de cada tipo de evento, por marca (seção 8.4 do plano); vazio no pessoa.esquecer, que está sempre ligado.';

CREATE OR REPLACE FUNCTION ml.api_trabalhar_eventos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.api_eventos; v_motivo text; v_feitos integer := 0; v_jean integer := 0; v_apagados integer;
  v_avisos jsonb := '[]'; v_origem bigint; v_aviso jsonb;
BEGIN
  FOR e IN SELECT * FROM ml.api_eventos WHERE estado = 'a_trabalhar' ORDER BY id LIMIT 50 FOR UPDATE SKIP LOCKED LOOP
    -- O aviso da clínica sem telefone, o fim do teste resolvido e o número que voltou a ser da pessoa (DEC-531, trava 163).
    PERFORM ml.anotar_a_clinica(e);
    -- O código da clínica deste evento, para a vez que ele abrir (o gatilho zz_texto_fixo lê daqui).
    PERFORM set_config('ml.ref_da_clinica', CASE WHEN e.marca = 'rxsync' AND e.ref_externa LIKE 'CLI-_%' THEN e.ref_externa ELSE '' END, true);
    IF e.tipo = 'pessoa.esquecer' THEN
      v_motivo := ml.api_esquecer_pessoa(e.marca, e.ref_externa, e.telefone_hmac);
    -- O CRM da RXSync (DEC-581): antes da marca de teste, que não tem CRM.
    ELSIF e.marca = 'rxsync' AND e.tipo IN ('crm.mudou', 'crm.saiu') THEN
      v_motivo := ml.crm_evento(e);
    ELSIF e.marca = 'teste' THEN
      v_motivo := 'registrado';
    -- O chat do site do RXSync entra pelo mesmo caminho da pessoa (DEC-284).
    ELSIF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado') THEN
      v_origem := COALESCE((SELECT max(o.id) FROM ml.origens_do_contato o), 0);
      v_motivo := ml.api_evento_da_pessoa(e);
      -- A conversa do site da AVX que gerou este evento liga ao contato, na mesma transação (DEC-506, trava 147). Um
      -- erro aqui não para a fila: a conversa fica sem vínculo e sai na limpeza de 24 horas.
      IF e.marca = 'avx' AND e.tipo = 'formulario.enviado' THEN
        BEGIN
          PERFORM ml.chat_site_ligar(e, v_origem);
        EXCEPTION WHEN others THEN
          RAISE WARNING 'conversa do site não ligada: %', SQLSTATE;
        END;
      END IF;
    ELSIF ml.caso_de_cliente(e.tipo) OR e.tipo IN ('whatsapp.voltou', 'cliente.pagou') THEN
      v_motivo := ml.api_evento_do_cliente(e);
      IF e.tipo = 'cliente.cancelamento' THEN
        BEGIN
          v_aviso := ml.conta_apagada_no_teste(e);
          -- Pela fila do envio confirmado, na mesma gravação (trava 167): a RXSync conta com este aviso assim que o evento chega.
          IF v_aviso IS NOT NULL AND NOT ml.por_na_fila('conta_apagada', v_aviso->>'detalhe') THEN v_avisos := v_avisos || v_aviso; END IF;
        EXCEPTION WHEN others THEN
          -- Uma falha aqui não desfaz a rodada nem cala o aviso que a RXSync espera: vai com o que o evento traz.
          IF e.jean_avisado THEN
            PERFORM ml.por_na_fila('conta_apagada', jsonb_strip_nulls(jsonb_build_object('marca', 'RXSync', 'nome', NULLIF(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 60), ''),
              'empresa', NULLIF(ml.frase_limpa(e.corpo->'empresa'->>'nome', 80), ''), 'final', right(COALESCE(e.corpo->'pessoa'->>'telefone', ''), 4), 'pergunta', false, 'porque', 'falhou'))::text);
          END IF;
          PERFORM ml.registrar_falha('93 - API - Trabalhar eventos', 'Trabalhar os eventos', 'conta apagada no teste: ' || SQLSTATE);
        END;
      END IF;
    ELSE
      v_motivo := 'sem_trabalho_construido';
    END IF;
    -- O código da clínica fica no contato: quem fez o mini teste antes guarda, na ref_externa, o código do lead (DEC-531).
    IF e.marca = 'rxsync' AND e.ref_externa LIKE 'CLI-_%' AND e.telefone_hmac IS NOT NULL AND e.tipo <> 'pessoa.esquecer' THEN
      -- A conta velha apagada no teste não toma o lugar da mais nova (DEC-609): o código dela só entra em quem não tem nenhum.
      UPDATE ml.contatos SET ref_clinica = e.ref_externa
      WHERE NOT (e.tipo = 'cliente.cancelamento' AND e.corpo->'dados'->'em_teste' IS NOT DISTINCT FROM 'true'::jsonb AND ref_clinica IS NOT NULL)
        AND marca = e.marca AND numero_hmac = e.telefone_hmac AND ref_clinica IS DISTINCT FROM e.ref_externa AND esquecido_em IS NULL AND apagado_em IS NULL;
    END IF;
    UPDATE ml.api_eventos SET estado = CASE WHEN v_motivo = 'esquecer_recusado' THEN 'precisa_do_jean' ELSE 'trabalhado' END,
      motivo = v_motivo, trabalhado_em = now(), corpo = NULL,
      -- O esquecer recusado guarda quem é, para o Jean refazer; o resto perde o que identifica a pessoa.
      ref_externa = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.ref_externa END,
      telefone_hmac = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.telefone_hmac END
    WHERE id = e.id;
    IF v_motivo = 'esquecer_recusado' THEN v_jean := v_jean + 1; ELSE v_feitos := v_feitos + 1; END IF;
  END LOOP;
  -- O que a pessoa disse no chat do site sobre ser chamada (DEC-506): a dúvida e a preferência avisam o Jean.
  BEGIN
    v_avisos := v_avisos || ml.chat_site_avisos();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'avisos do chat do site não montados: %', SQLSTATE;
  END;
  PERFORM set_config('ml.ref_da_clinica', '', true);
  DELETE FROM ml.api_eventos WHERE recebido_em < now() - interval '30 days';
  GET DIAGNOSTICS v_apagados = ROW_COUNT;
  RETURN jsonb_build_object('trabalhados', v_feitos, 'precisa_do_jean', v_jean, 'apagados', v_apagados, 'avisos', v_avisos);
END
$fn$;
COMMENT ON FUNCTION ml.api_trabalhar_eventos() IS 'Workflow 93: trabalha os eventos guardados (a pessoa, o cliente, o esquecer, o CRM da RXSync); depois do formulario.enviado da AVX, liga a conversa do site que o gerou ao contato da AVX, na mesma transação (DEC-506, trava 147; DEC-581).';

CREATE OR REPLACE FUNCTION ml.anotar_a_clinica(e ml.api_eventos)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; v_outro bigint; v_rel record;
BEGIN
  IF e.marca <> 'rxsync' OR COALESCE(e.ref_externa, '') !~ '^CLI-.' OR e.corpo IS NULL
     OR NOT (ml.caso_de_cliente(e.tipo) OR e.tipo IN ('whatsapp.voltou', 'cliente.pagou')) THEN RETURN; END IF;
  SELECT COALESCE(array_agg(x.id), '{}') INTO v_ids FROM ml.contatos x
  WHERE x.marca = e.marca AND (e.ref_externa IN (x.ref_clinica, x.ref_externa) OR x.numero_hmac = e.telefone_hmac
    OR EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = x.id AND r.texto_fixo_ref = e.ref_externa));
  -- Já conectou, já pagou ou cancelou: o texto que pergunta por isso para, também o que já está na fila.
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'caso_resolvido'
  FROM ml.retomadas r
  WHERE m.id = r.texto_fixo_mensagem AND m.estado = 'na_fila' AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz
    AND r.contato_id = ANY (v_ids) AND ml.resolve_o_texto(r.texto_fixo, e.tipo) AND NOT ml.texto_de_outra_conta(r, e.tipo, e.ref_externa);
  UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
  WHERE r.contato_id = ANY (v_ids) AND ml.resolve_o_texto(r.texto_fixo, e.tipo) AND NOT ml.texto_de_outra_conta(r, e.tipo, e.ref_externa)
    AND (r.estado IN ('esperando', 'ativa')
      OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = r.texto_fixo_mensagem AND m.estado = 'descartada' AND m.motivo = 'caso_resolvido'));
  IF COALESCE(e.corpo->'pessoa'->>'telefone', '') = '' THEN
    -- O telefone nulo: os números que ela tem da conta são o da assistente. Quem já conversa por outro número fica de fora,
    -- porque o contato dele não leva o código da clínica.
    UPDATE ml.contatos SET numero_da_assistente_em = now()
    WHERE marca = e.marca AND numero_da_assistente_em IS NULL AND e.ref_externa IN (ref_clinica, ref_externa);
    UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa)
      AND r.estado IN ('esperando', 'ativa') AND r.gatilho <> 'chat.iniciado';
    -- Os retornos do CRM seguem pelo outro número em que a pessoa já conversa; sem ele, param, com a marca deste motivo.
    v_outro := ml.outro_numero_da_pessoa(e.ref_externa);
    -- O outro número pode ser de outra pessoa no CRM (achado pelo e-mail): aí os retornos desta param, e não trocam.
    UPDATE ml.relacoes r SET contato_id = COALESCE(o.id, r.contato_id),
      retornos_parados = r.retornos_parados OR o.id IS NULL,
      parados_pela_assistente_em = CASE WHEN o.id IS NULL AND NOT r.retornos_parados THEN now() ELSE r.parados_pela_assistente_em END
    FROM ml.contatos x LEFT JOIN ml.contatos o ON o.id = v_outro AND o.pessoa_id = x.pessoa_id
    WHERE x.id = r.contato_id AND r.pessoa_id = x.pessoa_id AND r.aberta AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL
      AND e.ref_externa IN (x.ref_clinica, x.ref_externa);
    -- A relação que aponta para este número por outra pessoa do CRM também para.
    UPDATE ml.relacoes r SET retornos_parados = true, parados_pela_assistente_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND r.pessoa_id IS DISTINCT FROM x.pessoa_id AND r.aberta AND NOT r.retornos_parados AND x.marca = e.marca
      AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa);
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'numero_da_assistente'
    FROM ml.contatos x
    WHERE x.id = m.contato_id AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa)
      AND m.direcao = 'saida' AND m.estado = 'na_fila' AND (m.iniciativa IS NOT NULL OR m.retorno) AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  ELSE
    -- O aviso com este telefone diz que ele é o da pessoa.
    -- Primeiro o número volta a ser da pessoa; só depois os retornos voltam (a ml.parada_da_assistente os seguraria).
    UPDATE ml.contatos SET numero_da_assistente_em = NULL
    WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND numero_da_assistente_em IS NOT NULL;
    FOR v_rel IN
      UPDATE ml.relacoes r SET retornos_parados = num_nonnulls(r.parados_pelo_jean_em, r.parados_pelo_nao_em, r.parados_por_robo_em, r.parados_pela_conta_em) > 0,
        parados_pela_assistente_em = NULL,
        -- Sem a data, que o "não" tinha tirado, a contagem recomeça agora: nada sai na hora, pela conversa antiga.
        retorno_base_em = CASE WHEN r.retorno_em IS NULL THEN now() ELSE r.retorno_base_em END
      FROM ml.contatos x
      WHERE x.id = r.contato_id AND r.parados_pela_assistente_em IS NOT NULL AND x.marca = e.marca AND x.numero_hmac = e.telefone_hmac
      RETURNING r.id, r.aberta AND NOT r.retornos_parados AND r.retorno_em IS NULL AS sem_data
    LOOP
      IF v_rel.sem_data THEN PERFORM ml.agendar_retorno(v_rel.id); END IF;
    END LOOP;
  END IF;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
  h   ml.mensagens;
  v_entrada bigint;
  v_jean boolean;
  v_saiu text;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Os balões de um envio acabaram de sair (DEC-271): se a pessoa escreveu no meio, a resposta a ela é escrita agora,
  -- uma vez, com a conversa inteira (o 22 chama o 21, como na resposta velha). Enquanto os balões saíam, o 21 não
  -- respondia (ml.quem_responde, "baloes_saindo").
  -- Os recados do Jean têm a conferência deles (DEC-544).
  RETURN QUERY SELECT * FROM ml.conferir_recados_do_jean();
  FOR h IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND NOT x.retorno
             AND x.baloes_conferidos_em IS NULL AND x.estado = 'enviada' AND x.enviada_em > now() - interval '1 day'
             -- Só o recado do Jean segurou o 21 enquanto saía (DEC-346): os balões dela não pedem outra resposta.
             -- A abertura em que só chegou resposta automática também o segurou (DEC-515).
             AND (EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = x.lote_id AND l.tipo = 'recado')
                  OR ml.abertura_com_automatica(x.contato_id) = x.id)
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
             AND ml.situacao_do_recado(x.id) IS NULL                               -- os do Jean, a conferência de cima
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL);
    IF v_entrada IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = h.contato_id AND s.direcao = 'saida'
                         AND s.lote_id IS NULL AND s.tipo <> 'fixa' AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_dos_baloes'::text,
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, v_entrada;
    END IF;
  END LOOP;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             -- Nada sai ao contato segurado, menos o recado do Jean (DEC-323).
             AND (kk.segurada_em IS NULL OR ll.tipo = 'recado')
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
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
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    -- A resposta da IA que ainda não começou a sair, quando o Jean escreveu um recado depois da mensagem que ela responde (DEC-544):
    -- espera o recado; se ele saiu, ela sai da fila, com as partes dela; se ele não saiu, ela segue. A que responde ao que o Jean não
    -- tinha visto também espera: a ml.conferir_recados_do_jean a troca pela que lê o recado.
    IF ml.resposta_da_ia(m.id) THEN
      v_saiu := ml.jean_ja_respondeu((SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                        AND e.id < m.id AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL));
      IF v_saiu = 'saiu' THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'jean_respondeu' WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      END IF;
      CONTINUE WHEN v_saiu IS NOT NULL;
    END IF;
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- A mensagem por iniciativa dela (a cobrança, a vez da retomada) não é resposta (DEC-277): a de mais de 24
    -- horas só sai da fila, com as partes dela, e o 21 não é chamado. A mais nova sai como antes, também depois de uma
    -- pausa, porque não responde a nada.
    -- A resposta ao chat do site (DEC-284) também: passadas 24 horas da pergunta, ela só sai da fila (chamada_velha).
    IF (m.iniciativa IS NOT NULL AND m.criada_em < now() - interval '24 hours')
       OR (m.chamada_em IS NOT NULL AND now() > ml.prazo_com_o_numero(m.chamada_em, interval '24 hours', false)) THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END
      WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
      -- O Jean é avisado quando é a cobrança (o caso já fechou) ou a parte cuja primeira já saiu (meia mensagem).
      IF m.iniciativa = 'cobranca'
         OR (m.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text,
          (CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END)::text, k.missao_id, k.id, NULL::bigint;
      END IF;
      CONTINUE;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.iniciativa IS NULL AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada AND iniciativa IS DISTINCT FROM 'cobranca'
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno AND iniciativa IS NULL
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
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
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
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
    -- O recado do Jean e a mensagem que ele soltou (DEC-346) saem como ele mandou: as conferências de venda e de saída não
    -- seguram, menos o "sou uma pessoa" (DEC-033) e o emoji (trava 6).
    v_jean := m.liberada_pelo_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'
                                                AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id));
    -- A saudação do começo segue a hora do envio (DEC-515): a abertura escrita de manhã que sai à tarde diz "boa tarde".
    -- O recado do Jean, o que ele soltou e a resposta com as palavras dele (trava 127) saem como ele escreveu.
    -- A abertura que ele soltou é texto do roteiro, não dele: também segue a hora (DEC-521).
    IF (NOT v_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'primeiro'))
       AND NOT m.palavras_do_jean AND m.parte_de IS NULL AND m.tipo = 'texto' THEN
      v_texto := ml.saudacao_da_hora(m.texto, now());
      IF v_texto IS DISTINCT FROM m.texto THEN
        UPDATE ml.mensagens SET texto = v_texto, texto_aprovado = CASE WHEN m.lote_id IS NULL THEN texto_aprovado ELSE COALESCE(texto_aprovado, m.texto) END
        WHERE id = m.id;
        m.texto := v_texto;
      END IF;
    END IF;
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto, x.estado, x.motivo INTO m.texto, m.estado, m.motivo FROM ml.mensagens x WHERE x.id = m.id;
      -- A primeira mensagem que ainda se apresentaria duas vezes fica retida (DEC-314, trava 96): não sai.
      IF m.estado = 'retida' THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, m.motivo), k.missao_id, k.id, NULL::bigint;
        CONTINUE;
      END IF;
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
    -- Os balões e as partes também aqui, juntos (DEC-271): o que a conferência pega no quarto balão retém o primeiro.
    v_venda := ml.conferir_venda(CASE WHEN m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id))
                                      THEN (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                            WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                              AND p.estado IN ('na_fila', 'enviada'))
                                      ELSE m.texto END, k.missao_id, k.id);
    -- Pode ser a mesma clínica de outro número, que já está mais adiante (DEC-574): na dúvida, não sai, e o Jean decide.
    IF ml.duvida_da_clinica(m.id) THEN v_venda := v_venda || 'duvida_da_clinica'::text; END IF;
    IF v_jean THEN
      v_venda := '{}';
      cs := CASE WHEN COALESCE(cs->'motivos', '[]'::jsonb) ?| ARRAY['se_diz_humana', 'emoji']
                 THEN jsonb_build_object('ok', false, 'motivos', (SELECT jsonb_agg(x) FROM jsonb_array_elements_text(cs->'motivos') x
                                                                  WHERE x IN ('se_diz_humana', 'emoji')))
                 ELSE '{"ok": true}'::jsonb END;
    END IF;
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END) WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      -- O aviso leva o motivo, a mensagem e o "pode" que a solta (DEC-346).
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END)), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.tirar_respostas_na_fila(p_contato bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := 0; m integer;
BEGIN
  -- A resposta dela que ainda não saiu, inteira (também a parte cuja primeira já saiu: a nova lê o que ele disse).
  -- A que está saindo agora (o "digitando...") não volta atrás.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto'
    AND iniciativa IS DISTINCT FROM 'cobranca'
    AND (enviando_em IS NULL OR enviando_em < now() - interval '5 minutes')
    -- A frase do roteiro da retida (DEC-491, trava 143), com as partes dela, fica: o "Gravar a resposta" do 21 roda logo
    -- depois do "Registrar a retida", e ela é a resposta desta mensagem. Só sai se a pessoa escreveu de novo depois dela.
    AND NOT EXISTS (SELECT 1 FROM ml.frases_do_roteiro_saidas s
                    WHERE s.contato_id = p_contato AND s.mensagem_id IS NOT NULL
                      AND (ml.mensagens.id = s.mensagem_id OR ml.mensagens.parte_de = s.mensagem_id)
                      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e
                                      WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND e.id > s.mensagem_id))
    -- O resto do retorno, quando no meio só chegou a automática da empresa (DEC-612): quem decide é a ml.parte_pode_sair.
    AND NOT ml.so_automatica_no_retorno(ml.mensagens.id);
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- A resposta dela que ficou retida (fora a conversa segurada e o envio incerto) também dá lugar à nova, e o "pode"
  -- que esperava por ela sai: nada velho se solta depois (DEC-346).
  UPDATE ml.ordens_pendentes o SET descartada = true
  WHERE o.comando = 'soltar_mensagem' AND o.usada_em IS NULL AND NOT o.descartada
    AND EXISTS (SELECT 1 FROM ml.mensagens x
                WHERE x.id = NULLIF(regexp_replace(COALESCE(o.campos->>'mensagem_id', ''), '[^0-9]', '', 'g'), '')::bigint
                  AND x.contato_id = p_contato AND x.lote_id IS NULL);
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'retida' AND lote_id IS NULL AND tipo = 'texto'
    AND iniciativa IS DISTINCT FROM 'cobranca'
    AND COALESCE(motivo, '') NOT IN ('segurada') AND NOT ml.nao_se_solta(motivo)
    AND tentativas = 0;
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- Os balões dela (a abertura, a rodada nova) que ainda não saíram: cancelados; o recado do Jean sai inteiro.
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'respondeu_a_primeira'
  FROM ml.lotes l
  WHERE l.id = x.lote_id AND l.tipo <> 'recado' AND x.contato_id = p_contato AND x.direcao = 'saida'
    AND x.estado = 'na_fila' AND x.parte_de IS NOT NULL
    AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes');
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- E a fila não reescreve depois deles: quem responde é o 21, agora (nada em dobro).
  UPDATE ml.mensagens h SET baloes_conferidos_em = now()
  FROM ml.lotes l
  WHERE l.id = h.lote_id AND l.tipo <> 'recado' AND h.contato_id = p_contato AND h.direcao = 'saida'
    AND h.parte_de IS NULL AND h.baloes_conferidos_em IS NULL AND h.estado = 'enviada';
  -- A correção que esperava o "pode" dá lugar à resposta nova (DEC-346): as duas não saem.
  UPDATE ml.ordens_pendentes o SET descartada = true
  WHERE o.comando = 'aprovar_lote' AND o.usada_em IS NULL AND NOT o.descartada
    AND EXISTS (SELECT 1 FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
                WHERE c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado AND l.id::text = o.campos->>'lote_id');
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  FROM ml.correcoes c WHERE c.lote_id = l.id AND c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado;
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'substituida'
  FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE x.lote_id = c.lote_id AND c.contato_id = p_contato AND l.recusado AND x.estado = 'na_fila';
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.tirar_respostas_na_fila(bigint) IS 'Workflow 21, ao gravar a resposta nova: tira o que dela ainda não saiu ao contato (a resposta inteira, os balões dela, a correção que esperava o "pode"), para a nova ler o que ele disse e nada sair em dobro; o recado do Jean e a cobrança ficam (DEC-346); a frase do roteiro da retida também, até a pessoa escrever de novo (DEC-491, trava 143).';

CREATE OR REPLACE FUNCTION ml.como_chegou_da_conversa(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; f ml.fonte_declarada; v_entradas integer; v_ultima bigint; v_pergunta bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.esquecido_em IS NOT NULL OR NOT k.ativo OR k.marca IS NULL OR k.marca NOT IN ('rxsync', 'avx') THEN RETURN NULL; END IF;
  IF NOT ml.touch_point_ligado(k.marca || '.como_chegou') THEN RETURN NULL; END IF;
  IF k.papel_negocio IS DISTINCT FROM 2 AND k.papel_negocio IS DISTINCT FROM 3 THEN RETURN NULL; END IF;
  IF k.origem NOT IN ('site', 'pedido_demonstracao', 'procurou_o_jean') THEN RETURN NULL; END IF;
  -- O contato do site só com a origem registrada.
  IF k.origem = 'site' AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id) THEN RETURN NULL; END IF;
  SELECT count(*), max(m.id) INTO v_entradas, v_ultima FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada';
  SELECT * INTO f FROM ml.fonte_declarada WHERE contato_id = k.id;
  IF FOUND THEN
    IF f.como = 'perguntou' AND f.fonte IS NULL THEN
      -- A pergunta que não saiu (DEC-475, DEC-476): a pessoa já escreveu depois da resposta que levava a pergunta (a
      -- primeira resposta dela gravada desde a pergunta, fora a resposta fixa, que não leva a pergunta), e nenhuma
      -- resposta dela desde então, antes da última mensagem da pessoa, está na fila ou saiu (a retida por "envio
      -- incerto" conta como saída; a fixa não conta): foi retida, descartada ou ficou sem a IA. Então a pessoa não viu
      -- a pergunta: não vale como perguntada. Sem essa resposta gravada, fica como antes.
      SELECT min(s.id) INTO v_pergunta FROM ml.mensagens s
      WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.tipo <> 'fixa' AND s.criada_em >= f.perguntada_em;
      IF v_pergunta IS NOT NULL AND v_ultima > v_pergunta
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens s
                         WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.tipo <> 'fixa' AND s.id >= v_pergunta AND s.id < v_ultima
                           AND (s.estado IN ('na_fila', 'enviada') OR (s.estado = 'retida' AND s.motivo = 'envio_incerto'))) THEN
        RETURN jsonb_build_object('marca', k.marca, 'anotar', true, 'perguntar', v_entradas >= 2, 'esperando', false,
                                  'nao_saiu', true);
      END IF;
      RETURN jsonb_build_object('marca', k.marca, 'anotar', true, 'perguntar', false, 'esperando', true);
    END IF;
    RETURN NULL;  -- uma vez por pessoa e marca, para sempre
  END IF;
  RETURN jsonb_build_object('marca', k.marca, 'anotar', true, 'perguntar', v_entradas >= 2, 'esperando', false);
END;
$fn$;

CREATE OR REPLACE FUNCTION ml.limpar_permanente()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_limite timestamptz := now() - interval '6 months'; v_inativos integer; v_textos integer; v_contatos integer;
BEGIN
  UPDATE ml.contatos k SET ativo = false
  FROM ml.missoes mi
  WHERE mi.id = k.missao_id AND mi.permanente AND k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND (m.criada_em > now() - interval '7 days' OR m.estado = 'na_fila'))
    AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id AND o.em > now() - interval '7 days')
    AND NOT EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa'));
  GET DIAGNOSTICS v_inativos = ROW_COUNT;
  UPDATE ml.mensagens m SET texto = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.permanente AND m.criada_em < v_limite AND m.texto IS NOT NULL;
  GET DIAGNOSTICS v_textos = ROW_COUNT;
  CREATE TEMP TABLE IF NOT EXISTS limpar_permanente_ids (id bigint) ON COMMIT DROP;
  TRUNCATE limpar_permanente_ids;
  INSERT INTO limpar_permanente_ids
  SELECT k.id FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE mi.permanente AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite)
    AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id AND o.em >= v_limite)
    AND NOT EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa'))
    AND NOT EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = k.id);
  UPDATE ml.mensagens m SET contato_id = NULL FROM limpar_permanente_ids i WHERE m.contato_id = i.id;
  DELETE FROM ml.campos_extraidos c USING limpar_permanente_ids i WHERE c.contato_id = i.id;
  DELETE FROM ml.contatos k USING limpar_permanente_ids i WHERE k.id = i.id;
  GET DIAGNOSTICS v_contatos = ROW_COUNT;
  RETURN jsonb_build_object('inativos', v_inativos, 'textos', v_textos, 'contatos', v_contatos);
END
$fn$;
COMMENT ON FUNCTION ml.limpar_permanente() IS 'Workflow 02, depois da ml.limpeza_diaria: a missão permanente segue a regra da secretária (7 dias ativo, o texto em 6 meses, a pessoa sem conversa nem volta ao site há 6 meses sai por inteiro, com as origens e as retomadas; DEC-260).';

CREATE OR REPLACE FUNCTION ml.limpeza_diaria()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_limite  timestamptz := now() - interval '6 months';
  v_textos  integer; v_campos integer; v_contatos integer; v_pessoas integer; v_ordens integer; v_citados integer; v_fechados integer;
  v_relacoes integer; v_crm integer;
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
  -- Os 6 meses contam da última conversa do contato (DEC-181): a conversa que continua depois da missão segura o
  -- texto, o combinado e o número até 6 meses depois dela.
  UPDATE ml.mensagens m SET texto = NULL
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.encerrada_em < v_limite AND m.texto IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  GET DIAGNOSTICS v_textos = ROW_COUNT;
  DELETE FROM ml.campos_extraidos c USING ml.contatos k, ml.missoes mi
  WHERE c.contato_id = k.id AND k.missao_id = mi.id AND mi.encerrada_em < v_limite
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  GET DIAGNOSTICS v_campos = ROW_COUNT;
  -- O parecer inteiro sai do texto (pode ter o nome de uma pessoa física): fica só que houve um parecer.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado pelos 6 meses (DEC-025).' FROM ml.missoes mi
  WHERE p.missao_id = mi.id AND mi.encerrada_em < v_limite AND p.texto <> 'Parecer apagado pelos 6 meses (DEC-025).';
  -- Pessoa física sai por inteiro (menos o bloqueio, que é outra tabela); empresa e grupo ficam só com o nome.
  UPDATE ml.mensagens m SET contato_id = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND k.tipo = 'pessoa' AND mi.encerrada_em < v_limite
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  DELETE FROM ml.contatos k USING ml.missoes mi WHERE k.missao_id = mi.id AND k.tipo = 'pessoa' AND mi.encerrada_em < v_limite
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  GET DIAGNOSTICS v_pessoas = ROW_COUNT;
  UPDATE ml.contatos k SET numero = NULL, horario_atendimento = NULL, apagado_em = now() FROM ml.missoes mi
  WHERE k.missao_id = mi.id AND mi.encerrada_em < v_limite AND k.apagado_em IS NULL
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  GET DIAGNOSTICS v_contatos = ROW_COUNT;
  DELETE FROM ml.numeros_citados WHERE visto_em < v_limite;
  GET DIAGNOSTICS v_citados = ROW_COUNT;
  DELETE FROM ml.ordens_pendentes WHERE criada_em < now() - interval '1 day';
  -- A ficha de passagem sai em 6 meses (DEC-137), e os pedaços de ordem do Jean, em um dia (DEC-122).
  DELETE FROM ml.fichas_passagem WHERE criada_em < v_limite;
  DELETE FROM ml.pedacos_do_jean WHERE recebido_em < now() - interval '1 day';
  GET DIAGNOSTICS v_ordens = ROW_COUNT;
  -- O CRM (DEC-181): a relação sem conversa há 6 meses sai, em qualquer tipo e etapa; a pessoa sem relação e sem
  -- conversa há 6 meses sai (o contato da missão fica sem ela); a empresa sem pessoa sai.
  DELETE FROM ml.relacoes WHERE COALESCE(ultima_conversa_em, criada_em) < v_limite;
  GET DIAGNOSTICS v_relacoes = ROW_COUNT;
  DELETE FROM ml.pessoas p WHERE COALESCE(p.ultima_conversa_em, p.criada_em) < v_limite
    AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.pessoa_id = p.id);
  GET DIAGNOSTICS v_crm = ROW_COUNT;
  DELETE FROM ml.empresas e WHERE e.criada_em < now() - interval '1 day'
    AND NOT EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.empresa_id = e.id);
  PERFORM ml.marcar_rodada(2::smallint);
  RETURN jsonb_build_object('apagados', jsonb_build_object('textos', v_textos, 'campos', v_campos, 'pessoas', v_pessoas,
    'contatos', v_contatos, 'citados', v_citados, 'ordens', v_ordens,
    'crm_relacoes', v_relacoes, 'crm_pessoas', v_crm), 'contatos_fechados', v_fechados);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.painel_touch_points()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'touch_points', COALESCE((SELECT jsonb_agg(jsonb_build_object('nome', x.nome, 'o_que', x.o_que,
               'estado', CASE WHEN x.nome = 'geral.lead_novo' THEN 'sempre ligado'
                              WHEN x.comando IS NOT NULL THEN 'pelo comando ' || x.comando
                              WHEN NOT x.construido THEN 'a construir'
                              WHEN ml.touch_point_ligado(x.nome) THEN 'ligado'
                              WHEN x.ligado THEN 'ligado, mas parado (o "tudo" da empresa ou o "parar tudo")'
                              ELSE 'desligado' END,
               'mudado_em', to_char(x.mudado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
               'mudado_por', x.mudado_por) ORDER BY x.ordem, x.nome) FROM ml.touch_points x), '[]'::jsonb),
    'eventos_7_dias', COALESCE((SELECT jsonb_object_agg(e.marca || ' ' || e.estado, e.n) FROM (
        SELECT marca, estado, count(*) AS n FROM ml.api_eventos WHERE recebido_em > now() - interval '7 days'
        GROUP BY marca, estado) e), '{}'::jsonb));
$fn$;

CREATE OR REPLACE FUNCTION ml.repositorio_da_marca(p_marca text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_marca WHEN 'rxsync' THEN 'rxsync-sistema' WHEN 'avx' THEN 'avxautomacao-website' END;
$fn$;

-- ---------- 3. As funções que saem ----------
DROP FUNCTION IF EXISTS ml.api_mensagem_pedida(ml.api_eventos);
DROP FUNCTION IF EXISTS ml.mensagens_pedidas_a_enfileirar();
DROP FUNCTION IF EXISTS ml.texto_do_modelo(text, text);
DROP FUNCTION IF EXISTS ml.api_importar_contato(ml.api_eventos);
DROP FUNCTION IF EXISTS ml.api_resposta_da_importacao(text, text, boolean);

-- ---------- 4. Os tipos, na RXSync e na AVX ----------
UPDATE ml.marcas m SET tipos = ARRAY(SELECT t FROM unnest(m.tipos) WITH ORDINALITY x(t, i) WHERE t <> ALL ('{mensagem.pedido,contato.importacao,orcamento.pedido}'::text[]) ORDER BY i)
WHERE m.marca IN ('rxsync', 'avx') AND m.tipos && '{mensagem.pedido,contato.importacao,orcamento.pedido}'::text[];

-- ---------- 5. Os seis touch points, com o registro deles, e a coluna que só servia a eles ----------
DELETE FROM ml.touch_points_registro WHERE nome = ANY (ARRAY['rxsync.mensagem_pedido', 'avx.mensagem_pedido', 'rxsync.aviso_ia', 'avx.aviso_ia', 'avx.retomada', 'avx.saida']);
DELETE FROM ml.touch_points WHERE nome = 'rxsync.mensagem_pedido';
DELETE FROM ml.touch_points WHERE nome = 'avx.mensagem_pedido';
DELETE FROM ml.touch_points WHERE nome = 'rxsync.aviso_ia';
DELETE FROM ml.touch_points WHERE nome = 'avx.aviso_ia';
DELETE FROM ml.touch_points WHERE nome = 'avx.retomada';
DELETE FROM ml.touch_points WHERE nome = 'avx.saida';
ALTER TABLE ml.touch_points DROP COLUMN IF EXISTS aposentado;

-- ---------- 6. A tabela, a coluna e a iniciativa, conferidas vazias na parte 1 ----------
DROP TABLE IF EXISTS ml.mensagens_pedidas;
ALTER TABLE ml.contatos DROP COLUMN IF EXISTS guardar_ate;
ALTER TABLE ml.mensagens DROP CONSTRAINT IF EXISTS mensagens_iniciativa_check;
ALTER TABLE ml.mensagens ADD CONSTRAINT mensagens_iniciativa_check CHECK (iniciativa IN ('cobranca', 'retomada'));
COMMENT ON COLUMN ml.mensagens.iniciativa IS 'A mensagem por iniciativa dela que não responde a ninguém: a cobrança (trava 85) ou a vez da retomada, da entrada do site e do caso da clínica (DEC-260, DEC-266, DEC-276). Velha, só sai da fila, sem o 21 responder de novo (DEC-277). Vazia na resposta, no lote e no retorno.';
COMMENT ON VIEW consulta.mensagens IS 'As mensagens, sem o texto (trava 122) e só dos contatos da consulta.contatos. direcao: entrada ou saida. iniciativa: o tipo da mensagem por iniciativa dela (cobranca, retomada) ou vazio. e_retorno: é um retorno a quem não respondeu.';
COMMENT ON TABLE ml.esquecidos IS 'Quem foi esquecido, só pelo número embaralhado (ou o resumo do e-mail) e a marca: a sugestão de "mesma pessoa" não o usa, e a volta da cópia do banco o esquece de novo (DEC-331, DEC-625).';
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, e o CRM dela, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer (DEC-170, DEC-181); fica só o número embaralhado em ml.esquecidos. A permanente da marca não encerra quando fica vazia (DEC-387). O registro da consulta livre e o das ordens diretas que citam a pessoa (o nome inteiro ou o primeiro nome) saem junto (travas 119 e 121).';
