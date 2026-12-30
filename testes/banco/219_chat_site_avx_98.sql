-- Dados inventados. Teste: o que o workflow 98 pede ao banco (sql/219, DEC-459; travas 136 e 137): a conferência de
-- saída do chat passa a fala comum com o nome da AVX, segura o Jean, outra marca e o telefone ou o e-mail fora do
-- arquivo da AVX (o do arquivo passa); o contexto sai sem o telefone e o e-mail; o conhecimento da AVX só com o
-- avx.conhecimento ligado; o chat_site_teto é técnico e se dá por resolvido em 7 dias.
BEGIN;
DO $t$
DECLARE r jsonb; cv uuid := gen_random_uuid();
BEGIN
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'avx';
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas)
  VALUES ('avx', 'abcdef1', E'# AVX\nContato: equipe@exemplo.invalido, telefone (11) 4000-0000.\nA casa que age.', '{}'::jsonb, 0);

  -- 1. A fala comum, com o nome da AVX, passa.
  r := ml.chat_site_conferir_saida(cv, 'Oi, eu sou a Maria, da AVX. Como posso ajudar com a sua casa?');
  ASSERT (r->>'ok')::boolean, 'a fala com o nome da AVX foi segurada: ' || r::text;
  -- 2. O Jean segura.
  r := ml.chat_site_conferir_saida(cv, 'Se preferir, fala com o Jean.');
  ASSERT NOT (r->>'ok')::boolean AND r->'problemas' ? 'cita_o_jean', 'o Jean passou: ' || r::text;
  -- 3. Outra marca segura.
  r := ml.chat_site_conferir_saida(cv, 'A RXSync também pode ajudar.');
  ASSERT NOT (r->>'ok')::boolean AND r->'problemas' ? 'outra_marca', 'outra marca passou: ' || r::text;
  -- 4. O telefone e o e-mail fora do arquivo seguram; os do arquivo passam.
  r := ml.chat_site_conferir_saida(cv, 'Ligue para (47) 99999-1234.');
  ASSERT NOT (r->>'ok')::boolean AND r->'problemas' ? 'contato_fora_do_arquivo', 'o telefone fora do arquivo passou: ' || r::text;
  r := ml.chat_site_conferir_saida(cv, 'Escreva para fulano@exemplo.com.');
  ASSERT NOT (r->>'ok')::boolean AND r->'problemas' ? 'contato_fora_do_arquivo', 'o e-mail fora do arquivo passou: ' || r::text;
  r := ml.chat_site_conferir_saida(cv, 'O contato da equipe é equipe@exemplo.invalido ou (11) 4000-0000.');
  ASSERT NOT COALESCE(r->'problemas' ? 'contato_fora_do_arquivo', false), 'o contato do arquivo foi segurado: ' || r::text;

  -- 5. O contexto sai sem o telefone e o e-mail; o resto fica igual.
  r := ml.chat_site_limpar_contexto('{"ambientes": ["Sala"], "itens": ["Cortina", "liga 47 99999 1234 ou fulano@exemplo.com"], "comodos": [{"id": "sala", "luz": 40}]}'::jsonb);
  ASSERT r->'ambientes' = '["Sala"]'::jsonb AND r#>>'{comodos,0,luz}' = '40', 'o contexto mudou o que não é contato: ' || r::text;
  ASSERT r#>>'{itens,1}' !~ '[0-9]{4}' AND r#>>'{itens,1}' !~ '@' AND r#>>'{itens,1}' LIKE '%[contato recebido]%', 'o contato ficou no contexto: ' || r::text;
  ASSERT ml.chat_site_limpar_contexto(NULL) IS NULL, 'o contexto vazio virou algo';

  -- 6. O conhecimento só com o avx.conhecimento ligado; o manual só no modo maria.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.conhecimento';
  ASSERT ml.chat_site_ia('maria') IS NULL, 'o conhecimento saiu desligado';
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'avx.conhecimento';
  r := ml.chat_site_ia('mordomo');
  ASSERT r->>'conhecimento' LIKE '%A casa que age.%' AND r->>'manual' IS NULL, 'o mordomo: ' || r::text;
  ASSERT ml.chat_site_ia('outro') IS NULL, 'outro modo recebeu o conhecimento';

  -- 7. O aviso do teto do chat é técnico e se dá por resolvido em 7 dias.
  ASSERT ml.aviso_e_tecnico('chat_site_teto') AND ml.aviso_do_sistema('chat_site_teto', 'dia'), 'o chat_site_teto não é técnico';
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.avisos_de_negocio';
  ASSERT ml.desviar_tecnico('chat_site_teto', 'dia'), 'o chat_site_teto não foi ao registro técnico';
  UPDATE ml.registro_tecnico SET ultima_em = now() - interval '8 days' WHERE evento = 'chat_site_teto';
  PERFORM ml.desviar_tecnico('audio_sem_arquivo', '');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE evento = 'chat_site_teto' AND resolvido_em IS NULL), 'o teto antigo não se resolveu';
END
$t$;
ROLLBACK;
