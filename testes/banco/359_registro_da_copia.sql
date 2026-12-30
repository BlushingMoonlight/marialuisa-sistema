-- Dados inventados. Teste do sql/359 e do sql/360 (DEC-624, DEC-625; travas 1, 43, 83 e 167): sem o contêiner, silêncio; o atraso, a parada, a prova que falhou e a
-- volta avisam uma vez cada, só de dia; a lista de quem saiu; o segundo "esquecer" com a data nova; e a volta que só roda no banco dela.
BEGIN;
CREATE FUNCTION pg_temp.avisos(p_ev text) RETURNS bigint LANGUAGE sql AS $f$ SELECT count(*) FROM ml.falhas_a_avisar WHERE evento = p_ev $f$;
DO $t$
DECLARE dia timestamptz := ((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '10:00') AT TIME ZONE 'America/Sao_Paulo'; h text := encode(sha256('t359'::bytea), 'hex');
  noite timestamptz := dia + interval '12 hours'; v jsonb;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  DELETE FROM ml.alarmes; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.copia_banco;
  -- 1) A casa de hoje: sem o contêiner, nada.
  PERFORM ml.vigiar_e_por_na_fila(); PERFORM ml.vigiar_copia(dia + interval '90 days');
  ASSERT ml.copia_problema(dia + interval '90 days') IS NULL AND pg_temp.avisos('copia_com_problema') = 0, 'avisou sem o contêiner';
  -- 2) O contêiner rodou e a primeira cópia ainda não existe: nada.
  PERFORM ml.copia_registrar('sinal'); PERFORM ml.copia_registrar('falha', 'espaco');
  PERFORM ml.vigiar_copia(dia + interval '5 days');
  ASSERT pg_temp.avisos('copia_com_problema') = 0, 'avisou antes da primeira cópia';
  -- 3) Boa e provada: em dia.
  PERFORM ml.copia_registrar('boa'); PERFORM ml.copia_registrar('prova_boa');
  ASSERT (SELECT falha = '' AND copia_em IS NOT NULL AND prova_em IS NOT NULL AND prova_falha_em IS NULL FROM ml.copia_banco), 'o registro da boa';
  ASSERT ml.copia_problema() IS NULL, 'em dia, e disse que não';
  -- 4) Atrasada, com o motivo: uma vez, e de noite espera.
  UPDATE ml.copia_banco SET sinal_em = noite, copia_em = noite - interval '61 hours', falha = 'espaco';
  PERFORM ml.vigiar_copia(noite); ASSERT pg_temp.avisos('copia_com_problema') = 0, 'acordou o Jean';
  UPDATE ml.copia_banco SET sinal_em = dia, copia_em = dia - interval '61 hours';
  ASSERT ml.copia_problema(dia) ~ '^atrasada [0-9]{4} [0-9]{4} espaco$', 'o atraso: ' || COALESCE(ml.copia_problema(dia), 'nulo');
  PERFORM ml.vigiar_copia(dia); PERFORM ml.vigiar_copia(dia + interval '1 hour');
  ASSERT pg_temp.avisos('copia_com_problema') = 1, 'o aviso do atraso não foi um só';
  ASSERT (SELECT x.chave = 'copia' FROM ml.falhas_a_avisar x WHERE x.evento = 'copia_com_problema'), 'a chave';
  -- 5) A volta, uma vez, porque o aviso do atraso já tinha começado a sair (DEC-626).
  ASSERT EXISTS (SELECT 1 FROM ml.avisos_da_rodada()), 'o aviso do atraso não saiu';
  UPDATE ml.copia_banco SET sinal_em = dia, copia_em = dia, falha = '';
  PERFORM ml.vigiar_copia(dia); PERFORM ml.vigiar_copia(dia);
  ASSERT pg_temp.avisos('copia_em_dia') = 1, 'a volta não foi uma só';
  -- 6) A prova que falhou, desde a primeira vez; e o contêiner parado.
  PERFORM ml.copia_registrar('prova_falha'); UPDATE ml.copia_banco SET prova_falha_em = dia - interval '1 day';
  PERFORM ml.copia_registrar('prova_falha'); UPDATE ml.copia_banco SET sinal_em = dia, copia_em = dia;
  ASSERT (SELECT prova_falha_em = dia - interval '1 day' FROM ml.copia_banco) AND ml.copia_problema(dia) LIKE 'prova %', 'a prova';
  PERFORM ml.vigiar_copia(dia); ASSERT pg_temp.avisos('copia_com_problema') = 2, 'a prova que falhou não avisou';
  ASSERT ml.copia_problema(dia + interval '7 hours') LIKE 'parou %', 'o contêiner parado';
  BEGIN PERFORM ml.copia_registrar('outra'); RAISE EXCEPTION 'aceitou'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM LIKE '%fase desconhecida', SQLERRM; END;
  BEGIN PERFORM ml.copia_registrar('falha', 'texto livre'); ASSERT false, 'aceitou um texto livre'; EXCEPTION WHEN check_violation THEN NULL; END;
  -- 7) A lista de quem saiu, e o segundo "esquecer" com a data nova.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h);
  INSERT INTO ml.esquecidos (numero_hmac, em) VALUES (h, now() - interval '90 days');
  INSERT INTO ml.esquecidos (numero_hmac) VALUES (h) ON CONFLICT DO NOTHING;
  ASSERT (SELECT em = now() FROM ml.esquecidos WHERE numero_hmac = h AND marca = 'todas'), 'o segundo esquecer ficou com a data velha';
  v := ml.copia_saidas();
  ASSERT v->'bloqueios' @> jsonb_build_array(jsonb_build_object('numero_hmac', h)) AND v->'esquecidos' @> jsonb_build_array(jsonb_build_object('numero_hmac', h))
    AND v ? 'nao_responder' AND v ? 'sem_interesse', 'a lista';
  -- 8) No banco de verdade, a volta recusa e nada muda.
  BEGIN PERFORM ml.copia_voltar(v, now()); RAISE EXCEPTION 'rodou'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM LIKE '%só roda no banco de uma volta', SQLERRM; END;
  ASSERT NOT (SELECT parado FROM ml.estado_geral WHERE id), 'ligou o parar tudo no banco de verdade';
END
$t$;
ROLLBACK;
