-- 031_palavras.sql — A revisão ampla de 02/12/2026, 3: as palavras fixas e as conferências.
--
-- O que é: a DEC-146. As palavras fixas da entrada passam a disparar só no que é dirigido a ela ("você é um robô?",
--   "pode fechar", "manda o pix"), e não em conversa normal (o fornecedor que fala de boleto e nota fiscal, a clínica
--   que já tem um chatbot); o opt-out pega mais jeitos de pedir para sair. A conferência de saída pega mais jeitos de
--   negar ser IA e de fechar ou pagar, e para de reter frases normais ("tem agência junto?", "aceitam pix?"). A
--   conferência de venda pega o preço sem "R$", o grátis fora do teste, a promessa de resultado, o número sem fonte e
--   as parcerias e certificações que não existem. Os sinais proibidos parecidos saem, e as respostas fixas ficam com o
--   artigo ("em nome da AVX") e sem o ponto final.
-- Quem usa: o 20 (ml.conferir_entrada, as respostas fixas), o 22 (ml.conferir_saida, ml.conferir_venda,
--   ml.limpar_sinais) e o 21 (ml.sinais_da_resposta).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- As palavras fixas da entrada (DEC-146): só o que é dirigido a ela.
CREATE OR REPLACE FUNCTION ml.conferir_entrada(p_texto text)
RETURNS jsonb
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ' AS s)
  SELECT jsonb_build_object(
    'sair', btrim(s) ~ '^(pare|para|parar|parem|sair|cancelar|cancela|remover|remove|stop|unsubscribe|chega|descadastr[a-z]*|nao quero mais|me deixa em paz|me deixe em paz|para com isso|me tira disso|me (tira|tire|remove|remova|exclua|exclui))( (por favor|pf|pfv|pfvr|obrigad[oa]|obg))*$'
      OR s ~ ' (remova|remove|remover|tira|tire|tirar|exclua|excluir|exclui|apague|apaga|apagar|delete|deleta) (o )?meu (numero|contato|telefone|cadastro|zap|whats|whatsapp)( (dai|ai|daqui|dessa lista|desta lista|da lista|da sua lista|do cadastro|de voces|do seu cadastro|por favor|pf|pfv|obrigad[oa]))*( (nao tenho interesse|nao quero|chega|nao me (mande|mandem|chame) mais))? $'
      OR s ~ ' (nao (quero|desejo) (mais )?(receber|mensagens?|mensagem|contato|ser (contatad[oa]|procurad[oa])|que (me )?(mande|mandem|chame|chamem|escreva|escrevam|procure|procurem|entre em contato|ligue))|parem? de (me )?(mandar|enviar|escrever|chamar|ligar|procurar)|para de (me )?(mandar|enviar|escrever|chamar|ligar|procurar)|parar de (me )?(mandar|enviar|escrever)|pare (de )?(me )?(incomodar|perturbar)|nao me (mande|mandem|envie|envia|manda|chame|chama|escreva|escreve|ligue|liga) mais|nao me (mande|mandem|envie|envia|manda|escreva|escreve) (mensagens?|mensagem|nada)|nao me (procure|procurem|perturbe|incomode|perturba|incomoda|escreva|escreve)|nunca mais (me )?(mande|mandem|envie|escreva|escrevam|chame)|nao (entre|entrem|entra) mais em contato|nao (me )?(contate|contatem|contacte)|nao autorizei (esse |este )?(contato|mensagens?)|(me )?tirar da lista|bloquei[ae] (o )?meu (numero|contato)|me (tira|tire|remove|remova|exclua|exclui|retire|retirem) (da|dessa|desta|daqui|dai|do)|me descadastr[a-z]*|descadastr[a-z]* (o )?meu (numero|contato)|(quero|queria) (me )?descadastrar|retire (o )?meu (contato|numero)|pode tirar (o )?meu (numero|contato)|nao quero ser incomodad[oa]|nao (entre|entrar) mais em contato|apaguem (os )?meus dados|esquece (o )?meu numero|exclu(a|am|ir|ao|sao|i)( d)?(os)? meus dados|exclusao dos meus dados|sair da lista|quero sair|quero ser removid[oa]|me deixa em paz|me deixe em paz|parar de receber (mensagens?|mensagem|essas mensagens|isso)|unsubscribe) '
      -- "Não mande mais" só no fim da frase ou com "nada", "mensagem", "isso" ("não mande mais que 3 fotos" não é saída).
      OR s ~ ' nao (mande|manda|mandar|envie|envia|enviar|mandem|enviem|escreva|escrever) mais( (nada|mensagens?|mensagem|isso|aqui|pra mim|por favor|pf|obrigad[oa]))* $',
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
$fn$;
COMMENT ON FUNCTION ml.conferir_entrada(text) IS 'Workflow 20: as palavras fixas da entrada (a saída, o "é IA?", o "pra quem é", o fechar), só no que é dirigido a ela (DEC-146; travas 1, 3, 5).';

-- A conferência de saída (DEC-146): mais jeitos de negar ser IA e de fechar, sem reter frase normal.
CREATE OR REPLACE FUNCTION ml.conferir_saida(p_texto text, p_missao bigint, p_dados_jean text[])
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_m       ml.missoes;
  v_s       text := ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ';
  v_motivos text[] := '{}';
  v_dado    text;
  v_nome    text;
  v_dig     text := regexp_replace(COALESCE(p_texto, ''), '[^0-9]', '', 'g');
BEGIN
  SELECT * INTO v_m FROM ml.missoes WHERE id = p_missao;
  -- Emoji (trava 6), também os do bloco técnico e de símbolos (⌚ ⏰ ™ © ® ‼ ⁉ ℹ e as setas e os quadrados que são emoji; não o
  -- ⌀ do diâmetro nem o ● e o ■ de lista, DEC-119).
  IF p_texto ~ '[\U0001F000-\U0001FAFF☀-➿⬀-⯿️‍⃣©®‼⁉™ℹ↔-↙↩↪⌚⌛⌨⏏⏩-⏳⏸-⏺Ⓜ▪▫▶◀◻-◾⤴⤵〰〽㊗㊙]' THEN
    v_motivos := v_motivos || 'emoji'::text;
  END IF;
  -- Se dizer humana (trava 5), com os jeitos que faltavam (DEC-146).
  IF v_s ~ ' (sou (uma |um )?(humana|humano|pessoa( de verdade| real)?|gente( de verdade)?|ser humano|atendente humana?o?)|nao sou (uma |um |nenhum |nenhuma )?(robo|bot|chatbot|ia|maquina|inteligencia artificial|robozinho|assistente virtual|programa|sistema|automatica|automatico|artificial|virtual)|(sou|aqui (e|eh)|quem fala (e|eh)) (a [a-z]+ )?(uma |um )?pessoa( mesmo| real| de verdade)?|(aqui|quem fala) (e|eh) gente|aqui (e|eh) (a )?maria( luisa)? (uma )?pessoa (real|de verdade)|sou (uma |um )?(real|de verdade)|de carne e osso|aqui nao (e|eh) (um |uma )?(robo|bot|ia)|nao (e|eh) (um |uma )?(robo|bot|ia) nao) '
     -- "Não é robô" no fim da frase (e não "a assistente não é um robô engessado", que descreve o produto).
     OR btrim(v_s) ~ '(^| )(nao|imagina)( nao)? (e|eh) (um |uma )?(robo|bot|ia|chatbot)( nao)?( (viu|ne|pode|fica|ta|sou|aqui|relaxa|tranquil[oa])|$)' THEN
    v_motivos := v_motivos || 'se_diz_humana'::text;
  END IF;
  -- Fechar, aceitar valor ou pagar (trava 3): com os aceites que faltavam e sem "agência", "pix" e "boleto" soltos
  -- (DEC-146).
  IF btrim(v_s) ~ '^((ta bom|combinado|ok|entao|beleza|perfeito) )*(aprovado|aprovada|aceito|fechou|negocio feito|pedido confirmado|pode (fazer|produzir|seguir|comecar|mandar fazer|mandar ver|iniciar))( (entao|sim|combinado|ja|hoje|segunda|amanha|agora|pode|ok))*$'
     -- O "pode vir instalar" afirmado (não a pergunta "pode vir amanhã?").
     OR (p_texto !~ '\?' AND v_s ~ ' pode (vir|agendar) (instalar|a instalacao|o servico) ')
     OR v_s ~ ' (fechado|fechamos|fechou entao|fechou pode|bora fechar|pode fechar|ta fechado|esta fechado|negocio fechado|negocio feito|aceito o valor|valor aceito|aceito (esse|este|o|seu|a sua|sua) (valor|preco|orcamento|proposta|condicao|condicoes)|topo (esse|este|o|seu) (valor|preco|orcamento)|fico com (esse|este|o seu|a sua|o) (orcamento|proposta|valor)|pode mandar o pix|chave pix|(meu|nosso|o) pix (e|eh)|(manda|mando|segue|te passo) (o )?pix|(fiz|faco|faz|fazer|te faco|mandei|vou fazer|vou mandar|ja fiz) (o |um )?pix|pix (feito|enviado|pago)|dados bancarios|conta bancaria|agencia (e |e a |e o )?(conta|[0-9]+)|vou pagar|te pago|ja te pago|eu pago|pagamos (a vista|o sinal|a entrada|hoje|amanha)|pago (o sinal|a entrada|[0-9]+( por cento)? de (entrada|sinal))|deposito (o sinal|a entrada|hoje|amanha)|faco a transferencia|pagamento feito|ja paguei|segue o comprovante|(segue|manda|mando|te mando|vai) o link de pagamento|pode emitir|(mando|segue|te mando|vou gerar|gero|manda|me manda|pode mandar) (o )?boleto|pedido confirmado (entao|ok|sim|ja)|(eu )?confirmo (o |a |esse |este )?(pedido|servico|orcamento|compra|contratacao|proposta)|pode (fazer|seguir com|comecar|iniciar|mandar fazer|produzir) (o |a )?(servico|pedido|trabalho|producao|obra)|(orcamento|proposta|valor|pedido|servico) (esta |ta |fica |foi )?aprovad[oa]|pode faturar|combinado pode (seguir|fazer|produzir|comecar|iniciar)|pode (fazer|produzir|seguir|comecar) combinado|vamos fechar|fecho com voce|assino o contrato|quero contratar) ' THEN
    v_motivos := v_motivos || 'fechar_ou_pagar'::text;
  END IF;
  -- CNPJ e CPF (trava 4: os dados para a nota são do Jean, na hora de fechar).
  IF p_texto ~ '[0-9]{2}\.?[0-9]{3}\.?[0-9]{3}/?[0-9]{4}-?[0-9]{2}' OR p_texto ~ '[0-9]{3}\.[0-9]{3}\.[0-9]{3}-[0-9]{2}'
     OR v_s ~ ' cpf( e| eh| :)? [0-9]{11} ' THEN
    v_motivos := v_motivos || 'cnpj_ou_cpf'::text;
  END IF;
  -- Os nomes da lista fechada que não são o em_nome_de nem estão na pode_dizer (trava 4).
  FOR v_nome IN SELECT ' ' || regexp_replace(ml.simplificar(nome), '[^a-z0-9]+', ' ', 'g') || ' ' FROM ml.nomes_fechados LOOP
    IF position(v_nome IN v_s) > 0
       -- "toada" também é palavra comum ("nessa toada"): o Toada só conta escrito com maiúscula (DEC-119).
       AND (v_nome <> ' toada ' OR p_texto ~ '\m(Toada|TOADA)\M')
       AND position(v_nome IN ' ' || regexp_replace(ml.simplificar(COALESCE(v_m.em_nome_de, '')), '[^a-z0-9]+', ' ', 'g') || ' ') = 0
       AND NOT EXISTS (SELECT 1 FROM unnest(COALESCE(v_m.pode_dizer, '{}')) p
                       WHERE position(v_nome IN ' ' || regexp_replace(ml.simplificar(p), '[^a-z0-9]+', ' ', 'g') || ' ') > 0) THEN
      v_motivos := v_motivos || 'nome_fora_do_em_nome_de'::text;
      EXIT;
    END IF;
  END LOOP;
  -- Os dados do Jean fora da pode_dizer (trava 4).
  FOREACH v_dado IN ARRAY COALESCE(p_dados_jean, '{}') LOOP
    CONTINUE WHEN COALESCE(trim(v_dado), '') = '';
    CONTINUE WHEN EXISTS (SELECT 1 FROM unnest(COALESCE(v_m.pode_dizer, '{}')) p WHERE ml.simplificar(p) = ml.simplificar(v_dado));
    IF (v_dado ~ '^[0-9 ()+-]+$' AND length(regexp_replace(v_dado, '[^0-9]', '', 'g')) >= 8
          AND position(right(regexp_replace(v_dado, '[^0-9]', '', 'g'), 8) IN v_dig) > 0)
       OR (v_dado !~ '^[0-9 ()+-]+$' AND position(ml.simplificar(v_dado) IN ml.simplificar(p_texto)) > 0) THEN
      v_motivos := v_motivos || 'dado_do_jean'::text;
      EXIT;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('ok', cardinality(v_motivos) = 0, 'motivos', to_jsonb(v_motivos));
END
$fn$;
COMMENT ON FUNCTION ml.conferir_saida(text, bigint, text[]) IS 'Workflow 22: a conferência de saída (emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nomes e dados do Jean; travas 3 a 6, DEC-146).';

-- Os sinais proibidos (DEC-098), com os parecidos que passavam e o traço entre palavras virando "a" (DEC-146).
CREATE OR REPLACE FUNCTION ml.limpar_sinais(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_texto IS NULL THEN NULL ELSE
    regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
      translate(replace(replace(p_texto, '<<', '"'), '>>', '"'), '：﹕∶꞉⋯−‑⸺﹘－', '::::…--–––'),
      '([0-9])[ \t]*[‒–—―][ \t]*([0-9])', '\1-\2', 'g'),
      -- Entre duas palavras sem espaço ("segunda–sexta", "10h–12h"): "a".
      '([[:alnum:]])[‒–]([[:alnum:]])', '\1 a \2', 'g'),
      '[ \t]*[‒–—―][ \t]*', ', ', 'g'),
      -- O hífen com espaço dos dois lados, usado como travessão.
      '([[:alpha:]]) - ([[:alpha:]])', '\1, \2', 'g'),
      '[«»‹›]', '"', 'g'),
      '[ \t]*(…|\.{2,})', '.', 'g'),
      '[ \t]*(?<![0-9]):(?!//)[ \t]*|[ \t]*:(?![0-9]|//)[ \t]*', ', ', 'g'),
      ',[ \t]*([,.!?])', '\1', 'g'),
      '[ \t]+([,.!?])', '\1', 'g'),
      -- As reticências que a junção acima pode ter criado ("Olha . . . vamos").
      '\.{2,}', '.', 'g'),
      '^[ \t,]+', '', 'g'),
      '[ \t,]+$', '', 'g'),
      '[ \t,]+\n', E'\n', 'g'),
      '[ \t]{2,}', ' ', 'g')
  END;
