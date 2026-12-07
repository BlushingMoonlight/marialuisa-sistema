-- 116: a leitura pelo WhatsApp do Jean acha o contato pelo nome ou pelo final que ele disse (DEC-317, trava 99).
-- O que é: o 17 lia a conversa só pelo número interno que a IA tirava do estado, e o estado ia cortado: com o contato
-- fora do pedaço que a IA viu, ela escolheu outro número, e a leitura citou a frase de outra pessoa como se fosse de
-- quem o Jean perguntou. Agora o 17 manda também o nome (ou o final do número) como o Jean escreveu, e esta função
-- acha o contato no banco; quando o número interno e o nome não batem, vale o nome; com mais de uma pessoa, devolve as
-- opções; sem ninguém, diz que não achou. Só lê.
-- Quem usa: o 17, no nó "Ler a conversa e o estado".
-- Pode rodar de novo: sim (CREATE OR REPLACE).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.contato_da_leitura(p_contato_id bigint, p_pessoa text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_final text := substring(COALESCE(p_pessoa, '') FROM '(?:^|[^0-9])([0-9]{4})(?:[^0-9]|$)');
  v_palavras text[];
  v_hmacs integer;
  v_id bigint;
  v_achados jsonb;
BEGIN
  -- As palavras do nome, sem acento, sem os números e sem as palavras de ligação ("a Nayana", "o da gráfica").
  v_palavras := ARRAY(SELECT w FROM regexp_split_to_table(ml.simplificar(regexp_replace(COALESCE(p_pessoa, ''), '[0-9]', ' ', 'g')), '[^a-z]+') w
                      WHERE length(w) >= 2 AND w NOT IN ('da', 'do', 'de', 'das', 'dos', 'as', 'os', 'um', 'uma', 'final', 'numero', 'contato',
                        -- Os pronomes e as palavras de quem não tem nome ("e ela?", "essa pessoa") não são nome: "ela" não
                        -- acha a "Elaine" (DEC-317).
                        'ele', 'ela', 'eles', 'elas', 'dele', 'dela', 'deles', 'delas', 'esse', 'essa', 'este', 'esta',
                        'aquele', 'aquela', 'isso', 'pessoa', 'moca', 'moco', 'senhor', 'senhora', 'sr', 'sra', 'cliente',
                        'lead', 'que', 'com', 'sobre', 'mesmo', 'mesma'));
  IF cardinality(v_palavras) = 0 AND v_final IS NULL THEN
    -- Sem nome nem final: vale o número interno, se o contato existe e não foi esquecido.
    SELECT k.id INTO v_id FROM ml.contatos k
    WHERE k.id = p_contato_id AND k.esquecido_em IS NULL AND k.apagado_em IS NULL;
    IF v_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nenhum', 'opcoes', '[]'::jsonb); END IF;
  ELSE
    -- Os contatos com o nome (cada palavra começa uma palavra do nome) e o final, com a hora da última mensagem.
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id', a.id, 'nome', a.nome, 'final', a.final, 'hmac', a.numero_hmac, 'ultima', a.ultima)
                              ORDER BY a.ultima DESC NULLS LAST, a.id DESC), '[]'::jsonb)
    INTO v_achados
    FROM (SELECT k.id, k.nome, right(k.numero, 4) AS final, k.numero_hmac,
                 (SELECT max(m.criada_em) FROM ml.mensagens m WHERE m.contato_id = k.id) AS ultima
          FROM ml.contatos k
          WHERE k.esquecido_em IS NULL AND k.apagado_em IS NULL
            AND (v_final IS NULL OR right(k.numero, 4) = v_final)
            AND NOT EXISTS (SELECT 1 FROM unnest(v_palavras) w WHERE ml.simplificar(k.nome) !~ ('(^|[^a-z])' || w))) a;
    SELECT count(DISTINCT e->>'hmac') INTO v_hmacs FROM jsonb_array_elements(v_achados) e;
    IF v_hmacs = 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nenhum', 'opcoes', '[]'::jsonb); END IF;
    -- O número interno que a IA mandou só vale se for de quem o Jean nomeou (DEC-317).
    SELECT (e->>'id')::bigint INTO v_id FROM jsonb_array_elements(v_achados) e WHERE (e->>'id')::bigint = p_contato_id;
    IF v_id IS NULL THEN
      IF v_hmacs > 1 THEN
        -- Uma opção por pessoa (o mesmo número em mais de uma missão é a mesma pessoa), a mais recente primeiro, até 5.
        RETURN jsonb_build_object('ok', false, 'motivo', 'varios', 'opcoes',
          (SELECT jsonb_agg(jsonb_build_object('nome', o.nome, 'final', o.final) ORDER BY o.pos)
           FROM (SELECT * FROM (SELECT DISTINCT ON (e->>'hmac') e->>'nome' AS nome, e->>'final' AS final, i AS pos
                                FROM jsonb_array_elements(v_achados) WITH ORDINALITY AS t(e, i)
                                ORDER BY e->>'hmac', i) d
                 ORDER BY d.pos LIMIT 5) o));
      END IF;
      -- A mesma pessoa em mais de uma missão: a conversa mais recente (a primeira da lista).
      v_id := (v_achados->0->>'id')::bigint;
    END IF;
  END IF;
  RETURN (SELECT jsonb_build_object('ok', true, 'contato_id', k.id, 'missao_id', k.missao_id, 'nome', k.nome, 'final', right(k.numero, 4))
          FROM ml.contatos k WHERE k.id = v_id);
END
$fn$;
COMMENT ON FUNCTION ml.contato_da_leitura(bigint, text) IS 'O 17: acha o contato da leitura pelo nome ou pelo final que o Jean disse; o número interno da IA só vale se for dessa pessoa; com várias, as opções; sem ninguém, "nenhum" (DEC-317, trava 99).';
REVOKE ALL ON FUNCTION ml.contato_da_leitura(bigint, text) FROM PUBLIC;
