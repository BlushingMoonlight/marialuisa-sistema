-- Teste: para fora, a equipe (sql/118, DEC-319, trava 101). Numa conversa da RXSync ou da AVX (a prospecção, quem
-- chegou à secretária por indicação para uma delas), a mensagem que cita o Jean fica retida (cita_o_jean), também na
-- fila e com o Jean no "pode dizer"; no orçamento e na secretária comum, não. O "pode dizer" e o roteiro das missões de
-- marca trocam o Jean pela equipe; o da prospecção de outro negócio fica como está. Dados inventados.
BEGIN;
DO $t$
DECLARE
  rx bigint; av bigint; ou bigint; orc bigint; s bigint; k bigint; ka bigint; ko bigint; e bigint; o bigint; r jsonb; ro bigint;
  h text := encode(sha256('semjean121-1'::bytea), 'hex'); h2 text := encode(sha256('semjean121-2'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  -- 1. O texto sem o Jean: a frase de apresentação vira a da equipe da marca, e o "com o Jean" vira a equipe.
  ASSERT ml.sem_o_jean('o Jean, que cuida pessoalmente da implantação', 'rxsync') = 'a equipe da RXSync, que cuida pessoalmente da implantação', 'a frase da RXSync';
  ASSERT ml.sem_o_jean('O Jean, que cuida pessoalmente de cada projeto', 'avx') = 'a equipe da AVX, que cuida pessoalmente de cada projeto', 'a frase da AVX';
  ASSERT ml.sem_o_jean('Reunião com o Jean por vídeo; desconto é com o Jean; passo pro Jean; aviso ao Jean', 'rxsync')
         = 'Reunião com a equipe por vídeo; desconto é com a equipe; passo pra equipe; aviso à equipe', 'as trocas: ' || ml.sem_o_jean('Reunião com o Jean por vídeo; desconto é com o Jean; passo pro Jean; aviso ao Jean', 'rxsync');
  ASSERT ml.sem_o_jean('a agenda do Jean', 'avx') = 'a agenda do Jean', 'trocou o que é interno';
  ASSERT ml.cita_o_jean('Isso eu vejo com o JEAN') AND ml.cita_o_jean('o Jéan te chama') AND NOT ml.cita_o_jean('a Jeanete da recepção'), 'cita_o_jean';

  -- 2. As missões: a prospecção da RXSync e da AVX, a de outro negócio e o orçamento.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false, ARRAY['o Jean, que cuida pessoalmente da implantação', 'Reunião com o Jean por vídeo'])
  RETURNING id INTO rx;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'a AVX', false) RETURNING id INTO av;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('prospeccao', 'exemplo', 'em_andamento', 'teste', 'teste', 'a Empresa Exemplo', false, ARRAY['o Jean, que cuida pessoalmente da implantação'])
  RETURNING id INTO ou;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'Jean', false) RETURNING id INTO orc;
  -- O "pode dizer" da marca troca o Jean pela equipe (o gatilho), na criação e numa mudança; o de outro negócio fica.
  ASSERT (SELECT pode_dizer = ARRAY['a equipe da RXSync, que cuida pessoalmente da implantação', 'Reunião com a equipe por vídeo'] FROM ml.missoes WHERE id = rx),
    'o pode dizer da RXSync: ' || (SELECT array_to_string(pode_dizer, ' | ') FROM ml.missoes WHERE id = rx);
  UPDATE ml.missoes SET pode_dizer = array_append(pode_dizer, 'o Jean, que cuida pessoalmente de cada projeto') WHERE id = av;
  ASSERT (SELECT pode_dizer = ARRAY['a equipe da AVX, que cuida pessoalmente de cada projeto'] FROM ml.missoes WHERE id = av), 'o pode dizer da AVX';
  ASSERT (SELECT pode_dizer = ARRAY['o Jean, que cuida pessoalmente da implantação'] FROM ml.missoes WHERE id = ou), 'mudou o pode dizer de outro negócio';
  -- O roteiro da marca também; o de outro negócio fica.
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, objecoes, quando_chamar)
  VALUES ('rxsync', 'clínicas de teste', 1, 'Oi, tudo bem?', 'Desconto é com o Jean.', 'Quando quiser conversar com o Jean.') RETURNING id INTO ro;
  ASSERT (SELECT objecoes = 'Desconto é com a equipe.' AND quando_chamar = 'Quando quiser conversar com a equipe.' FROM ml.roteiros WHERE id = ro), 'o roteiro da RXSync';
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, objecoes) VALUES ('exemplo', 'teste', 1, 'Oi', 'Desconto é com o Jean.') RETURNING id INTO ro;
  ASSERT (SELECT objecoes = 'Desconto é com o Jean.' FROM ml.roteiros WHERE id = ro), 'mudou o roteiro de outro negócio';

  -- 3. A conferência (trava 101): na marca, o Jean retém, também com o Jean no "pode dizer"; a equipe passa; no
  -- orçamento e na prospecção de outro negócio, não.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (rx, 'empresa', 'Clínica Inventada', '5548988' || '776655', encode(sha256('semjean121-rx'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (av, 'empresa', 'Escritório Inventado', '5548988' || '776656', encode(sha256('semjean121-av'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true) RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (orc, 'empresa', 'Loja Inventada', '5548988' || '776657', encode(sha256('semjean121-orc'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true) RETURNING id INTO ko;
  ASSERT 'cita_o_jean' = ANY (ml.conferir_venda('Isso eu vejo com o Jean e te falo', rx, k)), 'a RXSync deixou passar o Jean';
  ASSERT 'cita_o_jean' = ANY (ml.conferir_venda('Que dia fica bom pra conversar com o Jean?', av, ka)), 'a AVX deixou passar o Jean';
  UPDATE ml.missoes SET pode_dizer = '{}' WHERE id = rx;
  ASSERT 'cita_o_jean' = ANY (ml.conferir_venda('o Jean te chama', rx, k)), 'sem o pode dizer, passou';
  ASSERT ml.conferir_venda('Isso eu vejo com a equipe e te falo', rx, k) = '{}', 'a equipe ficou retida';
  ASSERT ml.conferir_venda('Isso eu vejo com o Jean e te falo', ou, NULL) = '{}', 'a prospecção de outro negócio reteve o Jean';
  -- O lead que se chama Jean: a mensagem com o primeiro nome dele não fica retida.
  UPDATE ml.contatos SET nome = 'Jean Inventado' WHERE id = k;
  ASSERT ml.conferir_venda('Oi Jean, tudo bem?', rx, k) = '{}', 'o nome do próprio lead ficou retido';
  UPDATE ml.contatos SET nome = 'Clínica Inventada' WHERE id = k;
  ASSERT ml.conferir_venda('Isso eu vejo com o Jean e te falo', orc, ko) = '{}', 'o orçamento reteve o Jean';
  -- A Revisora recebe o motivo para reescrever.
  r := ml.revisar_codigo('Isso eu vejo com o Jean e te falo', k);
  ASSERT r->'duras' ? 'cita_o_jean', 'a Revisora sem o motivo: ' || r::text;

  -- 4. A secretária: a comum fala em nome do Jean; quem chegou por indicação para a AVX, não.
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  s := (r->>'missao_id')::bigint;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('secretaria', 'manual da secretária', repeat('a', 40)), ('vendas', 'manual de vendas', repeat('a', 40)),
    ('negocio_avx', 'manual da AVX', repeat('a', 40)) ON CONFLICT (papel) DO UPDATE SET texto = EXCLUDED.texto;
  r := ml.receber_e_atender(h, h, false, 'Oi, queria falar com o Jean', 'texto', '{}', '11 98765-' || '1211', 'Pessoa');
  e := (r->>'mensagem_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = h);
  ASSERT ml.conferir_venda('Vou passar para o Jean', s, k) = '{}', 'a secretária comum reteve o Jean';
  r := ml.receber_e_atender(h2, h2, false, 'Oi, um amigo me indicou, quero automatizar a casa', 'texto', '{}', '11 98765-' || '1212', 'Pessoa');
  k := (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = h2);
  PERFORM ml.marcar_indicacao(k, 'um amigo', 'AVX');
  ASSERT 'cita_o_jean' = ANY (ml.conferir_venda('O Jean te chama pra conversar', s, k)), 'a indicação para a AVX deixou passar o Jean';
  -- Na fila também.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h2, 'saida', 'Que bom, o Jean te chama essa semana', 'texto', 'na_fila') RETURNING id INTO o;
  PERFORM ml.fila_para_enviar(5, '{}');
  ASSERT (SELECT estado = 'retida' AND motivo = 'cita_o_jean' FROM ml.mensagens WHERE id = o),
    'a fila não reteve o Jean: ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.mensagens WHERE id = o);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h2, 'saida', 'Que bom, a equipe te chama essa semana', 'texto', 'na_fila') RETURNING id INTO o;
  PERFORM ml.fila_para_enviar(5, '{}');
  ASSERT (SELECT estado <> 'retida' FROM ml.mensagens WHERE id = o), 'a fila reteve a equipe: ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.mensagens WHERE id = o);
END
$t$;
ROLLBACK;
