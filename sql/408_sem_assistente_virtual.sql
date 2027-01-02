-- 408_sem_assistente_virtual.sql — A expressão "assistente virtual" não sai mais em mensagem nenhuma da Maria (DEC-669; travas 5 e 152).
-- Quem usa: toda mensagem que entra na fila (a resposta, o recado, a abertura, o texto aprovado) e as frases fixas.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: o texto de uma regra da Revisora. Nada sai a contato e nada liga.
-- O que é: pedido do Jean, de 01/01/2027. A verdade não muda: a quem pergunta se é pessoa ou robô, ela diz que é uma IA. O que fala do produto vira "assistente".
-- Funções recriadas a partir da última versão: texto_fixo, texto_fixo_da_missao, fixa_sem_o_jean.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.sem_assistente_virtual(p_texto text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text := p_texto; av constant text := '(?:uma?\s+|a\s+|o\s+)?assistente\s+virtual\M';
BEGIN
  IF p_texto IS NULL OR p_texto !~* 'assistentes?\s+virtua' THEN RETURN p_texto; END IF;
  -- 1. O que ela diz de si vira "uma IA": a verdade a quem perguntou nunca se perde (trava 5).
  v := regexp_replace(v, '\m(?:uma?|a|o)\s+assistente\s+virtual\s*,\s*(?:uma\s+)?(?:IA|intelig[êe]ncia artificial)\M', 'uma IA', 'gi');
  v := regexp_replace(v, '\m(sou(?:[\s,]+(?:eu|sim|mesmo|apenas|s[óo]|somente|na verdade|de fato|realmente|a maria|maria))*)([\s,]+)' || av, '\1\2uma IA', 'gi');
  v := regexp_replace(v, '\m((?:aqui|quem (?:te |lhe )?(?:fala|responde|atende|escreve|est[áa] falando)(?: aqui| com voc[êe])?)\s+(?:[ée]|eh)(?:\s+(?:a\s+)?maria\s*,)?)\s+' || av, '\1 uma IA', 'gi');
  v := regexp_replace(v, '\m((?:fala|falando|conversa|conversando)\s+com)\s+' || av, '\1 uma IA', 'gi');
  v := regexp_replace(v, '\m(maria(?:,? d[ao] (?:rxsync|avx))?)\s*,\s*' || av || '(?!\s+que)', '\1, uma IA', 'gi');
  -- A resposta curta, no começo da frase: "Sim, uma assistente virtual", "Isso mesmo, assistente virtual da RXSync". Com o "que atende", diz as duas coisas.
  v := regexp_replace(v, '(^|[.!?\n]\s*)((?:(?:sim|isso|isso mesmo|exato|exatamente|na verdade|correto|claro|pois [ée]|n[ãa]o)[\s,.!]+)+(?:(?:[ée]|eh|sou)\s+)?)(?:uma?\s+|a\s+|o\s+)?assistente\s+virtual\M(\s+que\M)?', '\1\2uma assistente de IA\3', 'gi');
  v := regexp_replace(v, '\muma assistente de IA\M(?!\s+que\M)', 'uma IA', 'gi');
  -- 2. O resto é o produto: "assistente".
  v := regexp_replace(v, '\m(assistentes?)\s+virtua(?:l|is)\M', '\1', 'gi');
  -- 3. A rede: se ela se declarava e a troca apagou isso, tudo vira "uma IA".
  IF ml.declara_ser_ia(p_texto) AND NOT ml.declara_ser_ia(v) THEN
    v := regexp_replace(p_texto, '\m(?:uma?\s+|a\s+|o\s+)?assistentes?\s+virtua(?:l|is)\M', 'uma IA', 'gi');
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.sem_assistente_virtual(text) IS 'O texto sem a expressão "assistente virtual": sobre ela, "uma IA"; sobre o produto, "assistente" (DEC-669).';
REVOKE ALL ON FUNCTION ml.sem_assistente_virtual(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mensagem_sem_assistente_virtual()
RETURNS trigger LANGUAGE plpgsql SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  NEW.texto := ml.sem_assistente_virtual(NEW.texto);
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION ml.mensagem_sem_assistente_virtual() FROM PUBLIC;
DROP TRIGGER IF EXISTS mensagem_sem_assistente_virtual ON ml.mensagens;
CREATE TRIGGER mensagem_sem_assistente_virtual BEFORE INSERT ON ml.mensagens FOR EACH ROW
  WHEN (NEW.direcao = 'saida' AND NEW.estado <> 'enviada' AND NEW.texto ~* 'assistentes?\s+virtua')
  EXECUTE FUNCTION ml.mensagem_sem_assistente_virtual();

CREATE OR REPLACE FUNCTION ml.texto_fixo(p_tipo text, p_em_nome_de text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_tipo
    WHEN 'robo' THEN 'Sou uma IA e cuido desse orçamento ' || ml.para_quem(p_em_nome_de)
                     || '. Quer seguir comigo ou prefere que eu passe para uma pessoa?'
    WHEN 'para_quem' THEN 'O pedido é ' || ml.para_quem(p_em_nome_de) || '. Os dados para a nota eu passo na hora de fechar'
    WHEN 'fechar' THEN 'Vou confirmar aqui e já volto a falar com você'
    WHEN 'saida' THEN 'Combinado, não mando mais mensagens. Desculpe o incômodo'
  END;
$fn$;

CREATE OR REPLACE FUNCTION ml.texto_fixo_da_missao(p_tipo text, p_missao bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN mi.papel = 'secretaria' THEN
    CASE p_tipo
      WHEN 'robo' THEN 'Sou uma IA e atendo pelo Jean. Quer deixar um recado?'
      WHEN 'para_quem' THEN 'Sou a assistente do Jean. Quer deixar um recado pra ele?'
      WHEN 'fechar' THEN 'Isso é com o Jean. Vou avisar ele agora'
      ELSE ml.texto_fixo(p_tipo, mi.em_nome_de) END
  WHEN mi.papel = 'prospeccao' THEN
    CASE p_tipo
      WHEN 'robo' THEN 'Sou uma IA e falo em nome ' || ml.de_quem(mi.em_nome_de)
                       || '. Quer seguir comigo ou prefere que eu passe para uma pessoa?'
      WHEN 'para_quem' THEN 'Falo em nome ' || ml.de_quem(mi.em_nome_de)
      -- Na prospecção, quem quer fechar é um lead: ela passa ao responsável, sem prometer quando (trava 32).
      WHEN 'fechar' THEN 'Que bom! Vou passar para o responsável, que fala com você'
      ELSE ml.texto_fixo(p_tipo, mi.em_nome_de) END
  ELSE ml.texto_fixo(p_tipo, mi.em_nome_de) END
  FROM ml.missoes mi WHERE mi.id = p_missao;
$fn$;

CREATE OR REPLACE FUNCTION ml.fixa_sem_o_jean(p_texto text, p_marca text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_marca NOT IN ('rxsync', 'avx') OR p_marca IS NULL THEN p_texto
    ELSE CASE p_texto
      WHEN 'Sou uma IA e atendo pelo Jean. Quer deixar um recado?'
        THEN 'Sou uma IA e atendo pela equipe da ' || CASE p_marca WHEN 'avx' THEN 'AVX' ELSE 'RXSync' END
             || '. Quer deixar um recado?'
      WHEN 'Sou a assistente do Jean. Quer deixar um recado pra ele?'
        THEN 'Sou a assistente da equipe da ' || CASE p_marca WHEN 'avx' THEN 'AVX' ELSE 'RXSync' END
             || '. Quer deixar um recado pra equipe?'
      WHEN 'Isso é com o Jean. Vou avisar ele agora'
        THEN 'Isso é com a equipe. Vou avisar agora'
      ELSE p_texto END
  END;
$fn$;

-- A regra da Revisora diz "uma IA", como o manual dela.
UPDATE ml.revisora_regras SET texto = replace(texto, 'uma assistente virtual, uma IA', 'uma IA') WHERE texto LIKE '%uma assistente virtual, uma IA%';
