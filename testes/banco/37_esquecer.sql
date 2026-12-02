-- Teste: "esquece o fulano" (DEC-142). A prévia não apaga nada; só o código da ordem apaga, uma vez; apaga as conversas
-- e os dados em todas as missões com o mesmo número, menos as travas; a missão que fica sem ninguém termina; com o
-- agradecimento, fica só o contato até ele sair. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; m2 bigint; k bigint; k2 bigint; e bigint; c text; h text := encode(sha256('esq1'::bytea), 'hex'); h2 text := encode(sha256('esq2'::bytea), 'hex');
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
  -- Sem o código, nada; com o código errado, nada.
  ASSERT ml.esquecer_pelo_codigo('000000')->>'motivo' = 'codigo_invalido', 'apagou sem o código certo';
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k, 'nao_responder', true));
  c := r->>'codigo';
  ASSERT r->>'ok' = 'true' AND c ~ '^[0-9]{6}$' AND r->'previa'->>'final' = '0701', 'o pedido: ' || r::text;
  -- O mesmo número noutra missão também é a pessoa.
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  m2 := (r->>'missao_id')::bigint;
  UPDATE ml.contatos SET ativo = false WHERE id = k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m2, 'pessoa', 'Pessoa de teste', '5511987650' || '701', h, 'procurou_o_jean', 'teste', 'teste', 'contatado');
  INSERT INTO ml.recados (missao_id, contato_id, nome, assunto) SELECT m2, id, 'Pessoa', 'um recado' FROM ml.contatos WHERE missao_id = m2 AND numero_hmac = h;
  -- Com o código: apaga.
  r := ml.esquecer_pelo_codigo(c);
  ASSERT r->>'ok' = 'true' AND (r->>'nao_responder')::boolean, 'não esqueceu: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = h), 'o contato ficou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE numero_hmac = h), 'as mensagens ficaram';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.recados r2 WHERE r2.assunto = 'um recado'), 'o recado ficou';
  ASSERT (SELECT texto LIKE 'Parecer apagado%' AND citacoes = '[]' FROM ml.pareceres WHERE missao_id = m), 'o parecer que cita ficou';
  ASSERT EXISTS (SELECT 1 FROM ml.nao_responder WHERE numero_hmac = h AND final_numero = '0701'), 'não foi para a lista';
  -- A outra pessoa da missão continua, e a missão também.
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2) AND (SELECT estado FROM ml.missoes WHERE id = m) <> 'encerrada', 'apagou demais';
  -- Uma vez só.
  ASSERT ml.esquecer_pelo_codigo(c)->>'motivo' = 'codigo_invalido', 'o código valeu duas vezes';
  ASSERT (SELECT campos FROM ml.ordens_pendentes WHERE codigo = c) = '{"feito": true}', 'a ordem guardou dados da pessoa';
  -- Com o agradecimento: fica só o contato até ele sair; a missão sem mais ninguém termina.
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k2, 'agradecer', true, 'mensagem', 'Obrigada pela atenção'));
  -- Pelo WhatsApp: o "pode" confirma a ordem, e o 17 manda o código ao 54.
  r := ml.confirmar_ultima_ordem();
  ASSERT r->>'comando' = 'esquecer' AND r->>'codigo' ~ '^[0-9]{6}$', 'a confirmação sem o código: ' || r::text;
  r := ml.esquecer_pelo_codigo(r->>'codigo');
  ASSERT r->>'ok' = 'true', 'não esqueceu com o agradecimento: ' || r::text;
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
  -- Pelo Projeto: a ordem fica à parte; um "sim" no WhatsApp não a confirma, e uma ordem do WhatsApp não a descarta.
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k, 'origem', 'projeto'));
  c := r->>'codigo';
  PERFORM ml.criar_ordem_pendente('mudar_janela', jsonb_build_object('missao_id', m2));
  PERFORM ml.descartar_pendentes();
  ASSERT COALESCE(ml.confirmar_ultima_ordem()->>'comando', '') <> 'esquecer', 'o sim do WhatsApp confirmou a ordem do Projeto';
  ASSERT COALESCE(ml.ordem_esperando()->>'comando', '') <> 'esquecer', 'a ordem do Projeto apareceu como a que espera o pode';
  r := ml.esquecer_pelo_codigo(c);
  ASSERT r->>'ok' = 'true', 'a ordem do Projeto não valeu com o código: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'escrevi num grupo'), 'a mensagem no grupo ficou';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'outra pessoa no grupo'), 'apagou a mensagem de outra pessoa no grupo';
  -- Na secretária, com o agradecimento: quem escreve antes da limpeza vira um contato novo, e o esquecido não reabre.
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('secretaria', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  r := ml.receber_e_atender(encode(sha256('esq5'::bytea), 'hex'), encode(sha256('esq5'::bytea), 'hex'), false, 'Oi', 'texto', '{}', '11 98765-' || '0705', 'Quinta');
  ASSERT r->>'acao' = 'ia', 'a secretária não atendeu: ' || r::text;
  k := (r->>'contato_id')::bigint;
  r := ml.pedir_esquecer(jsonb_build_object('contato_id', k, 'agradecer', true, 'mensagem', 'Obrigada'));
  r := ml.esquecer_pelo_codigo(r->>'codigo');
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
