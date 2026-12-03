-- Teste: "esquece o fulano" (DEC-142, DEC-170). A prévia e o pedido não apagam nada; apaga o "pode" do Jean à ordem
-- (pelo WhatsApp) ou a ml.esquecer (pelo Projeto, com a aprovação dele a cada uso), uma vez; apaga as conversas e os
-- dados em todas as missões com o mesmo número, menos as travas; a missão que fica sem ninguém termina; com o
-- agradecimento, fica só o contato até ele sair. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; c jsonb; m bigint; m2 bigint; k bigint; k2 bigint; e bigint; h text := encode(sha256('esq1'::bytea), 'hex'); h2 text := encode(sha256('esq2'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa de teste','numero','11 98765-' || '0701','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste'),
                          jsonb_build_object('tipo','pessoa','nome','Outra pessoa','numero','11 98765-' || '0702','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  e := (ml.receber_mensagem(h, h, false, 'Fica 900 reais', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.gravar_resposta(e, k, 'Obrigada', '900', NULL, NULL, 'proposta_recebida');
  PERFORM ml.receber_mensagem(h2, h2, false, 'Fica 1000 reais', 'texto', '{}');
  INSERT INTO ml.pareceres (missao_id, texto, citacoes) VALUES (m, 'A Pessoa de teste deu 900', jsonb_build_array(jsonb_build_object('contato_id', k, 'texto', 'Fica 900 reais')));
  -- A prévia: conta e não apaga.
  r := ml.ver_esquecer(k);
  ASSERT (r->>'mensagens')::int >= 2 AND (r->>'combinados')::int = 1 AND (r->>'pareceres')::int = 1 AND r->>'final' = '0701', 'a prévia: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k), 'a prévia apagou';
  -- Grupo não; agradecer com a lista não; agradecer sem texto não.
  ASSERT ml.pedir_esquecer(jsonb_build_object('contato_id', k, 'agradecer', true, 'nao_responder', true, 'mensagem', 'obrigada'))->>'motivo' = 'agradecer_e_nao_responder', 'aceitou agradecer e a lista';
  ASSERT ml.pedir_esquecer(jsonb_build_object('contato_id', k, 'agradecer', true))->>'motivo' = 'sem_mensagem', 'aceitou agradecer sem texto';
  -- O pedido mostra o que vai apagar e guarda a ordem, que espera o "pode"; não apaga nada.
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k, 'nao_responder', true));
  ASSERT r->>'ok' = 'true' AND r->'previa'->>'final' = '0701' AND NOT r ? 'codigo', 'o pedido: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k), 'o pedido apagou';
  -- O mesmo número noutra missão também é a pessoa.
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  m2 := (r->>'missao_id')::bigint;
  UPDATE ml.contatos SET ativo = false WHERE id = k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m2, 'pessoa', 'Pessoa de teste', '5511987650' || '701', h, 'procurou_o_jean', 'teste', 'teste', 'contatado');
  INSERT INTO ml.recados (missao_id, contato_id, nome, assunto) SELECT m2, id, 'Pessoa', 'um recado' FROM ml.contatos WHERE missao_id = m2 AND numero_hmac = h;
  -- O "pode": a ordem volta com os campos, e o 54 apaga com eles (a ml.esquecer confere de novo).
  r := ml.confirmar_ultima_ordem();
  ASSERT r->>'comando' = 'esquecer' AND NOT r ? 'codigo', 'a confirmação: ' || r::text;
  ASSERT r->'campos'->>'final' = '0701', 'a ordem não levou o final: ' || r::text;
  r := ml.esquecer(r->'campos');
  ASSERT r->>'ok' = 'true' AND (r->>'nao_responder')::boolean, 'não esqueceu: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'esquecer' AND usada_em IS NOT NULL AND campos <> '{"feito": true}'::jsonb),
    'a ordem guardou dados da pessoa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = h), 'o contato ficou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE numero_hmac = h), 'as mensagens ficaram';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.recados r2 WHERE r2.assunto = 'um recado'), 'o recado ficou';
  ASSERT (SELECT texto LIKE 'Parecer apagado%' AND citacoes = '[]' FROM ml.pareceres WHERE missao_id = m), 'o parecer que cita ficou';
  ASSERT EXISTS (SELECT 1 FROM ml.nao_responder WHERE numero_hmac = h AND final_numero = '0701'), 'não foi para a lista';
  -- A outra pessoa da missão continua, e a missão também.
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2) AND (SELECT estado FROM ml.missoes WHERE id = m) <> 'encerrada', 'apagou demais';
  -- Uma vez só: a pessoa já foi, e o "pode" de novo não roda a ordem outra vez.
  ASSERT ml.esquecer(jsonb_build_object('contato_id', k))->>'motivo' = 'contato_invalido', 'esqueceu duas vezes';
  ASSERT ml.confirmar_ultima_ordem()->>'motivo' = 'ja_confirmada', 'a ordem rodou duas vezes';
  -- Com o agradecimento: fica só o contato até ele sair; a missão sem mais ninguém termina.
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k2, 'agradecer', true, 'mensagem', 'Obrigada pela atenção'));
  -- Pelo WhatsApp: o "pode" confirma a ordem, e o 17 manda os campos dela ao 54.
  r := ml.confirmar_ultima_ordem();
  ASSERT r->>'comando' = 'esquecer' AND r->'campos'->>'mensagem' = 'Obrigada pela atenção', 'a confirmação: ' || r::text;
  c := r->'campos';
  r := ml.esquecer(c);
  ASSERT r->>'ok' = 'true', 'não esqueceu com o agradecimento: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'esquecer' AND usada_em IS NOT NULL AND campos <> '{"feito": true}'::jsonb),
    'a ordem guardou dados da pessoa';
  -- Os mesmos campos de novo não apagam nem agradecem outra vez.
  ASSERT ml.esquecer(c)->>'motivo' = 'contato_invalido', 'esqueceu duas vezes com o agradecimento';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k2) = 1, 'o agradecimento entrou duas vezes';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k2) = 1 AND (SELECT texto FROM ml.mensagens WHERE contato_id = k2) = 'Obrigada pela atenção', 'o agradecimento não ficou na fila sozinho';
  ASSERT (SELECT esquecido_em IS NOT NULL AND apagado_em IS NOT NULL AND NOT ativo FROM ml.contatos WHERE id = k2), 'o contato não ficou marcado';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'encerrada', 'a missão sem ninguém não terminou';
  -- Enquanto espera, ele não volta como histórico nem como prévia.
  ASSERT ml.ver_esquecer(k2)->>'motivo' = 'contato_invalido', 'o esquecido apareceu na prévia';
  -- Saiu: a limpeza apaga o resto.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k2;
  PERFORM ml.limpeza_diaria();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k2) AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE numero_hmac = h2), 'a limpeza não terminou o esquecer';
  -- O que ele escreveu num grupo também sai (a mensagem é do contato do grupo, com o número de quem escreveu).
  r := ml.criar_missao('{"objetivo":"Grupo de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Terceira','numero','11 98765-' || '0703','numero_hmac',encode(sha256('esq3'::bytea), 'hex'),'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m2 := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE numero_hmac = encode(sha256('esq3'::bytea), 'hex'));
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m2, 'grupo', 'Grupo de teste', '1203630' || '00000000001@g.us', encode(sha256('grupo'::bytea), 'hex'), 'convite_jean', 'teste', 'teste', 'contatado', true) RETURNING id INTO k2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES
    (k2, encode(sha256('esq3'::bytea), 'hex'), 'entrada', 'escrevi num grupo', 'texto', 'recebida'),
    (k2, encode(sha256('esq4'::bytea), 'hex'), 'entrada', 'outra pessoa no grupo', 'texto', 'recebida');
  ASSERT (ml.ver_esquecer(k)->>'mensagens')::int >= 1, 'a prévia não contou a mensagem no grupo';
  -- Pelo Projeto: o "ver" mostra o que vai ser apagado sem guardar ordem nenhuma; o "apagar", com a aprovação do Jean
  -- a cada uso, apaga.
  r := ml.conferir_esquecer(jsonb_build_object('contato_id', k));
  ASSERT r->>'ok' = 'true' AND (r->'previa'->>'mensagens')::int >= 1, 'o ver do Projeto: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'esquecer' AND usada_em IS NULL AND NOT descartada), 'o ver guardou uma ordem';
  -- O final do número precisa bater com o contato: sem ele, ou com outro, nada é apagado.
  ASSERT ml.esquecer(jsonb_build_object('contato_id', k))->>'motivo' = 'contato_nao_confere', 'apagou sem o final';
  ASSERT ml.esquecer(jsonb_build_object('contato_id', k, 'final', '9999'))->>'motivo' = 'contato_nao_confere', 'apagou com o final de outro';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'escrevi num grupo'), 'o final errado apagou';
  r := ml.esquecer(jsonb_build_object('contato_id', k, 'final', '0703'));
  ASSERT r->>'ok' = 'true', 'o apagar do Projeto: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'escrevi num grupo'), 'a mensagem no grupo ficou';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'outra pessoa no grupo'), 'apagou a mensagem de outra pessoa no grupo';
  -- Na secretária, com o agradecimento: quem escreve antes da limpeza vira um contato novo, e o esquecido não reabre.
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('secretaria', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  r := ml.receber_e_atender(encode(sha256('esq5'::bytea), 'hex'), encode(sha256('esq5'::bytea), 'hex'), false, 'Oi', 'texto', '{}', '11 98765-' || '0705', 'Quinta');
  ASSERT r->>'acao' = 'ia', 'a secretária não atendeu: ' || r::text;
  k := (r->>'contato_id')::bigint;
  r := ml.esquecer(jsonb_build_object('contato_id', k, 'final', '0705', 'agradecer', true, 'mensagem', 'Obrigada'));
  ASSERT r->>'ok' = 'true', 'não esqueceu na secretária: ' || r::text;
  r := ml.receber_e_atender(encode(sha256('esq5'::bytea), 'hex'), encode(sha256('esq5'::bytea), 'hex'), false, 'Oi de novo', 'texto', '{}', '11 98765-' || '0705', 'Quinta');
  ASSERT r->>'acao' = 'ia' AND (r->>'contato_id')::bigint <> k, 'o esquecido reabriu: ' || r::text;
  ASSERT (SELECT esquecido_em IS NOT NULL AND NOT ativo FROM ml.contatos WHERE id = k), 'o esquecido mudou';
  -- O bloqueio fica.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h2);
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h2), 'o bloqueio saiu';
END
$t$;
ROLLBACK;
