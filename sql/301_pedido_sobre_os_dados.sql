-- 301_pedido_sobre_os_dados.sql — No chat do site da AVX, o pedido de não usar ou apagar os dados pessoais segura a conversa e avisa o
-- Jean de que é sobre os dados (DEC-554, travas 59 e 147; completa a DEC-506 e a DEC-549).
-- Quem usa: o 98 (a "Registrar a mensagem" e a "Ler o histórico"), o motor (a ml.chat_site_ligar) e o 93 (a ml.chat_site_avisos).
-- Pode rodar de novo: sim.
-- Apaga dado: não (quem apaga é o Jean, pelo "esquecer alguém"). Muda dado de produção: não. Nada liga.
-- O que é:
--   1. ml.chat_site_pede_sobre_os_dados: a pessoa pede para não usar, não guardar, não passar ou apagar o que é dela. A pergunta
--      ("vocês usam meus dados para quê?") e a ordem para a casa ("apaga os dados da câmera") não contam.
--   2. A ml.chat_site_anotar_leitura, por onde passam os dois modos, segura (parar, se a regra já dizia, ou duvida) e sempre avisa.
--   3. O pedido dito antes do contato, na mesma conversa, vale quando o contato entra (a ml.chat_site_ligar).
-- Funções recriadas a partir da última versão, a do sql/296: chat_site_anotar_leitura, chat_site_ligar e chat_site_avisos.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.chat_site_conversas ADD COLUMN IF NOT EXISTS pedido_dados boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.chat_site_conversas.pedido_dados IS 'A pessoa pediu no chat do site para não usarem ou apagarem os dados dela (LGPD): a conversa fica segurada, e o aviso ao Jean diz isso (DEC-554, trava 147).';

