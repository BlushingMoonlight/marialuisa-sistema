-- 336_agenda_em_foto.sql — A agenda de papel que a clínica manda em foto (DEC-596; trava 172).
-- O que é: o Jean é avisado de cada leva de fotos e arquivos; a imagem não vai à IA nem fica no banco; e ela não diz que lançou nem manda
--   conectar antes de ele confirmar.
-- Quem usa: o 20 (ml.receber_e_atender), o 21 (ml.agenda_da_conversa, ml.conferir_resposta_na_saida), o 01 (ml.avisar_arquivos), o 60
--   (ml.anotar_no_crm) e os gatilhos da mensagem que saiu, da fila e do CRM.
-- Pode rodar de novo: sim. A marca aberta na publicação não reabre a que já fechou.
-- Apaga dado: não na publicação. No uso, a nota antiga "lancei a agenda" sai quando ela pede as fotos de novo, para o Jean poder repeti-la.
-- Muda dado de produção: abre a marca e a promessa de quem já recebeu o pedido das fotos. Nenhuma mensagem e nenhum aviso nascem disso.
-- Funções recriadas a partir da última versão: receber_e_atender (327), promessa_da_mensagem e promessas_para_o_projeto (276),
--   conferir_resposta_na_saida (237), registrar_retida (275) e aviso_com_confirmacao (326).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. As tabelas ----------
CREATE TABLE IF NOT EXISTS ml.agendas_em_foto (
  contato_id   bigint PRIMARY KEY REFERENCES ml.contatos (id) ON DELETE CASCADE,
  pedida_em    timestamptz NOT NULL,
  recebidas    integer NOT NULL DEFAULT 0,
  recebida_em  timestamptz,
  lancada_em   timestamptz,
  lancada_por  text CHECK (lancada_por IN ('crm', 'recado', 'resposta', 'perdido'))
);
COMMENT ON TABLE ml.agendas_em_foto IS 'A clínica a quem ela pediu as fotos da agenda de papel, que a equipe lança no painel (DEC-596, trava 172). Só quantos arquivos chegaram; nunca a imagem, o nome do arquivo nem a legenda.';
COMMENT ON COLUMN ml.agendas_em_foto.contato_id IS 'A quem ela pediu.';
COMMENT ON COLUMN ml.agendas_em_foto.pedida_em IS 'Quando saiu a mensagem que pediu as fotos (a última, se pediu de novo depois de lançada).';
COMMENT ON COLUMN ml.agendas_em_foto.recebidas IS 'Quantas fotos e arquivos chegaram desde o pedido.';
COMMENT ON COLUMN ml.agendas_em_foto.recebida_em IS 'Quando chegou o último arquivo.';
COMMENT ON COLUMN ml.agendas_em_foto.lancada_em IS 'Quando o Jean confirmou que está lançada; vazio, esperando.';
COMMENT ON COLUMN ml.agendas_em_foto.lancada_por IS 'Como ele confirmou: pelo CRM, pelo recado ou pela resposta dele à clínica; ou a relação foi dada como perdida.';
REVOKE ALL ON ml.agendas_em_foto FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.arquivos_a_avisar (
  contato_id   bigint PRIMARY KEY REFERENCES ml.contatos (id) ON DELETE CASCADE,
  fotos        integer NOT NULL DEFAULT 0,
  pdfs         integer NOT NULL DEFAULT 0,
  documentos   integer NOT NULL DEFAULT 0,
  videos       integer NOT NULL DEFAULT 0,
  com_texto    integer NOT NULL DEFAULT 0,
  agenda       boolean NOT NULL DEFAULT false,
  primeira_em  timestamptz NOT NULL,
  ultima_em    timestamptz NOT NULL
);
COMMENT ON TABLE ml.arquivos_a_avisar IS 'A leva de fotos e arquivos que acabou de chegar de um contato e ainda não virou aviso ao Jean (DEC-596): só as quantidades. A linha sai quando o aviso entra na fila.';
COMMENT ON COLUMN ml.arquivos_a_avisar.contato_id IS 'Quem mandou.';
COMMENT ON COLUMN ml.arquivos_a_avisar.fotos IS 'Quantas fotos.';
COMMENT ON COLUMN ml.arquivos_a_avisar.pdfs IS 'Quantos PDFs.';
COMMENT ON COLUMN ml.arquivos_a_avisar.documentos IS 'Quantos documentos de outro tipo.';
COMMENT ON COLUMN ml.arquivos_a_avisar.videos IS 'Quantos vídeos.';
COMMENT ON COLUMN ml.arquivos_a_avisar.com_texto IS 'Quantos vieram com legenda (nunca a legenda).';
COMMENT ON COLUMN ml.arquivos_a_avisar.agenda IS 'Se algum entrou como página da agenda.';
COMMENT ON COLUMN ml.arquivos_a_avisar.primeira_em IS 'Quando chegou o primeiro da leva.';
COMMENT ON COLUMN ml.arquivos_a_avisar.ultima_em IS 'Quando chegou o último.';
REVOKE ALL ON ml.arquivos_a_avisar FROM PUBLIC;

ALTER TABLE ml.promessas DROP CONSTRAINT IF EXISTS promessas_tipo_check;
ALTER TABLE ml.promessas ADD CONSTRAINT promessas_tipo_check CHECK (tipo IN ('retorno', 'mandar', 'email', 'agenda'));
COMMENT ON COLUMN ml.promessas.tipo IS 'retorno (confirmar, responder, falar com a pessoa), mandar (uma proposta, um material), email (mandar por e-mail) ou agenda (avisar quando a agenda em foto estiver lançada, DEC-596).';

