-- Teste: a missão permanente nunca deixa um lead do site sem resposta (sql/152, DEC-365). Dados inventados.
-- A permanente encerrada (o caso do ensaio, a missão 18 de produção, de antes da DEC-387, quando o "esquecer" do último
-- contato a encerrava); o lead que chega depois reabre a permanente, entra ativo, e a vez dele sai já; a vez aberta do lead antigo, que entrou com a missão
-- encerrada, acaba na reabertura, sem sair. A pausada pelo Jean continua pausada.
BEGIN;
DO $t$
DECLARE
  r jsonb; x record; mp bigint; k0 bigint; k1 bigint; n integer;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-152', 'UTF8')), 'hex');
  tel0 text := '5511934' || '152' || '000'; tel1 text := '5511934' || '152' || '001'; tel2 text := '5511934' || '152' || '002';
  h0 text := encode(sha256('lead152z'::bytea), 'hex'); h1 text := encode(sha256('lead152a'::bytea), 'hex');
  h2 text := encode(sha256('lead152b'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true
  WHERE nome IN ('rxsync.tudo', 'rxsync.ficha', 'rxsync.demonstracao', 'rxsync.retomada');
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;

  -- 1. O primeiro lead entra na permanente e é esquecido a pedido: a permanente fica sem ninguém e encerra.
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '7a7e1c2a-9d1f-4c55-8c1e-000000152000',
         'tipo', 'formulario.enviado', 'ocorrido_em', agora, 'ref_externa', 'DEM-152-0',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada Esquecida', 'telefone', tel0),
         'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/demonstracao.html'),
         'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora)), 400, h0);
  ASSERT r->>'codigo' = '202', 'o primeiro evento: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k0 FROM ml.contatos WHERE numero_hmac = h0 AND missao_id = mp;
  ASSERT k0 IS NOT NULL, 'o primeiro lead não entrou na permanente';
  PERFORM ml.api_esquecer_pessoa('rxsync', 'DEM-152-0', h0);
  -- Desde a DEC-387 o esquecer não encerra mais a permanente; a encerrada de antes (a de produção) vem à mão.
  ASSERT (SELECT estado FROM ml.missoes WHERE id = mp) = 'em_andamento', 'o esquecer do último contato encerrou a permanente (DEC-387)';
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = mp;

  -- Um lead antigo que entrou com a missão encerrada (o caso dos 5 de produção): inativo, com a vez aberta.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca)
  VALUES (mp, 'pessoa', 'Pessoa Inventada Antiga', tel2, h2, 'site', 'Inventada', 'Inventada', 'a_contatar', false, 'rxsync') RETURNING id INTO k0;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, proximo_em)
  VALUES (k0, 'rxsync', 'formulario.enviado', now() - interval '1 day', now() - interval '1 day', 'ativa', now() - interval '1 day');

  -- 2. O lead que chega depois reabre a permanente, entra ativo, e a vez sai já.
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '7a7e1c2a-9d1f-4c55-8c1e-000000152001',
         'tipo', 'formulario.enviado', 'ocorrido_em', agora, 'ref_externa', 'DEM-152-1',
         'pessoa', jsonb_build_object('nome', 'Pessoa Inventada da Demonstração', 'telefone', tel1),
         'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/demonstracao.html'),
         'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora)), 400, h1);
  ASSERT r->>'codigo' = '202', 'o segundo evento: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT estado = 'em_andamento' AND encerrada_em IS NULL FROM ml.missoes WHERE id = mp), 'a permanente não reabriu';
  ASSERT (SELECT count(*) FROM ml.missoes WHERE marca = 'rxsync' AND permanente) = 1, 'nasceu outra permanente';
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1 AND marca = 'rxsync';
  ASSERT (SELECT missao_id = mp AND ativo FROM ml.contatos WHERE id = k1), 'o lead novo não entrou ativo na permanente';
  n := 0;
  FOR x IN SELECT * FROM ml.retomadas_a_fazer(5) LOOP
    IF x.acao = 'contato' AND x.contato_id = k1 THEN n := n + 1; END IF;
  END LOOP;
  ASSERT n = 1, 'a vez do lead novo não saiu';
  -- O antigo não recebe a vez atrasada: ela acabou na reabertura, e nada sai para ele.
  ASSERT (SELECT estado = 'parada' AND motivo = 'desligada' FROM ml.retomadas WHERE contato_id = k0), 'a vez do lead antigo continuou aberta';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.contato_id = k0), 'a vez do lead antigo saiu';

  -- 3. A pausada pelo Jean continua pausada: a função só reabre a encerrada.
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = mp;
  ASSERT ml.missao_permanente('rxsync') = mp AND (SELECT estado FROM ml.missoes WHERE id = mp) = 'pausada', 'a pausada pelo Jean reabriu';
END
$t$;
ROLLBACK;
