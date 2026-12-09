-- 124: toda entrada do site da AVX direto à Maria e os contatos antigos no CRM (DEC-331, trava 108).
-- O que é: a AVX ficou só com o site (decisão do Jean de 08/12/2026), e o n8n da AVX sai do Dokploy. A ficha de contato
-- do site passa a chegar direto à Maria, pelo workflow 95 (um webhook público só para ela, com a proteção que o workflow
-- 10 da AVX tinha). A ficha vira o mesmo evento que o aviso da AVX gerava (o formulario.enviado da marca avx, com a
-- origem "site da AVX"), agora com a base legal do pedido do titular (LGPD, art. 7º, V): ela responde a quem pediu, uma
-- vez, e não prospecta mais para a AVX (a frente da AVX no "bora trabalhar" sai). Nasce desligado: só o touch point
-- avx.site deixa a ficha entrar, e ele liga depois de o site apontar para o endereço novo.
-- Quem usa: o workflow 95 (a ml.site_avx_ficha); o 90 (a ml.api_receber_evento, que agora chama a
-- ml.api_receber_evento_da_marca, com o mesmo texto e o contato antigo da AVX); o 93 (a ml.api_evento_da_pessoa, que guarda o e-mail na AVX); o 21 e o 93 (a
-- ml.gravar_retomada e a ml.vezes_do_caso); o 74 (a ml.bora_trabalhar); o 02 (a ml.limpar_permanente); o
-- 54 e o 93 (o esquecer: a ml.esquecer_contato e a ml.api_esquecer_pessoa).
-- Pode rodar de novo: sim (CREATE OR REPLACE, o touch point por ON CONFLICT, as atualizações só no que ainda falta).
-- O que entra:
-- - ml.api_receber_evento_da_marca: o texto da ml.api_receber_evento do sql/086, com a marca como argumento; a
--   ml.api_receber_evento confere a chave e chama esta (nada muda para quem manda pela chave, menos a importação, em
--   que o telefone que não vira número sai do evento em vez de dar 400);
-- - ml.site_avx_ficha: o touch point avx.site, o tipo formulario.enviado, a base legal do pedido do titular, e a entrada
--   pela de cima, com a marca avx;
-- - ml.api_evento_da_pessoa (sobre a do sql/114): quem só pediu a resposta ganha a vez da ficha do site da AVX, que é a
--   resposta ao pedido; a vez guarda que é um pedido;
-- - ml.gravar_retomada (sobre a do sql/096): a resposta à ficha do site sai como a resposta a um pedido (como a do chat),
--   e não como iniciativa dela, que a trava 95 descartaria;
-- - ml.vezes_do_caso (sobre a do sql/094): a ficha da AVX, uma vez só (a retomada da AVX saiu);
-- - ml.bora_trabalhar (sobre a do sql/107): a cerca recusa a frente da AVX (avx_so_site) e não leva a AVX pela região;
-- - ml.horarios_para_oferecer (sobre a do sql/077): os dois horários da AVX ligam pelo avx.ficha;
-- - ml.api_touch_point (sobre a do sql/074), ml.api_importar_contato e ml.api_resposta_da_importacao (novas): o
--   contato antigo do banco da AVX (o tipo contato.importacao, pelo 90) vai ao CRM na hora, sem mensagem nem aviso de
--   lead; o mesmo telefone, e-mail ou número da AVX junta no contato que já existe; o 200 (gravado true) só sai depois
--   de gravar, e quem saiu, foi esquecido ou está na lista do Jean volta 422;
-- - a coluna email da ml.contatos (só a AVX grava; some no esquecer e no apagar, pelo gatilho contato_sem_email);
-- - a coluna guardar_ate da ml.contatos e a ml.limpar_permanente (sobre a do sql/077): o contato importado fica só pelo
--   prazo que restava no cadastro da AVX (a data original mais 2 anos, a Política da AVX v8) e sai nesse dia, com a
--   pessoa do CRM; o que já venceu não entra; a importação não estende o prazo de ninguém; a ml.limpeza_diaria (sobre a
--   do sql/051) não apaga antes disso a pessoa do CRM do contato importado;
-- - ml.esquecidos (nova): só o hash do número e do e-mail de quem foi esquecido, para recusar a volta dele;
-- - ml.esquecer_contato (sobre a do sql/051) e ml.api_esquecer_pessoa (sobre a do sql/095): o mesmo texto, e antes de
--   apagar guardam o hash na ml.esquecidos;
-- - os dados: o touch point avx.site (desligado); o avx.prospeccao, o avx.retomada e o avx.saida fora do ar
--   (desligados e não construídos); as frentes da AVX fora e as aberturas da AVX fora da cerca; os contatos da
--   prospecção da AVX só respondem; a AVX e a marca de teste mandam o contato.importacao.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- A porta dos eventos, com a marca como argumento ----------
-- O mesmo texto da ml.api_receber_evento do sql/086, só com a marca vinda de quem chama. A de antes passa a ser a chave
-- conferida e esta: o que o negócio manda pela chave continua igual.
CREATE OR REPLACE FUNCTION ml.api_receber_evento_da_marca(p_marca text, p_corpo jsonb, p_tamanho integer, p_telefone_hmac text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text; v_tipo text; v_id uuid; v_hash text; v_ref text; v_tel text; v_tp text; v_ligado boolean;
  v_campo text; e ml.api_eventos; v_res text;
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
      -- Na importação dos contatos antigos da AVX (DEC-331), o telefone que não vira número sai do evento, e o contato
      -- entra pelo e-mail (ou volta 422, sem contato): o contato antigo nunca fica parado num 400.
      IF v_tipo <> 'contato.importacao' THEN
        RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "pessoa.telefone"}');
      END IF;
      p_corpo := p_corpo #- '{pessoa,telefone}';
    ELSE
      v_tel := p_telefone_hmac;
    END IF;
  END IF;
  IF v_tipo = 'pessoa.esquecer' AND v_ref IS NULL AND v_tel IS NULL THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}');
  END IF;
  v_hash := encode(sha256(convert_to(p_corpo::text, 'UTF8')), 'hex');
  -- O reenvio: o mesmo evento com o mesmo conteúdo é recebido de novo sem fazer nada; com outro conteúdo, é erro.
  SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
  IF FOUND THEN
    IF e.conteudo_hash = v_hash THEN
      -- A importação reenviada responde o mesmo que da primeira vez (gravado ou recusado), nunca um ok que não houve.
      IF e.tipo = 'contato.importacao' THEN RETURN ml.api_resposta_da_importacao(e.motivo, v_id::text, true); END IF;
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true));
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O limite por chave: 60 eventos por minuto por marca.
  IF (SELECT count(*) FROM ml.api_eventos WHERE marca = v_marca AND recebido_em > now() - interval '1 minute') >= 60 THEN
    RETURN ml.api_resposta(429, '{"erro": "limite", "tente_depois_min": 1}');
  END IF;
  -- Com o touch point desligado, fica só o id e o tipo: ligar depois não age sobre o que já passou (seção 8.5).
  -- Os eventos da retomada também são guardados inteiros com o <marca>.retomada ligado (DEC-260).
  v_tp := ml.api_touch_point(v_marca, v_tipo);
  v_ligado := CASE WHEN v_tipo IN ('pessoa.esquecer', 'contato.importacao') THEN true
                   ELSE ml.touch_point_ligado(v_tp) OR ml.api_evento_da_retomada(v_marca, v_tipo) END;
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, corpo, estado, motivo)
  VALUES (v_marca, v_id, v_tipo, v_hash,
          CASE WHEN v_ligado THEN v_ref END, CASE WHEN v_ligado THEN v_tel END,
          CASE WHEN v_ligado AND v_tipo <> 'pessoa.esquecer' THEN p_corpo END,
          CASE WHEN v_ligado THEN 'a_trabalhar' ELSE 'guardado' END,
          CASE WHEN v_ligado THEN NULL WHEN v_tp IS NULL THEN 'sem_touch_point' ELSE 'desligado' END)
  ON CONFLICT (marca, evento_id) DO NOTHING;
  IF NOT FOUND THEN
    -- Dois envios do mesmo evento ao mesmo tempo: o segundo confere com o primeiro.
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    IF e.conteudo_hash = v_hash THEN
      -- A importação reenviada responde o mesmo que da primeira vez (gravado ou recusado), nunca um ok que não houve.
      IF e.tipo = 'contato.importacao' THEN RETURN ml.api_resposta_da_importacao(e.motivo, v_id::text, true); END IF;
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true));
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O lead novo (DEC-272, trava 91): o evento de lead vai à fila do aviso ao Jean, mesmo com o touch point da entrada
  -- desligado; o reenvio não chega aqui.
  IF ml.entrada_do_lead(v_marca, v_tipo) IS NOT NULL THEN
    PERFORM ml.anotar_lead_do_evento(v_marca, v_tipo, p_corpo, v_tel, v_ligado);
  END IF;
  -- A importação dos contatos antigos da AVX (DEC-331): vai ao CRM na hora, sem conversa nenhuma, nesta mesma
  -- transação; o 90 só responde depois de o banco gravar, e só o que foi gravado (ou juntado) responde 200: é a
  -- confirmação de recebimento que a AVX conta antes de apagar o banco dela. O evento fica trabalhado e sem o corpo.
  IF v_tipo = 'contato.importacao' THEN
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    v_res := ml.api_importar_contato(e);
    UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = v_res, trabalhado_em = now(), corpo = NULL,
      ref_externa = NULL, telefone_hmac = NULL
    WHERE id = e.id;
    RETURN ml.api_resposta_da_importacao(v_res, v_id::text, false);
  END IF;
  RETURN ml.api_resposta(202, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', false));
END
$fn$;
COMMENT ON FUNCTION ml.api_receber_evento_da_marca(text, jsonb, integer, text) IS 'A entrada de um evento de uma marca (o envelope, o reenvio, o limite, o touch point, o lead novo; o contato antigo da AVX vai ao CRM na hora, com o resultado na resposta): a ml.api_receber_evento, depois de conferir a chave, e a ml.site_avx_ficha, com a marca avx (DEC-256, DEC-272, DEC-331).';
REVOKE ALL ON FUNCTION ml.api_receber_evento_da_marca(text, jsonb, integer, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.api_receber_evento(p_chave_hash text, p_corpo jsonb, p_tamanho integer, p_telefone_hmac text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_marca text;
BEGIN
  v_marca := ml.api_chave(p_chave_hash, 'eventos');
  IF v_marca IS NULL THEN RETURN ml.api_resposta(401, '{"erro": "chave"}'); END IF;
  RETURN ml.api_receber_evento_da_marca(v_marca, p_corpo, p_tamanho, p_telefone_hmac);
END
$fn$;
COMMENT ON FUNCTION ml.api_receber_evento(text, jsonb, integer, text) IS 'Workflow 90: confere a chave do negócio (a marca vem dela, trava 71) e grava o evento pela ml.api_receber_evento_da_marca (DEC-256, DEC-331).';
REVOKE ALL ON FUNCTION ml.api_receber_evento(text, jsonb, integer, text) FROM PUBLIC;

-- ---------- A ficha do site da AVX (o workflow 95) ----------
CREATE OR REPLACE FUNCTION ml.site_avx_ficha(p_corpo jsonb, p_tamanho integer, p_telefone_hmac text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ligado boolean;
BEGIN
  -- Só com o touch point avx.site ligado (DEC-331, trava 108): desligado, nada entra no banco: o 95 manda a
  -- ficha ao Jean por e-mail e responde ok ao site.
  -- O "parar tudo" e o avx.tudo não fecham a porta: a ficha entra, e o que sai dela segue as travas de sempre.
  SELECT t.ligado AND t.construido INTO v_ligado FROM ml.touch_points t WHERE t.nome = 'avx.site';
  IF NOT COALESCE(v_ligado, false) THEN RETURN ml.api_resposta(503, '{"erro": "desligado"}'); END IF;
  IF jsonb_typeof(p_corpo) IS DISTINCT FROM 'object' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "corpo"}'); END IF;
  -- Só a ficha: o tipo e a base legal do pedido do titular (LGPD, art. 7º, V) são fixos aqui, seja o que for que veio.
  IF p_corpo->>'tipo' IS DISTINCT FROM 'formulario.enviado' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tipo"}'); END IF;
  IF jsonb_typeof(p_corpo->'consentimento') IS DISTINCT FROM 'object'
     OR p_corpo->'consentimento'->>'base_legal' IS DISTINCT FROM 'pedido_do_titular' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "consentimento"}');
  END IF;
  RETURN ml.api_receber_evento_da_marca('avx', p_corpo, p_tamanho, p_telefone_hmac);
END
$fn$;
COMMENT ON FUNCTION ml.site_avx_ficha(jsonb, integer, text) IS 'Workflow 95: a ficha do site da AVX direto à Maria, só com o touch point avx.site ligado; o formulario.enviado da marca avx com a base legal do pedido do titular, pela mesma entrada dos eventos (DEC-331, trava 108).';
REVOKE ALL ON FUNCTION ml.site_avx_ficha(jsonb, integer, text) FROM PUBLIC;

-- ---------- A importação dos contatos antigos da AVX: só no CRM, sem conversa nenhuma (DEC-331) ----------
-- Antes de o n8n da AVX sair, os contatos antigos do banco avx chegam pelo aviso de hoje (o workflow 11 da AVX, pela
-- chave dos eventos), um a um, com o tipo contato.importacao, a origem "site da AVX" e a data original. Ela grava cada
-- um no CRM e não manda nada: são antigos, e a regra de não incomodar vale (trava 108). O 90 só responde 200 depois de
-- gravar (a confirmação de recebimento que a AVX conta antes de apagar o banco dela); o que ela recusa volta 422, com o
-- motivo.
-- O touch point de cada tipo (a do sql/074, com o contato.importacao): nenhum, como o pessoa.esquecer. A importação só
-- grava no CRM, nunca manda nada, e quem liga o envio é o banco da AVX (o PR de lá).
CREATE OR REPLACE FUNCTION ml.api_touch_point(p_marca text, p_tipo text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_tipo IN ('pessoa.esquecer', 'contato.importacao') THEN NULL
    WHEN p_marca = 'teste' THEN 'teste.eventos'
    WHEN p_tipo = 'mensagem.pedido' THEN p_marca || '.mensagem_pedido'
    WHEN p_marca = 'avx' THEN CASE p_tipo WHEN 'formulario.enviado' THEN 'avx.ficha' WHEN 'orcamento.pedido' THEN 'avx.orcamento_fornecedores' END
    WHEN p_marca = 'rxsync' THEN CASE p_tipo
      WHEN 'ficha.iniciada' THEN 'rxsync.ficha' WHEN 'ficha.concluida' THEN 'rxsync.ficha'
      WHEN 'formulario.enviado' THEN 'rxsync.demonstracao' WHEN 'mini_teste.concluido' THEN 'rxsync.mini_teste'
      WHEN 'chat.iniciado' THEN 'rxsync.chat' WHEN 'onboarding.parado' THEN 'rxsync.onboarding'
      WHEN 'teste.acabando' THEN 'rxsync.teste_acabando' WHEN 'whatsapp.caiu' THEN 'rxsync.whatsapp_caiu'
      WHEN 'whatsapp.voltou' THEN 'rxsync.whatsapp_caiu' WHEN 'cliente.golive' THEN 'rxsync.checkin'
      WHEN 'cliente.cancelamento' THEN 'rxsync.retencao' WHEN 'cliente.parou' THEN 'rxsync.retencao'
      WHEN 'cobranca.atrasada' THEN 'rxsync.cobranca' END
  END;
$fn$;
COMMENT ON FUNCTION ml.api_touch_point(text, text) IS 'O touch point de cada tipo de evento, por marca (seção 8.4 do plano); vazio no pessoa.esquecer, que está sempre ligado, e no contato.importacao da AVX, que só grava no CRM (DEC-331).';
REVOKE ALL ON FUNCTION ml.api_touch_point(text, text) FROM PUBLIC;

-- O e-mail do contato (DEC-331): para juntar a mesma pessoa e para quem só deixou o e-mail. Sai junto com o número, no
-- "esquecer" e no apagar (o gatilho abaixo), seja qual for a função que esquece ou apaga o contato.
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS email text
  CHECK (email ~ '^[a-z0-9._%+-]{1,64}@[a-z0-9-]{1,63}(\.[a-z0-9-]{1,63}){1,4}$' AND length(email) <= 160);
COMMENT ON COLUMN ml.contatos.email IS 'O e-mail, em minúsculas, só dos contatos do site da AVX (a importação e a ficha, DEC-331): junta a mesma pessoa e guarda quem só deixou o e-mail; sai no esquecer e no apagar.';
CREATE INDEX IF NOT EXISTS contatos_email ON ml.contatos (email) WHERE email IS NOT NULL;
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS guardar_ate timestamptz;
COMMENT ON COLUMN ml.contatos.guardar_ate IS 'Só no contato importado do cadastro da AVX (DEC-331, trava 108): o fim do prazo que restava lá (a data original mais 2 anos, a Política da AVX v8); sem conversa com ela, a ml.limpar_permanente apaga o contato (e a pessoa do CRM) nesse dia, e nunca guarda mais que isso; se a pessoa voltar a conversar, vale o prazo da missão permanente.';

CREATE OR REPLACE FUNCTION ml.contato_sem_email()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.esquecido_em IS NOT NULL OR NEW.apagado_em IS NOT NULL THEN NEW.email := NULL; END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.contato_sem_email() IS 'O e-mail sai com o número: o contato esquecido ou apagado fica sem e-mail (DEC-331).';
REVOKE ALL ON FUNCTION ml.contato_sem_email() FROM PUBLIC;
DROP TRIGGER IF EXISTS contato_sem_email ON ml.contatos;
CREATE TRIGGER contato_sem_email BEFORE UPDATE OF esquecido_em, apagado_em, email ON ml.contatos
  FOR EACH ROW EXECUTE FUNCTION ml.contato_sem_email();

-- Quem foi esquecido (o 54 e o pessoa.esquecer de um negócio, DEC-142, DEC-256): o "esquecer" apaga o contato
-- inteiro, e fica só o número embaralhado (e o do e-mail), como no "pare" (trava 1), para a importação dos contatos
-- antigos da AVX nunca trazer a pessoa de volta (DEC-331). Nada mais: nem nome, nem número, nem data da conversa.
CREATE TABLE IF NOT EXISTS ml.esquecidos (
  numero_hmac text        NOT NULL CHECK (numero_hmac ~ '^[0-9a-f]{64}$'),
  marca       text        NOT NULL DEFAULT 'todas' CHECK (marca ~ '^[a-z0-9_]{1,30}$'),
  em          timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (numero_hmac, marca)
);
COMMENT ON TABLE  ml.esquecidos IS 'Quem foi esquecido, só pelo número embaralhado (ou o resumo do e-mail): a importação dos contatos antigos da AVX recusa (DEC-331, trava 108).';
COMMENT ON COLUMN ml.esquecidos.numero_hmac IS 'O número embaralhado (trava 1), ou o resumo do e-mail de quem só tinha o e-mail (ml.marca_do_email).';
COMMENT ON COLUMN ml.esquecidos.marca IS 'todas (o "esquecer" do Jean, o 54) ou a marca que pediu (o pessoa.esquecer de um negócio).';
COMMENT ON COLUMN ml.esquecidos.em IS 'Quando foi esquecido.';

-- O e-mail que vem num evento: em minúsculas, sem espaço, e só o que tem a forma de um e-mail.
CREATE OR REPLACE FUNCTION ml.email_do_evento(p_corpo jsonb)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN jsonb_typeof(p_corpo->'pessoa') = 'object'
                   AND lower(btrim(COALESCE(p_corpo->'pessoa'->>'email', ''))) ~ '^[a-z0-9._%+-]{1,64}@[a-z0-9-]{1,63}(\.[a-z0-9-]{1,63}){1,4}$'
                   AND length(btrim(p_corpo->'pessoa'->>'email')) <= 160
              THEN lower(btrim(p_corpo->'pessoa'->>'email')) END;
$fn$;
COMMENT ON FUNCTION ml.email_do_evento(jsonb) IS 'O e-mail da pessoa de um evento, normalizado; vazio se não tiver a forma de um e-mail (DEC-331).';
REVOKE ALL ON FUNCTION ml.email_do_evento(jsonb) FROM PUBLIC;

-- O identificador de quem só deixou o e-mail: o CRM é pelo número embaralhado, e quem não tem número entra pelo resumo
-- do e-mail, com o prefixo "email:", que nunca coincide com o de um telefone.
CREATE OR REPLACE FUNCTION ml.marca_do_email(p_email text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_email IS NOT NULL THEN encode(sha256(convert_to('email:' || p_email, 'UTF8')), 'hex') END;
$fn$;
COMMENT ON FUNCTION ml.marca_do_email(text) IS 'O identificador no CRM de quem só deixou o e-mail (o resumo de "email:" e o e-mail; DEC-331).';
REVOKE ALL ON FUNCTION ml.marca_do_email(text) FROM PUBLIC;

-- A importação: entra no CRM da Maria (o contato da AVX na missão permanente, e a pessoa pelo gatilho do CRM), com a
-- origem "site da AVX" e a data original, só para responder (nada sai por iniciativa dela, trava 95) e sem o aviso de
-- lead novo ao Jean.
-- Uma pessoa, um registro: o mesmo telefone, o mesmo e-mail ou a mesma referência da AVX (o número do contato de lá)
-- juntam no contato da AVX que já existe, que ganha só a origem (e o e-mail, se faltava). Quem só deixou o e-mail entra
-- sem número (nunca recebe mensagem), pelo e-mail.
-- Quem saiu (o "pare", a saída da conversa), quem foi esquecido e quem está na lista do Jean nunca voltam (trava 1): a
-- AVX não os manda, mas, se chegarem, ela recusa.
-- O prazo (a Política da AVX v8, seção 7): o contato fica só pelo prazo que ainda restava no cadastro da AVX, contado
-- da data original (o último contato ou a última proposta: 2 anos), e nunca mais que isso; o que já venceu não entra.
-- Se a pessoa voltar a conversar, vale o prazo da missão permanente (a ml.limpar_permanente).
CREATE OR REPLACE FUNCTION ml.api_importar_contato(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_num text; v_tel text; v_email text; v_hs text[]; v_nome text; v_quando timestamptz;
  v_cons boolean; v_versao text; v_base text; v_data text; v_utm text; v_juntou boolean; v_ate timestamptz;
BEGIN
  IF e.marca = 'teste' THEN RETURN 'registrado'; END IF;
  IF e.marca <> 'avx' THEN RETURN 'sem_trabalho_construido'; END IF;
  IF e.telefone_hmac IS NOT NULL AND COALESCE(e.corpo->'pessoa'->>'telefone', '') <> '' THEN
    v_num := ml.normalizar_numero(e.corpo->'pessoa'->>'telefone');
    IF v_num IS NOT NULL THEN v_tel := e.telefone_hmac; END IF;
  END IF;
  v_email := ml.email_do_evento(e.corpo);
  v_hs := array_remove(ARRAY[v_tel, ml.marca_do_email(v_email)], NULL);
  IF cardinality(v_hs) = 0 THEN RETURN 'sem_contato'; END IF;
  -- Quem foi esquecido, quem saiu e a lista do Jean: recusados (a AVX não os manda).
  IF EXISTS (SELECT 1 FROM ml.esquecidos q WHERE q.numero_hmac = ANY (v_hs) AND q.marca IN ('todas', 'avx'))
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = ANY (v_hs) AND x.esquecido_em IS NOT NULL) THEN RETURN 'esquecido'; END IF;
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = ANY (v_hs))
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = ANY (v_hs) AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n2 WHERE n2.numero_hmac = ANY (v_hs)) THEN RETURN 'nao_responder'; END IF;
  -- A data original: o ocorrido_em (já conferido na entrada); nunca depois do recebimento.
  BEGIN
    v_quando := LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em);
  EXCEPTION WHEN others THEN
    v_quando := e.recebido_em;
  END;
  v_data := to_char(v_quando AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY');
  -- O prazo que restava no cadastro da AVX (2 anos da data original): vencido, não entra.
  v_ate := v_quando + interval '2 years';
  IF v_ate <= now() THEN RETURN 'prazo_vencido'; END IF;
  v_cons := COALESCE(e.corpo->'consentimento'->>'whatsapp' = 'true', false);
  v_versao := substring(e.corpo->'consentimento'->>'texto_versao' from '^[A-Za-z0-9_.-]{1,30}$');
  v_base := 'pedido do titular (art. 7º, V): pediu contato pelo site da AVX em ' || v_data
            || '; contato antigo do banco da AVX, importado sem conversa (DEC-331)';
  -- A mesma pessoa na AVX (qualquer missão, menos o esquecido e o apagado): o telefone primeiro, depois o e-mail e a
  -- referência da AVX.
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE (x.marca = 'avx' OR mi.negocio = 'avx' OR x.negocio_interesse = 'avx')
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND (x.numero_hmac = ANY (v_hs) OR (v_email IS NOT NULL AND x.email = v_email)
         OR (e.ref_externa IS NOT NULL AND x.marca = 'avx' AND x.ref_externa = e.ref_externa))
  ORDER BY (x.numero_hmac IS NOT DISTINCT FROM v_tel) DESC, (x.email IS NOT DISTINCT FROM v_email) DESC, x.ativo DESC, x.id DESC
  LIMIT 1 FOR UPDATE OF x;
  v_juntou := FOUND;
  IF v_juntou THEN
    -- Achou pelo e-mail ou pela referência: quem saiu, foi esquecido ou está na lista do Jean pelo número do contato
    -- achado também é recusado (nada é gravado).
    IF k.estado = 'saiu' OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) THEN RETURN 'saiu'; END IF;
    IF EXISTS (SELECT 1 FROM ml.esquecidos q WHERE q.numero_hmac = k.numero_hmac AND q.marca IN ('todas', 'avx')) THEN RETURN 'esquecido'; END IF;
    IF EXISTS (SELECT 1 FROM ml.nao_responder n2 WHERE n2.numero_hmac = k.numero_hmac) THEN RETURN 'nao_responder'; END IF;
    -- O contato que só tinha o e-mail ganha o telefone que chegou (e a pessoa do CRM passa a ser a do número): o
    -- telefone nunca se perde ao juntar.
    IF k.numero IS NULL AND v_tel IS NOT NULL AND k.numero_hmac IS DISTINCT FROM v_tel THEN
      IF EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.numero_hmac = v_tel) THEN
        UPDATE ml.contatos SET pessoa_id = (SELECT p.id FROM ml.pessoas p WHERE p.numero_hmac = v_tel) WHERE id = k.id;
        DELETE FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac
          AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id);
      ELSE
        UPDATE ml.pessoas SET numero_hmac = v_tel WHERE numero_hmac = k.numero_hmac;
      END IF;
      UPDATE ml.contatos SET numero = v_num, numero_hmac = v_tel,
        ativo = NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = v_tel AND x.ativo),
        origem_detalhe = left(replace(origem_detalhe, ', só com o e-mail', ''), 500)
      WHERE id = k.id;
    END IF;
    -- O prazo: o contato que já era importado fica até o fim do prazo mais longo dos dois; o que já estava com ela
    -- (a ficha, uma conversa) segue o prazo dele, e a importação não o estende.
    UPDATE ml.contatos SET email = COALESCE(email, v_email), ref_externa = COALESCE(ref_externa, e.ref_externa),
      guardar_ate = CASE WHEN guardar_ate IS NOT NULL THEN GREATEST(guardar_ate, v_ate) END
    WHERE id = k.id;
  ELSE
    v_nome := COALESCE(NULLIF(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 200), ''), 'Quem pediu contato pelo site da AVX');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, email, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio, so_responder, guardar_ate)
    VALUES (ml.missao_permanente('avx'), 'pessoa', left(v_nome, 200), CASE WHEN v_tel IS NOT NULL THEN v_num END, v_hs[1], v_email, 'site',
            left('O site da AVX, contato de ' || v_data || ' (importado do banco da AVX, sem conversa'
                 || CASE WHEN v_tel IS NULL THEN ', só com o e-mail' ELSE '' END || ')', 500),
            left(v_base, 500), 'a_contatar',
            v_tel IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = v_tel AND x.ativo),
            e.ref_externa, 'avx', 3, true, v_ate)
    RETURNING * INTO k;
  END IF;
  v_utm := NULLIF(concat_ws(' ', e.corpo->'origem'->>'utm_source', e.corpo->'origem'->>'utm_medium', e.corpo->'origem'->>'utm_campaign'), '');
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, pagina, utm, consentimento, texto_versao, base_legal, em)
  VALUES (k.id, 'avx', 'contato.importacao', substring(lower(e.corpo->'origem'->>'canal') from '^[a-z0-9_-]{1,30}$'),
          left(regexp_replace(COALESCE(e.corpo->'origem'->>'pagina', ''), '[^A-Za-z0-9/._-]', '', 'g'), 120),
          left(regexp_replace(v_utm, '[^A-Za-z0-9 ._-]', '', 'g'), 200), v_cons, v_versao, left(v_base, 300), e.recebido_em);
  RETURN CASE WHEN v_juntou THEN 'juntado' ELSE 'gravado' END;