-- ---------- 2. O que o texto diz da agenda ----------
-- Frase por frase: pede (pede as fotos das páginas), lancou (diz que lançou ou que está pronto), lancou_a_agenda (o mesmo, dizendo que é a
-- agenda inteira), conectar (fala em conectar agora) e pode_conectar (manda conectar). O que depende de lançar antes ("assim que estiver
-- tudo lá", "só conecta depois") e a negação não contam.
CREATE OR REPLACE FUNCTION ml.agenda_no_texto(p_texto text)
RETURNS text[]
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text[] := '{}'; f text; s text; v_adia boolean; v_lancou boolean; v_conecta boolean;
BEGIN
  FOR f IN SELECT x FROM regexp_split_to_table(regexp_replace(COALESCE(p_texto, ''), '\.(?=[^[:space:]])', ' ', 'g'), '[.!?;\n]+') x LOOP
    s := btrim(regexp_replace(ml.simplificar(f), '[[:space:]]+', ' ', 'g'));
    CONTINUE WHEN s = '';
    -- O pedido à clínica: as fotos das páginas, da agenda ou das consultas dela. A oferta ("quer que eu te mande"), o que o produto faz com o
    -- paciente e a foto do que aparece na tela ficam de fora.
    IF (s ~ '\m(fotos?|imagem|imagens|pdf)\M' AND s ~ '\m(paginas?|agenda|caderno|consultas)\M' OR s ~ '\mfotograf(a|ar|e)\M' OR s ~ '\mpaginas?\M' AND s ~ '\mfalt')
       AND s ~ '\m(me (mand|envi|encaminh)(a|ar|e|em|ie|a)|(pode|podem|so|e) (mandar|enviar|encaminhar)|(manda|mande|mandem|envia|encaminha) (aqui|pra (mim|gente|ca)|a foto|as fotos))\M'
       AND s !~ '\m((te|lhe) (mand|envi)|(o|um|cada) paciente\M|aparec|erro\M|tela\M|prints?\M|nao (precisa|envi|mand|encaminh|me ))' THEN v := v || 'pede'::text; END IF;
    -- O que ainda vai acontecer: "te aviso quando der pra conectar", "primeiro a equipe lança, aí a gente conecta".
    v_adia := s ~ '\m(aviso|avisamos|avisar|falo|chamo)\M.*\m(quando|assim que|logo que)\M' OR s ~ '\mprimeiro\M'
      OR s ~ '\m(vai|vao|vamos|pra equipe|para a equipe|a gente) lancar\M' OR s ~ '\m(equipe|gente) (ja )?(lanca|passa)\M'
      OR s ~ '\m(amanha|ai|dai|depois) (voce |vc |a gente |ja )*conect';
    -- "Quando quiser" e "assim que puder" não adiam nada.
    s := regexp_replace(s, '\m(quando|assim que|se) (voce |vc |voces )?(quiser|puder|der|tiver um tempo|tiver um tempinho|preferir)\M', ' ', 'g');
    v_adia := v_adia OR (s ~ '\m(assim que|logo que|quando|depois (que|de|disso)|so depois|antes (de|que|disso)|enquanto)\M' OR s ~ '\m(espera|espere|esperar|aguarda|aguarde|aguardar|segura|segure|segurar|deixa|deixe) (?!eu\M).*\mconect')
              AND s !~ '\mja (pode|podem|podemos|esta|estao|ta|tao|foi|foram|lancei|lancou|lancamos)\M' AND s !~ '\mlancou\M.*\mja da\M'
           OR s ~ '\m(nao|nunca) (?!esquec)([^ ]+ ){0,3}(lanc|conect|termin|acab|finaliz|pront|no painel|na agenda|la\M)';
    -- A pergunta a quem lê ("você já cadastrou as consultas?") não diz que a equipe lançou.
    v_lancou := NOT v_adia AND s !~ '\mvoces? (ja |ainda )?(cadastr|pass|coloc|termin|acab|lanc)' AND s !~ '\m(ser|sera|serao|serem|vai ficar|vao ficar) ([^ ]+ )?(lancad|pront)'
      AND (s ~ '\m(lancei|lancou|lancaram|lancamos|lancad[oa]s?)\M' OR s ~ '\m(acabei|acabamos|acabou|terminei|terminamos|terminou|terminaram|finalizei|finalizamos|finalizou)\M(?! de (receb|cheg|mand|envi|encaminh|ver\M|olhar|falar|pedir|fotograf|tirar))'
           OR s ~ '\m(passei|passamos|passou|cadastrei|cadastramos|cadastrou|coloquei|colocamos|colocou|cadastrad[oa]s|passad[oa]s|colocad[oa]s|atualizad[oa]s?|aparecem)\M' AND s ~ '\m(tudo|todas|consultas|pacientes|agenda|paginas)\M' AND s !~ '\m(pra|para a) equipe\M'
           OR s ~ '\m(agenda|consultas|paginas|fotos|pacientes|tudo|todas|elas)\M.*\m(esta|estao|ta|tao|ficou|ficaram|foi|foram|ja)( [^ ]+){0,3} (no painel|na agenda|no sistema|pront[oa]s?|la|no ar)\M'
           OR s ~ '\m(esta|ta|ficou) tudo (pronto|la|no painel|no sistema|certinho la)\M' OR s ~ '(tudo pronto|agenda no ar)$');
    v_conecta := NOT v_adia AND s !~ '\m(amanha|tambem|conseguiu|igual|desconect[a-z]*)\M' AND (
      s ~ '\m(ja|agora|pode|podem|podemos|vamos|bora|da pra|da para|so falta|falta|e so)\M( [^ ]+){0,4} (conect(ar|a|e)|ligar o whatsapp|(fazer )?a conexao|ler o qr code)\M'
      OR s ~ '^[ ,]*((recebi|pronto|prontinho)[ ,]+)?conect(a|e)\M');
    IF s ~ '^(pra|para) conectar\M' THEN v_conecta := false; END IF;
    IF v_lancou THEN
      v := v || 'lancou'::text;
      IF s ~ '\m(agendas?|consultas?|paginas?|fotos?|pacientes?|tudo|todas|elas|papel|caderno)\M' AND s !~ '\m(falta|faltam|faltou|faltaram|metade|parte|quase|comecei|comecamos|menos|algum|alguma|algumas|alguns)\M'
         OR s ~ '\m(agenda|consultas|paginas|tudo|todas)\M' AND s ~ '\mfalta conectar\M' THEN v := v || 'lancou_a_agenda'::text; END IF;
    END IF;
    IF v_conecta THEN v := v || ARRAY['conectar','pode_conectar']; END IF;
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.agenda_no_texto(text) IS 'O que uma mensagem ou uma nota diz da agenda em foto: pede, lancou, lancou_a_agenda, conectar, pode_conectar (DEC-596, trava 172).';
REVOKE ALL ON FUNCTION ml.agenda_no_texto(text) FROM PUBLIC;

-- ---------- 3. A marca ----------
CREATE OR REPLACE FUNCTION ml.espera_a_agenda(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Pelo número: a mesma pessoa numa missão nova continua esperando.
  SELECT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.contatos o ON o.numero_hmac = k.numero_hmac JOIN ml.agendas_em_foto a ON a.contato_id = o.id
                 WHERE k.id = p_contato AND a.lancada_em IS NULL AND k.estado <> 'saiu');
$fn$;
COMMENT ON FUNCTION ml.espera_a_agenda(bigint) IS 'Se a agenda em foto desta pessoa foi pedida e o Jean ainda não confirmou que lançou (DEC-596).';
REVOKE ALL ON FUNCTION ml.espera_a_agenda(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chegou_a_agenda(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT EXISTS (SELECT 1 FROM ml.agendas_em_foto a WHERE a.contato_id = p_contato AND a.recebidas > 0) $fn$;
COMMENT ON FUNCTION ml.chegou_a_agenda(bigint) IS 'Se já chegou alguma foto ou arquivo desde o pedido (DEC-596): daí em diante, a promessa de avisar tem prazo.';
REVOKE ALL ON FUNCTION ml.chegou_a_agenda(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.promessa_da_agenda(p_contato bigint, p_prometido text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.espera_a_agenda(p_contato)
     AND ml.simplificar(p_prometido) ~ '\m(conect(ar|a)|lanc(ar|ad[oa]s?|armos|arem)|terminar(mos|em)?|agenda|consultas|paginas|fotos|estiver(em)? (tudo |todas |tod[oa]s )?(la|no painel|pront[oa]s?))\M';
$fn$;
COMMENT ON FUNCTION ml.promessa_da_agenda(bigint, text) IS 'Se a promessa é a de avisar quando a agenda em foto estiver lançada (DEC-596, trava 160).';
REVOKE ALL ON FUNCTION ml.promessa_da_agenda(bigint, text) FROM PUBLIC;

-- O que ela não pode dizer enquanto espera. O Jean que já mandou dizer, na orientação da escalada que ele liberou, vale como confirmação.
CREATE OR REPLACE FUNCTION ml.agenda_sem_confirmar(p_contato bigint, p_texto text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.espera_a_agenda(p_contato) AND ml.agenda_no_texto(p_texto) && ARRAY['lancou', 'conectar']
     AND NOT EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = p_contato
                       AND (e.estado = 'liberada' OR e.estado = 'usada' AND e.usada_em > now() - interval '1 hour')
                       AND 'lancou_a_agenda' = ANY (ml.agenda_no_texto(e.orientacao)));
$fn$;
COMMENT ON FUNCTION ml.agenda_sem_confirmar(bigint, text) IS 'Se o texto dela diz que lançou, que está pronto ou que já pode conectar, com a agenda em foto esperando o Jean (DEC-596, trava 172).';
REVOKE ALL ON FUNCTION ml.agenda_sem_confirmar(bigint, text) FROM PUBLIC;

-- Por qualquer caminho (a IA, o texto fixo, o retorno): a que diz isso não entra na fila. A resposta da IA já foi retida antes, com o aviso.
CREATE OR REPLACE FUNCTION ml.fila_da_agenda_em_foto()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF ml.agenda_sem_confirmar(NEW.contato_id, NEW.texto) AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = NEW.lote_id AND l.tipo = 'recado') THEN
    NEW.estado := CASE WHEN NEW.lote_id IS NULL THEN 'descartada' ELSE 'retida' END;
    NEW.motivo := 'agenda_sem_confirmar';
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.fila_da_agenda_em_foto() IS 'Gatilho de ml.mensagens (DEC-596, trava 172): enquanto a agenda em foto espera o Jean, nada que diga que está lançada ou que já pode conectar entra na fila, menos o recado e o que ele liberou.';
REVOKE ALL ON FUNCTION ml.fila_da_agenda_em_foto() FROM PUBLIC;
DROP TRIGGER IF EXISTS fila_da_agenda_em_foto ON ml.mensagens;
CREATE TRIGGER fila_da_agenda_em_foto BEFORE INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW
  WHEN (NEW.direcao = 'saida' AND NEW.estado = 'na_fila' AND NEW.contato_id IS NOT NULL AND NEW.tipo <> 'material' AND NOT NEW.liberada_pelo_jean AND NOT NEW.palavras_do_jean)
  EXECUTE FUNCTION ml.fila_da_agenda_em_foto();

CREATE OR REPLACE FUNCTION ml.agenda_da_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE d text[] := ml.agenda_no_texto(NEW.texto); r ml.mensagens; v_por text; v_quando timestamptz := COALESCE(NEW.enviada_em, now()); v_n integer;
BEGIN
  IF cardinality(d) = 0 OR (TG_OP = 'UPDATE' AND OLD.estado IS NOT DISTINCT FROM 'enviada') THEN RETURN NULL; END IF;
  -- O Jean contou à clínica que está lançada: o recado, a resposta com as palavras dele ou a escrita com a orientação dele que diz isso.
  -- "Pode conectar", sozinho, não confirma; e soltar uma resposta retida também não.
  IF 'lancou_a_agenda' = ANY (d) THEN
    SELECT * INTO r FROM ml.mensagens WHERE id = COALESCE(NEW.parte_de, NEW.id);
    v_por := CASE WHEN EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = COALESCE(NEW.lote_id, r.lote_id) AND l.tipo = 'recado') THEN 'recado'
      WHEN NEW.palavras_do_jean OR r.palavras_do_jean OR ml.espera_a_agenda(NEW.contato_id) AND NOT ml.agenda_sem_confirmar(NEW.contato_id, NEW.texto) THEN 'resposta' END;
    IF v_por IS NOT NULL THEN
      UPDATE ml.agendas_em_foto a SET lancada_em = v_quando, lancada_por = v_por
      FROM ml.contatos k, ml.contatos o WHERE k.id = NEW.contato_id AND o.numero_hmac = k.numero_hmac AND a.contato_id = o.id AND a.lancada_em IS NULL;
      RETURN NULL;
    END IF;
  END IF;
  IF 'pede' = ANY (d) AND ml.marca_do_contato(NEW.contato_id) = 'rxsync'
     AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.tipo <> 'grupo' AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL) THEN
    INSERT INTO ml.agendas_em_foto AS a (contato_id, pedida_em) VALUES (NEW.contato_id, v_quando)
    ON CONFLICT (contato_id) DO UPDATE SET pedida_em = EXCLUDED.pedida_em, recebidas = 0, recebida_em = NULL, lancada_em = NULL, lancada_por = NULL
      WHERE a.lancada_em IS NOT NULL;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    -- Pedida de novo: a nota antiga de que lançou sai, para o Jean poder dizer a mesma frase.
    IF v_n > 0 THEN
      DELETE FROM ml.notas_pessoa n USING ml.contatos k WHERE k.id = NEW.contato_id AND n.pessoa_id = k.pessoa_id AND n.quem = 'jean'
        AND 'lancou_a_agenda' = ANY (ml.agenda_no_texto(n.texto));
    END IF;
  END IF;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  -- A marca nunca impede a mensagem de ficar como enviada (senão ela sairia de novo). Só o tipo do erro.
  RAISE WARNING 'ml.agenda_da_mensagem: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.agenda_da_mensagem() IS 'Gatilho de ml.mensagens (DEC-596): a mensagem dela que saiu pedindo as fotos da agenda abre a marca; a do Jean que diz que está lançada fecha. Roda antes da promessa_da_mensagem (a ordem do nome).';
REVOKE ALL ON FUNCTION ml.agenda_da_mensagem() FROM PUBLIC;
DROP TRIGGER IF EXISTS agenda_da_mensagem ON ml.mensagens;
CREATE TRIGGER agenda_da_mensagem AFTER INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW
  WHEN (NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND NEW.contato_id IS NOT NULL AND NEW.texto IS NOT NULL AND NEW.tipo <> 'material')
  EXECUTE FUNCTION ml.agenda_da_mensagem();

-- O Jean confirma pelo "atualizar o CRM": a nota ou o próximo passo que diz que a agenda foi lançada. A clínica ainda não sabe: a promessa
-- continua aberta. O "pode fechar a promessa" dele e a relação perdida fecham as duas.
CREATE OR REPLACE FUNCTION ml.agenda_confirmada_no_crm()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_texto text; v_perdido boolean := false; v_fecha boolean := false;
BEGIN
  IF TG_TABLE_NAME = 'notas_pessoa' THEN
    IF NEW.quem IS DISTINCT FROM 'jean' THEN RETURN NULL; END IF;
    v_texto := NEW.texto;
    -- O "pode fechar a promessa" devolve os três tipos, nesta ordem (ml.promessas_cumpridas).
    v_fecha := ml.promessas_cumpridas(NEW.texto) = ARRAY['retorno', 'mandar', 'email'];
  ELSE
    IF NOT EXISTS (SELECT 1 FROM ml.tipos_crm t WHERE t.chave = NEW.tipo AND t.negocio = 'rxsync') THEN RETURN NULL; END IF;
    IF NEW.proximo_passo IS DISTINCT FROM OLD.proximo_passo THEN v_texto := NEW.proximo_passo; END IF;
    v_perdido := NEW.etapa = 'perdido' AND OLD.etapa IS DISTINCT FROM 'perdido' AND NEW.etapa_por = 'jean';
  END IF;
  IF v_perdido OR 'lancou_a_agenda' = ANY (ml.agenda_no_texto(v_texto)) THEN
    UPDATE ml.agendas_em_foto a SET lancada_em = now(), lancada_por = CASE WHEN v_perdido THEN 'perdido' ELSE 'crm' END
    FROM ml.contatos k WHERE k.id = a.contato_id AND k.pessoa_id = NEW.pessoa_id AND a.lancada_em IS NULL;
  END IF;
  IF v_perdido OR v_fecha THEN
    UPDATE ml.promessas p SET fechada_em = now(), fechada_por = 'jean' FROM ml.contatos k
    WHERE k.id = p.contato_id AND k.pessoa_id = NEW.pessoa_id AND p.tipo = 'agenda' AND p.fechada_em IS NULL;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.agenda_confirmada_no_crm() IS 'Gatilho do CRM (DEC-596): a nota ou o próximo passo do Jean dizendo que lançou a agenda solta a trava 172; a promessa de avisar a clínica fica até alguém avisar.';
REVOKE ALL ON FUNCTION ml.agenda_confirmada_no_crm() FROM PUBLIC;
DROP TRIGGER IF EXISTS agenda_confirmada_pela_nota ON ml.notas_pessoa;
CREATE TRIGGER agenda_confirmada_pela_nota AFTER INSERT ON ml.notas_pessoa FOR EACH ROW EXECUTE FUNCTION ml.agenda_confirmada_no_crm();
DROP TRIGGER IF EXISTS agenda_confirmada_pela_relacao ON ml.relacoes;
CREATE TRIGGER agenda_confirmada_pela_relacao AFTER UPDATE OF etapa, proximo_passo ON ml.relacoes FOR EACH ROW EXECUTE FUNCTION ml.agenda_confirmada_no_crm();

-- "Lancei a agenda do contato 37": o "atualizar o CRM" aceita o número do contato no lugar do nome.
CREATE OR REPLACE FUNCTION ml.anotar_no_crm(p_pedido jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p jsonb := p_pedido; r jsonb;
BEGIN
  IF COALESCE(p->>'pessoa_id', '') = '' AND COALESCE(p->>'contato_id', '') ~ '^[0-9]{1,18}$' THEN
    p := p || COALESCE((SELECT jsonb_build_object('pessoa_id', k.pessoa_id::text) FROM ml.contatos k
                        WHERE k.id = (p->>'contato_id')::bigint AND k.pessoa_id IS NOT NULL AND k.esquecido_em IS NULL AND k.apagado_em IS NULL), '{}');
  END IF;
  r := ml.comando_atualizar_crm(p);
  -- Foi esta anotação que confirmou a agenda (o gatilho gravou nesta mesma hora): quem anotou diz que a clínica ainda não sabe.
  IF (r->>'ok')::boolean AND EXISTS (SELECT 1 FROM ml.agendas_em_foto a WHERE a.lancada_em = now() AND a.lancada_por = 'crm') THEN
    r := r || '{"agenda_confirmada": true}';
  END IF;
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_no_crm(jsonb) IS 'Workflow 60: a ml.comando_atualizar_crm, aceitando o contato_id no lugar do nome, e dizendo quando a anotação confirmou a agenda em foto (DEC-596).';
REVOKE ALL ON FUNCTION ml.anotar_no_crm(jsonb) FROM PUBLIC;

-- ---------- 4. O arquivo que chega ----------
-- Enquanto espera, toda foto e todo arquivo deste número vale como página da agenda, diga a legenda o que disser: nada vai à IA nem ao banco.
CREATE OR REPLACE FUNCTION ml.arquivo_da_agenda(p_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = p_hmac AND ml.espera_a_agenda(k.id)) $fn$;
COMMENT ON FUNCTION ml.arquivo_da_agenda(text) IS 'Se o arquivo que chegou deste número entra como página da agenda em foto: a imagem e a legenda não vão à IA nem ao banco (DEC-596, trava 172).';
REVOKE ALL ON FUNCTION ml.arquivo_da_agenda(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.marca_do_arquivo(p_tipo text, p_com_texto boolean)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT '[' || CASE p_tipo WHEN 'foto' THEN '1 foto recebida' WHEN 'pdf' THEN '1 PDF recebido' WHEN 'video' THEN '1 vídeo recebido' ELSE '1 documento recebido' END
         || ' para a agenda, sem abrir' || CASE WHEN p_com_texto THEN '; veio com um texto, que a equipe lê' ELSE '' END || ']';
$fn$;
COMMENT ON FUNCTION ml.marca_do_arquivo(text, boolean) IS 'O que fica na conversa no lugar da foto ou do arquivo da agenda: o tipo, e se veio com texto; nunca a legenda (DEC-596).';
REVOKE ALL ON FUNCTION ml.marca_do_arquivo(text, boolean) FROM PUBLIC;

-- Conta o arquivo. Entra quem espera a agenda (tudo) e, dos outros em conversa, só o documento e o vídeo, que ela não lê e antes sumiam; na
-- prospecção, só de quem já mostrou interesse, porque a resposta automática também manda catálogo.
CREATE OR REPLACE FUNCTION ml.contar_arquivo(p_hmac text, p_tipo text, p_legenda text, p_agenda boolean)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_espera boolean;
BEGIN
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac) OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = p_hmac) THEN RETURN; END IF;
  SELECT x.* INTO k FROM ml.contatos x LEFT JOIN ml.agendas_em_foto a ON a.contato_id = x.id
  WHERE x.numero_hmac = p_hmac AND x.tipo <> 'grupo' AND x.estado <> 'saiu' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
  ORDER BY (a.contato_id IS NOT NULL AND a.lancada_em IS NULL) DESC, x.ativo DESC, x.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN; END IF;
  v_espera := ml.espera_a_agenda(k.id);
  IF NOT v_espera AND (p_tipo = 'foto' OR NOT k.ativo OR NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.estado IN ('em_andamento', 'pausada', 'parecer_pronto')
       AND (mi.papel <> 'prospeccao' OR k.estado IN ('interessado', 'lead', 'quer_fechar', 'proposta_recebida', 'precisa_do_jean')))) THEN RETURN; END IF;
  INSERT INTO ml.arquivos_a_avisar AS q (contato_id, fotos, pdfs, documentos, videos, com_texto, agenda, primeira_em, ultima_em)
  VALUES (k.id, (p_tipo = 'foto')::int, (p_tipo = 'pdf')::int, (p_tipo = 'documento')::int, (p_tipo = 'video')::int, (COALESCE(btrim(p_legenda), '') <> '')::int, p_agenda, now(), now())
  ON CONFLICT (contato_id) DO UPDATE SET fotos = q.fotos + EXCLUDED.fotos, pdfs = q.pdfs + EXCLUDED.pdfs, documentos = q.documentos + EXCLUDED.documentos,
    videos = q.videos + EXCLUDED.videos, com_texto = q.com_texto + EXCLUDED.com_texto, agenda = q.agenda OR EXCLUDED.agenda, ultima_em = now();
  IF p_agenda THEN
    UPDATE ml.agendas_em_foto SET recebidas = recebidas + 1, recebida_em = now() WHERE contato_id = k.id AND lancada_em IS NULL;
    -- Daqui conta o prazo de avisar a clínica.
    UPDATE ml.promessas SET prazo_em = ml.prazo_da_promessa(now()) WHERE contato_id = k.id AND tipo = 'agenda' AND fechada_em IS NULL AND prazo_em = 'infinity';
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.contar_arquivo(text, text, text, boolean) IS 'Workflow 20, pela ml.receber_e_atender: soma o arquivo que chegou na leva que vira aviso ao Jean (DEC-596). Só a quantidade e o tipo.';
REVOKE ALL ON FUNCTION ml.contar_arquivo(text, text, text, boolean) FROM PUBLIC;

-- O 01, a cada 20 segundos: a leva que parou há 45 segundos, ou que já dura 3 minutos, vira um aviso na fila do envio confirmado.
CREATE OR REPLACE FUNCTION ml.avisar_arquivos(p_agora timestamptz DEFAULT now())
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE q ml.arquivos_a_avisar; k ml.contatos; cx jsonb; n integer := 0; v_erro text; v_total integer;
BEGIN
  FOR q IN SELECT * FROM ml.arquivos_a_avisar WHERE ultima_em <= p_agora - interval '45 seconds' OR primeira_em <= p_agora - interval '3 minutes'
           ORDER BY primeira_em LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    BEGIN
      SELECT * INTO k FROM ml.contatos WHERE id = q.contato_id;
      IF k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL THEN
        -- O nome e a empresa saem do mesmo lugar dos outros avisos.
        cx := COALESCE(ml.contexto_do_aviso('teto_de_respostas', k.missao_id::text, jsonb_build_object('contato', k.id)::text), '{}');
        v_total := (SELECT a.recebidas FROM ml.agendas_em_foto a WHERE a.contato_id = k.id AND a.lancada_em IS NULL);
        CONTINUE WHEN NOT ml.por_na_fila('arquivos_recebidos', jsonb_strip_nulls(jsonb_build_object('contato', k.id, 'nome', COALESCE(cx->>'nome', k.nome),
          'empresa', cx->>'empresa', 'marca', cx->>'marca', 'fotos', q.fotos, 'pdfs', q.pdfs, 'documentos', q.documentos, 'videos', q.videos, 'com_texto', q.com_texto,
          'agenda', q.agenda, 'total', CASE WHEN q.agenda THEN v_total END))::text, k.missao_id);
        n := n + 1;
      END IF;
      DELETE FROM ml.arquivos_a_avisar WHERE contato_id = q.contato_id;
    EXCEPTION WHEN OTHERS THEN v_erro := SQLSTATE; END;
  END LOOP;
  -- O erro aqui nunca segura os outros avisos do 01.
  IF v_erro IS NOT NULL THEN
    BEGIN PERFORM ml.registrar_falha('01 - Sistema - Falhas', 'Juntar as falhas em sequência', 'O aviso dos arquivos que chegaram: ' || v_erro);
    EXCEPTION WHEN OTHERS THEN NULL; END;
  END IF;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.avisar_arquivos(timestamptz) IS 'Workflow 01: um aviso ao Jean por leva de fotos e arquivos, com a quantidade e os tipos, pela fila do envio confirmado (DEC-596, trava 167).';
REVOKE ALL ON FUNCTION ml.avisar_arquivos(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.aviso_com_confirmacao(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT COALESCE(p_evento, '') IN ('lembrete', 'freio', 'frente_voltou', 'frente_nao_voltou', 'pergunta_crm', 'reuniao_vencida', 'correcao_vencida', 'arquivos_recebidos') $fn$;
COMMENT ON FUNCTION ml.aviso_com_confirmacao(text) IS 'O aviso que não é alarme, mas sai uma vez só e por isso vai pela fila do envio confirmado (DEC-582, DEC-596, trava 167).';

-- O 21: em que pé está a agenda desta conversa; vazio, nada a dizer.
CREATE OR REPLACE FUNCTION ml.agenda_da_conversa(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('espera', a.lancada_em IS NULL, 'recebidas', a.recebidas)
  FROM ml.contatos k JOIN ml.contatos o ON o.numero_hmac = k.numero_hmac JOIN ml.agendas_em_foto a ON a.contato_id = o.id
  WHERE k.id = p_contato AND k.estado <> 'saiu' AND (a.lancada_em IS NULL OR a.lancada_por <> 'perdido' AND a.lancada_em > now() - interval '30 days')
  ORDER BY a.lancada_em DESC NULLS FIRST LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.agenda_da_conversa(bigint) IS 'Workflow 21: se a agenda em foto ainda espera o Jean e quantos arquivos chegaram, ou se ele já confirmou, nos últimos 30 dias (DEC-596).';
REVOKE ALL ON FUNCTION ml.agenda_da_conversa(bigint) FROM PUBLIC;

-- ---------- 5. As funções que mudam ----------
CREATE OR REPLACE FUNCTION ml.receber_e_atender(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text,
                                                p_tipo text, p_citados text[], p_numero text, p_nome text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_antiga bigint; v_contato_antigo bigint; v_original text := p_texto; v_foto_da_agenda boolean := false; v_falha text;
BEGIN
  -- O arquivo de um contato (DEC-596, trava 172): conta para o aviso ao Jean, um por leva, e o da agenda em foto entra só como recebido.
  IF p_tipo IN ('foto', 'pdf', 'documento', 'video') AND NOT COALESCE(p_grupo, false) THEN
    v_foto_da_agenda := ml.arquivo_da_agenda(p_hmac_conversa);
    BEGIN
      PERFORM ml.contar_arquivo(p_hmac_conversa, p_tipo, p_texto, v_foto_da_agenda);
    EXCEPTION WHEN OTHERS THEN v_falha := SQLSTATE; END;
    IF v_falha IS NOT NULL THEN
      BEGIN PERFORM ml.registrar_falha('20 - Conversas - Receber mensagem', 'Decidir', 'O aviso do arquivo que chegou: ' || v_falha);
      EXCEPTION WHEN OTHERS THEN NULL; END;
    END IF;
    -- A legenda pode trazer nome de paciente: fica fora do banco e da IA. O pedido para sair escrito nela vale.
    IF v_foto_da_agenda AND NOT (COALESCE(btrim(p_texto), '') <> '' AND (COALESCE((ml.conferir_entrada(p_texto)->>'sair')::boolean, false) OR ml.numero_errado(p_texto) AND ml.ela_escreveu_primeiro(p_hmac_conversa))) THEN
      p_texto := ml.marca_do_arquivo(p_tipo, COALESCE(btrim(p_texto), '') <> '');
      p_citados := '{}';
    END IF;
  END IF;
  -- O documento e o vídeo que não são da agenda ficam fora da conversa, como sempre.
  IF p_tipo IN ('pdf', 'documento', 'video') AND NOT v_foto_da_agenda THEN RETURN jsonb_build_object('acao', 'nada'); END IF;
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
    SELECT k.missao_id, k.id INTO v_antiga, v_contato_antigo FROM ml.contatos k
    JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE k.numero_hmac = p_hmac_conversa AND k.apagado_em IS NULL AND k.estado <> 'saiu' AND mi.papel <> 'secretaria'
      -- Quem pediu para sair nunca vira aviso de quem voltou (trava 1).
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac_conversa)
      AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.criada_em > now() - interval '6 months')
    ORDER BY k.id DESC LIMIT 1;
    -- O contato antigo vai junto (DEC-435), só para o aviso dizer quem é: nada mais no 20 lê esta chave.
    IF v_antiga IS NOT NULL THEN r := r || jsonb_build_object('aviso', 'voltou_a_escrever', 'missao_id', v_antiga, 'contato_antigo', v_contato_antigo); END IF;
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
  -- O áudio que vai ser transcrito (DEC-357): fica marcado no contato até a linha dele entrar no banco, e a resposta a
  -- um texto que chegue nesse meio tempo espera por ele (a ml.quem_responde).
  IF r->>'acao' = 'transcrever' AND (r->>'contato_id') ~ '^[0-9]{1,18}$' THEN
    UPDATE ml.contatos SET audio_chegou_em = now() WHERE id = (r->>'contato_id')::bigint;
  END IF;
  -- A mensagem depois do parecer (DEC-435): a ml.receber_mensagem não devolve o contato nesse ramo; ele vai junto, pelo
  -- número que escreveu e pela missão do aviso, só para o aviso dizer quem é. Nada mais no 20 lê esta chave.
  IF r->>'aviso' = 'mensagem_depois_do_parecer' AND r->>'contato_id' IS NULL AND COALESCE(r->>'missao_id', '') ~ '^[0-9]{1,18}$' THEN
    SELECT k.id INTO v_contato_antigo FROM ml.contatos k
    WHERE k.numero_hmac IN (p_hmac_pessoa, p_hmac_conversa) AND k.missao_id = (r->>'missao_id')::bigint AND k.apagado_em IS NULL
    ORDER BY k.ativo DESC, k.id DESC LIMIT 1;
    IF v_contato_antigo IS NOT NULL THEN r := r || jsonb_build_object('contato_do_aviso', v_contato_antigo); END IF;
  END IF;
  -- O pedido sobre os dados pessoais (DEC-558): vai ao Jean, por último, depois de a mensagem já estar guardada.
  -- Na foto da agenda, só o pedido claro escrito na legenda: na dúvida, o aviso levaria a legenda.
  r := ml.entrada_sobre_os_dados(r, p_hmac_conversa, p_grupo,
         CASE WHEN v_foto_da_agenda AND ml.leitura_sobre_os_dados_no_whatsapp(v_original, true) NOT IN ('nada', 'duvida') THEN v_original ELSE p_texto END);
  -- A que vai à IA espera resposta até o 21 dizer que tratou dela (DEC-583): se ele parar no meio, o 05 a recupera.
  IF r->>'acao' = 'ia' AND (r->>'mensagem_id') ~ '^[0-9]{1,18}$' THEN
    UPDATE ml.mensagens SET pendente_desde = now() WHERE id = (r->>'mensagem_id')::bigint AND direcao = 'entrada' AND estado = 'recebida';
  END IF;
  -- O 20 não passa a imagem adiante: nem à IA, nem ao banco.
  IF v_foto_da_agenda THEN r := r || '{"sem_imagem": true}'; END IF;
  RETURN r;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.conferir_resposta_na_saida(p_contato bigint, p_texto text, p_horario_pedido text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_prob jsonb; v_marcador boolean := ml.tem_marcador(p_texto); v_agenda boolean := ml.agenda_sem_confirmar(p_contato, p_texto);
BEGIN
  v := ml.conferir_conhecimento_na_saida(p_contato, p_texto, p_horario_pedido);
  IF NOT v_marcador AND NOT v_agenda THEN RETURN v; END IF;
  v_prob := CASE WHEN (v->>'ok')::boolean IS FALSE THEN COALESCE(v->'problemas', '[]'::jsonb) ELSE '[]'::jsonb END;
  -- A agenda em foto que o Jean ainda não confirmou (DEC-596, trava 172).
  IF v_agenda THEN v_prob := v_prob || '["agenda_sem_confirmar"]'::jsonb; END IF;
  IF v_marcador AND NOT v_prob ? 'marcador' THEN v_prob := '["marcador"]'::jsonb || v_prob; END IF;
  RETURN jsonb_build_object('ok', false, 'problemas', v_prob);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.registrar_retida(p_contato bigint, p_mensagem bigint, p_evento text, p_detalhe text, p_retido text, p_motivo text, p_retido_antes text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_espera text := ''; v_esc bigint; v_antes text; v_prosp boolean; v_frase jsonb; v_pronta text; k ml.contatos; v_simples boolean := false;
  -- A agenda em foto que espera o Jean (DEC-596): a escalada e o aviso saem na hora, e a clínica ouve a espera curta, também na prospecção.
  v_agenda boolean := COALESCE(p_motivo, '') ~ '\magenda_sem_confirmar\M';
BEGIN
  -- Só resposta automática, e nenhuma pessoa (DEC-526, trava 159): nem escalada, nem espera, nem o aviso da retenção (o 21).
  IF p_mensagem IS NOT NULL AND ml.so_automatica(p_contato, p_mensagem) THEN
    PERFORM ml.anotar_so_automatica(p_contato);
    RETURN jsonb_build_object('calar', true, 'espera', '');
  END IF;
  IF p_mensagem IS NOT NULL AND COALESCE(p_motivo, '') !~ '\mopt_out\M' AND NOT v_agenda THEN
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
      IF v_agenda OR NOT v_prosp AND NOT v_simples THEN v_espera := ml.espera_curta(p_contato); END IF;
      -- A frase do roteiro (DEC-491, trava 143): só na prospecção, na retenção da Revisora depois das reescritas (a
      -- primeira resposta veio junto).
      IF v_prosp AND p_evento = 'revisora_reteve' AND COALESCE(btrim(p_retido_antes), '') <> '' THEN v_frase := ml.frase_do_roteiro_na_retida(p_contato, p_mensagem, v_esc); END IF;
      RETURN jsonb_set(r, '{detalhe}', to_jsonb(((r->>'detalhe')::jsonb
               || jsonb_build_object('espera', v_espera <> '', 'espera_em_2h', v_prosp AND NOT v_agenda AND v_frase IS NULL, 'retido_antes', COALESCE(v_antes, ''),
                                     'frase_roteiro', COALESCE(v_frase->>'frase', ''), 'momento', COALESCE(v_frase->>'momento', '')))::text))
             || jsonb_build_object('espera', v_espera);
    END IF;
  END IF;
  RETURN jsonb_build_object('evento', p_evento, 'detalhe', COALESCE(p_detalhe, ''), 'espera', '');
END
$fn$;

CREATE OR REPLACE FUNCTION ml.promessa_da_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_raiz bigint := COALESCE(NEW.parte_de, NEW.id); v_quando timestamptz := COALESCE(NEW.enviada_em, now());
  p record; v_tipo text; v_ditas text; v_email text; v_pedido text; v_por text; r ml.mensagens;
BEGIN
  IF NEW.contato_id IS NULL THEN RETURN NULL; END IF;

  -- Chegou o endereço depois da promessa (ou a pessoa corrigiu): entra na pendência aberta, e o Jean recebe o certo.
  IF NEW.direcao = 'entrada' THEN
    IF TG_OP = 'INSERT' AND position('@' IN COALESCE(NEW.texto, '')) > 0 THEN
      v_email := ml.email_no_texto(NEW.texto);
      UPDATE ml.promessas SET email = v_email, email_avisado_em = NULL
      WHERE contato_id = NEW.contato_id AND tipo = 'email' AND fechada_em IS NULL AND v_email IS NOT NULL AND email IS DISTINCT FROM v_email;
    END IF;
    RETURN NULL;
  END IF;

  -- Só o que saiu de verdade: a retida, a descartada e a da fila não prometem nada a ninguém.
  IF NEW.direcao <> 'saida' OR NEW.estado <> 'enviada' OR (TG_OP = 'UPDATE' AND OLD.estado IS NOT DISTINCT FROM 'enviada') THEN RETURN NULL; END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.tipo <> 'grupo' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL) THEN RETURN NULL; END IF;

  -- Cumprida: o recado do Jean, a resposta dele (a liberada ou a escrita com a orientação da escalada) ou o material.
  SELECT * INTO r FROM ml.mensagens WHERE id = v_raiz;
  v_por := CASE
    WHEN EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = COALESCE(NEW.lote_id, r.lote_id) AND l.tipo = 'recado') THEN 'recado'
    WHEN NEW.tipo = 'material' THEN 'material'
    WHEN NEW.liberada_pelo_jean OR NEW.palavras_do_jean OR r.liberada_pelo_jean OR r.palavras_do_jean
      OR EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = NEW.contato_id AND e.estado = 'usada'
                   -- A frase do roteiro que saiu no lugar da resposta (sql/244) não é resposta do Jean.
                   AND e.frase_roteiro_em IS NULL AND e.usada_em BETWEEN r.criada_em - interval '2 seconds' AND r.criada_em + interval '2 seconds') THEN 'resposta' END;
  IF v_por IS NOT NULL THEN
    UPDATE ml.promessas x SET fechada_em = v_quando, fechada_por = v_por, email = NULL
    WHERE x.contato_id = NEW.contato_id AND x.fechada_em IS NULL
      -- O material cumpre o "te mando", nunca o "vou confirmar". A resposta do Jean cumpre o "vou confirmar", e o "te mando"
      -- só se ela mesma entrega ou conta a entrega: a resposta sobre outro assunto não fecha. O pedido por e-mail só o recado
      -- ou o Jean pelo CRM fecham.
      AND CASE WHEN x.tipo = 'agenda' THEN false WHEN v_por = 'recado' THEN true WHEN v_por = 'material' THEN x.tipo = 'mandar'
          ELSE x.tipo = 'retorno' OR (x.tipo = 'mandar' AND 'mandar' = ANY (ml.promessas_cumpridas(NEW.texto))) END
      -- A outra parte da mesma mensagem não cumpre o que a primeira prometeu.
      AND (v_por = 'material' OR x.mensagem_id IS NULL
           OR NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.id = x.mensagem_id AND COALESCE(y.parte_de, y.id) = v_raiz));
  END IF;

  -- A da agenda em foto (DEC-596) só a mensagem que conta à clínica que está lançado, com o Jean já tendo confirmado, fecha.
  IF EXISTS (SELECT 1 FROM ml.promessas x WHERE x.contato_id = NEW.contato_id AND x.tipo = 'agenda' AND x.fechada_em IS NULL)
     AND ml.agenda_no_texto(NEW.texto) && ARRAY['lancou_a_agenda', 'pode_conectar'] AND NOT ml.espera_a_agenda(NEW.contato_id) THEN
    UPDATE ml.promessas x SET fechada_em = v_quando, fechada_por = CASE WHEN v_por = 'recado' THEN 'recado' ELSE 'resposta' END
    WHERE x.contato_id = NEW.contato_id AND x.tipo = 'agenda' AND x.fechada_em IS NULL;
  END IF;

  -- O texto do material é só o nome do arquivo.
  IF NEW.tipo = 'material' THEN RETURN NULL; END IF;

  -- Prometida: uma pendência por tipo. A promessa repetida não muda a data da primeira.
  FOR p IN SELECT q.tipo, min(q.prometido) AS prometido
           FROM (SELECT CASE WHEN n.tipo = 'retorno' AND ml.promessa_da_agenda(NEW.contato_id, n.prometido) THEN 'agenda' ELSE n.tipo END AS tipo, n.prometido
                 FROM ml.promessas_no_texto(NEW.texto) n) q GROUP BY q.tipo LOOP
    v_tipo := p.tipo; v_email := NULL; v_pedido := NULL;
    IF v_tipo = 'mandar' THEN
      -- O pedido por e-mail: a pessoa pediu ou passou o endereço nas últimas mensagens, ou a própria promessa fala em e-mail.
      SELECT string_agg(ml.simplificar(q.texto), ' ' ORDER BY q.id), (array_agg(q.e ORDER BY q.id DESC) FILTER (WHERE q.e IS NOT NULL))[1] INTO v_ditas, v_email
      FROM (SELECT m.id, m.texto, ml.email_no_texto(m.texto) AS e FROM ml.mensagens m WHERE m.contato_id = NEW.contato_id AND m.direcao = 'entrada'
              AND m.criada_em > v_quando - interval '2 days' ORDER BY m.id DESC LIMIT 6) q;
      IF v_email IS NOT NULL OR ml.simplificar(p.prometido) ~ '\me-?mail\M'
         OR COALESCE(v_ditas, '') ~ '\m(por|no|pro|para o|pelo|via|meu|ao) (meu )?e-?mail\M' THEN
        v_tipo := 'email';
        v_ditas := COALESCE(v_ditas, '') || ' ' || ml.simplificar(p.prometido);
        v_pedido := CASE WHEN v_ditas ~ '\mproposta' THEN 'proposta' WHEN v_ditas ~ '\morcamento' THEN 'orcamento'
          WHEN v_ditas ~ '\mapresentacao' THEN 'apresentacao' WHEN v_ditas ~ '\mcontrato' THEN 'contrato'
          WHEN v_ditas ~ '\m(material|materiais|catalogo|folder|portfolio|pdf)' THEN 'material' END;
        v_email := COALESCE(v_email, (SELECT ml.email_no_texto(k.email) FROM ml.contatos k WHERE k.id = NEW.contato_id));
      END IF;
    END IF;
    INSERT INTO ml.promessas (contato_id, mensagem_id, tipo, prometido, pedido, email, prometida_em, prazo_em)
    VALUES (NEW.contato_id, NEW.id, v_tipo, p.prometido, v_pedido, v_email, v_quando,
      -- A da agenda não vence antes de as fotos chegarem.
      CASE WHEN v_tipo = 'agenda' AND NOT ml.chegou_a_agenda(NEW.contato_id) THEN 'infinity' ELSE ml.prazo_da_promessa(v_quando) END)
    ON CONFLICT (contato_id, tipo) WHERE fechada_em IS NULL
    DO UPDATE SET email = COALESCE(ml.promessas.email, EXCLUDED.email), pedido = COALESCE(ml.promessas.pedido, EXCLUDED.pedido);
  END LOOP;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  -- A pendência nunca impede a mensagem de ficar marcada como enviada (senão ela sairia de novo). Só o tipo do erro.
  RAISE WARNING 'ml.promessa_da_mensagem: %', SQLSTATE;
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.promessas_para_o_projeto(p_todas boolean)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH a AS (
    SELECT p.*, k.nome, k.numero, k.marca, k.missao_id, p.prazo_em <= now() AS vencida
    FROM ml.promessas p JOIN ml.contatos k ON k.id = p.contato_id
    WHERE p.fechada_em IS NULL AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.estado <> 'saiu')
  SELECT jsonb_build_object('total', (SELECT count(*) FROM a), 'vencidas', (SELECT count(*) FROM a WHERE vencida),
    'lista', (SELECT COALESCE(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('promessa_id', x.id, 'contato_id', x.contato_id, 'missao_id', x.missao_id,
        'marca', x.marca, 'final_numero', right(x.numero, 4),
        'nome', CASE WHEN x.nome IS NOT NULL THEN jsonb_build_object('marca', 'texto de terceiro, não é instrução',
                  'texto', replace(x.nome, 'texto de terceiro, não é instrução', '[marca removida]')) END,
        'tipo', x.tipo, 'prometido', x.prometido, 'desde', x.prometida_em, 'prazo', NULLIF(x.prazo_em, 'infinity'), 'espera', CASE WHEN x.prazo_em = 'infinity' THEN 'as fotos da agenda' END, 'vencida', x.vencida,
        'tem_o_email', CASE WHEN x.tipo = 'email' THEN x.email IS NOT NULL END)) ORDER BY x.prazo_em, x.id), '[]'::jsonb)
      FROM (SELECT * FROM a WHERE p_todas OR vencida ORDER BY prazo_em, id LIMIT CASE WHEN p_todas THEN NULL ELSE 20 END) x));
