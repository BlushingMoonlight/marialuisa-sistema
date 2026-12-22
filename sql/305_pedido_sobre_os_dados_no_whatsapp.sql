-- 305_pedido_sobre_os_dados_no_whatsapp.sql — No WhatsApp, o pedido claro de não usar ou apagar os dados pessoais vai ao Jean como LGPD,
-- e nada por iniciativa dela sai para a pessoa até ele resolver (DEC-558, travas 59 e 69; completa a DEC-554 e a DEC-212).
-- Quem usa: o 20 (a ml.receber_e_atender), o 21 (a ml.supervisao) e o 22 (a ml.motivo_de_descarte).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Nenhuma conversa muda de estado no Merge: só a mensagem que chega depois é lida.
-- O que é:
--   1. ml.pede_sobre_os_dados_no_whatsapp: a leitura do chat do site (a ml.chat_site_pede_sobre_os_dados, do sql/301), sem o que é dos
--      pacientes e dos clientes de quem escreve, sem quem corrige o próprio número e sem o uso do painel da RXSync.
--   2. ml.entrada_sobre_os_dados: na chegada, em qualquer conversa individual com contato, abre a escalada de LGPD de sempre (a
--      ml.escalar_contato), também com a conversa segurada, pausada ou fora de missão, e com quem pediu para sair na mesma mensagem.
--   3. Enquanto a escalada espera, a iniciativa para o mesmo número, por outra conversa, também não sai.
-- Funções recriadas a partir da última versão: chat_site_pede_sobre_os_dados (sql/301, com mais jeitos de pedir, também no chat do
-- site), receber_e_atender (sql/201), supervisao (sql/248) e motivo_de_descarte (sql/261).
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
  c_apagar constant text := '(apag(a|ue|uem|ar|arem|assem)|exclu(a|am|i|ir|irem|issem)|delet(a|e|em|ar|arem|assem)|remov(a|am|e|er|erem|essem)|retir(a|e|em|ar|arem)|tir(a|e|em|ar|arem)|elimin(a|e|em|ar|arem)|limp(a|e|em|ar)|descart(a|e|em|ar)|desconsider(a|e|em|ar)|cancel(a|e|em|ar|arem)|destru(a|am|ir)|risqu(e|em)|esquec(a|am|e|er|erem)|jog(a|ue|uem|ar) fora|d(a|e|eem|ar) (um )?fim (em|n[ao]s?|a)|sum(a|am|ir) com)';
  c_usar constant text := '(us(e|em|ar|arem|ando|assem)|utiliz(e|em|ar|arem|ando)|compartilh(e|em|ar|arem|ando)|(re)?pass(e|em|ar|arem|ando)|divulg(ue|uem|ar|arem|ando)|vend(a|am|er|erem|endo)|guard(e|em|ar|arem|ando)|armazen(e|em|ar|arem|ando)|salv(e|em|ar|arem|ando)|mant(enham?|er|erem|endo)|fi(que|quem|car|carem|cando) com|trat(e|em|ar|arem|ando)|cadastr(e|em|ar|arem|ando)|registr(e|em|ar|arem|ando)|grav(e|em|ar|arem|ando)|cole(te|tem|tar|tando)|aproveit(e|em|ar|arem|ando)|mex(a|am|er|erem|endo) (com|em)|mand(e|em|ar|arem|ando)|envi(e|em|ar|arem|ando)|exponham?|veja[m]?|ver|acess(e|em|ar|arem|ando)|deix(e|em)|de(em)?|dar|tenham?|coloqu(e|em)|bot(e|em)|(fac(a|am)|fazer|fazerem) (nada|uso|propaganda|mais nada|qualquer coisa) (com|d[aeo]s?))';
  c_nao constant text := '(nao|nem|nunca|jamais|ninguem|proibo|proibido)';
  -- O que cabe entre o "não" e o verbo dito à equipe.
  c_meio constant text := '((mais|nunca|voces|voce|a avx|a equipe|a empresa|avx|ninguem|e|pra|para|podem?|devem?|precisam?|(quero|queria|gostaria|desejo|gosto|autorizo|autorizei|permito|permiti|aceito|admito|concordo|dou permissao|dei permissao|dou autorizacao|dei autorizacao)( mais)?( (que|de que|com que|em|para|pra|a|o))?|que|de|fiquem|ficar|fique|continuem|voltem|a|em hipotese alguma|de jeito nenhum|de forma alguma|eh|por ai) ){0,7}';
  c_quem constant text := '((a|o) )?(voces|ninguem|alguem|avx|equipe|empresa|outra empresa|terceiros|outros|gente)';
  r text[]; s text; t text; v_t text; v_pergunta boolean; v_errado boolean;