END
$fn$;
COMMENT ON FUNCTION ml.api_importar_contato(ml.api_eventos) IS 'A importação dos contatos antigos da AVX (o 90, na hora, contato.importacao): entra no CRM sem conversa, com a origem "site da AVX" e a data original, e fica só pelo prazo que restava no cadastro da AVX (a data original mais 2 anos, o guardar_ate; o vencido não entra), só para responder e sem aviso de lead novo; o mesmo telefone, e-mail ou referência junta no contato que já existe; quem só deixou o e-mail entra sem número; quem saiu, foi esquecido ou está na lista do Jean é recusado (DEC-331, trava 108).';
REVOKE ALL ON FUNCTION ml.api_importar_contato(ml.api_eventos) FROM PUBLIC;

-- A resposta da importação: 200 só para o que foi gravado ou juntado (o "ok" que a AVX conta como recebido); o que ela
-- recusa volta 422, com o motivo, e a AVX não conta como entregue. O reenvio responde o mesmo que da primeira vez.
CREATE OR REPLACE FUNCTION ml.api_resposta_da_importacao(p_res text, p_id text, p_duplicado boolean)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_res IN ('gravado', 'juntado', 'registrado')
              THEN ml.api_resposta(200, jsonb_build_object('recebido', true, 'gravado', true, 'evento_id', p_id,
                                                           'duplicado', p_duplicado, 'resultado', p_res))
              ELSE ml.api_resposta(422, jsonb_build_object('erro', 'recusado', 'motivo', COALESCE(p_res, 'sem_resultado'),
                                                           'evento_id', p_id, 'duplicado', p_duplicado)) END;
