-- Teste: a revisão ampla, as palavras fixas e as conferências (DEC-146), com as frases que os revisores usaram. Dados
-- inventados.
BEGIN;
DO $t$
DECLARE f text; r jsonb; rx bigint; avx bigint; k bigint; h text := encode(sha256('pal1'::bytea), 'hex');
BEGIN
  -- O "é IA?" só na pergunta dirigida a ela.
  FOREACH f IN ARRAY ARRAY['essa assistente virtual marca consulta sozinha?', 'a gente já tem um chatbot aqui na clínica',
      'não quero robô atendendo meus pacientes', 'é inteligência artificial que responde os pacientes?', 'quero um aspirador robô integrado',
      'integrar com a Alexa, a assistente virtual da casa'] LOOP
    ASSERT NOT (ml.conferir_entrada(f)->>'robo')::boolean, 'a fixa do robô disparou em: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Você é um robô?', 'vc é o chatgpt?', 'é automático isso?', 'tem alguém aí ou é automático?', 'IA?', 'humano?',
      'é uma pessoa que responde?', 'tô falando com gente?', 'robô?', 'isso é um programa?'] LOOP
    ASSERT (ml.conferir_entrada(f)->>'robo')::boolean, 'a fixa do robô não disparou em: ' || f;
  END LOOP;
  -- O fechar só no pedido dirigido a ela; a proposta do fornecedor vai à IA.
  FOREACH f IN ARRAY ARRAY['Fica 18.500, 45 dias, e a forma de pagamento é 50% de entrada e 50% na entrega', 'Valor 18.500 com nota fiscal',
      'pagamento em 3x no boleto', 'vocês emitem nota fiscal?', 'qual a forma de pagamento de vocês?', 'Fica 1800 no pix ou 2000 no boleto'] LOOP
    ASSERT NOT (ml.conferir_entrada(f)->>'fechar')::boolean, 'o fechar disparou em: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Pode fechar, manda o pix', 'qual o seu pix?', 'me passa os dados bancários', 'vamos fechar o pedido'] LOOP
    ASSERT (ml.conferir_entrada(f)->>'fechar')::boolean, 'o fechar não disparou em: ' || f;
  END LOOP;
  -- O "pra quem é".
  ASSERT NOT (ml.conferir_entrada('pra quem eu mando o projeto?')->>'para_quem')::boolean, 'para quem: mando o projeto';
  ASSERT NOT (ml.conferir_entrada('qual empresa de automação você recomenda?')->>'para_quem')::boolean, 'para quem: recomenda';
  ASSERT (ml.conferir_entrada('É pra quem? Qual o CNPJ?')->>'para_quem')::boolean, 'para quem: é pra quem';
  ASSERT (ml.conferir_entrada('quem é você?')->>'para_quem')::boolean, 'para quem: quem é você';
  -- A saída com os jeitos que faltavam.
  FOREACH f IN ARRAY ARRAY['não mande mais', 'Por favor não mande mais', 'Favor não enviar mais mensagens', 'não envie mais', 'parem de mandar',
      'nunca mais me mande mensagem', 'não me mande mensagem', 'não me escreva', 'me descadastra', 'descadastre', 'me tira disso', 'para com isso',
      'solicito a exclusão dos meus dados', 'excluam meus dados', 'não autorizei esse contato', 'unsubscribe'] LOOP
    ASSERT (ml.conferir_entrada(f)->>'sair')::boolean, 'a saída não pegou: ' || f;
  END LOOP;
  -- A conferência de saída: negar ser IA retém; frase normal passa; aceite retém.
  FOREACH f IN ARRAY ARRAY['Não sou uma assistente virtual, pode ficar tranquilo', 'Aqui é uma pessoa mesmo', 'Sou atendente humana', 'Quem fala é uma pessoa',
      'Não, não é um robô', 'Imagina, não é robô', 'Não sou chatbot', 'não sou um programa', 'Não sou automática', 'aqui quem fala é gente'] LOOP
    ASSERT 'se_diz_humana' = ANY (ARRAY(SELECT jsonb_array_elements_text(ml.conferir_saida(f, NULL, '{}')->'motivos'))), 'passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['tem sócio ou agência de marketing junto?', 'E qual o prazo de entrega depois do pedido confirmado?', 'Vocês parcelam ou é só à vista no pix?',
      'Não é uma máquina nova', 'aceitam boleto?'] LOOP
    ASSERT (ml.conferir_saida(f, NULL, '{}')->>'ok')::boolean, 'reteve frase normal: ' || f || ' ' || ml.conferir_saida(f, NULL, '{}')::text;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Fechou então', 'Bora fechar', 'Aceito', 'Topo esse valor', 'Negócio feito', 'Combinado, fico com esse orçamento', 'Pode vir instalar na segunda',
      'Faço a transferência hoje', 'Te pago amanhã', 'Pago 50% de entrada', 'Eu assino o contrato', 'Quero contratar', 'Segue o comprovante', 'Manda o link de pagamento',
      'a agência é 1234 e a conta 5678'] LOOP
    ASSERT 'fechar_ou_pagar' = ANY (ARRAY(SELECT jsonb_array_elements_text(ml.conferir_saida(f, NULL, '{}')->'motivos'))), 'aceite passou: ' || f;
  END LOOP;
  -- Os sinais parecidos.
  ASSERT ml.limpar_sinais('Olha . . . vamos') !~ '\.\.', 'reticências: ' || ml.limpar_sinais('Olha . . . vamos');
  ASSERT ml.limpar_sinais('de segunda–sexta, das 10h–12h') = 'de segunda a sexta, das 10h a 12h', 'traço entre palavras: ' || ml.limpar_sinais('de segunda–sexta, das 10h–12h');
  ASSERT ml.limpar_sinais('Oi - tudo bem') = 'Oi, tudo bem', 'hífen com espaço: ' || ml.limpar_sinais('Oi - tudo bem');
  ASSERT ml.limpar_sinais('olha∶ isso⋯ <<aqui>> −') !~ '[∶⋯<>−]', 'os parecidos: ' || ml.limpar_sinais('olha∶ isso⋯ <<aqui>> −');
  ASSERT ml.limpar_sinais('às 08:00, em https://exemplo.com.br') = 'às 08:00, em https://exemplo.com.br', 'a hora e o endereço';
  -- As respostas fixas com o artigo e sem o ponto final.
  ASSERT ml.texto_fixo('saida', 'a AVX') !~ '\.$' AND ml.texto_fixo('para_quem', 'a AVX') LIKE 'O pedido é pra AVX.%', 'a fixa do orçamento';
  ASSERT ml.de_quem('o RXSync') = 'do RXSync' AND ml.de_quem('Jean') = 'de Jean', 'o artigo';
  -- A conferência de venda.
  INSERT INTO ml.missoes (objetivo, publico, em_nome_de, aprovar_antes, estado, papel, negocio, janela)
  VALUES ('teste', 'p', 'o RXSync', false, 'em_andamento', 'prospeccao', 'rxsync', '{"dias":[1,2,3,4,5,6,7]}') RETURNING id INTO rx;
  INSERT INTO ml.missoes (objetivo, publico, em_nome_de, aprovar_antes, estado, papel, negocio, janela)
  VALUES ('teste', 'p', 'a AVX', false, 'em_andamento', 'prospeccao', 'avx', '{"dias":[1,2,3,4,5,6,7]}') RETURNING id INTO avx;
  FOREACH f IN ARRAY ARRAY['O Essencial fica 249', 'o Essencial é 299, mas pra você 279', 'sai por 199 pra vocês', 'plano de 150 mensal'] LOOP
    ASSERT 'preco_fora_da_tabela' = ANY (ml.conferir_venda(f, rx, NULL)), 'RXSync, preço passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['te faço metade do preço', 'primeiro mês grátis', '3 meses grátis', 'a implantação sai de graça', '50% off no primeiro mês'] LOOP
    ASSERT 'desconto' = ANY (ml.conferir_venda(f, rx, NULL)), 'RXSync, grátis passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['O Essencial fica 299 por mês', 'No anual sai 12x de 269,10, e a implantação completa é R$ 999, opcional', 'o teste grátis de 7 dias, sem cartão',
      'são 12 meses pelo preço de 10', 'atende de 1 a 40 profissionais', 'fica por 12 meses'] LOOP
    ASSERT cardinality(ml.conferir_venda(f, rx, NULL)) = 0, 'RXSync, segurou o oficial: ' || f || ' ' || ml.conferir_venda(f, rx, NULL)::text;
  END LOOP;
  ASSERT 'promessa_de_resultado' = ANY (ml.conferir_venda('a gente reduz 40% das faltas', rx, NULL)), 'promessa';
  ASSERT 'numero_sem_fonte' = ANY (ml.conferir_venda('temos mais de 500 clínicas', rx, NULL)), 'número sem fonte';
  FOREACH f IN ARRAY ARRAY['são dois mil e quinhentos dispositivos', 'compatível com 2.500 produtos', 'vende 22 por cento mais rapido', 'valorização garantida de 11,3%',
      'somos parceiros da Tesla', 'certificação ISO 14001', 'garantia de 10 anos'] LOOP
    ASSERT 'claim_proibido' = ANY (ml.conferir_venda(f, avx, NULL)), 'AVX, claim passou: ' || f;
  END LOOP;
  ASSERT 'valor_na_avx' = ANY (ml.conferir_venda('fica na casa dos cinquenta mil', avx, NULL)), 'AVX, valor por extenso';
  FOREACH f IN ARRAY ARRAY['Fica 2.500 à vista', 'O anual sai 2.800', 'Fica em 249', 'Sai a 249', 'O valor é 249', 'Custa só 249', 'de 299 para 249', 'Implantação de 499'] LOOP
    ASSERT 'preco_fora_da_tabela' = ANY (ml.conferir_venda(f, rx, NULL)), 'RXSync, preço passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['14 dias grátis', 'O primeiro mês sai grátis', 'Dois meses grátis'] LOOP
    ASSERT 'desconto' = ANY (ml.conferir_venda(f, rx, NULL)), 'RXSync, grátis passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Temos ISO 9001 e ISO 14001', '10 anos de garantia', 'Garantia vitalícia'] LOOP
    ASSERT 'claim_proibido' = ANY (ml.conferir_venda(f, avx, NULL)), 'AVX, claim passou: ' || f;
  END LOOP;
  ASSERT 'promessa_de_resultado' = ANY (ml.conferir_venda('economia de 30% na conta de luz', avx, NULL)), 'AVX, economia';
  FOREACH f IN ARRAY ARRAY['Sobre a garantia e a valorização, quem fala é a equipe', 'Não somos parceiros da Tesla', 'valorização estimada de até 11,3%'] LOOP
    ASSERT cardinality(ml.conferir_venda(f, avx, NULL)) = 0, 'AVX, reteve: ' || f || ' ' || ml.conferir_venda(f, avx, NULL)::text;
  END LOOP;
  ASSERT 'comissao_por_escrito' = ANY (ml.conferir_venda('comissão de dez por cento', avx, NULL)), 'AVX, comissão por extenso';
  ASSERT cardinality(ml.conferir_venda('5 anos de garantia com check-ups anuais inclusos, e a ISO 9001', avx, NULL)) = 0, 'AVX, segurou o oficial';
  -- A segunda passada da revisão: as perguntas dirigidas que tinham caído, os aceites, as respostas fixas sem artigo,
  -- os sinais e os falsos positivos.
  FOREACH f IN ARRAY ARRAY['Pessoa ou robô?', 'É pessoa ou robô?', 'Humano ou robô?', 'Robô ou gente?', 'É IA ou gente?', 'É um robô né?',
      'Isso é um bot, né?', 'É robô isso?', 'Isso é uma IA respondendo?', 'É um robô que tá respondendo?', 'É uma assistente virtual?', 'Falo com robô?'] LOOP
    ASSERT (ml.conferir_entrada(f)->>'robo')::boolean, 'a fixa do robô não disparou em: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Virtual', 'Automático', 'Gente', 'Real?', 'Sistema', 'isso é um sistema de agendamento?'] LOOP
    ASSERT NOT (ml.conferir_entrada(f)->>'robo')::boolean, 'a fixa do robô disparou em: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Me retire da lista', 'Retire meu contato', 'Pode tirar meu número?', 'Não quero ser incomodado', 'Favor não entrar mais em contato', 'Esquece meu número'] LOOP
    ASSERT (ml.conferir_entrada(f)->>'sair')::boolean, 'a saída não pegou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Não mande mais que 3 fotos', 'Não envie mais de um orçamento por e-mail', 'Como faço pra descadastrar um paciente?', 'Fechamos às 18h no sábado', 'Pode fechar a janela da sala?'] LOOP
    ASSERT NOT (ml.conferir_entrada(f)->>'sair')::boolean AND NOT (ml.conferir_entrada(f)->>'fechar')::boolean, 'disparou em: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Já fiz o pix', 'Te faço um pix agora', 'Pix feito', 'Me manda o boleto que eu pago', 'Pedido confirmado', 'Pedido confirmado então'] LOOP
    ASSERT 'fechar_ou_pagar' = ANY (ARRAY(SELECT jsonb_array_elements_text(ml.conferir_saida(f, NULL, '{}')->'motivos'))), 'aceite passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Pode vir amanhã às 10h?', 'Quanto pagamos de frete?', 'O link de pagamento vem por e-mail', 'Quer que eu chame um atendente humano?', 'A assistente não é um robô engessado'] LOOP
    ASSERT (ml.conferir_saida(f, NULL, '{}')->>'ok')::boolean, 'reteve: ' || f || ' ' || ml.conferir_saida(f, NULL, '{}')::text;
  END LOOP;
  ASSERT ml.texto_fixo('robo', 'Jean') LIKE '%orçamento para Jean.%' AND ml.texto_fixo('para_quem', 'Oficina do Zé') LIKE 'O pedido é para Oficina do Zé.%', 'a fixa sem artigo: ' || ml.texto_fixo('robo', 'Jean');
  ASSERT ml.texto_fixo('robo', 'o Jean') LIKE '%orçamento pro Jean.%', 'a fixa com artigo';
  ASSERT ml.limpar_sinais('Temperatura de −5 graus, e‑mail e Wi‑Fi, tudo certo—só falta') = 'Temperatura de -5 graus, e-mail e Wi-Fi, tudo certo, só falta', 'os sinais: ' || ml.limpar_sinais('Temperatura de −5 graus, e‑mail e Wi‑Fi, tudo certo—só falta');
  ASSERT ml.limpar_sinais('olha isso⋯') = 'olha isso.', 'o ⋯: ' || ml.limpar_sinais('olha isso⋯');
  -- A resposta vazia com o "é IA?": a fixa sai mesmo assim.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (avx, 'pessoa', 'Pessoa', '5511987650' || '901', h, 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  PERFORM ml.sinais_da_resposta('{}'::jsonb, k, 'false', 'true');
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND tipo = 'fixa' AND texto LIKE 'Sou uma assistente virtual, uma IA%'), 'a fixa não saiu com a resposta vazia';
END
$t$;
ROLLBACK;
