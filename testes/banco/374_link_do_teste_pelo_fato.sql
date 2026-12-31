-- Teste do sql/374 (DEC-633; travas 113, 160 e 165): o link do teste e o e-mail da casa saem do que cada marca publicou. O link das versões guardadas
-- continua reconhecido; o parecido, nunca; e sem o fato nada é o link. Cada função com o link trocado está no 180, no 282 e no 342. Dados inventados.
BEGIN;
DO $t$
DECLARE v text;
BEGIN
  -- 1. O link publicado, de todo jeito que ele sai.
  FOREACH v IN ARRAY ARRAY['https://rxsync.com.br/contratar.html', 'É aqui: https://www.rxsync.com.br/contratar.html.', 'rxsync.com.br/contratar', 'RXSync.com.br/Contratar', '(https://rxsync.com.br/contratar)', '*https://rxsync.com.br/contratar.html*',
      '_https://rxsync.com.br/contratar_', 'https://rxsync.com.br/contratar.html?plano=essencial', 'https://rxsync.com.br/contratar/', 'https://rxsync.com.br/contratar#teste', E'Olha\nhttps://rxsync.com.br/contratar.html\ne me conta', 'https://exemplo.com.br e https://rxsync.com.br/contratar.html'] LOOP
    ASSERT ml.tem_o_link('rxsync', v), 'não reconheceu: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['', 'Quero contratar', 'https://rxsync.com.br', 'https://rxsync.com.br/precos.html', 'https://rxsync.com.br/contratar-depois', 'https://rxsync.com.br/contratar.htmlx', 'https://rxsync.com.br.golpe.com/contratar.html', 'https://golpe.com/rxsync.com.br/contratar.html',
      'https://app.rxsync.com.br/contratar', 'https://rxsync.com.br' || '@golpe.com/contratar.html', 'https://exemplo.com.br/contratar', 'https://meurxsync.com.br/contratar.html'] LOOP
    ASSERT NOT ml.tem_o_link('rxsync', v), 'reconheceu: ' || v;
  END LOOP;
  ASSERT NOT ml.tem_o_link('rxsync', NULL) AND NOT ml.tem_o_link('avx', 'https://rxsync.com.br/contratar.html') AND NOT ml.tem_o_link(NULL, 'https://rxsync.com.br/contratar.html'), 'sem o texto, sem a marca ou com a marca que não publica';

  -- 2. O e-mail da casa, das duas marcas, e o da pessoa.
  ASSERT ml.email_no_texto('contato' || '@rxsync.com.br') IS NULL AND ml.email_no_texto('SAC' || '@AVXautomacao.com.br') IS NULL, 'o e-mail da casa';
  ASSERT ml.email_no_texto('Manda em Ana.Inventada@exemplo.com, com cópia para contato' || '@rxsync.com.br') = 'ana.inventada@exemplo.com'
     AND ml.email_no_texto('ana' || '@meurxsync.com.br') = 'ana' || '@meurxsync.com.br' AND ml.email_no_texto('ana' || '@rxsync-com.br') = 'ana' || '@rxsync-com.br', 'o e-mail da pessoa';

  -- 3. A marca trocou o link e o endereço: valem os novos e os das versões guardadas.
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, fatos) VALUES ('rxsync', 'abc6331', 'Publicação de teste.', '{}', 0, '{"link_teste": "https://www.novo.exemplo.com.br/teste/?de=maria", "endereco": "https://www.novo.exemplo.com.br/"}');
  ASSERT ml.tem_o_link('rxsync', 'https://novo.exemplo.com.br/teste/?de=maria') AND ml.tem_o_link('rxsync', 'https://rxsync.com.br/contratar.html') AND NOT ml.tem_o_link('rxsync', 'https://novo.exemplo.com.br/teste/'), 'o link trocado';
  ASSERT ml.email_no_texto('oi' || '@novo.exemplo.com.br') IS NULL AND ml.email_no_texto('contato' || '@rxsync.com.br') IS NULL, 'o endereço trocado';
  -- A versão velha saiu da guarda: o link dela também. E sem o fato, nada é o link nem o e-mail da casa.
  DELETE FROM ml.conhecimento WHERE marca = 'rxsync' AND NOT atual;
  ASSERT NOT ml.tem_o_link('rxsync', 'https://rxsync.com.br/contratar.html'), 'o link que saiu da guarda';
  UPDATE ml.conhecimento SET fatos = CASE commit_git WHEN 'abc6331' THEN '{"link_teste": ""}'::jsonb END;
  ASSERT NOT ml.tem_o_link('rxsync', 'https://novo.exemplo.com.br/teste/?de=maria') AND NOT ml.tem_o_link('rxsync', '') AND ml.email_no_texto('oi' || '@novo.exemplo.com.br') = 'oi' || '@novo.exemplo.com.br', 'sem o fato';
END
$t$;
-- 4. O arquivo não entra com um link que não dá para reconhecer.
\set confere `awk '/^DO [$]do[$]/{p=1} p; p&&/^[$]do[$];/{exit}' sql/374_link_do_teste_pelo_fato.sql`
SELECT set_config('teste.confere', :'confere', true) \g /dev/null
DO $t$
BEGIN
  EXECUTE current_setting('teste.confere'); ASSERT false, 'entrou sem o link';
EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM LIKE 'o link do teste que a RXSync publicou%Nada mudou.', 'a mensagem: ' || SQLERRM;
END
$t$;
ROLLBACK;