CREATE OR REPLACE FUNCTION ml.chat_site_pede_sobre_os_dados(p_texto text)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c_aparelho constant text := '(luz|luzes|lampadas?|ar|ar condicionado|tvs?|televis(ao|or|oes)|som|musicas?|cortinas?|persianas?|cameras?|alarmes?|portao|portas?|janelas?|aparelhos?|cenas?|cenario|cinema|quarto|suite|sala|cozinha|varanda|tela|painel|controle|alexa|assistente|campainha|interfone|fechaduras?)';
  c_deixou constant text := '(deixei|passei|dei|informei|mandei|coloquei|escrevi|digitei|enviei|forneci)(?! (a |o |as |os |tudo )?(lig|aces|abert|fechad|apagad|desligad|tocando))';
  c_que constant text := '(dados?|informac(ao|oes)|numeros?|contatos?|telefones?|tel|fone|celular|nome|e ?mails?|cadastro|whats|whatsapp|wpp|zap|registros?|ficha|cpf|endereco|conversas?|mensage(m|ns)|historico)';
  -- O que é da pessoa: "meus dados", "o número que deixei", "tudo sobre mim", "essa conversa"; nunca "meu nome da tela".
  c_dono constant text := '((d[aeo]s?|n[ao]s?|a|o|as|os|tod[ao]s?|qualquer|ess[ae]s?|dess[ae]s?|est[ae]s?|dest[ae]s?|ess[ae]) )*'
    || '((meus?|minhas?|noss[ao]s?) ((propri[ao]s?|numero de|dados de) )?' || c_que || '(?! (d[aeo]s?|n[ao]s?|dess[ae]|dest[ae]) (minha |meu )?' || c_aparelho || ' )'
    || '|dados pessoais|' || c_que || ' (que )?(eu )?(ja )?' || c_deixou || '|(que|tudo que|tudo o que) (eu )?(ja )?(deixei|passei|informei|escrevi|forneci) (aqui|ai|no (chat|site|formulario|cadastro)|pra voces|para voces|com voces)'
    || '|(tudo |' || c_que || ' )?((o )?que (voces |voce |a avx |a equipe )?(tem|tiverem|sabem?|guardam|guardaram|salvaram|pegaram) )?(ai )?(sobre|de|a respeito de) mim|tudo (o )?que (voces|a avx|a equipe) (tem|tiverem|sabem|guardaram|salvaram|pegaram)( (meu|ai))?(?! (lig|aces|d[aeo]s? casa))|tudo (que (e |for |tem |tiver |tiverem )?)?meu(?= )|tudo a meu respeito|nada ((sobre|de|a respeito de) mim|meu|(do )?que (eu )?(escrevi|passei|deixei|informei|coloquei))'
    || '|(ess[ae]|est[ae]|noss[ao]) (conversa|chat|bate papo))';
  c_calma constant text := '((de vez|logo|agora|ai|aqui|ja|hoje|imediatamente|urgente|tambem|completamente|totalmente|definitivamente|voces|tudo|do (sistema|cadastro|banco( de dados)?)|da (base|lista)) )*';
  -- Apagar, no jeito de pedir; "apagam" e "apagaram" contam o que a equipe faz, não pedem.
  c_apagar constant text := '(apag(a|ue|uem|ar|arem|assem)|exclu(a|am|i|ir|irem|issem)|delet(a|e|em|ar|arem|assem)|remov(a|am|e|er|erem|essem)|retir(a|e|em|ar|arem)|tir(a|e|em|ar|arem)|elimin(a|e|em|ar|arem)|limp(a|e|em|ar)|descart(a|e|em|ar)|desconsider(a|e|em|ar)|cancel(a|e|em|ar|arem)|destru(a|am|ir)|risqu(e|em)|esquec(a|am|e|er|erem)|d(a|e|eem|ar) (um )?fim (em|n[ao]s?|a)|sum(a|am|ir) com)';
  c_usar constant text := '(us(e|em|ar|arem|ando|assem)|utiliz(e|em|ar|arem|ando)|compartilh(e|em|ar|arem|ando)|(re)?pass(e|em|ar|arem|ando)|divulg(ue|uem|ar|arem|ando)|vend(a|am|er|erem|endo)|guard(e|em|ar|arem|ando)|armazen(e|em|ar|arem|ando)|salv(e|em|ar|arem|ando)|mant(enham?|er|erem|endo)|fi(que|quem|car|carem|cando) com|trat(e|em|ar|arem|ando)|cadastr(e|em|ar|arem|ando)|registr(e|em|ar|arem|ando)|grav(e|em|ar|arem|ando)|cole(te|tem|tar|tando)|aproveit(e|em|ar|arem|ando)|mex(a|am|er|erem|endo) (com|em)|mand(e|em|ar|arem|ando)|envi(e|em|ar|arem|ando)|exponham?|veja[m]?|ver|acess(e|em|ar|arem|ando)|deix(e|em)|de(em)?|dar|tenham?|coloqu(e|em)|bot(e|em)|(fac(a|am)|fazer|fazerem) (nada|uso|propaganda|mais nada|qualquer coisa) (com|d[aeo]s?))';
  c_nao constant text := '(nao|nem|nunca|jamais|ninguem|proibo|proibido)';
  -- O que cabe entre o "não" e o verbo dito à equipe.
  c_meio constant text := '((mais|nunca|voces|voce|a avx|a equipe|a empresa|avx|ninguem|e|pra|para|podem?|devem?|precisam?|(quero|queria|gostaria|desejo|gosto|autorizo|autorizei|permito|permiti|aceito|admito|concordo|dou permissao|dei permissao|dou autorizacao|dei autorizacao)( mais)?( (que|de que|com que|em|para|pra|a|o))?|que|de|fiquem|ficar|fique|continuem|voltem|a|em hipotese alguma|de jeito nenhum|de forma alguma|eh|por ai) ){0,7}';
  c_quem constant text := '((a|o) )?(voces|ninguem|alguem|avx|equipe|empresa|outra empresa|terceiros|outros|gente)';
  r text[]; s text; t text; v_t text; v_pergunta boolean;
