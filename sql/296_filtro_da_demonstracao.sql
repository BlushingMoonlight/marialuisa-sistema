-- 296_filtro_da_demonstracao.sql — O filtro do "não me chamem" na demonstração do site da AVX acerta o que escapava e o que
-- segurava por engano (DEC-549, trava 147; completa a DEC-548).
-- Quem usa: o 98 (a "Registrar a mensagem" e a "Ler o histórico"), o motor (a ml.chat_site_ligar) e o 93 (a ml.chat_site_avisos).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Nada liga.
-- O que é:
--   1. ml.chat_site_ler_na_demonstracao: tira da mensagem o que é ordem para a casa de exemplo, trecho a trecho, e lê o resto com a
--      mesma ml.chat_site_ler_pedido do chat. O que serve às duas ("pare de ligar", "não precisa ligar") volta "ambiguo".
--   2. O ambíguo fica anotado e avisa o Jean, sem segurar: a resposta automática não sai, como na preferência. A coluna
--      pedido_ambiguo guarda, ao anotar, que a frase veio da demonstração; a mesma frase não avisa de novo.
--      A rede: o que sairia como "da casa", mas lido inteiro seria um pedido, também é "ambiguo", fora a lista fechada de ordens.
--   3. ml.chat_site_fala_de_contato (do sql/295) ganha "parem", "mandem", "enviem", "insistam" e "descadastr...".
-- Funções recriadas a partir da última versão: do sql/255, chat_site_anotar_pedido (o corpo vai para a chat_site_anotar_leitura,
--   igual) e chat_site_avisos; do sql/295, chat_site_fala_de_contato, chat_site_ligar, chat_site_pedido_de_parar e chat_site_mensagem.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.chat_site_conversas ADD COLUMN IF NOT EXISTS pedido_ambiguo boolean NOT NULL DEFAULT false;
ALTER TABLE ml.chat_site_conversas ADD COLUMN IF NOT EXISTS ambiguo_avisos smallint NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.chat_site_conversas.ambiguo_avisos IS 'Quantos avisos de frase ambígua desta conversa já foram ao Jean (até 2), à parte do pedido_avisos: a rede nunca gasta o aviso de um pedido claro (DEC-549).';
COMMENT ON COLUMN ml.chat_site_conversas.pedido_ambiguo IS 'A preferência anotada é só a frase da demonstração que serve à casa de exemplo e à equipe ("pare de ligar"); gravada ao anotar, nunca na conversa com a Maria (DEC-549, trava 147).';

CREATE OR REPLACE FUNCTION ml.chat_site_fala_de_contato(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A pessoa ("me", "comigo", "ninguém"), a equipe no plural ("liguem", "chamem") ou o contato dito pelo nome.
  SELECT ' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9]+', ' ', 'g') || ' ' ~ (' (me|mi|mim|comigo|ninguem|'
    || '(lig|procur|contat|contact|telefon|retorn|incomod|perturb|importun|ch?am|xam)[a-z]*em|liguen|escrevam|respondam|entrem|voces|vcs|equipe|vendedor[a-z]*|'
    || 'parem|mandem|enviem|insistam|descadastr[a-z]*|contatos?|numero|telefone|celular|e ?mails?|whats|whatsapp|wpp|zap|zapzap|sms|mensage(m|ns)|msgs?|ligac(ao|oes)|telefonemas?|retornos?|cadastro|dados|lista|meu nome|'
    || '(chamad|contatad|contactad|procurad|incomodad|perturbad|importunad)[oa]s?) ');
