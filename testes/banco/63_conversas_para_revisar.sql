-- Teste: a "Ler estado" traz as conversas dos últimos 6 meses para a revisão no Projeto (DEC-198): o número interno,
-- a missão, as datas e as contagens, sem o texto, o nome nem o número; a mensagem retida não conta como enviada; o
-- contato esquecido fica de fora. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; c jsonb; b jsonb;
  h1 text := encode(sha256('i63a'::bytea), 'hex'); h2 text := encode(sha256('i63b'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Revisão de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"inicio":"00:00","fim":"23:59"}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 0}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Revisada','numero','47 3456-' || '0971','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Esquecida','numero','47 3456-' || '0972','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '2 days', criada_em = now() - interval '2 days'
    WHERE contato_id IN (k, k2) AND direcao = 'saida';
  PERFORM ml.receber_mensagem(h1, h1, false, 'Uma resposta inventada', 'texto', '{}');
  PERFORM ml.receber_mensagem(h2, h2, false, 'Outra resposta inventada', 'texto', '{}');
  -- Uma retida não conta como enviada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'retida de teste', 'retida');
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k2;

  c := (SELECT x FROM jsonb_array_elements(ml.ler_estado()->'conversas') x WHERE (x->>'contato_id')::bigint = k);
  ASSERT c IS NOT NULL, 'a conversa não veio';
  ASSERT (c->>'missao_id')::bigint = m AND c->>'papel' = 'prospeccao' AND c->>'negocio' = 'exemplo', 'a missão: ' || c::text;
  ASSERT (c->>'recebidas')::int = 1 AND (c->>'enviadas')::int = 1, 'as contagens: ' || c::text;
  ASSERT (c->>'primeira_em')::timestamptz < (c->>'ultima_em')::timestamptz, 'as datas: ' || c::text;
  ASSERT NOT (c ? 'texto') AND NOT (c ? 'nome') AND NOT (c ? 'numero') AND NOT (c ? 'final_numero'), 'veio dado da conversa: ' || c::text;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.ler_estado()->'conversas') x WHERE (x->>'contato_id')::bigint = k2),
    'o esquecido veio';
  ASSERT ml.ler_estado()::text NOT LIKE '%resposta inventada%', 'o texto foi ao estado';
END
$t$;
ROLLBACK;
