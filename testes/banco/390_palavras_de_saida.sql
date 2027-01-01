-- Teste do sql/390 (DEC-648; travas 1 e 3): o "msg" vale como "mensagem" no pedido de saída, e o "me tira da dúvida" não bloqueia ninguém.
DO $t$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['não mande mais msg', 'Não quero mais msgs', 'nao me mande msg', 'não quero receber msg', 'para de me mandar msgs', 'Pode parar', 'pode parar, por favor',
    'podem parar', 'Pare com isso!', 'Pare, por gentileza', 'pare', 'não mande mais mensagens', 'me tira da lista', 'me tira dessa lista', 'me tira da dúvida e me tira da lista',
    'me tira da dúvida, pare', 'Pare. Me tira dessa dúvida', 'me tira dessa dúvida e dessa lista', 'me tira da dúvida, não mande mais msg'] LOOP
    ASSERT (ml.conferir_entrada(t)->>'sair')::boolean, 'não saiu: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['me tira da dúvida: quanto custa?', 'Me tira dessa dúvida, por favor', 'me tire desta dúvida', 'recebi sua msg', 'me manda uma msg amanhã', 'não mande mais que 3 msgs por dia',
    'pode parar de atender no sábado?', 'quando posso parar o teste?', 'não precisa apagar meu número'] LOOP
    ASSERT NOT (ml.conferir_entrada(t)->>'sair')::boolean, 'saiu sem pedir: ' || t;
  END LOOP;
END
$t$;
