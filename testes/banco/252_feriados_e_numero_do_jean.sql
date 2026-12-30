-- Dados inventados. Teste do sql/252 (DEC-501; trava 18): 1. os feriados nacionais fixos, a Páscoa e a Sexta-feira da
-- Paixão; 2. o número que o Jean passou entra na prospecção com a origem "o Jean passou" e a base legal dele, e a primeira
-- mensagem que cita o Jean ou o Google é recusada.
BEGIN;
DO $t$
BEGIN
  -- 1. Os feriados.
  ASSERT ml.domingo_de_pascoa(2026) = '2026-04-05' AND ml.domingo_de_pascoa(2027) = '2027-03-28', 'a Páscoa';
  ASSERT ml.feriado_nacional('2026-04-03') AND ml.feriado_nacional('2027-03-26'), 'a Sexta-feira da Paixão';
  ASSERT ml.feriado_nacional('2026-12-25') AND ml.feriado_nacional('2027-01-01') AND ml.feriado_nacional('2026-11-20')
     AND ml.feriado_nacional('2026-09-07') AND ml.feriado_nacional('2026-11-02'), 'os fixos';
  -- O Carnaval e o Corpus Christi passaram a contar no sql/254 (DEC-505), testados no 254.
  ASSERT NOT ml.feriado_nacional('2026-12-22') AND NOT ml.feriado_nacional(NULL), 'o dia comum não é feriado nacional';
END
$t$;
DO $t$
DECLARE
  r jsonb; b jsonb; hj text := encode(sha256('p252jean'::bytea), 'hex'); hg text := encode(sha256('p252google'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  -- 2. O número que o Jean passou.
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-0252',
         'numero_hmac',hj,'origem','indicacao_jean','origem_detalhe','conheceu numa feira','base_legal','qualquer')),
       'Oi! Achei a clínica de vocês no Google. Quem cuida da agenda?');
  ASSERT r->>'motivo' = 'abertura_cita_google', 'a abertura que diz Google passou: ' || r::text;
  r := ml.comando_criar_missao(b || jsonb_build_object('roteiro', '{"nicho": "clínicas", "abertura_b": "Oi! O Jean me passou o contato de vocês."}'::jsonb),
       jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-0252',
         'numero_hmac',hj,'origem','indicacao_jean','origem_detalhe','conheceu numa feira','base_legal','qualquer')),
       'Oi! Quem cuida da agenda da clínica hoje?');
  ASSERT r->>'motivo' = 'abertura_cita_o_jean', 'a B que cita o Jean passou: ' || r::text;
  -- A lista do Google segue podendo dizer "Google" (a regra é só para o número que o Jean passou).
  r := ml.comando_criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Google','numero','47 3456-1252',
         'numero_hmac',hg,'origem','pesquisa','origem_detalhe','Google Maps, teste','base_legal','teste')),
       'Oi! Achei a clínica de vocês no Google. Quem cuida da agenda?');
  ASSERT (r->>'ok')::boolean, 'a lista do Google foi recusada: ' || r::text;
  r := ml.comando_criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-0252',
         'numero_hmac',hj,'origem','indicacao_jean','origem_detalhe','conheceu numa feira','base_legal','qualquer')),
       'Oi! Quem cuida da agenda da clínica hoje?');
  ASSERT (r->>'ok')::boolean, 'o número que o Jean passou não entrou: ' || r::text;
  ASSERT (SELECT origem = 'indicacao_jean' AND origem_detalhe LIKE 'o Jean passou, por outro meio (não veio do Google), em %: conheceu numa feira'
                 AND base_legal = ml.base_legal_jean_passou() AND base_legal LIKE 'legítimo interesse (LGPD, art. 7º, IX)%'
          FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint), 'a origem e a base legal';
  ASSERT ml.numero_que_o_jean_passou((SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint)), 'o 21 não sabe da indicação';
  ASSERT NOT ml.numero_que_o_jean_passou((SELECT id FROM ml.contatos WHERE numero_hmac = hg)), 'o número do Google virou indicação';
END
$t$;
ROLLBACK;
