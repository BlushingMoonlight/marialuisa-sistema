-- Teste: o nome e a data conferidos na saída (sql/098; DEC-290; trava 80). Os pedaços de um texto (a hora de relógio e
-- não a duração, a data, o dia, o dia da semana que marca um dia e não "a segunda vez", o nome chamado e não "Oi, tudo
-- bem"); desligado, nada muda; ligado, o nome do banco, o que a pessoa escreveu, o do Jean e o da marca passam, e o
-- inventado fica; a hora, a data e o dia da pessoa, da reserva, do arquivo e do que já saiu passam, e os inventados
-- ficam; a chamada de 2 argumentos continua valendo. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint;
  arq text := E'# Conhecimento da Maria: RXSync\n\n## A marca\n- link oficial: https://rxsync.exemplo.com.br/contratar\n'
    || E'- atendimento: de segunda a sexta, das 8h às 18h\n\n## As respostas\n### Quanto custa\n- id: R-001\n- resposta: {{preco:essencial.mensal}} por mês\n';
BEGIN
  -- 1. Os pedaços de um texto.
  r := to_jsonb(ml.horas_do_texto('pode ser às 10h? ou às 14h30, ou 9:15'));
  ASSERT r @> '["10:00", "14:30", "9:15"]' AND jsonb_array_length(r) = 3, 'as horas: ' || r::text;
  ASSERT ml.horas_do_texto('das 9 às 18, ou às 10 e meia, ou às 3 da tarde') @> ARRAY['9:00', '18:00', '10:30', '15:00'], 'o número que fecha, a meia e a tarde: ' || ml.horas_do_texto('das 9 às 18, ou às 10 e meia, ou às 3 da tarde')::text;
  ASSERT cardinality(ml.horas_do_texto('até 3 profissionais, em até 12x, para as 2 clínicas, das 3 opções, respondo em até 2h, até 2 números')) = 0,
    'a quantidade e a duração: ' || ml.horas_do_texto('até 3 profissionais, em até 12x, para as 2 clínicas, das 3 opções, respondo em até 2h, até 2 números')::text;
  ASSERT cardinality(ml.horas_do_texto('quinta 10h')) = 0 AND ml.horas_do_texto('quinta 10h', true) = ARRAY['10:00'], 'a hora solta só na fonte';
  ASSERT cardinality(ml.datas_do_texto('meia hora, 1/2 hora, 2/3 do valor, suporte 24/7')) = 0, 'a fração e o 24/7';
  ASSERT cardinality(ml.horas_do_texto('a conversa leva 1h e te respondo em 2 horas')) = 0, 'a duração não é hora';
  ASSERT cardinality(ml.horas_do_texto('atendimento 24h, às 25h')) = 0, 'a hora que não existe';
  ASSERT ml.datas_do_texto('quinta, 4/12, ou 05/12/2026, ou 6 de dezembro') @> ARRAY['4/12', '5/12', '6/12'], 'as datas';
  ASSERT cardinality(ml.datas_do_texto('não: 40/13 nem 0/5')) = 0, 'a data que não existe';
  ASSERT ml.dias_do_texto('fica pro dia 9') = ARRAY['9'], 'o dia';
  ASSERT ml.semana_do_texto('pode ser na quinta ou nesta sexta-feira?') @> ARRAY['quinta', 'sexta'], 'a semana';
  ASSERT cardinality(ml.semana_do_texto('na segunda vez que falei, a segunda etapa')) = 0, 'a segunda que não é dia';
  ASSERT ml.nomes_chamados('Oi, Ana! Tudo bem?') = ARRAY['ana'], 'o nome depois do oi';
  ASSERT ml.nomes_chamados('Bom dia Márcia, como vai?') = ARRAY['marcia'], 'o nome sem vírgula e sem acento';
  ASSERT ml.nomes_chamados('Bruno, tudo bem?') = ARRAY['bruno'], 'o nome no começo';
  ASSERT cardinality(ml.nomes_chamados('Oi, tudo bem? Obrigada pela resposta. Claro, tudo certo.')) = 0, 'nenhum nome';
  ASSERT cardinality(ml.nomes_chamados('Oi! Que bom que respondeu')) = 0, 'a frase nova depois do oi';
  ASSERT cardinality(ml.nomes_chamados('Entendi, obrigada por avisar! Ok, obrigada! Opa, tudo bem? Ei, bom dia. Oi, Boa tarde! Tudo bem?')) = 0,
    'as palavras comuns: ' || ml.nomes_chamados('Entendi, obrigada por avisar! Ok, obrigada! Opa, tudo bem? Ei, bom dia. Oi, Boa tarde! Tudo bem?')::text;
  ASSERT cardinality(ml.nomes_chamados('Olá, Sou a Maria. Obrigada, Fico no aguardo. Show, tudo certo')) = 0, 'o que não fecha como nome';

  -- 2. O contato, o arquivo e a conversa (inventados).
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'pessoa', 'Ana Inventada Exemplo', '5511934560' || '991', repeat('f', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  ASSERT (SELECT papel_negocio IN (2, 3, 4) AND marca = 'rxsync' FROM ml.contatos WHERE id = k), 'o contato da marca';
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas)
  VALUES ('rxsync', 'abc1234', arq, '{"essencial.mensal": 197}', 1);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (k, repeat('f', 64), 'entrada', 'aqui é a Bia, a sócia. Pode ser dia 9 às 15h?', 'recebida'),
         (k, repeat('f', 64), 'saida', 'Combinado, quarta 10/12 às 11h30 então', 'enviada'),
         (k, repeat('f', 64), 'saida', 'na terça 16/12 às 7h', 'retida'),
         (k, repeat('f', 64), 'entrada', 'ou quinta 10h', 'recebida');

  -- 3. Desligado, nada muda.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.conhecimento';
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Oi, Carla! Fica dia 20 às 17h?')->>'motivo' = 'desligado', 'desligado';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.conhecimento';

  -- 4. O nome.
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Oi, Ana! Tudo bem?')->>'ok')::boolean, 'o primeiro nome do banco';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Bom dia, Bia, obrigada pelo retorno')->>'ok')::boolean, 'o nome que a pessoa escreveu';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Oi, tudo bem? Aqui é a Maria, falo pelo Jean')->>'ok')::boolean, 'sem nome chamado';
  r := ml.conferir_conhecimento_na_saida(k, 'Oi, Carla! Tudo bem?');
  ASSERT NOT (r->>'ok')::boolean AND r->'problemas' ? 'nome_fora_do_dado', 'o nome inventado: ' || r::text;
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Fernanda, tudo bem?')->'problemas' ? 'nome_fora_do_dado', 'o nome inventado no começo';

  -- 5. A data e a hora.
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Pode sim, dia 9 às 15h, vou confirmar com o Jean')->>'ok')::boolean, 'o que a pessoa pediu';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Lembrando: quarta 10/12 às 11h30')->>'ok')::boolean, 'o que já saiu';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Atendemos de segunda a sexta, das 8h às 18h')->>'ok')::boolean, 'o do arquivo';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Te respondo em 1h, a conversa com o Jean leva 30 minutos')->>'ok')::boolean, 'a duração';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Atendemos até 3 profissionais, em até 12x, e respondo em até 2h')->>'ok')::boolean, 'a quantidade';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Entendi, obrigada por avisar! Opa, fico no aguardo')->>'ok')::boolean, 'sem nome chamado';
  -- O arquivo abre a hora, mas não o dia da semana: "de segunda a sexta" lá não deixa passar "na segunda".
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Pode ser na segunda?')->'problemas' ? 'data_fora_do_dado', 'o dia da semana do arquivo';
  -- O nome do manual ou do arquivo não abre o nome chamado.
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Oi, Conhecimento!')->'problemas' ? 'nome_fora_do_dado', 'a palavra do arquivo';
  r := ml.conferir_conhecimento_na_saida(k, 'Pode ser às 17h?');
  ASSERT NOT (r->>'ok')::boolean AND r->'problemas' ? 'data_fora_do_dado', 'a hora inventada: ' || r::text;
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Que tal 12/12?')->'problemas' ? 'data_fora_do_dado', 'a data inventada';
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Fica pro dia 20')->'problemas' ? 'data_fora_do_dado', 'o dia inventado';
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Pode ser no domingo?')->'problemas' ? 'data_fora_do_dado', 'o dia da semana inventado';
  ASSERT ml.conferir_conhecimento_na_saida(k, 'na terça 16/12 às 7h')->'problemas' ? 'data_fora_do_dado', 'a retida não é fonte';
  -- A reserva que vale é fonte; a recusada, não.
  INSERT INTO ml.reservas (contato_id, missao_id, inicio, fim, conferida, estado, vence_em)
  VALUES (k, m, '2026-12-18 14:00-03', '2026-12-18 14:30-03', true, 'esperando', now() + interval '2 days'),
         (k, m, '2026-12-19 16:00-03', '2026-12-19 16:30-03', true, 'recusada', now() + interval '2 days');
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Sua reunião com o Jean: sexta, 18/12, às 14h')->>'ok')::boolean, 'a reserva que vale';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Fica sexta, 18/12, às 2 da tarde?')->>'ok')::boolean, 'a hora dita pela tarde';
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'Pode ser na quinta às 10h, certo?')->>'ok')::boolean, 'a hora solta que a pessoa escreveu';
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Sua reunião: sábado, 19/12, às 16h')->'problemas' ? 'data_fora_do_dado', 'a reserva recusada';
  -- O horário pedido que o servidor não entende não abre nada.
  ASSERT ml.conferir_conhecimento_na_saida(k, 'Pode ser às 17h?', 'amanhã cedo')->'problemas' ? 'data_fora_do_dado', 'o pedido ilegível';

  -- 6. Junto com o que já era conferido; e a chamada de 2 argumentos (a do 21 de antes) continua.
  r := ml.conferir_conhecimento_na_saida(k, 'Oi, Carla! Fica R$ 150 às 17h');
  ASSERT r->'problemas' @> '["preco_fora_da_tabela", "nome_fora_do_dado", "data_fora_do_dado"]', 'os três juntos: ' || r::text;
  ASSERT (ml.conferir_conhecimento_na_saida(k, 'o Essencial sai por R$ 197 por mês')->>'ok')::boolean, 'o preço da tabela';
  ASSERT (SELECT count(*) FROM pg_proc WHERE proname = 'conferir_conhecimento_na_saida') = 1, 'uma função só';
END
$t$;
ROLLBACK;
