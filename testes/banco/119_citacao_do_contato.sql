-- Teste: a leitura pelo WhatsApp do Jean acha o contato pelo nome ou pelo final que ele disse (sql/116, DEC-317, trava
-- 99). O número interno que a IA mandou só vale se for de quem o Jean nomeou; com duas pessoas, as opções; esquecido,
-- ninguém; a mesma pessoa em duas missões, a conversa mais recente. Dados inventados.
BEGIN;
DO $t$
DECLARE
  m bigint; m2 bigint; ka bigint; kb bigint; kc bigint; kd bigint; kd2 bigint; ke bigint; r jsonb;
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', NULL, 'em_andamento', 'teste', 'teste', 'o Jean', false) RETURNING id INTO m2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'pessoa', 'Fulania Inventada', '5548988' || '771191', encode(sha256('cit119-a'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'pessoa', 'Beltrana Exemplo', '5548988' || '772292', encode(sha256('cit119-b'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO kb;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'pessoa', 'Fulania Outra', '5548988' || '773393', encode(sha256('cit119-c'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO kc;
  -- A mesma pessoa em duas missões (o mesmo número): a conversa mais recente vale.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m2, 'empresa', 'Grafica Inventada', '5548988' || '774494', encode(sha256('cit119-d'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', false)
  RETURNING id INTO kd;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'empresa', 'Grafica Inventada', '5548988' || '774494', encode(sha256('cit119-d'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO kd2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT kd, numero_hmac, 'entrada', 'mensagem inventada nova', 'texto', 'recebida', now() FROM ml.contatos WHERE id = kd;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT kd2, numero_hmac, 'entrada', 'mensagem inventada velha', 'texto', 'recebida', now() - interval '3 days' FROM ml.contatos WHERE id = kd2;
  -- Esquecida: nunca volta.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, esquecido_em)
  VALUES (m, 'pessoa', 'Sicrana Esquecida', NULL, encode(sha256('cit119-e'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', false, now())
  RETURNING id INTO ke;

  -- 1. O caso de produção: o Jean pergunta da Beltrana e a IA manda o número interno de outra; vale a Beltrana.
  r := ml.contato_da_leitura(ka, 'a Beltrana');
  ASSERT (r->>'ok')::boolean AND (r->>'contato_id')::bigint = kb, 'o nome não venceu o número errado: ' || r::text;
  ASSERT r->>'nome' = 'Beltrana Exemplo' AND r->>'final' = '2292', 'o nome e o final: ' || r::text;
  -- Em minúscula, também; e, no banco em UTF-8 (o de verdade e o da Action), com acento ou sem.
  r := ml.contato_da_leitura(NULL, 'beltrana');
  ASSERT (r->>'contato_id')::bigint = kb, 'o nome em minúscula: ' || r::text;
  IF current_setting('server_encoding') = 'UTF8' THEN
    r := ml.contato_da_leitura(NULL, 'beltrâna');
    ASSERT (r->>'contato_id')::bigint = kb, 'o nome com acento: ' || r::text;
    r := ml.contato_da_leitura(NULL, 'gráfica');
    ASSERT (r->>'contato_id')::bigint = kd, 'a gráfica com acento: ' || r::text;
  END IF;
  -- 2. O número interno certo fica.
  r := ml.contato_da_leitura(kb, 'Beltrana');
  ASSERT (r->>'contato_id')::bigint = kb, 'o número certo não ficou: ' || r::text;
  -- 3. Duas pessoas com o mesmo nome: as opções, sem escolher.
  r := ml.contato_da_leitura(NULL, 'Fulania');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'varios' AND jsonb_array_length(r->'opcoes') = 2, 'as opções: ' || r::text;
  ASSERT r->'opcoes' @> jsonb_build_array(jsonb_build_object('nome', 'Fulania Inventada', 'final', '1191')), 'a opção: ' || r::text;
  -- Com a IA mandando uma delas, vale essa (é de quem o Jean nomeou).
  r := ml.contato_da_leitura(kc, 'Fulania');
  ASSERT (r->>'contato_id')::bigint = kc, 'a escolhida das duas: ' || r::text;
  -- O nome e o final juntos desempatam.
  r := ml.contato_da_leitura(kb, 'Fulania final 1191');
  ASSERT (r->>'contato_id')::bigint = ka, 'o nome e o final: ' || r::text;
  -- Só o final.
  r := ml.contato_da_leitura(NULL, '3393');
  ASSERT (r->>'contato_id')::bigint = kc, 'só o final: ' || r::text;
  -- 4. A palavra precisa começar uma palavra do nome: "ania" não acha a Fulania.
  r := ml.contato_da_leitura(ka, 'ania');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'nenhum', 'achou pelo meio da palavra: ' || r::text;
  -- 5. A mesma pessoa em duas missões: a conversa mais recente, mesmo com outra missão ativa.
  r := ml.contato_da_leitura(NULL, 'grafica inventada');
  ASSERT (r->>'ok')::boolean AND (r->>'contato_id')::bigint = kd, 'a conversa mais recente: ' || r::text;
  -- 6. A esquecida não volta, nem pelo nome nem pelo número interno.
  r := ml.contato_da_leitura(ke, 'Sicrana');
  ASSERT NOT (r->>'ok')::boolean, 'a esquecida voltou pelo nome: ' || r::text;
  r := ml.contato_da_leitura(ke, NULL);
  ASSERT NOT (r->>'ok')::boolean, 'a esquecida voltou pelo número interno: ' || r::text;
  -- 7. Sem nome: o número interno, se existe.
  r := ml.contato_da_leitura(kb, '');
  ASSERT (r->>'contato_id')::bigint = kb, 'sem nome, o número: ' || r::text;
  r := ml.contato_da_leitura(999999999, NULL);
  ASSERT NOT (r->>'ok')::boolean, 'um número que não existe: ' || r::text;
  -- 8. Ninguém com o nome: "nenhum", mesmo com um número interno válido.
  r := ml.contato_da_leitura(kb, 'Zuleica');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'nenhum', 'o nome que não existe: ' || r::text;
  -- 9. O pronome não é nome: "e ela?" com a Beltrana não vira a conversa da Elaine.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'pessoa', 'Elaine Inventada', '5548988' || '776696', encode(sha256('cit119-f'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true);
  r := ml.contato_da_leitura(kb, 'ela');
  ASSERT (r->>'contato_id')::bigint = kb, 'o pronome achou outra pessoa: ' || r::text;
  r := ml.contato_da_leitura(kb, 'essa pessoa');
  ASSERT (r->>'contato_id')::bigint = kb, 'as palavras sem nome acharam outra pessoa: ' || r::text;
END
$t$;
ROLLBACK;
