-- 390_palavras_de_saida.sql — O pedido de saída com "msg", o "pode parar" e o "me tira da dúvida" (DEC-648; travas 1 e 3).
-- Quem usa: o 20, antes da IA, em toda mensagem que chega; o chat do site da AVX, na mesma conferência.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato e nada liga.
-- O que é: a conferência fixa do "pare" conhecia "mensagem" e não conhecia "msg": "não mande mais msg" e "não quero mais msgs" só valiam se a IA
--   percebesse. O "pode parar", o "pare com isso" e o "pare por gentileza" também não. E o "me tira da dúvida", de quem quer saber mais, valia como
--   saída e bloqueava a pessoa para sempre, sem aviso ao Jean.
-- Funções recriadas a partir da última versão: conferir_entrada.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.conferir_entrada(p_texto text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'ml', 'pg_catalog', 'pg_temp'
AS $function$
  WITH t AS (SELECT ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ' AS s, 
    -- Só para o pedido de saída: "msg" e "msgs" valem como "mensagem", e "me tira da dúvida" é pergunta (DEC-648).
    ' ' || btrim(regexp_replace(regexp_replace(regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g'), '\mmsgs?\M', 'mensagem', 'g'),
      '\m(me )?(tira|tire) (da|dessa|desta) duvida\M(?! e (da|dessa|desta|daqui|dai|do)\M)', 'duvida', 'g')) || ' ' AS sem_ponto,
    -- O "pare" sozinho junto dela continua sendo pedido: "me tira da dúvida, pare".
    btrim(regexp_replace(regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g'), ' *\m(me )?(tira|tire) (da|dessa|desta) duvida\M *', ' ', 'g')) AS sem_duvida)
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
      OR s ~ ' (pode fechar (o pedido|o negocio|o orcamento|com voces|com voce|entao|sim|ja)|vamos fechar|quero fechar|fechar (o )?(negocio|pedido|contrato)|fechado entao|manda (o )?(seu )?pix|me (passa|manda) (o )?(seu )?pix|chave pix|qual (o )?(seu )?pix|dados bancarios|conta bancaria|pagar agora|ja posso pagar|pra onde (eu )?(mando|faco) o pagamento) ')
  FROM t;
$function$;
