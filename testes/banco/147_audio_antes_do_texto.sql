-- Teste: o áudio longo seguido de texto (sql/147, DEC-357). Dados inventados.
-- Enquanto o áudio está na transcrição, a resposta ao texto que chegou depois não sai: a execução do texto não responde
-- e a mensagem fica sem a resposta da IA; quando a linha do áudio entra, a marca sai e a execução do áudio responde por
-- tudo; o texto sai da espera do 05. Sem áudio na transcrição, ou com a marca de mais de 3 minutos, tudo segue igual.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('audio147' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 1) n;
DO $t$
DECLARE r jsonb; m bigint; k bigint; t bigint; a bigint; q jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(
          jsonb_build_object('tipo','empresa','nome','Empresa Inventada 147','numero','11 3456-' || '0147','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id = k AND estado = 'na_fila';
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = k;

  -- 1. O áudio chega (o 20 pede a transcrição): o contato fica marcado, e nenhuma linha entra ainda.
  r := ml.receber_e_atender((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, NULL, 'audio', '{}', '11 3456-' || '0147', NULL);
  ASSERT r->>'acao' = 'transcrever', 'o áudio: ' || r::text;
  ASSERT (SELECT audio_chegou_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o áudio não marcou o contato';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND tipo = 'audio'), 'a linha do áudio entrou antes da transcrição';

  -- 2. O texto chega logo depois: a execução dele não responde, e ele fica sem a resposta da IA.
  r := ml.receber_e_atender((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'e mais uma coisa', 'texto', '{}', '11 3456-' || '0147', NULL);
  t := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada' AND tipo = 'texto');
  ASSERT t IS NOT NULL, 'o texto não entrou: ' || r::text;
  q := ml.quem_responde(t);
  ASSERT NOT (q->>'responder')::boolean AND q->>'motivo' = 'audio_na_transcricao', 'o texto respondeu antes do áudio: ' || q::text;
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = t) = 'sem_resposta_ia', 'o texto não ficou à espera do 05';

  -- 3. O áudio transcrito entra: a marca sai, e a execução do áudio responde (é a mais nova, lendo tudo).
  r := ml.receber_e_atender((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'o áudio longo, transcrito', 'audio', '{}', '11 3456-' || '0147', NULL);
  a := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada' AND tipo = 'audio');
  ASSERT a IS NOT NULL AND a > t, 'o áudio transcrito não entrou: ' || r::text;
  ASSERT (SELECT audio_chegou_em IS NULL FROM ml.contatos WHERE id = k), 'a marca do áudio ficou';
  q := ml.quem_responde(a);
  ASSERT (q->>'responder')::boolean AND (q->>'mensagem_id')::bigint = a, 'o áudio não respondeu: ' || q::text;
  -- O 05 solta o texto (há uma mais nova), sem responder a ele de novo.
  PERFORM ml.retomar_sem_resposta_ia();
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = t) = 'recebida', 'o texto ficou à espera do 05';

  -- 4. Sem áudio na transcrição, o texto responde como antes; a marca de mais de 3 minutos não segura.
  r := ml.receber_e_atender((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'outra coisa', 'texto', '{}', '11 3456-' || '0147', NULL);
  t := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada');
  ASSERT (ml.quem_responde(t)->>'responder')::boolean, 'sem áudio, o texto não respondeu';
  UPDATE ml.contatos SET audio_chegou_em = now() - interval '4 minutes' WHERE id = k;
  ASSERT (ml.quem_responde(t)->>'responder')::boolean, 'a marca velha segurou o texto';
END
$t$;
ROLLBACK;