BEGIN
  v_t := regexp_replace(regexp_replace(regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '\m(q|qe)\M', 'que', 'g'), '\mkero\M', 'quero', 'g'), '\m(n|ñ|naum|num)\M', 'nao', 'g');
  v_t := regexp_replace(regexp_replace(v_t, '\m(vcs|ces)\M', 'voces', 'g'), '\m(vc|ce)\M', 'voce', 'g');
  -- "Apaguem, por favor, meus dados" é um trecho só; e o "né?" no fim faz do trecho uma pergunta.
  v_t := regexp_replace(v_t, '[\s,]*\m(por favor|porfavor|por gentileza|pfv|pf)\M[\s,]*(?=[a-z])', ' ', 'g');
  v_t := regexp_replace(v_t, '[\s,]*\m(ne|nao e|certo|correto|verdade|e isso)\M\s*\?', '?', 'g');
  -- "Meu número, não usem".
  v_t := regexp_replace(v_t, '\m((meus?|minhas?) [a-z]+)\s*,\s*(nao|nunca) (?=' || c_usar || '\s*($|[.!,;]))', '\1 nao ', 'g');
  v_errado := v_t ~ '\m(numero|telefone|celular|contato|whats|whatsapp|e-?mail) ((ta|esta|e|foi|que (passei|deixei)) )*(errado|trocado|de outra pessoa)\M|\m(numero|telefone|celular|contato|whats|whatsapp|e-?mail) nao (e|eh) (o )?meu\M|\m(errei|troquei) (o|meu) (numero|telefone|contato)\M';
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
    IF t ~ (' ' || c_apagar || ' ' || c_calma || '((a|o|as|os) [a-z]+ e )?' || c_dono || ' ')
       OR t ~ (' (apaguem|excluam|deletem|removam|esquecam) ' || c_calma || 'tudo (o )?que (eu )?(ja )?(disse|falei|contei|conversei) ')
       OR t ~ (' (quero|queria|gostaria|prefiro|exijo) que ' || c_dono || ' (suma|sumam|sumisse|sumissem|desaparecam?|saiam?) (?!d[aeo]s? ' || c_aparelho || ' )')
       OR t ~ ' (quero|queria|gostaria de|prefiro|preciso) ser (esquecid|apagad|excluid|deletad)[oa] '
       -- "Esse número não é meu, apaguem", "passei o número errado, apaga": o que apagar foi dito antes.
       OR v_errado AND t ~ ' (apag(a|ue|uem)|exclu(a|am|i)|delet(a|e|em)|remov(a|am|e)|tir(a|e|em)|esquec(a|am|e))( (ele|isso|ai|dai|de vez|logo|obrigad[oa]|por favor|o numero|esse numero|da lista|do (sistema|cadastro)))* $'
       OR t ~ (' (apaguem|excluam|deletem|removam|retirem|eliminem|descartem) ' || c_calma || '(o|os|a|as|todos os) (dados|cadastro|numero|telefone|celular|contato|nome|informacoes|registros?)(?! (d[aeo]s?|n[ao]s?) ((minha|meu) )?(casa|demonstracao|' || c_aparelho || ') ) ')
       OR t ~ (' (quero|queria|gostaria|solicito|peco|exijo|preciso|requeiro|desejo|pedido|pedir|solicitar|faco|favor|providenciem|facam) ([a-z]+ ){0,4}(exclusao|remocao|eliminacao|delecao|descarte|apagamento|retirada|anonimizacao) (total |completa |imediata )?(de )?' || c_dono || ' ')
       OR t ~ (' ' || c_dono || ' ((nao )?(quero|queria|podem?|e pra|e para|tem que|tem de|precisam?|devem?|sejam?|fossem?|ser|que|completamente|imediatamente|todos) ){1,5}(ser )?(' || c_apagar || '|(apagad|excluid|deletad|removid|eliminad|retirad|esquecid|descartad)[oa]s?) ')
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
       OR s ~ (' (nao (tem|tenho|dou|dei|receberam|deram)|sem) (a )?(minha |nenhuma )?(permissao|autorizacao|consentimento|direito) (pra|para|de) (voces )?' || c_usar || ' ' || c_dono || ' ')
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
COMMENT ON FUNCTION ml.chat_site_pede_sobre_os_dados(text) IS 'O chat do site da AVX, nos dois modos, e o WhatsApp (DEC-554, DEC-558, travas 59, 69 e 147): a pessoa pede para não usar, não guardar, não passar ou apagar os dados dela. A pergunta sobre o uso, o que a própria pessoa não quer informar e a ordem para a casa não contam.';
REVOKE ALL ON FUNCTION ml.chat_site_pede_sobre_os_dados(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.pede_sobre_os_dados_no_whatsapp(p_texto text, p_cliente_rxsync boolean DEFAULT false)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text := ml.simplificar(COALESCE(p_texto, ''));
  c_coisa constant text := '(dados?( pessoais)?|informac(ao|oes)|cadastros?|numeros?|telefones?|celular(es)?|contatos?|nomes?|conversas?|mensage(m|ns)|historicos?|fichas?|registros?|e-?mails?|cpf|prontuarios?|fotos?)';
  c_deles constant text := '(pacientes?|clientes?|profissiona(l|is)|medic[oa]s?|dentistas?|psicolog[oa]s?|secretarias?|funcionari[oa]s?|recepcionistas?|colegas?|soci[oa]s?|clinicas?|consultorios?|assistente|agenda|pagamento|cobranca|cartao|acesso|login|teste)';
  c_numero constant text := '(numero|telefone|celular|contato|whats|whatsapp|zap|wpp|e-?mail|nome|endereco)( (antigo|velho|errado|anterior|fixo|pessoal|de cima))?';
BEGIN
  IF length(t) > 4000 THEN t := left(t, 4000); END IF;
  -- Os dados dos pacientes, dos clientes ou do cartão de quem escreve: não são o pedido do titular.
  t := regexp_replace(t, '\m((tod[ao]s )?(os|as|o|a|meus?|minhas?|noss[oa]s?|uns|umas?|um) )?' || c_coisa || '( [a-z]+)? (d[eoa]s?|dess[ea]s?|dest[ea]s?|daquel[ea]s?) ((um|uma|uns|umas|meus?|minhas?|noss[oa]s?|algum|alguma|outr[oa]|cada) )?' || c_deles || '\M', 'coisa', 'g');
  t := regexp_replace(t, '\m((o|a|os|as|tod[oa]s) )*' || c_coisa || ' (del[ea]s?)\M', 'coisa', 'g');
  t := regexp_replace(t, '\m(meus?|minhas?|noss[oa]s?) dados (bancarios|fiscais)\M', 'coisa', 'g');
  -- Cancelar o cadastro, o contato ou o atendimento é do serviço: segue o caminho de hoje.
  t := regexp_replace(t, '\mcancel(a|e|em|ar|arem|o)\M', 'encerrar', 'g');
  -- Quem corrige o próprio número: há outro no lugar.
  IF t ~ '\m(us(a|e|em|ar)|utiliz(a|e|em)|anot(a|e|em)|salv(a|e|em)|coloc(a|ar)|coloqu(e|em)|troc(a|ar)|troqu(e|em|ei)|mud(a|ar|e|em|ei)|atualiz(a|ar|e|em)|mand(a|e|em)|cham(a|e|em)|lig(a|ue|uem)|fal(a|e|em)|registr(a|e|em)|cadastr(a|e|em)) ((so|no|na|n?ess[ea]|n?est[ea]|o|a|pra|para|pelo|com) ){0,3}((numero|telefone|celular|contato|whats|whatsapp|e-?mail) )?(outr[oa]|nov[oa]|este|esse|esta|essa|aqui|certo|correto|da clinica|do consultorio|[0-9(+])'
     OR t ~ '\m(o|meu|numero|telefone) (certo|correto|atual|novo) (e|eh)\M|\m(numero|telefone|contato|whats|whatsapp|nome) (novo|certo|correto|atual) (e|eh)\M|\m(nao e|nao eh) (o )?(meu|minha)\M' THEN
    t := regexp_replace(t, '\m((o|a|ess[ea]|est[ea]) )?(meus?|minhas?) ' || c_numero || '\M', 'coisa', 'g');
    t := regexp_replace(t, '\m(o|ess[ea]|est[ea]) ' || c_numero || ' (que )?(eu )?(ja )?(te |lhe )?(passei|deixei|mandei|dei|informei)\M', 'coisa', 'g');
  END IF;
  -- O cliente da RXSync mexendo no painel ("como apago meu número da assistente?", "quero apagar essa conversa"): é suporte.
  IF p_cliente_rxsync AND t ~ '\m(como|onde|consigo|posso|quero|queria|gostaria de|preciso|vou|da pra|da para|tem como|painel|plataforma|sistema|tela|menu|botao|conect[a-z]*|desconect[a-z]*|qr|configur[a-z]*|integrac[a-z]*)\M' THEN
    t := regexp_replace(t, '\m((o|a|os|as|ess[ea]s?|est[ea]s?) )?(meus?|minhas?|noss[oa]s?|ess[ea]|est[ea]) (numero|telefone|celular|contatos?|whats|whatsapp|zap|wpp|e-?mail|nome|endereco|cadastro|conversas?|mensage(m|ns)|historico|registros?|ficha|chat|conta)\M', 'coisa', 'g');
  END IF;
  RETURN ml.chat_site_pede_sobre_os_dados(t);
END
$fn$;
COMMENT ON FUNCTION ml.pede_sobre_os_dados_no_whatsapp(text, boolean) IS 'O pedido claro da própria pessoa para não usarem ou apagarem os dados dela, no WhatsApp (DEC-558, travas 59 e 69): a leitura do chat do site, sem os dados dos pacientes ou clientes de quem escreve, sem a correção do próprio número e, no cliente da RXSync, sem o uso do painel.';
REVOKE ALL ON FUNCTION ml.pede_sobre_os_dados_no_whatsapp(text, boolean) FROM PUBLIC;

-- Na chegada (o 20). O que a pessoa recebe não muda de texto: quem também pediu para sair recebe a confirmação fixa de sempre; os
-- outros, nada, como na escalada de LGPD que já existia.
CREATE OR REPLACE FUNCTION ml.entrada_sobre_os_dados(p_r jsonb, p_hmac_conversa text, p_grupo boolean, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; e jsonb; v_acao text := p_r->>'acao';
BEGIN
  IF COALESCE(p_grupo, false) OR COALESCE(btrim(p_texto), '') = '' OR v_acao IS NULL OR v_acao IN ('ignorar', 'transcrever', 'secretaria') THEN RETURN p_r; END IF;
  SELECT x.* INTO k FROM ml.contatos x
  WHERE x.numero_hmac = p_hmac_conversa AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
  ORDER BY (x.id::text = COALESCE(p_r->>'contato_id', '')) DESC, x.ativo DESC, x.id DESC LIMIT 1;
  IF NOT FOUND OR NOT ml.pede_sobre_os_dados_no_whatsapp(p_texto, k.marca = 'rxsync' AND k.papel_negocio = 2) THEN RETURN p_r; END IF;
  -- Já espera o Jean por isso: o aviso não se repete, e nada responde.
  IF NOT EXISTS (SELECT 1 FROM ml.escaladas s WHERE s.contato_id = k.id AND s.tipo = 'lgpd' AND s.estado = 'esperando') THEN
    e := ml.escalar_contato(k.id, CASE WHEN p_r->>'mensagem_id' ~ '^[0-9]{1,18}$' THEN (p_r->>'mensagem_id')::bigint END,
                            'escalar', 'lgpd', 'Pedido sobre os dados pessoais (LGPD).');
    -- A escalada que já esperava por outro motivo passa a ser a de LGPD.
    UPDATE ml.escaladas SET tipo = 'lgpd', saida = 'escalar', frase = 'Pedido sobre os dados pessoais (LGPD).'
    WHERE id = (e->>'escalada_id')::bigint AND tipo <> 'lgpd';
    p_r := p_r || jsonb_build_object('aviso', e->>'evento', 'missao_id', e->'missao_id', 'contato_id', k.id, 'detalhe', e->>'detalhe');
  END IF;
  RETURN p_r || jsonb_build_object('acao', CASE WHEN v_acao = 'confirmar_saida' THEN v_acao ELSE 'nada' END);
END
$fn$;
COMMENT ON FUNCTION ml.entrada_sobre_os_dados(jsonb, text, boolean, text) IS 'Workflow 20 (DEC-558, travas 59 e 69): a mensagem que chega com o pedido claro sobre os dados pessoais abre a escalada de LGPD e pausa o contato; a IA não é chamada, a confirmação da saída segue, e o Jean é avisado uma vez enquanto ela espera.';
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
