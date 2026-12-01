-- Teste: o opt-out na hora e para sempre (trava 1), também no grupo (trava 21). Dados inventados.
BEGIN;
DO $t$
DECLARE
  hx text := encode(sha256(convert_to('sair1', 'UTF8')), 'hex');
  hg text := encode(sha256(convert_to('grupo1', 'UTF8')), 'hex');
  r jsonb; m bigint; k bigint; g bigint; msg bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','P','numero','11 98765-0001','numero_hmac',hx,'origem','indicacao_jean','origem_detalhe','o Jean','base_legal','b'),
                          jsonb_build_object('tipo','grupo','nome','G','numero','120363000000000001@g.us','numero_hmac',hg,'origem','convite_jean','origem_detalhe','o Jean','base_legal','b')));
  ASSERT (r->>'ok')::boolean, r::text;
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = hx; SELECT id INTO g FROM ml.contatos WHERE numero_hmac = hg;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (g, hg, 'saida', 'Oi grupo', 'na_fila') RETURNING id INTO msg;
  -- A pessoa pede para sair dentro do grupo: bloqueio dela e o grupo para.
  PERFORM ml.registrar_saida(hx, g);
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = hx), 'bloqueio não gravado';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = g) = 'saiu', 'o grupo não parou';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = msg) = 'descartada', 'a mensagem ao grupo não foi descartada';
  -- Em qualquer missão nova, o número é recusado.
  r := ml.criar_missao('{"objetivo":"o2","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','P','numero','11 98765-0001','numero_hmac',hx,'origem','indicacao_jean','origem_detalhe','o Jean','base_legal','b')));
  ASSERT r->'recusas'->0->>'motivo' = 'bloqueado', 'bloqueado aceito em missão nova: ' || r::text;
  -- A confirmação do opt-out: só com o número no ar e sem o parar tudo (trava 13).
  ASSERT ml.pode_confirmar_saida(), 'confirmação recusada com tudo certo';
  PERFORM ml.marcar_numero(false);
  ASSERT NOT ml.pode_confirmar_saida(), 'confirmação com o número fora';
END
$t$;
ROLLBACK;
