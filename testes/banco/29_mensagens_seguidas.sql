-- Teste: as mensagens seguidas do Jean viram uma ordem só (DEC-122). Três pedaços: os dois primeiros param (chegou um
-- depois deles), o último junta os três na ordem, e ninguém junta de novo. Dados inventados.
BEGIN;
DO $t$
DECLARE a bigint; b bigint; c bigint; r jsonb;
BEGIN
  a := ml.guardar_pedaco('manda pro fornecedor das camisetas');
  b := ml.guardar_pedaco('aquele de Itajaí');
  c := ml.guardar_pedaco('pergunta o prazo');
  ASSERT (ml.juntar_pedacos(a)->>'mais_nova')::boolean, 'o primeiro pedaço não parou';
  ASSERT (ml.juntar_pedacos(b)->>'mais_nova')::boolean, 'o segundo pedaço não parou';
  r := ml.juntar_pedacos(c);
  ASSERT NOT (r->>'mais_nova')::boolean, 'o último pedaço parou';
  ASSERT r->>'texto' = E'manda pro fornecedor das camisetas\naquele de Itajaí\npergunta o prazo', 'os pedaços não vieram juntos e na ordem: ' || COALESCE(r->>'texto', '(nada)');
  ASSERT (r->>'pedacos')::int = 3, 'não juntou os três';
  -- Rodar de novo não junta nada (os pedaços já viraram ordem).
  ASSERT ml.juntar_pedacos(c)->>'texto' IS NULL, 'juntou de novo o que já era ordem';
  -- Um pedaço sem uso de antes (a execução dele caiu), mais de 20 segundos antes, não entra na ordem seguinte e é
  -- descartado.
  a := ml.guardar_pedaco('manda pro João');
  UPDATE ml.pedacos_do_jean SET recebido_em = now() - interval '1 minute' WHERE id = a;
  b := ml.guardar_pedaco('pausa a missão das camisetas');
  r := ml.juntar_pedacos(b);
  ASSERT r->>'texto' = 'pausa a missão das camisetas', 'o pedaço órfão entrou na ordem: ' || COALESCE(r->>'texto', '(nada)');
  ASSERT (SELECT usado_em IS NOT NULL FROM ml.pedacos_do_jean WHERE id = a), 'o pedaço órfão ficou esperando';
  -- O pedaço de mais de um dia sai na mensagem seguinte.
  UPDATE ml.pedacos_do_jean SET recebido_em = now() - interval '2 days' WHERE id = a;
  PERFORM ml.guardar_pedaco('oi');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pedacos_do_jean WHERE id = a), 'o pedaço de mais de um dia ficou';
END
$t$;

-- Os contatos: a execução da mais nova responde; a foto que veio logo antes de um texto responde pelos dois.
DO $t$
DECLARE r jsonb; k bigint; f bigint; t1 bigint; t2 bigint; h text := encode(sha256('seguidas1'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Gráfica de teste','numero','11 98765-0901','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  k := (SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint);
  -- Dois textos seguidos: só o mais novo responde.
  t1 := (ml.receber_mensagem(h, h, false, 'oi', 'texto', '{}')->>'mensagem_id')::bigint;
  t2 := (ml.receber_mensagem(h, h, false, 'queria saber o prazo', 'texto', '{}')->>'mensagem_id')::bigint;
  ASSERT NOT (ml.quem_responde(t1)->>'responder')::boolean, 'o texto mais velho respondeu';
  ASSERT (ml.quem_responde(t2)->>'mensagem_id')::bigint = t2, 'o texto mais novo não respondeu';
  -- A foto e, 3 segundos depois, o texto: a foto responde pelo texto, e o texto para.
  f := (ml.receber_mensagem(h, h, false, NULL, 'foto', '{}')->>'mensagem_id')::bigint;
  t1 := (ml.receber_mensagem(h, h, false, 'segue o orçamento', 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET criada_em = criada_em - interval '3 seconds' WHERE id = f;
  ASSERT ml.quem_responde(t1)->>'motivo' = 'a_foto_responde', 'o texto respondeu sem a foto';
  r := ml.quem_responde(f);
  ASSERT (r->>'responder')::boolean AND (r->>'mensagem_id')::bigint = t1 AND (r->>'com_imagem')::boolean, 'a foto não respondeu pelo texto';
  -- O texto que veio mais de 8 segundos depois da foto responde sozinho, e a foto para.
  UPDATE ml.mensagens SET criada_em = criada_em - interval '20 seconds' WHERE id = f;
  ASSERT (ml.quem_responde(t1)->>'responder')::boolean, 'o texto de depois não respondeu';
  ASSERT NOT (ml.quem_responde(f)->>'responder')::boolean, 'a foto de antes respondeu também';
  -- A foto sozinha, a mais nova, responde por ela mesma.
  f := (ml.receber_mensagem(h, h, false, NULL, 'foto', '{}')->>'mensagem_id')::bigint;
  r := ml.quem_responde(f);
  ASSERT (r->>'responder')::boolean AND (r->>'mensagem_id')::bigint = f, 'a foto sozinha não respondeu';
END
$t$;
ROLLBACK;