$fn$;
COMMENT ON FUNCTION ml.api_resposta_da_importacao(text, text, boolean) IS 'A resposta do 90 à importação: 200 com "gravado" só depois de gravar ou juntar no CRM; 422 com o motivo no que ela recusa (DEC-331).';
REVOKE ALL ON FUNCTION ml.api_resposta_da_importacao(text, text, boolean) FROM PUBLIC;

-- ---------- A pessoa da ficha: a vez de quem só pediu a resposta (sobre a do sql/114) ----------
CREATE OR REPLACE FUNCTION ml.api_evento_da_pessoa(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_missao bigint; v_papel smallint; v_tel text; v_num text; v_nome text; v_cons boolean; v_versao text;
  v_base text; v_marca_nome text; v_pedido boolean; n integer; v_utm text; v_quando timestamptz; v_retomada bigint;
  v_ja boolean := false; v_achou boolean;
BEGIN
  IF e.marca NOT IN ('rxsync', 'avx') THEN RETURN 'sem_trabalho_construido'; END IF;
  v_marca_nome := (SELECT m.nome FROM ml.marcas m WHERE m.marca = e.marca);
  IF e.tipo = 'ficha.concluida' THEN
    SELECT COALESCE(sum(ml.parar_retomada(x.id, 'concluiu')), 0) INTO n FROM ml.contatos x
    WHERE x.marca = e.marca AND ((e.ref_externa IS NOT NULL AND x.ref_externa = e.ref_externa) OR (e.telefone_hmac IS NOT NULL AND x.numero_hmac = e.telefone_hmac));
    -- Sem o rxsync.ficha ligado (e sempre na AVX), a ficha concluída só para a retomada; com ele, segue para as boas-vindas (DEC-276).
    IF e.marca <> 'rxsync' OR NOT ml.touch_point_ligado(ml.touch_point_da_retomada(e.marca, e.tipo)) THEN
      RETURN CASE WHEN n > 0 THEN 'retomada_parada' ELSE 'sem_retomada' END;
    END IF;
  END IF;
  -- Com o <marca>.retomada desligado, nada muda: nem a passagem de papel, nem a origem, nem o contato novo.
  IF NOT ml.touch_point_ligado(ml.touch_point_da_retomada(e.marca, e.tipo)) THEN RETURN 'retomada_desligada'; END IF;
  v_tel := e.corpo->'pessoa'->>'telefone';
  IF e.telefone_hmac IS NULL OR COALESCE(v_tel, '') = '' THEN RETURN 'sem_telefone'; END IF;
  -- O "pare" vale para todas as marcas, para sempre (trava 1), e a lista do Jean também.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = e.telefone_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n2 WHERE n2.numero_hmac = e.telefone_hmac) THEN RETURN 'nao_responder'; END IF;
  v_num := ml.normalizar_numero(v_tel);
  IF v_num IS NULL THEN RETURN 'sem_telefone'; END IF;
  v_papel := CASE e.marca WHEN 'rxsync' THEN 2 ELSE 3 END;
  -- Quando o evento aconteceu (DEC-315): o mais antigo entre o ocorrido_em e o recebimento; a data que não existe (um
  -- evento guardado antes da conferência da data) vira a hora do recebimento e nunca trava a fila.
  BEGIN
    v_quando := LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em);
  EXCEPTION WHEN others THEN
    v_quando := NULL;
  END;
  v_quando := COALESCE(v_quando, e.recebido_em, now());
  -- O pedido do titular (LGPD, art. 7º, V; DEC-312): o chat do site sem a caixa manda a base legal. Não é
  -- consentimento: a caixa fica falsa, e o contato novo só recebe a resposta ao pedido (trava 95). Sem o campo (os
  -- eventos de antes), tudo segue como era.
  v_pedido := COALESCE(jsonb_typeof(e.corpo->'consentimento') = 'object' AND e.corpo->'consentimento'->>'base_legal' = 'pedido_do_titular', false);
  v_cons := NOT v_pedido AND COALESCE((e.corpo->'consentimento'->>'whatsapp')::boolean, false);
  v_versao := substring(e.corpo->'consentimento'->>'texto_versao' from '^[A-Za-z0-9_.-]{1,30}$');
  v_base := CASE WHEN v_pedido THEN 'pedido do titular (art. 7º, V): procedimentos preliminares a contrato; pediu a resposta pelo '
                                    || CASE WHEN e.tipo = 'chat.iniciado' THEN 'chat' ELSE 'site' END
                                    || ' da ' || v_marca_nome || COALESCE(' (texto ' || v_versao || ')', '')
                 WHEN v_cons THEN 'consentimento: a caixa do WhatsApp no site da ' || v_marca_nome || COALESCE(' (texto ' || v_versao || ')', '')
                 ELSE 'legítimo interesse: deixou o telefone no site da ' || v_marca_nome || ' para ser atendido (DEC-247)' END;
  -- A mesma pessoa na mesma marca (trava 73): o contato que existe numa missão aberta da marca, a em andamento e o
  -- ativo primeiro. A marca do contato, o negócio da missão do Jean ou o negócio da indicação contam (DEC-315): a pessoa
  -- que o Jean pôs numa missão da marca, mesmo pausada, segue nela, sem contato novo. Quem só existe numa missão encerrada ganha um contato
  -- novo na missão permanente (a conversa antiga fica no histórico da marca, e a limpeza dela segue a missão de antes),
  -- menos quem trocou mensagem nos últimos 7 dias: esse fica no contato da conversa, sem contato novo (abaixo).
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE (x.marca = e.marca OR mi.negocio = e.marca OR x.negocio_interesse = e.marca) AND x.numero_hmac = e.telefone_hmac AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND (mi.estado = 'em_andamento' OR (NOT mi.permanente AND mi.estado IN ('aguardando', 'pausada', 'parecer_pronto')))
  ORDER BY (mi.estado = 'em_andamento') DESC, (x.marca = e.marca) DESC, x.ativo DESC, x.id DESC LIMIT 1 FOR UPDATE OF x;
  v_achou := FOUND;
  IF v_achou THEN
    -- O lead da prospecção (papel 4) passa ao papel da marca, na mesma conversa.
    IF k.papel_negocio = 4 THEN
      UPDATE ml.contatos SET papel_negocio = v_papel WHERE id = k.id;
      INSERT INTO ml.passagens_de_papel (contato_id, marca, de, para) VALUES (k.id, e.marca, 4, v_papel);
    END IF;
    IF k.ref_externa IS NULL AND e.ref_externa IS NOT NULL THEN UPDATE ml.contatos SET ref_externa = e.ref_externa WHERE id = k.id; END IF;
    -- Quem só pediu a resposta e agora marca a caixa do WhatsApp num formulário do site pediu ele mesmo para ser
    -- procurado: a base legal passa a ser o consentimento, e a iniciativa dela volta, em todos os contatos da marca com
    -- o número (DEC-312).
    IF v_cons AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.marca = e.marca AND x.numero_hmac = e.telefone_hmac AND x.so_responder) THEN
      UPDATE ml.contatos SET so_responder = false WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND so_responder;
      UPDATE ml.contatos SET base_legal = left(v_base, 500) WHERE id = k.id RETURNING * INTO k;
    END IF;
  ELSE
    -- Quem conversou com ela nos últimos 7 dias numa missão da marca já encerrada (DEC-315, trava 97): o evento só junta
    -- a origem ao contato dessa conversa, sem contato novo nem missão permanente. O chat é a resposta a um pedido e segue.
    IF e.tipo <> 'chat.iniciado' THEN
      SELECT x.* INTO k FROM ml.mensagens m JOIN ml.contatos x ON x.id = m.contato_id JOIN ml.missoes mi ON mi.id = x.missao_id
      WHERE x.numero_hmac = e.telefone_hmac AND (x.marca = e.marca OR mi.negocio = e.marca OR x.negocio_interesse = e.marca)
        AND m.criada_em > now() - interval '7 days' AND (m.direcao = 'entrada' OR m.estado IN ('na_fila', 'enviada'))
        AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
      ORDER BY m.criada_em DESC, x.id DESC LIMIT 1;
      v_ja := FOUND;
    END IF;
  END IF;
  IF NOT v_achou AND NOT v_ja THEN
    v_missao := ml.missao_permanente(e.marca);
    v_nome := COALESCE(NULLIF(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 200), ''), 'Quem deixou o telefone no site da ' || v_marca_nome);
    -- Um número fica numa conversa ativa só (DEC-031): quem conversa noutra marca ganha o contato desta, que espera.
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio, so_responder)
    VALUES (v_missao, 'pessoa', left(v_nome, 200), v_num, e.telefone_hmac, 'site',
            left('O site da ' || v_marca_nome || ', pelo evento ' || e.tipo || ' de ' || to_char(e.recebido_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'), 500),
            v_base, 'a_contatar', NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.ativo),
            e.ref_externa, e.marca, v_papel, v_pedido)
    RETURNING * INTO k;
  END IF;
  -- O e-mail da ficha da AVX fica no contato (DEC-331): é por ele, e pelo telefone, que a importação dos contatos
  -- antigos junta a mesma pessoa.
  IF e.marca = 'avx' THEN
    UPDATE ml.contatos SET email = COALESCE(email, ml.email_do_evento(e.corpo)) WHERE id = k.id AND email IS NULL;
  END IF;
  v_utm := NULLIF(concat_ws(' ', e.corpo->'origem'->>'utm_source', e.corpo->'origem'->>'utm_medium', e.corpo->'origem'->>'utm_campaign'), '');
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, pagina, utm, consentimento, texto_versao, base_legal)
  VALUES (k.id, e.marca, e.tipo, substring(lower(e.corpo->'origem'->>'canal') from '^[a-z0-9_-]{1,30}$'),
          left(regexp_replace(COALESCE(e.corpo->'origem'->>'pagina', ''), '[^A-Za-z0-9/._-]', '', 'g'), 120),
          left(regexp_replace(v_utm, '[^A-Za-z0-9 ._-]', '', 'g'), 200), v_cons, v_versao, left(v_base, 300));
  IF v_ja THEN RETURN 'ja_em_conversa'; END IF;
  -- Quem só pediu a resposta não ganha a vez de outra entrada (a retomada, as boas-vindas), que é iniciativa dela; a
  -- vez do chat é a resposta ao pedido e abre (trava 95).
  -- O cadastro concluído (a ficha.concluida) é a própria pessoa entrando no contrato: solta, como a caixa, e as boas-
  -- vindas saem.
  IF k.so_responder AND e.tipo = 'ficha.concluida' THEN
    UPDATE ml.contatos SET so_responder = false WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND so_responder;
    SELECT * INTO k FROM ml.contatos WHERE id = k.id;
  END IF;
  -- A ficha do site da AVX (DEC-331, trava 108) é um pedido da própria pessoa: a vez dela é a resposta, como a do chat.
  IF k.so_responder AND e.tipo <> 'chat.iniciado' AND NOT (e.marca = 'avx' AND e.tipo = 'formulario.enviado' AND v_pedido) THEN
    RETURN 'pessoa_registrada';
  END IF;
  -- O evento atrasado (DEC-315, trava 97): com mais de 72 horas, só entra no contato e na origem; nada sai por
  -- iniciativa dela, nem o chat, nem a retomada, nem as boas-vindas.
  IF v_quando < now() - interval '72 hours' THEN RETURN 'evento_antigo'; END IF;
  -- Quem já conversa com ela na marca (a missão do Jean aberta, ou uma mensagem nos últimos 7 dias) não ganha vez nova:
  -- o evento só junta a origem ao contato, e o aviso do lead (o 90) conta ao Jean. O chat é a resposta a um pedido e
  -- segue.
  IF e.tipo <> 'chat.iniciado' AND ml.em_conversa_na_marca(e.marca, e.telefone_hmac) THEN RETURN 'ja_em_conversa'; END IF;
  IF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado') AND ml.touch_point_ligado(ml.touch_point_da_retomada(e.marca, e.tipo)) THEN
    v_retomada := ml.abrir_retomada(k.id, e.tipo, v_quando);
    IF v_retomada IS NOT NULL THEN
      -- A ficha da AVX (concierge, DEC-267): só a cidade, numa frase curta, para ela não perguntar de novo.
      IF e.marca = 'avx' AND e.tipo = 'formulario.enviado' THEN
        -- O pedido pela ficha do site (DEC-331): a vez é a resposta a ele, uma vez só (a ml.gravar_retomada).
        UPDATE ml.retomadas SET detalhe = jsonb_strip_nulls(jsonb_build_object('cidade',
          NULLIF(btrim(left(regexp_replace(ml.frase_limpa(e.corpo->'pessoa'->>'cidade', 80), '[^[:alpha:] .()/-]', '', 'g'), 60)), ''),
          'pedido', CASE WHEN v_pedido THEN true END))
        WHERE id = v_retomada;
      END IF;
      -- O chat do site (DEC-284): só a dúvida, numa linha, sem e-mail nem número longo, até 1.000 letras. Ela fica só aqui,
      -- e sai do detalhe quando a vez acaba (ml.gravar_retomada e ml.chats_a_fazer).
      IF e.tipo = 'chat.iniciado' THEN
        UPDATE ml.retomadas SET detalhe = jsonb_strip_nulls(jsonb_build_object('duvida',
          ml.frase_limpa(CASE WHEN jsonb_typeof(e.corpo->'dados') = 'object' THEN e.corpo->'dados'->>'duvida' END, 1000)))
        WHERE id = v_retomada;
        RETURN 'chat_aberto';
      END IF;
      RETURN CASE WHEN e.tipo = 'ficha.concluida' THEN 'boas_vindas_abertas' ELSE 'retomada_aberta' END;
    END IF;
  END IF;
  RETURN 'pessoa_registrada';
