-- Teste: o aviso ao WhatsApp do Jean a cada uso da "Proteger" do Projeto (DEC-416; travas 76 e 116). Dados inventados.
-- Publica o catálogo de verdade (manuais/ordens.json).
\set cat `cat manuais/ordens.json`
BEGIN;
SELECT ml.publicar_manual('ordens', :'cat', repeat('a', 40));
DO $t$
DECLARE r jsonb; pr bigint; i integer; d text[]; m text[];
BEGIN
  DELETE FROM ml.ordens_diretas;
  DELETE FROM ml.avisos_da_protecao;
  UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospecção inventada do teste 192, a proteger.', 'teste', 'RXSync', false) RETURNING id INTO pr;
  -- Desligadas as ordens diretas, a recusa também avisa.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.ordens_diretas';
  r := ml.proteger_pelo_projeto('parar_tudo', '{}', 'para tudo');
  ASSERT r->>'motivo' = 'desligado' AND (r->>'aviso_ao_jean')::boolean, 'a recusa desligada não avisou: ' || r::text;
  ASSERT (SELECT resultado || ' ' || item || ' ' || motivo FROM ml.avisos_da_protecao ORDER BY id DESC LIMIT 1) = 'recusado parar_tudo desligado', 'o aviso da recusa desligada';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.ordens_diretas';
  -- O feito: a missão pelo número, sem a frase.
  r := ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'pausa a missão, frase do Jean 9999');
  ASSERT (r->>'ok')::boolean AND (r->>'aviso_ao_jean')::boolean, 'o pausar não avisou: ' || r::text;
  ASSERT (SELECT estado FROM ml.missoes WHERE id = pr) = 'pausada', 'a missão não pausou';
  ASSERT (SELECT row(resultado, item, missao_id, motivo IS NULL) FROM ml.avisos_da_protecao ORDER BY id DESC LIMIT 1)
    = row('feito'::text, 'pausar_missao'::text, pr, true), 'o aviso do pausar';
  -- O já assim também avisa.
  ASSERT ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x')->>'motivo' = 'ja_esta', 'pausou a pausada';
  ASSERT (SELECT resultado FROM ml.avisos_da_protecao ORDER BY id DESC LIMIT 1) = 'ja_esta', 'o aviso do já assim';
  -- A recusa: o item fora vira "outro"; a função só pelo nome que existe; a missão só a que existe.
  ASSERT ml.proteger_pelo_projeto('aprovar_lote', '{"lote_id": 1}', 'x')->>'motivo' = 'nao_so_protege', 'aprovou um lote';
  ASSERT (SELECT item || ' ' || motivo FROM ml.avisos_da_protecao ORDER BY id DESC LIMIT 1) = 'outro nao_so_protege', 'o item fora';
  ASSERT ml.proteger_pelo_projeto('desligar_touch_point', '{"nome": "geral.avisos_de_negocio"}', 'x')->>'motivo' = 'pede_o_pode', 'desligou os avisos ao Jean';
  ASSERT (SELECT nome FROM ml.avisos_da_protecao ORDER BY id DESC LIMIT 1) = 'geral.avisos_de_negocio', 'a função que existe';
  PERFORM ml.proteger_pelo_projeto('desligar_touch_point', '{"nome": "Oi, me liga no 11 90000-0000"}', 'x');
  ASSERT (SELECT nome IS NULL FROM ml.avisos_da_protecao ORDER BY id DESC LIMIT 1), 'o texto entrou como função';
  PERFORM ml.proteger_pelo_projeto('pausar_missao', '{"missao_id": 999999999}', 'x');
  ASSERT (SELECT missao_id IS NULL AND motivo = 'nao_achei' FROM ml.avisos_da_protecao ORDER BY id DESC LIMIT 1), 'a missão que não existe';
  -- O 32 lê só os códigos, a hora e a função, até 10, uma vez; nunca a frase.
  -- Desde o sql/193 (DEC-417), a rodada vira um aviso só: as partes vão separadas por " - ", e a missão só vai com uma.
  SELECT string_to_array(substr(a.detalhe, 10), ' - '), ARRAY[a.missao] INTO d, m FROM ml.protecoes_da_rodada() a;
  ASSERT cardinality(d) = 7 AND m[1] = '', 'os avisos: ' || array_to_string(d, ' | ');
  FOR i IN 1..cardinality(d) LOOP d[i] := 'protecao ' || d[i]; END LOOP;
  FOR i IN 1..cardinality(d) LOOP
    ASSERT d[i] ~ '^protecao (feito|ja_esta|recusado) (pausar_missao|parar_tudo|desligar_touch_point|outro) [0-9]{2}:[0-9]{2}( [a-z]{2,20}\.[a-z_]{2,40})?( \([a-z_]{1,40}\))?$', 'o detalhe fora do formato: ' || d[i];
    ASSERT d[i] !~* '\m(jean|frase|9999|oi)\M', 'o detalhe levou texto: ' || d[i];
  END LOOP;
  ASSERT d[2] ~ '^protecao feito pausar_missao [0-9]{2}:[0-9]{2}$', 'o detalhe do pausar: ' || d[2];
  ASSERT d[4] ~ ' \(nao_so_protege\)$', 'o detalhe da recusa: ' || d[4];
  ASSERT d[5] ~ ' geral\.avisos_de_negocio \(pede_o_pode\)$', 'o detalhe com a função: ' || d[5];
  ASSERT NOT EXISTS (SELECT 1 FROM ml.protecoes_da_rodada()), 'avisou duas vezes';
  -- O canal: o WhatsApp do Jean com o número no ar (não é alarme do sistema nem técnico, trava 83).
  ASSERT NOT ml.aviso_do_sistema('protecao', d[2]) AND NOT ml.aviso_e_tecnico('protecao'), 'a proteção virou alarme';
  ASSERT ml.canal_do_aviso('protecao', d[2]) = ml.canal_do_aviso(), 'o canal da proteção';
  ASSERT ml.aviso_vai_agora('protecao', pr), 'a preferência da missão segurou o aviso';
  -- A recusa e o já assim avisam até 20 por hora; depois, a linha "limite" da hora conta (DEC-417); o feito continua
  -- avisando (ele já tem o limite de 20 por hora).
  FOR i IN 1..20 LOOP INSERT INTO ml.avisos_da_protecao (item, resultado, motivo) VALUES ('outro', 'recusado', 'nao_so_protege'); END LOOP;
  r := ml.proteger_pelo_projeto('retomar_missao', jsonb_build_object('missao_id', pr), 'x');
  ASSERT r->>'motivo' = 'nao_so_protege' AND (SELECT resultado FROM ml.avisos_da_protecao ORDER BY id DESC LIMIT 1) = 'limite', 'a 21ª recusa da hora';
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = pr;
  r := ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x');
  ASSERT (r->>'ok')::boolean AND (r->>'aviso_ao_jean')::boolean, 'o feito depois das recusas não avisou';
  -- O aviso que falha nunca desfaz a proteção.
  ALTER TABLE ml.avisos_da_protecao ADD CONSTRAINT teste_192_falha CHECK (false) NOT VALID;
  r := ml.proteger_pelo_projeto('parar_tudo', '{}', 'para tudo');
  ASSERT (r->>'ok')::boolean AND NOT (r->>'aviso_ao_jean')::boolean, 'a falha do aviso: ' || r::text;
  ASSERT (SELECT parado FROM ml.estado_geral WHERE id), 'a falha do aviso desfez o parar tudo';
  ALTER TABLE ml.avisos_da_protecao DROP CONSTRAINT teste_192_falha;
  -- Com mais de 30 dias, sai.
  INSERT INTO ml.avisos_da_protecao (item, resultado, criada_em, avisado_em) VALUES ('parar_tudo', 'feito', now() - interval '31 days', now() - interval '31 days');
  PERFORM ml.protecoes_da_rodada();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avisos_da_protecao WHERE criada_em < now() - interval '30 days'), 'o aviso velho ficou';
END
$t$;
ROLLBACK;
