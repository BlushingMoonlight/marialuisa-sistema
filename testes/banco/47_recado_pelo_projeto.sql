-- Teste: o recado avulso a um número novo também pelo Projeto (DEC-169). O detalhe da origem diz por onde o Jean
-- pediu: "pelo Projeto" ou "pelo WhatsApp dele" (sem a marca, como antes). As outras regras do recado avulso são as do
-- 31_recado_avulso.sql. Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('projeto' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 3) n;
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
END
$t$;
ROLLBACK;
