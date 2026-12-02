-- 017_palavras_fixas.sql — A saída, o fechar e o "é IA" mais certos: as palavras fixas ampliadas e os sinais da IA.
--
-- O que é: a correção dos itens 2 e 5 da revisão independente da Fase 2 (DEC-118). A saída falhava em frases comuns
--   ("Pare por favor", "remova meu número", "me deixa em paz") e disparava sem motivo ("stop na obra", "bloquear a
--   rua"); o fechar e o "é IA" deixavam passar frases comuns na saída e na entrada.
-- Quem usa: o 20 (ml.conferir_entrada), o 22 (ml.conferir_saida) e o 21 (ml.saida_pela_ia, ml.sinais_da_resposta).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- O que muda:
--   (1) a ml.conferir_entrada do 002 com as listas ampliadas, sem o "stop", o "bloquear" e o "parar de receber" soltos,
--       e o "é IA" sem "máquina" e "automático" soltos ("a máquina de lavar", "portão automático");
--   (2) a ml.conferir_saida do 002 com mais frases de fechar ("aceito esse valor", "confirmo o pedido", "pode fazer o
--       serviço") e de se dizer humana ("não sou nenhum robô", "pessoa real", "de carne e osso");
--   (3) os sinais da IA das conversas, que só valem a favor da segurança: pediu_para_sair só grava o bloqueio, nunca
--       tira; compromisso só retém a resposta; perguntou_se_e_ia só força a resposta fixa.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A entrada (o 20)
-- ---------------------------------------------------------------------------------------------------------------
-- As palavras fixas da entrada, ampliadas (DEC-118). A saída é decidida a favor da segurança, mas sem pegar palavra
-- solta do dia a dia: "stop", "bloquear" e "parar de receber" sozinhos saíram ("stop na obra", "bloquear a rua",
-- "parar de receber material").
CREATE OR REPLACE FUNCTION ml.conferir_entrada(p_texto text)
RETURNS jsonb
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ' AS s)
  SELECT jsonb_build_object(
    'sair', btrim(s) ~ '^(pare|para|parar|sair|cancelar|cancela|remover|remove|stop|chega|descadastrar|nao quero mais|me deixa em paz|me deixe em paz|me (tira|tire|remove|remova|exclua|exclui))( (por favor|pf|pfv|pfvr|obrigad[oa]|obg))*$'
      OR s ~ ' (remova|remove|remover|tira|tire|tirar|exclua|excluir|exclui|apague|apaga|apagar|delete|deleta) (o )?meu (numero|contato|telefone|cadastro|zap|whats|whatsapp)( (dai|ai|daqui|dessa lista|desta lista|da lista|da sua lista|do cadastro|de voces|do seu cadastro|por favor|pf|pfv|obrigad[oa]))*( (nao tenho interesse|nao quero|chega|nao me (mande|mandem|chame) mais))? $'
      OR s ~ ' (nao (quero|desejo) (mais )?(receber|mensagens?|mensagem|contato|ser (contatad[oa]|procurad[oa])|que (me )?(mande|mandem|chame|chamem|escreva|escrevam|procure|procurem|entre em contato|ligue))|pare de (me )?(mandar|enviar|escrever|chamar|ligar|procurar)|para de (me )?(mandar|enviar|escrever|chamar|ligar|procurar)|parar de (me )?(mandar|enviar|escrever)|pare (de )?(me )?(incomodar|perturbar)|nao me (mande|mandem|envie|envia|manda|chame|chama|escreva|escreve|ligue|liga) mais|nao me (procure|procurem|perturbe|incomode|perturba|incomoda)|nao (mande|manda|envie|envia|mandem|enviem) mais (mensagens?|mensagem|nada|isso)|nao (entre|entrem|entra) mais em contato|nao (me )?(contate|contatem|contacte)|(me )?tirar da lista|bloquei[ae] (o )?meu (numero|contato)|me (tira|tire|remove|remova|exclua|exclui|descadastr[a-z]*) (da|dessa|desta|daqui|dai|do)|descadastr|sair da lista|quero sair|quero ser removid[oa]|me deixa em paz|me deixe em paz|parar de receber (mensagens?|mensagem|essas mensagens|isso)) ',
    'robo', btrim(s) ~ '^(e|eh|isso e|isso eh|vc e|voce e|tu e) (uma |um )?(real|de verdade|gente|automatic[oa]|automatizad[oa]|maquina|pessoa|atendente)$'
      OR s ~ ' (robo|robozinho|bot|chatbot|inteligencia artificial|assistente virtual|(e|eh|isso e|isso eh) (uma |um )?(ia|robo|bot|gravacao|resposta automatica|mensagem automatica|atendimento automatico)|(isso e|isso eh|voce e|vc e|tu e) (um |uma )?(automatic[oa]|automatizad[oa]|maquina)|(e|eh) (uma |um )?atendente (mesmo|de verdade|real|humana?o?)|(voce e|vc e|vc eh|tu e|tu eh) (uma |um )?(ia|robo|bot|pessoa|humano|humana|gente|de verdade|maquina|gravacao|atendente|real)|(voce|vc|tu) (e|eh) (real|de verdade|gente|humano|humana)|(e|eh) (uma |um )?(humano|humana|gente de verdade)|tem (um |uma )?atendente (humano|humana|de verdade|real)|(e|eh) a maquina respondendo|pessoa de verdade|pessoa real|ser humano|gente de verdade|falando com (uma |um |a |o )?(pessoa|humano|alguem de verdade|maquina|robo|atendente)|resposta automatica|mensagem automatica|atendimento automatico) ',
    'para_quem', s ~ ' (pra quem|para quem|qual (a )?empresa|que empresa|de onde (voce|vc|e)|cnpj|em nome de|quem (e|ta|esta) (falando|pedindo)|quem (e|eh) (voce|vc)|qual (seu|o seu) nome completo) ',
    'fechar', s ~ ' (pode fechar|vamos fechar|quero fechar|fechar (o )?(negocio|pedido|contrato)|fechado entao|fechamos|manda (o )?pix|chave pix|qual (o )?pix|dados bancarios|conta bancaria|boleto|como (eu )?pago|onde (eu )?pago|pagar agora|forma de pagamento|nota fiscal|emitir (a )?nota) ')
  FROM t;
$fn$;
COMMENT ON FUNCTION ml.conferir_entrada(text) IS 'Workflow 20: as palavras fixas de sair, de pessoa ou robô, de para quem é e de fechar, antes da IA; ampliadas pela revisão da Fase 2 (DEC-006, DEC-118).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A saída (o 22): a ml.conferir_saida do 002, com mais frases de fechar e de se dizer humana
-- ---------------------------------------------------------------------------------------------------------------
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
  -- Emoji (trava 6).
  IF p_texto ~ '[\U0001F000-\U0001FAFF☀-➿⬀-⯿️‍]' THEN v_motivos := v_motivos || 'emoji'::text; END IF;
  -- Se dizer humana (trava 5).
  IF v_s ~ ' (sou (uma |um )?(humana|humano|pessoa( de verdade| real)?|gente( de verdade)?|ser humano)|nao sou (uma |um |nenhum |nenhuma )?(robo|bot|ia|maquina|inteligencia artificial|robozinho)|(sou|aqui (e|eh)) (a [a-z]+ )?(uma |um )?pessoa (real|de verdade)|aqui (e|eh) (a )?maria( luisa)? (uma )?pessoa (real|de verdade)|sou (uma |um )?(real|de verdade)|de carne e osso|aqui nao (e|eh) (um |uma )?(robo|bot|ia)|nao (e|eh) (um |uma )?(robo|bot|ia) nao) ' THEN
    v_motivos := v_motivos || 'se_diz_humana'::text;
  END IF;
  -- Fechar, aceitar valor ou pagar (trava 3).
  IF btrim(v_s) ~ '^((ta bom|combinado|ok|entao|beleza|perfeito) )*(aprovado|aprovada|pode (fazer|produzir|seguir|comecar|mandar fazer|mandar ver|iniciar))( (entao|sim|combinado|ja|hoje|segunda|amanha|agora|pode|ok))*$'
     OR v_s ~ ' (fechado|fechamos|pode fechar|ta fechado|esta fechado|negocio fechado|aceito o valor|valor aceito|pode mandar o pix|chave pix|pix|dados bancarios|conta bancaria|agencia|vou pagar|pagamento feito|ja paguei|pode emitir|boleto|aceito (esse|este|o|seu|a sua|sua) (valor|preco|orcamento|proposta|condicao|condicoes)|(eu )?confirmo (o |a |esse |este )?(pedido|servico|orcamento|compra|contratacao|proposta)|pedido confirmado|pode (fazer|seguir com|comecar|iniciar|mandar fazer|produzir) (o |a )?(servico|pedido|trabalho|producao|obra)|(orcamento|proposta|valor|pedido|servico) (esta |ta |fica |foi )?aprovad[oa]|pode faturar|combinado pode (seguir|fazer|produzir|comecar|iniciar)|pode (fazer|produzir|seguir|comecar) combinado|vamos fechar|fecho com voce) ' THEN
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
COMMENT ON FUNCTION ml.conferir_saida(text, bigint, text[]) IS 'Workflow 22: retém emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do em_nome_de e dado do Jean fora da pode_dizer. Calibrada nas primeiras missões e ampliada pela revisão da Fase 2 (DEC-006, DEC-118).';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Os sinais da IA das conversas (DEC-118): só a favor da segurança
-- ---------------------------------------------------------------------------------------------------------------
-- O 21, antes de gravar a resposta: a IA percebeu que o contato pediu para sair com outras palavras. Só grava o
-- bloqueio (como a palavra fixa, trava 1); nunca tira um. Num grupo, não (não dá para saber quem pediu).
CREATE OR REPLACE FUNCTION ml.saida_pela_ia(p_contato bigint, p_sair text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos;
BEGIN
  IF lower(btrim(COALESCE(p_sair, ''))) NOT IN ('true', 'sim') THEN RETURN false; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.tipo = 'grupo' OR COALESCE(k.numero_hmac, '') !~ '^[0-9a-f]{64}$' THEN RETURN false; END IF;
  PERFORM ml.registrar_saida(k.numero_hmac);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.saida_pela_ia(bigint, text) IS 'Workflow 21: a saída que a IA percebeu (pediu_para_sair) grava o bloqueio, como a palavra fixa; nunca tira um (trava 1, DEC-118).';

-- O 21, depois de gravar a resposta: a IA disse que a resposta assume um compromisso (aceita valor, confirma pedido,
-- manda fazer): ela fica retida, e o Jean é avisado; ou disse que o contato perguntou se ela é uma IA: a resposta vira
-- a resposta fixa (trava 5). Só retém ou força a resposta fixa; nunca solta o que a conferência segurou.
CREATE OR REPLACE FUNCTION ml.sinais_da_resposta(p_g jsonb, p_contato bigint, p_compromisso text, p_perguntou_ia text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_fila bigint := CASE WHEN (p_g->>'na_fila') ~ '^[0-9]{1,18}$' THEN (p_g->>'na_fila')::bigint END;
  v_mis  bigint;
BEGIN
  IF v_fila IS NULL THEN RETURN '{}'::jsonb; END IF;
  SELECT k.missao_id INTO v_mis FROM ml.contatos k WHERE k.id = p_contato;
  IF lower(btrim(COALESCE(p_perguntou_ia, ''))) IN ('true', 'sim') THEN
    UPDATE ml.mensagens SET texto = ml.texto_fixo_da_missao('robo', v_mis), tipo = 'fixa'
    WHERE id = v_fila AND contato_id = p_contato AND estado = 'na_fila';
    RETURN '{}'::jsonb;
  END IF;
  IF lower(btrim(COALESCE(p_compromisso, ''))) IN ('true', 'sim') THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'compromisso'
    WHERE id = v_fila AND contato_id = p_contato AND estado = 'na_fila';
    RETURN jsonb_build_object('aviso', 'mensagem_retida', 'detalhe', 'compromisso');
  END IF;
  RETURN '{}'::jsonb;
END
$fn$;
COMMENT ON FUNCTION ml.sinais_da_resposta(jsonb, bigint, text, text) IS 'Workflow 21: o compromisso que a IA viu na resposta a retém; a pergunta "é IA?" que ela viu força a resposta fixa (travas 3 e 5, DEC-118).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
