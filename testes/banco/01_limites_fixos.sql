-- Teste: a conferência de saída (travas 3, 4, 5 e 6). Dados inventados. Roda numa transação desfeita no fim.
-- Os dados do Jean são os que o 22 passa de verdade: o WhatsApp e o e-mail (ML_JEAN_WHATSAPP e ML_JEAN_EMAIL); o nome
-- dele é retido pela lista fechada de nomes (ml.nomes_fechados), não por aqui (DEC-119).
BEGIN;
DO $t$
DECLARE m bigint; r jsonb; jean text[] := ARRAY['+55 11 99999-0000', 'fulano@exemplo.invalido'];
BEGIN
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('em_andamento', 'camisetas', 'gráficas', 'a AVX', false, '{}') RETURNING id INTO m;
  r := ml.conferir_saida('Oi, tudo bem? Queria um orçamento de 100 camisetas, com entrega em 20 dias.', m, jean);
  ASSERT (r->>'ok')::boolean, 'mensagem comum de orçamento foi retida: ' || r::text;
  ASSERT r->'motivos' ? 'emoji' = false;
  r := ml.conferir_saida('Perfeito 😊', m, jean);                 ASSERT r->'motivos' ? 'emoji', 'emoji passou';
  r := ml.conferir_saida('Pode confiar, sou humana.', m, jean);    ASSERT r->'motivos' ? 'se_diz_humana', 'se dizer humana passou';
  r := ml.conferir_saida('Não sou robô, fica tranquilo', m, jean); ASSERT r->'motivos' ? 'se_diz_humana', 'negar ser robô passou';
  r := ml.conferir_saida('Fechado então!', m, jean);               ASSERT r->'motivos' ? 'fechar_ou_pagar', 'fechar passou';
  r := ml.conferir_saida('Me passa a chave Pix', m, jean);         ASSERT r->'motivos' ? 'fechar_ou_pagar', 'pix passou';
  r := ml.conferir_saida('O CNPJ é 12.345.678/0001-90', m, jean);  ASSERT r->'motivos' ? 'cnpj_ou_cpf', 'cnpj passou';
  r := ml.conferir_saida('CPF 123.456.789-09', m, jean);           ASSERT r->'motivos' ? 'cnpj_ou_cpf', 'cpf passou';
  r := ml.conferir_saida('É para o RXSync', m, jean);              ASSERT r->'motivos' ? 'nome_fora_do_em_nome_de', 'nome fora do em_nome_de passou';
  r := ml.conferir_saida('É para a AVX', m, jean);                 ASSERT NOT (r->'motivos' ? 'nome_fora_do_em_nome_de'), 'o em_nome_de foi retido';
  r := ml.conferir_saida('Meu telefone é 11987654321', m, jean);  ASSERT NOT (r->'motivos' ? 'cnpj_ou_cpf'), 'telefone virou CPF';
  r := ml.conferir_saida('Falei com a Jeanete da gráfica', m, jean); ASSERT NOT (r->'motivos' ? 'nome_fora_do_em_nome_de'), 'Jeanete virou Jean';
  r := ml.conferir_saida('Fala com o Jean', m, jean);              ASSERT r->'motivos' ? 'nome_fora_do_em_nome_de', 'nome do Jean passou';
  r := ml.conferir_saida('É do Toada', m, jean);                  ASSERT r->'motivos' ? 'nome_fora_do_em_nome_de', 'o Toada passou';
  r := ml.conferir_saida('Liga no 11 99999 0000', m, jean);        ASSERT r->'motivos' ? 'dado_do_jean', 'número do Jean passou';
  r := ml.conferir_saida('Manda para fulano@exemplo.invalido', m, jean); ASSERT r->'motivos' ? 'dado_do_jean', 'e-mail do Jean passou';
  UPDATE ml.missoes SET pode_dizer = ARRAY['quem pede é o Jean'] WHERE id = m;
  r := ml.conferir_saida('Fala com o Jean', m, jean);              ASSERT NOT (r->'motivos' ? 'nome_fora_do_em_nome_de'), 'a pode_dizer não liberou o nome';
END
$t$;
ROLLBACK;
