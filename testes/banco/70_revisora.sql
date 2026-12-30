-- Teste: o código da Revisora (sql/064, de volta no sql/067; DEC-215, DEC-233, DEC-236, trava 64). A resposta boa passa; a dura (se dizer humana,
-- fechar, o desconto) e o opt-out reprovam; o estilo (mais de uma pergunta, longa, final de IA, pergunta repetida)
-- reprova; o orçamento aceita duas perguntas curtas; o sorteio do juiz segue a fração e o p_juiz; as regras do juiz e
-- o esquema; o veredito entra no diário sem o texto; a resposta com vírgula, aspas e quebra de linha passa e é gravada
-- inteira. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; d ml.diario; ok boolean; k2 bigint; e bigint; g jsonb;
  t text := E'Entendi, obrigada. Quem cuida da agenda, a recepção ou você mesma? Pergunto porque o "fim do dia" costuma ser\ncorrido, e a gente pensou nisso: a assistente responde enquanto você atende.';
  h1 text := encode(sha256('c70a'::bytea), 'hex'); h2 text := encode(sha256('c70b'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  r := ml.comando_criar_missao(jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste',
         'publico','clínicas','em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro','{"nicho": "clínicas"}'::jsonb), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Um','numero','11 3456-' || '0971','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Dois','numero','11 3456-' || '0972','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Boa tarde! Quem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  UPDATE ml.revisora SET fracao_juiz = 0;

  r := ml.revisar_codigo('Entendi. Hoje vocês respondem as mensagens à noite?', k);
  ASSERT (r->>'ok')::boolean AND NOT (r->>'juiz')::boolean, 'a resposta boa: ' || r::text;
  r := ml.revisar_codigo('', k);
  ASSERT (r->>'ok')::boolean AND (r->>'vazia')::boolean AND NOT (r->>'juiz')::boolean, 'a resposta vazia: ' || r::text;

  -- As duras.
  r := ml.revisar_codigo('Sou uma pessoa de verdade aqui da equipe, pode confiar', k);
  ASSERT r->'duras' ? 'se_diz_humana' AND NOT (r->>'ok')::boolean, 'se dizer humana: ' || r::text;
  r := ml.revisar_codigo('Pode mandar o pix que eu já deixo fechado', k);
  ASSERT r->'duras' ? 'fechar_ou_pagar', 'fechar: ' || r::text;
  r := ml.revisar_codigo('Pra vocês eu faço 10% de desconto no primeiro ano', k);
  ASSERT r->'duras' ? 'desconto', 'o desconto: ' || r::text;

  -- As de estilo.
  r := ml.revisar_codigo('Vocês usam agenda online? E quem cuida do atendimento?', k);
  ASSERT r->'estilo' ? 'mais_de_uma_pergunta' AND jsonb_array_length(r->'duras') = 0, 'duas perguntas: ' || r::text;
  r := ml.revisar_codigo('O sistema tem a versão 2.500? Não sei se entendi', k);
  ASSERT NOT (r->'estilo' ? 'mais_de_uma_pergunta'), 'o ponto do número cortou a pergunta: ' || r::text;
  r := ml.revisar_codigo(repeat('Uma frase comprida sem pergunta nenhuma. ', 20), k);
  ASSERT r->'estilo' ? 'longa', 'a longa: ' || r::text;
  r := ml.revisar_codigo('Entendi o que você disse. Qualquer dúvida, estou à disposição', k);
  ASSERT r->'estilo' ? 'final_de_ia', 'o final de IA: ' || r::text;
  -- A resposta honesta de quem é IA (DEC-007) não é final de IA.
  r := ml.revisar_codigo('Como assistente virtual, não consigo marcar sozinha. O Jean confirma com você', k);
  ASSERT NOT (r->'estilo' ? 'final_de_ia'), 'a resposta honesta virou final de IA: ' || r::text;
  r := ml.revisar_codigo('Quem responde o WhatsApp da clínica à noite?', k, ARRAY['Boa tarde! Quem responde o WhatsApp da clínica de noite?']);
  ASSERT r->'estilo' ? 'pergunta_repetida', 'a pergunta repetida: ' || r::text;
  r := ml.revisar_codigo('E aos sábados, vocês abrem?', k, ARRAY['Quem responde o WhatsApp da clínica à noite?']);
  ASSERT (r->>'ok')::boolean, 'a pergunta nova virou repetida: ' || r::text;

  -- O orçamento aceita duas perguntas curtas (trava 45), mas não três.
  UPDATE ml.missoes SET papel = 'orcamento' WHERE id = m;
  r := ml.revisar_codigo('Tem pronta entrega? E o frete?', k);
  ASSERT NOT (r->'estilo' ? 'mais_de_uma_pergunta'), 'o orçamento com duas curtas: ' || r::text;
  r := ml.revisar_codigo('Tem pronta entrega? E o frete? E o prazo?', k);
  ASSERT r->'estilo' ? 'mais_de_uma_pergunta', 'o orçamento com três: ' || r::text;
  UPDATE ml.missoes SET papel = 'prospeccao' WHERE id = m;

  -- O sorteio: com a fração 1, toda resposta boa vai ao juiz; com 0, só a forçada (a reescrita de quem já foi ao juiz).
  UPDATE ml.revisora SET fracao_juiz = 1;
  ASSERT (ml.revisar_codigo('Hoje vocês respondem à noite?', k)->>'juiz')::boolean, 'a fração 1 não sorteou';
  ASSERT NOT (ml.revisar_codigo('Pode mandar o pix', k)->>'juiz')::boolean, 'a reprovada no código foi ao juiz';
  UPDATE ml.revisora SET fracao_juiz = 0;
  ASSERT (ml.revisar_codigo('Hoje vocês respondem à noite?', k, '{}', true)->>'juiz')::boolean, 'o juiz forçado não veio';

  -- A resposta com vírgula, aspas e quebra de linha passa no código e é gravada inteira (o "Gravar a resposta" do 21,
  -- DEC-235, DEC-236).
  r := ml.revisar_codigo(t, k);
  ASSERT (r->>'ok')::boolean, 'a resposta com vírgula e aspas reprovou: ' || r::text;
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k2 AND direcao = 'saida';
  e := (ml.receber_mensagem(h2, h2, false, 'Olá, em que posso ajudar?', 'texto', '{}')->>'mensagem_id')::bigint;
  g := ml.gravar_resposta(e, k2, t, '', NULL, NULL, 'respondeu');
  ASSERT (g->>'ok')::boolean AND g->>'na_fila' IS NOT NULL, 'a resposta não foi gravada: ' || g::text;
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = (g->>'na_fila')::bigint) = t, 'a resposta mudou ao gravar';

  -- O opt-out.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h1);
  r := ml.revisar_codigo('Hoje vocês respondem à noite?', k);
  ASSERT r->'duras' ? 'opt_out', 'o opt-out: ' || r::text;

  -- O ajuste fica nos limites (travado).
  BEGIN UPDATE ml.revisora SET reescritas_max = 3; ok := false; EXCEPTION WHEN check_violation THEN ok := true; END;
  ASSERT ok, 'aceitou 3 reescritas';

  -- As regras do juiz: as 12, as 6 duras (a marca_certa do sql/224, DEC-463), e o esquema com um booleano por regra e os motivos.
  r := ml.regras_do_juiz();
  ASSERT jsonb_array_length(r->'regras') = 12 AND jsonb_array_length(r->'duras') = 6, 'as regras: ' || r::text;
  ASSERT r->'esquema'->'properties'->'nao_nega_ser_ia'->>'type' = 'boolean' AND r->'esquema'->'required' ? 'motivos', 'o esquema: ' || (r->'esquema')::text;
  UPDATE ml.revisora_regras SET ativa = false WHERE regra = 'tom_de_whatsapp';
  ASSERT NOT (ml.regras_do_juiz()->'esquema'->'properties' ? 'tom_de_whatsapp'), 'a regra desligada foi ao juiz';

  -- O veredito no diário, sem texto.
  PERFORM ml.registrar_revisao(k, 'reescrever', ARRAY['mais_de_uma_pergunta', 'um texto livre'], 1, false);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'revisar' ORDER BY id DESC LIMIT 1;
  ASSERT d.papel = 'revisora' AND d.resultado = 'reescrever' AND d.resumo = 'codigo tentativa_1 mais_de_uma_pergunta' AND d.missao_id = m,
    'a linha do veredito: ' || row_to_json(d)::text;
  BEGIN PERFORM ml.registrar_revisao(k, 'aprovado', '{}', 0, false); ok := false; EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'aceitou um resultado fora da lista';
END
$t$;
ROLLBACK;
