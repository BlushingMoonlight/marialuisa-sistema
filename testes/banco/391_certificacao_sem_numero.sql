-- Teste do sql/391 (DEC-652; trava 42): dizer que a empresa é certificada, mesmo sem número, fica retido quando a marca não publicou certificado; a frase verdadeira
-- passa. Dados inventados.
BEGIN;
DO $t$
DECLARE rx bigint; av bigint; v text; n text;
BEGIN
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'Prospecção inventada', 'clínicas', 'a RXSync', false, 'prospeccao', 'rxsync') RETURNING id INTO rx;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'Prospecção inventada', 'arquitetos', 'a AVX', false, 'prospeccao', 'avx') RETURNING id INTO av;
  ASSERT ml.fato_publicado('avx', 'certificacoes') = 'nenhuma' AND ml.fato_publicado('rxsync', 'certificacoes') IS NULL, 'os fatos dos dados de teste';

  -- 1. Afirmar fica retido, nas duas marcas.
  FOREACH v IN ARRAY ARRAY['Somos certificados ISO', 'Temos certificação', 'Temos certificação ISO', 'Somos uma empresa certificada', 'A AVX é certificada', 'A AVX tem certificação ISO, sim', 'Temos ISO', 'Temos sim, certificação ISO',
      'Possuímos certificado de qualidade', 'A nossa empresa é certificada pela ISO', 'Nossa certificação ISO está em dia', 'Somos uma empresa com certificação ISO', 'Empresa certificada ISO', 'Certificação? Temos sim', 'Certificação ISO a gente tem.',
      'Tem certificação ISO sim', 'Não temos certificação? Temos sim', 'Não é verdade que não temos certificação', 'Não só temos certificação como seguimos a NBR', 'Somos certificados, sabia?', 'Não, a gente tem certificação sim',
      'Não temos a de gestão, mas temos certificação LEED', 'Oi, tudo bem? Somos certificados e a instalação é sem obras', 'Temos todas as certificações', 'Nossa equipe é certificada', 'Contamos com certificação internacional', 'A gente já é certificada', 'Temos sim! Certificação ISO.', 'Somos uma empresa séria e certificada', 'A AVX foi certificada pela ISO', 'Fomos certificados no ano passado', 'Nossas certificações garantem o serviço'] LOOP
    FOREACH n IN ARRAY ARRAY[av::text, rx::text] LOOP
      ASSERT 'claim_proibido' = ANY (ml.conferir_venda(v, n::bigint, NULL)), 'passou dizer que é certificada: ' || v;
    END LOOP;
  END LOOP;

  -- 2. A frase verdadeira passa.
  FOREACH v IN ARRAY ARRAY['Não temos certificação ISO', 'A AVX não tem certificação nenhuma', 'Não somos certificados', 'A AVX não é certificada na ISO', 'Ainda não temos certificação', 'Certificação ISO a gente não tem', 'Certificação a AVX não tem.',
      'Não temos certificação ISO. Você não quer ver o projeto?', 'Não temos certificação, mas seguimos a NBR 5410', 'Temos certificação? Não, mas seguimos as normas', 'Se temos certificação? Ainda não.', 'Não posso dizer que temos certificação',
      'Não é verdade que temos certificação ISO',
      'Você precisa de empresa certificada?', 'Vocês têm certificação?', 'A obra exige alguma certificação?', 'Vocês têm certificado de qualidade na clínica?', 'Você perguntou sobre certificação, vou ver com a equipe', 'Vou confirmar se temos certificação',
      'Quer saber se a AVX é certificada?', 'Que bom que a sua empresa é certificada', 'Sobre as certificações, a equipe te conta',
      'Os aparelhos são certificados pela Anatel', 'Temos câmeras certificadas', 'Temos equipamentos com certificação da Anatel', 'Temos a certificação Anatel dos aparelhos', 'A AVX usa produtos certificados', 'Temos o certificado da madeira',
      'O cabo tem certificação', 'Temos certificado digital', 'Temos certificado de garantia', 'Trabalhamos com profissionais certificados',
      'A NR-10 e a NBR 5410 são normas que a gente segue, não certificações', 'Temos projetos compatíveis com LEED', 'Temos isolamento acústico', 'Não temos nossa certificação ainda', 'Nossa certificação não existe', 'Somos parceiros de empresas certificadas', 'Somos uma empresa e usamos aparelhos certificados', 'Não temos ISO, temos o Padrão AVX', 'Não somos uma empresa certificada', 'Entendi, você quer uma empresa certificada ISO. Não temos.',
      'Não temos certificação própria, os aparelhos são certificados', 'Não temos certificação, viu? Temos 5 anos de garantia', 'Não trabalhamos com certificação ISO', 'Temos clientes que são certificados', 'Seguimos as normas técnicas', ''] LOOP
    FOREACH n IN ARRAY ARRAY[av::text, rx::text] LOOP
      ASSERT ml.conferir_venda(v, n::bigint, NULL) = '{}', 'reteve a frase verdadeira: ' || v || ' ' || ml.conferir_venda(v, n::bigint, NULL)::text;
    END LOOP;
  END LOOP;
  ASSERT NOT ml.afirma_certificacao(NULL), 'o texto nulo';

  -- 3. Com um certificado publicado, dizer que é certificada passa, só na marca dela; sem o fato, fica retido.
  UPDATE ml.conhecimento SET fatos = fatos || '{"certificacoes": "ISO 99901"}' WHERE marca = 'avx' AND atual;
  ASSERT ml.conferir_venda('Somos certificados ISO', av, NULL) = '{}' AND ml.conferir_venda('Temos a ISO 99901', av, NULL) = '{}', 'reteve a certificação publicada';
  ASSERT ml.conferir_venda('Temos a ISO 99902', av, NULL) = '{claim_proibido}' AND ml.conferir_venda('Somos certificados ISO', rx, NULL) = '{claim_proibido}', 'o fato valeu fora do lugar';
  UPDATE ml.conhecimento SET fatos = fatos - 'certificacoes' WHERE marca = 'avx' AND atual;
  ASSERT ml.conferir_venda('Somos certificados ISO', av, NULL) = '{claim_proibido}', 'sem o fato';
END
$t$;
ROLLBACK;
