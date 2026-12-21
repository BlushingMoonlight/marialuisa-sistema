-- Teste: quem já recebeu mensagem a frio da Maria, em qualquer missão, nunca recebe outra (sql/176, DEC-391, trava 51).
-- A abertura enviada a um contato de uma lista marca o número no CRM (ml.crm_frio); outra lista, de outro negócio,
-- deixa o número de fora (ja_recebeu_a_frio), com pular_recusados e sem; a indicação e o lote da empresa também
-- (ml.nao_incomodar); a pessoa que o Jean nomeia entra (DEC-342); quem escreveu pelo site não conta. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; b jsonb; c jsonb;
  h1 text := encode(sha256('frio176a'::bytea), 'hex'); h2 text := encode(sha256('frio176b'::bytea), 'hex');
  hs text := encode(sha256('frio176s'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_outro', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  c := jsonb_build_object('tipo','empresa','nome','Clínica Inventada 176','numero','47 3456-' || '1761','numero_hmac',h1,
         'origem','pesquisa','origem_detalhe','busca de teste','base_legal','legítimo interesse');
  r := ml.comando_criar_missao(b, jsonb_build_array(c), 'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a primeira lista: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  -- 1. Na fila, ainda não recebeu; enviada, o número fica no CRM.
  ASSERT NOT ml.recebeu_frio(h1), 'marcou antes de sair';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND direcao = 'saida';
  ASSERT ml.recebeu_frio(h1), 'a abertura enviada não marcou o número';
  UPDATE ml.contatos SET ativo = false WHERE missao_id = m;
  -- 2. Outra lista, de outro negócio: fica de fora, sem e com pular_recusados.
  r := ml.comando_criar_missao(b || '{"negocio": "outro"}', jsonb_build_array(c), 'Oi, outra abertura.');
  ASSERT r->>'motivo' = 'contato_recusado' AND r->'recusas' @> '[{"posicao": 0, "motivo": "ja_recebeu_a_frio"}]', 'a lista chamou de novo: ' || r::text;
  r := ml.comando_criar_missao(b || '{"negocio": "outro", "pular_recusados": true}',
         jsonb_build_array(c, c || jsonb_build_object('nome', 'Clínica Nova 176', 'numero', '47 3456-' || '1762', 'numero_hmac', h2)), 'Oi, outra abertura.');
  ASSERT (r->>'ok')::boolean AND r->'pulados' @> '[{"posicao": 0, "motivo": "ja_recebeu_a_frio"}]', 'o lote não pulou: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint AND numero_hmac = h1), 'entrou de novo pelo lote';
  UPDATE ml.contatos SET ativo = false WHERE missao_id = (r->>'missao_id')::bigint;
  -- 3. A indicação e o lote da empresa (a ml.nao_incomodar), em qualquer negócio.
  ASSERT ml.nao_incomodar(h1, 'outro') AND ml.nao_incomodar(h1, NULL), 'a iniciativa dela chamaria de novo';
  -- 4. A pessoa que o Jean nomeia entra (DEC-342).
  r := ml.comando_criar_missao(b || '{"negocio": "outro"}', jsonb_build_array(c || '{"origem": "indicacao_jean", "origem_detalhe": "o Jean passou"}'), 'Oi, abertura da indicação.');  -- a primeira mensagem não cita o Jean (DEC-501)
  ASSERT (r->>'ok')::boolean, 'a missão do Jean recusou: ' || r::text;
  -- 5. Quem escreveu pelo site (a permanente) não conta como a frio.
  m := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca)
  VALUES (m, 'pessoa', 'Pessoa Inventada do Site 176', '55' || '0000176' || '063', hs, 'site', 'teste', 'teste', false, 'rxsync') RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, hs, 'saida', 'Resposta inventada.', 'enviada', now());
  ASSERT NOT ml.recebeu_frio(hs), 'a resposta ao site contou como a frio';
END
$t$;
ROLLBACK;
