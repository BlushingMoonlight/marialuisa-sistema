-- 018_nomes_emojis_e_sinais.sql — A conferência de saída mais certa: o Toada na lista fechada, mais emojis e mais sinais.
--
-- O que é: a correção dos itens 8, 9 e 10 da revisão independente da Fase 2 (DEC-119).
-- Quem usa: o 22 (ml.conferir_saida, ml.limpar_sinais, pela ml.fila_para_enviar) e todos os que gravam texto dela.
-- Pode rodar de novo: sim. INSERT ... ON CONFLICT DO NOTHING e CREATE OR REPLACE.
-- O que muda:
--   (1) o Toada entra na lista fechada de nomes (ml.nomes_fechados), ao lado do Jean, da AVX e do RXSync: sai retido se
--       não for o em_nome_de nem estiver na pode_dizer da missão;
--   (2) a ml.conferir_saida do 017 retém também os emojis do bloco técnico e de símbolos (⌚ ⏰ ™ © ® ‼);
--   (3) a ml.limpar_sinais do 010 troca também a barra horizontal (―), o traço de número (‒), o dois-pontos de largura
--       cheia (：) e as aspas angulares simples (‹ ›), e tira o espaço antes da pontuação.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.nomes_fechados (nome) VALUES ('Toada') ON CONFLICT (nome) DO NOTHING;

-- A ml.conferir_saida do 017, com mais emojis.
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
  IF p_texto ~ '[\U0001F000-\U0001FAFF\u2600-\u27BF\u2B00-\u2BFF\uFE0F\u200D\u20E3\u00A9\u00AE\u203C\u2049\u2122\u2139\u2194-\u2199\u21A9\u21AA\u231A\u231B\u2328\u23CF\u23E9-\u23F3\u23F8-\u23FA\u24C2\u25AA\u25AB\u25B6\u25C0\u25FB-\u25FE\u2934\u2935\u3030\u303D\u3297\u3299]' THEN
    v_motivos := v_motivos || 'emoji'::text;
  END IF;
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
COMMENT ON FUNCTION ml.conferir_saida(text, bigint, text[]) IS 'Workflow 22: retém emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do em_nome_de e dado do Jean fora da pode_dizer. Calibrada nas primeiras missões e ampliada pela revisão da Fase 2 (DEC-006, DEC-118, DEC-119).';


-- A ml.limpar_sinais do 010, com mais sinais.
CREATE OR REPLACE FUNCTION ml.limpar_sinais(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_texto IS NULL THEN NULL ELSE
    regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
      translate(p_texto, '：﹕', '::'),
      '([0-9])[ \t]*[\u2012\u2013\u2014\u2015][ \t]*([0-9])', '\1-\2', 'g'),
      '[ \t]*[\u2012\u2013\u2014\u2015][ \t]*', ', ', 'g'),
      '[\u00ab\u00bb\u2039\u203a]', '"', 'g'),
      '[ \t]*(\u2026|\.{3,})', '.', 'g'),
      '[ \t]*(?<![0-9]):(?!//)[ \t]*|[ \t]*:(?![0-9]|//)[ \t]*', ', ', 'g'),
      ',[ \t]*([,.!?])', '\1', 'g'),
      '[ \t]+([,.!?])', '\1', 'g'),
      '^[ \t,]+', '', 'g'),
      '[ \t,]+$', '', 'g'),
      '[ \t,]+\n', E'\n', 'g'),
      '[ \t]{2,}', ' ', 'g')
  END;
$fn$;
COMMENT ON FUNCTION ml.limpar_sinais(text) IS 'Tira dois-pontos (também o de largura cheia, menos na hora e no endereço), os traços (travessão, meia-risca, barra horizontal e traço de número), as aspas angulares (duplas e simples) e as reticências do texto que ela manda (DEC-098, DEC-119).';


REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
