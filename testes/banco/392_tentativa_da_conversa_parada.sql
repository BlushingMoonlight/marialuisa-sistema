-- Teste do sql/392 (DEC-653; travas 69, 104 e 159): a mensagem que esperava a IA não gasta as 3 tentativas com a conversa pausada ou segurada, e volta a ser
-- tentada quando ela é solta. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; e bigint; c text;
BEGIN
  FOREACH c IN ARRAY ARRAY['pausada', 'segurada'] LOOP
    r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false}', jsonb_build_array(jsonb_build_object('tipo', 'empresa', 'nome', 'Empresa Inventada',
      'numero', '11 98765-0392', 'numero_hmac', encode(sha256(('e392' || c)::bytea), 'hex'), 'origem', 'indicacao_jean', 'origem_detalhe', 'teste', 'base_legal', 'teste')));
    m := (r->>'missao_id')::bigint; SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
    UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
    -- A pessoa escreveu com a IA fora do ar.
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
    SELECT k, x.numero_hmac, 'entrada', 'Vocês atendem aos sábados?', 'texto', 'sem_resposta_ia', now() - interval '4 hours' FROM ml.contatos x WHERE x.id = k RETURNING id INTO e;
    IF c = 'pausada' THEN UPDATE ml.contatos SET pausado_em = now() WHERE id = k; ELSE UPDATE ml.contatos SET segurada_em = now() WHERE id = k; END IF;
    FOR i IN 1..4 LOOP
      ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.mensagem_id = e), 'chamou a IA com a conversa ' || c;
    END LOOP;
    ASSERT (SELECT estado = 'sem_resposta_ia' AND tentativas = 0 FROM ml.mensagens WHERE id = e), 'gastou a tentativa com a conversa ' || c;
    -- Solta, ela tem as 3 tentativas.
    UPDATE ml.contatos SET pausado_em = NULL, segurada_em = NULL WHERE id = k;
    FOR i IN 1..3 LOOP
      ASSERT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.mensagem_id = e), 'não tentou depois de solta: ' || c;
    END LOOP;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.mensagem_id = e), 'passou das 3';
  END LOOP;
END
$t$;
ROLLBACK;
