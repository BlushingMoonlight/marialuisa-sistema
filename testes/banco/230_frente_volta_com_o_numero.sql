-- Teste: a frente freada só pelo número fora volta sozinha (sql/230; DEC-472, trava 61). O número cai e freia as
-- frentes; antes dos 10 minutos seguidos no ar, conferidos pelo 04, nada volta; depois, volta só a freada pelo
-- numero_fora numa queda de até 30 minutos, sem troca do número nem outro dono, com a missão que o freio pausou, e a
-- função devolve as frentes para o aviso; a freada pelos pedidos para
-- sair fica; a que já soma 3 pedidos para sair fica freada, agora pelos pedidos, e vai ao aviso do freio; a volta não
-- apaga a retomada_em; com o "parar tudo", nada volta; a conferência velha não solta; a queda longa, a troca
-- do número e outro dono ficam freados, com um aviso só. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; m2 bigint; f1 bigint; f2 bigint; k bigint; h text; n int;
  cerca jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  cerca := jsonb_build_object('frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"},
                                           {"negocio": "rxsync", "nicho": "clinicas", "cidade": "Vila Inventada"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'janela', '{"inicio": "00:00", "fim": "23:59"}'::jsonb);
  FOR n IN 1 .. 2 LOOP
    r := ml.comando_criar_missao(jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste ' || n,
           'publico','clínicas','em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
           'roteiro','{"nicho": "clínicas"}'::jsonb), (SELECT jsonb_agg(jsonb_build_object('tipo','empresa','nome','Clínica Teste ' || g,
             'numero','11 3456-' || '0' || (900 + 10 * n + g)::text,'numero_hmac',encode(sha256(('c230' || n || '-' || g)::bytea), 'hex'),'origem','pesquisa',
             'origem_detalhe','teste','base_legal','teste')) FROM generate_series(1, 4) g),
         'Boa tarde! Quem responde o WhatsApp da clínica à noite?');
    ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
    IF n = 1 THEN m := (r->>'missao_id')::bigint; ELSE m2 := (r->>'missao_id')::bigint; END IF;
  END LOOP;
  UPDATE ml.missoes SET da_empresa = true WHERE id IN (m, m2);
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca));
  ASSERT (r->>'ok')::boolean, 'ligar: ' || r::text;
  f1 := (SELECT id FROM ml.frentes WHERE cidade = 'Cidade Exemplo');
  f2 := (SELECT id FROM ml.frentes WHERE cidade = 'Vila Inventada');
  UPDATE ml.missoes SET frente_id = f1 WHERE id = m;
  UPDATE ml.missoes SET frente_id = f2 WHERE id = m2;
  PERFORM ml.ajustar_missoes_da_empresa();
  ASSERT (SELECT count(*) FROM ml.missoes WHERE id IN (m, m2) AND estado = 'em_andamento') = 2, 'as missões não andaram';

  -- O gatilho grava desde quando o número está no ar, e a queda apaga.
  ASSERT (SELECT numero_no_ar_desde IS NOT NULL FROM ml.estado_geral), 'sem a hora do número no ar';
  PERFORM ml.marcar_numero(false);
  ASSERT (SELECT numero_no_ar_desde IS NULL FROM ml.estado_geral), 'a queda não apagou a hora';
  ASSERT (SELECT count(*) FROM ml.frentes WHERE estado = 'freada' AND freio = 'numero_fora') = 2, 'o número fora não freou';
  ASSERT (SELECT count(*) FROM ml.missoes WHERE id IN (m, m2) AND estado = 'pausada' AND pausada_pela = 'freio') = 2, 'o freio não pausou as missões';
  -- Fora do ar, nada volta.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'voltou com o número fora';
  -- A frente 2 soma 3 pedidos para sair entre os contatos dela (o freio dela fica sendo o dos pedidos, na volta).
  FOR k IN SELECT id FROM ml.contatos WHERE missao_id = m2 ORDER BY id LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
    SELECT k, numero_hmac, 'saida', 'abertura de teste', 'enviada', now() FROM ml.contatos WHERE id = k;
  END LOOP;
  FOR h IN SELECT numero_hmac FROM ml.contatos WHERE missao_id = m2 ORDER BY id LIMIT 3 LOOP
    PERFORM ml.registrar_saida(h);
  END LOOP;
  ASSERT ml.pedidos_para_sair_da_frente(f2) >= 3, 'os pedidos para sair não contaram';
  ASSERT (SELECT freio FROM ml.frentes WHERE id = f2) = 'numero_fora', 'o freio da frente 2 mudou antes da volta';
  -- A frente freada antes pelos pedidos fica fora da conta (a 1 e a 2 só pelo número aqui).

  -- No teste, tudo roda na mesma transação (o mesmo now()): a queda fica 20 minutos para trás.
  UPDATE ml.frentes SET freada_em = now() - interval '20 minutes' WHERE id IN (f1, f2);
  -- O número volta: antes dos 10 minutos seguidos, nada volta.
  PERFORM ml.marcar_numero(true);
  ASSERT (SELECT numero_no_ar_desde IS NOT NULL FROM ml.estado_geral), 'a volta não gravou a hora';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'voltou antes dos 10 minutos';
  -- 9 minutos no ar: ainda não.
  UPDATE ml.estado_geral SET numero_no_ar_desde = now() - interval '9 minutes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'voltou com 9 minutos';
  -- 10 minutos, mas a última conferência foi antes deles: não (o 04 tem de conferir depois).
  UPDATE ml.estado_geral SET numero_no_ar_desde = now() - interval '12 minutes', numero_conferido_em = now() - interval '5 minutes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'voltou sem a conferência dos 10 minutos';
  -- A conferência velha (o 04 parado há mais de 15 minutos): não.
  UPDATE ml.estado_geral SET numero_no_ar_desde = now() - interval '40 minutes', numero_conferido_em = now() - interval '16 minutes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'voltou com a conferência velha';
  -- Com o "parar tudo", nada volta.
  UPDATE ml.estado_geral SET numero_no_ar_desde = now() - interval '11 minutes', numero_conferido_em = now(), parado = true;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'voltou com o parar tudo';
  UPDATE ml.estado_geral SET parado = false;
  UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL WHERE id;
  -- O gatilho não mexe na hora enquanto o número segue no ar (o 04 marca de novo a cada 5 minutos).
  UPDATE ml.estado_geral SET numero_no_ar_desde = now() - interval '11 minutes', numero_conferido_em = now() - interval '1 minute';
  PERFORM ml.marcar_numero(true);
  ASSERT (SELECT numero_no_ar_desde < now() - interval '10 minutes' FROM ml.estado_geral), 'a conferência de novo zerou a hora';

  -- 10 minutos seguidos, conferidos: a frente 1 volta, com a missão; a 2 fica, agora pelos pedidos para sair.
  SELECT jsonb_agg(to_jsonb(v)) INTO r FROM ml.frentes_voltam_com_o_numero() v;
  ASSERT jsonb_array_length(r) = 1 AND (r->0->>'frente_id')::bigint = f1 AND r->0->>'detalhe' = 'frentes ' || f1 AND r->0->>'evento' = 'frente_voltou', 'a volta: ' || COALESCE(r::text, 'nada');
  ASSERT (SELECT estado = 'ativa' AND freio IS NULL AND volta_sozinha_em IS NOT NULL AND retomada_em IS NULL FROM ml.frentes WHERE id = f1), 'a frente 1 não voltou';
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela IS NULL FROM ml.missoes WHERE id = m), 'a missão da frente 1 não voltou';
  ASSERT (SELECT estado = 'freada' AND freio = 'pedidos_para_sair' AND avisada_em IS NULL FROM ml.frentes WHERE id = f2), 'a frente 2 com os pedidos para sair voltou';
  ASSERT (SELECT estado = 'pausada' AND pausada_pela = 'freio' FROM ml.missoes WHERE id = m2), 'a missão da frente 2 voltou';
  ASSERT (SELECT detalhe FROM ml.freios_a_avisar() WHERE frente_id = f2) ~ '\(pedidos_para_sair\)$', 'o aviso do freio dos pedidos';
  -- Uma vez só: a segunda rodada não devolve nada.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'voltou duas vezes';

  -- A frente freada só pelos pedidos para sair nunca volta sozinha, nem com o número no ar.
  UPDATE ml.estado_geral SET numero_no_ar_desde = now() - interval '30 minutes', numero_conferido_em = now();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'a frente dos pedidos voltou sozinha';
  ASSERT (SELECT estado FROM ml.frentes WHERE id = f2) = 'freada', 'a frente dos pedidos saiu do freio';
  -- A frente que caiu depois da volta do número (outra queda) espera a nova volta.
  PERFORM ml.marcar_numero(false);
  PERFORM ml.marcar_numero(true);
  ASSERT (SELECT estado = 'freada' AND freio = 'numero_fora' FROM ml.frentes WHERE id = f1), 'a segunda queda não freou';
  -- A hora da volta é a de agora: a queda (com o mesmo now() do teste) não é anterior a ela, e nada volta.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'voltou logo depois da segunda queda';

  -- A queda longa (mais de 30 minutos): fica freada, e o Jean é avisado uma vez de que precisa do "retoma".
  UPDATE ml.frentes SET freada_em = now() - interval '61 minutes' WHERE id = f1;
  UPDATE ml.estado_geral SET numero_no_ar_desde = now() - interval '20 minutes', numero_conferido_em = now();
  SELECT jsonb_agg(to_jsonb(v)) INTO r FROM ml.frentes_voltam_com_o_numero() v;
  ASSERT jsonb_array_length(r) = 1 AND r->0->>'evento' = 'frente_nao_voltou' AND r->0->>'detalhe' = 'frentes ' || f1 || ' (queda_longa)',
         'a queda longa: ' || COALESCE(r::text, 'nada');
  ASSERT (SELECT estado = 'freada' AND freio = 'numero_fora' AND volta_negada_em IS NOT NULL FROM ml.frentes WHERE id = f1), 'a queda longa soltou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes_voltam_com_o_numero()), 'o aviso da queda longa saiu duas vezes';
  -- A queda de exatamente 30 minutos ainda é curta.
  UPDATE ml.frentes SET freada_em = now() - interval '50 minutes', volta_negada_em = NULL WHERE id = f1;
  SELECT jsonb_agg(to_jsonb(v)) INTO r FROM ml.frentes_voltam_com_o_numero() v;
  ASSERT r->0->>'evento' = 'frente_voltou', 'a queda de 30 minutos: ' || COALESCE(r::text, 'nada');

  -- A troca do número entre o freio e a volta: fica freada, com o aviso.
  PERFORM ml.marcar_numero(false);
  UPDATE ml.frentes SET freada_em = now() - interval '25 minutes' WHERE id = f1;
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET numero_no_ar_desde = now() - interval '20 minutes', numero_conferido_em = now();
  INSERT INTO ml.trocas_de_numero (de, para, estado, pedida_em, acabou_em) VALUES ('principal', 'reserva', 'falhou', now() - interval '24 minutes', now() - interval '23 minutes');
  SELECT jsonb_agg(to_jsonb(v)) INTO r FROM ml.frentes_voltam_com_o_numero() v;
  ASSERT jsonb_array_length(r) = 1 AND r->0->>'detalhe' = 'frentes ' || f1 || ' (numero_trocado)', 'a troca: ' || COALESCE(r::text, 'nada');
  ASSERT (SELECT estado FROM ml.frentes WHERE id = f1) = 'freada', 'a troca soltou';
  DELETE FROM ml.trocas_de_numero;

  -- Outro dono do número na volta: fica freada; o mesmo dono, volta.
  UPDATE ml.estado_geral SET dono_hmac = 'dono-de-teste-a';
  UPDATE ml.frentes SET freada_em = now() - interval '26 minutes', volta_negada_em = NULL WHERE id = f1;
  ASSERT (SELECT dono_na_freada FROM ml.frentes WHERE id = f1) = 'dono-de-teste-a', 'o gatilho não guardou o dono';
  UPDATE ml.estado_geral SET dono_hmac = 'dono-de-teste-b';
  SELECT jsonb_agg(to_jsonb(v)) INTO r FROM ml.frentes_voltam_com_o_numero() v;
  ASSERT r->0->>'detalhe' = 'frentes ' || f1 || ' (numero_trocado)', 'outro dono: ' || COALESCE(r::text, 'nada');
  UPDATE ml.estado_geral SET dono_hmac = 'dono-de-teste-a';
  UPDATE ml.frentes SET volta_negada_em = NULL WHERE id = f1;
  SELECT jsonb_agg(to_jsonb(v)) INTO r FROM ml.frentes_voltam_com_o_numero() v;
  ASSERT r->0->>'evento' = 'frente_voltou' AND (SELECT estado FROM ml.frentes WHERE id = f1) = 'ativa', 'o mesmo dono: ' || COALESCE(r::text, 'nada');
END
$t$;
ROLLBACK;
