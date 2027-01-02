-- 406_frase_da_casa_nao_e_ordem.sql — A frase sobre a casa ou o sistema não é pedido de saída, "é robô?" nem "quero fechar" (DEC-667; travas 1, 3 e 5).
-- Quem usa: o 20, antes da IA, em toda mensagem que chega; o chat do site da AVX, na mesma conferência.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato e nada liga.
-- O que é: "quero sair de casa e apagar tudo num toque" e "dá pra parar de mandar notificação do alarme?" bloqueavam a pessoa para sempre; "isso é automático?",
--   sobre a cortina, recebia a frase fixa de que ela é uma IA; "vamos fechar o gesso" virava "quer fechar". O chat do site já tirava a casa da leitura (DEC-548).
-- O que fica: só o trecho claramente da casa sai da leitura; o resto da mensagem continua valendo, e na dúvida é saída. O que passa vai à IA, que ainda
--   percebe o pedido para sair e a pergunta "é IA?" (DEC-118).
-- Funções recriadas a partir da última versão: conferir_entrada, receber_mensagem, receber_depois_da_missao.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.sem_a_casa(p_texto text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s text; v_veto boolean := false;
  -- Os aparelhos e os ambientes; nunca "telefone", "celular", "sistema" nem "lista", que também são dela.
  c_casa CONSTANT text := '(luz|luzes|lampadas?|iluminacao|ar|ar condicionado|tv|tvs|televisao|som|musica|cortinas?|persianas?|cameras?|alarmes?|aquecedor|ventilador|bomba|piscina|motor|portao|portas?|janelas?|sensor|sensores|interfone|campainha|alexa|fechaduras?|interruptor(es)?|tomadas?|quarto|sala|cozinha|varanda|garagem|painel|tela)';
  c_aviso CONSTANT text := '(avisos?|alertas?|notificacao|notificacoes|sinal|imagem|imagens)';
  c_det CONSTANT text := '((mais|tanto|tanta|tantos|tantas|o|a|os|as|um|uma|esse|essa|esses|essas|todo|toda) ){0,3}';
BEGIN
  -- A pontuação vira uma barra: nenhum trecho da casa atravessa a frase ("não quero câmera. Para de me ligar").
  s := regexp_replace(ml.simplificar(p_texto), '[^a-z0-9 ]+', ' | ', 'g');
  s := ' ' || btrim(regexp_replace(s, ' +', ' ', 'g')) || ' ';
  -- O veto: a mensagem que cita a equipe, os dados, a lista ou o contato, ou que junta "quero sair" com receber ou mensagem, fica inteira.
  -- "Testar o de vocês" é interesse, e não veta.
  IF regexp_replace(s, ' (testar|usar|conhecer|ir (pra|para)|migrar (pra|para)|mudar (pra|para)) (o |a )?(sistema )?(de |d)?(voces|vcs)(?= )', ' ', 'g') ~ ' (voces|vcs|ces|dados|cadastros?|listas?|contatos?|numero|newsletter|mailing|explicar|explicacao|spam|lgpd|procon) ' OR (s ~ ' quero sair ' AND s ~ ' (receb[a-z]*|mensage(m|ns)|msgs?) ') THEN
    v_veto := true;
  END IF;
  IF NOT v_veto THEN
    -- Sair de casa ou para algum lugar; depois do "e", só com um objeto da casa ("apagar tudo" sozinho é pedido de saída).
    s := regexp_replace(s, ' quero sair(?= (de (casa|viagem|ferias|carro)|(pra|para|pro) (o |a |um |uma )?(trabalh[a-z]*|viajar|viagem|rua|passear|jantar|almocar|praia|escola|academia)|com (a casa|o carro)|(e|sem) (ter que |precisar )?(apagar|desligar|fechar|trancar|acender|deixar)( (tudo|todas|todos|a|o|as|os))* (' || c_casa || '|casa|num toque|com um toque|pelo celular|pelo app)) )', ' coisa', 'g');
    s := regexp_replace(s, ' quero sair(?= (d[ao] (aluguel|apartamento|ape|casa|predio|quarto|garagem|cama|banho|alexa|excel|sistema (atual|antigo|que (eu |a gente )?(uso|usamos|usa|tenho|temos)))|d[ao] (minha |nossa )?(agenda|planilha|caderno) (de papel|do excel)|d[ao] papel|da (minha|nossa) (agenda|planilha)) )', ' coisa', 'g');
    -- O nome do sistema de outra empresa: só com o sinal de troca logo depois, e nunca com a palavra que pode ser dela.
    s := regexp_replace(s, ' quero sair(?= d[ao] (?!(chat|conversa|grupo|base|sistema|programa|whats|whatsapp|zap|seu|sua|maria|avx|rxsync|radar|banco|nada|campanha|divulgacao|propaganda|projeto|negocio|agenda|planilha|escritorio|empresa|atendimento|servico|prospeccao|promocao)\M)[a-z]+ ((e|mas|pra|para) )?(quero |queria )?(testar|usar|migrar|trocar|conhecer|ir (pra|para)|mudar (de|pra|para)|porque e caro|pq e caro|e caro) )', ' coisa', 'g');
    s := regexp_replace(s, ' (quando|sempre que|toda vez que|cada vez que|na hora que) (eu |a gente )?quero sair(?= (de casa )?[a-z ]*' || c_casa || ' )', ' coisa', 'g');
  END IF;
  -- O aviso que o aparelho manda: "parar de mandar notificação do alarme", "não quero mais mensagem no painel".
  -- "Mensagem" só conta com o painel: a mensagem da câmera pode ser a propaganda dela.
  IF NOT v_veto THEN
    s := regexp_replace(s, ' (par(a|e|ar|em) de (mandar|enviar|receber)|nao quero (mais )?(receber )?|nao mande mais|nao envie mais) ?' || c_det || '(' || c_aviso || ' (d[ao]s?|n[ao]s?) ' || c_casa || '|(mensagem|mensagens|msgs?) no painel)(?= )(?! d[oe] (meu )?(celular|telefone|whatsapp|zap) )', ' coisa', 'g');
  END IF;
  -- A ordem ao aparelho: "parar de mandar a luz acender", "para de ligar a tv".
  s := regexp_replace(s, ' par(a|e|ar|em) de (mandar|ligar) ((a|o|as|os) )' || c_casa || '(?= )', ' coisa', 'g');
  -- O aparelho é quem faz ("a câmera para de mandar imagem"), sem "me" e sem um "não quero" na mesma frase.
  IF NOT v_veto AND s !~ ' (nao (quero|queria|tenho interesse|preciso|gostei)|sem interesse|chega) ' THEN
    s := regexp_replace(s, '( (a|o|as|os|minha|meu|essa|esse) ' || c_casa || ') (que )?par(a|e|ar|em|am) de (mandar|enviar|ligar|chamar)(?= (sozinh[oa]s?|sem querer|quando|de madrugada|a noite|do nada|imagem|imagens|aviso|avisos|alerta|alertas|notificacao|notificacoes) )', '\1 coisa', 'g');
  END IF;
  -- O item que sai da lista do projeto.
  s := regexp_replace(s, '(?<! me) tirar da lista(?= (a|o|as|os|essa|esse) ' || c_casa || ' )', ' coisa', 'g');
  -- O fechar da obra, da porta e da agenda, e o contrato com outra pessoa.
  s := regexp_replace(s, ' (vamos|quero) fechar(?= ((o|a|os|as|um|uma|esse|essa|meu|minha|nosso|nossa|todas as|todos os) )?(gesso|forro|drywall|sanca|teto|parede|paredes|sacada|varanda|area|vao|marcenaria|obra|cortinas?|persianas?|portas?|janelas?|portao|casa|loja|quarto|sala|cozinha|piscina|garagem|agenda|clinica|consultorio|horarios?|semana|mes|ano|caixa|dia|projeto (executivo|eletrico|luminotecnico|de arquitetura|com (o|a) (arquitet[oa]|engenheir[oa]|designer))) )', ' coisa', 'g');
  s := regexp_replace(s, ' (vamos |quero )?fechar (o )?(negocio|contrato)(?= com (o|a|os|as|um|uma|outr[oa]) (nossa |nosso |meu |minha )?(arquitet[oa]|engenheir[oa]|construtora|pedreiro|eletricista|gesseiro|marceneiro|designer|decorador[a]?|empreiteir[oa]|imobiliaria|empresa) )', ' coisa', 'g');
  RETURN s;
END
$fn$;
COMMENT ON FUNCTION ml.sem_a_casa(text) IS 'O texto simplificado, sem os trechos que falam da casa, da obra ou do sistema antigo e que pareceriam pedido de saída ou fechamento (DEC-667).';
REVOKE ALL ON FUNCTION ml.sem_a_casa(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.conferir_entrada(p_texto text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'ml', 'pg_catalog', 'pg_temp'
AS $function$
  WITH t AS (SELECT ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ' AS s, 
    -- Só para o pedido de saída: "msg" e "msgs" valem como "mensagem", e "me tira da dúvida" é pergunta (DEC-648).
    ' ' || btrim(regexp_replace(regexp_replace(regexp_replace(ml.sem_a_casa(p_texto), '[^a-z0-9]+', ' ', 'g'), '\mmsgs?\M', 'mensagem', 'g'),
      '\m(me )?(tira|tire) (da|dessa|desta) duvida\M(?! e (da|dessa|desta|daqui|dai|do)\M)', 'duvida', 'g')) || ' ' AS sem_ponto,
    -- O "pare" sozinho junto dela continua sendo pedido: "me tira da dúvida, pare".
    btrim(regexp_replace(regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g'), ' *\m(me )?(tira|tire) (da|dessa|desta) duvida\M *', ' ', 'g')) AS sem_duvida,
    -- "Vamos fechar o gesso" e "quero fechar a agenda na sexta" não são o fechar do negócio (DEC-667).
    ' ' || regexp_replace(ml.sem_a_casa(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ' AS sem_casa)
  SELECT jsonb_build_object(
    -- A negação clara não é pedido de saída (DEC-606); na dúvida, é.
    'sair', (sem_duvida ~ '^((pode|podem) parar|pare com isso|pare|para|parar|parem|sair|cancelar|cancela|remover|remove|stop|unsubscribe|chega|descadastr[a-z]*|nao quero mais|me deixa em paz|me deixe em paz|para com isso|me tira disso|me (tira|tire|remove|remova|exclua|exclui))( (por favor|por gentileza|pf|pfv|pfvr|obrigad[oa]|obg))*$'
      OR sem_ponto ~ ' (remova|remove|remover|tira|tire|tirar|exclua|excluir|exclui|apague|apaga|apagar|delete|deleta) (o )?meu (numero|contato|telefone|cadastro|zap|whats|whatsapp)( (dai|ai|daqui|dessa lista|desta lista|da lista|da sua lista|do cadastro|de voces|do seu cadastro|por favor|pf|pfv|obrigad[oa]))*( (nao tenho interesse|nao quero|chega|nao me (mande|mandem|chame) mais))? $'
      OR sem_ponto ~ ' (nao (quero|desejo) (mais )?(receber|mensagens?|mensagem|contato|ser (contatad[oa]|procurad[oa])|que (me )?(mande|mandem|chame|chamem|escreva|escrevam|procure|procurem|entre em contato|ligue))|parem? de (me )?(mandar|enviar|escrever|chamar|ligar|procurar)|para de (me )?(mandar|enviar|escrever|chamar|ligar|procurar)|parar de (me )?(mandar|enviar|escrever)|pare (de )?(me )?(incomodar|perturbar)|nao me (mande|mandem|envie|envia|manda|chame|chama|escreva|escreve|ligue|liga) mais|nao me (mande|mandem|envie|envia|manda|escreva|escreve) (mensagens?|mensagem|nada)|nao me (procure|procurem|perturbe|incomode|perturba|incomoda|escreva|escreve)|nunca mais (me )?(mande|mandem|envie|escreva|escrevam|chame)|nao (entre|entrem|entra) mais em contato|nao (me )?(contate|contatem|contacte)|nao autorizei (esse |este )?(contato|mensagens?)|(me )?tirar da lista|bloquei[ae] (o )?meu (numero|contato)|me (tira|tire|remove|remova|exclua|exclui|retire|retirem) (da|dessa|desta|daqui|dai|do)|me descadastr[a-z]*|descadastr[a-z]* (o )?meu (numero|contato)|(quero|queria) (me )?descadastrar|retire (o )?meu (contato|numero)|pode tirar (o )?meu (numero|contato)|nao quero ser incomodad[oa]|nao (entre|entrar) mais em contato|apaguem (os )?meus dados|esquece (o )?meu numero|exclu(a|am|ir|ao|sao|i)( d)?(os)? meus dados|exclusao dos meus dados|sair da lista|quero sair|quero ser removid[oa]|me deixa em paz|me deixe em paz|parar de receber (mensagens?|mensagem|essas mensagens|isso)|unsubscribe) '
      -- "Não mande mais" só no fim da frase ou com "nada", "mensagem", "isso" ("não mande mais que 3 fotos" não é saída).
      OR sem_ponto ~ ' nao (mande|manda|mandar|envie|envia|enviar|mandem|enviem|escreva|escrever) mais( (nada|mensagens?|mensagem|isso|aqui|pra mim|por favor|pf|obrigad[oa]))* $')
      AND NOT ml.nega_a_saida(p_texto),
    -- "É IA?": a pergunta dirigida a ela, e não a palavra solta ("a clínica já tem um chatbot", "como funciona a
    -- assistente virtual de vocês?"). O resto, a IA percebe (o sinal perguntou_se_e_ia, DEC-118).
    'robo', btrim(s) ~ '^(e |eh |isso e |isso eh |vc e |voce e |tu e )?(uma |um )?(robo|bot|chatbot|ia|humano|humana|chatgpt|gpt)( mesmo)?$'
      OR btrim(s) ~ '^(e |eh |isso e |isso eh |vc e |voce e |tu e )(uma |um )?(real|de verdade|gente|automatic[oa]|automatizad[oa]|maquina|pessoa|atendente|virtual|sistema|programa)( mesmo)?$'
      OR s ~ ' ((e|eh|isso e|isso eh) (uma |um )?(ia|robo|bot|gravacao|resposta automatica|mensagem automatica|atendimento automatico|assistente virtual)|(pessoa|gente|humano|humana) ou (robo|bot|ia|maquina)|(robo|bot|ia|maquina) ou (pessoa|gente|humano|humana)|falo com (um |uma )?(robo|bot|ia|maquina)|(isso e|isso eh|voce e|vc e|tu e) (um |uma )?(automatic[oa]|automatizad[oa]|maquina)|(e|eh) automatico isso|isso (e|eh) automatico|(e|eh) (uma |um )?atendente (mesmo|de verdade|real|humana?o?)|(voce e|vc e|vc eh|voce eh|tu e|tu eh) (o |a |uma |um )?(ia|robo|bot|chatbot|chatgpt|gpt|inteligencia artificial|assistente virtual|virtual|pessoa|humano|humana|gente|de verdade|maquina|gravacao|atendente|real|programa|sistema|automatic[oa])|(voce|vc|tu) (e|eh) (real|de verdade|gente|humano|humana)|(e|eh) (uma |um )?(humano|humana|gente de verdade)|(e|eh) (uma )?pessoa (que|quem) (responde|escreve|ta respondendo|esta respondendo)|tem (um |uma )?atendente (humano|humana|de verdade|real)|tem alguem ai|(e|eh) a maquina respondendo|pessoa de verdade|pessoa real|ser humano|gente de verdade|falando com (uma |um |a |o )?(pessoa|humano|gente|alguem de verdade|maquina|robo|bot|ia|atendente)|resposta automatica|mensagem automatica|atendimento automatico) ',
    -- "Pra quem é": a pergunta sobre ela e o pedido, e não "pra quem eu mando o projeto?".
    'para_quem', s ~ ' ((pra|para) quem (e|eh|seria|voce trabalha|vc trabalha)( o| a| esse| este| essa| esta)?( pedido| orcamento| servico| compra)? |(e|eh) (pra|para) quem |de qual empresa |qual (a )?empresa (voce|vc|de voces|voces) (e|eh|representa|trabalha)|que empresa (e|eh) (essa|voces)|de onde (voce|vc) (e|eh|fala)|cnpj|em nome de quem|quem (e|ta|esta) (falando|pedindo)|quem (e|eh) (voce|vc)|qual (seu|o seu) nome completo) ',
    -- Fechar e pagar: o pedido dirigido a ela, e não a proposta do fornecedor que fala de boleto, nota fiscal ou forma de
    -- pagamento (essa vai à IA, que lê o preço e as condições).
    'fechar', btrim(s) ~ '^(pode fechar|fechamos entao|fechamos)( (entao|sim|ja|pode|ok))*$'
      OR sem_casa ~ ' (pode fechar (o pedido|o negocio|o orcamento|com voces|com voce|entao|sim|ja)|vamos fechar|quero fechar|fechar (o )?(negocio|pedido|contrato)|fechado entao|manda (o )?(seu )?pix|me (passa|manda) (o )?(seu )?pix|chave pix|qual (o )?(seu )?pix|dados bancarios|conta bancaria|pagar agora|ja posso pagar|pra onde (eu )?(mando|faco) o pagamento) ')
  FROM t;
$function$;

CREATE OR REPLACE FUNCTION ml.robo_de_outra_coisa(p_texto text, p_marca text)
RETURNS boolean LANGUAGE plpgsql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s text; v_antes text;
BEGIN
  s := ' ' || btrim(regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g')) || ' ';
  v_antes := s;
  -- "Aqui quem responde é uma IA": a clínica fala da própria automação, sem perguntar nada.
  IF position('?' IN COALESCE(p_texto, '')) = 0 THEN
    s := regexp_replace(s, ' quem (responde|atende)( (aqui|agora|ai|hoje|voce|vc|no whatsapp|as mensagens)){0,2} (e|eh) (uma |um |a |o )?(nossa |nosso )?(ia|robo|bot|chatbot|assistente virtual)(?= )', ' coisa', 'g');
  END IF;
  -- Na AVX, "é automático?", "é um sistema?" e "o mordomo é uma IA?" falam da casa.
  IF p_marca = 'avx' THEN
    s := regexp_replace(s, ' (assistente|mordomo|alexa|aplicativo|app|central|casa)( (da|de|do) [a-z]+)? (e|eh) (uma |um )?(ia|robo|bot|assistente virtual)(?= )', ' coisa', 'g');
    s := regexp_replace(s, '(?<! voce)(?<! vc)(?<! tu) (e|eh) (um |uma )?(automatic[oa]|automatizad[oa]|sistema|programa|maquina|virtual)( isso)?(?= )', ' coisa', 'g');
  END IF;
  RETURN s <> v_antes AND NOT (ml.conferir_entrada(s)->>'robo')::boolean;
END
$fn$;
COMMENT ON FUNCTION ml.robo_de_outra_coisa(text, text) IS 'A palavra de robô fala da casa (na AVX) ou da automação da própria pessoa, e não dela: em vez da frase fixa, a IA lê e responde (DEC-667).';
REVOKE ALL ON FUNCTION ml.robo_de_outra_coisa(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.receber_mensagem(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text, p_tipo text, p_citados text[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_pessoa text := CASE WHEN p_hmac_pessoa ~ '^[0-9a-f]{64}$' THEN p_hmac_pessoa END;
  v_tipo   text := CASE WHEN p_tipo IN ('texto', 'foto', 'audio') THEN p_tipo ELSE 'texto' END;
  v_texto  text := NULLIF(left(btrim(COALESCE(p_texto, '')), 20000), '');
  c        jsonb;
  k        ml.contatos;
  mi       ml.missoes;
  v_msg    bigint;
  v_fixa   text;
  v_novo   boolean;
  v_depois bigint;
BEGIN
  IF COALESCE(p_hmac_conversa, '') !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'conversa sem número'; END IF;
  -- Num grupo, sem o telefone de quem escreveu, não dá para conferir a lista nem o opt-out da pessoa: não vai à IA, não
  -- guarda o texto, e o Jean fica sabendo uma vez por dia por grupo (DEC-083).
  IF p_grupo AND v_pessoa IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = p_hmac_conversa AND m.contato_id IS NULL
                   AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
      VALUES (NULL, p_hmac_conversa, 'entrada', NULL, v_tipo, 'recebida');
      RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_sem_numero');
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  v_pessoa := COALESCE(v_pessoa, p_hmac_conversa);
  c := CASE WHEN v_texto IS NULL THEN '{}'::jsonb ELSE ml.conferir_entrada(v_texto) END;

  -- A lista dos que ela não responde (trava 28): nada vai à IA, nada é guardado; o pedido de saída vale em silêncio.
  IF ml.registrar_ignorado(v_pessoa) THEN
    IF (c->>'sair')::boolean THEN PERFORM ml.registrar_saida(v_pessoa); END IF;
    RETURN jsonb_build_object('acao', 'ignorar');
  END IF;

  SELECT * INTO k FROM ml.contatos WHERE numero_hmac = p_hmac_conversa AND ativo;
  -- O contato da secretária com ela pausada ou encerrada: como quem escreve de fora (DEC-110).
  IF k.id IS NOT NULL AND EXISTS (SELECT 1 FROM ml.missoes x WHERE x.id = k.missao_id AND x.papel = 'secretaria' AND x.estado <> 'em_andamento') THEN
    k := NULL;
  END IF;

  -- O opt-out, de qualquer número (trava 1). No grupo, bloqueia a pessoa e para de escrever no grupo (trava 21).
  IF (c->>'sair')::boolean THEN
    v_novo := NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_pessoa);
    PERFORM ml.registrar_saida(v_pessoa, CASE WHEN p_grupo THEN k.id END);
    -- Confirma uma vez só: depois, silêncio (o fluxo, seção 4).
    IF v_novo AND NOT p_grupo AND ml.pode_confirmar_saida() THEN
      RETURN jsonb_build_object('acao', 'confirmar_saida', 'texto', ml.texto_fixo('saida', NULL));
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- O número errado (DEC-515, trava 150): a quem ela escreveu numa missão e responde que é engano vale como o opt-out, com
  -- a confirmação fixa de sempre: encerra a conversa, cancela os retornos e as retomadas, e nada novo abre com o número.
  IF NOT p_grupo AND ml.numero_errado(v_texto) AND ml.ela_escreveu_primeiro(p_hmac_conversa) THEN
    v_novo := NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_pessoa);
    PERFORM ml.registrar_saida(v_pessoa);
    IF v_pessoa <> p_hmac_conversa THEN PERFORM ml.registrar_saida(p_hmac_conversa); END IF;
    IF v_novo AND ml.pode_confirmar_saida() THEN
      RETURN jsonb_build_object('acao', 'confirmar_saida', 'texto', ml.texto_fixo('saida', NULL));
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- Quem já conversou com ela numa missão de orçamento ou de prospecção e não está mais nela (a missão acabou, ou ele
  -- saiu como "não atende") não cai na secretária (DEC-178): ela responde uma vez, curto, dentro do assunto da missão;
  -- a cortesia depois não tem resposta, e o assunto novo vai ao Jean.
  IF k.id IS NULL AND NOT p_grupo THEN
    v_depois := ml.contato_depois_da_missao(p_hmac_conversa);
    IF v_depois IS NOT NULL THEN
      RETURN ml.receber_depois_da_missao(v_depois, v_pessoa, v_texto, v_tipo, p_citados, c);
    END IF;
  END IF;

  -- De fora de missão, com a secretária ligada e fora de grupo: ela atende (DEC-110). O 20 manda o número, e a
  -- ml.entrar_na_secretaria abre (ou reabre) o contato na secretária.
  IF k.id IS NULL AND NOT p_grupo AND ml.secretaria_ligada() IS NOT NULL THEN
    RETURN jsonb_build_object('acao', 'secretaria');
  END IF;
  -- De fora de missão: não responde, não guarda o texto; o Jean fica sabendo uma vez por dia por número.
  IF k.id IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = v_pessoa AND m.contato_id IS NULL
                   AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
      VALUES (NULL, v_pessoa, 'entrada', NULL, v_tipo, 'recebida');
      RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_de_fora');
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- O teto de respostas por contato (DEC-115): chegou a 20 respostas na última hora ou a 60 no último dia, a mensagem
  -- fica guardada, ela não responde (nem a IA, nem a resposta fixa, nem o áudio é transcrito) e o Jean é avisado uma vez
  -- por dia por contato. A saída (acima) continua valendo sempre.
  -- O contato fica preso enquanto esta mensagem é decidida: duas ao mesmo tempo não passam juntas do teto.
  PERFORM 1 FROM ml.contatos WHERE id = k.id FOR UPDATE;
  IF ml.passou_do_teto(k.id) THEN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
    VALUES (k.id, v_pessoa, 'entrada', v_texto, v_tipo, 'recebida');
    PERFORM ml.anotar_citados(p_citados);                                                       -- travas 9 e 24
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', k.missao_id,
                              'aviso', CASE WHEN ml.avisar_teto(k.id) THEN 'teto_de_respostas' END);
  END IF;

  -- O áudio de um contato de missão é transcrito antes das conferências (o 20 chama de novo, com o texto).
  IF v_tipo = 'audio' AND v_texto IS NULL THEN
    RETURN jsonb_build_object('acao', 'transcrever', 'contato_id', k.id);
  END IF;

  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k.id, v_pessoa, 'entrada', v_texto, v_tipo, 'recebida') RETURNING id INTO v_msg;
  PERFORM ml.anotar_citados(p_citados);                                                         -- travas 9 e 24
  -- O recesso com data de volta (DEC-515, trava 149): "agora não" até essa data, sem IA, sem resposta e sem escalada.
  IF mi.papel = 'prospeccao' AND mi.estado = 'em_andamento' AND ml.anotar_recesso(v_msg) THEN
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id);
  END IF;
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k.id AND estado IN ('a_contatar', 'contatado', 'sem_resposta');

  -- As palavras fixas, antes da IA (travas 3, 4 e 5), na ordem do fluxo.
  IF (c->>'robo')::boolean AND NOT ml.robo_de_outra_coisa(v_texto, k.marca) THEN v_fixa := 'robo';
  ELSIF (c->>'para_quem')::boolean THEN v_fixa := 'para_quem';
  ELSIF (c->>'fechar')::boolean THEN v_fixa := 'fechar';
  END IF;
  IF v_fixa IS NOT NULL THEN
    PERFORM ml.enfileirar_resposta(k.id, ml.texto_fixo_da_missao(v_fixa, mi.id), 'fixa');
    IF v_fixa = 'fechar' THEN
      UPDATE ml.contatos SET estado = 'quer_fechar' WHERE id = k.id;
      RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id, 'aviso', 'quer_fechar');
    END IF;
    RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN mi.estado = 'parecer_pronto' THEN 'mensagem_depois_do_parecer' END);
  END IF;

  IF mi.estado = 'em_andamento' THEN
    RETURN jsonb_build_object('acao', 'ia', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id);
  ELSIF mi.estado = 'parecer_pronto' THEN
    RETURN jsonb_build_object('acao', 'nada', 'missao_id', mi.id, 'aviso', 'mensagem_depois_do_parecer');
  END IF;
  RETURN jsonb_build_object('acao', 'nada', 'missao_id', mi.id);                       -- pausada ou aguardando: guardada
END
$fn$;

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
  IF v_ja AND NOT v_pend AND p_texto IS NOT NULL AND ml.so_cortesia(p_texto) THEN
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id);
  END IF;
  RETURN jsonb_build_object('acao', 'ia', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id, 'depois_da_missao', true);
END
$fn$;