$fn$;
COMMENT ON FUNCTION ml.chat_site_fala_de_contato(text) IS 'A demonstração do site da AVX (DEC-548, trava 147): se a mensagem ao mordomo fala de contato com a pessoa, e não só da casa de exemplo; só então a ml.chat_site_ler_pedido a lê.';
REVOKE ALL ON FUNCTION ml.chat_site_fala_de_contato(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_ler_na_demonstracao(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c_aparelho constant text := '(luz|luzes|lampadas?|iluminacao|ar|ar condicionado|tvs?|televis(ao|or|oes)|som|musicas?|volume|cortinas?|persianas?|cameras?|alarmes?|aquecedor|ventilador|piscina|banheira|lareira|portao|portas?|janelas?|aparelhos?|cenas?|cenario|cinema|modo|quarto|suite|sala|cozinha|varanda|sacada|lounge|living)';
  c_art constant text := '((a|o|as|os|essa|esse|esta|este|minha|meu|nossa|nosso) )';
  c_casa constant text := '(' || c_aparelho || '|casa|demonstracao)';
  -- A casa inteira ou a demonstração como o assunto, sem aparelho nem cômodo: "com essa demonstração", "da casa".
  c_tema constant text := '(com|da|na|dessa|desta|nessa|nesta) ' || c_art || '{0,2}(casa|demonstracao)';
  -- A lista fechada das ordens inequívocas: saem da leitura e da rede; só o pedaço, nunca o resto da frase.
  c_ordem constant text := '(nao )?me (tir(a|e|ar)|avis[a-z]*) ((voces|vcs) )?(d[aeo]s?|dess[ae]|dest[ae]|quando) ' || c_art || '?' || c_aparelho
    || '|me deix(a|e) em paz com ' || c_art || '?' || c_aparelho
    || '|(nao )?lig(a|ue) (pra|para) mim ' || c_art || c_aparelho || '(?= $)'
    || '|(nao (fale|fala)|par(a|e) de falar) comigo (no|na|pelo|pela) ' || c_aparelho
    || '|(par(a|e) de|nao) me respond(a|e|er) assim|(nao )?lig(a|ar|ue) (o|a|esse|este|essa|esta) (celular|telefone)';
  -- O que é da pessoa e da equipe: com isto, o trecho fica, mesmo falando da casa ("não me liguem para falar da casa").
  c_contato constant text := '((me|mim) (lig|ch?am|xam|procur|contac?t|telefon|escrev|retorn)[a-z]*|(chamad|contatad|contactad|procurad)[oa]s?|(lig|cham|procur|contat|contact|telefon|retorn|incomod|perturb|importun)[a-z]*em|falem|voces|vcs|dados|escrevam|entrem|contatos?|numero|e ?mails?|whats|whatsapp|wpp|zap|zapzap|sms|mensage(m|ns)|ligac(ao|oes)|telefonemas?|lista|cadastro|descadastr[a-z]*|equipe|vendedor[a-z]*'
    || '|(apag|tir|remov|exclu|delet|esquec|risc|risqu)[a-z]* (o )?meu (telefone|celular|nome)|(falar|conversar) (mais )?com ninguem|par(a|e|em|ar) de falar comigo'
    || '|((perturb|incomod|importun)[a-z]*|em paz) (mais )?' || c_tema || '|me (mand|envi)[a-z]+ (mais )?(nada|propagandas?|ofertas?|promoc[a-z]*) ' || c_tema || ')';
  r text[]; s text; x text; p text; v_resto text := ''; v_rede text := ''; v_ambiguo boolean := false; v text;
  -- "Quero sair" só é sair de casa com "de casa" ou com a ordem para a casa logo depois, e nunca se a mensagem falar da equipe ou dos dados.
  v_msg constant text := ' ' || btrim(regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9]+', ' ', 'g')) || ' ';
  v_saindo constant boolean := v_msg ~ (' (sair|saindo) (de casa|((agora|hoje|ja|mesmo|logo|e) )*(apag|fech|deslig)(a|e|ue) (tudo(?! (sobre|de|do|da|que|o que|meu|quanto) )|' || c_art || '?' || c_casa || ')) ')
    AND v_msg !~ ' (cadastr|list|contat|numer|telefon|celular|mensag|msg|dado|voces|vcs|equipe|remov|descadastr|fal[a-z]* (mais )?comigo)';
BEGIN
  FOR r IN SELECT regexp_matches(ml.simplificar(COALESCE(p_texto, '')), '([^.!?,;:\n]+)([.!?,;:\n]*)', 'g') LOOP
    s := ' ' || btrim(regexp_replace(r[1], '[^a-z0-9]+', ' ', 'g')) || ' ';
    p := COALESCE(NULLIF(left(r[2], 1), ''), ',');
    s := regexp_replace(s, ' (' || c_ordem || ')(?= )', '', 'g');
    CONTINUE WHEN btrim(s) = '';
    -- Sair de casa não é sair da lista: na rede, só com a ordem inequívoca (v_saindo).
    x := regexp_replace(s, ' (eu )?(quero|queria|vou|preciso|estou|to) (sair|saindo)( de casa)?(?= )(?! ((agora|hoje|ja|mesmo|logo) )*(d[aeo]s?|dess[ae]s?|dest[ae]s?) (listas?|cadastros?|grupos?|base|sistema|contatos?) )', '', 'g');
    v_rede := v_rede || CASE WHEN v_saindo THEN x ELSE s END || p;
    s := x;
    -- "Sobre a casa" e "por causa da demonstração" são o assunto, não uma ordem.
    s := regexp_replace(s, ' (sobre|a respeito d[aeo]s?|por causa (d[aeo]s?|dess[ae]|dest[ae])) ' || c_art || '{0,2}((projeto|obra|orcamento|automacao) d[aeo] ' || c_art || '?)?' || c_casa || '(?= )', '', 'g');
    CONTINUE WHEN btrim(s) = '';
    -- As ordens para a casa de exemplo saem.
    CONTINUE WHEN s ~ (' ' || c_casa || ' ') AND s !~ (' ' || c_contato || ' ');
    -- Pode ser "não ligue os aparelhos" ou "não ligue para mim"; "não ligue" e "não chame" sozinhos são da casa.
    IF s ~ '^ ((por favor|entao|ok|ja|mas|e|pode|agora) )*(par(a|e|ar) de (ficar )?(ligar|chamar|mandar|enviar|insistir)|nao precisa (mais )?(ficar )?(ligar|chamar)|nao (mand|envi)(a|e) (mais )?nada|nao (ligue|liga|chame|chama) mais)( (mais|nao|agora|por favor|ta|ok|obrigad[oa]))* $' THEN v_ambiguo := true; CONTINUE; END IF;
    CONTINUE WHEN s ~ ' (par(a|e) de|nao) me respond(a|e|er) ';
    v_resto := v_resto || s || p;
  END LOOP;
  v := CASE WHEN ml.chat_site_fala_de_contato(v_resto) THEN ml.chat_site_ler_pedido(v_resto) ELSE 'nada' END;
  IF v NOT IN ('nada', 'convite') THEN RETURN v; END IF;
  -- A rede: o que saiu como "da casa", mas, lido inteiro, seria um pedido, nunca some calado. O pior erro é um aviso a mais.
  -- Com o "quero sair" sem a ordem inequívoca, a rede lê a mensagem inteira, sem dispensa nenhuma.
  IF v_msg ~ ' (sair|saindo) ' AND NOT v_saindo THEN v_rede := p_texto; END IF;
  IF v_ambiguo OR ml.chat_site_fala_de_contato(v_rede) AND ml.chat_site_ler_pedido(v_rede) IN ('parar', 'duvida') THEN RETURN 'ambiguo'; END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_ler_na_demonstracao(text) IS 'A demonstração do site da AVX (DEC-549, trava 147): a ml.chat_site_ler_pedido no que sobra da mensagem ao mordomo sem as ordens para a casa de exemplo; ambiguo quando serve à casa e à equipe ("pare de ligar"), ou quando o que saiu como da casa seria um pedido se lido inteiro (a rede).';
REVOKE ALL ON FUNCTION ml.chat_site_ler_na_demonstracao(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_anotar_leitura(p_conversa uuid, p_texto text, p_leitura text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v text := p_leitura; v_frase text; v_ambiguo boolean := p_leitura = 'ambiguo'; v_repetida boolean := false;
BEGIN
  -- O ambíguo, que só a demonstração lê, é anotado como a preferência: avisa o Jean e não segura.
  IF v_ambiguo THEN v := 'preferencia'; END IF;
  IF v IS NULL OR v = 'nada' THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.chat_site_conversas WHERE id = p_conversa FOR UPDATE;
  IF NOT FOUND OR c.contato_em IS NULL THEN RETURN NULL; END IF;
  -- Já segurada, a frase ambígua não muda nada, nem gasta o aviso.
  IF c.parar_em IS NOT NULL AND v_ambiguo THEN RETURN NULL; END IF;
  IF c.parar_em IS NOT NULL AND v IN ('convite', 'whatsapp', 'preferencia') THEN v := 'duvida'; END IF;
  IF v = 'convite' THEN RETURN NULL; END IF;
  IF v = 'whatsapp' AND c.pedido = 'preferencia' THEN v := 'preferencia'; END IF;
  v_frase := ml.chat_site_frase(p_texto);
  IF v_ambiguo THEN
    SELECT COALESCE(bool_or(btrim(regexp_replace(ml.simplificar(x), '[^a-z0-9]+', ' ', 'g')) = btrim(regexp_replace(ml.simplificar(v_frase), '[^a-z0-9]+', ' ', 'g'))), false)
    INTO v_repetida FROM string_to_table(c.pedido_frase, ' / ') x;
  END IF;
  UPDATE ml.chat_site_conversas SET pedido = v, pedido_em = now(),
    pedido_frase = CASE WHEN c.pedido IN ('preferencia', 'whatsapp', 'duvida') THEN ml.chat_site_juntar_frase(c.pedido_frase, v_frase) ELSE v_frase END,
    parar_em = CASE WHEN v IN ('parar', 'duvida') THEN COALESCE(parar_em, now()) END,
    -- Com uma preferência clara antes, ou uma depois, o aviso é o dela, com as frases juntas.
    pedido_ambiguo = v = 'preferencia' AND v_ambiguo AND (c.pedido IS DISTINCT FROM 'preferencia' OR c.pedido_ambiguo),
    -- Até 3 avisos por conversa, e até 2 do ambíguo, à parte: a mensagem repetida no limite não enche o WhatsApp do Jean. O que já espera, sai.
    avisar_pedido = avisar_pedido OR (v IN ('duvida', 'preferencia') AND CASE WHEN v_ambiguo THEN ambiguo_avisos < 2 AND NOT v_repetida ELSE pedido_avisos < 3 END)
  WHERE id = c.id;
  PERFORM ml.chat_site_aplicar_pedido(c.id);
  RETURN CASE WHEN v IN ('parar', 'duvida') THEN v END;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_anotar_leitura(uuid, text, text) IS 'O chat do site da AVX (DEC-506, DEC-549, trava 147): o que a ml.chat_site_anotar_pedido fazia, com a leitura já pronta (o ambiguo, só da demonstração, entra como preferência marcada e não repete o aviso da mesma frase): anota na conversa que já tem o contato, com a frase, e aplica no contato ligado; devolve parar ou duvida quando segura.';
REVOKE ALL ON FUNCTION ml.chat_site_anotar_leitura(uuid, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_anotar_pedido(p_conversa uuid, p_texto text, p_ia text DEFAULT NULL)
RETURNS text
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.chat_site_anotar_leitura(p_conversa, p_texto, ml.chat_site_leitura(p_texto, p_ia));
$fn$;
COMMENT ON FUNCTION ml.chat_site_anotar_pedido(uuid, text, text) IS 'O chat do site da AVX (DEC-506, trava 147): anota na conversa que já tem o contato o que a pessoa disse sobre ser chamada (a regra e a leitura da IA), com a frase, e aplica no contato ligado; o whatsapp não tira a preferência de antes nem o aviso que espera; devolve parar ou duvida quando segura.';
REVOKE ALL ON FUNCTION ml.chat_site_anotar_pedido(uuid, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_anotar_na_demonstracao(p_conversa uuid, p_texto text)
RETURNS text
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.chat_site_anotar_leitura(p_conversa, p_texto, ml.chat_site_ler_na_demonstracao(p_texto));
$fn$;
COMMENT ON FUNCTION ml.chat_site_anotar_na_demonstracao(uuid, text) IS 'A demonstração do site da AVX (DEC-549, trava 147): anota o que a pessoa disse ao mordomo sobre ser chamada; parar ou duvida quando segura; o ambíguo avisa o Jean, sem segurar.';
REVOKE ALL ON FUNCTION ml.chat_site_anotar_na_demonstracao(uuid, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_ligar(e ml.api_eventos, p_origem_antes bigint)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v_contato bigint; m record; v text; v_antes text; v_pref boolean := false;
BEGIN
  IF e.marca IS DISTINCT FROM 'avx' OR e.tipo IS DISTINCT FROM 'formulario.enviado' OR e.evento_id IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.chat_site_conversas x WHERE x.evento_id = e.evento_id AND x.contato_em IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF e.telefone_hmac IS NULL THEN RETURN 'sem_vinculo'; END IF;
  SELECT o.contato_id INTO v_contato
  FROM ml.origens_do_contato o JOIN ml.contatos k ON k.id = o.contato_id
  WHERE o.id > COALESCE(p_origem_antes, 0) AND o.marca = 'avx' AND o.evento = 'formulario.enviado'
    AND k.marca = 'avx' AND k.numero_hmac = e.telefone_hmac AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
  ORDER BY o.id DESC LIMIT 1;
  IF v_contato IS NULL THEN RETURN 'sem_vinculo'; END IF;
  PERFORM set_config('ml.chat_site_ligando', c.id::text, true);
  UPDATE ml.chat_site_conversas SET contato_id = v_contato, ligada_em = COALESCE(ligada_em, now()) WHERE id = c.id;
  PERFORM set_config('ml.chat_site_ligando', '', true);
  -- O que já estava gravado passa pelo gatilho ml.chat_site_texto_ligado (o telefone sem o DDD sai).
  UPDATE ml.chat_site_mensagens SET texto = texto WHERE conversa_id = c.id;
  -- O que ela disse antes de deixar o contato também vale, junto com o de depois; e a preferência dita noutra conversa do
  -- mesmo contato, nos últimos 30 dias. O "não me chamem" e o ambíguo de antes, não: ela deixou o contato depois.
  IF c.parar_em IS NULL THEN
    SELECT o.pedido_frase INTO v_antes FROM ml.chat_site_conversas o
    WHERE o.contato_id = v_contato AND o.id <> c.id AND o.pedido = 'preferencia' AND NOT o.pedido_ambiguo AND o.pedido_em > now() - interval '30 days'
    ORDER BY o.pedido_em DESC LIMIT 1;
    v_pref := FOUND;
    FOR m IN SELECT x.texto, x.leitura_ia, x.modo FROM ml.chat_site_mensagens x
             WHERE x.conversa_id = c.id AND x.quem = 'pessoa' AND x.modo IN ('maria', 'mordomo') AND x.em <= c.contato_em ORDER BY x.id LOOP
      v := CASE WHEN m.modo = 'mordomo' THEN ml.chat_site_ler_na_demonstracao(m.texto) ELSE ml.chat_site_leitura(m.texto, NULLIF(m.leitura_ia, 'parar')) END;
      IF v IN ('preferencia', 'whatsapp') THEN
        v_pref := v_pref OR v = 'preferencia';
        v_antes := ml.chat_site_juntar_frase(v_antes, ml.chat_site_frase(m.texto));
        IF c.pedido IS NULL THEN c.pedido := 'whatsapp'; END IF;
      END IF;
    END LOOP;
    IF v_antes IS NOT NULL THEN
      UPDATE ml.chat_site_conversas SET pedido = CASE WHEN v_pref THEN 'preferencia' ELSE c.pedido END, pedido_em = now(), pedido_ambiguo = pedido_ambiguo AND NOT v_pref,
        pedido_frase = ml.chat_site_juntar_frase(v_antes, c.pedido_frase), avisar_pedido = avisar_pedido OR (v_pref AND pedido_avisos < 3)
      WHERE id = c.id;
    END IF;
  END IF;
  PERFORM ml.chat_site_aplicar_pedido(c.id);
  IF c.parar_em IS NOT NULL THEN RETURN 'ligada_segurada'; END IF;
  RETURN 'ligada';
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_ligar(ml.api_eventos, bigint) IS 'O motor (DEC-504, DEC-506, trava 147): liga a conversa do site que gerou o formulario.enviado da AVX ao contato da marca AVX que o evento criou ou juntou, na mesma transação; sem contato da AVX, sem vínculo. Com o pedido para não ser chamada, segura o contato.';
REVOKE ALL ON FUNCTION ml.chat_site_ligar(ml.api_eventos, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_pedido_de_parar(p_conversa uuid, p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_texto text; v_modo text;
BEGIN
  SELECT m.texto, m.modo INTO v_texto, v_modo FROM ml.chat_site_mensagens m
  WHERE m.id = p_mensagem AND m.conversa_id = p_conversa AND m.quem = 'pessoa' AND m.modo IN ('maria', 'mordomo');
  IF v_texto IS NULL THEN RETURN NULL; END IF;
  RETURN CASE WHEN v_modo = 'mordomo' THEN ml.chat_site_anotar_na_demonstracao(p_conversa, v_texto) ELSE ml.chat_site_anotar_pedido(p_conversa, v_texto) END;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_pedido_de_parar(uuid, bigint) IS 'Workflow 98 (DEC-504, DEC-506, trava 147): lê o que a pessoa disse sobre ser chamada, depois do contato; parar ou duvida quando segura o contato, nulo no resto (a preferência fica anotada). Na demonstração, só o que fala de contato (DEC-548, DEC-549). Sem o bloqueio da trava 1.';
REVOKE ALL ON FUNCTION ml.chat_site_pedido_de_parar(uuid, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_mensagem(p_conversa uuid, p_modo text, p_texto text, p_contexto jsonb, p_endereco_hash text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  l jsonb := ml.chat_site_limites();
  v_hoje date := ml.chat_site_hoje();
  v_texto text; c ml.chat_site_conversas; d ml.chat_site_dia; x jsonb; v_msg bigint; v_teto numeric; v_parar jsonb := '{}';
BEGIN
  -- Sem o touch point do modo, nada grava nem chama a IA (travas 87, 136 e 137).
  IF NOT ml.chat_site_ligado(p_modo) THEN RETURN jsonb_build_object('resultado', 'desligado'); END IF;
  -- Os campos: o modo, o texto (até 500 letras, sem os controles), o contexto curto e o hash do endereço.
  v_texto := btrim(regexp_replace(regexp_replace(COALESCE(p_texto, ''), E'\r\n?', E'\n', 'g'), E'[\\x01-\\x09\\x0B-\\x1F\\x7F]', ' ', 'g'));
  IF v_texto = '' OR length(v_texto) > (l->>'letras')::int THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'texto'); END IF;
  IF p_contexto IS NOT NULL AND (jsonb_typeof(p_contexto) <> 'object' OR octet_length(p_contexto::text) > 4096) THEN
    RETURN jsonb_build_object('resultado', 'erro', 'campo', 'contexto');
  END IF;
  IF COALESCE(p_endereco_hash, '') !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'endereco'); END IF;

  -- A linha do dia, travada: duas conversas ao mesmo tempo não passam do teto nem avisam duas vezes.
  INSERT INTO ml.chat_site_dia (dia) VALUES (v_hoje) ON CONFLICT (dia) DO NOTHING;
  SELECT * INTO d FROM ml.chat_site_dia WHERE dia = v_hoje FOR UPDATE;

  IF p_conversa IS NULL THEN
    -- Conversa nova: 8 por endereço em 24 horas e 300 no dia.
    IF (SELECT count(*) FROM ml.chat_site_conversas
        WHERE endereco_hash = p_endereco_hash AND aberta_em > now() - interval '24 hours') >= (l->>'por_endereco')::int THEN
      RETURN ml.chat_site_limite('pessoa');
    END IF;
    IF d.conversas >= (l->>'por_dia')::int THEN RETURN ml.chat_site_limite('dia', ml.chat_site_avisar_hoje()); END IF;
  ELSE
    SELECT * INTO c FROM ml.chat_site_conversas WHERE id = p_conversa FOR UPDATE;
    -- O pedido para não ser chamada é lido antes de qualquer limite (trava 147): com a conversa velha, cheia ou ocupada, ou
    -- a verba no fim, a mensagem não entra e a IA não é chamada, mas o contato fica segurado, e o 98 diz que entendeu. A
    -- preferência (a hora, o meio) também fica anotada.
    IF FOUND AND c.contato_em IS NOT NULL THEN
      v_parar := jsonb_strip_nulls(jsonb_build_object('parar',
        CASE WHEN p_modo = 'mordomo' THEN ml.chat_site_anotar_na_demonstracao(c.id, v_texto) ELSE ml.chat_site_anotar_pedido(c.id, v_texto) END));
    END IF;
    IF c.id IS NULL OR c.aberta_em < now() - make_interval(hours => (l->>'horas')::int) THEN RETURN ml.chat_site_limite('conversa') || v_parar; END IF;
    IF c.mensagens >= (l->>'mensagens')::int OR c.chamadas >= (l->>'chamadas')::int THEN RETURN ml.chat_site_limite('conversa') || v_parar; END IF;
    IF c.vez_ate > now() THEN RETURN ml.chat_site_limite('ocupada') || v_parar; END IF;
  END IF;

  -- O dinheiro: o teto de verba de sempre (trava 62) e a parte do chat no dia, a metade do teto do dia (DEC-456).
  x := ml.verba_conta();
  IF x->>'corta' IS NOT NULL THEN RETURN ml.chat_site_limite('verba') || v_parar; END IF;
  v_teto := COALESCE((x->>'teto_dia')::numeric, 40) / 2;
  IF d.gasto_reais >= v_teto THEN RETURN ml.chat_site_limite('verba', ml.chat_site_avisar_hoje()) || v_parar; END IF;

  IF p_conversa IS NULL THEN
    INSERT INTO ml.chat_site_conversas (modo, endereco_hash) VALUES (p_modo, p_endereco_hash) RETURNING * INTO c;
    UPDATE ml.chat_site_dia SET conversas = conversas + 1 WHERE dia = v_hoje;
  END IF;
  -- A vez desta mensagem: uma por vez; a mensagem e a chamada contam já.
  UPDATE ml.chat_site_conversas
  SET mensagens = mensagens + 1, chamadas = chamadas + 1, ultima_em = now(),
      vez_ate = now() + make_interval(mins => (l->>'vez_minutos')::int)
  WHERE id = c.id RETURNING * INTO c;

  -- O contato sai do texto antes de gravar (trava 136); vai à parte, para o 98.
  x := ml.chat_site_tirar_contato(v_texto);
  INSERT INTO ml.chat_site_mensagens (conversa_id, quem, modo, texto, contexto)
  VALUES (c.id, 'pessoa', p_modo, left(x->>'texto', 2000), p_contexto) RETURNING id INTO v_msg;
  UPDATE ml.chat_site_conversas SET vez_mensagem = v_msg WHERE id = c.id;

  RETURN jsonb_build_object('resultado', 'ok', 'conversa', c.id, 'mensagem', v_msg, 'texto', left(x->>'texto', 2000),
    'contato', CASE WHEN x->>'telefone' IS NOT NULL OR x->>'email' IS NOT NULL
                    THEN jsonb_strip_nulls(jsonb_build_object('telefone', x->>'telefone', 'email', x->>'email')) END,
    'restam', (l->>'mensagens')::int - c.mensagens);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_mensagem(uuid, text, text, jsonb, text) IS 'Workflow 98, antes da IA: o touch point do modo, os campos e os limites com trava (DEC-456, trava 136); abre a conversa (id sorteado aqui) ou reserva a vez; grava a mensagem já sem o contato e devolve o contato achado à parte. O pedido para não ser chamada, depois do contato, segura o contato mesmo com o limite ou a verba estourados (parar ou duvida), e a preferência fica anotada (DEC-506, trava 147); na demonstração também, quando a mensagem fala de contato (DEC-548, DEC-549). Desligado: nada grava.';
REVOKE ALL ON FUNCTION ml.chat_site_mensagem(uuid, text, text, jsonb, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_avisos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v jsonb := '[]'; v_apelido text;
BEGIN
  FOR c IN SELECT * FROM ml.chat_site_conversas WHERE avisar_pedido AND contato_id IS NOT NULL ORDER BY ultima_em LIMIT 10 FOR UPDATE SKIP LOCKED LOOP
    v_apelido := ml.apelido_do_contato(c.contato_id);
    UPDATE ml.chat_site_conversas SET avisar_pedido = false,
      pedido_avisos = pedido_avisos + CASE WHEN c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 0 ELSE 1 END,
      ambiguo_avisos = ambiguo_avisos + CASE WHEN c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 1 ELSE 0 END WHERE id = c.id;
    CONTINUE WHEN v_apelido IS NULL;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'chat_site_pedido', 'detalhe', jsonb_strip_nulls(jsonb_build_object(
      'apelido', v_apelido, 'tipo', CASE WHEN c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 'ambiguo' ELSE c.pedido END, 'frase', c.pedido_frase,
      'ja_escrevi', CASE WHEN EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = c.contato_id AND m.direcao = 'saida' AND m.estado = 'enviada') THEN true END))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_avisos() IS 'O motor (DEC-506, trava 147): os avisos chat_site_pedido ao Jean, a dúvida (segurada) e a preferência de hora ou de meio, com o apelido e a frase da pessoa, até 3 por conversa, e até 2 da frase ambígua da demonstração, à parte.';
REVOKE ALL ON FUNCTION ml.chat_site_avisos() FROM PUBLIC;