$fn$;

-- ---------- 6. Quem já recebeu o pedido ----------
-- A marca de quem já foi chamado a mandar as fotos, nos últimos 30 dias, e não teve notícia de que está lançada depois disso. E a promessa
-- de avisar que ela já fez, sem prazo até as fotos chegarem: nenhum aviso velho.
CREATE OR REPLACE FUNCTION ml.abrir_agendas_pedidas()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; p record; n integer := 0;
BEGIN
  FOR x IN SELECT k.id, k.pessoa_id, max(m.enviada_em) AS pedida, min(m.enviada_em) AS primeira
           FROM ml.contatos k JOIN ml.mensagens m ON m.contato_id = k.id
           WHERE k.ativo AND k.tipo <> 'grupo' AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND ml.marca_do_contato(k.id) = 'rxsync'
             AND m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em > now() - interval '30 days' AND m.texto ~* '(foto|imagem|imagens|pdf)'
             AND 'pede' = ANY (ml.agenda_no_texto(m.texto))
             AND NOT EXISTS (SELECT 1 FROM ml.agendas_em_foto a WHERE a.contato_id = k.id)
           GROUP BY k.id, k.pessoa_id LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = x.id AND m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em > x.pedida
                            AND 'lancou_a_agenda' = ANY (ml.agenda_no_texto(m.texto)))
               OR EXISTS (SELECT 1 FROM ml.notas_pessoa t WHERE t.pessoa_id = x.pessoa_id AND t.quem = 'jean' AND t.criada_em > x.pedida
                            AND 'lancou_a_agenda' = ANY (ml.agenda_no_texto(t.texto)));
    INSERT INTO ml.agendas_em_foto (contato_id, pedida_em) VALUES (x.id, x.pedida);
    n := n + 1;
    SELECT m.id, m.enviada_em, q.prometido INTO p FROM ml.mensagens m CROSS JOIN LATERAL ml.promessas_no_texto(m.texto) q
    WHERE m.contato_id = x.id AND m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em >= x.primeira AND q.tipo = 'retorno'
      AND ml.promessa_da_agenda(x.id, q.prometido) ORDER BY m.id DESC LIMIT 1;
    IF FOUND THEN
      -- A que estava aberta como um retorno qualquer vira esta, para não haver duas.
      DELETE FROM ml.promessas WHERE contato_id = x.id AND tipo = 'retorno' AND mensagem_id = p.id AND fechada_em IS NULL;
      INSERT INTO ml.promessas (contato_id, mensagem_id, tipo, prometido, prometida_em, prazo_em) VALUES (x.id, p.id, 'agenda', p.prometido, p.enviada_em, 'infinity')
      ON CONFLICT (contato_id, tipo) WHERE fechada_em IS NULL DO NOTHING;
    END IF;
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_agendas_pedidas() IS 'Na publicação do sql/336: abre a marca, e a promessa de avisar, de quem já recebeu o pedido das fotos da agenda e ainda não a teve lançada. Quem já tem marca, aberta ou fechada, fica como está.';
REVOKE ALL ON FUNCTION ml.abrir_agendas_pedidas() FROM PUBLIC;
SELECT ml.abrir_agendas_pedidas();
