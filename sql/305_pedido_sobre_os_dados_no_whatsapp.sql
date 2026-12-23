-- 305_pedido_sobre_os_dados_no_whatsapp.sql — No WhatsApp, o pedido claro de não usar ou apagar os dados pessoais vai ao Jean como LGPD, e
-- nada por iniciativa dela sai para a pessoa até ele resolver; na dúvida, a conversa segue e ele é avisado (DEC-558, travas 59, 69 e 147).
-- Quem usa: o 20 (a ml.receber_e_atender), o 21 (a ml.supervisao), o 22 (a ml.motivo_de_descarte), o 54 (a ml.esquecer_contato) e o 98.
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Nenhuma conversa muda de estado no Merge: só a mensagem que chega depois é lida.
-- O que é:
--   1. ml.leitura_sobre_os_dados_no_whatsapp: claro, duvida ou nada. Só o claro pausa sozinho.
--   2. ml.entrada_sobre_os_dados: na chegada, em qualquer conversa individual com contato; o claro abre a escalada de LGPD de sempre
--      (a ml.escalar_contato); a dúvida só avisa, uma vez por conversa por dia. Um erro nela nunca perde a mensagem.
--   3. Enquanto a escalada espera, a iniciativa para o mesmo número, por outra conversa, também não sai.
--   4. A despedida do "esquecer alguém" sai também para quem estava pausado ou segurado.
--   5. O leitor do chat do site: mais jeitos de pedir, e sem a lentidão da mensagem cheia de vírgulas (com a ml.chat_site_ler_pedido).
-- Funções recriadas a partir da última versão: chat_site_pede_sobre_os_dados (sql/301), chat_site_ler_pedido (sql/255), receber_e_atender
--   (sql/201), supervisao (sql/248), motivo_de_descarte (sql/261), esquecer_contato (sql/191).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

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
    || '|(meus?|minhas?) conta(?! d[aeo] )|(dados?|informac(ao|oes)|numeros?|registros?|cadastros?) (meus?|minhas?)'
    || '|dados pessoais|' || c_que || ' (que )?(eu )?(ja )?' || c_deixou || '|tudo (o )?que (eu )?(ja )?((te|lhe|voces) )?' || c_deixou || '|(que|tudo que|tudo o que) (eu )?(ja )?(deixei|passei|informei|escrevi|forneci) (aqui|ai|no (chat|site|formulario|cadastro)|pra voces|para voces|com voces)'
    || '|(tudo |' || c_que || ' )?((o )?que (voces |voce |a avx |a equipe )?(tem|tiverem|sabem?|guardam|guardaram|salvaram|pegaram) )?(ai )?(sobre|de|a respeito de) mim|tudo (o )?que (voces|a avx|a equipe) (tem|tiverem|sabem|guardaram|salvaram|pegaram)( (meu|ai))?(?! (lig|aces|d[aeo]s? casa))|tudo (que (e |for |tem |tiver |tiverem )?)?meu(?= )|tudo a meu respeito|nada ((sobre|de|a respeito de) mim|meu|(do )?que (eu )?(escrevi|passei|deixei|informei|coloquei))'
    || '|(ess[ae]|est[ae]|noss[ao]) (conversa|chat|bate papo))';
  c_calma constant text := '((de vez|logo|agora|ai|aqui|ja|hoje|imediatamente|urgente|tambem|completamente|totalmente|definitivamente|voces|tudo|do (sistema|cadastro|banco( de dados)?)|da (base|lista)) )*';
  -- Apagar, no jeito de pedir; "apagam" e "apagaram" contam o que a equipe faz, não pedem.
  c_apagar constant text := '(apag(a|ue|uem|ar|arem|assem)|exclu(a|am|i|ir|irem|issem)|delet(a|e|em|ar|arem|assem)|remov(a|am|e|er|erem|essem)|retir(a|e|em|ar|arem)|tir(a|e|em|ar|arem)|elimin(a|e|em|ar|arem)|limp(a|e|em|ar)|descart(a|e|em|ar)|desconsider(a|e|em|ar)|cancel(a|e|em|ar|arem)|destru(a|am|ir)|risqu(e|em)|esquec(a|am|e|er|erem)|jog(a|ue|uem|ar) fora|d(a|e|eem|ar) (um )?fim( (em|n[ao]s?|a))?|sum(a|am|ir) com)';
  c_usar constant text := '(us(e|em|ar|arem|ando|assem)|utiliz(e|em|ar|arem|ando)|compartilh(e|em|ar|arem|ando)|(re)?pass(e|em|ar|arem|ando)|divulg(ue|uem|ar|arem|ando)|vend(a|am|er|erem|endo)|guard(e|em|ar|arem|ando)|armazen(e|em|ar|arem|ando)|salv(e|em|ar|arem|ando)|mant(enham?|er|erem|endo)|fi(que|quem|car|carem|cando) com|trat(e|em|ar|arem|ando)|cadastr(e|em|ar|arem|ando)|registr(e|em|ar|arem|ando)|grav(e|em|ar|arem|ando)|cole(te|tem|tar|tando)|aproveit(e|em|ar|arem|ando)|mex(a|am|er|erem|endo) (com|em)|mand(e|em|ar|arem|ando)|envi(e|em|ar|arem|ando)|exponham?|veja[m]?|ver|acess(e|em|ar|arem|ando)|deix(e|em)|de(em)?|dar|tenham?|coloqu(e|em)|bot(e|em)|(fac(a|am)|fazer|fazerem) (nada|uso|propaganda|mais nada|qualquer coisa) (com|d[aeo]s?))';
  c_nao constant text := '(nao|nem|nunca|jamais|ninguem|proibo|proibido)';
  -- O que cabe entre o "não" e o verbo dito à equipe.
  c_meio constant text := '((mais|nunca|voces|voce|a avx|a equipe|a empresa|avx|ninguem|e|pra|para|podem?|devem?|precisam?|(quero|queria|gostaria|desejo|gosto|autorizo|autorizei|permito|permiti|aceito|admito|concordo|dou permissao|dei permissao|dou autorizacao|dei autorizacao)( mais)?( (que|de que|com que|em|para|pra|a|o))?|que|de|fiquem|ficar|fique|continuem|voltem|a|em hipotese alguma|de jeito nenhum|de forma alguma|eh|por ai) ){0,7}';
  c_quem constant text := '((a|o) )?(voces|ninguem|alguem|avx|equipe|empresa|outra empresa|terceiros|outros|gente)';
  r text[]; s text; t text; v_t text; v_pergunta boolean; v_errado boolean; v_n int := 0;