BEGIN
  v_t := regexp_replace(regexp_replace(regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '\m(q|qe)\M', 'que', 'g'), '\mkero\M', 'quero', 'g'), '\m(n|ñ|naum|num)\M', 'nao', 'g');
  v_t := regexp_replace(regexp_replace(v_t, '\m(vcs|ces)\M', 'voces', 'g'), '\m(vc|ce)\M', 'voce', 'g');
  -- "Apaguem, por favor, meus dados" é um trecho só; e o "né?" no fim faz do trecho uma pergunta.
  v_t := regexp_replace(v_t, '[\s,]*\m(por favor|porfavor|por gentileza|pfv|pf)\M[\s,]*(?=[a-z])', ' ', 'g');
  v_t := regexp_replace(v_t, '[\s,]*\m(ne|nao e|certo|correto|verdade|e isso)\M\s*\?', '?', 'g');
  -- "Meu número, não usem".
  v_t := regexp_replace(v_t, '\m((meus?|minhas?) [a-z]+)\s*,\s*(nao|nunca) (?=' || c_usar || '\s*($|[.!,;]))', '\1 nao ', 'g');
  FOR r IN SELECT regexp_matches(v_t, '([^.!?,;:\n()]+)([.!?,;:\n()]*)', 'g') LOOP
    s := ' ' || btrim(regexp_replace(r[1], '[^a-z0-9]+', ' ', 'g')) || ' ';
    CONTINUE WHEN s = '  ';
    v_pergunta := position('?' IN r[2]) > 0 OR s ~ '^ ((e|mas|oi|ola|entao|quero saber|queria saber|gostaria de saber) )*(se|como|quando|onde|qual|quais|quanto|quantos|por que|porque|pra que|para que|o que|quem) (voces|a avx|a equipe|sao|e|ficam?|usam|fazem|funciona|tempo) ';
    -- Já não apagaram o que ela pediu: é o pedido de novo.
    IF s ~ (' nao (apagaram|excluiram|deletaram|removeram|tiraram) (ainda )?' || c_dono || ' ') THEN RETURN true; END IF;
    -- "Não quero passar meu e-mail" e "não quero usar meu celular" são da própria pessoa; "não apaguem meus dados" é o contrário.
    s := regexp_replace(s, ' (quero|queria|gostaria de|vou|posso|preciso|consigo|gosto de|pretendo|sei|lembro de|precisa|precisar|prefiro nao|prefiro) (mais )?(ter que |ficar )?(us|utiliz|pass|d|mand|envi|coloc|bot|cadastr|registr|grav|salv|compartilh|divulg|guard|mex|faz)(ar|er|ando|endo)(?= )', ' faco', 'g');
    s := regexp_replace(s, ' (nao|nem|nunca) ((quero|queria|vou|preciso|precisam?|podem?|e|pra|para|que|voces|se|me|vao|va|mais|a equipe) ){0,5}' || c_apagar || '(?= )', ' guardo', 'g');
    -- O celular como controle da casa, e o aparelho como quem faz: "não quero que a TV mostre meus dados".
    s := regexp_replace(s, ' (meu|o) (celular|telefone)(?= (pra|para|como|de) (lig|abr|control|acend|apag|fech|deslig|tranc|destranc|mov|toc|chave|ver)[a-z]*)', ' controle', 'g');
    s := regexp_replace(s, ' (que )?(a|o|as|os|minha|meu|essa|esse) ' || c_aparelho || '( [a-z]+)? ' || c_usar || '(?= )', ' funciona', 'g');
    s := regexp_replace(s, ' (casa|sistema|automacao|produto|equipamento|aplicativo|app) que nao (?=' || c_usar || ' )', ' funciona ', 'g');

    -- 1. Apagar: o pedido, também como pergunta ("podem apagar meus dados?"), e não a dúvida sobre o que a equipe faz.
    t := s;
    IF v_pergunta THEN
      t := regexp_replace(t, ' (quem|quando|a avx|a empresa|a equipe|o site|o sistema|voces|se) (vai |vao |ja )?' || c_apagar || '(?= )', ' faz', 'g');
      IF t ~ ' (depois|quando|qualquer (hora|momento)|futuramente|mais tarde|um dia|sempre|quanto tempo) ' THEN t := ' '; END IF;
    END IF;
    IF t ~ (' ' || c_apagar || ' ' || c_calma || c_dono || ' ')
       OR t ~ (' (apaguem|excluam|deletem|removam|retirem|eliminem|descartem) ' || c_calma || '(o|os|a|as|todos os) (dados|cadastro|numero|telefone|celular|contato|nome|informacoes|registros?)(?! (d[aeo]s?|n[ao]s?) ((minha|meu) )?(casa|demonstracao|' || c_aparelho || ') ) ')
       OR t ~ (' (quero|queria|gostaria|solicito|peco|exijo|preciso|requeiro|desejo|pedido|pedir|solicitar|faco|favor|providenciem|facam) ([a-z]+ ){0,4}(exclusao|remocao|eliminacao|delecao|descarte|apagamento|retirada|anonimizacao) (total |completa |imediata )?(de )?' || c_dono || ' ')
       OR t ~ (' ' || c_dono || ' ((nao )?(quero|queria|podem?|e pra|e para|tem que|tem de|precisam?|devem?|sejam?|ser|que|completamente|imediatamente|todos) ){1,5}(ser )?(' || c_apagar || '|(apagad|excluid|deletad|removid|eliminad|retirad|esquecid|descartad)[oa]s?) ')
       OR t ~ (' (quero|queria|gostaria de ter|exijo|preciso) ([a-z]+ ){0,2}' || c_dono || ' (apagad|excluid|deletad|removid|eliminad|retirad|esquecid|descartad)[oa]s? ')
       -- "Me apaguem do sistema", "esqueçam de mim", "esqueçam que deixei meu número".
       OR t ~ (' (me (apag|exclu|delet|elimin)(a|ue|uem|am|i|e|em|ar|ir)|me (tir|remov|retir)(a|e|em|am|ar|er)(?= d[aeo] (sistema|base|banco|registros?|arquivos?|cadastro))|(apaguem|excluam|deletem|removam|tirem) eu)( (d[aeo]s?|dess[ae]|dai|daqui|ai)( (sistema|base|cadastro|lista|registros?|arquivos?|voces|banco))?( de (dados|voces|clientes))?( de voces)?)?( (de vez|logo|agora|ja|hoje|entao|obrigad[oa]))* $')
       OR t ~ ' (esquec(a|am|e|er)|finj(a|am)) ((de|que) )?(eu )?(mim|existo|nunca existi|(ja )?(falei|conversei) com (voces|a avx|a equipe)|(ja )?(passei|estive) (por )?aqui|(ja )?entrei em contato) '
       OR t ~ (' (esquec(a|am|e|er)|finj(a|am)|desconsider(a|e|em)|ignor(a|e|em)) (que )?(eu )?(ja |nunca |nao )?((te|lhe|lhes|voces) )?' || c_deixou || ' ([a-z]+ ){0,3}' || c_que || ' ')
       OR t ~ ' (direito (ao|de) (esquecimento|ser esquecid[oa]|exclusao|eliminacao)|direito de (ter|que) ([a-z]+ ){0,4}(apagad|excluid|eliminad)[oa]s?) ' THEN RETURN true; END IF;
    CONTINUE WHEN v_pergunta AND s !~ (' (podem|poderiam|podiam|pode|poderia|da pra|tem como|queria que|gostaria que|quero que) ([a-z]+ ){0,2}nao ([a-z]+ ){0,2}' || c_usar || ' ') AND s !~ (' nao (usem|utilizem|compartilhem|passem|repassem|divulguem|vendam|guardem|salvem|fiquem com) ');

    -- 2. Não usar, não guardar, não passar.
    IF s ~ (' ' || c_nao || ' ' || c_meio || c_usar || ' (mais |nunca mais |nunca |por ai |pra ninguem |para ninguem |a ninguem )?' || c_dono || ' ')
       OR s ~ (' (parem?|para|parar|deixem? de|evitem?|chega) (de )?(ficar )?' || c_usar || ' (mais )?' || c_dono || ' ')
       OR s ~ (' (nao|nem|nunca) (quero|queria|gostaria|autorizo|autorizei|permito|permiti|aceito|aceitei|concordo|consinto|admito|dou|dei) ([a-z]+ ){0,4}(uso|utilizacao|tratamento|compartilhamento|armazenamento|divulgacao|repasse|venda|coleta) ([a-z]+ ){0,3}?' || c_dono || ' ')
       OR s ~ (' (nao|nem) (quero|queria|gostaria de|aceito|autorizo|permito) (mais )?(ter |ver |deixar )?' || c_dono || ' (mais )?(com (voces|a avx|a equipe|ninguem|a empresa|terceiros)|(usad|guardad|salv|registrad|cadastrad|divulgad|compartilhad|passad|repassad|vendid|arquivad|expost|gravad|armazenad)[oa]s?|sendo [a-z]+|em (lista|cadastro|nenhum[a]?|lugar|banco)[a-z ]*|n[ao] (sistema|cadastro|banco|lista|base|site)|circulando|rolando|por ai|ai) ')
       OR s ~ (' (nao|nem) (quero|queria) (mais )?' || c_quem || ' (de voces )?(com|(us|utiliz|compartilh|pass|divulg|guard|tend|vend|mex)[a-z]*(ando|endo|do)( (com|em))?) ' || c_dono || ' ')
       OR s ~ (' ' || c_dono || ' (voces )?(nao|nunca|jamais) ((podem?|devem?|precisam?|quero|autorizo|autorizei|permito|e|pra|para|que|voces|sejam?|ser|mais|a equipe) ){0,5}(' || c_usar || '|(usad|utilizad|guardad|salv|divulgad|compartilhad|passad|repassad|vendid|armazenad|tratad)[oa]s?) ')
       OR s ~ (' nao (dei|deixei|passei|informei) ' || c_dono || ' (pra|para) (isso|ficar|voces|us|receb|propaganda|spam|vend|ninguem)')
       OR s ~ ' (revogo|retiro|cancelo|revogar|retirar|removo) ((o|a|meu|minha|todo|toda|qualquer) )*(consentimento|autorizacao|permissao) '
       OR s ~ (' (nao|nem) (quero|queria|gostaria|autorizo|permito|aceito) (mais )?que ' || c_dono || ' ((nao|mais) )?(seja|fique|continue|esteja|permane[a-z]*|va|circule)m? (?!n[ao]s? ' || c_aparelho || ' )')
       OR s ~ (' (quero|queria|exijo) ' || c_dono || ' fora (d[aeo]s?|dess[ae]|dai) ')
       OR s ~ ('^ ((e|mas|entao|ok|oi|olha|voces|voce|maria) )*(nao|nunca) (usa|utiliza|passa|guarda|salva|compartilha|divulga|vende|registra|cadastra) (mais )?' || c_dono || ' ')
       OR s ~ ' nao (me cadastr(e|em)|(quero|queria) (mais )?ser cadastrad[oa]) '
       OR s ~ ' (nao|nem) (autorizo|autorizei|consinto|consenti|permito) (mais )?(o uso|voces usarem|usarem|que usem)( nada)? $'
       OR s ~ ' lgpd ' AND s ~ ' (exijo|solicito|requeiro|peco|exerco|exercer|exercendo) ' THEN RETURN true; END IF;
  END LOOP;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_pede_sobre_os_dados(text) IS 'O chat do site da AVX, nos dois modos (DEC-554, travas 59 e 147): a pessoa pede para não usar, não guardar, não passar ou apagar os dados dela. A pergunta sobre o uso, o que a própria pessoa não quer informar e a ordem para a casa não contam.';
