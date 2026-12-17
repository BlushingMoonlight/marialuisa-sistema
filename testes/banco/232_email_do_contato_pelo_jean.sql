-- Teste: o Jean grava o e-mail de um contato pelo WhatsApp (DEC-474, sql/232): pela escalada ou pelo contato, em
-- minúsculas, com a origem "informado pelo Jean"; recusa o e-mail inválido, o que não existe, o contato que pediu para
-- sair, o de grupo e o esquecido; o esquecer apaga o e-mail e a origem; o "libera a escalada" leva o e-mail. Dados
-- inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('email232a', 'UTF8')), 'hex');
  h2 text := encode(sha256(convert_to('email232b', 'UTF8')), 'hex');
  r jsonb; m bigint; k1 bigint; k2 bigint; e bigint; msg bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Fulana Email Exemplo','numero','11 93456-74' || '71','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Beltrana Email Exemplo','numero','11 93456-74' || '72','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'pergunta inventada', 'recebida', now()) RETURNING id INTO msg;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (k1, msg, 'perguntar', 'pergunta', 'Uma pergunta.')
  RETURNING id INTO e;

  -- As recusas.
  ASSERT ml.email_do_contato_pelo_jean('escalada', e::text, 'sem-arroba.exemplo.com')->>'motivo' = 'email_invalido', 'sem arroba';
  ASSERT ml.email_do_contato_pelo_jean('escalada', e::text, 'a@b')->>'motivo' = 'email_invalido', 'sem domínio';
  ASSERT ml.email_do_contato_pelo_jean('escalada', e::text, 'um dois@exemplo.com')->>'motivo' = 'email_invalido', 'com espaço';
  ASSERT ml.email_do_contato_pelo_jean('escalada', '999999', 'fulana@exemplo.com.br')->>'motivo' = 'nao_achei', 'a escalada que não existe';
  ASSERT ml.email_do_contato_pelo_jean('outra', k1::text, 'fulana@exemplo.com.br')->>'motivo' = 'nao_achei', 'a referência fora da lista';
  ASSERT ml.email_do_contato_pelo_jean('contato', 'x', 'fulana@exemplo.com.br')->>'motivo' = 'nao_achei', 'o número que não é número';

  -- Pela escalada: grava em minúsculas, com a origem.
  r := ml.email_do_contato_pelo_jean('escalada', e::text, '  Fulana.Exemplo@exemplo.com.br ');
  ASSERT (r->>'ok')::boolean AND NOT (r->>'trocou')::boolean AND r->>'email' = 'fulana.exemplo@exemplo.com.br', 'gravar: ' || r::text;
  ASSERT (SELECT email = 'fulana.exemplo@exemplo.com.br' AND email_origem ~ '^informado pelo Jean em [0-9]{2}/[0-9]{2}/[0-9]{4}$'
          FROM ml.contatos WHERE id = k1), 'o cadastro';
  ASSERT (ml.email_do_contato_pelo_jean('contato', k1::text, 'fulana.exemplo@exemplo.com.br')->>'ja_estava')::boolean, 'o mesmo de novo';
  r := ml.email_do_contato_pelo_jean('contato', k1::text, 'outra@exemplo.com.br');
  ASSERT (r->>'trocou')::boolean, 'a troca: ' || r::text;
  -- O "libera a escalada" mostra o e-mail como o Jean escreveu (DEC-473).
  ASSERT ml.pedir_liberar_contato(e, 'Pode entrar com outra@exemplo.com.br')->>'orientacao' = 'Pode entrar com outra@exemplo.com.br', 'a liberação';

  -- Quem pediu para sair, o grupo e o esquecido.
  PERFORM ml.registrar_saida(h2);
  ASSERT ml.email_do_contato_pelo_jean('contato', k2::text, 'beltrana@exemplo.com.br')->>'motivo' = 'pediu_para_sair', 'quem saiu';
  ASSERT (SELECT email IS NULL FROM ml.contatos WHERE id = k2), 'gravou de quem saiu';
  UPDATE ml.contatos SET tipo = 'grupo' WHERE id = k1;
  ASSERT ml.email_do_contato_pelo_jean('contato', k1::text, 'grupo@exemplo.com.br')->>'motivo' = 'grupo', 'o grupo';
  UPDATE ml.contatos SET tipo = 'pessoa' WHERE id = k1;
  -- O esquecer apaga o e-mail e a origem.
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k1;
  ASSERT (SELECT email IS NULL AND email_origem IS NULL FROM ml.contatos WHERE id = k1), 'o esquecer deixou o e-mail';
  ASSERT ml.email_do_contato_pelo_jean('contato', k1::text, 'fulana@exemplo.com.br')->>'motivo' = 'esquecido', 'o esquecido';
END
$t$;
ROLLBACK;