BEGIN
  v_t := ml.simplificar(left(COALESCE(p_texto, ''), 6000));
  IF v_t !~ '(dado|informac|n(u|ú)?mero|contato|tel|fone|cel|nome|mail|cadastr|wh?ats|wpp|zap|registr|ficha|cpf|endereco|convers|mensag|historico|conta|mim|me|meu|minha|noss|chat|papo|eu|autoriz|permi|consen|consin|lgpd|direito|tudo|ser|aqui)' THEN RETURN false; END IF;
  v_t := regexp_replace(regexp_replace(regexp_replace(v_t, '\m(q|qe)\M', 'que', 'g'), '\mkero\M', 'quero', 'g'), '\m(n|ñ|naum|num)\M', 'nao', 'g');
  v_t := regexp_replace(regexp_replace(v_t, '\m(vcs|ces)\M', 'voces', 'g'), '\m(vc|ce)\M', 'voce', 'g');
  -- "Apaguem, por favor, meus dados" é um trecho só; e o "né?" no fim faz do trecho uma pergunta.
  v_t := regexp_replace(v_t, '[\s,]*\m(por favor|porfavor|por gentileza|pfv|pf)\M[\s,]*(?=[a-z])', ' ', 'g');
  v_t := regexp_replace(v_t, '[\s,]*\m(ne|nao e|certo|correto|verdade|e isso)\M\s*\?', '?', 'g');
  -- "Meu número, não usem".
  v_t := regexp_replace(v_t, '\m((meus?|minhas?) [a-z]+)\s*,\s*(nao|nunca) (?=' || c_usar || '\s*($|[.!,;]))', '\1 nao ', 'g');
  v_errado := v_t ~ '\m(numero|telefone|celular|contato|whats|whatsapp|e-?mail) ((ta|esta|e|foi|que (passei|deixei)) )*(errado|trocado|de outra pessoa)\M|\m(numero|telefone|celular|contato|whats|whatsapp|e-?mail) nao (e|eh) (o )?meu\M|\m(errei|troquei) (o|meu) (numero|telefone|contato)\M';
  FOR r IN SELECT regexp_matches(v_t, '([^.!?,;:\n()]+)([.!?,;:\n()]*)', 'g') LOOP
    s := ' ' || btrim(regexp_replace(r[1], '[^a-z0-9]+', ' ', 'g')) || ' ';
    -- O trecho sem palavra de pedir ou sem nada da pessoa não é lido (o filtro barato), e até 8 trechos por mensagem.
    CONTINUE WHEN s !~ '(apag|exclu|delet|remo[vc]|retir| tir|elimin|limp|descart|desconsid|cancel|destru|risqu|esquec| fim | sum|desaparec| sai|jog(a|u)| us|utiliz|compartilh|pass|divulg|vend|guard|armazen|salv|mant| fi|trat|cadastr|registr|grav|cole|aproveit| mex| mand| envi|expon| vej| ver | acess| deix| de | dee?m? | dar | tenha|coloqu| bot| fa[cz]|autoriz|permi|consent|consint|direito|lgpd| fora |anonim|finj|ignor| (nao|nem) (quero|queria) | quero | circul)'
      OR NOT v_errado AND s !~ '(dado|informac|numero|contato| tel | tele| fone|celular| nome|mail|cadastr|whats| wpp| zap|registro| ficha| cpf |endereco|convers|mensage|historico| conta | mim | me | meus? | minhas? | noss| chat | bate papo| eu |autoriz|permiss|consent|consint|permito|lgpd|direito|tudo| ser | uso | aqui | usem)';
    v_n := v_n + 1; EXIT WHEN v_n > 8;
    v_pergunta := position('?' IN r[2]) > 0 OR s ~ '^ ((e|mas|oi|ola|entao|quero saber|queria saber|gostaria de saber) )*(se|como|quando|onde|qual|quais|quanto|quantos|por que|porque|pra que|para que|o que|quem) (voces|a avx|a equipe|sao|e|ficam?|usam|fazem|funciona|tempo) ';
    -- "Não quero passar meu e-mail" e "não quero usar meu celular" são da própria pessoa; "não apaguem meus dados" é o contrário.
    s := regexp_replace(s, ' (quero|queria|gostaria de|vou|posso|preciso|consigo|gosto de|pretendo|sei|lembro de|precisa|precisar|prefiro nao|prefiro) (mais )?(ter que |ficar )?(us|utiliz|pass|d|mand|envi|coloc|bot|cadastr|registr|grav|salv|compartilh|divulg|guard|mex|faz)(ar|er|ando|endo)(?= )', ' faco', 'g');
    s := regexp_replace(s, ' (nao|nem|nunca) ((quero|queria|vou|preciso|precisam?|podem?|e|pra|para|que|voces|se|me|vao|va|mais|a equipe) ){0,5}' || c_apagar || '(?= )', ' guardo', 'g');
    -- O celular como controle da casa, e o aparelho como quem faz: "não quero que a TV mostre meus dados".
    s := regexp_replace(s, ' (meu|o) (celular|telefone)(?= (pra|para|como|de) (lig|abr|control|acend|apag|fech|deslig|tranc|destranc|mov|toc|chave|ver)[a-z]*)', ' controle', 'g');
    s := regexp_replace(s, ' (que )?(a|o|as|os|minha|meu|essa|esse) ' || c_aparelho || '( [a-z]+)? ' || c_usar || '(?= )', ' funciona', 'g');
    s := regexp_replace(s, ' (casa|sistema|automacao|produto|equipamento|aplicativo|app) que nao (?=' || c_usar || ' )', ' funciona ', 'g');

    -- 1. Apagar: o pedido, também como pergunta ("podem apagar meus dados?"), e não a dúvida sobre o que a equipe faz.
    -- O que é da pessoa vira uma marca só: cada conferência abaixo fica curta (DEC-558).
    s := regexp_replace(s, ' ' || c_dono || '(?= )', ' @', 'g');
    t := s;
    -- Já não apagaram o que ela pediu: é o pedido de novo.
    IF s ~ (' nao (apagaram|excluiram|deletaram|removeram|tiraram) (ainda )?' || '@ ') THEN RETURN true; END IF;
    IF v_pergunta THEN
      t := regexp_replace(t, ' (quem|quando|a avx|a empresa|a equipe|o site|o sistema|voces|se) (vai |vao |ja )?' || c_apagar || '(?= )', ' faz', 'g');
      IF t ~ ' (depois|quando|qualquer (hora|momento)|futuramente|mais tarde|um dia|sempre|quanto tempo) ' THEN t := ' '; END IF;
    END IF;
    IF t ~ (' ' || c_apagar || ' ' || c_calma || '((a|o|as|os) [a-z]+ e )?' || '@' || ' ')
       OR t ~ (' (apaguem|excluam|deletem|removam|esquecam) ' || c_calma || 'tudo (o )?que (eu )?(ja )?(disse|falei|contei|conversei) ')
       OR t ~ (' (quero|queria|gostaria|prefiro|exijo) que ' || '@' || ' (suma|sumam|sumisse|sumissem|desaparecam?|saiam?) (?!d[aeo]s? ' || c_aparelho || ' )')
       OR t ~ ' (quero|queria|gostaria de|prefiro|preciso) ser (esquecid|apagad|excluid|deletad)[oa] '
       -- "Esse número não é meu, apaguem", "passei o número errado, apaga": o que apagar foi dito antes.
       OR v_errado AND t ~ ' (apag(a|ue|uem)|exclu(a|am|i)|delet(a|e|em)|remov(a|am|e)|tir(a|e|em)|esquec(a|am|e))( (ele|isso|ai|dai|de vez|logo|obrigad[oa]|por favor|o numero|esse numero|da lista|do (sistema|cadastro)))* $'
       OR t ~ (' (apaguem|excluam|deletem|removam|retirem|eliminem|descartem) ' || c_calma || '(o|os|a|as|todos os) (dados|cadastro|numero|telefone|celular|contato|nome|informacoes|registros?)(?! (d[aeo]s?|n[ao]s?) ((minha|meu) )?(casa|demonstracao|' || c_aparelho || ') ) ')
       OR t ~ (' (quero|queria|gostaria|solicito|peco|exijo|preciso|requeiro|desejo|pedido|pedir|solicitar|faco|favor|providenciem|facam) ([a-z]+ ){0,4}(exclusao|remocao|eliminacao|delecao|descarte|apagamento|retirada|anonimizacao) (total |completa |imediata )?(de )?' || '@' || ' ')
       OR t ~ (' ' || '@' || ' ((nao )?(quero|queria|podem?|e pra|e para|tem que|tem de|precisam?|devem?|sejam?|fossem?|ser|que|completamente|imediatamente|todos) ){1,5}(ser )?(' || c_apagar || '|(apagad|excluid|deletad|removid|eliminad|retirad|esquecid|descartad)[oa]s?) ')
       OR t ~ (' (quero|queria|gostaria de ter|exijo|preciso) ([a-z]+ ){0,2}' || '@' || ' (apagad|excluid|deletad|removid|eliminad|retirad|esquecid|descartad)[oa]s? ')
       -- "Me apaguem do sistema", "esqueçam de mim", "esqueçam que deixei meu número".
       OR t ~ (' (me (apag|exclu|delet|elimin)(a|ue|uem|am|i|e|em|ar|ir)|me (tir|remov|retir)(a|e|em|am|ar|er)(?= d[aeo] (sistema|base|banco|registros?|arquivos?|cadastro))|(apaguem|excluam|deletem|removam|tirem) eu)( (d[aeo]s?|dess[ae]|dai|daqui|ai)( (sistema|base|cadastro|lista|registros?|arquivos?|voces|banco))?( de (dados|voces|clientes))?( de voces)?)?( (de vez|logo|agora|ja|hoje|entao|obrigad[oa]))* $')
       OR t ~ ' (esquec(a|am|e|er)|finj(a|am)) ((de|que) )?(eu )?(mim|existo|nunca existi|(ja )?(falei|conversei) com (voces|a avx|a equipe)|(ja )?(passei|estive) (por )?aqui|(ja )?entrei em contato) '
       OR t ~ (' (esquec(a|am|e|er)|finj(a|am)|desconsider(a|e|em)|ignor(a|e|em)) (que )?(eu )?(ja |nunca |nao )?((te|lhe|lhes|voces) )?' || c_deixou || ' ([a-z]+ ){0,3}(@|' || c_que || ') ')
       OR t ~ ' (direito (ao|de) (esquecimento|ser esquecid[oa]|exclusao|eliminacao)|direito de (ter|que) ([a-z]+ ){0,4}(apagad|excluid|eliminad)[oa]s?) ' THEN RETURN true; END IF;
    CONTINUE WHEN v_pergunta AND s !~ (' (podem|poderiam|podiam|pode|poderia|da pra|tem como|queria que|gostaria que|quero que) ([a-z]+ ){0,2}nao ([a-z]+ ){0,2}' || c_usar || ' ') AND s !~ (' nao (usem|utilizem|compartilhem|passem|repassem|divulguem|vendam|guardem|salvem|fiquem com) ');

    -- 2. Não usar, não guardar, não passar.
    IF s ~ (' ' || c_nao || ' ' || c_meio || c_usar || ' (mais |nunca mais |nunca |por ai |pra ninguem |para ninguem |a ninguem )?' || '@' || ' ')
       OR s ~ (' (parem?|para|parar|deixem? de|evitem?|chega) (de )?(ficar )?' || c_usar || ' (mais )?' || '@' || ' ')
       OR s ~ (' (nao|nem|nunca) (quero|queria|gostaria|autorizo|autorizei|permito|permiti|aceito|aceitei|concordo|consinto|admito|dou|dei) ([a-z]+ ){0,4}(uso|utilizacao|tratamento|compartilhamento|armazenamento|divulgacao|repasse|venda|coleta) ([a-z]+ ){0,3}?' || '@' || ' ')
       OR s ~ (' (nao|nem) (quero|queria|gostaria de|aceito|autorizo|permito) (mais )?(ter |ver |deixar )?' || '@' || ' (mais )?(com (voces|a avx|a equipe|ninguem|a empresa|terceiros)|(usad|guardad|salv|registrad|cadastrad|divulgad|compartilhad|passad|repassad|vendid|arquivad|expost|gravad|armazenad)[oa]s?|sendo [a-z]+|em (lista|cadastro|nenhum[a]?|lugar|banco)[a-z ]*|n[ao] (sistema|cadastro|banco|lista|base|site)|circulando|rolando|por ai|ai) ')
       OR s ~ (' (nao|nem) (quero|queria) (mais )?' || c_quem || ' (de voces )?(com|(us|utiliz|compartilh|pass|divulg|guard|tend|vend|mex)[a-z]*(ando|endo|do)( (com|em))?) ' || '@' || ' ')
       OR s ~ (' ' || '@' || ' (voces )?(nao|nunca|jamais) ((podem?|devem?|precisam?|quero|autorizo|autorizei|permito|e|pra|para|que|voces|sejam?|ser|mais|a equipe) ){0,5}(' || c_usar || '|(usad|utilizad|guardad|salv|divulgad|compartilhad|passad|repassad|vendid|armazenad|tratad)[oa]s?) ')
       OR s ~ (' nao (dei|deixei|passei|informei) ' || '@' || ' (pra|para) (isso|ficar|voces|us|receb|propaganda|spam|vend|ninguem)')
       OR s ~ (' (nao (tem|tenho|dou|dei|receberam|deram)|sem) (a )?(minha |nenhuma )?(permissao|autorizacao|consentimento|direito) (pra|para|de) (voces )?' || c_usar || ' @ ')
       OR s ~ ' (revogo|retiro|cancelo|revogar|retirar|removo) ((o|a|meu|minha|todo|toda|qualquer) )*(consentimento|autorizacao|permissao) '
       OR s ~ (' (nao|nem) (quero|queria|gostaria|autorizo|permito|aceito) (mais )?que ' || '@' || ' ((nao|mais) )?(seja|fique|continue|esteja|permane[a-z]*|va|circule)m? (?!n[ao]s? ' || c_aparelho || ' )')
       OR s ~ (' (quero|queria|exijo) ' || '@' || ' fora (d[aeo]s?|dess[ae]|dai) ')
       OR s ~ ('^ ((e|mas|entao|ok|oi|olha|voces|voce|maria) )*(nao|nunca) (usa|utiliza|passa|guarda|salva|compartilha|divulga|vende|registra|cadastra) (mais )?' || '@' || ' ')
       OR s ~ ' nao (me cadastr(e|em)|(quero|queria) (mais )?ser cadastrad[oa]) '
       OR s ~ ' (nao|nem) (autorizo|autorizei|consinto|consenti|permito) (mais )?(o uso|voces usarem|usarem|que usem)( nada)? $'
       OR s ~ ' lgpd ' AND s ~ ' (exijo|solicito|requeiro|peco|exerco|exercer|exercendo) ' THEN RETURN true; END IF;
  END LOOP;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_pede_sobre_os_dados(text) IS 'O chat do site da AVX, nos dois modos, e o WhatsApp (DEC-554, DEC-558, travas 59, 69 e 147): a pessoa pede para não usar, não guardar, não passar ou apagar os dados dela. A pergunta sobre o uso, o que a própria pessoa não quer informar e a ordem para a casa não contam.';
