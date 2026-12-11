-- 184_sem_o_toada.sql — O Toada sai da lista fechada de nomes e da conferência de saída (DEC-403).
--
-- O que é: o Toada foi encerrado pelo Jean em 11/12/2026 (ADR 0020 do saas-standards). O nome dele sai da
--   ml.nomes_fechados (onde entrou pelo 018, DEC-119) e a ml.conferir_saida (a do 031) perde a exceção que só existia
--   por ele (o "toada" minúsculo, palavra comum). O resto da função fica igual ao do 031. Saem também a configuração
--   de negócio 'toada' (os roteiros e o tipo de CRM "venda_toada") e o "toada" do comentário da ml.roteiros.negocio.
-- Quem usa: o 22 (ml.conferir_saida); o 17 e as funções da prospecção (ml.roteiros, ml.tipos_crm).
-- Pode rodar de novo: sim (DELETE do que pode não existir, CREATE OR REPLACE e COMMENT).
-- Apaga dado: sim, só configuração do Jean, pela decisão dele de 11/12/2026, 18h12 (nada do Toada fica no sistema):
--   o nome 'Toada' da ml.nomes_fechados, os roteiros de negocio = 'toada' da ml.roteiros que nenhuma missão usa e o
--   tipo de negocio = 'toada' da ml.tipos_crm que nenhuma relação usa. Nenhum dado de pessoa: contato, conversa, lead,
--   missão, relação, opt-out (ml.sem_interesse) e esquecidos (ml.esquecidos) ficam como estão; o que ainda apontar
--   para o Toada aparece num NOTICE, para o Jean decidir.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 1. O nome sai da lista fechada.
DELETE FROM ml.nomes_fechados WHERE nome = 'Toada';

-- 1b. A configuração de negócio do Toada: os roteiros e o tipo de CRM, só os que nada usa (a missão aponta para o
--     roteiro e a relação para o tipo, sem ON DELETE; o que está em uso fica e aparece no NOTICE abaixo).
DELETE FROM ml.roteiros r
 WHERE r.negocio = 'toada'
   AND NOT EXISTS (SELECT 1 FROM ml.missoes m WHERE m.roteiro_id = r.id);
DELETE FROM ml.tipos_crm t
 WHERE t.negocio = 'toada'
   AND NOT EXISTS (SELECT 1 FROM ml.relacoes x WHERE x.tipo = t.chave);
COMMENT ON COLUMN ml.roteiros.negocio IS 'O negócio, em minúsculas (avx, rxsync ou outro).';

-- 1c. O que ficou e aponta para o Toada (dado de pessoa ou em uso): só a contagem, para o Jean decidir; nada se apaga.
DO $aviso$
DECLARE
  v_missoes bigint; v_roteiros bigint; v_tipos bigint; v_sem bigint;
BEGIN
  SELECT count(*) INTO v_missoes FROM ml.missoes WHERE negocio = 'toada';
  SELECT count(*) INTO v_roteiros FROM ml.roteiros WHERE negocio = 'toada';
  SELECT count(*) INTO v_tipos FROM ml.tipos_crm WHERE negocio = 'toada';
  SELECT count(*) INTO v_sem FROM ml.sem_interesse WHERE negocio = 'toada';
  IF v_missoes + v_roteiros + v_tipos + v_sem > 0 THEN
    RAISE NOTICE 'Toada: ficaram % missões, % roteiros em uso, % tipos de CRM em uso e % opt-outs (DEC-403)',
      v_missoes, v_roteiros, v_tipos, v_sem;
  END IF;
END
$aviso$;

-- 2. A conferência de saída sem a exceção do Toada (igual à do 031 no resto).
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
COMMENT ON FUNCTION ml.conferir_saida(text, bigint, text[]) IS 'Workflow 22: a conferência de saída (emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nomes e dados do Jean; travas 3 a 6, DEC-146, DEC-403).';