END
$fn$;
COMMENT ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) IS 'Workflow 93: a pessoa que deixou o telefone no site entra no contato da marca (o mesmo número é a mesma pessoa, trava 73) ou na missão permanente, com a origem; com o touch point da vez ligado (o avx.ficha no formulário da AVX, DEC-267; o da entrada no RXSync, DEC-276; o rxsync.chat no chat, com a dúvida, DEC-284), abre a vez; o pedido do titular (o chat sem a caixa) grava a base legal do art. 7º, V, e o contato novo só recebe a resposta (DEC-312, trava 95); a ficha concluída para a retomada (DEC-260) e, com o rxsync.ficha ligado, abre as boas-vindas (DEC-276); o evento com mais de 72 horas e o de quem já conversa com ela na marca (a missão do Jean com o negócio da marca conta) só juntam a origem ao contato (DEC-315, trava 97); a ficha do site da AVX, um pedido da própria pessoa, abre a vez dela, que é a resposta, uma vez só (DEC-331, trava 108).';
REVOKE ALL ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) FROM PUBLIC;

-- ---------- A vez: a resposta à ficha sai como a resposta a um pedido (sobre a do sql/096) ----------
CREATE OR REPLACE FUNCTION ml.gravar_retomada(p_retomada bigint, p_texto text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), ''); v_fila bigint; v_chat boolean; v_jean boolean; v_espera text; v_pedido boolean;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  v_chat := r.gatilho = 'chat.iniciado';
  -- A resposta à ficha do site da AVX (DEC-331, trava 108): a pessoa pediu; sai uma vez, como a resposta do chat.
  v_pedido := v_chat OR (r.marca = 'avx' AND r.gatilho = 'formulario.enviado' AND COALESCE(r.detalhe->>'pedido', '') = 'true');
  -- A resposta deste chat já entrou (um 21 atrasado e a volta, ao mesmo tempo): nada entra de novo (DEC-287).
  IF v_pedido AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_saiu');
  END IF;
  IF NOT ml.retomada_vale(p_retomada) THEN
    -- A vez já não vale: a dúvida sai.
    IF v_chat AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale');
  END IF;
  -- Quando ela não sabe, a resposta depende do Jean (ele já tem a dúvida pelo aviso do lead novo). A primeira mensagem
  -- vem de um número que a pessoa não conhece: a apresentação fixa e a espera curta (a fixa, se já saiu uma hoje).
  v_jean := v_chat AND lower(btrim(COALESCE(p_estado, ''))) = 'precisa_do_jean';
  IF v_jean THEN
    v_espera := COALESCE(NULLIF(ml.espera_curta(r.contato_id), ''), 'vou confirmar isso e já te falo');
    v_texto := 'Oi, aqui é a Maria, da RXSync, sobre a sua dúvida no chat do site. '
            || upper(left(v_espera, 1)) || substr(v_espera, 2) || '.';
  END IF;
  -- Longa demais: nada entra e a dúvida fica, para a vez voltar (DEC-287).
  IF length(v_texto) > 1500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- Ela respondeu (ou não valia escrever): a dúvida sai, e fica só o que ela respondeu na conversa. Quando ela não
  -- sabe, a dúvida fica até 7 dias (DEC-287).
  IF v_chat AND NOT v_jean AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
  IF v_texto IS NULL THEN RETURN jsonb_build_object('ok', true, 'na_fila', NULL); END IF;
  v_fila := ml.enfileirar_resposta(r.contato_id, v_texto, 'texto');
  IF v_pedido THEN
    PERFORM ml.marcar_chamada(v_fila, r.evento_em);
  ELSE
    PERFORM ml.marcar_iniciativa(v_fila, 'retomada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'na_fila', v_fila, 'missao_id', (SELECT k.missao_id FROM ml.contatos k WHERE k.id = r.contato_id));
END
$fn$;
COMMENT ON FUNCTION ml.gravar_retomada(bigint, text, text) IS 'Workflow 21, no modo "retomada": o contato na fila, que sai pelas travas de sempre; vazio conta como feito (DEC-260); a mensagem vai marcada como iniciativa (DEC-277), menos a resposta ao chat do site, que leva a hora do pedido e, quando ela não sabe, é a apresentação fixa com a espera curta (DEC-284). No chat, a resposta entra uma vez só (ja_saiu), e a dúvida sai quando ela responde e fica quando ela não sabe ou quando a resposta veio longa demais (DEC-287). A resposta à ficha do site da AVX também sai como a resposta a um pedido, uma vez (DEC-331, trava 108).';
REVOKE ALL ON FUNCTION ml.gravar_retomada(bigint, text, text) FROM PUBLIC;

-- ---------- Quantas vezes: a ficha da AVX, uma (sobre a do sql/094) ----------
CREATE OR REPLACE FUNCTION ml.vezes_do_caso(p_marca text, p_gatilho text)
RETURNS smallint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A ficha do site da AVX: uma vez só, a resposta a quem pediu (DEC-331, trava 108); a retomada da AVX saiu.
  SELECT CASE WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado' THEN 1::smallint
              -- As boas-vindas do RXSync: uma vez só (DEC-276).
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.concluida' THEN 1::smallint
              -- O chat do site: uma vez só, a resposta à dúvida (DEC-284); a conversa segue pelo 21, como as outras.
              WHEN p_marca = 'rxsync' AND p_gatilho = 'chat.iniciado' THEN 1::smallint
              -- As entradas do RXSync, como a ficha da AVX: a 1ª pela entrada; a 2ª e a 3ª com o rxsync.retomada.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido')
              THEN (CASE WHEN ml.touch_point_ligado('rxsync.retomada') THEN 3 ELSE 1 END)::smallint
              ELSE ml.vezes_do_caso(p_gatilho) END;
$fn$;
COMMENT ON FUNCTION ml.vezes_do_caso(text, text) IS 'Quantas vezes a vez pode escrever, pela marca: na ficha da AVX, 1 (o concierge, DEC-267; a retomada da AVX saiu, DEC-331); nas entradas do RXSync, 1 ou 3 com o rxsync.retomada, e 1 nas boas-vindas (DEC-276) e no chat (DEC-284); o resto, pelo gatilho.';
REVOKE ALL ON FUNCTION ml.vezes_do_caso(text, text) FROM PUBLIC;

-- ---------- O "bora trabalhar" sem a AVX (sobre a do sql/107) ----------
CREATE OR REPLACE FUNCTION ml.bora_trabalhar(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao text := COALESCE(p->>'acao', '');
  v_cmd  text := CASE WHEN p->>'acao' = 'mudar_verba_meta' THEN 'mudar_verba_meta' ELSE 'bora_trabalhar' END;
  c      ml.cerca;
  v      ml.verba;
  ce     jsonb := p->'cerca';
  f      jsonb;
  v_neg  text;
  v_nic  text;
  v_cid  text;
  v_mot  text;
  v_ab   jsonb := '{}';
  v_negs text[] := '{}';
  v_ids  bigint[] := '{}';
  v_id   bigint;
  v_mes  numeric;
  v_dia  numeric;
  v_jan  jsonb;
  a      jsonb;
  v_reg  text;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id FOR UPDATE;
  SELECT * INTO v FROM ml.verba WHERE id;

  IF v_acao = 'ligar' THEN
    IF jsonb_typeof(ce) IS DISTINCT FROM 'object' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta'); END IF;
    -- A região (DEC-304): "Brasil" ou uma UF. Com ela, as frentes do Jean são opcionais e a Diretora escolhe as cidades
    -- e os nichos dentro dela; sem ela, como antes, de 1 a 10 frentes.
    v_reg := CASE WHEN jsonb_typeof(ce->'regiao') = 'string' THEN ml.regiao_normal(ce->>'regiao') END;
    IF COALESCE(jsonb_typeof(ce->'regiao'), 'null') <> 'null' AND v_reg IS NULL THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'regiao_invalida');
    END IF;
    IF COALESCE(jsonb_typeof(ce->'frentes'), 'array') <> 'array'
       OR jsonb_array_length(COALESCE(ce->'frentes', '[]')) > 10
       OR (v_reg IS NULL AND jsonb_array_length(COALESCE(ce->'frentes', '[]')) = 0) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta');
    END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    -- As frentes: o nicho com o teste de legítimo interesse do mesmo negócio (DEC-218) e a cidade.
    FOR f IN SELECT * FROM jsonb_array_elements(COALESCE(ce->'frentes', '[]')) LOOP
      v_nic := lower(btrim(COALESCE(f->>'nicho', '')));
      v_cid := btrim(COALESCE(f->>'cidade', ''));
      SELECT t.negocio INTO v_neg FROM ml.testes_li t WHERE t.nicho = v_nic;
      IF v_neg IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'nicho_sem_teste'); END IF;
      IF v_neg IS DISTINCT FROM lower(btrim(COALESCE(f->>'negocio', v_neg))) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'negocio_do_nicho'); END IF;
      -- A AVX ficou só com o site (DEC-331, trava 108): ela não prospecta para a AVX.
      IF v_neg = 'avx' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'avx_so_site'); END IF;
      IF v_cid !~ '^[[:alpha:]][[:alpha:] .''-]{1,79}$' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cidade_invalida'); END IF;
      IF NOT v_neg = ANY (v_negs) THEN v_negs := v_negs || v_neg; END IF;
    END LOOP;
    -- Com a região, os negócios da cerca são também os das aberturas (só o que tem nicho com o teste, DEC-218).
    IF v_reg IS NOT NULL THEN
      FOR v_neg IN SELECT k FROM jsonb_object_keys(CASE WHEN jsonb_typeof(ce->'aberturas') = 'object' THEN ce->'aberturas' ELSE '{}' END) k
                   WHERE EXISTS (SELECT 1 FROM ml.testes_li t WHERE t.negocio = k) AND k <> 'avx' ORDER BY k LOOP
        IF NOT v_neg = ANY (v_negs) THEN v_negs := v_negs || v_neg; END IF;
      END LOOP;
    END IF;
    IF cardinality(v_negs) = 0 THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta'); END IF;
    -- A verba e o teto do dia, dentro dos tetos da ml.verba (DEC-206, DEC-238).
    v_mes := CASE WHEN (ce->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'verba_mes')::numeric END;
    v_dia := CASE WHEN (ce->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'teto_dia')::numeric END;
    IF v_mes IS NULL OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto'); END IF;
    IF v_dia IS NULL OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    -- A janela da cerca: a que o Jean aprovou ou, sem ela, a padrão (DEC-263); uma faixa (início e fim) ou as faixas.
    v_jan := CASE WHEN jsonb_typeof(ce->'janela') IS NULL OR jsonb_typeof(ce->'janela') = 'null'
                  THEN ml.janela_padrao() ELSE ce->'janela' END;
    IF NOT ml.janela_valida(v_jan) OR NOT ((v_jan ? 'inicio' AND v_jan ? 'fim') OR v_jan ? 'faixas') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'janela_invalida');
    END IF;
    -- As aberturas: de 1 a 3 por negócio da cerca, cada uma pela ml.abertura_vale; o manual do negócio publicado.
    FOREACH v_neg IN ARRAY v_negs LOOP
      a := ce->'aberturas'->v_neg;
      IF jsonb_typeof(a) IS DISTINCT FROM 'array' OR jsonb_array_length(a) NOT BETWEEN 1 AND 3 THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'sem_abertura');
      END IF;
      FOR f IN SELECT * FROM jsonb_array_elements(a) LOOP
        IF jsonb_typeof(f) IS DISTINCT FROM 'string' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'abertura_tamanho'); END IF;
        v_mot := ml.abertura_vale(f #>> '{}');
        IF v_mot IS NOT NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, v_mot); END IF;
      END LOOP;
      IF ml.ler_manual('negocio_' || v_neg) IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_manual'); END IF;
      v_ab := v_ab || jsonb_build_object(v_neg, (SELECT jsonb_agg(btrim(x #>> '{}')) FROM jsonb_array_elements(a) x));
    END LOOP;
    -- Grava: as frentes da cerca nova (a freada continua freada: só o "retoma a frente" a solta), as de fora saem. A
    -- freada que sai guarda o freio e volta freada: duas cercas seguidas não soltam freio nenhum (trava 61).
    FOR f IN SELECT * FROM jsonb_array_elements(COALESCE(ce->'frentes', '[]')) LOOP
      v_nic := lower(btrim(f->>'nicho'));
      v_cid := btrim(f->>'cidade');
      -- A mesma cidade escrita com outra maiúscula é a mesma frente.
      v_cid := COALESCE((SELECT x.cidade FROM ml.frentes x WHERE x.nicho = v_nic AND lower(x.cidade) = lower(v_cid) LIMIT 1), v_cid);
      INSERT INTO ml.frentes (negocio, nicho, cidade)
      VALUES ((SELECT t.negocio FROM ml.testes_li t WHERE t.nicho = v_nic), v_nic, v_cid)
      ON CONFLICT (nicho, cidade) DO UPDATE SET estado = CASE WHEN ml.frentes.estado <> 'fora' THEN ml.frentes.estado
                                                              WHEN ml.frentes.freio IS NULL THEN 'ativa' ELSE 'freada' END
      RETURNING id INTO v_id;
      v_ids := v_ids || v_id;
    END LOOP;
    -- As frentes que a Diretora escolheu ficam, se continuam na região e num negócio da cerca.
    UPDATE ml.frentes SET estado = 'fora' WHERE NOT (id = ANY (v_ids)) AND estado <> 'fora'
      AND NOT (v_reg IS NOT NULL AND origem = 'diretora' AND negocio = ANY (v_negs) AND (v_reg = 'Brasil' OR uf = v_reg));
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, versao = versao + 1, verba_mes_reais = v_mes,
      teto_dia_reais = v_dia, janela = v_jan, aberturas = v_ab, regiao = v_reg, primeira_em = COALESCE(primeira_em, now()),
      aprovada_em = now(), mudou_em = now()
    WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'versao', c.versao + 1, 'regiao', v_reg, 'frentes', to_jsonb(v_ids));
  END IF;

  IF v_acao = 'pausar' THEN
    IF c.estado <> 'ligada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_ligada'); END IF;
    UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean', mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  IF v_acao = 'retomar' THEN
    IF c.estado <> 'pausada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_pausada'); END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao,
      'frentes_freadas', (SELECT count(*) FROM ml.frentes WHERE estado = 'freada'));
  END IF;

  IF v_acao = 'retomar_frente' THEN
    v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
    IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado = 'freada') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'frente_nao_freada');
    END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    UPDATE ml.frentes SET estado = 'ativa', freio = NULL, retomada_em = now() WHERE id = v_id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'frente', v_id, 'cerca', (SELECT estado FROM ml.cerca WHERE id));
  END IF;

  IF v_acao = 'mudar_verba_meta' THEN
    IF c.estado = 'sem_cerca' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_cerca'); END IF;
    v_mes := COALESCE(CASE WHEN (p->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'verba_mes')::numeric END, c.verba_mes_reais);
    v_dia := COALESCE(CASE WHEN (p->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'teto_dia')::numeric END, c.teto_dia_reais);
    IF (p ? 'verba_mes' AND COALESCE(p->>'verba_mes', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto');
    END IF;
    IF (p ? 'teto_dia' AND COALESCE(p->>'teto_dia', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    IF (p ? 'amostra_minima' AND NOT (COALESCE(p->>'amostra_minima', '') ~ '^[0-9]{2,3}$' AND (p->>'amostra_minima')::int BETWEEN 20 AND 200))
       OR (p ? 'resultados_meta' AND NOT (COALESCE(p->>'resultados_meta', '') ~ '^[0-9]{1,2}$' AND (p->>'resultados_meta')::int BETWEEN 1 AND 20)) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'meta_invalida');
    END IF;
    IF NOT (p ? 'verba_mes' OR p ? 'teto_dia' OR p ? 'amostra_minima' OR p ? 'resultados_meta') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'nada_para_mudar');
    END IF;
    -- A meta de uma frente só (DEC-288): o número de uma frente da cerca (ativa ou freada) e a amostra ou os resultados.
    IF p ? 'frente' THEN
      v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
      IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado <> 'fora') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'frente_invalida');
      END IF;
      IF NOT (p ? 'amostra_minima' OR p ? 'resultados_meta') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'frente_sem_meta');
      END IF;
    END IF;
    -- A verba e o teto são da cerca. A meta sem frente muda a da cerca (o começo de cada frente nova) e a de todas as
    -- frentes da cerca; com a frente, só a dela. Cada frente mudada guarda quem pôs (o Jean) e quando.
    UPDATE ml.cerca SET verba_mes_reais = v_mes, teto_dia_reais = v_dia,
      amostra_minima = CASE WHEN v_id IS NULL THEN COALESCE((p->>'amostra_minima')::int, amostra_minima) ELSE amostra_minima END,
      resultados_meta = CASE WHEN v_id IS NULL THEN COALESCE((p->>'resultados_meta')::int, resultados_meta) ELSE resultados_meta END,
      mudou_em = now()
    WHERE id;
    IF p ? 'amostra_minima' OR p ? 'resultados_meta' THEN
      UPDATE ml.frentes SET amostra_minima = COALESCE((p->>'amostra_minima')::int, amostra_minima),
        resultados_meta = COALESCE((p->>'resultados_meta')::int, resultados_meta), meta_por = 'jean', meta_em = now()
      WHERE estado <> 'fora' AND (v_id IS NULL OR id = v_id);
    END IF;
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'verba_mes', v_mes, 'teto_dia', v_dia,
      'frentes', CASE WHEN p ? 'amostra_minima' OR p ? 'resultados_meta' THEN
        (SELECT count(*) FROM ml.frentes WHERE estado <> 'fora' AND (v_id IS NULL OR id = v_id)) ELSE 0 END);
  END IF;

  RETURN ml.recusar_comando(v_cmd, NULL, 'acao_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.bora_trabalhar(jsonb) IS 'Workflow 74: o "bora trabalhar" (ligar a cerca aprovada, com a região no lugar das cidades, DEC-304, pausar, retomar, retomar uma frente freada) e o "mudar verba e meta" (a verba e o teto da cerca; a meta de uma frente ou, sem frente, a de partida e a de todas; DEC-210, DEC-211, DEC-222, DEC-288; travas 60 e 61). Nunca manda mensagem.; a AVX não entra na cerca, que só aceita a RXSync (DEC-331, trava 108).';
REVOKE ALL ON FUNCTION ml.bora_trabalhar(jsonb) FROM PUBLIC;

-- ---------- Os dois horários da AVX, com a ficha (sobre a do sql/077) ----------
CREATE OR REPLACE FUNCTION ml.horarios_para_oferecer(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE cfg ml.reuniao_config; k ml.contatos; d date; h time; t timestamptz; r jsonb := '[]'::jsonb;
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  -- Os dois horários valem com a retomada da marca ligada (DEC-260): desligada, a conversa fica como antes. Na AVX, que
  -- ficou só com o site, vêm com a ficha (DEC-331): a resposta a quem pediu já leva a reunião com a equipe.
  IF NOT FOUND OR COALESCE(k.papel_negocio, 0) NOT IN (2, 3)
     OR NOT ml.touch_point_ligado(k.marca || CASE WHEN k.marca = 'avx' THEN '.ficha' ELSE '.retomada' END)
     OR (ml.contato_da_reuniao(p_contato)).id IS NULL THEN RETURN '[]'::jsonb; END IF;
  SELECT * INTO cfg FROM ml.reuniao_config WHERE id = 1;
  FOR i IN 0..LEAST(COALESCE(cfg.ate_dias, 30), 30) LOOP
    d := hoje + i;
    h := time '06:00';
    WHILE h <= time '22:00' LOOP
      t := (d + h) AT TIME ZONE 'America/Sao_Paulo';
      IF ml.horario_livre(p_contato, t) = 'livre' THEN
        r := r || jsonb_build_object('quando', to_char(d + h, 'YYYY-MM-DD"T"HH24:MI'), 'falado', ml.horario_falado(t));
        EXIT;
      END IF;
      h := h + interval '30 minutes';
    END LOOP;
    EXIT WHEN jsonb_array_length(r) >= 2;
  END LOOP;
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.horarios_para_oferecer(bigint) IS 'Workflow 21: os dois primeiros horários livres de reunião, em dias diferentes, na faixa da marca, nas conversas dos papéis 2 e 3 (seção 7.11 do plano, DEC-260; na AVX, com o avx.ficha, DEC-331); só os horários, nunca a agenda.';
REVOKE ALL ON FUNCTION ml.horarios_para_oferecer(bigint) FROM PUBLIC;

-- ---------- O "esquecer" anota quem foi esquecido (sobre a do sql/051 e a do sql/095) ----------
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
  -- Fica só o número embaralhado (e o resumo do e-mail), para a importação dos contatos antigos da AVX nunca trazer a
  -- pessoa de volta (DEC-331): de todas as marcas no "esquecer" do Jean; só da marca que pediu quando vem do
  -- pessoa.esquecer de um negócio (a ml.api_esquecer_pessoa marca isso na transação).
  INSERT INTO ml.esquecidos (numero_hmac, marca)
  SELECT DISTINCT h, COALESCE(NULLIF(current_setting('ml.esquecer_marca', true), ''), 'todas') FROM unnest(ARRAY[k.numero_hmac]
    || ARRAY(SELECT ml.marca_do_email(x.email) FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.email IS NOT NULL)) h
  ON CONFLICT DO NOTHING;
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
  -- O CRM da pessoa (a pessoa, as relações, a linha do tempo) sai junto (DEC-142, DEC-181).
  DELETE FROM ml.pessoas WHERE numero_hmac = k.numero_hmac OR lid_hmac = ANY (v_lids);
  -- A ordem de esquecer usada não guarda mais nada da pessoa (o agradecimento, o final do número): só "feito".
  UPDATE ml.ordens_pendentes SET campos = '{"feito": true}'
  WHERE comando = 'esquecer' AND (campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (campos->>'contato_id')::bigint = ANY (v_ids);
  IF p_agradecer THEN
    -- Fica só o contato (o número, sem o resto), fora das conversas, até o agradecimento sair; a limpeza o apaga.
    DELETE FROM ml.contatos WHERE id = ANY (v_ids) AND id <> k.id;
    UPDATE ml.contatos SET ativo = false, apagado_em = now(), esquecido_em = now(), nome = 'esquecido a pedido do Jean',
      horario_atendimento = NULL, negocio_interesse = NULL WHERE id = k.id;
    INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em)
    VALUES (k.missao_id, 'agradecimento', true, now()) RETURNING id INTO v_lote;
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
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, e o CRM dela, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer (DEC-170, DEC-181); fica só o número embaralhado em ml.esquecidos, para a importação da AVX recusar (DEC-331).';
REVOKE ALL ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.api_esquecer_pessoa(p_marca text, p_ref text, p_tel text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; v_numeros text[]; v_missoes bigint[]; r jsonb; n text;
BEGIN
  v_ids := ARRAY(SELECT k.id FROM ml.contatos k WHERE k.marca = p_marca AND k.esquecido_em IS NULL
                 AND ((p_ref IS NOT NULL AND k.ref_externa = p_ref) OR (p_tel IS NOT NULL AND k.numero_hmac = p_tel)) ORDER BY k.id);
  -- Os outros eventos da pessoa naquela marca perdem o que a identifica.
  UPDATE ml.api_eventos SET corpo = NULL, ref_externa = NULL, telefone_hmac = NULL
  WHERE marca = p_marca AND ((p_ref IS NOT NULL AND ref_externa = p_ref) OR (p_tel IS NOT NULL AND telefone_hmac = p_tel));
  -- O pessoa.saiu ainda na fila para este negócio sai também: nunca volta a quem pediu para esquecer (DEC-279).
  DELETE FROM ml.saidas_negocio
  WHERE marca = p_marca AND estado = 'pendente' AND ((p_ref IS NOT NULL AND ref_externa = p_ref) OR (p_tel IS NOT NULL AND telefone_hmac = p_tel));
  -- A fila do aviso do lead novo daquela marca (DEC-285): pelo telefone, pelo código e pelos contatos.
  PERFORM ml.limpar_leads_da_pessoa(ARRAY[p_marca], ARRAY[p_tel, p_ref]
    || ARRAY(SELECT k.numero_hmac FROM ml.contatos k WHERE k.id = ANY (v_ids))
    || ARRAY(SELECT 'contato:' || k.id FROM ml.contatos k WHERE k.id = ANY (v_ids)));
  IF cardinality(v_ids) = 0 THEN RETURN 'nada_a_apagar'; END IF;
  v_numeros := ARRAY(SELECT DISTINCT k.numero_hmac FROM ml.contatos k WHERE k.id = ANY (v_ids));
  IF NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = ANY (v_numeros) AND x.esquecido_em IS NULL AND x.marca <> p_marca) THEN
    -- Só esta marca conhece o número: o mesmo "esquecer" do 54, sem agradecimento e sem a lista do não.
    FOREACH n IN ARRAY v_numeros LOOP
      PERFORM set_config('ml.esquecer_marca', p_marca, true);
      r := ml.esquecer_contato((SELECT min(k.id) FROM ml.contatos k WHERE k.id = ANY (v_ids) AND k.numero_hmac = n), false, false, NULL);
      PERFORM set_config('ml.esquecer_marca', '', true);
      IF NOT COALESCE((r->>'ok')::boolean, false) THEN RETURN 'esquecer_recusado'; END IF;
    END LOOP;
    RETURN 'esquecido';
  END IF;
  -- O número também está em outra marca: sai só o que é desta.
  v_missoes := ARRAY(SELECT DISTINCT k.missao_id FROM ml.contatos k WHERE k.id = ANY (v_ids));
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado porque um negócio pediu para esquecer um contato desta missão (DEC-256).'
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) c
                WHERE (c->>'contato_id') ~ '^[0-9]{1,18}$' AND (c->>'contato_id')::bigint = ANY (v_ids));
  DELETE FROM ml.mensagens WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.campos_extraidos WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.recados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.fichas_passagem WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.tetos_avisados WHERE contato_id = ANY (v_ids);
  UPDATE ml.ordens_pendentes SET campos = '{"feito": true}'
  WHERE (campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (campos->>'contato_id')::bigint = ANY (v_ids);
  -- O CRM daquela marca: a relação de venda do negócio e a linha do tempo das missões dela.
  DELETE FROM ml.atividades a USING ml.pessoas p WHERE a.pessoa_id = p.id AND p.numero_hmac = ANY (v_numeros)
    AND (a.missao_id = ANY (v_missoes) OR a.relacao_id IN (SELECT r.id FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo
                                                          WHERE r.pessoa_id = p.id AND t.negocio = p_marca));
  DELETE FROM ml.relacoes r USING ml.pessoas p, ml.tipos_crm t
  WHERE r.pessoa_id = p.id AND p.numero_hmac = ANY (v_numeros) AND t.chave = r.tipo AND t.negocio = p_marca;
  -- Fica só o número embaralhado (e o resumo do e-mail), com a marca, para a importação da AVX recusar (DEC-331).
  INSERT INTO ml.esquecidos (numero_hmac, marca)
  SELECT DISTINCT h, p_marca FROM unnest(v_numeros
    || ARRAY(SELECT ml.marca_do_email(x.email) FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.email IS NOT NULL)) h
  ON CONFLICT DO NOTHING;
  DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND mi.estado <> 'encerrada'
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.missao_id = mi.id AND x.esquecido_em IS NULL);
  PERFORM ml.anotar_comando('esquecer', NULL, true, 'pedido_do_negocio');
  RETURN 'esquecido_na_marca';
