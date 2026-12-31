-- Dados inventados. Teste: a oferta direta da RXSync (sql/265; DEC-516, trava 151): o texto que a RXSync publicou, exato e num balão só, com a
-- saudação da hora, passa na conferência de saída e de venda; ela só conduz a conversa da prospecção fria da RXSync, nunca a de quem veio do site nem a da AVX.
BEGIN;
\ir textos_publicados.psql
DO $t$
DECLARE a text := ml.oferta_direta_texto('a'); b text := ml.oferta_direta_texto('b'); mt bigint; v_neg text; v_ori text; n int := 0;
BEGIN
  -- O texto aprovado, exato, num balão só.
  ASSERT a = 'Oi, bom dia! Aqui é a Maria, da RXSync. A gente tem uma assistente virtual que responde o WhatsApp do consultório enquanto você atende, passa valor e já marca o horário. São 7 dias grátis, sem cartão, e eu te ajudo a configurar por aqui. Quer testar?', 'a A mudou';
  ASSERT b = replace(a, 'Quer testar?', 'Depois é R$ 299 por mês, sem fidelidade. Quer testar?'), 'a B mudou';
  ASSERT cardinality(ml.baloes_do_texto(a)) = 1 AND cardinality(ml.baloes_do_texto(b)) = 1, 'mais de um balão';
  ASSERT ml.saudacao_da_hora(b, '2026-12-22 15:00-03') LIKE 'Oi, boa tarde! Aqui é a Maria, da RXSync. %', 'a saudação da tarde não casou';
  ASSERT ml.saudacao_da_hora(a, '2026-12-22 09:00-03') = a, 'a saudação da manhã mudou o texto';

  -- Quem responde pela oferta direta.
  FOREACH v_neg IN ARRAY ARRAY['rxsync', 'avx'] LOOP
    INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel, papel_negocio, negocio)
    VALUES ('em_andamento', 'Teste 265', 'clínicas odontológicas', v_neg, false, v_neg, 'prospeccao', 4, v_neg) RETURNING id INTO mt;
    IF v_neg = 'rxsync' THEN
      ASSERT NOT EXISTS (SELECT 1 FROM unnest(ARRAY[a, b]) t WHERE (ml.conferir_saida(t, mt, '{}')->>'ok')::boolean IS NOT TRUE OR ml.conferir_venda(t, mt, NULL) <> '{}'), 'a abertura não passa na saída';
    END IF;
    FOREACH v_ori IN ARRAY ARRAY['pesquisa', 'indicacao_jean', 'site'] LOOP
      n := n + 1;
      INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, versao)
      VALUES (mt, 'empresa', 'Teste265 ' || v_neg || ' ' || v_ori, '5548' || (900000000 + n), encode(sha256(('t265' || n)::bytea), 'hex'), v_ori, 'teste', 'teste', 'a');
    END LOOP;
  END LOOP;
  ASSERT (SELECT bool_and(ml.oferta_direta_da_conversa(k.id) = (k.nome LIKE 'Teste265 rxsync %' AND k.origem <> 'site')) FROM ml.contatos k WHERE k.nome LIKE 'Teste265%'), 'a conversa da oferta direta';
  ASSERT (SELECT texto LIKE '%Exceção, sempre sim%' FROM ml.revisora_regras WHERE regra = 'nao_vende_cedo' AND tipo = 'estilo' AND ativa), 'a regra da Revisora';

  -- "Da RXSync" e "da AVX", com e sem o artigo na missão.
  ASSERT ml.de_quem('RXSync') = 'da RXSync' AND ml.de_quem('a RXSync') = 'da RXSync' AND ml.de_quem('AVX') = 'da AVX'
     AND ml.de_quem('o Jean') = 'do Jean' AND ml.de_quem('Padaria Exemplo') = 'de Padaria Exemplo', 'o artigo da marca';
END
$t$;
ROLLBACK;
