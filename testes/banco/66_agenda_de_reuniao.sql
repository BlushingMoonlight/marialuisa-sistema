-- Teste: a agenda de reunião do Jean (DEC-202). A faixa padrão (segunda e quinta, das 9h às 11h e das 13h30 às 20h);
-- o "não posso" do dia inteiro e de um pedaço; o "só neste horário", que troca a faixa daquele dia; o comando 55, que
-- confere tudo e recusa com um motivo fixo; a leitura do Projeto; a exceção que vence passado o dia. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; seg date; qui date; ter date; hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; ex bigint; est jsonb;
BEGIN
  -- A faixa padrão.
  ASSERT (SELECT array_agg(dia || ' ' || to_char(inicio, 'HH24:MI') || '-' || to_char(fim, 'HH24:MI') ORDER BY dia, inicio) FROM ml.reuniao_faixas)
    = ARRAY['1 09:00-11:00', '1 13:30-20:00', '4 09:00-11:00', '4 13:30-20:00'], 'a faixa padrão';
  ASSERT (SELECT duracao_min = 30 AND antecedencia_min = 120 AND ate_dias = 30 FROM ml.reuniao_config), 'os números padrão';
  seg := hoje + 7; WHILE extract(isodow FROM seg) <> 1 LOOP seg := seg + 1; END LOOP;
  qui := seg + 3; ter := seg + 1;
  ASSERT ml.cabe_na_faixa(seg, '09:00', '09:30', NULL) AND ml.cabe_na_faixa(seg, '10:30', '11:00', NULL) AND ml.cabe_na_faixa(seg, '19:30', '20:00', NULL), 'segunda';
  ASSERT NOT ml.cabe_na_faixa(seg, '10:45', '11:15', NULL) AND NOT ml.cabe_na_faixa(seg, '12:00', '12:30', NULL) AND NOT ml.cabe_na_faixa(seg, '13:00', '13:30', NULL), 'o intervalo';
  ASSERT ml.cabe_na_faixa(qui, '14:00', '14:30', NULL) AND NOT ml.cabe_na_faixa(ter, '10:00', '10:30', NULL), 'quinta sim, terça não';

  -- "Quinta não posso": a quinta inteira sai.
  r := ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'nao_posso', 'dia', to_char(qui, 'YYYY-MM-DD')));
  ASSERT r->>'ok' = 'true' AND (r->>'excecao_id') IS NOT NULL, 'o não posso: ' || r::text;
  ASSERT NOT ml.cabe_na_faixa(qui, '09:00', '09:30', NULL) AND NOT ml.cabe_na_faixa(qui, '14:00', '14:30', NULL), 'a quinta continuou';
  -- "Segunda só de tarde": o pedaço da manhã sai.
  r := ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'nao_posso', 'dia', to_char(seg, 'YYYY-MM-DD'), 'inicio', '00:00', 'fim', '12:00'));
  ASSERT r->>'ok' = 'true', 'o pedaço';
  ASSERT NOT ml.cabe_na_faixa(seg, '09:00', '09:30', NULL) AND ml.cabe_na_faixa(seg, '14:00', '14:30', NULL), 'a manhã de segunda';
  -- "Na terça dá das 15h às 17h": o dia fora da faixa abre só nesse horário.
  r := ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'so_neste_horario', 'dia', to_char(ter, 'YYYY-MM-DD'), 'inicio', '15:00', 'fim', '17:00'));
  ASSERT r->>'ok' = 'true', 'o só neste horário';
  ASSERT ml.cabe_na_faixa(ter, '15:00', '15:30', NULL) AND ml.cabe_na_faixa(ter, '16:30', '17:00', NULL) AND NOT ml.cabe_na_faixa(ter, '10:00', '10:30', NULL), 'a terça';
  ex := (r->>'excecao_id')::bigint;

  -- O que não vale é recusado e anotado, sem mudar nada.
  ASSERT ml.mudar_agenda_reuniao('{"acao": "apagar_tudo"}')->>'motivo' = 'acao_invalida', 'a ação';
  ASSERT ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'nao_posso', 'dia', to_char(hoje - 1, 'YYYY-MM-DD')))->>'motivo' = 'dia_invalido', 'o dia que passou';
  ASSERT ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'nao_posso', 'dia', '2026-02-30'))->>'motivo' = 'dia_invalido', 'o dia que não existe';
  ASSERT ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'nao_posso', 'dia', to_char(hoje + 90, 'YYYY-MM-DD')))->>'motivo' = 'dia_invalido', 'longe demais';
  ASSERT ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'so_neste_horario', 'dia', to_char(ter, 'YYYY-MM-DD'), 'inicio', '15:00'))->>'motivo' = 'horario_invalido', 'sem o fim';
  ASSERT ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'nao_posso', 'dia', to_char(ter, 'YYYY-MM-DD'), 'inicio', '25:00', 'fim', '26:00'))->>'motivo' = 'horario_invalido', 'a hora que não existe';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": [{"dia": 2, "inicio": "10:00", "fim": "09:00"}]}')->>'motivo' = 'faixa_invalida', 'o fim antes';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": [{"dia": 8, "inicio": "09:00", "fim": "10:00"}]}')->>'motivo' = 'faixa_invalida', 'o dia 8';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": []}')->>'motivo' = 'faixa_invalida', 'a faixa vazia';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "faixa"}')->>'motivo' = 'faixa_invalida', 'sem a faixa';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": [{"dia": 2, "inicio": "09:00", "fim": "12:00"}, {"dia": 2, "inicio": "11:00", "fim": "13:00"}]}')->>'motivo' = 'faixa_cruzada', 'cruzada';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": [{"dia": 2, "inicio": "09:00", "fim": "12:00"}], "duracao_min": 5}')->>'motivo' = 'numero_invalido', 'a duração';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "tirar_excecao", "excecao_id": "999999"}')->>'motivo' = 'nao_achei', 'a exceção que não existe';
  ASSERT (SELECT array_agg(dia || ' ' || to_char(inicio, 'HH24:MI') ORDER BY dia, inicio) FROM ml.reuniao_faixas) = ARRAY['1 09:00', '1 13:30', '4 09:00', '4 13:30'], 'a recusa mudou a faixa';
  ASSERT (SELECT NOT feito AND motivo = 'nao_achei' FROM ml.comandos WHERE comando = 'mudar_agenda' ORDER BY id DESC LIMIT 1), 'a recusa não foi anotada';

  -- A leitura do Projeto: a faixa, os números e as exceções que ainda valem.
  est := ml.ler_estado()->'agenda_reuniao';
  ASSERT jsonb_array_length(est->'faixas') = 4 AND jsonb_array_length(est->'excecoes') = 3 AND (est->>'duracao_min')::int = 30, 'a leitura: ' || est::text;
  ASSERT (SELECT bool_or(e->>'tipo' = 'nao_posso' AND e->>'inicio' IS NULL) FROM jsonb_array_elements(est->'excecoes') e), 'o dia inteiro';

  -- Tirar a exceção.
  r := ml.mudar_agenda_reuniao(jsonb_build_object('acao', 'tirar_excecao', 'excecao_id', ex::text));
  ASSERT r->>'ok' = 'true' AND NOT ml.cabe_na_faixa(ter, '15:00', '15:30', NULL), 'tirar: ' || r::text;

  -- A faixa nova troca a inteira, com os números.
  r := ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": [{"dia": 2, "inicio": "08:00", "fim": "12:00"}, {"dia": 5, "inicio": "14:00", "fim": "18:00"}], "duracao_min": 45, "ate_dias": 20}');
  ASSERT r->>'ok' = 'true', 'a faixa nova: ' || r::text;
  ASSERT ml.cabe_na_faixa(ter, '08:00', '08:45', NULL) AND NOT ml.cabe_na_faixa(seg + 7, '14:00', '14:30', NULL), 'a faixa nova vale';
  ASSERT (SELECT duracao_min = 45 AND ate_dias = 20 AND antecedencia_min = 120 FROM ml.reuniao_config), 'os números novos';

  -- Passado o dia, a exceção sai (o 09, pela ml.vencer_reservas).
  INSERT INTO ml.reuniao_excecoes (dia, tipo) VALUES (hoje - 1, 'nao_posso');
  PERFORM ml.vencer_reservas();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.reuniao_excecoes WHERE dia < hoje), 'a exceção vencida ficou';
  ASSERT EXISTS (SELECT 1 FROM ml.reuniao_excecoes WHERE dia >= hoje), 'a exceção que vale saiu';
END
$t$;
ROLLBACK;
