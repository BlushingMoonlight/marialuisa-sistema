-- Teste: os números que ela não responde (trava 28). Dados inventados.
BEGIN;
DO $t$
DECLARE
  hx text := encode(sha256(convert_to('nr1', 'UTF8')), 'hex');
  hj text := encode(sha256(convert_to('jean', 'UTF8')), 'hex');
  r jsonb;
BEGIN
  r := ml.mudar_nao_responder('incluir', hx, '0001', 'teste', '');
  ASSERT r->>'motivo' = 'sem_numero_do_jean', 'sem o HMAC do Jean, aceitou';
  r := ml.mudar_nao_responder('incluir', hj, '0002', 'teste', hj);
  ASSERT r->>'motivo' = 'numero_do_jean', 'o número do Jean entrou na lista';
  r := ml.mudar_nao_responder('incluir', hx, '0001', 'fornecedor antigo', hj);
  ASSERT (r->>'ok')::boolean, r::text;
  ASSERT ml.registrar_ignorado(hx) AND ml.registrar_ignorado(hx), 'não reconheceu o número da lista';
  ASSERT (SELECT mensagens_ignoradas FROM ml.nao_responder WHERE numero_hmac = hx) = 2, 'contagem errada';
  ASSERT NOT ml.registrar_ignorado(hj), 'número fora da lista reconhecido';
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','X','numero','11 3456-0001','numero_hmac',hx,'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  ASSERT r->'recusas'->0->>'motivo' = 'nao_responder', 'missão aceitou número da lista';
  -- Tirou da lista: volta ao normal, menos se houver bloqueio.
  INSERT INTO ml.bloqueios VALUES (hx);
  r := ml.mudar_nao_responder('tirar', hx, NULL, NULL, hj);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.nao_responder WHERE numero_hmac = hx), 'não tirou';
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','X','numero','11 3456-0001','numero_hmac',hx,'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  ASSERT r->'recusas'->0->>'motivo' = 'bloqueado', 'o bloqueio não valeu depois de tirar da lista';
END
$t$;
ROLLBACK;
