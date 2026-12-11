-- Teste: as duas fichas do CRM da mesma pessoa se juntam quando o contato passa para a ficha do número novo (sql/150,
-- DEC-363). Dados inventados.
-- A ficha antiga não sai com as relações, a linha do tempo e as notas: tudo passa à ficha do número novo; no mesmo tipo,
-- fica a relação mais recente, com a linha do tempo das duas. A ficha antiga que segue com outro contato não junta.
BEGIN;
DO $t$
DECLARE
  m bigint; k bigint; k2 bigint; pa bigint; pb bigint; ra bigint; rb bigint; ra2 bigint;
  ha text := encode(sha256('fichas150a'::bytea), 'hex'); hb text := encode(sha256('fichas150b'::bytea), 'hex');
  hc text := encode(sha256('fichas150c'::bytea), 'hex'); hd text := encode(sha256('fichas150d'::bytea), 'hex');
  he text := encode(sha256('fichas150e'::bytea), 'hex'); hf text := encode(sha256('fichas150f'::bytea), 'hex'); k3 bigint; pe bigint; pf bigint;
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela)
  VALUES ('vendas', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', true, '{"dias":[1,2,3,4,5,6,7]}') RETURNING id INTO m;
  -- A ficha antiga (o número antigo), com duas relações, a linha do tempo e uma nota.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'pessoa', 'Pessoa Inventada 150', '5548955150001', ha, 'site', 'Inventada', 'Inventada', 'respondeu', true) RETURNING id, pessoa_id INTO k, pa;
  ASSERT pa IS NOT NULL, 'o contato não ganhou ficha';
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, atualizada_em) VALUES (pa, 'venda_rxsync', 'reuniao_marcada', now()) RETURNING id INTO ra;
  INSERT INTO ml.relacoes (pessoa_id, tipo) VALUES (pa, 'fornecedor') RETURNING id INTO ra2;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) VALUES (pa, ra, 'ela', 'etapa', 'Reunião marcada (inventada).');
  INSERT INTO ml.notas_pessoa (pessoa_id, quem, texto) VALUES (pa, 'jean', 'Quem decide é a sócia (inventado).');
  -- A ficha do número novo já existe, com uma relação mais antiga do mesmo tipo.
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal, primeira_conversa_em)
  VALUES (hb, 'Pessoa Inventada 150', 'pessoa', 'site', 'Inventada', 'Inventada', now() - interval '30 days') RETURNING id INTO pb;
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, atualizada_em) VALUES (pb, 'venda_rxsync', 'interessado', now() - interval '20 days') RETURNING id INTO rb;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) VALUES (pb, rb, 'ela', 'etapa', 'Interessada (inventado).');

  -- O contato passa ao número novo e à ficha dele (como a ml.api_evento_da_pessoa do sql/146).
  UPDATE ml.contatos SET numero = '5548955150002', numero_hmac = hb WHERE id = k;
  UPDATE ml.contatos SET pessoa_id = pb WHERE id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = pa), 'a ficha antiga ficou';
  ASSERT (SELECT pessoa_id FROM ml.relacoes WHERE id = ra) = pb, 'a relação mais recente não passou à ficha nova';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE id = rb), 'ficaram duas relações do mesmo tipo';
  ASSERT (SELECT etapa FROM ml.relacoes WHERE pessoa_id = pb AND tipo = 'venda_rxsync') = 'reuniao_marcada', 'a etapa mais recente se perdeu';
  ASSERT (SELECT pessoa_id FROM ml.relacoes WHERE id = ra2) = pb, 'a outra relação se perdeu';
  ASSERT (SELECT count(*) FROM ml.atividades WHERE pessoa_id = pb AND relacao_id = ra) = 2, 'a linha do tempo das duas não ficou junta';
  ASSERT (SELECT count(*) FROM ml.notas_pessoa WHERE pessoa_id = pb) = 1, 'a nota se perdeu';
  ASSERT (SELECT primeira_conversa_em < now() - interval '29 days' FROM ml.pessoas WHERE id = pb), 'a data da primeira conversa mudou';

  -- A ordem da importação (sql/124): a ficha muda antes do número. Junta igual, e a última conversa mais nova fica.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'pessoa', 'Terceira Inventada 150', '5548955150005', he, 'site', 'Inventada', 'Inventada', 'respondeu', false) RETURNING id, pessoa_id INTO k3, pe;
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, atualizada_em, ultima_conversa_em) VALUES (pe, 'venda_rxsync', 'interessado', now() - interval '9 days', now() - interval '1 day');
  INSERT INTO ml.notas_pessoa (pessoa_id, quem, texto) VALUES (pe, 'jean', 'Nota inventada da importação.');
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (hf, 'Terceira Inventada 150', 'pessoa', 'site', 'Inventada', 'Inventada') RETURNING id INTO pf;
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, atualizada_em, ultima_conversa_em) VALUES (pf, 'venda_rxsync', 'lead', now(), now() - interval '5 days');
  UPDATE ml.contatos SET pessoa_id = pf WHERE id = k3;
  DELETE FROM ml.pessoas p WHERE p.numero_hmac = he AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id);
  UPDATE ml.contatos SET numero_hmac = hf WHERE id = k3;
  ASSERT (SELECT count(*) FROM ml.notas_pessoa WHERE pessoa_id = pf) = 1, 'na ordem da importação, a nota se perdeu';
  ASSERT (SELECT etapa = 'lead' AND ultima_conversa_em > now() - interval '2 days' FROM ml.relacoes WHERE pessoa_id = pf AND tipo = 'venda_rxsync'),
    'a relação que ficou não ganhou a última conversa da outra';

  -- A ficha antiga que segue com outro contato (outra conversa do número antigo) não junta.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'pessoa', 'Outra Inventada 150', '5548955150003', hc, 'site', 'Inventada', 'Inventada', 'respondeu', false) RETURNING id, pessoa_id INTO k2, pa;
  UPDATE ml.contatos SET pessoa_id = pa WHERE id = k;   -- dois contatos na mesma ficha
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (hd, 'Outra Inventada 150', 'pessoa', 'site', 'Inventada', 'Inventada') RETURNING id INTO pb;
  UPDATE ml.contatos SET numero_hmac = hd, pessoa_id = pb WHERE id = k2;
  ASSERT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = pa), 'juntou a ficha que segue com outro contato';
END
$t$;
ROLLBACK;
