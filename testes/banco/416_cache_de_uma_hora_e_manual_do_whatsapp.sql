-- Teste: o cache de 1 hora ligado e o manual das ordens pelo WhatsApp (sql/416; DEC-677), com os manuais de verdade do repositório.
\set projeto `cat manuais/projeto.md`
\set detalhe `cat manuais/projeto_detalhe.md`
BEGIN;
CREATE TEMP TABLE t416 AS SELECT :'projeto'::text AS projeto, :'detalhe'::text AS detalhe;
DO $t$
DECLARE m text; x text; p text; d text;
BEGIN
  ASSERT (SELECT cache_1h FROM ml.ia_config WHERE id), 'o cache de 1 hora não ligou';
  SELECT projeto, detalhe INTO p, d FROM t416;
  PERFORM ml.publicar_manual('projeto', p, repeat('a', 40)); PERFORM ml.publicar_manual('projeto_detalhe', d, repeat('a', 40));
  m := ml.manual_do_whatsapp();
  -- O projeto vai inteiro, na frente: é onde mora todo limite que protege alguém.
  ASSERT starts_with(m, ml.ler_manual('projeto')), 'o projeto não veio inteiro';
  -- Cada seção que fica de fora existe no detalhe, e o texto dela não vai; o aviso diz o título.
  FOREACH x IN ARRAY ARRAY['2. ', '4.3 ', '5.1 ', '10. ', '12. ', '13. ', '18. ', '19. '] LOOP
    ASSERT strpos(d, E'\n## ' || x) > 0, 'o detalhe não tem mais a seção ' || x;
    ASSERT strpos(m, E'\n## ' || x) = 0, 'a seção ' || x || ' foi junto';
  END LOOP;
  ASSERT m LIKE '%são só do Projeto e não vieram: 2. A pesquisa e a consulta livre; 4.3 %; 19. O e-mail, pelo Resend.%', 'o aviso do que ficou de fora';
  -- Todas as outras vão, e inteiras.
  FOR x IN SELECT s FROM regexp_split_to_table(d, E'\n(?=## )') WITH ORDINALITY q(s, n) WHERE n > 1 AND s !~ '^## (2\.|4\.3|5\.1|10\.|12\.|13\.|18\.|19\.) ' LOOP
    ASSERT strpos(m, rtrim(ml.com_os_fatos(NULL, x), E'\n ')) > 0, 'faltou ou mudou a seção ' || left(x, 60);
  END LOOP;
  -- O que a ordem pelo WhatsApp usa: os comandos, o CRM, a secretária, os números da prospecção e a seção dela.
  ASSERT m LIKE '%## 4. Os comandos%' AND m LIKE '%## 4.4 O "atualizar o CRM"%' AND m LIKE '%## 10.1 Os números%' AND m LIKE '%## 11. A secretária%' AND m LIKE '%## 16. Pelo WhatsApp do Jean%', 'falta o que a ordem usa';
  ASSERT length(m) < 0.75 * (length(p) + length(d)), 'não encurtou: ' || length(m);
  RAISE NOTICE 'o manual do WhatsApp: % letras, de %', length(m), length(p) + length(d);
  -- Sem manual publicado, vazio, e o 17 segue só com as regras.
  DELETE FROM ml.manuais WHERE papel IN ('projeto', 'projeto_detalhe');
  ASSERT ml.manual_do_whatsapp() IS NULL, 'sem manual, tinha de ser vazio';
  ASSERT NOT has_function_privilege('public', 'ml.manual_do_whatsapp()', 'EXECUTE'), 'aberta a quem é de fora';
END
$t$;
ROLLBACK;