END
$fn$;
COMMENT ON FUNCTION ml.api_esquecer_pessoa(text, text, text) IS 'O pessoa.esquecer de um negócio (seção 8.4 do plano, DEC-256): esquece a pessoa naquela marca, como o workflow 54; se o número também está em outra marca, apaga só o desta; tira da fila o pessoa.saiu dela para este negócio (DEC-279) e a fila do aviso do lead novo daquela marca (DEC-285); fica só o número embaralhado em ml.esquecidos, com a marca (DEC-331).';
REVOKE ALL ON FUNCTION ml.api_esquecer_pessoa(text, text, text) FROM PUBLIC;

-- ---------- O contato importado da AVX fica só pelo prazo que restava lá (sobre a do sql/077) ----------
CREATE OR REPLACE FUNCTION ml.limpar_permanente()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_limite timestamptz := now() - interval '6 months'; v_inativos integer; v_textos integer; v_contatos integer; v_pessoas bigint[];
BEGIN
  UPDATE ml.contatos k SET ativo = false
  FROM ml.missoes mi
  WHERE mi.id = k.missao_id AND mi.permanente AND k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND (m.criada_em > now() - interval '7 days' OR m.estado = 'na_fila'))
    AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id AND o.em > now() - interval '7 days'
                    AND o.evento IS DISTINCT FROM 'contato.importacao')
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
    AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id AND o.em >= v_limite
                    AND o.evento IS DISTINCT FROM 'contato.importacao')
    AND NOT EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa'))
    AND NOT EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = k.id)
    -- O contato importado do cadastro da AVX (DEC-331): sem conversa, fica até o fim do prazo que restava lá, e sai
    -- nesse dia; com conversa (uma mensagem ou outra entrada), vale a regra de cima. A importação nunca estende o prazo.
    AND (k.guardar_ate IS NULL
         OR k.guardar_ate < (date_trunc('day', now() AT TIME ZONE 'America/Sao_Paulo') + interval '1 day') AT TIME ZONE 'America/Sao_Paulo'
         OR EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id)
         OR EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id AND o.evento IS DISTINCT FROM 'contato.importacao'));
  -- A pessoa do CRM do contato importado sai junto, se nenhum outro contato a usa e ela não tem relação (a relação só
  -- nasce de conversa e segue a regra do CRM): nada fica além do prazo.
  v_pessoas := ARRAY(SELECT k.pessoa_id FROM ml.contatos k JOIN limpar_permanente_ids i ON i.id = k.id
                     WHERE k.guardar_ate IS NOT NULL AND k.pessoa_id IS NOT NULL);
  UPDATE ml.mensagens m SET contato_id = NULL FROM limpar_permanente_ids i WHERE m.contato_id = i.id;
  DELETE FROM ml.campos_extraidos c USING limpar_permanente_ids i WHERE c.contato_id = i.id;
  DELETE FROM ml.contatos k USING limpar_permanente_ids i WHERE k.id = i.id;
  GET DIAGNOSTICS v_contatos = ROW_COUNT;
  DELETE FROM ml.pessoas p WHERE p.id = ANY (v_pessoas) AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id)
    AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.pessoa_id = p.id);
  RETURN jsonb_build_object('inativos', v_inativos, 'textos', v_textos, 'contatos', v_contatos);
