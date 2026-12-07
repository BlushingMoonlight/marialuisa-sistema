-- Teste: a memória curta da conversa com o Jean pelo WhatsApp (sql/117, DEC-318, trava 100). A ordem e a resposta da
-- IA dos comandos vão com o texto; a leitura, o "Pode?" e os avisos, sem (trava 23); a IA da leitura vê tudo; a memória
-- vem antes da mensagem nova; 48 horas e 40 mensagens; quem foi esquecido sai. Dados inventados.
BEGIN;
DO $t$
DECLARE
  m bigint; k bigint; v jsonb; i integer;
BEGIN
  DELETE FROM ml.conversa_jean;
  DELETE FROM ml.avisos;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'o Jean', false) RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'pessoa', 'Fulana Lembrada', '5548988' || '771120', encode(sha256('mem120-a'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO k;

  -- 1. O caso de produção: o aviso da missão parada ("Encerro?") é a última coisa dela; a memória o leva, sem texto.
  PERFORM ml.anotar_conversa_jean('jean', 'ordem', 'e a gráfica inventada?', NULL);
  PERFORM ml.anotar_conversa_jean('maria', 'resposta', 'Mandei ontem e ainda não responderam', NULL);
  PERFORM ml.anotar_conversa_jean('maria', 'leitura', 'Ela me escreveu "texto de terceiro inventado"', k);
  PERFORM ml.anotar_conversa_jean('maria', 'pode', 'Mando assim para a Fulana Lembrada? Pode?', NULL);
  PERFORM ml.registrar_aviso('missao_parada', 'whatsapp', m);
  PERFORM ml.registrar_aviso('resumo', 'email', NULL);
  -- Cada uma no seu minuto (no teste, tudo está na mesma transação, com a mesma hora).
  UPDATE ml.conversa_jean c SET criada_em = now() - interval '10 minutes' + (SELECT count(*) FROM ml.conversa_jean d WHERE d.id < c.id) * interval '1 minute';
  UPDATE ml.avisos SET enviado_em = now() - interval '1 minute';
  v := ml.lembrar_do_jean('Pode encerrar');
  ASSERT jsonb_array_length(v) = 5, 'a memória: ' || v::text;
  ASSERT v->0->>'texto' = 'e a gráfica inventada?' AND v->0->>'quem' = 'jean', 'a ordem do Jean: ' || v::text;
  ASSERT v->1->>'texto' = 'Mandei ontem e ainda não responderam', 'a resposta da IA dos comandos: ' || v::text;
  -- 2. O que pode ter texto de terceiro vai sem o texto, só o tipo e o contato (trava 23).
  ASSERT v->2->>'tipo' = 'leitura' AND NOT (v->2 ? 'texto') AND (v->2->>'contato_id')::bigint = k, 'a leitura levou o texto: ' || v::text;
  ASSERT v->3->>'tipo' = 'pode' AND NOT (v->3 ? 'texto'), 'o pode levou o texto: ' || v::text;
  ASSERT NOT v::text LIKE '%terceiro inventado%' AND NOT v::text LIKE '%Fulana Lembrada%', 'texto de terceiro na memória dos comandos: ' || v::text;
  -- 3. O aviso: o evento e a missão, por último; o do e-mail não conta (não é a conversa do WhatsApp).
  ASSERT v->4->>'tipo' = 'aviso' AND v->4->>'evento' = 'missao_parada' AND (v->4->>'missao_id')::bigint = m, 'o aviso: ' || v::text;
  -- 4. A mensagem nova entrou depois: a próxima memória a tem; a da leitura vê tudo.
  v := ml.conversa_com_jean(false);
  ASSERT v->-1->>'texto' = 'Pode encerrar' AND v->-1->>'tipo' = 'ordem', 'a mensagem nova não foi anotada: ' || v::text;
  v := ml.conversa_com_jean(true);
  ASSERT v::text LIKE '%terceiro inventado%', 'a leitura não viu o que ela disse: ' || v::text;
  -- 5. O tipo "ordem" é só do Jean; o texto vazio não entra.
  PERFORM ml.anotar_conversa_jean('maria', 'ordem', 'Uma ordem que não é do Jean', NULL);
  ASSERT (SELECT tipo FROM ml.conversa_jean ORDER BY id DESC LIMIT 1) = 'outra', 'a Maria anotou como ordem';
  PERFORM ml.anotar_conversa_jean('jean', 'ordem', '   ', NULL);
  ASSERT (SELECT texto FROM ml.conversa_jean ORDER BY id DESC LIMIT 1) = 'Uma ordem que não é do Jean', 'o texto vazio entrou';
  -- 6. Quem foi esquecido sai da memória e da tabela.
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k;
  ASSERT NOT ml.conversa_com_jean(true)::text LIKE '%terceiro inventado%', 'o esquecido ficou na memória';
  PERFORM ml.anotar_conversa_jean('jean', 'ordem', 'oi', NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.conversa_jean WHERE contato_id = k), 'o esquecido ficou na tabela';
  -- 7. Até 12 na memória, até 40 na tabela, e nada de mais de 48 horas.
  FOR i IN 1..50 LOOP PERFORM ml.anotar_conversa_jean('jean', 'ordem', 'ordem ' || i, NULL); END LOOP;
  ASSERT (SELECT count(*) FROM ml.conversa_jean) = 40, 'a tabela passou de 40';
  ASSERT jsonb_array_length(ml.conversa_com_jean(false)) = 12, 'a memória não tem 12';
  ASSERT ml.conversa_com_jean(false)->-1->>'texto' = 'ordem 50', 'a última não é a mais nova';
  UPDATE ml.conversa_jean SET criada_em = now() - interval '49 hours';
  UPDATE ml.avisos SET enviado_em = now() - interval '49 hours';
  ASSERT jsonb_array_length(ml.conversa_com_jean(true)) = 0, 'a memória tem mais de 48 horas';
  PERFORM ml.anotar_conversa_jean('jean', 'ordem', 'nova', NULL);
  ASSERT (SELECT count(*) FROM ml.conversa_jean) = 1, 'a limpeza das 48 horas';
END
$t$;
ROLLBACK;
