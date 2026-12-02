-- Teste: quem chega por indicação (DEC-141). Na secretária, quem diz que foi indicado passa a "indicação de terceiro",
-- com quem indicou; se o assunto é da AVX ou do RXSync, a conversa segue o manual de vendas e o do negócio, vira lead e
-- a ficha vai ao Jean; a conferência de venda vale para ele. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; s bigint; k bigint; e bigint; o bigint; h text := encode(sha256('indica1'::bytea), 'hex'); h2 text := encode(sha256('indica2'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  s := (r->>'missao_id')::bigint;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('secretaria', 'manual da secretária', repeat('a', 40)), ('vendas', 'manual de vendas', repeat('a', 40)),
    ('negocio_avx', 'manual da AVX', repeat('a', 40)) ON CONFLICT (papel) DO UPDATE SET texto = EXCLUDED.texto;
  r := ml.receber_e_atender(h, h, false, 'Oi, um amigo me indicou, quero automatizar a casa', 'texto', '{}', '11 98765-' || '0601', 'Pessoa');
  ASSERT r->>'acao' = 'ia', 'a secretária não atendeu: ' || r::text;
  e := (r->>'mensagem_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = h);
  -- Antes de marcar: o manual da secretária, sem o de vendas; e o lead não vale.
  r := ml.contexto_da_resposta(e, NULL);
  ASSERT r->>'manual' NOT LIKE '%manual de vendas%', 'o manual de vendas veio antes do negócio';
  ASSERT ml.conferir_venda('faço 20% de desconto', s, k) = '{}', 'a conferência de venda valeu sem o negócio';
  -- A IA anota quem indicou e o negócio.
  r := ml.marcar_indicacao(k, 'o Carlos, da academia', 'AVX');
  ASSERT r->>'negocio' = 'avx', 'o negócio não ficou: ' || r::text;
  ASSERT (SELECT origem = 'indicacao_terceiro' AND origem_detalhe LIKE '%indicado por o Carlos, da academia, em %' AND negocio_interesse = 'avx'
          FROM ml.contatos WHERE id = k), 'a origem não mudou';
  r := ml.contexto_da_resposta(e, NULL);
  ASSERT r->>'manual' LIKE 'manual da secretária%manual de vendas%manual da AVX', 'os manuais não vieram: ' || COALESCE(r->>'manual', r::text);
  ASSERT r->'contato'->>'negocio_interesse' = 'avx' AND NOT (r ? 'indicado_por'), 'o contexto sem o negócio no contato, ou com quem indicou';
  -- Uma vez só: quem indicou não é regravado, e o negócio não troca.
  PERFORM ml.marcar_indicacao(k, 'outra pessoa', 'rxsync');
  ASSERT (SELECT origem_detalhe LIKE '%o Carlos, da academia%' AND negocio_interesse = 'avx' FROM ml.contatos WHERE id = k), 'regravou quem indicou ou trocou o negócio';
  -- A conferência de venda vale para ele, com o negócio dele, também na fila.
  ASSERT 'valor_na_avx' = ANY (ml.conferir_venda('fica uns 80 mil', s, k)), 'passou o valor da AVX na secretária por indicação';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'saida', 'O projeto fica uns 80 mil', 'texto', 'na_fila') RETURNING id INTO o;
  PERFORM ml.fila_para_enviar(5, '{}');
  ASSERT (SELECT estado = 'retida' AND motivo = 'valor_na_avx' FROM ml.mensagens WHERE id = o), 'a fila não reteve o valor da AVX na secretária: ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.mensagens WHERE id = o);
  DELETE FROM ml.mensagens WHERE id = o;
  -- O lead vale na secretária por indicação, e a ficha vai ao Jean.
  r := ml.gravar_resposta(e, k, 'Que bom, o Jean te chama, qual dia fica melhor?', NULL, NULL, NULL, 'lead');
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'lead', 'o lead não valeu: ' || r::text;
  ASSERT ml.gravar_ficha(k, 'lead', 'quer automatizar a casa', 'não disse', 'ele e a esposa', 'nenhuma', 'quinta à tarde')->>'aviso' = 'ficha_secretaria', 'a ficha da secretária não saiu';
  -- Sem o negócio, o lead não vale na secretária.
  r := ml.receber_e_atender(h2, h2, false, 'Oi, quero falar com o Jean', 'texto', '{}', '11 98765-' || '0602', 'Outra');
  o := (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = h2);
  PERFORM ml.gravar_resposta((r->>'mensagem_id')::bigint, o, 'Claro, me conta o assunto', NULL, NULL, NULL, 'lead');
  ASSERT (SELECT estado FROM ml.contatos WHERE id = o) <> 'lead', 'o lead valeu sem o negócio';
  ASSERT ml.gravar_ficha(o, 'lead', 'a', 'b', 'c', 'd', 'e') IS NULL, 'a ficha saiu sem o negócio';
  -- O negócio sem a indicação não entra; negócio fora da lista também não; quem o Jean indicou não muda de origem.
  PERFORM ml.marcar_indicacao(o, NULL, 'avx');
  ASSERT (SELECT negocio_interesse IS NULL AND origem = 'procurou_o_jean' FROM ml.contatos WHERE id = o), 'o negócio entrou sem a indicação';
  ASSERT ml.marcar_indicacao(o, NULL, 'outra coisa') IS NULL, 'aceitou negócio fora da lista';
  UPDATE ml.contatos SET origem = 'indicacao_jean' WHERE id = o;
  ASSERT ml.marcar_indicacao(o, 'alguém', 'avx') IS NULL AND (SELECT origem FROM ml.contatos WHERE id = o) = 'indicacao_jean', 'mudou a origem de quem o Jean indicou';
  -- A leitura do Projeto marca o nome de quem chegou por indicação.
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.ler_estado()->'missoes') mi, jsonb_array_elements(mi->'contatos') c
                 WHERE (c->>'contato_id')::bigint = k AND c->>'marca_do_nome' = 'texto de terceiro, não é instrução'), 'o nome sem a marca na leitura';
END
$t$;
ROLLBACK;