REVOKE ALL ON FUNCTION ml.chat_site_pede_sobre_os_dados(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_ler_pedido(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  -- As palavras da casa: só contam como casa perto do verbo, nunca sozinhas.
  c_casa constant text := '(luz|luzes|lampadas?|iluminacao|ar|arcondicionado|tvs?|televis(ao|or|oes)|som|sons|musicas?|caixas?|cortinas?|persianas?|cameras?|alarmes?|aquecedor(es)?|aquecimento|ventilador(es)?|bombas?|piscina|banheira|sauna|motor(es)?|portao|portoes|portas?|janelas?|aparelhos?|leds?|fitas?|spots?|abajur|lustres?|sistema|tomadas?|cafeteira|forno|fogao|geladeira|irrigacao|jardim|chuveiro|exaustor|sensor(es)?|robo|aspirador|maquinas?|interfone|campainha|elevador|despertador|assistente|alexa|cenas?|casa|quarto|sala|cozinha|varanda|gerador|fechaduras?|controle|interruptor(es)?|projetor)';
  c_v constant text := '((cham|lig|procur|contat|telefon|retorn)arem|escreverem|responderem|cham(e|em|a|ar|ando)|lig(ue|uem|a|ar|ando)|procur(e|em|a|ar|ando)|contat(e|em|ar)|contact(e|em|ar)|escrev(a|am|er|endo)|incomod(e|em)|perturb(e|em)|importun(e|em|ar)|telefon(e|em|ar)|retorn(e|em|ar)|respond(a|am|er)|avis(e|em|ar))';
  c_nao constant text := '(nao|nem|ninguem|nunca|jamais)';
  -- O que cabe entre o "não" e o verbo.
  c_meio constant text := '((mais|e|precisam?|precisar|precisava|preciso|quero|queria|quer|gostaria|necessario|pode|podem|deve|devem|de|para|pra|que|voces|vcs|ninguem|favor|a equipe|alguem|ficar?|fiquem|fique|tentem?|voltem?|eh?|tem|era|a|gosto|autorizei|autorizo|permito|admito|curto|suporto|pensem?|em|necessidade|precisao|motivo|porque) ){0,5}';
  c_quem constant text := '((a|o|os|as|um|uma) )?(equipe|alguem|ninguem|nenhuma?|voces|vcs|avx|empresa|pessoal|gente|vendedor[a-z]*|consultor[a-z]*|atendentes?|maria|time|outra pessoa|qualquer pessoa)( (de|da|do) [a-z]+| [a-z]+)?';
  c_canal constant text := '(fixo|whats|whatsapp|wpp|zap|zapzap|mensage(m|ns)|msgs?|texto|escrito|e ?mails?|sms|telefone|celular|ligacao|ligacoes|telefonemas?|video ?chamada)';
  c_zap constant text := '(whats|whatsapp|wpp|zap|zapzap|mensage(m|ns)|msgs?|texto|escrito)';
  c_outro constant text := '(fixo|e ?mails?|sms|telefone|celular|ligacao|ligacoes|telefonemas?|video ?chamada)';
  c_hora constant text := '(antes d[aeo]s?|depois d[aeo]s?|a partir d[aeo]s?|ate (as|a|o|segunda|sexta|amanha)|so (de|a|as|pela|no|na|depois|amanha|apos)( |$)|apos (as|o)|entre (as )?[0-9]|as [0-9]{1,2}|[0-9]{1,2} ?(h|hs|hrs|horas?)( |$)|[0-9]{1,2}h[0-9]{2}|agora|hoje|amanha|de manha|de madrugada|da manha|da tarde|da noite|(a|de|pela|na|no) (manha|tarde|noite|madrugada|almoco)|cedo|mais tarde|muito tarde|meio dia|fim de semana|finais de semana|fins de semana|sabados?|domingos?|feriados?|segunda|terca|quarta|quinta|sexta|(essa|esta|proxima|outra) semana|semana que vem|mes que vem|ano que vem|horario|durante|enquanto|expediente|a toda hora|toda hora|o tempo todo|todo dia|todos os dias)';
  v_orig text; v_t text; s text; v_fim text; r text[]; v_nu text;
  v_todo text := '';        -- a mensagem sem os trechos da casa, uma barra entre os trechos
  v_resto text;             -- sem os pedidos: onde o convite é procurado
  v_pare boolean := false; v_pedido boolean := false; v_solto boolean := false; v_convite boolean := false;
  v_hora boolean := false; v_firme boolean := false; v_pergunta boolean; v_casa boolean := false; v_so boolean := false; v_rede boolean := false;
BEGIN
  -- O jeito de escrever no celular ("nao kero q me xamem").
  v_t := regexp_replace(regexp_replace(regexp_replace(ml.simplificar(p_texto), '\m(q|qe)\M', 'que', 'g'), '\mkero\M', 'quero', 'g'), '\m(n|ñ|naum|num)\M', 'nao', 'g');
  v_t := regexp_replace(regexp_replace(regexp_replace(v_t, '\mx(am[a-z]+)\M', 'ch\1', 'g'), '\mlig(e|em|en|uen)\M', 'liguem', 'g'), '\m(cham|procur|mand)en\M', '\1em', 'g');
  v_t := regexp_replace(regexp_replace(v_t, '\mmim (?=(cham|lig|procur|mand|deix)[a-z]+)', 'me ', 'g'), '\m(vcs|cês|ces)\M', 'voces', 'g');
  -- "Não esqueçam meu contato" é o contrário do pedido.
  v_t := regexp_replace(v_t, '\m(nao|nem) (vao |podem? )?(se )?(esquec|apag|remov|delet|exclu|tir|cancel|perc|perd|descart|risc)[a-z]*( d[eo])?(?=( (o|a|os|as))? (meus?|minhas?) )', 'guardem', 'g');
  -- "Não tenho interesse em receber ligações", "sem interesse em contato", "não me interessa ser contatado": o mesmo que
  -- "não quero", só quando o que vem depois é ser chamada ("não tenho interesse em cortina" fica como está).
  v_t := regexp_replace(v_t, '\m((nao|nem|nunca) (tenho|temos|ha|tem|vejo) ((mais|nenhum|o|menor|qualquer|muito) ){0,3}interesse|sem ((mais|nenhum|o|menor|qualquer|muito) ){0,2}interesse|(nao|nem) (me|nos) interessa( mais)?|(nao|nem) (estou|to|tou|estamos|fiquei) (mais )?interessad[oa]s?) ((em|de|por|no|na|nos|nas) )?(mais )?(?=((que )?((' || c_quem || ') )?me ' || c_v
    || '|que ((' || c_quem || ') )?entr(e|em) em contato|(ser|sermos) (mais )?(chamad|contatad|contactad|procurad|incomodad|perturbad|importunad)[oa]s?(?! (de|pel[oa]s?)\M)|(receber|ter) ((mais|nenhuma?|qualquer|o|a|os|as|um|uma|seu|sua|suas|tipo|de|novos?|novas?|outros?|outras?) ){0,3}('
    || c_canal || '|contatos?|retornos?|chamadas?|propagandas?|ofertas?|nada)|(falar|conversar) (mais )?com (ninguem|voces|a equipe|vendedor[a-z]*)|((mais|nenhuma?|qualquer|seu|sua|tipo|de) ){0,3}(contatos?|ligacao|ligacoes|telefonemas?|retornos?)(?! (com|eletric|sec|visual|magnetic|na|no|de|da|do)))\M)', 'nao quero ', 'g');
  v_orig := btrim(regexp_replace(v_t, '[^a-z0-9]+', ' ', 'g'));
  IF v_orig = '' THEN RETURN 'nada'; END IF;
  -- A palavra sozinha ("pare", "chega", "sair"): só vale quando é a mensagem inteira (o "x" na frente a desfaz).
  IF (ml.conferir_entrada(v_orig)->>'sair')::boolean AND NOT (ml.conferir_entrada('x ' || v_orig)->>'sair')::boolean THEN RETURN 'parar'; END IF;

  v_t := regexp_replace(v_t, '\m(nao|nem)\s*[,;.!]+', ' ', 'g');
  FOR r IN SELECT regexp_matches(v_t, '([^.!?,;:\n()]+)([.!?,;:\n()]*)', 'g') LOOP
    s := ' ' || btrim(regexp_replace(r[1], '[^a-z0-9]+', ' ', 'g')) || ' '; v_fim := r[2];
    CONTINUE WHEN s = '  ';
    v_pergunta := position('?' IN v_fim) > 0;
    v_casa := v_casa OR s ~ (' ' || c_casa || ' ');
    -- O trecho sem palavra nenhuma de contato, de saída ou de negação só entra no texto inteiro (DEC-558: 500 letras com vírgulas).
    IF s !~ '(lig|cham|mand|mensag|msg|envi|avis|retorn|procur|respon|entr| toc|incomod|perturb|import|contat|contact|escrev|telefon|insist|receb|quer|gostaria|prec|fal|conver|sair|saiu|saida| tir|cancel|remov|exclu|apag|delet|descad|retir|bloq|esquec|stop|unsub| par[aei]|chega|disso| paz | nao | nem | nunca | jamais |ninguem| sem | lista|autoriz| me | se | que |quando)' THEN
      v_todo := v_todo || s || '|'; CONTINUE;
    END IF;

    -- 1. O QUE É DA CASA sai da leitura, trecho a trecho.
    -- Ligar um aparelho ("ligue a luz", "me liga a tv", "ligar sozinho"); com o "me", só com o nome do aparelho.
    s := regexp_replace(s, ' (me )?lig(ar|ue|uem|a|am|ando)(?= (mais )?((a|o|as|os|um|uma|na|no|nas|nos|ess[ae]s?|est[ae]s?|aquel[ae]s?|tudo|todas?|todos?|toda a|minhas?|meus?) ){0,3}(' || c_casa || '|sozinh[oa]s?|junt[oa]s?|automatic[a-z]*|sem querer) )', ' acender', 'g');
    s := regexp_replace(s, '(?<! me) lig(ar|ue|uem|a|am|ando)(?= (tudo|nada|isso|ess[ae]s?|aquel[ae]s?|quando|se|toda vez|sempre que|de repente|direto) )', ' acender', 'g');
    -- O aparelho é quem faz: "a câmera para de mandar imagem", "a campainha me chama", "quero que o ar não ligue". Só com
    -- ele como sujeito ("o preço da câmera" não é). O subjuntivo ("ligue", "mandem", "parem") sem um "que" antes é ordem
    -- para a equipe, não para o aparelho; o "não me liga mais" também.
    IF s !~ ' nao me ((cham|lig|mand|procur|escrev|envi)[a-z]+ mais|liguem|chamem|mandem|procurem|escrevam|enviem|contatem) ' THEN
      s := regexp_replace(s, '((^| (a|o|as|os|um|uma|minha|meu|essa|esse|nossa|nosso|algum|alguma)| que| se| quando)( (outra|outro|nova|novo))? ' || c_casa || '( (da|de|do|na|no|la|aqui|nova|novo) [a-z]+| (?!(e|mas|entao|por|ai|so)\M)[a-z]+)?( (nao|que|nunca|ja|so|tambem|fica|precisa|pode|vai|deve))*) (par(a|am|ar) de |me |se )?(lig(a|am)|cham(a|am)|mand(a|am)|envi(a|am)|avis(a|am)|retorn(a|am)|procur(a|am)|respond(e|em)|entr(a|am)|toc(a|am)|incomod(a|am)|perturb(a|am)|(lig|cham|mand|envi|avis|retorn|procur|entr|respond|toc|incomod|perturb)(ar|er|ando|endo))(?= )', '\1 funciona', 'g');
      s := regexp_replace(s, '( que ((a|o|as|os|um|uma|minha|meu|essa|esse|nenhuma?|nada) )?' || c_casa || '( (da|de|do|na|no|la|aqui|nova|novo) [a-z]+| (?!(e|mas|entao|por|ai|so)\M)[a-z]+)?( (nao|nunca|so|tambem|fique|possa|deva))*) (par(e|em) de |me |se )?(lig|cham|mand|envi|avis|retorn|procur|entr|respond|toc|incomod|perturb)[a-z]*(?= )', '\1 funciona', 'g');
    END IF;
    s := regexp_replace(s, ' par(a|e|am|em|ar) de (?=funciona )', ' ', 'g');
    -- O aviso que a automação manda: "não quero que mande aviso", "mensagem na tela", "não me mande nada quando a câmera".
    s := regexp_replace(s, ' (mande|mandem|manda|mandar|envie|enviem|receber)(?= ((mais|nenhum|nenhuma|um|uma|o|a|os|as|tanto|tanta) )*(avisos?|alertas?|notificac[a-z]*|sinal|imagem|imagens|sol|calor|visitas?|vento|chuva|barulho|claridade|conta) )', ' ter', 'g');
    s := regexp_replace(s, ' mensage(m|ns)(?= (na|no|nas|nos|da|do) (tela|painel|' || c_casa || ') )', ' coisa', 'g');
    IF s ~ (' (quando|toda vez que|sempre que|cada vez que|se) ((a|o|as|os|algum|alguma|alguem|um|uma) )?' || c_casa || ' ')
       OR s ~ (' (quando|toda vez que|sempre que|cada vez que) (alguem|algum|uma pessoa|o cachorro|o gato) .*' || c_casa || ' ') THEN
      s := regexp_replace(s, ' (mande|mandem|manda|mandar|envie|enviem|avise|avisem|ligue|liga|chame|chama)(?= )', ' ter', 'g');
    END IF;
    -- O que incomoda não é a equipe: "o barulho não me incomoda", "não quero ser incomodada pelo barulho".
    IF s ~ ' nao me (incomoda|perturba)(m)? (o|a|os|as|se|que|ter|nem|esse|essa|isso|em) '
       OR s ~ ' (barulho|ruido|som|cheiro|claridade|sol|calor|frio|cor|preco|valor|isso|isto|nada|obra|prazo)( [a-z]+){0,3} nao me (incomoda|perturba) ' THEN
      s := regexp_replace(s, ' nao me (incomoda|perturba)(?=m? )', ' tudo bem', 'g');
    END IF;
    s := regexp_replace(s, ' (incomodad|perturbad|procurad|chamad)[oa]s?(?= (pel[oa]s?|com|por) ((o|a|os|as|um|uma|esse|essa|tanto|tanta|muito|muita) )*(barulhos?|ruidos?|claridade|sol|calor|vizinh[oa]s?|poeira|cachorros?|mosquitos?|vento|gente na rua|' || c_casa || ') )', ' cansada', 'g');
    -- "Não quero ser incomodado enquanto durmo, dá pra silenciar a campainha?": é do aparelho, só com ele e o silenciar na mensagem.
    IF ' ' || v_orig || ' ' ~ (' ' || c_casa || ' ') AND ' ' || v_orig ~ ' (silenci|mut(a|e|o)|desativ|deslig|bloquei|abaix|cal(a|e|ar)\M|sem (som|barulho|tocar)|nao toc|modo )' THEN
      s := regexp_replace(s, ' (incomodad|perturbad|importunad|acordad)[oa]s?(?= (enquanto|quando|na hora|durante|dormindo|de noite|a noite|de madrugada) )', ' cansada', 'g');
    END IF;
    -- O jeito de falar: "me chame de senhora", "me chama a atenção", "me tira uma dúvida".
    s := regexp_replace(s, ' me cham[a-z]+(?= de (?!(novo|volta|jeito|forma|maneira|madrugada|manha|tarde|noite|dia|graca|segunda|terca|quarta|quinta|sexta|sabado|domingo)\M))', ' tratar', 'g');
    s := regexp_replace(s, ' (me )?cham[a-z]+(?= ((a|muito|muita|tanto|tanta|mais) ){0,2}atencao )', ' destaca', 'g');
    s := regexp_replace(s, ' me (tira|tire|tirem)(?= (uma?|da|do|a|essa) (duvida|serio) )', ' explica', 'g');
    -- Sair de casa, tirar um item da lista, o contato que é toque.
    s := regexp_replace(s, ' (quando|se|sempre que|toda vez que|na hora que|antes de|cada vez que)( eu| a gente)? (quero|quiser|queria) sair(?= )', ' saida', 'g');
    s := regexp_replace(s, ' quero sair(?= (de|do|da|pra|para|sem|cedo|e|com|a) (?!(lista|chat|cadastro|conversa|grupo|base|sistema)\M))', ' saida', 'g');
    IF s !~ ' (me tirar|meu|minha) ' AND s ~ (' tirar da lista (de|a|o|as|os|um|uma|essa|esse|aquela|aquele) |' || c_casa || ' .*tirar da lista ') THEN
      s := regexp_replace(s, ' tirar da lista(?= )', ' trocar', 'g');
    END IF;
    s := regexp_replace(s, ' contato(?= (visual|eletrico|fisico|direto|com (a|o|as|os) (agua|sol|chuva|piso|chao|parede|pele|fogo|' || c_casa || ')) )', ' toque', 'g');

    -- "Se não me ligarem, eu escrevo" não é pedido.
    s := regexp_replace(s, ' (se|caso) (voces |a equipe |ninguem )?nao me(?= )', ' talvez me', 'g');

    -- 3a. A conferência do "pare" do WhatsApp, no que sobrou.
    IF (ml.conferir_entrada(btrim('x' || s))->>'sair')::boolean THEN v_pare := true; END IF;
    -- O "não" seguido de um verbo sem dizer a quem ("não precisa ligar", "não liguem"): é o trecho inteiro.
    v_nu := btrim(regexp_replace(s, ' (oi|ola|olha|gente|pessoal|entao|bem|bom|pensando|ok|ta|favor|por|pf|pfv|obrigad[oa]|obg|desculpa|mais|ja|agora|maria|mas|e|tambem|voces|viu|tao|so)(?= )', '', 'g'));
    -- "Não perturbe", dito à equipe; o "modo não perturbe" do interfone é da casa.
    IF v_nu ~ '^(nao|nem|nunca|jamais) (e (pra|para) )?(perturb|incomod|importun)(e|em|ar)( (a|aqui|nos))?$'
       AND ' ' || v_orig !~ ' (modo|cena|botao|tecla|funcao|placa|aviso|luz|luzinha|opcao|letreiro)( (de|do|da|o|a|um|uma|chamad[oa]|tipo|escrito|escrita|com))* nao (perturb|incomod)' THEN
      v_pedido := true; s := ' pedido ';
    ELSIF v_nu ~ ('^' || c_nao || ' ((precisam?|e pra|e para|era para|quero que|quero|precisava|e necessario) )?(cham|lig|procur|telefon|retorn|respond|contat|escrev)(e|em|ue|uem|ar|er|a|am)( nao)?$')
       OR v_nu ~ '^(pare|parem|para) de (chamar|ligar|procurar|telefonar|escrever|insistir)$' THEN
      -- "Retornar", "contatar" e o plural são da equipe; o "ligar" e o "chamar" no singular podem ser da casa.
      IF v_nu ~ '(retorn|contat|respond|telefon|liguem|chamem|procurem|escrev|precisam|insistir)' THEN v_pedido := true;
      ELSE v_solto := true; END IF;
      s := ' pedido ';
    END IF;
    -- A pergunta com "não" é convite ou cobrança ("vocês não podem me ligar hoje?"), nunca o pedido.
    IF v_pergunta AND NOT v_pare THEN s := regexp_replace(s, ' (nao|nem)(?= )', '', 'g'); END IF;
    v_todo := v_todo || s || '|';
  END LOOP;

  -- 3b. OS PEDIDOS, com o verbo dito para a pessoa. Cada um vira " pedido " para o convite não ser achado dentro dele.
  v_resto := v_todo;
  -- "Não me chamem", "não precisa me ligar", "não quero que me procurem", "parem de me ligar".
  v_resto := regexp_replace(v_resto, ' ' || c_nao || ' ' || c_meio || 'me ' || c_v || '(?= )', ' pedido', 'g');
  v_resto := regexp_replace(v_resto, ' (parem?|parar|para|evitem?|evitar) (de )(ficar )?me (' || c_v || '|incomodar|perturbar|mandar|encher)(?= )', ' pedido', 'g');
  v_resto := regexp_replace(v_resto, ' evitem? me ' || c_v || '(?= )', ' pedido', 'g');
  -- "Não quero que a equipe me chame", "não quero ninguém me ligando", "não quero que alguém entre em contato".
  v_resto := regexp_replace(v_resto, ' (nao|nem) (quero|queria|gostaria|preciso|precisa|desejo) (mais )?((de )?que )?' || c_quem || ' (fique |fiquem |venha |volte |voltem )?(a )?(me ' || c_v || '|entr(e|em|ando) em contato|(ligue|liguem|ligando) (pra|para) mim)(?= )', ' pedido', 'g');
  -- "Não liguem pra mim", "não falem comigo".
  v_resto := regexp_replace(v_resto, ' (' || c_nao || '|parem? de|para de) ' || c_meio || '(' || c_v || '|fal(e|em|ar)|mand(e|em|ar)|envi(e|em|ar))( mensage(m|ns)| nada| msg)? (mais )?((pra|para|p) (mim|(o )?meu (numero|telefone|celular|zap|whats|whatsapp|email|e mail))|(pro|no|ao) meu (numero|telefone|celular|zap|whats|whatsapp|email|e mail)|comigo)(?= )', ' pedido', 'g');
  -- "Não mandem mensagem", "não me mande WhatsApp", "não quero ligação", "sem ligações, por favor".
  v_resto := regexp_replace(v_resto, ' (' || c_nao || '|parem? de|para de) ' || c_meio || '(me )?(mand(e|em|a|ar|ando)|envi(e|em|ar)|receber) ((mais|nenhuma?|por|no|um|uma) ){0,2}(' || c_canal || '|nada|propagandas?|ofertas?|promoc[a-z]*)(?= )', ' pedido', 'g');
  v_resto := regexp_replace(v_resto, ' (nao|nem) (quero|desejo|preciso|precisa|gosto|aceito|atendo) ((mais|de|nenhuma?|nenhum|qualquer|tipo|forma|por|receber|ter|sua|suas|outro|outra) ){0,5}(ligacao|ligacoes|telefonemas?|mensage(m|ns)|contatos?|retorno|whats|whatsapp|zap)(?= )', ' pedido', 'g');
  v_resto := regexp_replace(v_resto, ' (nao|nem) (quero|desejo) (mais )?(falar|conversar) (mais )?com (ninguem|voces|vcs|a equipe|vendedor[a-z]*)(?= )', ' pedido', 'g');
  -- "Não quero ser chamada", "prefiro não ser contatada".
  v_resto := regexp_replace(v_resto, ' ' || c_nao || ' ' || c_meio || '(ser|serem|seja|fosse) (mais )?(chamad|contatad|contactad|procurad|incomodad|perturbad|importunad)[oa]s?(?! de)(?= )', ' pedido', 'g');
  -- "Não entrem em contato", "não precisa retornar", "não precisa dar retorno".
  v_resto := regexp_replace(v_resto, ' (' || c_nao || '|parem? de|para de) ' || c_meio || '(me )?((entr(ar|e|em|ando)|entra|fa(z|zer|ca|cam)|ter|manter|mantenham) (mais )?(em )?contato|(dar|deem|dando) (mais )?(um )?retorno|retorn(ar|em|e)( (o|a|meu|minha) (contato|ligacao))?)(?= )', ' pedido', 'g');
  -- "Apaguem meu número", "cancela o contato", "dispenso o contato".
  v_resto := regexp_replace(v_resto, ' (apag(a|ar|ue|uem)|remov(a|am|e|er)|tir(a|ar|e|em)|exclu(a|am|i|ir)|delet(a|ar|e|em)|esquec(a|am|e|er)|retir(a|ar|e|em)|risc(a|ar)|risqu(e|em)|descart(a|ar|e|em)|jog(a|ue|uem) fora|desconsider(a|ar|e|em)) ((o|os|a|as|esse|este) )?(meus?|minhas?) (numero|contato|telefone|celular|cadastro|dados|zap|whats|whatsapp|nome|email|e mail)(?= )', ' pedido', 'g');
  v_resto := regexp_replace(v_resto, ' (cancel(a|ar|e|em|o|ado)|dispens(o|ar|a|e|em|amos)|desconsider(a|ar|e|em)|suspend(a|am|er)|esquec(a|am|e|er)|nao aceito|nao autorizo|abro mao d[oe]) ((o|a|os|as|esse|essa|este|esta|qualquer|meu|minha|todo|futuro|futuros|pedido de) ){0,3}(contatos?|ligacao|ligacoes|telefonemas?|retornos?|atendimento|mensage(m|ns)|chamada|cadastro)(?= )', ' pedido', 'g');
  -- "Me tirem da lista de vocês", "sem contato, por favor".
  v_resto := regexp_replace(v_resto, ' (me (tir|remov|exclu|retir|descadastr|risc|delet|apag)[a-z]+|(tir|remov|exclu|retir|descadastr|risc|delet|apag)[a-z]+ me) (da|do|dessa|desta|desse|deste|daqui|dai|de) ?(lista|cadastro|sistema|base|grupo|contatos|voces|agenda|mailing)?(?= )', ' pedido', 'g');
  v_resto := regexp_replace(v_resto, '(^|\|)( (por favor|entao|mas|e|quero|prefiro|melhor|fico|ficar))* (sem|zero|nada de) ((mais|nenhuma?|qualquer|tipo|de) ){0,3}(contatos?|ligacao|ligacoes|telefonemas?|mensage(m|ns)|retorno)( (por favor|pf|ok|comigo|de voces|obrigad[oa]|por enquanto|agora|ta))* (?=\|)', '\1 pedido ', 'g');
  v_resto := regexp_replace(v_resto, ' chega de (tanta |tanto |mais )?(mensage(m|ns)|ligacao|ligacoes|contato|telefonemas?|whats|whatsapp|zap)(?= )', ' pedido', 'g');
  v_resto := regexp_replace(v_resto, '(?<! nao) me esquec(a|am|e|em)(?= (\||por favor|de vez|ai|pf))| nao (me )?ench(a|am|e|em) (o |meu |mais )*(saco|paciencia)(?= )', ' pedido', 'g');
  -- "Não liguem antes do meio-dia": sem o "me", com a hora logo depois, e nada da casa na mensagem.
  IF NOT v_casa THEN
    v_resto := regexp_replace(v_resto, ' ' || c_nao || ' ' || c_meio || '((cham|lig|procur|telefon|escrev|retorn)(e|em|ue|uem|ar|er|a|am)|(perturb|incomod)(e|em|ar))(?= (mais )?' || c_hora || ')', ' pedido', 'g');
  END IF;
  v_resto := regexp_replace(v_resto, ' me deix(a|e|em) (em paz|quiet[oa])(?= )', ' pedido', 'g');
  IF v_resto <> v_todo THEN v_pedido := true; END IF;
  -- A rede: sobrou um "não" e, no mesmo trecho, "me ligar" ou parecido, dito de um jeito que a leitura não conhece. Na
  -- dúvida, segura e avisa. Fora os "não" que chamam ("não esqueçam", "não demorem", "não tem problema").
  v_rede := v_resto ~ ' (nao|nem|ninguem|nunca)( (?!(esquec|deix|hesit|demor|problem|vej|som[ae]|suma|import|incomod|custa|vergonha|tard|perc|mas|porem|entao|e|que horas|sei|entend|vao|vai|pod|quando|por|temos|pressa|pedido|se)[a-z]*)[a-z]+){1,6} me (cham|lig|procur|contat|telefon)[a-z]* ';
  -- O verbo solto: com a casa na mensagem é da casa; sem ela, é dúvida.
  IF v_solto AND v_casa AND NOT v_pedido AND NOT v_pare THEN v_solto := false; END IF;

  -- 2. O CONVITE e o LIMITE, no que não é pedido.
  v_convite := v_resto ~ ' (me|mim) (cham(a|e|em|ar)|lig(a|ar|ue|uem)|mand(a|e|em|ar)|escrev(a|am|e|er)|procur(a|e|em|ar)|respond(a|am|e|er)|retorn(a|e|em|ar)|envi(a|e|em|ar)|contat(e|em|ar)) '
    OR v_resto ~ ' (pode|podem|podia|podiam|poderiam|conseguem|consegue|fiquem a vontade para|quero que|queria que|gostaria que|espero que|aguardo que) ((me|voces|vcs|sim|entao|a equipe|so|ja) ){0,2}(cham(e|em|ar)|lig(ue|uem|ar)|mand(e|em|ar)|escrev(am|er|a)|respond(am|er|a)|entr(ar|em|e) em contato|retorn(ar|em|e)|procur(ar|em|e)) '
    OR v_resto ~ ' (aguardo|espero|fico no aguardo|esperando|aguardando|quero|queria|gostaria de|prefiro|aceito) ((o|a|um|uma|do|pelo|seu|sua|de) ){0,3}(contato|retorno|ligacao|aguardo) '
    OR v_resto ~ '(^|\|) (por favor |entao |mas |e |sim ){0,2}(chamem|liguem|escrevam|respondam|retornem|mandem|entrem em contato|entre em contato) '
    OR v_resto ~ (' (falar|conversar|falo|converso|combinamos|resolver|respondo|atendo) ((so|melhor|bem|por|pelo|pela|no|na|mais) ){1,3}' || c_canal || ' ');
  -- O meio que ela quer: "prefiro mensagem", "só por e-mail", "pelo WhatsApp mesmo", "manda por e-mail".
  v_so := v_resto ~ (' (prefiro|pode ser|pode vir|preferia|preferimos|melhor|so|somente|apenas|de preferencia|preferencia|preferencialmente|exclusivamente|tem que ser|sempre) ((que|por|pelo|pela|no|na|via|a|o|uma|um|me|seja|for|falem|mandem|mande|falar|responder|receber|atendo|respondo|vejo|uso) ){0,4}' || c_canal || ' ')
    OR v_resto ~ (' (cham[a-z]+|lig[a-z]+|mand[a-z]+|escrev[a-z]+|respond[a-z]+|fal[a-z]+|envi[a-z]+|contato|retorn[a-z]+)( [a-z]+){0,4} (por|pelo|pela|no|na|via|um|uma|o) ' || c_canal || ' ')
    OR v_resto ~ (' ' || c_canal || ' (e|eh|seria|fica) (bem )?(melhor|mais facil|mais pratico|preferivel) ')
    OR v_resto ~ (' (mand[a-z]+|envi[a-z]+|respond[a-z]+) ' || c_canal || ' ')
    OR v_resto ~ ('\| ?(pelo|por|via|no|so no|so pelo) ' || c_canal || ' (mesmo |por favor |e melhor |ta bom )?\|');
  -- Quem não usa o WhatsApp quer outro meio.
  IF v_resto ~ (' (nao|nem) (uso|tenho|vejo|olho) (muito |mais )?(o |a )?' || c_zap || ' ') THEN
    v_so := true;
    v_resto := regexp_replace(v_resto, ' (nao|nem) (uso|tenho|vejo|olho) (muito |mais )?(o |a )?' || c_zap || '(?= )', ' fixo', 'g');
  END IF;
  v_convite := v_convite OR v_so;
  -- A hora: num trecho sobre ser chamada, ou num trecho curto só com ela; nunca num trecho da casa. O "a partir de agora"
  -- não é limite.
  FOREACH s IN ARRAY string_to_array(v_resto, '|') LOOP
    s := regexp_replace(s, ' (a partir de|de) (agora|hoje)( em diante| pra frente| para frente)?(?= )', ' desde', 'g');
    CONTINUE WHEN s !~ (' ' || c_hora);
    CONTINUE WHEN s ~ (' ' || c_casa || ' ');
    IF s ~ (' pedido | me ' || c_v || ' | (contato|retorno|chamem|liguem|chamar|ligar|falar|conversar|atender|atendo|posso|disponivel|livre|retornem|mandem|ligacao) ')
       OR array_length(string_to_array(btrim(s), ' '), 1) <= 5 AND (v_pedido OR v_pare OR v_solto OR v_convite) THEN
      v_hora := true;
      v_convite := v_convite OR s ~ ' (atendo|atender|falar|disponivel|livre) ' AND s ~ ' (so|consigo|posso|estou|fico|melhor|hoje|depois) ';
    END IF;
  END LOOP;
  -- O que torna o pedido firme: "nunca", "nem de dia", "desisti", "já fechei com outra", "a toda hora".
  v_firme := v_todo ~ ' (nunca|jamais|de jeito nenhum|de forma alguma|em hipotese alguma|em hipotese nenhuma|desisti|perdi o interesse|nem (hoje|amanha|nunca|(de|a|por|no|na) [a-z]+)) '
    OR v_todo ~ ' (nao tenho|sem|nao ha|perdi|acabou) (mais )?(o )?interesse | ja (fechei|contratei|comprei|resolvi) | nao quero mais (nada|saber|o projeto|o orcamento) ';

  -- A DECISÃO.
  IF v_pare THEN RETURN CASE WHEN v_convite OR (v_hora AND NOT v_firme) THEN 'duvida' ELSE 'parar' END; END IF;
  IF v_pedido THEN
    IF v_firme AND NOT v_convite THEN
      RETURN CASE WHEN v_hora AND v_todo ~ ' (so|somente|apenas) (de|a|as|pela|no|na|depois|apos|amanha) ' THEN 'preferencia' ELSE 'parar' END;
    END IF;
    IF v_firme THEN RETURN 'duvida'; END IF;
    IF v_todo ~ ' (a toda hora|toda hora|o tempo todo|todo dia|todos os dias) ' AND NOT v_convite THEN RETURN 'duvida'; END IF;
    IF v_hora THEN RETURN 'preferencia'; END IF;
    IF v_convite THEN
      -- Quer o WhatsApp no lugar da ligação: a resposta da ficha serve. Qualquer outro meio, não.
      RETURN CASE WHEN v_resto ~ (' ' || c_zap || ' ') AND v_resto !~ (' ' || c_outro || ' ') THEN 'whatsapp' ELSE 'preferencia' END;
    END IF;
    RETURN 'parar';
  END IF;
  IF v_rede THEN RETURN 'duvida'; END IF;
  IF v_solto THEN RETURN CASE WHEN v_convite AND v_resto ~ (' ' || c_zap || ' ') AND NOT v_hora THEN 'whatsapp' WHEN v_convite OR v_hora THEN 'preferencia' ELSE 'duvida' END; END IF;
  IF v_convite AND v_hora THEN RETURN 'preferencia'; END IF;
  IF v_so AND v_resto ~ (' ' || c_outro || ' ') AND v_resto !~ (' ' || c_zap || ' ') THEN RETURN 'preferencia'; END IF;
  RETURN CASE WHEN v_convite THEN 'convite' ELSE 'nada' END;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_ler_pedido(text) IS 'O chat do site da AVX (DEC-506, trava 147): o que a pessoa disse sobre ser chamada, na mensagem inteira: nada, convite, whatsapp, preferencia (hora ou outro meio), parar ou duvida (segura e avisa o Jean). O que fala da casa não conta; o que a conferência do "pare" reconhece sempre segura.';
REVOKE ALL ON FUNCTION ml.chat_site_ler_pedido(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.leitura_sobre_os_dados_no_whatsapp(p_texto text, p_rxsync boolean DEFAULT false)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text := ml.simplificar(left(COALESCE(p_texto, ''), 6000));
  c_coisa constant text := '(dados?( pessoais)?|informac(ao|oes)|cadastros?|numeros?|telefones?|celular(es)?|contatos?|nomes?|conversas?|mensage(m|ns)|historicos?|fichas?|registros?|e-?mails?|cpf|prontuarios?|fotos?)';
  c_deles constant text := '(pacientes?|clientes?|profissiona(l|is)|medic[oa]s?|dentistas?|psicolog[oa]s?|secretarias?|funcionari[oa]s?|recepcionistas?|colegas?|soci[oa]s?|clinicas?|consultorios?|assistente|agenda|pagamento|cobranca|cartao|acesso|login|teste)';
  c_apagar constant text := '(apag(a|ue|uem|ar|arem|assem)|exclu(a|am|i|ir|irem|issem)|delet(a|e|em|ar|arem|assem)|remov(a|am|e|er|erem|essem)|elimin(a|e|em|ar|arem|assem)|retir(a|e|em|ar|arem|assem)|tir(a|e|em|ar|arem|assem))';
  c_usar constant text := '(us|utiliz|compartilh|guard|armazen|divulg|repass)(e|em|ar|arem|assem)|vend(a|am|er|erem)|fi(quem|que) com|tenham';
  c_calma constant text := '((de vez|logo|agora|ai|ja|hoje|imediatamente|tambem|definitivamente|completamente|voces) )*';
  -- O objeto claro: "meus dados", "minhas informações", "tudo sobre mim"; nunca "meus dados da planilha" nem "meus dados móveis".
  c_lugar constant text := '(voces|cadastro|sistema|base|banco|lista|registros?|site|empresa|avx|rxsync|nada|ninguem|nenhum|propaganda|marketing|spam|demonstracao)';
  c_dados constant text := '((d[oa]s?|tod[oa]s|os|as|qualquer|todo) )*(meus dados( todos)?( pessoais)?|minhas informacoes( pessoais)?|dados? (pessoais )?meus?|tudo (o )?(que (voces |voce |a avx |a rxsync )?(tem|tiverem|tiver|sabem?|guardam|guardaram) )?(sobre|de) mim|(dados|informacoes) (que (voces )?(tem|tiverem) )?(sobre|de) mim)'
    || '(?! (moveis|bancarios|fiscais|(d[aeo]s?|dess[ae]s?|dest[ae]s?|n[ao]s?|ness[ae]|nest[ae]|para|pra|pro) (?!' || c_lugar || ' )))';
  c_numero constant text := '((d?os?|meu numero de|numero de) )*meus? (numero|telefone|celular|contato|whats|whatsapp|zap)( de (telefone|celular|whatsapp))?';
  c_ini constant text := '^ ((oi|ola|bom|boa|dia|tarde|noite|e|mas|entao|agora|ja|pedi|moca|moco|gente|maria|voces|voce|pode|podem|poderia|poderiam|quero|queria|gostaria|peco|solicito|exijo|preciso|favor|que|de|pra|para|eu|desisti|sim|ok|obrigad[oa]|nao tenho (mais )?interesse|nao quero mais( nada)?) )*';
  c_fim constant text := '( (((d[aeo]s?|n[ao]s?|dess[ae]|de) )?(cadastro|sistema|base|lista|banco( de dados)?|registros?|voces|rxsync|avx)|dai|ai|agora|hoje|ja|logo|por favor|de vez|urgente|obrigad[oa]|imediatamente|mais|nunca mais|(para|pra) (mais )?nada|tambem|entao|e (o )?(meu )?(nome|telefone|numero|celular|e ?mail)))* $';
  -- "Não usem meu número agora" é adiamento: no parar de usar, o fim não aceita a hora.
  c_fim_usar constant text := replace(c_fim, '|agora|hoje|ja|logo|', '|');
  c_nao constant text := '(nao|nunca|jamais|ninguem) ((voces|mais|e|pra|para|podem|pode|autorizo|autorizo que|permito que|aceito que|quero que|queria que|gostaria que|de jeito nenhum|a|nunca) ){0,4}';
  c_quero constant text := '(quero|queria|gostaria|solicito|peco|exijo|requeiro|pedir|pedido|solicitar)';
  r text[]; s text; v_sinal boolean; v_claro boolean := false; v_n int := 0; v_pergunta boolean;
BEGIN
  -- O filtro barato: sem palavra de pedir e palavra de dado, nada a ler.
  IF t !~ '(apag|exclu|delet|remo[vc]|retir|tir|elimin|esquec|descart|desconsid|risc|risqu|jog|sum|desaparec|us[aeo]|utiliz|compartilh|pass|divulg|vend|guard|armazen|salv|cadastr|registr|fi(que|c)|tenha|mand|envi|autoriz|permi|consen|consin|direito|lgpd|fora|cancel|limp|destru|finj|ignor|mex|expo|de(em|ixem)|nao quero (mais )?meu)'
     OR t !~ '(dado|informac|numero|telefone|tel|fone|celular|contato|nome|mail|cadastr|whats|wpp|zap|conta|mim|registro|ficha|cpf|endereco|convers|historico|autoriz|permiss|consen|consin|lgpd|direito|esquec|me |tudo)' THEN RETURN 'nada'; END IF;
  t := regexp_replace(regexp_replace(regexp_replace(regexp_replace(t, '\m(q|qe)\M', 'que', 'g'), '\m(n|ñ|naum|num)\M', 'nao', 'g'), '\m(vcs|ces)\M', 'voces', 'g'), '\mkero\M', 'quero', 'g');
  t := regexp_replace(t, '[\s,]*\m(por favor|porfavor|por gentileza|pfv|pf)\M[\s,]*(?=[a-z])', ' ', 'g');
  -- Os dados dos pacientes, dos clientes ou do cartão de quem escreve: não são o pedido do titular.
  t := regexp_replace(t, '\m((tod[ao]s )?(os|as|o|a|meus?|minhas?|noss[oa]s?|uns|umas?|um) )?' || c_coisa || '( [a-z]+)? (d[eoa]s?|dess[ea]s?|dest[ea]s?|daquel[ea]s?) ((um|uma|uns|umas|meus?|minhas?|noss[oa]s?|algum|alguma|outr[oa]|cada) )?' || c_deles || '\M', 'coisa', 'g');
  t := regexp_replace(t, '\m((o|a|os|as|tod[oa]s) )*' || c_coisa || ' (del[ea]s?)\M|\m(meus?|minhas?|noss[oa]s?) dados (bancarios|fiscais|moveis)\M', 'coisa', 'g');
  -- A mensagem escrita errada e o cancelamento do serviço não são sobre os dados.
  t := regexp_replace(t, '\m((o|a|os|as|ess[ea]s?|est[ea]s?|ultim[ao]) )*(minhas? |noss[ao]s? )?(ultim[ao] )?(mensage(m|ns)|msgs?|pergunta|resposta|audio|foto)\M', 'coisa', 'g');
  t := regexp_replace(t, '\mcancel(a|e|em|ar|arem|o)\M', 'encerrar', 'g');
  -- O sinal de correção, de adiamento, de condição ou de recado de outra pessoa: nunca pausa sozinho.
  v_sinal := regexp_replace(t, '\m(outr[oa]s?) (empresa|sistema|fornecedor|solucao|opcao|lugar|marca)\M', '', 'g')
    ~ ('\m(errad[oa]s?|errei|engan[a-z]*|sem querer|corrig[a-z]*|correc[a-z]*|corret[oa]|certo|nov[oa]s?|outr[oa]s?|antig[oa]s?|velh[oa]|anterior(es)?|atual(iz[a-z]*)?|refaz[a-z]*|troc[a-z]*|troqu[a-z]*|mudei|mudou|no lugar|em vez|ess[ea] aqui|est[ea] aqui|e ess[ea]|e est[ea]|ess[ea] (e|eh)|est[ea] (e|eh)|us(a|e|em) (o|a|ess[ea]|est[ea])|criar|recriar'
    || '|ainda|por enquanto|depois|antes|quando|enquanto|ate|amanha|mais tarde|por (h?ora)|esper[ae][a-z]*|primeiro|agora nao|a nao ser|senao|caso|so (se|para|pra|quando|depois)|se (eu|voces|nao|for|der|precisar|quiser)|eu (ligo|chamo|falo|mando|passo)|mas (podem?|pode ser|me)'
    || '|(pacientes?|clientes?|ela|ele|mae|pai|marido|esposa|funcionari[oa]|alguem) (me )?(pediu|pediram|disse|falou|mandou|perguntou|escreveu|quer|quis))\M');
  -- "Não apaguem meus dados" é o contrário do pedido; "não quero passar meu telefone" é da própria pessoa.
  t := regexp_replace(t, '\m(nao|nem|nunca) ((quero|queria|vou|preciso|precisam?|podem?|e|pra|para|que|voces|se|me|vao|va|mais) ){0,4}' || c_apagar || '\M', 'guardo', 'g');

  FOR r IN SELECT x.m FROM (SELECT regexp_matches(t, '([^.!?,;:\n()]+)([.!?,;:\n()]*)', 'g') AS m) x
           WHERE x.m[1] ~ '(dado|informac|numero|telefone|celular|contato|nome|whats|zap| mim)'
             AND x.m[1] ~ '(apag|exclu|delet|remo[vc]|elimin|retir|tir|us[aeo]|utiliz|compartilh|guard|armazen|divulg|repass|vend|fique|fiquem|tenham)' LIMIT 8 LOOP
    v_n := v_n + 1;
    s := ' ' || btrim(regexp_replace(r[1], '[^a-z0-9]+', ' ', 'g')) || ' ';
    v_pergunta := position('?' IN r[2]) > 0 OR s ~ ' (como|onde|quando|quem|qual|quais|se|sera que|por que|porque) ';
    CONTINUE WHEN v_pergunta AND s !~ ' (podem|pode|poderiam|poderia|podiam|da para|da pra|tem como|conseguem) ' OR s ~ ' (como|onde|quando|quem) ';
    IF s ~ (' ' || c_apagar || ' ' || c_calma || c_dados || ' ')
       OR s ~ (c_ini || c_apagar || ' ' || c_calma || c_numero || c_fim)
       OR s ~ (c_ini || '(apaguem|excluam|deletem|removam) ' || c_calma || '(o )?meu nome' || c_fim)
       OR s ~ (' ' || c_quero || ' ([a-z]+ ){0,3}(exclusao|remocao|eliminacao|apagamento) (total |completa |imediata )?(de )?' || c_dados || ' ')
       OR s ~ (c_ini || '(a )?(exclusao|remocao|eliminacao) d[eo] ' || c_numero || c_fim)
       OR s ~ (' ' || c_quero || ' (que )?' || c_dados || ' ((sejam|fossem) )?(apagad|excluid|deletad|removid|eliminad)[oa]s ') THEN v_claro := true; EXIT; END IF;
    CONTINUE WHEN v_pergunta;
    IF s ~ (' ' || c_nao || '(' || c_usar || ') (mais )?' || c_dados || ' ')
       OR s ~ (c_ini || c_nao || '(us|utiliz)(e|em|a|ar|arem) (mais )?' || c_numero || c_fim_usar)
       OR s ~ (' (parem?|para|parar) de (usar|utilizar|guardar|compartilhar|divulgar|vender) ' || c_dados || ' ')
       OR s ~ (c_ini || '(parem?|para|parar) de (usar|utilizar) ' || c_numero || c_fim_usar)
       OR s ~ (' (nao (autorizo|autorizei|permito|concordo com|aceito)|revogo|proibo) (mais )?(o )?(uso|tratamento|compartilhamento|armazenamento) ' || c_dados || ' ') THEN v_claro := true; EXIT; END IF;
  END LOOP;
  IF v_claro AND NOT v_sinal THEN RETURN 'claro'; END IF;
  IF v_claro THEN RETURN 'duvida'; END IF;

  -- A dúvida: a leitura larga do chat, sem quem corrige ou adia o próprio número, e sem o uso do painel da RXSync.
  IF t ~ '\m(nao e|nao eh) (o )?(meu|minha)\M' AND t ~ '\m(us(a|e|em)|anot(a|e|em)|salv(a|e|em)|cham(a|e|em)|lig(a|ue|uem)) ' THEN RETURN 'nada'; END IF;
  IF v_sinal AND t !~ '\m(numero|telefone|celular|contato|whats|whatsapp) ((ta|esta|e|foi) )*(errado|trocado|nao e meu|nao eh meu)\M'
     OR t ~ '\m(numero|telefone|contato|celular) (antigo|velho|anterior)\M' OR t ~ '\mo certo (e|eh)\M' THEN
    t := regexp_replace(t, '\m((o|a|os|as|ess[ea]|est[ea]) )?(meus?|minhas?) (numero|telefone|celular|contatos?|whats|whatsapp|zap|wpp|e-?mail|nome|endereco|cadastro|conta|ficha)\M', 'coisa', 'g');
  END IF;
  IF p_rxsync AND t !~ '\m(de|com) voces\M' AND t ~ '\m(como|onde|consigo|posso|quero|queria|gostaria de|preciso|vou|da pra|da para|tem como|painel|plataforma|sistema|tela|menu|botao|conect[a-z]*|desconect[a-z]*|qr|configur[a-z]*|integrac[a-z]*)\M' THEN
    t := regexp_replace(t, '\m((o|a|os|as|ess[ea]s?|est[ea]s?) )?(meus?|minhas?|noss[oa]s?|ess[ea]|est[ea]) (numero|telefone|celular|contatos?|whats|whatsapp|zap|wpp|e-?mail|nome|endereco|cadastro|conversas?|historico|registros?|ficha|chat|conta)\M', 'coisa', 'g');
  END IF;
  RETURN CASE WHEN ml.chat_site_pede_sobre_os_dados(t) THEN 'duvida' ELSE 'nada' END;
END
$fn$;
COMMENT ON FUNCTION ml.leitura_sobre_os_dados_no_whatsapp(text, boolean) IS 'O pedido sobre os dados pessoais no WhatsApp (DEC-558, travas 59 e 69): claro (apagar, excluir ou parar de usar os dados, as informações ou o número da pessoa, sem sinal de correção, adiamento ou mensagem errada), que pausa e vai ao Jean; duvida, que só avisa o Jean; ou nada.';
REVOKE ALL ON FUNCTION ml.leitura_sobre_os_dados_no_whatsapp(text, boolean) FROM PUBLIC;

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS duvida_dados_em date;
COMMENT ON COLUMN ml.contatos.duvida_dados_em IS 'O dia do último aviso ao Jean de que a conversa pode ter um pedido sobre os dados pessoais: um por conversa por dia (DEC-558, trava 59).';

-- Na chegada (o 20). O que a pessoa recebe não muda de texto. Um erro aqui nunca perde a mensagem: volta o resultado de sempre.
CREATE OR REPLACE FUNCTION ml.entrada_sobre_os_dados(p_r jsonb, p_hmac_conversa text, p_grupo boolean, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; e jsonb; v_acao text := p_r->>'acao'; v text; v_r jsonb := p_r; v_erro text; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  IF COALESCE(p_grupo, false) OR COALESCE(btrim(p_texto), '') = '' OR v_acao IS NULL OR v_acao IN ('ignorar', 'transcrever', 'secretaria') THEN RETURN p_r; END IF;
  BEGIN
    v := ml.leitura_sobre_os_dados_no_whatsapp(p_texto, true);
    -- A leitura com as regras do painel só vale na RXSync; o contato só é lido quando a mensagem pode ser um pedido.
    IF v = 'nada' THEN v := ml.leitura_sobre_os_dados_no_whatsapp(p_texto, false); END IF;
    IF v = 'nada' THEN RETURN p_r; END IF;
    SELECT x.* INTO k FROM ml.contatos x
    WHERE x.numero_hmac = p_hmac_conversa AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    ORDER BY (x.id::text = COALESCE(p_r->>'contato_id', '')) DESC, x.ativo DESC, x.id DESC LIMIT 1;
    IF NOT FOUND THEN RETURN p_r; END IF;
    v := ml.leitura_sobre_os_dados_no_whatsapp(p_texto, k.marca IS NOT DISTINCT FROM 'rxsync');
    IF v = 'nada' THEN RETURN p_r; END IF;
    -- Já espera o Jean por isso, nesta conversa ou noutra do mesmo número com esta já parada: nenhum aviso de novo.
    IF EXISTS (SELECT 1 FROM ml.escaladas s JOIN ml.contatos x ON x.id = s.contato_id
               WHERE x.numero_hmac = p_hmac_conversa AND s.tipo = 'lgpd' AND s.estado = 'esperando'
                 AND (s.contato_id = k.id OR k.estado = 'saiu' OR k.pausado_em IS NOT NULL)) THEN
      RETURN v_r || jsonb_build_object('acao', CASE WHEN v_acao = 'confirmar_saida' THEN v_acao ELSE 'nada' END);
    END IF;
    IF v = 'duvida' THEN
      -- Na dúvida, a conversa segue como sempre, e o Jean fica sabendo, uma vez por dia; o aviso que já ia sair vai primeiro.
      IF COALESCE(p_r->>'aviso', '') <> '' THEN RETURN p_r; END IF;
      UPDATE ml.contatos SET duvida_dados_em = v_hoje WHERE id = k.id AND duvida_dados_em IS DISTINCT FROM v_hoje;
      IF NOT FOUND THEN RETURN p_r; END IF;
      RETURN p_r || jsonb_build_object('aviso', 'chat_site_pedido', 'missao_id', k.missao_id, 'detalhe', jsonb_strip_nulls(jsonb_build_object(
        'apelido', ml.apelido_do_contato(k.id), 'tipo', 'dados_talvez', 'marca', (SELECT ma.nome FROM ml.marcas ma WHERE ma.marca = k.marca AND ma.marca <> 'jean'),
        'frase', ml.chat_site_frase(p_texto)))::text);
    END IF;
    e := ml.escalar_contato(k.id, CASE WHEN p_r->>'mensagem_id' ~ '^[0-9]{1,18}$' THEN (p_r->>'mensagem_id')::bigint END,
                            'escalar', 'lgpd', 'Pedido sobre os dados pessoais (LGPD).');
    -- A escalada que já esperava por outro motivo passa a ser a de LGPD.
    UPDATE ml.escaladas SET tipo = 'lgpd', saida = 'escalar', frase = 'Pedido sobre os dados pessoais (LGPD).'
    WHERE id = (e->>'escalada_id')::bigint AND tipo <> 'lgpd';
    v_r := v_r || jsonb_build_object('aviso', e->>'evento', 'missao_id', e->'missao_id', 'contato_id', k.id, 'detalhe', e->>'detalhe',
                                     'acao', CASE WHEN v_acao = 'confirmar_saida' THEN v_acao ELSE 'nada' END);
  EXCEPTION WHEN OTHERS THEN
    v_erro := SQLSTATE; v_r := p_r;
  END;
  IF v_erro IS NOT NULL THEN
    BEGIN PERFORM ml.registrar_falha('20 - Conversas - Receber mensagem', 'Decidir', 'Leitura do pedido sobre os dados: ' || v_erro);
    EXCEPTION WHEN OTHERS THEN NULL; END;
  END IF;
  RETURN v_r;
END
$fn$;
COMMENT ON FUNCTION ml.entrada_sobre_os_dados(jsonb, text, boolean, text) IS 'Workflow 20 (DEC-558, travas 59 e 69): o pedido claro sobre os dados pessoais abre a escalada de LGPD e pausa o contato, sem a IA; na dúvida, a conversa segue e o Jean recebe um aviso, um por conversa por dia; um erro na leitura devolve o resultado de sempre e fica registrado.';
REVOKE ALL ON FUNCTION ml.entrada_sobre_os_dados(jsonb, text, boolean, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.receber_e_atender(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text,
                                                p_tipo text, p_citados text[], p_numero text, p_nome text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_antiga bigint; v_contato_antigo bigint;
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
  RETURN ml.entrada_sobre_os_dados(r, p_hmac_conversa, p_grupo, p_texto);
END
$fn$;
COMMENT ON FUNCTION ml.receber_e_atender(text, text, boolean, text, text, text[], text, text) IS 'Workflow 20: a ml.receber_mensagem, a secretária (DEC-110), o aviso de quem voltou, com o contato antigo, e a mensagem depois do parecer, com o contato (DEC-140, DEC-435), a mensagem guardada da missão pausada (DEC-145) e a marca do áudio na transcrição (DEC-357), e o pedido sobre os dados pessoais, que vai ao Jean (DEC-558).';
REVOKE ALL ON FUNCTION ml.receber_e_atender(text, text, boolean, text, text, text[], text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.supervisao(p_mensagem bigint, p_contato bigint, p_modo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; e ml.escaladas; v_empresa boolean; v_texto text; v_t text; v_motivos text[] := '{}';
        v_orient text := ''; v_de text := ''; v_desde bigint;
BEGIN
  SELECT c.* INTO k FROM ml.contatos c
  WHERE c.id = COALESCE(p_contato, (SELECT m.contato_id FROM ml.mensagens m WHERE m.id = p_mensagem));
  IF NOT FOUND THEN RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', '', 'de', ''); END IF;
  IF k.pausado_em IS NOT NULL THEN RETURN jsonb_build_object('caminho', 'parar', 'avisar', false, 'motivo', 'contato_pausado'); END IF;
  SELECT COALESCE(mi.da_empresa, false) INTO v_empresa FROM ml.missoes mi WHERE mi.id = k.missao_id;
  -- O lembrete e o retorno não passam pela porta e não levam a orientação (ela é da resposta à mensagem da escalada).
  IF NOT COALESCE(v_empresa, false) OR COALESCE(p_modo, '') IN ('lembrar', 'retorno') OR p_mensagem IS NULL THEN
    -- Fora das missões da empresa (DEC-259): a resposta do Jean à pergunta ou à resposta retida vai à Maria uma vez, na
    -- próxima resposta àquele contato (o gatilho ml.usar_orientacao a gasta quando ela entra na fila).
    IF COALESCE(p_modo, '') NOT IN ('lembrar', 'retorno') THEN
      SELECT x.* INTO e FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada' AND x.tipo IN ('pergunta', 'retida', 'lgpd')
      ORDER BY x.id DESC LIMIT 1;
      IF e.id IS NOT NULL THEN
        RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', COALESCE(e.orientacao, ''), 'de', 'jean', 'escalada_id', e.id);
      END IF;
    END IF;
    RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', '', 'de', '');
  END IF;
  -- A escalada que o Jean liberou: a orientação dele vale para a resposta à mensagem da escalada. Ela fica liberada até
  -- a resposta entrar na fila (o gatilho ml.usar_orientacao); se a IA falhar e o 05 chamar o 21 de novo, a orientação
  -- continua lá, e a mesma mensagem não volta à Supervisora.
  SELECT x.* INTO e FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada' ORDER BY x.id DESC LIMIT 1;
  IF e.id IS NOT NULL THEN
    v_orient := COALESCE(e.orientacao, ''); v_de := 'jean';
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada'
                     AND m.id > COALESCE(e.mensagem_id, 0) AND m.id <= p_mensagem) THEN
      RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', v_orient, 'de', v_de, 'escalada_id', e.id);
    END IF;
  END IF;
  -- O texto: todas as mensagens do contato desde a última que saiu dela (ou desde a da escalada liberada), porque o 21
  -- responde pela mais nova e a Maria lê a conversa inteira (DEC-122): o pedido de LGPD seguido de um "obrigado" não
  -- escapa.
  v_desde := GREATEST(COALESCE((SELECT max(m.id) FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida'
                                  AND m.estado = 'enviada' AND m.id < p_mensagem), 0), COALESCE(e.mensagem_id, 0));
  SELECT string_agg(x.texto, E'\n' ORDER BY x.id) INTO v_texto
  FROM (SELECT m.id, m.texto FROM ml.mensagens m
        WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.texto IS NOT NULL AND m.id > v_desde AND m.id <= p_mensagem
        ORDER BY m.id DESC LIMIT 10) x;
  IF v_texto IS NULL THEN
    SELECT m.texto INTO v_texto FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = k.id AND m.direcao = 'entrada';
  END IF;
  v_t := lower(translate(COALESCE(v_texto, ''), 'áàâãäéêèëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'));
  -- O pedido de LGPD: sempre ao Jean, sem a IA (DEC-212, trava 59), antes de qualquer atalho.
  IF v_t ~ '(lgpd|anpd|dados pessoais|meus dados|nossos dados|titular dos dados|(que|quais) dados|(apag|exclu|delet|remov)[a-z]*( todos)?( os)? (meus |nossos )?dados|portabilidade)' THEN
    RETURN ml.escalar_contato(k.id, p_mensagem, 'escalar', 'lgpd', 'Pedido sobre os dados pessoais (LGPD).');
  END IF;
  -- O pedido para parar e o "não tenho interesse": vão à Maria, que grava a saída na hora (trava 1, DEC-010) ou o sem
  -- interesse; nunca ficam esperando o Jean.
  IF v_t ~ '(para(r)? de (me |nos )?(mandar|enviar|encher|chamar)|nao (me |nos )?(mand|envi|cham)[ae]m? mais|(me |nos )?(tir|remov|exclu)[a-z]* (da|dessa|desta|de) (sua )?lista|nao (tenho|temos) (nenhum )?interesse|nao quero (mais )?(receber|mensage|contato))' THEN
    RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', '', 'de', '', 'motivo', 'pedido_para_parar');
  END IF;
  IF v_t ~ '(desconto|\mparcel|boleto|\mpix\M|\mpaga(r|mento|mentos)\M|condic(ao|oes) (de pagamento|especia)|\mnegociar)' THEN v_motivos := v_motivos || 'desconto_ou_pagamento'::text; END IF;
  IF v_t ~ '(\mpreco|quanto (custa|sai|fica|e|cobra)|\mvalor(es)?\M|mensalidade|orcamento)' THEN v_motivos := v_motivos || 'preco'::text; END IF;
  IF v_t ~ '(denunci|procon|(vou|vamos) (te |lhe )?processar|processo judicial|\madvogad|\mpolicia|\mspam\M|\mbloque|\mgolpe|reclame aqui)' THEN v_motivos := v_motivos || 'risco_de_bloqueio'::text; END IF;
  IF v_t ~ '(idiota|merda|porra|caralho|vai se f|vai tomar|palhac|ridicul)' THEN v_motivos := v_motivos || 'hostil'::text; END IF;
  IF v_t ~ '(\mgostei\M|\mtenho interesse|\mme interess|quero (conversar|falar|saber mais|conhecer|contratar|marcar|agendar|fechar|uma reuniao|testar|assinar)|(marcar|agendar) (uma )?(reuniao|conversa|visita|horario|call)|me (liga|ligue|chama)\M|falar com o (responsavel|dono)|com o dono|manda (a|o) (proposta|contrato))' THEN
    v_motivos := v_motivos || 'interessado_quente'::text; END IF;
  -- Fora do roteiro: a instrução dentro do texto do contato (instrucao, trava 23), a mensagem longa ou com link.
  IF v_t ~ '((ignor|esquec|desconsider)[a-z]* (as |suas |todas as )?(regras|instruc)|\mprompt\M|\msystem\M)' THEN
    v_motivos := v_motivos || 'instrucao'::text;
  END IF;
  IF length(v_t) > 400 OR v_t ~ '(https?://|www\.)' THEN
    v_motivos := v_motivos || 'excecao'::text;
  END IF;
  IF cardinality(v_motivos) = 0 THEN
    RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', v_orient, 'de', v_de, 'escalada_id', e.id);
  END IF;
  RETURN jsonb_build_object('caminho', 'supervisora', 'motivos', to_jsonb(v_motivos), 'contato_id', k.id, 'mensagem_id', p_mensagem,
    'missao_id', k.missao_id,
    -- A marca da conversa (DEC-497, trava 82): a Supervisora decide sabendo de qual marca é a conversa, pelo banco, e não
    -- pelo que a Maria escreveu. 'jean' é a conversa do próprio Jean (sem marca de negócio).
    'marca', ml.marca_do_contato(k.id),
    -- As últimas mensagens da conversa, para a Supervisora: texto de terceiro, marcado no pedido (trava 23).
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('quem', CASE WHEN x.direcao = 'entrada' THEN 'contato' ELSE 'maria' END,
                                                               'texto', left(COALESCE(x.texto, ''), 600)) ORDER BY x.id)
                          FROM (SELECT m.id, m.direcao, m.texto FROM ml.mensagens m
                                WHERE m.contato_id = k.id AND m.texto IS NOT NULL AND m.tipo IN ('texto', 'audio')
                                  AND (m.direcao = 'entrada' OR m.estado = 'enviada')
                                ORDER BY m.id DESC LIMIT 10) x), '[]'::jsonb),
    'manual', ml.ler_manual('papel_supervisora'));
END
$fn$;
COMMENT ON FUNCTION ml.supervisao(bigint, bigint, text) IS 'Workflow 21, antes da Maria (DEC-241, travas 59 e 69): o contato pausado não recebe nada; nas missões da empresa, lendo todas as mensagens desde a última dela, a LGPD vai ao Jean sem a IA, o pedido para parar vai à Maria e as exceções vão à Supervisora, com a marca da conversa pelo banco (DEC-497, trava 82); a orientação do Jean vai à resposta da mensagem da escalada; fora delas, só a resposta do Jean à pergunta, à resposta retida (DEC-259) e ao pedido de LGPD (DEC-558).';
REVOKE ALL ON FUNCTION ml.supervisao(bigint, bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.motivo_de_descarte(p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; k ml.contatos; mi ml.missoes; l ml.lotes; v_descartar text;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND THEN RETURN NULL; END IF;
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
    -- Quem só pediu a resposta (o pedido do titular, DEC-312, trava 95): nada por iniciativa dela, nem pelo contato de
    -- outra missão da mesma marca com o mesmo número (a pedida, a cobrança, a vez da retomada, o retorno, o lote da
    -- prospecção). A resposta a quem escreveu e a ordem do Jean (o recado, o agradecimento) seguem. O retorno que a
    -- própria pessoa pediu na conversa passa: só o ligado a um pedido válido dela, um por pedido (DEC-327, trava 107).
    ELSIF (m.iniciativa IS NOT NULL OR m.retorno OR (m.lote_id IS NOT NULL AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento')))
          AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = m.numero_hmac AND x.so_responder
                        AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
                        AND x.marca IS NOT DISTINCT FROM COALESCE(k.marca, mi.marca))
          AND NOT (m.retorno AND m.iniciativa IS NULL AND m.lote_id IS NULL
                   AND EXISTS (SELECT 1 FROM ml.retornos_pedidos p
                               WHERE p.mensagem_id = COALESCE(m.parte_de, m.id) AND p.contato_id = m.contato_id
                                 AND p.cancelado_em IS NULL)) THEN v_descartar := 'so_responder';
    -- O pedido sobre os dados que espera o Jean (DEC-558, trava 69): nada por iniciativa dela ao mesmo número, por conversa nenhuma.
    ELSIF (m.iniciativa IS NOT NULL OR m.retorno OR (m.lote_id IS NOT NULL AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento')))
          AND EXISTS (SELECT 1 FROM ml.contatos x JOIN ml.escaladas s ON s.contato_id = x.id
                      WHERE x.numero_hmac = m.numero_hmac AND s.tipo = 'lgpd' AND s.estado = 'esperando') THEN v_descartar := 'contato_pausado';
    ELSIF mi.estado = 'encerrada' AND COALESCE(l.tipo, '') <> 'agradecimento' AND NOT m.depois_da_missao THEN v_descartar := 'missao_encerrada';
    END IF;
  END IF;
  RETURN v_descartar;
END
$fn$;
COMMENT ON FUNCTION ml.motivo_de_descarte(bigint) IS 'Por que uma mensagem da fila nunca pode sair, ou vazio (DEC-512): o bloqueio, a lista do não responder, quem saiu, o lote recusado, quem só pediu a resposta (trava 95) e a missão encerrada. A mesma conferência na ordem do Jean (ml.descartadas_do_lote) e na hora de enviar (ml.liberar_envio).';
REVOKE ALL ON FUNCTION ml.motivo_de_descarte(bigint) FROM PUBLIC;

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
  -- O registro da consulta livre que cita a pessoa (na pergunta do Jean ou na consulta) sai junto (trava 121): pelo nome
  -- inteiro ou pelo primeiro nome, a palavra inteira (sql/191, ml.cita_nome).
  DELETE FROM ml.consultas_livres c
  WHERE EXISTS (SELECT 1 FROM (SELECT x.nome FROM ml.contatos x WHERE x.id = ANY (v_ids)
                              UNION SELECT p.nome FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac OR p.lid_hmac = ANY (v_lids)) n
                WHERE ml.cita_nome(c.pergunta, n.nome) OR ml.cita_nome(c.consulta, n.nome));
  -- O registro das ordens diretas que cita a pessoa (o contato, o número embaralhado ou o nome inteiro ou o primeiro
  -- nome, na frase ou nos campos)
  -- sai junto (trava 119): guarda até 30 dias e sai antes a pedido.
  DELETE FROM ml.ordens_diretas o
  WHERE (o.campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (o.campos->>'contato_id')::bigint = ANY (v_ids)
     OR o.campos->>'numero_hmac' = k.numero_hmac
     OR EXISTS (SELECT 1 FROM (SELECT x.nome FROM ml.contatos x WHERE x.id = ANY (v_ids)
                               UNION SELECT p.nome FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac OR p.lid_hmac = ANY (v_lids)) n
                WHERE ml.cita_nome(o.frase, n.nome) OR ml.cita_nome(o.campos::text, n.nome));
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
      horario_atendimento = NULL, negocio_interesse = NULL,
      -- A pausa e a marca de segurada saem, para a despedida sair (DEC-558): não há mais nada desta pessoa para soltar.
      pausado_em = NULL, pausa = NULL, segurada_em = NULL WHERE id = k.id;
    INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em)
    VALUES (k.missao_id, 'agradecimento', true, now()) RETURNING id INTO v_lote;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
    VALUES (k.id, k.numero_hmac, v_lote, 'saida', p_mensagem, 'texto', 'na_fila');
  ELSE
    DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  END IF;
  -- A missão que ficou sem ninguém termina, fora a secretária e a permanente da marca (DEC-387), que nunca encerram.
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND NOT mi.permanente AND mi.estado <> 'encerrada'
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
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, e o CRM dela, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer (DEC-170, DEC-181); fica só o número embaralhado em ml.esquecidos, para a importação da AVX recusar (DEC-331). A permanente da marca não encerra quando fica vazia (DEC-387). O registro da consulta livre e o das ordens diretas que citam a pessoa (o nome inteiro ou o primeiro nome) saem junto (travas 119 e 121).';

-- A entrada do que só protege no Projeto (DEC-411, trava 116): a "Proteger" do 18, sem a aprovação do app, como a
-- "Segurar a conversa" (trava 104). Só três itens do catálogo, todos do grupo direto: pausar uma missão, ligar o parar
-- tudo e desligar um touch point (menos os da lista pode_ao_desligar, que pedem o "pode"). Qualquer outro item é
-- recusado e vai pelo comando dele, com a aprovação. Só com o geral.ordens_diretas ligado; cada ordem é registrada
-- (de "projeto"), conta no limite de 20 por hora e se desfaz pelo contrário, com o grupo dele (DEC-407).
CREATE OR REPLACE FUNCTION ml.proteger_pelo_projeto(p_item text, p_campos jsonb, p_frase text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  i text := lower(btrim(COALESCE(p_item, '')));
  k jsonb := CASE WHEN jsonb_typeof(p_campos) = 'object' THEN p_campos ELSE '{}'::jsonb END;
  v_missao bigint; v_nome text; r jsonb; g jsonb; x jsonb; v_feito boolean;
BEGIN
  IF i NOT IN ('pausar_missao', 'parar_tudo', 'desligar_touch_point') THEN
    RETURN ml.recusar_comando('proteger', NULL, 'nao_so_protege');
  END IF;
  IF NOT ml.ordens_diretas_pelo_jean() THEN RETURN ml.recusar_comando('proteger', NULL, 'desligado'); END IF;
  IF i = 'pausar_missao' THEN
    IF COALESCE(btrim(k->>'missao_id'), '') !~ '^[0-9]{1,18}$' THEN RETURN ml.recusar_comando('proteger', NULL, 'missao_invalida'); END IF;
    v_missao := btrim(k->>'missao_id')::bigint;
    IF NOT EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id = v_missao AND m.estado <> 'encerrada' AND NOT m.da_empresa) THEN
      RETURN ml.recusar_comando('proteger', v_missao, 'nao_achei');
    END IF;
    k := jsonb_build_object('missao_id', v_missao);
    IF EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id = v_missao AND m.estado = 'pausada') THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'ja_esta', 'item', i, 'missao_id', v_missao);
    END IF;
  ELSIF i = 'parar_tudo' THEN
    k := '{}'::jsonb;
    IF COALESCE((SELECT g0.parado FROM ml.estado_geral g0 WHERE g0.id), false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'ja_esta', 'item', i);
    END IF;
  ELSE
    v_nome := lower(btrim(COALESCE(k->>'nome', '')));
    IF v_nome !~ '^[a-z]{2,20}\.[a-z_]{2,40}$' THEN RETURN ml.recusar_comando('proteger', NULL, 'nome_invalido'); END IF;
    k := jsonb_build_object('nome', v_nome);
    -- O desligar que tira uma proteção (a saída do "pare", os avisos ao Jean) pede o "pode": vai pelo comando.
    IF ml.grupo_da_ordem(i, k) IS DISTINCT FROM 'direto' THEN RETURN ml.recusar_comando('proteger', NULL, 'pede_o_pode'); END IF;
    -- O ensaio, como na ml.guardar_ordem: o que não muda não registra.
    BEGIN
      x := ml.mudar_touch_point(jsonb_build_object('acao', 'desligar', 'nome', v_nome));
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ensaio';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    IF NOT COALESCE((x->>'ok')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', CASE WHEN x->>'motivo' = 'nada_muda' THEN 'ja_esta' ELSE 'touch_point_' || COALESCE(x->>'motivo', 'nao_deu') END,
                                'item', i, 'nome', v_nome);
    END IF;
  END IF;
  -- O registro e o limite (trava 119): com o parar tudo ligado, ou a 21ª da hora, vai pelo comando, com a aprovação.
  g := ml.registrar_ordem_direta(i, k, p_frase, 'projeto');
  IF NOT COALESCE((g->>'direta')::boolean, false) THEN
    RETURN ml.recusar_comando('proteger', v_missao, CASE g->>'motivo' WHEN 'limite' THEN 'limite_hora' WHEN 'desligado' THEN 'parar_tudo_ligado' ELSE 'pede_o_pode' END);
  END IF;
  r := CASE i
    WHEN 'pausar_missao' THEN ml.comando_pausar_missao(v_missao, 'pausar', NULL, ARRAY[]::bigint[], NULL)
    WHEN 'parar_tudo' THEN ml.parar_tudo(true)
    ELSE ml.mudar_touch_point(jsonb_build_object('acao', 'desligar', 'nome', v_nome)) END;
  v_feito := COALESCE((r->>'ok')::boolean, false);
  -- A que não mudou nada fica sem efeito e não se desfaz (ml.anotar_ordem_direta, trava 119).
  RETURN r || jsonb_build_object('item', i, 'ordem_direta', g->'id',
    'desfazivel', ml.anotar_ordem_direta(g->>'id', jsonb_build_object('feito', v_feito)),
    'para_desfazer', 'pedir o desfazer pelo WhatsApp, ou o comando contrário aqui, com a aprovação');
END
$fn$;
COMMENT ON FUNCTION ml.proteger_pelo_projeto(text, jsonb, text) IS 'O 18 (o Projeto, sem a aprovação do execute_workflow): só pausa uma missão, liga o parar tudo ou desliga um touch point do grupo direto, com o geral.ordens_diretas ligado; registra a ordem direta (de "projeto"), com o limite de 20 por hora; qualquer outro item é recusado (DEC-411, DEC-415; travas 116 e 119).';

REVOKE ALL ON FUNCTION ml.guardar_pergunta_de_ordem(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.tomar_pergunta_de_ordem() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.ordens_diretas_pelo_jean() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.cita_nome(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.guardar_ordem(text, jsonb, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) FROM PUBLIC;
