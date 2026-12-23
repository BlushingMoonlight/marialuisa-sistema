-- Teste do sql/321 (DEC-577): o conhecimento com os textos aprovados e os fatos do negócio. O que passa fica na versão nova; o que não
-- passa recusa tudo, e a versão de antes segue valendo; sem os dois campos, igual a antes; e nada sai nem entra na fila. Dados inventados.
BEGIN;
DO $$
DECLARE
  c_chave text := encode(sha256(convert_to('chave-inventada-do-conhecimento-321', 'UTF8')), 'hex');
  c_base jsonb := jsonb_build_object('versao_modelo', 1, 'commit', 'abc1234', 'precos', '{"plano.mensal": 10}'::jsonb,
    'arquivo', E'# Conhecimento\n\n## As respostas\n### O que é?\n- id: R-001\n- resposta: Uma coisa inventada.\n');
  c_t jsonb := '{"id": "T-001", "momento": "cadastro_parado", "texto": "Oi [nome], custa {{preco:plano.mensal}} até [data]. Vamos?", "aprovado_em": "2026-12-22"}';
  r jsonb; k ml.conhecimento; x record; v_msgs bigint; v_atual bigint;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('teste', c_chave, '{conhecimento}', 'teste 321');
  SELECT count(*) INTO v_msgs FROM ml.mensagens;
  -- Sem os campos: como antes, e a resposta é a de sempre.
  r := ml.api_publicar_conhecimento(c_chave, c_base, 500);
  ASSERT r = '{"codigo": 200, "corpo": {"publicado": true, "respostas": 1}}', 'a publicação de sempre mudou: ' || r;
  SELECT * INTO k FROM ml.conhecimento WHERE marca = 'teste' AND atual;
  ASSERT k.textos IS NULL AND k.fatos IS NULL, 'apareceu texto que não veio';
  -- Com os dois: na mesma versão, byte a byte como vieram.
  r := ml.api_publicar_conhecimento(c_chave, c_base || jsonb_build_object('commit', 'abc1235', 'textos', jsonb_build_array(c_t), 'fatos', '{"site": "O site é exemplo.test", "preco": "Custa {{preco:plano.mensal}}"}'::jsonb), 500);
  ASSERT r->'corpo' = '{"publicado": true, "respostas": 1, "textos": 1, "fatos": 2}', 'a publicação com os textos: ' || r;
  SELECT * INTO k FROM ml.conhecimento WHERE marca = 'teste' AND atual;
  ASSERT k.commit_git = 'abc1235' AND k.textos->0->>'texto' = c_t->>'texto' AND k.fatos->>'site' = 'O site é exemplo.test', 'os textos não ficaram na versão';
  v_atual := k.id;
  -- O que não passa recusa tudo.
  FOR x IN SELECT * FROM (VALUES
    ('não é lista', '{"textos": {}}'::jsonb, '{"erro": "campo", "campo": "textos"}'::jsonb),
    ('vazio (null)', '{"textos": null}', '{"erro": "campo", "campo": "textos"}'),
    ('campo a mais', jsonb_build_object('textos', jsonb_build_array(c_t || '{"marca": "avx"}')), '{"erro": "campo", "campo": "textos"}'),
    ('campo a menos', jsonb_build_object('textos', jsonb_build_array(c_t - 'aprovado_em')), '{"erro": "campo", "campo": "textos"}'),
    ('id fora do formato', jsonb_build_object('textos', jsonb_build_array(c_t || '{"id": "1"}')), '{"erro": "campo", "campo": "textos"}'),
    ('momento repetido', jsonb_build_object('textos', jsonb_build_array(c_t, c_t || '{"id": "T-002"}')), '{"erro": "textos", "motivo": "repetido", "id": "T-002"}'),
    ('id repetido', jsonb_build_object('textos', jsonb_build_array(c_t, c_t || '{"momento": "outro"}')), '{"erro": "textos", "motivo": "repetido", "id": "T-001"}'),
    ('preço escrito', jsonb_build_object('textos', jsonb_build_array(c_t || '{"texto": "Custa R$ 10"}')), '{"erro": "textos", "motivo": "preco_ou_desconto_no_texto", "id": "T-001"}'),
    ('preço que não existe', jsonb_build_object('textos', jsonb_build_array(c_t || '{"texto": "Custa {{preco:outro}}"}')), '{"erro": "textos", "motivo": "marcador_sem_preco", "id": "T-001"}'),
    ('marcador que não existe', jsonb_build_object('textos', jsonb_build_array(c_t || '{"texto": "Oi [clinica]"}')), '{"erro": "textos", "motivo": "marcador", "id": "T-001"}'),
    ('marcador aberto', jsonb_build_object('textos', jsonb_build_array(c_t || '{"texto": "Oi {{nome}}"}')), '{"erro": "textos", "motivo": "marcador", "id": "T-001"}'),
    ('o Jean', jsonb_build_object('textos', jsonb_build_array(c_t || '{"texto": "Fale com o Jean"}')), '{"erro": "textos", "motivo": "cita_o_jean", "id": "T-001"}'),
    ('espaço na ponta', jsonb_build_object('textos', jsonb_build_array(c_t || '{"texto": "Oi "}')), '{"erro": "textos", "motivo": "formato", "id": "T-001"}'),
    ('dia que não existe', jsonb_build_object('textos', jsonb_build_array(c_t || '{"aprovado_em": "2026-02-30"}')), '{"erro": "textos", "motivo": "aprovado_em", "id": "T-001"}'),
    ('dia que não chegou', jsonb_build_object('textos', jsonb_build_array(c_t || '{"aprovado_em": "2999-01-01"}')), '{"erro": "textos", "motivo": "aprovado_em", "id": "T-001"}'),
    ('fato que não é texto', '{"fatos": {"site": 1}}', '{"erro": "campo", "campo": "fatos"}'),
    ('fatos em lista', '{"fatos": []}', '{"erro": "campo", "campo": "fatos"}'),
    ('fato com o nome da pessoa', '{"fatos": {"site": "Oi [nome]"}}', '{"erro": "fatos", "motivo": "marcador", "chave": "site"}'),
    ('fato com preço escrito', '{"fatos": {"preco": "R$ 10"}}', '{"erro": "fatos", "motivo": "preco_ou_desconto_no_texto", "chave": "preco"}')) v(nome, muda, espera) LOOP
    r := ml.api_publicar_conhecimento(c_chave, c_base || '{"commit": "abc1236"}' || x.muda, 500);
    ASSERT r = jsonb_build_object('codigo', 400, 'corpo', x.espera), x.nome || ': ' || r;
    ASSERT (SELECT id FROM ml.conhecimento WHERE marca = 'teste' AND atual) = v_atual, x.nome || ': a recusada trocou a versão';
  END LOOP;
  ASSERT (SELECT count(*) FROM ml.mensagens) = v_msgs, 'publicar pôs mensagem na fila';
END $$;
ROLLBACK;
