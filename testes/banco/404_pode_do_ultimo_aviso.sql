-- Teste: o "pode" vale só para o aviso que o Jean acabou de ler (sql/404, DEC-665, trava 29). A ordem que ela abriu num
-- aviso se confirma logo depois dele; depois de outro aviso ou de outra resposta dela, ela pergunta de novo, e o "pode" a
-- essa pergunta vale. O aviso por e-mail não conta. A ordem do Jean continua igual. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; o bigint; v_comando text;
BEGIN
  DELETE FROM ml.avisos; DELETE FROM ml.ultima_ao_jean;
  FOREACH v_comando IN ARRAY ARRAY['soltar_mensagem', 'aprovar_lote'] LOOP
    -- A ordem nasce um pouco antes do aviso dela sair (na transação do teste, o relógio não anda).
    INSERT INTO ml.ordens_pendentes (comando, campos, criada_em, expira_em)
    VALUES (v_comando, '{}', now() - interval '10 minutes', now() + interval '110 minutes') RETURNING id INTO o;
    INSERT INTO ml.avisos (evento, canal, enviado_em) VALUES ('mensagem_retida', 'whatsapp', now() - interval '10 minutes');
    INSERT INTO ml.avisos (evento, canal, enviado_em) VALUES ('recado', 'email', now() - interval '9 minutes');
    r := ml.confirmar_ultima_ordem(true);
    ASSERT (r->>'ok')::boolean, v_comando || ': o pode logo depois do aviso não valeu: ' || r::text;

    -- Outro aviso depois: pergunta de novo, e a ordem continua esperando.
    UPDATE ml.ordens_pendentes SET usada_em = NULL WHERE id = o;
    INSERT INTO ml.avisos (evento, canal, enviado_em) VALUES ('lead', 'whatsapp', now() - interval '5 minutes');
    r := ml.confirmar_ultima_ordem(true);
    ASSERT r->>'motivo' = 'perguntar_de_novo' AND r->>'comando' = v_comando, v_comando || ': o pode a outro aviso valeu: ' || r::text;
    ASSERT (SELECT usada_em IS NULL AND NOT descartada FROM ml.ordens_pendentes WHERE id = o), 'a ordem não ficou esperando';
    -- O "pode" à pergunta de novo vale.
    PERFORM ml.anotar_ao_jean(true);
    ASSERT (ml.confirmar_ultima_ordem(true)->>'ok')::boolean, v_comando || ': o pode à pergunta não valeu';

    -- Outra resposta dela depois do aviso: pergunta de novo.
    UPDATE ml.ordens_pendentes SET usada_em = NULL WHERE id = o;
    DELETE FROM ml.avisos WHERE evento = 'lead';
    PERFORM ml.anotar_ao_jean(false);
    ASSERT ml.confirmar_ultima_ordem(true)->>'motivo' = 'perguntar_de_novo', v_comando || ': o pode a outra resposta valeu';
    DELETE FROM ml.avisos; DELETE FROM ml.ultima_ao_jean;
  END LOOP;

  -- A ordem do Jean (15 minutos) continua igual: o sim forte vale mesmo depois de um aviso.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  INSERT INTO ml.avisos (evento, canal) VALUES ('lead', 'whatsapp'), ('recado', 'whatsapp');
  ASSERT (ml.confirmar_ultima_ordem(true)->>'ok')::boolean, 'a ordem do Jean mudou';
END
$t$;
ROLLBACK;
