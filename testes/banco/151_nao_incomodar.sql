-- Teste: não incomodar, só no que ela faz por iniciativa própria (sql/151, DEC-364). Dados inventados.
-- Quem já é lead (ou passou dele), terminou o cadastro ou conversou com ela nas últimas 2 semanas fica de fora da
-- abordagem a frio dela (a indicação), no mesmo negócio; a conversa de 20 dias, o perdido e outro negócio, não. A missão
-- do Jean passa (a ml.no_crm_recente segue falsa, DEC-342). Sem resposta, um retorno só; depois do pedido de
-- encaminhamento, nenhum; a vez do site escreve no máximo a resposta e uma retomada.
BEGIN;
DO $t$
DECLARE
  m bigint; k bigint; p bigint; rel bigint; s bigint; r jsonb;
  h1 text := encode(sha256('incomodar151a'::bytea), 'hex'); h2 text := encode(sha256('incomodar151b'::bytea), 'hex');
  todo_dia jsonb := '{"dias":[1,2,3,4,5,6,7]}';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela, retornos)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false, todo_dia, 2) RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'empresa', 'Empresa Inventada 151', '5548944151001', h1, 'pesquisa', 'Inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'contatado', true)
  RETURNING id, pessoa_id INTO k, p;

  -- 1. Sem conversa: pode ser abordada.
  ASSERT NOT ml.nao_incomodar(h1, 'rxsync') AND NOT ml.nao_incomodar(h2, 'rxsync'), 'quem nunca conversou ficou de fora';

  -- 2. Conversou nos últimos 14 dias: fica de fora no negócio; noutro negócio, não; há 20 dias, não.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k, h1, 'entrada', 'Uma resposta inventada.', 'recebida', now() - interval '10 days') RETURNING id INTO s;
  ASSERT ml.nao_incomodar(h1, 'rxsync'), 'quem conversou há 10 dias ficou livre';
  ASSERT NOT ml.nao_incomodar(h1, 'avx'), 'a conversa de outro negócio contou';
  -- A missão do Jean passa: a regra não vale para ela (DEC-342).
  ASSERT NOT ml.no_crm_recente(h1, 'rxsync'), 'a missão do Jean recusaria quem conversou';
  UPDATE ml.mensagens SET criada_em = now() - interval '20 days' WHERE id = s;
  ASSERT NOT ml.nao_incomodar(h1, 'rxsync'), 'a conversa de 20 dias ainda segurou';

  -- 3. Já é lead (ou passou dele): fica de fora; o perdido, não. A relação nasceu com a primeira mensagem (o CRM).
  SELECT id INTO rel FROM ml.relacoes WHERE pessoa_id = p AND tipo = 'venda_rxsync';
  IF rel IS NULL THEN
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) VALUES (p, 'venda_rxsync', 'lead', k) RETURNING id INTO rel;
  ELSE
    UPDATE ml.relacoes SET etapa = 'lead', contato_id = k WHERE id = rel;
  END IF;
  ASSERT ml.nao_incomodar(h1, 'rxsync'), 'o lead ficou livre';
  ASSERT NOT ml.no_crm_recente(h1, 'rxsync'), 'a missão do Jean recusaria o lead';
  UPDATE ml.relacoes SET etapa = 'proposta_enviada' WHERE id = rel;
  ASSERT ml.nao_incomodar(h1, 'rxsync'), 'quem recebeu a proposta ficou livre';
  UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'preco' WHERE id = rel;
  ASSERT NOT ml.nao_incomodar(h1, 'rxsync'), 'o perdido ficou de fora';

  -- 4. Terminou o cadastro no site: fica de fora.
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (k, 'rxsync', 'ficha.concluida', false, 'Inventada');
  ASSERT ml.nao_incomodar(h1, 'rxsync'), 'quem terminou o cadastro ficou livre';

  -- 5. Sem resposta, um retorno só, mesmo com o briefing pedindo 2; depois do pedido de encaminhamento, nenhum.
  UPDATE ml.relacoes SET etapa = 'interessado', motivo_perda = NULL WHERE id = rel;
  ASSERT (SELECT retornos FROM ml.missoes WHERE id = m) = 1, 'a missão guardou 2 retornos';
  ASSERT ml.retornos_maximos(rel) = 3, 'os retornos, na venda da RXSync (DEC-603): ' || ml.retornos_maximos(rel);
  INSERT INTO ml.indicacoes (missao_id, de_contato, motivo) VALUES (m, k, 'no_crm_recente');
  ASSERT ml.retornos_maximos(rel) = 0, 'retorno depois do pedido de encaminhamento';

  -- 6. A vez do site: a resposta e uma retomada só; o cadastro parado, 2 (DEC-433).
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.retomada';
  ASSERT ml.vezes_do_caso('rxsync', 'formulario.enviado') = 2 AND ml.vezes_do_caso('rxsync', 'mini_teste.concluido') = 2
     AND ml.vezes_do_caso('rxsync', 'ficha.iniciada') = 2, 'as vezes do site';
END
$t$;
ROLLBACK;
