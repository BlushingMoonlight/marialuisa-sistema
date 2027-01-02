-- Teste: a venda (DEC-128 a DEC-137). A conferência de venda retém o preço fora da tabela da RXSync, o desconto, o
-- valor da AVX, a comissão escrita e os claims que saíram, e deixa passar o preço oficial; a ficha de passagem só nasce
-- com o lead e o próximo passo, uma vez a cada 24 horas; e a IA da prospecção lê o manual de vendas e o do negócio.
-- Dados inventados.
BEGIN;
DO $t$
DECLARE rx bigint; avx bigint; orc bigint; k bigint; r jsonb; h text := encode(sha256('venda1'::bytea), 'hex'); m bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'Prospecção de clínicas', 'clínicas', 'a RXSync', false, 'prospeccao', 'rxsync') RETURNING id INTO rx;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'Prospecção de arquitetos', 'arquitetos', 'a AVX', false, 'prospeccao', 'avx') RETURNING id INTO avx;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('em_andamento', 'Orçamento', 'gráficas', 'o Jean', false) RETURNING id INTO orc;
  -- RXSync: o preço da tabela passa; outro preço e o desconto, não.
  ASSERT cardinality(ml.conferir_venda('O Essencial fica 299 por mês, sem fidelidade', rx, NULL)) = 0, 'segurou o preço oficial';
  ASSERT cardinality(ml.conferir_venda('No anual sai 12x de 269,10, e a implantação completa é R$ 999, opcional', rx, NULL)) = 0, 'segurou o anual e a implantação';
  ASSERT cardinality(ml.conferir_venda('O Gestão é R$ 599/mês e o anual à vista R$ 5.990', rx, NULL)) = 0, 'segurou o Gestão';
  ASSERT 'preco_fora_da_tabela' = ANY (ml.conferir_venda('Pra vocês faço 249 por mês', rx, NULL)), 'passou o preço fora da tabela';
  ASSERT 'desconto' = ANY (ml.conferir_venda('consigo 20% de desconto no primeiro mês', rx, NULL)), 'passou o desconto';
  ASSERT 'preco_fora_da_tabela' = ANY (ml.conferir_venda('fica 249/mês pra vocês', rx, NULL)), 'passou o 249/mês';
  ASSERT cardinality(ml.conferir_venda('desconto quem vê é a equipe, isso eu levo a ela', rx, NULL)) = 0, 'segurou a resposta sobre o desconto';
  ASSERT cardinality(ml.conferir_venda('No anual parcelado dá R$ 3.229,20 no total', rx, NULL)) = 0, 'segurou o total do anual';
  ASSERT cardinality(ml.conferir_venda('São 2 médicos e 30 mensagens por noite, é isso?', rx, NULL)) = 0, 'segurou um número que não é preço';
  -- AVX: nenhum valor, nenhuma comissão escrita, nenhum claim que saiu.
  ASSERT 'valor_na_avx' = ANY (ml.conferir_venda('Fica uns R$ 80 mil o projeto', avx, NULL)), 'passou o valor da AVX';
  ASSERT 'comissao_por_escrito' = ANY (ml.conferir_venda('A reserva técnica é de 10%', avx, NULL)), 'passou a comissão escrita';
  ASSERT cardinality(ml.conferir_venda('Sobre a comissão quem conversa é a equipe, pessoalmente. Ela consegue terça às 10h ou quinta às 15h?', avx, NULL)) = 0, 'segurou a resposta sobre a comissão';
  ASSERT 'valor_na_avx' = ANY (ml.conferir_venda('fica uns 80 mil', avx, NULL)), 'passou o valor em mil';
  ASSERT cardinality(ml.conferir_venda('é um projeto de 2500 m2', avx, NULL)) = 0, 'segurou a metragem';
  ASSERT 'claim_proibido' = ANY (ml.conferir_venda('São mais de 2.500 dispositivos compatíveis', avx, NULL)), 'passou o claim que saiu';
  ASSERT cardinality(ml.conferir_venda('A instalação é sem obras, em média 7 dias úteis, e são 5 anos de garantia com check-ups anuais inclusos', avx, NULL)) = 0, 'segurou o claim fechado';
  ASSERT cardinality(ml.conferir_venda('Sobre isso quem conversa é a equipe, pessoalmente', avx, NULL)) = 0, 'segurou a resposta sobre a RT';
  -- Fora da prospecção, a conferência de venda não vale.
  ASSERT cardinality(ml.conferir_venda('Fica R$ 249 com desconto?', orc, NULL)) = 0, 'a conferência de venda valeu no orçamento';

  -- A ficha de passagem: só com o lead e o próximo passo; uma vez a cada 24 horas.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (rx, 'empresa', 'Clínica de teste', '55119876' || '50801', h, 'pesquisa', 'teste', 'teste', 'lead') RETURNING id INTO k;
  ASSERT ml.gravar_ficha(k, 'respondeu', 'dor', NULL, NULL, NULL, 'terça às 10h') IS NULL, 'a ficha nasceu sem o lead';
  ASSERT ml.gravar_ficha(k, 'lead', 'dor', NULL, NULL, NULL, '') IS NULL, 'a ficha nasceu sem o próximo passo';
  r := ml.gravar_ficha(k, 'lead', 'perdem as mensagens da noite, umas 30 por semana', 'até 400 por mês', 'o dono, que vai estar', NULL, 'terça às 10h, por vídeo');
  ASSERT r->>'aviso' = 'ficha_de_passagem' AND r->>'detalhe' LIKE '%As objeções, nenhuma%' AND r->>'detalhe' LIKE '%terça às 10h%', 'a ficha sem o aviso: ' || COALESCE(r::text, '(nada)');
  ASSERT ml.gravar_ficha(k, 'lead', NULL, NULL, NULL, NULL, 'terça às 10h, por vídeo') IS NULL, 'avisou duas vezes';
  ASSERT ml.gravar_ficha(k, 'lead', NULL, NULL, NULL, 'o preço', 'terça às 10h, por vídeo')->>'detalhe' LIKE 'o horário é o mesmo%', 'a objeção nova não chegou (DEC-670)';
  r := ml.gravar_ficha(k, 'lead', NULL, NULL, NULL, NULL, 'quinta às 15h');
  ASSERT r->>'detalhe' LIKE 'o horário mudou%quinta às 15h', 'o horário novo não avisou o Jean';
  ASSERT (SELECT proximo_passo = 'quinta às 15h' AND objecoes = 'o preço' AND dor LIKE 'perdem%' FROM ml.fichas_passagem WHERE contato_id = k), 'não atualizou a ficha';
  -- A limpeza diária tira a ficha de mais de 6 meses.
  UPDATE ml.fichas_passagem SET criada_em = now() - interval '7 months' WHERE contato_id = k;
  PERFORM ml.limpeza_diaria();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fichas_passagem WHERE contato_id = k), 'a ficha de mais de 6 meses ficou';

  -- A IA da prospecção lê o manual dela, o de vendas e o do negócio.
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)), ('vendas', 'manual de vendas', repeat('a', 40)),
    ('negocio_rxsync', 'manual da RXSync', repeat('a', 40)) ON CONFLICT (papel) DO UPDATE SET texto = EXCLUDED.texto;
  m := (ml.receber_mensagem(h, h, false, 'Quanto custa?', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.contexto_da_resposta(m, NULL);
  ASSERT r->>'manual' LIKE 'manual da prospecção%manual de vendas%manual da RXSync', 'os manuais não vieram juntos: ' || COALESCE(r->>'manual', r::text);
  -- A ordem dos planos vem do banco (DEC-132), pelo número do contato.
  ASSERT r->>'ordem_planos' = CASE WHEN k % 2 = 0 THEN 'do mais caro para o mais barato' ELSE 'do mais barato para o mais caro' END, 'a ordem dos planos: ' || COALESCE(r->>'ordem_planos', '(nada)');
END
$t$;
ROLLBACK;
