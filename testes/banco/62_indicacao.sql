-- Teste: a indicação de quem decide na prospecção (DEC-196, trava 55). A empresa indica quem decide com o número: a
-- pessoa indicada entra na mesma missão, ligada à mesma empresa no CRM, com a primeira mensagem num lote que espera o
-- ok do Jean, e o aviso diz o nome, o final e a mensagem; o número que não está na conversa não entra; uma indicação por
-- contato; quem está bloqueado ou conversou com ela nas últimas 2 semanas (DEC-364) fica de fora, com o porquê; o lote recusado tira a pessoa da missão. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; novo bigint; lote bigint; x record; b jsonb;
  h1 text := encode(sha256('i62a'::bytea), 'hex'); h2 text := encode(sha256('i62b'::bytea), 'hex');
  hi text := encode(sha256('i62ind'::bytea), 'hex'); hb text := encode(sha256('i62bloq'::bytea), 'hex');
  num text := '5547' || '99876' || '0962';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0961','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Modelo','numero','47 3456-' || '0963','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id IN (k, k2) AND direcao = 'saida';

  -- O número que não apareceu na conversa não entra (a IA não inventa número).
  PERFORM ml.receber_mensagem(h1, h1, false, 'Propostas comerciais são com a Fulana', 'texto', '{}');
  r := ml.registrar_indicacao(k, 'Fulana', '(47) 99876-' || '0962', num, hi, 'comercial', 'Oi, Fulana, tudo bem?');
  ASSERT r->>'aviso' = 'indicacao' AND r->>'detalhe' LIKE '%o número não está na conversa%', 'o número de fora: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = hi), 'o número de fora entrou';
  -- Enquanto o número não vem, a nova tentativa não repete o aviso.
  ASSERT ml.registrar_indicacao(k, 'Fulana', '(47) 99876-' || '0962', num, hi, 'comercial', 'Oi, Fulana') IS NULL, 'o aviso repetido';
  PERFORM ml.receber_mensagem(h1, h1, false, 'O número dela é 47 99876-' || '0962', 'texto', '{}');
  DELETE FROM ml.indicacoes WHERE de_contato = k;

  -- O normalizado do 21 precisa bater com o do banco.
  ASSERT ml.registrar_indicacao(k, 'Fulana', '47 99876-' || '0962', '554799876', hi, 'comercial', 'Oi')->>'detalhe' LIKE '%não veio um número%', 'o normalizado diferente';
  -- A mensagem que o Jean não veria inteira no aviso (mais de 600 letras) não entra.
  ASSERT ml.registrar_indicacao(k, 'Fulana', '47 99876-' || '0962', num, hi, 'comercial', repeat('a', 601))->>'detalhe' LIKE '%Fulana%', 'a mensagem longa';
  ASSERT (SELECT motivo FROM ml.indicacoes WHERE de_contato = k) = 'sem_mensagem', 'a mensagem longa entrou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = hi), 'a mensagem longa criou o contato';
  DELETE FROM ml.indicacoes WHERE de_contato = k;
  -- A indicação sem número ganha nova chance quando o número vem (a de agora, logo abaixo).
  ASSERT ml.registrar_indicacao(k, 'Fulana', '47 99876-' || '0962', '554799876', hi, 'comercial', 'Oi')->>'detalhe' LIKE '%não veio um número%', 'sem número de novo';

  -- A indicação certa: a pessoa entra na missão, com o lote que espera o ok, ligada à mesma empresa.
  r := ml.registrar_indicacao(k, 'Fulana', '47 99876-' || '0962', num, hi, 'comercial',
         E'Oi, Fulana, tudo bem? A recepção da Clínica Exemplo me passou seu contato.\nPosso te contar em uma frase?');
  ASSERT r->>'aviso' = 'indicacao', 'sem aviso: ' || r::text;
  ASSERT r->>'detalhe' LIKE 'Clínica Exemplo indicou Fulana (comercial) como quem decide, final 0962. A primeira mensagem%(o lote ' || (r->>'lote_id') || ')', 'o detalhe: ' || (r->>'detalhe');
  SELECT * INTO x FROM ml.contatos WHERE numero_hmac = hi;
  novo := x.id; lote := (r->>'lote_id')::bigint;
  ASSERT (SELECT count(*) FROM ml.indicacoes WHERE de_contato = k) = 1, 'a indicação repetida na tabela';
  -- Uma por contato: depois da que entrou, a IA marca de novo e nada acontece.
  ASSERT ml.registrar_indicacao(k, 'Fulana', '47 99876-' || '0962', num, hi, 'comercial', 'Oi, Fulana') IS NULL, 'a segunda indicação';
  ASSERT x.missao_id = m AND x.ativo AND x.origem = 'indicacao_empresa' AND x.numero = num, 'o contato novo: ' || row_to_json(x)::text;
  ASSERT (SELECT p.empresa_id FROM ml.pessoas p WHERE p.id = x.pessoa_id) IS NOT NULL
     AND (SELECT p.empresa_id FROM ml.pessoas p WHERE p.id = x.pessoa_id) = (SELECT p.empresa_id FROM ml.pessoas p JOIN ml.contatos c ON c.pessoa_id = p.id WHERE c.id = k),
     'a mesma empresa no CRM';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE tipo = 'indicacao' AND pessoa_id = x.pessoa_id AND texto = 'Indicada por Clínica Exemplo como quem decide')
     AND EXISTS (SELECT 1 FROM ml.atividades a JOIN ml.contatos c ON c.pessoa_id = a.pessoa_id WHERE c.id = k AND a.tipo = 'indicacao' AND a.texto = 'Indicou Fulana como quem decide'),
     'a linha do tempo das duas';
  ASSERT (SELECT NOT liberado FROM ml.lotes WHERE id = lote), 'o lote saiu liberado';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = novo AND lote_id = lote AND estado = 'na_fila'), 'a mensagem não ficou na fila';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) f WHERE f.contato_id = novo AND f.acao = 'enviar'), 'saiu sem o ok do Jean';
  -- O ok do Jean (o comando 11): sai em balões, um por linha (DEC-271).
  r := ml.aprovar_lote(lote, 'aprovar');
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) f WHERE f.contato_id = novo AND f.acao = 'enviar'
                   AND f.texto LIKE 'Oi, Fulana%'), 'o primeiro balão não saiu depois do ok';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = novo AND lote_id = lote AND parte_de IS NOT NULL AND estado = 'na_fila'
                   AND texto LIKE '%Posso%'), 'o segundo balão não ficou na fila';

  -- Quem está bloqueado fica de fora, e o aviso diz por quê.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (hb) ON CONFLICT DO NOTHING;
  PERFORM ml.receber_mensagem(h2, h2, false, 'Quem vê isso é o Beltrano, 47 99876-' || '0964, ou a Sicrana, 47 99876-' || '0965', 'texto', '{}');
  r := ml.registrar_indicacao(k2, 'Beltrano', '47 99876-' || '0964', '5547' || '99876' || '0964', hb, '', 'Oi, Beltrano');
  ASSERT r->>'detalhe' LIKE '%pediu para não receber mais mensagens', 'o bloqueado: ' || r::text;
  ASSERT r->>'lote_id' IS NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = hb), 'o bloqueado entrou';
  -- O lote recusado tira a pessoa indicada da missão.
  DELETE FROM ml.indicacoes WHERE de_contato = k2;
  r := ml.registrar_indicacao(k2, 'Sicrana', '47 99876-' || '0965', '5547' || '99876' || '0965', encode(sha256('i62s'::bytea), 'hex'), '', 'Oi, Sicrana');
  lote := (r->>'lote_id')::bigint;
  novo := (SELECT contato_id FROM ml.indicacoes WHERE de_contato = k2);
  ASSERT (SELECT ativo FROM ml.contatos WHERE id = novo), 'a Sicrana não entrou';
  r := ml.aprovar_lote(lote, 'recusar');
  ASSERT (r->>'ok')::boolean AND NOT (SELECT ativo FROM ml.contatos WHERE id = novo), 'a recusada ficou na missão';
  ASSERT (SELECT estado FROM ml.mensagens WHERE lote_id = lote) = 'descartada', 'a mensagem recusada ficou na fila';
  -- Não incomodar (DEC-364): quem conversou com ela nas últimas 2 semanas no negócio não é abordado pela indicação.
  DELETE FROM ml.indicacoes WHERE de_contato = k2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'empresa', 'Clínica Recente', '5547' || '99876' || '0966', encode(sha256('i62r'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', false)
  RETURNING id INTO novo;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (novo, encode(sha256('i62r'::bytea), 'hex'), 'entrada', 'Uma resposta inventada.', 'recebida');
  PERFORM ml.receber_mensagem(h2, h2, false, 'Fale com o Fulano, 47 99876-' || '0966', 'texto', '{}');
  r := ml.registrar_indicacao(k2, 'Fulano', '47 99876-' || '0966', '5547' || '99876' || '0966', encode(sha256('i62r'::bytea), 'hex'), '', 'Oi, Fulano');
  ASSERT r->>'detalhe' LIKE '%já é lead, terminou o cadastro ou conversou comigo nas últimas 2 semanas%', 'quem conversou: ' || COALESCE(r::text, 'nada');
  ASSERT (SELECT motivo FROM ml.indicacoes WHERE de_contato = k2) = 'no_crm_recente' AND r->>'lote_id' IS NULL
     AND NOT (SELECT ativo FROM ml.contatos WHERE id = novo)
     AND (SELECT count(*) FROM ml.contatos WHERE numero_hmac = encode(sha256('i62r'::bytea), 'hex')) = 1, 'quem conversou foi abordado';
  -- Fora da prospecção, nada.
  UPDATE ml.missoes SET papel = 'orcamento' WHERE id = m;
  DELETE FROM ml.indicacoes WHERE de_contato = k2;
  ASSERT ml.registrar_indicacao(k2, 'Sicrana', '47 99876-' || '0965', '5547' || '99876' || '0965', encode(sha256('i62t'::bytea), 'hex'), '', 'Oi') IS NULL, 'indicação no orçamento';
END
$t$;
ROLLBACK;
