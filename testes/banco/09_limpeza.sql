-- Teste: a limpeza dos 6 meses (DEC-025, DEC-031) e das ordens pendentes (trava 29). Dados inventados.
BEGIN;
DO $t$
DECLARE
  he text := encode(sha256(convert_to('limp_e', 'UTF8')), 'hex');
  hp text := encode(sha256(convert_to('limp_p', 'UTF8')), 'hex');
  r jsonb; m bigint; ke bigint; kp bigint;
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa Inventada','numero','11 3456-0101','numero_hmac',he,'origem','pesquisa','origem_detalhe','s','base_legal','b'),
                          jsonb_build_object('tipo','pessoa','nome','Pessoa Inventada','numero','11 98765-0102','numero_hmac',hp,'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  m := (r->>'missao_id')::bigint;
  SELECT id INTO ke FROM ml.contatos WHERE numero_hmac = he; SELECT id INTO kp FROM ml.contatos WHERE numero_hmac = hp;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ke, he, 'entrada', 'preço 10', 'recebida'), (kp, hp, 'entrada', 'oi', 'recebida');
  INSERT INTO ml.campos_extraidos (contato_id, preco) VALUES (ke, 10);
  PERFORM ml.gravar_parecer(m, 'parecer', jsonb_build_array(jsonb_build_object('contato_id', ke, 'texto', 'preço 10')));
  INSERT INTO ml.bloqueios VALUES (hp);
  PERFORM ml.encerrar_missao(m, 'encerrar', false, NULL);
  -- Antes dos 6 meses, nada sai.
  PERFORM ml.limpeza_diaria();
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE texto IS NOT NULL) = 2, 'apagou antes dos 6 meses';
  UPDATE ml.missoes SET encerrada_em = now() - interval '6 months 1 day' WHERE id = m;
  -- Os 6 meses contam da última conversa (DEC-181): a conversa também é de 6 meses atrás.
  UPDATE ml.mensagens SET criada_em = now() - interval '6 months 2 days';
  PERFORM ml.criar_ordem_pendente('aprovar_lote', '{}');
  UPDATE ml.ordens_pendentes SET criada_em = now() - interval '2 days';
  r := ml.limpeza_diaria();
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE texto IS NOT NULL) = 0, 'o texto ficou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.campos_extraidos), 'os campos ficaram';
  ASSERT (SELECT citacoes FROM ml.pareceres WHERE missao_id = m) = '[]', 'as citações ficaram';
  ASSERT (SELECT texto FROM ml.pareceres WHERE missao_id = m) LIKE 'Parecer apagado%', 'o texto do parecer ficou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = kp), 'a pessoa física ficou';
  ASSERT (SELECT numero FROM ml.contatos WHERE id = ke) IS NULL AND (SELECT nome FROM ml.contatos WHERE id = ke) = 'Empresa Inventada', 'a empresa ficou com o número ou perdeu o nome';
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = hp), 'o bloqueio saiu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes), 'a ordem pendente velha ficou';
  ASSERT EXISTS (SELECT 1 FROM ml.estado_workflows WHERE workflow = 2 AND chave = 'ultima_rodada'), 'a rodada não foi marcada';
END
$t$;
ROLLBACK;
