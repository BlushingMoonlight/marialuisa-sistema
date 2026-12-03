-- Teste: o recado avulso a um número novo também pelo Projeto (DEC-169). O detalhe da origem diz por onde o Jean
-- pediu: "pelo Projeto" ou "pelo WhatsApp dele" (sem a marca, como antes); pelo Projeto, o número que apareceu numa
-- conversa é recusado. As outras regras do recado avulso são as do
-- 31_recado_avulso.sql. Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('projeto' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 5) n;
DO $t$
DECLARE r jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  -- Pelo Projeto.
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('tipo', 'empresa', 'nome', 'Loja de teste',
         'numero', '11 98765-' || '0721', 'numero_hmac', (SELECT x FROM h WHERE n = 1), 'via', 'projeto')), 'Oi, aqui é a Maria Luísa, assistente do Jean');
  ASSERT (r->>'ok')::boolean, 'o recado pelo Projeto não saiu: ' || r::text;
  ASSERT (SELECT origem = 'indicacao_jean' AND origem_detalhe LIKE 'recado avulso que o Jean pediu pelo Projeto em %'
          FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n = 1)), 'a origem não diz que veio do Projeto';
  -- Pelo WhatsApp dele.
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('numero', '11 98765-' || '0722',
         'numero_hmac', (SELECT x FROM h WHERE n = 2), 'via', 'whatsapp')), 'Oi, aqui é a Maria Luísa, assistente do Jean');
  ASSERT (SELECT origem_detalhe LIKE 'recado avulso que o Jean pediu pelo WhatsApp dele em %'
          FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n = 2)), 'a origem não diz que veio do WhatsApp';
  -- Sem a marca, como antes.
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('numero', '11 98765-' || '0723',
         'numero_hmac', (SELECT x FROM h WHERE n = 3))), 'Oi, aqui é a Maria Luísa, assistente do Jean');
  ASSERT (SELECT origem_detalhe LIKE 'recado avulso que o Jean pediu pelo WhatsApp dele em %'
          FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n = 3)), 'sem a marca, a origem mudou';
  -- Pelo Projeto, o número que apareceu numa conversa não entra; pelo WhatsApp (o 17 conferiu que o Jean o escreveu), entra.
  INSERT INTO ml.numeros_citados (numero_hmac) VALUES ((SELECT x FROM h WHERE n = 4)), ((SELECT x FROM h WHERE n = 5));
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('numero', '11 98765-' || '0724',
         'numero_hmac', (SELECT x FROM h WHERE n = 4), 'via', 'projeto')), 'Oi, aqui é a Maria Luísa, assistente do Jean');
  ASSERT NOT (r->>'ok')::boolean AND r->'recusas'->0->>'motivo' = 'numero_de_conversa', 'o número de conversa passou pelo Projeto: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n = 4)), 'o número de conversa virou contato';
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('numero', '11 98765-' || '0725',
         'numero_hmac', (SELECT x FROM h WHERE n = 5), 'via', 'whatsapp')), 'Oi, aqui é a Maria Luísa, assistente do Jean');
  ASSERT (r->>'ok')::boolean, 'pelo WhatsApp, o número de conversa foi recusado: ' || r::text;
END
$t$;
ROLLBACK;
