-- Teste: o sql/175 encerra a missão 6 de teste (DEC-390) sem mensagem a ninguém: a fila e a retida dela são
-- descartadas, os contatos ficam inativos e nada vai para o agradecimento; outra missão não muda. Dados inventados.
BEGIN;
-- O contador adiante da 6: num banco recém-montado, a "outra missão" nasceria com um número menor, e o max(id) seria a própria 6.
SELECT setval(pg_get_serial_sequence('ml.missoes', 'id'), GREATEST((SELECT COALESCE(max(id), 1) FROM ml.missoes), 6));
INSERT INTO ml.missoes (id, papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes) OVERRIDING SYSTEM VALUE
VALUES (6, 'prospeccao', 'rxsync', 'pausada', 'Prospectar profissionais de saúde que atendem sozinhos em Blumenau para o teste.',
        'teste', 'a RXSync', false);
INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospectar profissionais de saúde que atendem sozinhos em Blumenau, outra', 'teste', 'a RXSync', false);
INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
VALUES (6, 'empresa', 'Consultório Inventado 175', '5547900175001', encode(sha256('m175a'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true),
       ((SELECT max(id) FROM ml.missoes), 'empresa', 'Consultório Inventado 175b', '5547900175002', encode(sha256('m175b'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true);
INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
SELECT k.id, k.numero_hmac, 'saida', e || ' inventada.', e FROM ml.contatos k, unnest(ARRAY['na_fila', 'retida']) e
WHERE k.nome LIKE 'Consultório Inventado 175%';
\i sql/175_encerrar_missao_6.sql
DO $t$
BEGIN
  ASSERT (SELECT estado = 'encerrada' AND encerrada_em IS NOT NULL FROM ml.missoes WHERE id = 6), 'a missão 6 não encerrou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                     WHERE k.missao_id = 6 AND m.direcao = 'saida' AND m.estado <> 'descartada'), 'ficou mensagem da missão 6 para sair';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = 6 AND ativo), 'ficou contato ativo na missão 6';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.lotes WHERE missao_id = 6 AND tipo = 'agradecimento'), 'saiu agradecimento';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = (SELECT max(id) FROM ml.missoes)) = 'em_andamento', 'a outra missão mudou';
  ASSERT (SELECT count(*) FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
          WHERE k.nome = 'Consultório Inventado 175b' AND m.estado IN ('na_fila', 'retida')) = 2, 'a fila da outra missão mudou';
END
$t$;
-- De novo: nada muda.
\i sql/175_encerrar_missao_6.sql
ROLLBACK;