END
$fn$;
COMMENT ON FUNCTION ml.limpar_permanente() IS 'Workflow 02, depois da ml.limpeza_diaria: a missão permanente segue a regra da secretária (7 dias ativo, o texto em 6 meses, a pessoa sem conversa nem volta ao site há 6 meses sai por inteiro, com as origens e as retomadas; DEC-260); o contato importado do cadastro da AVX sem conversa fica até o guardar_ate e sai nesse dia, com a pessoa do CRM, e a importação não estende prazo nenhum (DEC-331, trava 108).';
REVOKE ALL ON FUNCTION ml.limpar_permanente() FROM PUBLIC;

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
    AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.pessoa_id = p.id)
    -- A pessoa do contato importado do cadastro da AVX fica até o fim do prazo dele (DEC-331, trava 108).
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id AND x.guardar_ate > now());
  GET DIAGNOSTICS v_crm = ROW_COUNT;
  DELETE FROM ml.empresas e WHERE e.criada_em < now() - interval '1 day'
    AND NOT EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.empresa_id = e.id);
  PERFORM ml.marcar_rodada(2::smallint);
  RETURN jsonb_build_object('apagados', jsonb_build_object('textos', v_textos, 'campos', v_campos, 'pessoas', v_pessoas,
    'contatos', v_contatos, 'citados', v_citados, 'ordens', v_ordens,
    'crm_relacoes', v_relacoes, 'crm_pessoas', v_crm), 'contatos_fechados', v_fechados);
