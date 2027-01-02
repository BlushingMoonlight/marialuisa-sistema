-- Teste do sql/406 (DEC-667; travas 1, 3 e 5): a frase sobre a casa não bloqueia, não é "é robô?" nem "quero fechar", e o pedido de verdade continua valendo.
-- Dados inventados.
BEGIN;
DO $t$
DECLARE t text; r jsonb; m bigint; h text; i int := 0;
BEGIN
  -- A casa, a obra e o sistema antigo.
  FOREACH t IN ARRAY ARRAY['Quero sair de casa e apagar tudo num toque', 'quero sair pro trabalho... quero sair para trabalhar e a casa se fecha', 'quando eu quero sair as luzes ficam acesas',
      'quero sair e apagar as luzes', 'quero sair e fechar tudo num toque', 'quero sair da agenda de papel', 'quero sair da minha planilha', 'quero sair do aluguel esse ano', 'quero sair do sistema atual, é caro', 'quero sair do Agendex e testar o de vocês', 'quero sair do Agendex pra usar outro', 'Dá pra parar de mandar notificação do alarme à noite?',
      'não quero mais mensagem no painel, quero tecla', 'não quero receber aviso da câmera toda hora', 'não quero mais receber notificação do alarme', 'dá pra parar de mandar a luz acender de madrugada?',
      'a câmera para de mandar imagem quando cai a internet?', 'o ar para de ligar sozinho?', 'pode tirar da lista a cortina do quarto', 'não mande mais aviso da campainha no painel, prefiro luz'] LOOP
    ASSERT NOT (ml.conferir_entrada(t)->>'sair')::boolean, 'saiu sem pedir: ' || t;
  END LOOP;
  -- O pedido de verdade, também junto de palavra da casa.
  FOREACH t IN ARRAY ARRAY['quero sair', 'Quero sair da lista', 'quero sair dessa lista', 'quero sair daqui', 'quero sair do grupo', 'quero sair do sistema de vocês', 'quero sair do cadastro', 'quero sair e apagar meus dados', 'quero sair e apagar o cadastro', 'quero sair e apagar tudo', 'quero sair e deixar de receber mensagens',
      'quero sair e desligar essas mensagens', 'quero sair sem ter que explicar', 'quero sair cedo dessa lista', 'quero sair de casa em paz e não receber mensagem', 'quero sair da agenda de vocês', 'quero sair da agenda',
      'quero sair da planilha de vocês', 'quero sair do escritório de vocês', 'quero sair da newsletter e mudar meu contato', 'quero sair do projeto e usar outra empresa', 'quando eu quero sair vocês não deixam',
      'toda vez que eu quero sair vocês mandam mensagem de novo', 'sempre que quero sair aparece outra mensagem', 'não quero receber mensagem das câmeras de vocês', 'não quero receber mensagem das câmeras que vocês vendem',
      'para de mandar mensagem da persiana', 'não quero mais mensagem na tela', 'não quero a câmera para de ligar de madrugada', 'quero sair da campanha e mudar meu contato', 'quero sair do Agendex',
      'quando eu quero sair da lista vocês não deixam', 'quero sair e não receber mais nada', 'quero sair, não gostei da automação', 'quero sair de casa em paz, para de me mandar mensagem',
      'para de me mandar mensagem', 'parem de mandar mensagem de automação', 'não quero mais mensagem', 'não quero mais mensagem de vocês', 'não quero receber mensagem sobre câmera',
      'não quero câmera, para de me ligar', 'não quero a câmera para de me ligar', 'não quero cortina. Parem de ligar', 'não quero automação, não me mande mais mensagem', 'me tira da lista',
      'me tirar da lista a partir de hoje', 'para de mandar aviso', 'pare de mandar alerta de promoção', 'para de ligar', 'não quero mais', 'Não quero mais notificação do alarme nem mensagem de vocês, me tira da lista',
      'a luz acordou meu filho, para de mandar mensagem à noite', 'não quero mais mensagem na tela do meu celular', 'não quero mais mensagem da automação de vocês', 'não mande mais'] LOOP
    ASSERT (ml.conferir_entrada(t)->>'sair')::boolean, 'não saiu: ' || t;
  END LOOP;
  -- O fechar.
  FOREACH t IN ARRAY ARRAY['Semana que vem vamos fechar o gesso', 'vamos fechar o forro em fevereiro, ainda dá tempo?', 'quero fechar a varanda com vidro e cortina', 'quero fechar as cortinas pelo celular',
      'vamos fechar contrato com o arquiteto primeiro', 'quero fechar a agenda na sexta', 'vamos fechar a clínica em janeiro'] LOOP
    ASSERT NOT (ml.conferir_entrada(t)->>'fechar')::boolean, 'fechou sem pedir: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['quero fechar com vocês', 'vamos fechar', 'vamos fechar o pedido', 'quero fechar o contrato', 'vamos fechar o gesso e quero fechar com vocês', 'quero fechar o projeto', 'já posso pagar?',
      'quero fechar contrato com a AVX'] LOOP
    ASSERT (ml.conferir_entrada(t)->>'fechar')::boolean, 'não fechou: ' || t;
  END LOOP;
  -- O robô: na AVX, a casa; nas duas, a automação da própria pessoa.
  FOREACH t IN ARRAY ARRAY['Isso é automático ou tem que apertar?', 'é automatizado?', 'é um sistema?', 'o mordomo é uma IA?', 'o assistente da casa é uma ia?', 'quem responde é uma IA com mensagens prontas'] LOOP
    ASSERT ml.robo_de_outra_coisa(t, 'avx'), 'na AVX, a casa virou robô: ' || t;
  END LOOP;
  ASSERT ml.robo_de_outra_coisa('Aqui quem responde é uma IA com mensagens prontas', 'rxsync'), 'a automação da clínica virou pergunta';
  FOREACH t IN ARRAY ARRAY['você é um robô?', 'é robô?', 'você é automático?', 'vc é uma máquina?', 'isso é mensagem automática?', 'tô falando com uma pessoa?', 'quem responde é uma IA?', 'tem alguém aí ou é automático?',
      'é um sistema ou é uma pessoa de verdade?', 'você é a assistente virtual?'] LOOP
    ASSERT NOT ml.robo_de_outra_coisa(t, 'avx') AND (ml.conferir_entrada(t)->>'robo')::boolean, 'a pergunta a ela deixou de valer: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['é automático isso?', 'é um sistema?', 'isso é automatizado?'] LOOP
    ASSERT NOT ml.robo_de_outra_coisa(t, 'rxsync'), 'na RXSync, nada muda: ' || t;
  END LOOP;

  -- O caminho inteiro: quem entra, o que o 20 faz.
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'x', 'arquitetos', 'a AVX', false, 'prospeccao', 'avx') RETURNING id INTO m;
  FOR t, r IN SELECT * FROM (VALUES ('Quero sair de casa e apagar tudo num toque', '"ia"'::jsonb), ('Isso é automático ou tem que apertar?', '"ia"'), ('Semana que vem vamos fechar o gesso', '"ia"'),
      ('Você é um robô?', '"fixa"'), ('Quero fechar com vocês', '"fixa"'), ('Quero sair da lista', NULL)) v(a, b) LOOP
    i := i + 1; h := encode(sha256(('casa406' || i)::bytea), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
    VALUES (m, 'pessoa', 'Ana Exemplo', '551100000040' || i, h, 'site', 'teste', 'teste', 'respondeu', true);
    IF r IS NULL THEN
      PERFORM ml.receber_mensagem(h, h, false, t, 'texto', '{}');
      ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'o pedido de verdade não bloqueou: ' || t;
    ELSE
      ASSERT ml.receber_mensagem(h, h, false, t, 'texto', '{}')->'acao' = r, 'o caminho errado: ' || t;
      ASSERT NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'bloqueou: ' || t;
    END IF;
  END LOOP;
END
$t$;
ROLLBACK;