REVOKE ALL ON FUNCTION ml.chat_site_pede_sobre_os_dados(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_anotar_leitura(p_conversa uuid, p_texto text, p_leitura text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v text := p_leitura; v_frase text; v_ambiguo boolean := p_leitura = 'ambiguo'; v_repetida boolean := false; v_dados constant boolean := ml.chat_site_pede_sobre_os_dados(p_texto);
BEGIN
  -- O pedido sobre os dados (DEC-554) sempre segura e avisa: o parar da regra fica, e o resto vira dúvida, que não promete nada.
  IF v_dados THEN v := CASE WHEN v = 'parar' THEN v ELSE 'duvida' END; v_ambiguo := false; END IF;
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
    pedido_frase = CASE WHEN c.pedido IN ('preferencia', 'whatsapp', 'duvida') OR c.pedido_dados THEN ml.chat_site_juntar_frase(c.pedido_frase, v_frase) ELSE v_frase END,
    parar_em = CASE WHEN v IN ('parar', 'duvida') THEN COALESCE(parar_em, now()) END,
    -- Com uma preferência clara antes, ou uma depois, o aviso é o dela, com as frases juntas.
    pedido_ambiguo = v = 'preferencia' AND v_ambiguo AND (c.pedido IS DISTINCT FROM 'preferencia' OR c.pedido_ambiguo),
    pedido_dados = pedido_dados OR v_dados,
    -- O primeiro pedido sobre os dados avisa sempre, mesmo com o teto gasto. Até 3 avisos por conversa, e até 2 do ambíguo, à parte: a mensagem repetida no limite não enche o WhatsApp do Jean. O que já espera, sai.
    avisar_pedido = avisar_pedido OR (v_dados AND NOT pedido_dados) OR ((v_dados OR v IN ('duvida', 'preferencia')) AND CASE WHEN v_ambiguo THEN ambiguo_avisos < 2 AND NOT v_repetida ELSE pedido_avisos < 3 END)
  WHERE id = c.id;
  PERFORM ml.chat_site_aplicar_pedido(c.id);
  RETURN CASE WHEN v IN ('parar', 'duvida') THEN v END;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_anotar_leitura(uuid, text, text) IS 'O chat do site da AVX (DEC-506, DEC-549, DEC-554, trava 147): o que a ml.chat_site_anotar_pedido fazia, com a leitura já pronta (o ambiguo, só da demonstração, entra como preferência marcada e não repete o aviso da mesma frase): anota na conversa que já tem o contato, com a frase, e aplica no contato ligado; o pedido sobre os dados sempre segura e avisa; devolve parar ou duvida quando segura.';
REVOKE ALL ON FUNCTION ml.chat_site_anotar_leitura(uuid, text, text) FROM PUBLIC;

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
  -- O pedido sobre os dados dito antes, na mesma conversa, vale: quem pediu para apagar pode ter deixado o contato só para ser
  -- achada (DEC-554). Segura e avisa, e o Jean decide.
  IF NOT c.pedido_dados THEN
    FOR m IN SELECT x.texto FROM ml.chat_site_mensagens x
             WHERE x.conversa_id = c.id AND x.quem = 'pessoa' AND x.modo IN ('maria', 'mordomo') AND x.em <= c.contato_em ORDER BY x.id LOOP
      IF ml.chat_site_pede_sobre_os_dados(m.texto) THEN c.pedido_dados := true; v_antes := ml.chat_site_juntar_frase(v_antes, ml.chat_site_frase(m.texto)); END IF;
    END LOOP;
    IF c.pedido_dados THEN
      UPDATE ml.chat_site_conversas SET pedido = CASE WHEN pedido = 'parar' THEN pedido ELSE 'duvida' END, pedido_em = now(), pedido_dados = true, pedido_ambiguo = false,
        parar_em = COALESCE(parar_em, now()), pedido_frase = ml.chat_site_juntar_frase(v_antes, pedido_frase), avisar_pedido = true
      WHERE id = c.id RETURNING parar_em INTO c.parar_em;
    END IF;
    v_antes := NULL;
  END IF;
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
COMMENT ON FUNCTION ml.chat_site_ligar(ml.api_eventos, bigint) IS 'O motor (DEC-504, DEC-506, trava 147): liga a conversa do site que gerou o formulario.enviado da AVX ao contato da marca AVX que o evento criou ou juntou, na mesma transação; sem contato da AVX, sem vínculo. Com o pedido para não ser chamada, ou o pedido sobre os dados, também dito antes do contato (DEC-554), segura o contato.';
REVOKE ALL ON FUNCTION ml.chat_site_ligar(ml.api_eventos, bigint) FROM PUBLIC;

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
      'apelido', v_apelido, 'tipo', CASE WHEN c.pedido_dados THEN 'dados' WHEN c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 'ambiguo' ELSE c.pedido END, 'frase', c.pedido_frase,
      'ja_escrevi', CASE WHEN EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = c.contato_id AND m.direcao = 'saida' AND m.estado = 'enviada') THEN true END))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_avisos() IS 'O motor (DEC-506, trava 147): os avisos chat_site_pedido ao Jean, a dúvida (segurada) e a preferência de hora ou de meio, e o pedido sobre os dados pessoais (DEC-554), com o apelido e a frase da pessoa, até 3 por conversa, e até 2 da frase ambígua da demonstração, à parte.';
REVOKE ALL ON FUNCTION ml.chat_site_avisos() FROM PUBLIC;
