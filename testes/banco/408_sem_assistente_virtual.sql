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
      ('Sou sim, uma assistente virtual da RXSync', 'Sou sim, uma IA da RXSync'),
      ('Sou apenas uma assistente virtual', 'Sou apenas uma IA'),
      ('Sou, na verdade, uma assistente virtual', 'Sou, na verdade, uma IA'),
      ('Sim, uma assistente virtual', 'Sim, uma IA'),
      ('Isso mesmo, assistente virtual da RXSync', 'Isso mesmo, uma IA da RXSync'),
      ('Quem fala é uma assistente virtual da AVX', 'Quem fala é uma IA da AVX'),
      ('Aqui é a assistente virtual', 'Aqui é uma IA'),
      ('Você está falando com uma assistente virtual', 'Você está falando com uma IA'),
      ('Na verdade, sou a assistente virtual da RXSync', 'Na verdade, sou uma IA da RXSync'),
      ('Não, é uma assistente virtual', 'Não, é uma IA'),
      ('Oi! Exato, uma assistente virtual. Posso ajudar?', 'Oi! Exato, uma IA. Posso ajudar?'),
      ('Sim, é uma assistente virtual que atende o WhatsApp', 'Sim, é uma assistente de IA que atende o WhatsApp'),
      ('É uma assistente virtual que atende o WhatsApp da clínica', 'É uma assistente que atende o WhatsApp da clínica'),
      ('Aqui é a Maria, da RXSync. A RXSync é a assistente virtual que atende a clínica', 'Aqui é a Maria, da RXSync. A RXSync é a assistente que atende a clínica'),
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