END
$fn$;
COMMENT ON FUNCTION ml.limpeza_diaria() IS 'Workflow 02: os 6 meses da última conversa (o texto, os campos, o parecer, o número, a pessoa física, os recados; DEC-181), o CRM sem conversa há 6 meses (a relação, a pessoa, a empresa sem pessoa), as ordens pendentes de um dia, as buscas de 7 dias e o contato da secretária inativo depois de 7 dias, as fichas de passagem de 6 meses e os pedaços de ordem de um dia (DEC-109, DEC-110, DEC-122, DEC-137). Termina o "esquecer" que esperava o agradecimento (DEC-142); a pessoa do contato importado do cadastro da AVX fica até o fim do prazo dele (DEC-331).';
REVOKE ALL ON FUNCTION ml.limpeza_diaria() FROM PUBLIC;

-- ---------- Os dados ----------
-- O touch point da ficha do site: construído e desligado; liga pelo Jean depois de o site apontar para o endereço novo.
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, comando, ordem)
VALUES ('avx.site', 'avx', 'a ficha do site da AVX direto à Maria (o workflow 95)', false, true, NULL, 48)
ON CONFLICT (nome) DO UPDATE SET construido = true, o_que = EXCLUDED.o_que;
-- A prospecção e a retomada da AVX saíram (DEC-331): desligadas e fora do ar, para não voltarem por engano.
UPDATE ml.touch_points SET ligado = false, construido = false, mudado_em = now(), mudado_por = 'pr',
  o_que = CASE nome WHEN 'avx.prospeccao' THEN 'a frente do papel 4 na AVX (saiu, DEC-331)' ELSE 'a retomada da ficha (saiu, DEC-331)' END
