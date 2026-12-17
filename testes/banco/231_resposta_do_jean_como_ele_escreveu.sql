-- Teste: a resposta que o Jean libera numa escalada sai como ele escreveu (DEC-473, trava 127, sql/231): com o contato,
-- qualquer e-mail, telefone ou número que o Jean escreveu passa, numa linha e sem palavra cortada; sem o contato (a
-- orientação para a IA e o "pra todos"), a limpeza continua; a ml.frase_limpa dos outros caminhos não muda; o contato
-- sem e-mail gravado (o caso de 17/12) recebe o e-mail que o Jean escreveu. Dados inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('comoescreveu231a', 'UTF8')), 'hex');
  r jsonb; m bigint; k1 bigint; e bigint; msg bigint; v text;
  txt text := 'Pode entrar com o e-mail fulana.exemplo@exemplo.com.br e, se precisar, ligue no 11 3456-' || '0983.';
BEGIN
  -- Sem o contato: a limpeza de sempre (trava 81), e a ml.frase_limpa não muda.
  ASSERT ml.frase_do_jean(txt, 500) = 'Pode entrar com o e-mail [e-mail] e, se precisar, ligue no [número].', 'sem o contato: ' || ml.frase_do_jean(txt, 500);
  ASSERT ml.frase_limpa('Ligar para 11 3456-' || '0983 ou fulano@exemplo.com.br', 200) = 'Ligar para [número] ou [e-mail]', 'a frase limpa mudou';

  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false, ia_parada = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Fulana Escrita Exemplo','numero','11 93456-73' || '71','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  -- O caso de 17/12: o contato chegou pelo WhatsApp e não tem e-mail gravado.
  UPDATE ml.contatos SET estado = 'contatado', ativo = true, email = NULL WHERE id = k1;

  -- Com o contato: como o Jean escreveu, numa linha só e sem palavra cortada.
  ASSERT ml.frase_do_jean(txt, 500, k1) = txt, 'com o contato: ' || ml.frase_do_jean(txt, 500, k1);
  ASSERT ml.frase_do_jean(E'Linha um\ncom suporte@exemplo.com.br', 500, k1) = 'Linha um com suporte@exemplo.com.br', 'a linha: '
         || ml.frase_do_jean(E'Linha um\ncom suporte@exemplo.com.br', 500, k1);
  ASSERT ml.frase_do_jean('assim que tiver retorno eu aviso', 17, k1) = 'assim que tiver', 'cortou no meio da palavra';

  -- O "libera a escalada N, <resposta>": a ordem pendente do 17 e a fila do 73 levam o texto dele; a orientação da IA, não.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'pergunta inventada', 'recebida', now() - interval '10 minutes') RETURNING id INTO msg;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (k1, msg, 'perguntar', 'pergunta', 'Uma pergunta.')
  RETURNING id INTO e;
  UPDATE ml.contatos SET pausado_em = now() WHERE id = k1;
  r := ml.pedir_liberar_contato(e, txt);
  ASSERT r->>'orientacao' = txt, 'a ordem pendente: ' || r::text;
  r := ml.liberar_contato(e, txt);
  ASSERT (r->>'ok')::boolean AND (r->>'palavras_do_jean')::boolean, 'o liberar: ' || r::text;
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint) = txt,
         'a fila: ' || (SELECT texto FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint);
  ASSERT (SELECT orientacao FROM ml.escaladas WHERE id = e) = 'Pode entrar com o e-mail [e-mail] e, se precisar, ligue no [número].',
         'a orientação para a IA levou o dado: ' || (SELECT orientacao FROM ml.escaladas WHERE id = e);
END
$t$;
ROLLBACK;
