-- 340_negacao_e_pergunta_nao_sao_pedido.sql — No chat do site da AVX, "não quero apagar meus dados" e "posso apagar meus dados depois?" não
-- seguram mais a conversa; o apagar que não se lê com certeza segura e avisa o Jean, nunca calado (DEC-600, trava 147).
-- Quem usa: o 98 (a ml.chat_site_anotar_pedido e a ml.chat_site_anotar_na_demonstracao) e o motor (a ml.chat_site_ligar); no WhatsApp, só a dúvida
-- da ml.leitura_sobre_os_dados_no_whatsapp, que usa a ml.chat_site_pede_sobre_os_dados.
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Nenhuma conversa muda de estado no Merge: só a mensagem que chega depois é lida.
-- O que é:
--   1. ml.chat_site_sem_o_que_nao_pede: tira do texto o apagar negado e o apagar só perguntado, antes das duas leituras.
--   2. A ml.chat_site_ler_pedido: o apagar que a leitura dos dados não confirma vira dúvida (segura e avisa), no lugar do parar calado.
-- Funções recriadas a partir da última versão: chat_site_pede_sobre_os_dados e chat_site_ler_pedido (sql/305).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.chat_site_sem_o_que_nao_pede(p_t text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c_inf constant text := '(apagar|excluir|deletar|remover|retirar|tirar|eliminar|riscar|descartar|cancelar|desconsiderar|dispensar|suspender|descadastrar|limpar)(em)?';
  -- A ordem e o infinitivo; "apagam" e "apagaram" ficam de fora.
  c_v constant text := '(' || c_inf || '|(apag|risc)a|(apag|risq)ue?m?|exclu(a|am|i)|(delet|retir|tir|elimin|descart|cancel|desconsider|dispens|descadastr|limp)(a|e|em)|remov(a|am|e)|suspend(a|am|e))';
  c_faz constant text := '(apaga|exclui|deleta|retira|tira|elimina|risca|descarta|cancela|limpa)m?|excluem|removem?|suspendem?';
-- Um verbo só entre o "não" e o apagar: "não quero mais podem apagar meus dados", sem vírgula, são duas frases e fica para a dúvida.
  c_f constant text := '((voces?|eu|nunca|ainda|a equipe) )*((quero|queria|gostaria|vou|vao|vai|preciso|precisam?|podem?|posso|devem?|e|eh|era|foi|(estou |to |tou |estava )?(pedindo|falando|dizendo|pensando)|pedi|pedimos|falei|disse|mandei|solicitei|autorizo|autorizei|permito|aceito|desejo|pretendo|quis|necessario) )?';
  -- "Não apaguem só o número": quer apagar mais, não menos.
  c_so constant text := '(?= )(?! (so|somente|apenas) )';
  r text[]; s text; v text := ''; v_pergunta boolean;
BEGIN
  IF p_t !~ '(apag|exclu|delet|remov|tir|elimin|risc|risq|descart|cancel|desconsid|dispens|suspend|descadastr|limp)' THEN RETURN p_t; END IF;
  FOR r IN SELECT regexp_matches(regexp_replace(p_t, '\s*,\s*(por favor)\s*\?', ' \1?', 'g'), '([^.!?,;:\n()]*)([.!?,;:\n()]*)', 'g') LOOP
    s := ' ' || btrim(regexp_replace(r[1], '[^a-z0-9]+', ' ', 'g')) || ' ';
    IF s !~ '(apag|exclu|delet|remov|tir|elimin|risc|risq|descart|cancel|desconsid|dispens|suspend|descadastr|limp)' THEN v := v || r[1] || r[2]; CONTINUE; END IF;
    v_pergunta := position('?' IN r[2]) > 0 OR s ~ '^ ((e|mas|oi|ola|entao|so|eu) )*(quero|queria|gostaria de) saber (se|como|quando|quem|por que|porque) ';
    -- 1. A cobrança e o pedido educado contam como o pedido: "por que não apagam meus dados?", "vocês não podem apagar meus dados?",
    -- "vocês apagam meus dados, por favor?".
    s := regexp_replace(s, ' (por que|porque|pq) ((voces|ainda) )*(nao|nem) ((voces|vao|podem|posso|consigo|ainda) )*(' || c_v || '|' || c_faz || ')(?= )', ' apaguem', 'g');
    IF v_pergunta THEN
      s := regexp_replace(s, '( voces)? (nao|nem) (podem?|poderiam?|podiam?|vao|conseguem|tem como|da (pra|para)) (voces )?(me )?' || c_inf || '(?= )', ' apaguem', 'g');
      IF s ~ ' (por favor|(pra|para) mim) ' THEN s := regexp_replace(s, ' (voces|a equipe) (' || c_faz || ')(?= )', ' apaguem', 'g'); END IF;
    END IF;
    -- 2. A negação: "não apaguem", "não me tirem", "não quero que apaguem", "não estou pedindo para apagar", "não vou apagar".
    s := regexp_replace(s, ' (nao|nem|nunca|jamais) ((me|se|nunca|ainda) )*' || c_v || c_so, ' guardo', 'g');
    s := regexp_replace(s, ' (nao|nem|nunca|jamais) ' || c_f || '(mais )?(que|pra|para|de|a|em) ((voces?|a equipe|alguem|ninguem|me|se|eu) )*' || c_v || c_so, ' guardo', 'g');
    s := regexp_replace(s, ' (nao|nem|nunca|jamais) ' || c_f || '((me|se) )?' || c_inf || c_so, ' guardo', 'g');
    -- 3. A pergunta: a condição ("se eu pedir"), o depois e o que a equipe faz ("vocês apagam meus dados?"). O "podem apagar meus dados?"
    -- continua sendo o pedido, e o "quando vão apagar?" fica para a dúvida.
    s := regexp_replace(s, ' se eu (pedir|solicitar) ((que|pra|para) )?((voces|me) )*' || c_v || '(?= )', ' se eu pedir', 'g');
    IF v_pergunta AND s !~ ' (apaguem|excluam|deletem|removam|retirem|tirem|eliminem|risquem|descartem|cancelem) ' THEN
      IF s ~ ' se eu (pedi|pedir|solicitar|quiser|precisar|mudar|desistir|resolver|decidir|cancelar|excluir|apagar|tirar|sair|parar|nao quiser) '
         OR s ~ ' (depois (?!(d[aeo]s?|dess[ae]|dest[ae]|disso|que) )|mais tarde |futuramente |no futuro |um dia |qualquer (hora|momento) |quando (?!(der|puder[a-z]*|possivel) )|quanto tempo )'
            AND s !~ ' (podem?|poderiam?|podiam?|vao|vai) ' THEN
        s := regexp_replace(s, ' (' || c_v || '|' || c_faz || ')(?= )', ' faz', 'g');
      ELSE
        s := regexp_replace(s, ' (quem|a avx|a empresa|a equipe|o site|o sistema|voces|se) (ja |sempre |realmente |mesmo )?(' || c_faz || ')(?= )', ' faz', 'g');
      END IF;
    END IF;
    v := v || s || r[2];
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_sem_o_que_nao_pede(text) IS 'O chat do site da AVX (DEC-600, trava 147): o texto já simplificado, sem o apagar negado ("não quero apagar meus dados") e sem o apagar só perguntado ("vocês apagam se eu pedir?"), para as duas leituras do pedido. O que não é certo fica no texto, e a leitura segura e avisa.';
REVOKE ALL ON FUNCTION ml.chat_site_sem_o_que_nao_pede(text) FROM PUBLIC;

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
  c_apagar constant text := '(apag(a|ue|uem|ar|arem|assem)|exclu(a|am|i|ir|irem|issem)|delet(a|e|em|ar|arem|assem)|remov(a|am|e|er|erem|essem)|retir(a|e|em|ar|arem)|tir(a|e|em|ar|arem)|elimin(a|e|em|ar|arem)|limp(a|e|em|ar)|descart(a|e|em|ar)|desconsider(a|e|em|ar)|cancel(a|e|em|ar|arem)|destru(a|am|ir)|risqu(e|em)|risc(a|ar)|esquec(a|am|e|er|erem)|jog(a|ue|uem|ar) fora|d(a|e|eem|ar) (um )?fim( (em|n[ao]s?|a))?|sum(a|am|ir) com)';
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
  -- A negação e a pergunta não são pedido (DEC-600).
  v_t := ml.chat_site_sem_o_que_nao_pede(v_t);
  -- "Apaguem, por favor, meus dados" é um trecho só; e o "né?" no fim faz do trecho uma pergunta.
  v_t := regexp_replace(v_t, '[\s,]*\m(por favor|porfavor|por gentileza|pfv|pf)\M[\s,]*(?=[a-z])', ' ', 'g');
  v_t := regexp_replace(v_t, '[\s,]*\m(ne|nao e|certo|correto|verdade|e isso)\M\s*\?', '?', 'g');
  -- "Meu número, não usem".
  v_t := regexp_replace(v_t, '\m((meus?|minhas?) [a-z]+)\s*,\s*(nao|nunca) (?=' || c_usar || '\s*($|[.!,;]))', '\1 nao ', 'g');
  v_errado := v_t ~ '\m(numero|telefone|celular|contato|whats|whatsapp|e-?mail) ((ta|esta|e|foi|que (passei|deixei)) )*(errado|trocado|de outra pessoa)\M|\m(numero|telefone|celular|contato|whats|whatsapp|e-?mail) nao (e|eh) (o )?meu\M|\m(errei|troquei) (o|meu) (numero|telefone|contato)\M';
  FOR r IN SELECT regexp_matches(v_t, '([^.!?,;:\n()]+)([.!?,;:\n()]*)', 'g') LOOP
    s := ' ' || btrim(regexp_replace(r[1], '[^a-z0-9]+', ' ', 'g')) || ' ';
    -- O trecho sem palavra de pedir ou sem nada da pessoa não é lido (o filtro barato), e até 8 trechos por mensagem.
    CONTINUE WHEN s !~ '(apag|exclu|delet|remo[vc]|retir| tir|elimin|limp|descart|desconsid|cancel|destru|risc|risqu|esquec| fim | sum|desaparec| sai|jog(a|u)| us|utiliz|compartilh|pass|divulg|vend|guard|armazen|salv|mant| fi|trat|cadastr|registr|grav|cole|aproveit| mex| mand| envi|expon| vej| ver | acess| deix| de | dee?m? | dar | tenha|coloqu| bot| fa[cz]|autoriz|permi|consent|consint|direito|lgpd| fora |anonim|finj|ignor| (nao|nem) (quero|queria) | quero | circul)'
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
    -- Sem nada da pessoa no trecho, só as frases que não precisam disso seguem ("quero ser esquecido", "retiro meu consentimento").
    CONTINUE WHEN s !~ ' @ ' AND NOT v_errado AND s !~ '(esquec|finj|desconsid|ignor|direito|consent|consint|autoriz|permiss|permito|lgpd|cadastr| tudo | me | ser | tirem eu | (apaguem|excluam|deletem|removam|retirem|eliminem|descartem) )';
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
COMMENT ON FUNCTION ml.chat_site_pede_sobre_os_dados(text) IS 'O chat do site da AVX, nos dois modos, e a dúvida do WhatsApp (DEC-554, DEC-558, DEC-600, travas 59, 69 e 147): a pessoa pede para não usar, não guardar, não passar ou apagar os dados dela. A negação do apagar, a pergunta sobre o uso, o que a própria pessoa não quer informar e a ordem para a casa não contam.';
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
  -- O pedido que só fala de apagar ou de tirar da lista (DEC-600): se a leitura dos dados não o confirma, é dúvida, que segura e avisa.
  c_apagar constant text := '(apag|exclu|delet|remov|retir|tir|elimin|risc|risqu|descart|desconsider|esquec|cancel|limp)[a-z]*( [a-z]+)? (meus?|minhas?)';
  v_dados boolean; v_apagar boolean := false; v_lista boolean := false; v_lista_duvida boolean := false; v_antes text; v_outro boolean;
BEGIN
  -- O jeito de escrever no celular ("nao kero q me xamem").
  v_t := regexp_replace(regexp_replace(regexp_replace(ml.simplificar(p_texto), '\m(q|qe)\M', 'que', 'g'), '\mkero\M', 'quero', 'g'), '\m(n|ñ|naum|num)\M', 'nao', 'g');
  v_t := regexp_replace(regexp_replace(regexp_replace(v_t, '\mx(am[a-z]+)\M', 'ch\1', 'g'), '\mlig(e|em|en|uen)\M', 'liguem', 'g'), '\m(cham|procur|mand)en\M', '\1em', 'g');
  v_t := regexp_replace(regexp_replace(v_t, '\mmim (?=(cham|lig|procur|mand|deix)[a-z]+)', 'me ', 'g'), '\m(vcs|cês|ces)\M', 'voces', 'g');
  -- "Não quero apagar meus dados" e "vocês apagam se eu pedir?" não são pedido (DEC-600).
  v_t := ml.chat_site_sem_o_que_nao_pede(v_t);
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
  v_dados := v_t ~ '(apag|exclu|delet|remov|tir|elimin|risc|risq|descart|desconsid|esquec|cancel|limp)' AND ml.chat_site_pede_sobre_os_dados(p_texto);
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
    IF (ml.conferir_entrada(btrim('x' || s))->>'sair')::boolean THEN
      -- O "pare" que é só o apagar, sem a leitura dos dados confirmar ("é possível tirar meu número?"), fica para a dúvida (DEC-600).
      IF NOT v_dados AND NOT (ml.conferir_entrada(btrim('x' || regexp_replace(s, ' ' || c_apagar || '(?= )', ' coisa', 'g')))->>'sair')::boolean THEN v_apagar := true;
      ELSE v_pare := true; END IF;
    END IF;
    v_lista_duvida := v_lista_duvida OR v_pergunta AND s ~ ' (me|cancel[a-z]*|dispens[a-z]*|suspend[a-z]*) ' AND s !~ ' (podem?|poderiam?|da pra|da para|tem como) ';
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
  v_outro := v_resto <> v_todo; v_antes := v_resto;
  -- "Apaguem meu número", "cancela o contato", "dispenso o contato".
  v_resto := regexp_replace(v_resto, ' (apag(a|ar|ue|uem)|remov(a|am|e|er)|tir(a|ar|e|em)|exclu(a|am|i|ir)|delet(a|ar|e|em)|esquec(a|am|e|er)|retir(a|ar|e|em)|risc(a|ar)|risqu(e|em)|descart(a|ar|e|em)|jog(a|ue|uem) fora|desconsider(a|ar|e|em)) ((o|os|a|as|esse|este) )?(meus?|minhas?) (numero|contato|telefone|celular|cadastro|dados|zap|whats|whatsapp|nome|email|e mail)(?= )', ' pedido', 'g');
  v_apagar := v_apagar OR v_resto <> v_antes; v_antes := v_resto;
  v_resto := regexp_replace(v_resto, ' (cancel(a|ar|e|em|o|ado)|dispens(o|ar|a|e|em|amos)|desconsider(a|ar|e|em)|suspend(a|am|er)|esquec(a|am|e|er)|nao aceito|nao autorizo|abro mao d[oe]) ((o|a|os|as|esse|essa|este|esta|qualquer|meu|minha|todo|futuro|futuros|pedido de) ){0,3}(contatos?|ligacao|ligacoes|telefonemas?|retornos?|atendimento|mensage(m|ns)|chamada|cadastro)(?= )', ' pedido', 'g');
  -- "Me tirem da lista de vocês", "sem contato, por favor".
  v_resto := regexp_replace(v_resto, ' (me (tir|remov|exclu|retir|descadastr|risc|delet|apag)[a-z]+|(tir|remov|exclu|retir|descadastr|risc|delet|apag)[a-z]+ me) (da|do|dessa|desta|desse|deste|daqui|dai|de) ?(lista|cadastro|sistema|base|grupo|contatos|voces|agenda|mailing)?(?= )', ' pedido', 'g');
  v_lista := v_resto <> v_antes; v_antes := v_resto;
  v_resto := regexp_replace(v_resto, '(^|\|)( (por favor|entao|mas|e|quero|prefiro|melhor|fico|ficar))* (sem|zero|nada de) ((mais|nenhuma?|qualquer|tipo|de) ){0,3}(contatos?|ligacao|ligacoes|telefonemas?|mensage(m|ns)|retorno)( (por favor|pf|ok|comigo|de voces|obrigad[oa]|por enquanto|agora|ta))* (?=\|)', '\1 pedido ', 'g');
  v_resto := regexp_replace(v_resto, ' chega de (tanta |tanto |mais )?(mensage(m|ns)|ligacao|ligacoes|contato|telefonemas?|whats|whatsapp|zap)(?= )', ' pedido', 'g');
  v_resto := regexp_replace(v_resto, '(?<! nao) me esquec(a|am|e|em)(?= (\||por favor|de vez|ai|pf))| nao (me )?ench(a|am|e|em) (o |meu |mais )*(saco|paciencia)(?= )', ' pedido', 'g');
  -- "Não liguem antes do meio-dia": sem o "me", com a hora logo depois, e nada da casa na mensagem.
  IF NOT v_casa THEN
    v_resto := regexp_replace(v_resto, ' ' || c_nao || ' ' || c_meio || '((cham|lig|procur|telefon|escrev|retorn)(e|em|ue|uem|ar|er|a|am)|(perturb|incomod)(e|em|ar))(?= (mais )?' || c_hora || ')', ' pedido', 'g');
  END IF;
  v_resto := regexp_replace(v_resto, ' me deix(a|e|em) (em paz|quiet[oa])(?= )', ' pedido', 'g');
  v_outro := v_outro OR v_pedido OR v_resto <> v_antes;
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
  -- Só o apagar que a leitura dos dados não confirma, ou só o "me tirar da lista" em pergunta: segura e avisa, nunca calado (DEC-600).
  IF NOT v_pare AND NOT v_outro AND (v_apagar AND NOT v_dados OR v_lista AND NOT v_apagar AND v_lista_duvida) THEN RETURN 'duvida'; END IF;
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
COMMENT ON FUNCTION ml.chat_site_ler_pedido(text) IS 'O chat do site da AVX (DEC-506, DEC-600, trava 147): o que a pessoa disse sobre ser chamada, na mensagem inteira: nada, convite, whatsapp, preferencia (hora ou outro meio), parar ou duvida (segura e avisa o Jean). O que fala da casa, a negação do apagar e a pergunta sobre ele não contam; o apagar que a leitura dos dados não confirma é duvida.';
REVOKE ALL ON FUNCTION ml.chat_site_ler_pedido(text) FROM PUBLIC;
