-- Dados inventados. Teste: a abertura da prospecção sai em balões; quando a pessoa responde logo, a IA responde na hora,
-- e o balão que faltava não sai e vai ao 21 como a pergunta que ficou (DEC-346, no lugar da espera da DEC-271). Na missão 6, a abertura com quebra de linha saía em
-- duas, a pessoa respondia à saudação, e a pergunta era descartada. E a pergunta da abertura que ficou de fora antes do conserto: o 21 a lê até uma mensagem
-- dela sair, e nunca mais depois. A parte 2 de uma resposta continua vindo na frente da fila (DEC-195).
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; e bigint; f record; b jsonb; a1 bigint; p bigint; s bigint;
  h1 text := encode(sha256('p71a'::bytea), 'hex'); h2 text := encode(sha256('p71b'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','consultórios',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "consultórios"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 10, "intervalo_min": 10}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','pessoa','nome','Consultório Exemplo Um','numero','11 3456-' || '0711','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','pessoa','nome','Consultório Exemplo Dois','numero','11 3456-' || '0712','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       E'Bom dia! Sou a Maria, do Exemplo\nQuem responde o WhatsApp do consultório quando você está atendendo?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);

  -- A abertura sai em balões (DEC-271): a saudação agora, a pergunta na fila.
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar';
  ASSERT f.contato_id = k AND f.texto = ml.saudacao_da_hora('Bom dia! Sou a Maria, do Exemplo', now()), 'o primeiro balão: ' || COALESCE(f.texto, '(nada)');
  a1 := f.mensagem_id;
  PERFORM ml.marcar_enviada(a1, NULL, NULL);
  -- A pessoa (ou o robô dela) responde 10 segundos depois (DEC-346): a IA responde na hora, a pergunta que faltava não
  -- sai mais pela fila, e vai ao 21 (a pergunta que ficou), para a resposta já a levar; a fila não pede outra resposta.
  e := (ml.receber_mensagem(h1, h1, false, 'Olá, como podemos ajudar?', 'texto', '{}')->>'mensagem_id')::bigint;
  ASSERT ml.quem_responde(e)->>'motivo' IS DISTINCT FROM 'baloes_saindo', 'a IA esperou os balões: ' || ml.quem_responde(e)::text;
  ASSERT ml.pergunta_da_abertura_que_ficou(k) = 'Quem responde o WhatsApp do consultório quando você está atendendo?',
    'a pergunta que ficou não foi ao 21: ' || COALESCE(ml.pergunta_da_abertura_que_ficou(k), '(nada)');
  UPDATE ml.mensagens SET enviada_em = now() - interval '1 minute' WHERE id = a1;
  UPDATE ml.mensagens SET criada_em = now() - interval '30 seconds' WHERE id = e;
  PERFORM * FROM ml.fila_para_enviar(5, ARRAY['', '']);
  ASSERT (SELECT estado = 'descartada' AND motivo = 'respondeu_a_primeira' FROM ml.mensagens WHERE parte_de = a1),
    'a pergunta saiu depois da resposta da pessoa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'reescrever' AND x.contato_id = k),
    'a fila pediu outra resposta (em dobro)';
  ASSERT ml.pergunta_da_abertura_que_ficou(k) IS NOT NULL, 'a pergunta cancelada sumiu antes da resposta';
  -- Saiu a resposta: a pergunta não volta.
  s := (ml.gravar_resposta(e, k, 'Oi! Queria saber quem cuida do WhatsApp do consultório.', '', NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  PERFORM ml.marcar_enviada(s, NULL, NULL);
  ASSERT ml.pergunta_da_abertura_que_ficou(k) IS NULL, 'os balões deixaram pergunta para trás';

  -- Como ficou antes do conserto (a abertura em duas, a pergunta descartada): o 21 lê a pergunta até uma mensagem dela sair.
  UPDATE ml.mensagens SET texto = 'Bom dia! Sou a Maria, do Exemplo' WHERE id = a1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, motivo, parte_de)
  SELECT contato_id, numero_hmac, lote_id, 'saida', 'Quem responde o WhatsApp do consultório quando você está atendendo?', 'texto',
         'descartada', 'respondeu_a_primeira', id
  FROM ml.mensagens WHERE id = a1 RETURNING id INTO p;
  ASSERT ml.pergunta_da_abertura_que_ficou(k) = 'Quem responde o WhatsApp do consultório quando você está atendendo?',
    'a pergunta que ficou: ' || COALESCE(ml.pergunta_da_abertura_que_ficou(k), '(nada)');
  -- Só a do próprio contato.
  ASSERT ml.pergunta_da_abertura_que_ficou((SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2)) IS NULL, 'a pergunta foi a outro contato';
  -- A resposta na fila ainda não conta: a pergunta só sai quando ela sair.
  -- (A resposta de antes, à mesma mensagem, sai da conta: a IA nunca grava duas, DEC-544.)
  UPDATE ml.mensagens SET estado = 'descartada' WHERE id = s;
  s := (ml.gravar_resposta(e, k, 'Consegue me passar para quem cuida do WhatsApp do consultório?', '', NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  ASSERT s IS NOT NULL, 'a resposta não foi para a fila';
  ASSERT ml.pergunta_da_abertura_que_ficou(k) IS NOT NULL, 'a pergunta sumiu antes de a resposta sair';
  -- Saiu a resposta com a pergunta: nunca mais (a pergunta vai uma vez).
  PERFORM ml.marcar_enviada(s, NULL, NULL);
  ASSERT ml.pergunta_da_abertura_que_ficou(k) IS NULL, 'a pergunta voltaria numa segunda resposta';

  -- As outras mensagens em partes seguem a DEC-195: a parte 2 de uma resposta cuja primeira saiu vem na frente, mesmo
  -- com mais de 50 mensagens mais velhas na fila (as aberturas que esperam o ritmo).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, parte_de)
  SELECT contato_id, numero_hmac, 'saida', 'E quem cuida da agenda?', 'texto', 'na_fila', id FROM ml.mensagens WHERE id = s
  RETURNING id INTO p;
  UPDATE ml.mensagens SET enviada_em = now() - interval '50 seconds' WHERE id = s;
  -- O contato não escreveu depois que a resposta saiu (se escrevesse, a parte 2 sairia da fila, DEC-346).
  UPDATE ml.mensagens SET criada_em = now() - interval '2 minutes' WHERE contato_id = k AND direcao = 'entrada';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em)
  SELECT k2.id, k2.numero_hmac, (SELECT lote_id FROM ml.mensagens WHERE id = a1), 'saida', 'velha ' || g, 'texto', 'na_fila', now() - interval '1 day'
  FROM ml.contatos k2, generate_series(1, 60) g WHERE k2.missao_id = m AND k2.numero_hmac = h2;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = p;
  ASSERT f.acao = 'enviar', 'a parte 2 da resposta não veio na frente: ' || COALESCE(f.acao, '(nada)');
END
$t$;
ROLLBACK;
