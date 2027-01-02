-- Teste do sql/408 (DEC-669; travas 5 e 152): "assistente virtual" não sai, e a verdade a quem pergunta continua. Dados inventados.
BEGIN;
DO $t$
DECLARE x record; m bigint; k bigint; h text := encode(sha256('sem408'::bytea), 'hex');
BEGIN
  FOR x IN SELECT * FROM (VALUES
      ('Sou uma assistente virtual, uma IA, e falo em nome da AVX', 'Sou uma IA, e falo em nome da AVX'),
      ('Sou uma assistente virtual. Quer seguir comigo?', 'Sou uma IA. Quer seguir comigo?'),
      ('Não é uma pessoa. Aqui é a Maria, assistente virtual da RXSync', 'Não é uma pessoa. Aqui é a Maria, uma IA da RXSync'),
      ('Oi! A gente tem uma assistente virtual que responde o WhatsApp do consultório', 'Oi! A gente tem uma assistente que responde o WhatsApp do consultório'),
      ('A RXSync é uma assistente virtual com inteligência artificial', 'A RXSync é uma assistente com inteligência artificial'),
      ('Testei outras assistentes virtuais', 'Testei outras assistentes'),
      ('Oi, tudo bem?', 'Oi, tudo bem?')) v(antes, depois) LOOP
    ASSERT ml.sem_assistente_virtual(x.antes) = x.depois, x.antes || ' => ' || ml.sem_assistente_virtual(x.antes);
  END LOOP;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio) VALUES ('em_andamento', 'x', 'clínicas', 'a RXSync', false, 'prospeccao', 'rxsync') RETURNING id INTO m;
  ASSERT ml.texto_fixo_da_missao('robo', m) LIKE 'Sou uma IA e falo em nome da RXSync.%', 'a frase fixa: ' || ml.texto_fixo_da_missao('robo', m);
  ASSERT ml.texto_fixo('robo', 'a AVX') LIKE 'Sou uma IA e cuido desse orçamento%', 'a frase fixa do orçamento';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'empresa', 'Clínica Exemplo', '5511000000408', h, 'site', 'teste', 'teste', 'respondeu', true) RETURNING id INTO k;
  PERFORM ml.enfileirar_resposta(k, 'A gente tem uma assistente virtual que marca consulta', 'texto');
  ASSERT (SELECT bool_and(texto !~* 'virtual') AND count(*) > 0 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida'), 'entrou na fila com a expressão';
  PERFORM ml.receber_mensagem(h, h, false, 'Essa assistente virtual é robô?', 'texto', '{}');
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada' AND texto LIKE '%assistente virtual%'), 'mudou o que a pessoa escreveu';
END
$t$;
ROLLBACK;
