-- Dados inventados. Teste: as prospecções antigas ganham a marca do negócio e o papel 4 (DEC-467, sql/225). Uma
-- prospecção da RXSync e uma da AVX montadas como antes da DEC-462 (marca jean, papel 1, na missão e no contato) são
-- corrigidas, com a contagem certa; a secretária, uma prospecção sem negócio de marca e um contato que já tem outra marca
-- não mudam; e rodar de novo não acha nada.
BEGIN;
DO $t$
DECLARE
  r jsonb; m_rx bigint; m_avx bigint; m_out bigint; s bigint; k_out bigint;
  h1 text := encode(sha256('p225a'::bytea), 'hex'); h2 text := encode(sha256('p225b'::bytea), 'hex');
  h3 text := encode(sha256('p225c'::bytea), 'hex'); h4 text := encode(sha256('p225d'::bytea), 'hex');
  b jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_avx', 'Manual de teste da AVX.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste da RXSync.', repeat('a', 40));
  INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
  VALUES ('avx.prospeccao', 'avx', 'a prospecção da AVX', true, true, 44)
  ON CONFLICT (nome) DO UPDATE SET ligado = true, construido = true, comando = NULL;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.tudo';

  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);

  -- A prospecção da RXSync e a da AVX, abertas e depois voltadas ao estado de antes da DEC-462 (marca jean, papel 1).
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0251','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção da RXSync não abriu: ' || r::text;
  m_rx := (r->>'missao_id')::bigint;
  r := ml.comando_criar_missao(b || jsonb_build_object('negocio','avx','em_nome_de','a AVX','roteiro','{"nicho": "Escritórios de arquitetura"}'::jsonb),
       jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Estúdio Exemplo','numero','47 3456-' || '0252','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção da AVX não abriu: ' || r::text;
  m_avx := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET marca = 'jean', papel_negocio = 1 WHERE id IN (m_rx, m_avx);
  UPDATE ml.contatos SET marca = 'jean', papel_negocio = 1 WHERE missao_id IN (m_rx, m_avx);
  -- Encerrada também entra.
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m_avx;

  -- Uma prospecção de outro negócio (nem RXSync nem AVX), com a marca jean: fica.
  r := ml.comando_criar_missao(b || jsonb_build_object('negocio','toada'),
       jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Academia Exemplo','numero','47 3456-' || '0253','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  IF (r->>'ok')::boolean THEN
    m_out := (r->>'missao_id')::bigint;
    UPDATE ml.missoes SET marca = 'jean', papel_negocio = 1 WHERE id = m_out;
    UPDATE ml.contatos SET marca = 'jean', papel_negocio = 1 WHERE missao_id = m_out;
  END IF;

  -- A secretária do Jean (marca jean, papel 1), com um contato: fica.
  r := ml.comando_criar_missao(jsonb_build_object('papel', 'secretaria', 'em_nome_de', 'o Jean', 'pode_dizer', '["trabalha com automação"]'::jsonb,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb), '[]', NULL);
  ASSERT (r->>'ok')::boolean, 'a secretária não ligou: ' || r::text;
  s := (r->>'missao_id')::bigint;
  r := ml.receber_e_atender(h4, h4, false, 'Oi, o Jean está?', 'texto', '{}', '11 98765-0254', 'Fulano Exemplo');
  ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = s), 'o teste precisa de um contato na secretária';
  ASSERT (SELECT marca = 'jean' AND papel_negocio = 1 FROM ml.missoes WHERE id = s), 'a secretária não nasceu jean';

  -- Um contato de prospecção da RXSync que já tem outra marca (o caso de uma passagem): não muda.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio, ativo)
  SELECT m_rx, 'empresa', 'Clínica Dois', encode(sha256('p225e'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', 'teste', 4, false
  RETURNING id INTO k_out;

  -- A correção.
  r := ml.corrigir_marca_das_prospeccoes();
  ASSERT (r->>'missoes')::int = 2, 'as missões que mudaram: ' || r::text;
  ASSERT (r->>'contatos')::int = 2, 'os contatos que mudaram: ' || r::text;
  ASSERT (SELECT marca = 'rxsync' AND papel_negocio = 4 FROM ml.missoes WHERE id = m_rx), 'a missão da RXSync';
  ASSERT (SELECT marca = 'avx' AND papel_negocio = 4 AND estado = 'encerrada' FROM ml.missoes WHERE id = m_avx), 'a missão da AVX';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = m_rx AND id <> k_out AND (marca <> 'rxsync' OR papel_negocio <> 4)), 'o contato da RXSync';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = m_avx AND (marca <> 'avx' OR papel_negocio <> 4)), 'o contato da AVX';
  ASSERT (SELECT marca = 'teste' AND papel_negocio = 4 FROM ml.contatos WHERE id = k_out), 'o contato com outra marca mudou';
  -- O que não é dela: a secretária e o outro negócio.
  ASSERT (SELECT marca = 'jean' AND papel_negocio = 1 FROM ml.missoes WHERE id = s), 'a secretária mudou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = s AND (marca <> 'jean' OR papel_negocio <> 1)), 'o contato da secretária mudou';
  IF m_out IS NOT NULL THEN
    ASSERT (SELECT marca = 'jean' AND papel_negocio = 1 FROM ml.missoes WHERE id = m_out), 'a prospecção de outro negócio mudou';
  END IF;
  -- Com a marca do negócio, o conhecimento da RXSync já pode ir à conversa (a ml.conhecimento_da_conversa não recusa
  -- mais pela marca jean nem pelo papel 1).
  ASSERT (SELECT papel_negocio IN (2, 3, 4) AND marca <> 'jean' FROM ml.contatos WHERE missao_id = m_rx AND id <> k_out LIMIT 1), 'o contato segue fora do conhecimento';

  -- Rodar de novo não acha nada.
  r := ml.corrigir_marca_das_prospeccoes();
  ASSERT (r->>'missoes')::int = 0 AND (r->>'contatos')::int = 0, 'a segunda rodada mudou algo: ' || r::text;
END
$t$;
ROLLBACK;
