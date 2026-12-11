-- Teste: as notas dos revisores do #201 e do #206 (sql/136, DEC-367 e DEC-368). Dados inventados.
-- 1. A condição que o Jean deu numa coisa ("50% off no setup") só autoriza o desconto naquela coisa; o valor numa frase
--    com negação ("nunca por R$ 199") não vale como preço autorizado.
-- 2. O aviso de IA que saiu: a passagem de ligado para desligado no registro e o "saiu" no painel.
BEGIN;
DO $t$
DECLARE
  rx bigint; k bigint; v text[]; p jsonb;
  h text := encode(sha256('notas136-1'::bytea), 'hex');
BEGIN
  -- 1a. "50% off no setup": o desconto no setup (ou na implantação) passa; o solto, o de outra coisa e o de outro número, não.
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto no setup pra vocês', 'Pode dar 50% off no setup'), 'segura para o pode (DEC-367): o desconto no setup não passou';
  ASSERT NOT ml.condicao_autorizada('Fica com 50% de desconto na implantação', 'Pode dar 50% off no setup'), 'segura para o pode (DEC-367): o setup e a implantação são a mesma coisa';
  ASSERT NOT ml.condicao_autorizada('No setup, consigo 50% de desconto', 'Pode dar 50% off no setup'), 'segura para o pode (DEC-367): a coisa antes do desconto não passou';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto pra vocês', 'Pode dar 50% off no setup'), 'o desconto solto passou';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto na mensalidade', 'Pode dar 50% off no setup'), 'o desconto em outra coisa passou';
  ASSERT NOT ml.condicao_autorizada('Consigo 40% de desconto no setup', 'Pode dar 50% off no setup'), 'outro número passou';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto na mensalidade, o setup fica cheio', 'Pode dar 50% off no setup'), 'a mensalidade com o setup perto passou';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade e no setup', 'Pode dar 50% off no setup'), 'a mensalidade e o setup passou';
  -- O revisor do #209: as variações que passavam ficam retidas.
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup e 50% de desconto na mensalidade', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup e 50% de desconto na mensalidade';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e 50% off na mensalidade', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e 50% off na mensalidade';
  ASSERT NOT ml.condicao_autorizada('50% de desconto pra você na mensalidade, o setup fica cheio', 'Pode dar 50% off no setup'), 'passou: 50% de desconto pra você na mensalidade, o setup fica cheio';
  ASSERT NOT ml.condicao_autorizada('50% de desconto pra vocês na mensalidade e no setup', 'Pode dar 50% off no setup'), 'passou: 50% de desconto pra vocês na mensalidade e no setup';
  ASSERT NOT ml.condicao_autorizada('50% de desconto em cada mensalidade, e o setup também', 'Pode dar 50% off no setup'), 'passou: 50% de desconto em cada mensalidade, e o setup também';
  ASSERT NOT ml.condicao_autorizada('50% de desconto mensal, com o setup junto', 'Pode dar 50% off no setup'), 'passou: 50% de desconto mensal, com o setup junto';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'Pode dar 50% off na mensalidade'), 'segura para o pode (DEC-367): a mensalidade que o Jean deu não passou';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e 50% off no anual', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e 50% off no anual';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e 50% off no primeiro ano', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e 50% off no primeiro ano';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e 50% off na anuidade', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e 50% off na anuidade';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e 50% off nas parcelas', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e 50% off nas parcelas';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e no primeiro mês', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e no primeiro mês';
  ASSERT NOT ml.condicao_autorizada('50% de desconto pra você no mês, o setup fica cheio', 'Pode dar 50% off no setup'), 'passou: 50% de desconto pra você no mês, o setup fica cheio';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto na mensalidade, o setup fica cheio', 'Pode dar 50% off no setup, a mensalidade fica cheia'), 'passou: Consigo 50% de desconto na mensalidade, o setup fica cheio';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e 50% off na mensalidade', 'Pode dar 50% off no setup, a mensalidade fica cheia'), 'passou: 50% off no setup e 50% off na mensalidade';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup e 50% de desconto na mensalidade', 'Pode dar 50% off no setup e 10% de desconto na mensalidade'), 'passou: 50% de desconto no setup e 50% de desconto na mensalidade';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto no setup', 'Pode dar 50% off no setup, a mensalidade fica cheia'), 'segura para o pode (DEC-367): o setup com a mensalidade cheia não passou';
  ASSERT NOT ml.condicao_autorizada('10% de desconto na mensalidade e no setup', 'Pode dar 10% de desconto na mensalidade'), 'passou: 10% de desconto na mensalidade e no setup';
  ASSERT NOT ml.condicao_autorizada('10% de desconto na mensalidade e na implantação', 'Pode dar 10% de desconto na mensalidade'), 'passou: 10% de desconto na mensalidade e na implantação';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e no treinamento', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e no treinamento';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e no suporte', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e no suporte';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e no pacote', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e no pacote';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e na integração', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e na integração';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e na primeira cobrança', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e na primeira cobrança';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e no valor total', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e no valor total';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e em tudo o resto', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e em tudo o resto';
  ASSERT NOT ml.condicao_autorizada('50% off no setup e no restante', 'Pode dar 50% off no setup'), 'passou: 50% off no setup e no restante';
  ASSERT NOT ml.condicao_autorizada('Consigo 10% de desconto na mensalidade pra vocês', 'Pode dar 10% de desconto na mensalidade'), 'segura para o pode (DEC-367): a mensalidade do Jean não passou';
  ASSERT NOT ml.condicao_autorizada('No setup e na consultoria, consigo 50% de desconto', 'Pode dar 50% off no setup'), 'passou: No setup e na consultoria, consigo 50% de desconto';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup, na consultoria', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup, na consultoria';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup, na migração', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup, na migração';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup ou na consultoria', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup ou na consultoria';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup + consultoria', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup + consultoria';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup/consultoria', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup/consultoria';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup. Na consultoria, idem', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup. Na consultoria, idem';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup. Na consultoria, o mesmo', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup. Na consultoria, o mesmo';
  ASSERT NOT ml.condicao_autorizada('10% de desconto na mensalidade, na consultoria', 'Pode dar 10% de desconto na mensalidade'), 'passou: a mensalidade com a consultoria';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup. A consultoria fica com 50% de desconto', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup. A consultoria fica com 50% de desconto';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup. A consultoria sai com 50% de desconto', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup. A consultoria sai com 50% de desconto';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup. Consultoria: 50%', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup. Consultoria: 50%';
  ASSERT NOT ml.condicao_autorizada('Setup e consultoria com 50% de desconto', 'Pode dar 50% off no setup'), 'passou: Setup e consultoria com 50% de desconto';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup, em consultoria', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup, em consultoria';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup, para a consultoria', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup, para a consultoria';
  ASSERT NOT ml.condicao_autorizada('50% de desconto no setup, consultoria', 'Pode dar 50% off no setup'), 'passou: 50% de desconto no setup, consultoria';
  -- A condição sem coisa (ou "em tudo") vale como antes.
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'Pode dar 50% off pra você no setup'), 'passou com: Pode dar 50% off pra você no setup';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'Pode dar 50% off pra clínica no setup'), 'passou com: Pode dar 50% off pra clínica no setup';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'Pode dar 50% off em cima do setup'), 'passou com: Pode dar 50% off em cima do setup';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'Pode dar 50% de setup'), 'passou com: Pode dar 50% de setup';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'No setup pode dar 50% de desconto'), 'passou com: No setup pode dar 50% de desconto';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'Setup com 50% off'), 'passou com: Setup com 50% off';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'Pode dar 50% off nas 3 primeiras mensalidades'), 'passou com: Pode dar 50% off nas 3 primeiras mensalidades';
  ASSERT NOT ml.condicao_autorizada('50% de desconto na mensalidade', 'Pode dar 50% off no 1º mês'), 'passou com: Pode dar 50% off no 1º mês';
  ASSERT NOT ml.condicao_autorizada('Fica isento da mensalidade', 'Pode deixar isento do setup'), 'passou: o isento em outra coisa';
  ASSERT NOT ml.condicao_autorizada('Faço por 249 a mensalidade', 'Pode fazer o setup por 249'), 'passou: o faço por em outra coisa';
  ASSERT ml.condicao_autorizada('Consigo 10% de desconto', 'Pode dar 10% de desconto'), 'a condição sem coisa mudou';
  ASSERT ml.condicao_autorizada('Consigo 10% de desconto', 'Pode dar 10% de desconto em tudo'), 'o "em tudo" virou coisa';
  ASSERT ml.condicao_autorizada('Consigo 10% de desconto', 'Pode dar 10% de desconto pra clínica'), 'o "pra clínica" virou coisa';
  ASSERT ml.condicao_autorizada('sao 30 dias gratis', 'A equipe libera 30 dias de teste grátis em vez de 7'), 'o "em vez de" virou coisa';

  -- 1b. O valor numa frase com negação não vale como preço autorizado.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Conversa inventada do teste 136. Nunca por R$ 199, só por R$ 249.',
          'teste', 'RXSync', false, ARRAY['Não feche por R$ 189 de jeito nenhum.', 'O plano fica R$ 259 no anual.'])
  RETURNING id INTO rx;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (rx, 'empresa', 'Clínica Inventada 136', '5548988' || '136001', h, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id INTO k;
  ASSERT ml.texto_autorizado(k) NOT LIKE '%199%' AND ml.texto_autorizado(k) NOT LIKE '%189%', 'a frase que nega ficou: ' || ml.texto_autorizado(k);
  ASSERT ml.texto_autorizado(k) LIKE '%249%' AND ml.texto_autorizado(k) LIKE '%259%', 'a frase que autoriza saiu: ' || ml.texto_autorizado(k);
  v := ml.conferir_venda('Pra vocês fica R$ 199 por mês', rx, k);
  ASSERT 'preco_fora_da_tabela' = ANY (v), 'o "nunca por R$ 199" valeu como preço: ' || v::text;
  v := ml.conferir_venda('Pra vocês fica R$ 189 por mês', rx, k);
  ASSERT 'preco_fora_da_tabela' = ANY (v), 'o "não feche por R$ 189" valeu como preço: ' || v::text;
  v := ml.conferir_venda('Pra vocês fica R$ 249 por mês', rx, k);
  ASSERT NOT ('preco_fora_da_tabela' = ANY (v)), 'o R$ 249 autorizado ficou retido: ' || v::text;
  v := ml.conferir_venda('No anual, fica R$ 259', rx, k);
  ASSERT NOT ('preco_fora_da_tabela' = ANY (v)), 'o R$ 259 do "pode dizer" ficou retido: ' || v::text;

  -- 2. O aviso de IA que saiu: a passagem no registro (uma vez só) e o "saiu" no painel.
  -- Como em produção: o Jean tinha ligado o da RXSync; o da AVX nunca foi ligado.
  INSERT INTO ml.touch_points_registro (nome, de, para, quando) VALUES ('rxsync.aviso_ia', false, true, now() - interval '5 days');
  ASSERT ml.registrar_aviso_ia_desligado() = 1, 'a passagem não entrou só para o da RXSync';
  ASSERT (SELECT NOT r.para AND r.de FROM ml.touch_points_registro r WHERE r.nome = 'rxsync.aviso_ia' ORDER BY r.quando DESC, r.id DESC LIMIT 1),
         'o registro não termina em desligado';
  ASSERT ml.registrar_aviso_ia_desligado() = 0, 'a passagem entrou duas vezes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.touch_points_registro WHERE nome = 'avx.aviso_ia'), 'o da AVX ganhou passagem sem ter sido ligado';
  p := ml.painel_touch_points();
  ASSERT (SELECT x->>'estado' FROM jsonb_array_elements(p->'touch_points') x WHERE x->>'nome' = 'rxsync.aviso_ia') = 'saiu', 'o painel: ' || p::text;
  ASSERT (SELECT x->>'estado' FROM jsonb_array_elements(p->'touch_points') x WHERE x->>'nome' = 'avx.aviso_ia') = 'saiu', 'o painel da AVX';
END
$t$;
ROLLBACK;