WHERE nome IN ('avx.prospeccao', 'avx.retomada') AND (ligado OR construido);
-- A saída para a AVX (o 94) falava com o n8n da AVX, que sai do Dokploy: desligada e fora do ar, para o 94 não tentar
-- por 7 dias um endereço que não existe mais.
UPDATE ml.touch_points SET ligado = false, construido = false, mudado_em = now(), mudado_por = 'pr',
  o_que = 'o pessoa.saiu de volta à AVX (saiu com o n8n da AVX, DEC-331)'
WHERE nome = 'avx.saida' AND (ligado OR construido);
-- As frentes da AVX saem da cerca, e as aberturas da AVX também (a cerca fica só com a RXSync).
UPDATE ml.frentes SET estado = 'fora' WHERE negocio = 'avx' AND estado <> 'fora';
UPDATE ml.cerca SET aberturas = aberturas - 'avx', mudou_em = now()
WHERE jsonb_typeof(aberturas) = 'object' AND aberturas ? 'avx';
-- Os contatos da prospecção da AVX que ainda estão em missão da empresa passam a só responder: nada sai a eles por
-- iniciativa dela (nem o retorno), e quem escrever recebe a resposta (DEC-331, trava 95).
UPDATE ml.contatos k SET so_responder = true
WHERE NOT k.so_responder AND k.missao_id IN (SELECT mi.id FROM ml.missoes mi JOIN ml.frentes f ON f.id = mi.frente_id
                                             WHERE mi.da_empresa AND f.negocio = 'avx');
-- O contato antigo do banco da AVX (DEC-331): a AVX e a marca de teste passam a mandar o tipo contato.importacao.
UPDATE ml.marcas SET tipos = tipos || '{contato.importacao}'::text[]
WHERE marca IN ('avx', 'teste') AND NOT ('contato.importacao' = ANY (tipos));