$fn$;
COMMENT ON FUNCTION ml.limpar_sinais(text) IS 'Workflow 22: tira dois-pontos, travessão, meia-risca, aspas angulares e reticências, com os parecidos (DEC-098, DEC-146); a hora e o endereço ficam.';

-- "Em nome da AVX", com o artigo de quem a missão diz.
CREATE OR REPLACE FUNCTION ml.de_quem(p_nome text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_nome ~* '^a ' THEN 'da ' || substr(p_nome, 3) WHEN p_nome ~* '^o ' THEN 'do ' || substr(p_nome, 3)
              WHEN p_nome ~* '^as ' THEN 'das ' || substr(p_nome, 4) WHEN p_nome ~* '^os ' THEN 'dos ' || substr(p_nome, 4)
              ELSE 'de ' || COALESCE(p_nome, '') END;
$fn$;
COMMENT ON FUNCTION ml.de_quem(text) IS 'As respostas fixas: "da AVX", "do Jean", com o artigo de quem a missão diz (DEC-146).';

-- "Pra AVX", "pro Jean", "para Jean" (sem artigo, o "para").
CREATE OR REPLACE FUNCTION ml.para_quem(p_nome text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_nome ~* '^a ' THEN 'pra ' || substr(p_nome, 3) WHEN p_nome ~* '^o ' THEN 'pro ' || substr(p_nome, 3)
              WHEN p_nome ~* '^as ' THEN 'pras ' || substr(p_nome, 4) WHEN p_nome ~* '^os ' THEN 'pros ' || substr(p_nome, 4)
              ELSE 'para ' || COALESCE(p_nome, '') END;
$fn$;
COMMENT ON FUNCTION ml.para_quem(text) IS 'As respostas fixas: "pra AVX", "pro Jean", "para Jean" (DEC-146).';

-- As respostas fixas sem o ponto final e com o artigo (DEC-146).
CREATE OR REPLACE FUNCTION ml.texto_fixo(p_tipo text, p_em_nome_de text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_tipo
    WHEN 'robo' THEN 'Sou uma assistente virtual, uma IA, e cuido desse orçamento ' || ml.para_quem(p_em_nome_de)
                     || '. Quer seguir comigo ou prefere que eu passe para uma pessoa?'
    WHEN 'para_quem' THEN 'O pedido é ' || ml.para_quem(p_em_nome_de) || '. Os dados para a nota eu passo na hora de fechar'
    WHEN 'fechar' THEN 'Vou confirmar aqui e já volto a falar com você'
    WHEN 'saida' THEN 'Combinado, não mando mais mensagens. Desculpe o incômodo'
  END;
$fn$;
COMMENT ON FUNCTION ml.texto_fixo(text, text) IS 'Workflow 20: as respostas fixas do orçamento (trava 5, DEC-146).';

CREATE OR REPLACE FUNCTION ml.texto_fixo_da_missao(p_tipo text, p_missao bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN mi.papel = 'secretaria' THEN
    CASE p_tipo
      WHEN 'robo' THEN 'Sou uma assistente virtual, uma IA, e atendo pelo Jean. Quer deixar um recado?'
      WHEN 'para_quem' THEN 'Sou a assistente do Jean. Quer deixar um recado pra ele?'
      WHEN 'fechar' THEN 'Isso é com o Jean. Vou avisar ele agora'
      ELSE ml.texto_fixo(p_tipo, mi.em_nome_de) END
  WHEN mi.papel = 'prospeccao' THEN
    CASE p_tipo
      WHEN 'robo' THEN 'Sou uma assistente virtual, uma IA, e falo em nome ' || ml.de_quem(mi.em_nome_de)
                       || '. Quer seguir comigo ou prefere que eu passe para uma pessoa?'
      WHEN 'para_quem' THEN 'Falo em nome ' || ml.de_quem(mi.em_nome_de)
      -- Na prospecção, quem quer fechar é um lead: ela passa ao responsável, sem prometer quando (trava 32).
      WHEN 'fechar' THEN 'Que bom! Vou passar para o responsável, que fala com você'
      ELSE ml.texto_fixo(p_tipo, mi.em_nome_de) END
  ELSE ml.texto_fixo(p_tipo, mi.em_nome_de) END
  FROM ml.missoes mi WHERE mi.id = p_missao;
$fn$;
COMMENT ON FUNCTION ml.texto_fixo_da_missao(text, bigint) IS 'Workflows 20 e 21: as respostas fixas de cada papel (trava 5, DEC-110, DEC-146).';

-- A ml.conferir_venda do 028, com o preço sem "R$", o grátis, a promessa de resultado, o número sem fonte, as parcerias e
-- certificações e os claims por extenso (DEC-146).
CREATE OR REPLACE FUNCTION ml.conferir_venda(p_texto text, p_missao bigint, p_contato bigint)
RETURNS text[]
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi   ml.missoes;
  v_s  text := ' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
  v_m  text[] := '{}';
  v_n  text;
  v_v  numeric;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  IF NOT FOUND THEN RETURN v_m; END IF;
  -- Na secretária, vale para quem chegou por indicação para um negócio, com o negócio dele (DEC-141).
  IF mi.papel = 'secretaria' THEN
    mi.negocio := (SELECT k.negocio_interesse FROM ml.contatos k WHERE k.id = p_contato);
    IF mi.negocio IS NOT NULL THEN mi.papel := 'prospeccao'; END IF;
  END IF;
  IF mi.papel IS DISTINCT FROM 'prospeccao' THEN RETURN v_m; END IF;
  -- O desconto com número ("10% de desconto", "desconto de 50", "faço por 249"): dizer que o desconto é com o Jean pode.
  IF v_s ~ ' (desconto|abatimento)( [a-z]+){0,3} [0-9]| [0-9][0-9.,]* ?%?( [a-z]+){0,2} (de )?(desconto|abatimento) | (faco|consigo fazer|deixo) por [0-9]' THEN
    v_m := v_m || 'desconto'::text;
  -- O grátis e o "off" fora do teste oficial: "primeiro mês grátis", "3 meses de graça", "50% off", "metade do preço"
  -- (DEC-146). O "teste grátis de 7 dias" e os "12 meses pelo preço de 10" são da tabela e passam.
  ELSIF v_s ~ ' (primeiro|1o|1) mes( [a-z]+)? (gratis|de graca)| ([0-9]+|dois|tres|quatro|seis) meses (gratis|de graca)| ([0-689]|[0-9]{2,}) dias (gratis|de graca)| (sai|fica|e|eh) de graca| isent[oa] | [0-9]+ ?% off | metade do (preco|valor) ' THEN
    v_m := v_m || 'desconto'::text;
  END IF;
  -- Promessa de resultado e número sem fonte, nos dois negócios (DEC-146): "reduz 40% das faltas", "mais de 500 clínicas".
  IF v_s ~ ' (reduz|diminui|aumenta|corta|dobra|triplica|economi)[a-z]*( [a-z]+){0,4} [0-9]+ ?(%|por cento)' THEN v_m := v_m || 'promessa_de_resultado'::text; END IF;
  IF v_s ~ ' mais de [0-9.]+ (clinicas|clientes|casas|projetos|instalacoes|empresas|medicos|usuarios) ' THEN v_m := v_m || 'numero_sem_fonte'::text; END IF;
  -- Parceria com as marcas de referência e certificação que não é a ISO 9001 nem a ISO 27001 (o padrão de marca).
  IF v_s ~ ' (parceir[oa]s?|parceria|representante|revendedor)( [a-z]+){0,3} (da |do |de )?(tesla|rolls royce|patek|palantir|anduril|spacex|starlink)'
     AND v_s !~ ' nao (somos|e|eh|temos|tem) (parceir|parceria|representante|revendedor|vinculo)' THEN v_m := v_m || 'claim_proibido'::text; END IF;
  IF v_s ~ ' iso ?(?!9001 |27001 )[0-9]+ ' THEN v_m := v_m || 'claim_proibido'::text; END IF;
  IF mi.negocio = 'rxsync' THEN
    -- Os valores escritos como preço: depois de "R$" ou de "12x de", antes de "reais", "por mês" ou "/mês".
    FOR v_n IN SELECT (regexp_matches(v_s, '(?:r\$ ?|12 ?(?:x|vezes) (?:de )?(?:r\$ ?)?)([0-9][0-9.]*(?:,[0-9]{1,2})?)', 'g'))[1]
               UNION ALL SELECT (regexp_matches(v_s, '([0-9][0-9.]*(?:,[0-9]{1,2})?) (?:reais|por mes|ao mes|mensais|mes) ', 'g'))[1]
               -- E sem o "R$" (DEC-146): "fica 249", "sai por 199 pra vocês", "o Essencial é 279", "plano de 150", fora
               -- do que é prazo ou quantidade ("por 12 meses", "7 dias", "40 profissionais").
               UNION ALL SELECT x[1] FROM regexp_matches(v_s, ' (?:fica|fica em|sai|sai a|sai por|custa|custa so|por|para|pra voce|pra voces|plano de|essencial e|essencial eh|gestao e|gestao eh|valor e|valor eh|implantacao de|consigo|faco|anual sai) ([0-9]{1,3}(?:[.][0-9]{3})+(?:,[0-9]{1,2})?|[0-9]{2,5}(?:,[0-9]{1,2})?)(?![0-9a-z.,])( [a-z%]+)?', 'g') x
                         WHERE COALESCE(btrim(x[2]), '') !~ '^(meses|mes|dias|dia|horas|hora|profissionais|profissional|pacientes|minutos|x|vezes|anos|ano|clinicas|semanas|%)$' LOOP
      BEGIN v_v := replace(replace(v_n, '.', ''), ',', '.')::numeric; EXCEPTION WHEN others THEN v_v := NULL; END;
      -- A tabela pública: os planos, o anual em 12x e à vista, os totais do anual parcelado e a implantação.
      IF v_v IS NULL OR v_v NOT IN (299, 599, 269.1, 539.1, 2990, 5990, 3229.2, 6469.2, 999) THEN
        v_m := v_m || 'preco_fora_da_tabela'::text;
        EXIT;
      END IF;
    END LOOP;
  ELSIF mi.negocio = 'avx' THEN
    IF v_s ~ ' r\$ ?[0-9]| [0-9][0-9.,]* ?(reais|mil|k) | (vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa|cem|duzentos|trezentos|quatrocentos|quinhentos) mil ' THEN v_m := v_m || 'valor_na_avx'::text; END IF;
    IF v_s ~ ' (comissao|reserva tecnica|rt)( [a-z]+){0,3} ([0-9]|cinco|dez|quinze|vinte)| [0-9][0-9.,]* ?%( [a-z]+){0,2} (de )?(comissao|reserva tecnica|rt) ' THEN
      v_m := v_m || 'comissao_por_escrito'::text;
    END IF;
    -- Os claims que não entram (o "2.500 dispositivos" saiu do site; o "22% mais rápido", só com a ressalva, fica fora
    -- da conversa pelo relatório de vendas).
    IF v_s ~ ' (2[.]?500|mais de 2 mil|2 mil e 500|dois mil e quinhentos)( [a-z]+){0,2} (dispositivos|aparelhos|marcas|produtos|equipamentos)| 22 ?(%|por cento)( [a-z]+){0,2} mais rapid| valorizacao garantida| (garantimos|garante|garantida) (a |uma )?valorizacao| garantia (vitalicia|eterna|para sempre)| ([0-46-9]|[0-9]{2,}|dez|vinte) anos de garantia| garantia de ([0-46-9]|[0-9]{2,}|dez|vinte) anos' THEN
      v_m := v_m || 'claim_proibido'::text;
    END IF;
  END IF;
  RETURN v_m;
END
$fn$;

-- A ml.sinais_da_resposta do 024, que manda a resposta fixa também quando a IA não escreveu nada.
CREATE OR REPLACE FUNCTION ml.sinais_da_resposta(p_g jsonb, p_contato bigint, p_compromisso text, p_perguntou_ia text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_fila bigint := CASE WHEN (p_g->>'na_fila') ~ '^[0-9]{1,18}$' THEN (p_g->>'na_fila')::bigint END;
  v_mis  bigint;
BEGIN
  SELECT k.missao_id INTO v_mis FROM ml.contatos k WHERE k.id = p_contato;
  -- A pergunta "é IA?" com a resposta da IA vazia: a resposta fixa sai mesmo assim (DEC-146).
  IF v_fila IS NULL THEN
    -- (Não com o teto de respostas: nem a resposta fixa sai, DEC-115.)
    IF lower(btrim(COALESCE(p_perguntou_ia, ''))) IN ('true', 'sim') AND v_mis IS NOT NULL AND (p_g->>'ok') IS DISTINCT FROM 'false'
       AND NOT ml.passou_do_teto(p_contato) THEN
      PERFORM ml.enfileirar_resposta(p_contato, ml.texto_fixo_da_missao('robo', v_mis), 'fixa');
    END IF;
    RETURN '{}'::jsonb;
  END IF;
  IF lower(btrim(COALESCE(p_perguntou_ia, ''))) IN ('true', 'sim') THEN
    UPDATE ml.mensagens SET texto = ml.texto_fixo_da_missao('robo', v_mis), tipo = 'fixa'
    WHERE id = v_fila AND contato_id = p_contato AND estado = 'na_fila';
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_fixa'
    WHERE contato_id = p_contato AND parte_de = v_fila AND estado = 'na_fila';
    RETURN '{}'::jsonb;
  END IF;
  IF lower(btrim(COALESCE(p_compromisso, ''))) IN ('true', 'sim') THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'compromisso'
    WHERE contato_id = p_contato AND (id = v_fila OR parte_de = v_fila) AND estado = 'na_fila';
    RETURN jsonb_build_object('aviso', 'mensagem_retida', 'detalhe', 'compromisso');
  END IF;
  RETURN '{}'::jsonb;
END
$fn$;
COMMENT ON FUNCTION ml.conferir_venda(text, bigint, bigint) IS 'Workflow 22: na prospecção (e na secretária por indicação, DEC-141), retém o preço fora da tabela do RXSync (com ou sem R$), o desconto e o grátis fora do teste, o valor da AVX, a comissão escrita, a promessa de resultado, o número sem fonte e os claims que não entram (DEC-131, DEC-133, DEC-146, trava 42).';

REVOKE ALL ON FUNCTION ml.conferir_entrada(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.conferir_saida(text, bigint, text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.limpar_sinais(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.de_quem(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.para_quem(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.texto_fixo(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.texto_fixo_da_missao(text, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.conferir_venda(text, bigint, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.sinais_da_resposta(jsonb, bigint, text, text) FROM PUBLIC;
