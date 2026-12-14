-- Teste: a janela padrão (sql/080, DEC-263). De segunda a sexta, das 8h às 19h; no sábado, das 8h às 12h; no domingo,
-- nada. A missão sem janela nasce com a padrão (pelo criar missão, pela secretária e por qualquer INSERT), e o contato
-- sem horário deixa de ser recusado; a janela que o Jean deu fica como está (a das 9h continua às 9h); o "mudar janela"
-- volta ao padrão e aceita as faixas; a cerca sem janela fica com a padrão; o relatório espera o fim da faixa do dia.
-- Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; m9 bigint; s bigint;
  p jsonb := ml.janela_padrao();
  -- 07/12/2026 é uma segunda; 12/12, um sábado; 13/12, um domingo (horário de Brasília).
  seg timestamptz := timestamp '2026-12-07 00:00' AT TIME ZONE 'America/Sao_Paulo';
  sab timestamptz := timestamp '2026-12-12 00:00' AT TIME ZONE 'America/Sao_Paulo';
  dom timestamptz := timestamp '2026-12-13 00:00' AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  PERFORM ml.marcar_numero(true);

  -- A padrão.
  ASSERT ml.janela_valida(p), 'a padrão não vale';
  ASSERT NOT ml.dentro_da_janela(p, seg + interval '7 hours 59 minutes'), 'segunda antes das 8h';
  ASSERT ml.dentro_da_janela(p, seg + interval '8 hours'), 'segunda às 8h';
  ASSERT ml.dentro_da_janela(p, seg + interval '18 hours 59 minutes'), 'segunda às 18h59';
  ASSERT NOT ml.dentro_da_janela(p, seg + interval '19 hours'), 'segunda às 19h';
  ASSERT ml.dentro_da_janela(p, seg + interval '4 days 8 hours'), 'sexta às 8h';
  ASSERT ml.dentro_da_janela(p, sab + interval '8 hours'), 'sábado às 8h';
  ASSERT ml.dentro_da_janela(p, sab + interval '11 hours 59 minutes'), 'sábado às 11h59';
  ASSERT NOT ml.dentro_da_janela(p, sab + interval '12 hours'), 'sábado ao meio-dia';
  ASSERT NOT ml.dentro_da_janela(p, sab + interval '7 hours 30 minutes'), 'sábado antes das 8h';
  ASSERT NOT ml.dentro_da_janela(p, dom + interval '10 hours'), 'domingo';
  ASSERT ml.fim_da_janela(p, seg + interval '10 hours') = time '19:00', 'o fim da segunda';
  ASSERT ml.fim_da_janela(p, sab + interval '10 hours') = time '12:00', 'o fim do sábado';
  ASSERT ml.fim_da_janela(p, dom + interval '10 hours') IS NULL, 'o domingo sem fim';

  -- A forma com faixas: o que não vale.
  ASSERT NOT ml.janela_valida('{"faixas": []}'), 'faixas vazias';
  ASSERT NOT ml.janela_valida('{"faixas": [{"inicio": "12:00", "fim": "08:00"}]}'), 'o fim antes do início';
  ASSERT NOT ml.janela_valida('{"faixas": [{"inicio": "08:00"}]}'), 'a faixa sem fim';
  ASSERT NOT ml.janela_valida('{"faixas": [{"inicio": "08:00", "fim": "12:00", "dias": [8]}]}'), 'o dia 8';
  ASSERT NOT ml.janela_valida('{"faixas": [{"inicio": "08:00", "fim": "12:00", "x": 1}]}'), 'a chave a mais na faixa';
  ASSERT NOT ml.janela_valida('{"faixas": [{"inicio": "08:00", "fim": "12:00"}], "inicio": "08:00"}'), 'a chave ao lado das faixas';
  ASSERT NOT ml.janela_valida('{"faixas": [{"faixas": []}]}'), 'faixa dentro de faixa';
  ASSERT ml.janela_valida('{"inicio": "09:00", "fim": "18:00", "dias": [1, 2, 3, 4, 5]}'), 'a faixa só continua valendo';
  ASSERT ml.dentro_da_janela(NULL, dom), 'sem janela (o horário do contato) continua cabendo';

  -- O criar missão sem janela: a padrão, e o contato sem horário entra.
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false}',
         jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa Janela','numero','11 3456-' || '0841',
           'numero_hmac',encode(sha256('j841'::bytea), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  ASSERT (r->>'ok')::boolean, 'a missão sem janela não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT janela FROM ml.missoes WHERE id = m) = p, 'a missão sem janela ficou sem a padrão';
  -- A janela null em JSON conta como sem janela: a padrão.
  r := ml.criar_missao('{"objetivo":"Orçamento de teste 2","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":null}',
         jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa Janela 2','numero','11 3456-' || '0843',
           'numero_hmac',encode(sha256('j843'::bytea), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste','horario_atendimento',null)));
  ASSERT (r->>'ok')::boolean AND (SELECT janela FROM ml.missoes WHERE id = (r->>'missao_id')::bigint) = p, 'a janela null: ' || r::text;

  -- A janela que o Jean deu fica como está: das 9h, a mensagem espera as 9h.
  r := ml.criar_missao('{"objetivo":"Retomada de teste","publico":"p","em_nome_de":"o RXSync","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5],"inicio":"09:00","fim":"18:00"}}',
         jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa Janela','numero','11 3456-' || '0842',
           'numero_hmac',encode(sha256('j842'::bytea), 'hex'),'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m9 := (r->>'missao_id')::bigint;
  ASSERT (SELECT janela->>'inicio' FROM ml.missoes WHERE id = m9) = '09:00', 'a janela do Jean mudou';
  ASSERT NOT ml.dentro_da_janela((SELECT janela FROM ml.missoes WHERE id = m9), seg + interval '8 hours 30 minutes'), 'a das 9h saiu às 8h30';
  ASSERT ml.dentro_da_janela((SELECT janela FROM ml.missoes WHERE id = m9), seg + interval '9 hours'), 'a das 9h não saiu às 9h';

  -- Qualquer INSERT sem janela (a secretária, do 013) fica com a padrão.
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('em_andamento', 'o', 'p', 'o Jean', false)
  RETURNING id INTO s;
  ASSERT (SELECT janela FROM ml.missoes WHERE id = s) = p, 'o INSERT sem janela ficou sem a padrão';
  r := ml.comando_criar_missao('{"papel":"secretaria","objetivo":"Atender","publico":"quem escreve","em_nome_de":"o Jean","aprovar_antes":false}', '[]', '');
  ASSERT (r->>'ok')::boolean, 'a secretária não ligou: ' || r::text;
  ASSERT (SELECT janela FROM ml.missoes WHERE id = (r->>'missao_id')::bigint) = p, 'a secretária ficou sem a padrão';

  -- A missão permanente nasce com a padrão.
  s := ml.missao_permanente('rxsync');
  ASSERT (SELECT janela FROM ml.missoes WHERE id = s) = p, 'a permanente sem a padrão: ' || COALESCE((SELECT janela::text FROM ml.missoes WHERE id = s), s::text);

  -- O "mudar janela": volta ao padrão, aceita as faixas e recusa a faixa errada.
  ASSERT (ml.mudar_janela(m9, '{"padrao": true}')->>'ok')::boolean, 'o padrão recusado';
  ASSERT (SELECT janela FROM ml.missoes WHERE id = m9) = p, 'o padrão não gravou';
  r := ml.mudar_janela(m9, '{"faixas": [{"dias": [1, 3], "inicio": "10:00", "fim": "12:00"}, {"dias": [6], "inicio": "09:00", "fim": "11:00"}]}');
  ASSERT (r->>'ok')::boolean, 'as faixas recusadas: ' || r::text;
  ASSERT ml.dentro_da_janela((SELECT janela FROM ml.missoes WHERE id = m9), sab + interval '10 hours'), 'a faixa do sábado';
  ASSERT NOT ml.dentro_da_janela((SELECT janela FROM ml.missoes WHERE id = m9), seg + interval '1 day 10 hours'), 'a terça fora';
  ASSERT ml.mudar_janela(m9, '{"faixas": [{"inicio": "12:00", "fim": "10:00"}]}')->>'motivo' = 'janela_invalida', 'a faixa ao contrário';
  ASSERT ml.mudar_janela(m9, '{"padrao": false}')->>'motivo' = 'janela_invalida', 'o padrão falso';
  ASSERT ml.mudar_janela(m9, '{"inicio": "10:00", "fim": "09:00"}')->>'motivo' = 'janela_invalida', 'a faixa só ao contrário';
  ASSERT (ml.mudar_janela(m9, '{"inicio": "09:00", "fim": "18:00"}')->>'ok')::boolean, 'a faixa só';
  ASSERT (SELECT janela FROM ml.missoes WHERE id = m9) = '{"inicio": "09:00", "fim": "18:00"}', 'a faixa só não gravou';
END
$t$;
ROLLBACK;

-- A cerca sem janela fica com a padrão; o relatório espera o fim da faixa do dia.
BEGIN;
DO $t$
DECLARE
  r jsonb;
  ab jsonb := '{"rxsync": ["Boa tarde! Quem cuida das mensagens da clínica fora do horário?"]}';
  cerca jsonb := jsonb_build_object('frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'aberturas', ab);
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca || '{"janela": {"inicio": "10:00"}}'))->>'motivo' = 'janela_invalida', 'a janela pela metade';
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca));
  ASSERT (r->>'ok')::boolean, 'a cerca sem janela recusada: ' || r::text;
  -- Sem a janela do Jean, a da empresa: a padrão só nos dias úteis, sem o sábado (DEC-418).
  ASSERT (SELECT janela FROM ml.cerca WHERE id) = '{"faixas": [{"dias": [1, 2, 3, 4, 5], "inicio": "08:00", "fim": "19:00"}]}'::jsonb, 'a cerca sem a padrão dos dias úteis';
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca || '{"janela": {"faixas": [{"inicio": "09:00", "fim": "17:00"}]}}'));
  ASSERT (r->>'ok')::boolean, 'a cerca com faixas recusada: ' || r::text;
  ASSERT (SELECT janela FROM ml.cerca WHERE id) = '{"faixas": [{"inicio": "09:00", "fim": "17:00"}]}', 'a cerca com faixas';
END
$t$;
ROLLBACK;
