-- Teste: o que a pessoa diz depois do horário entra na mesma ficha e chega ao Jean, até 2 vezes (DEC-670, sql/409). Dados inventados.
BEGIN;
DO $t$
DECLARE av bigint; k bigint; r jsonb;
BEGIN
  ASSERT ml.mesmo_horario('Reunião por vídeo na quinta, 07/01, às 18h, a confirmar', 'quinta às 18h, só se a visita não for cobrada'), 'o mesmo horário com outras palavras';
  ASSERT ml.mesmo_horario('terça, dia 5, às 15:00', 'terça às 15h'), '15:00 e 15h';
  ASSERT ml.mesmo_horario('mandar por e-mail', 'mandar por e-mail'), 'o texto igual';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'quinta às 18h30'), 'outro minuto';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'sexta às 18h'), 'outro dia da semana';
  ASSERT NOT ml.mesmo_horario('sábado, 02/01, às 10h', 'sábado, 09/01, às 10h'), 'outra data';
  ASSERT NOT ml.mesmo_horario('quinta às 15h', 'terça às 10h, por vídeo'), 'outro horário';
  ASSERT NOT ml.mesmo_horario('às 10h', 'às 10h, por vídeo'), 'sem o dia não dá para dizer que é o mesmo';
  ASSERT NOT ml.mesmo_horario(NULL, 'terça às 10h'), 'o vazio não é igual';
  -- Mudou, desmarcou, mais de uma hora, mais de um dia, outra semana ou outro período: nunca é o mesmo.
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'mudou de quinta às 18h para quinta às 19h'), 'mudou a hora';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'quinta às 18h não dá mais, sexta às 9h'), 'não dá mais';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'desmarcou a de quinta às 18h'), 'desmarcou';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'quinta às 18h, mas não pode mais'), 'não pode';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'cancelou quinta às 18h'), 'cancelou';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'quer remarcar a de quinta às 18h'), 'remarcar';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'quinta da outra semana às 18h'), 'outra semana';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'quinta que vem às 18h'), 'semana que vem';
  ASSERT NOT ml.mesmo_horario('07/01, às 10h', '07/01 às 10h da noite'), 'outro período do dia';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'quinta às 18h ou às 19'), 'duas horas';
  ASSERT NOT ml.mesmo_horario('quinta às 18h', 'quinta ou sexta às 18h'), 'dois dias da semana';
  ASSERT NOT ml.mesmo_horario('07/01 às 10h', '07/01 ou 08/01 às 10h'), 'duas datas';
  ASSERT NOT ml.mesmo_horario('07/01 às 10h', '07/02 às 10h'), 'outro mês';
  ASSERT ml.mesmo_horario('quinta às 20h', 'quinta, dia 7, 8h da noite'), '20h e 8h da noite';
  ASSERT ml.mesmo_horario('quinta, 07/01, às 18:30h', 'quinta 18h30 07/01, a esposa vai junto'), '18:30h e 18h30';
  ASSERT ml.mesmo_horario('quinta 18h 07/01', 'quinta, dia 7, às 18 horas'), 'a data depois da hora não é minuto';

  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'Quem chega pelo site', 'moradores', 'a AVX', false, 'prospeccao', 'avx') RETURNING id INTO av;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (av, 'pessoa', 'Pessoa de teste', '55119876' || '40901', encode(sha256('ficha409'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', 'lead') RETURNING id INTO k;
  r := ml.gravar_ficha(k, 'lead', 'luz e cortina, apartamento pronto', NULL, NULL, NULL, 'Reunião na quinta, 07/01, às 18h, a confirmar');
  ASSERT r->>'aviso' = 'ficha_de_passagem', 'a ficha não avisou';
  -- Igual: silêncio.
  ASSERT ml.gravar_ficha(k, 'lead', 'luz e cortina, apartamento pronto', NULL, NULL, NULL, 'Reunião na quinta, 07/01, às 18h, a confirmar') IS NULL, 'a ficha igual avisou';
  -- A condição nova, no mesmo horário: entra e avisa, sem dizer que o horário mudou.
  r := ml.gravar_ficha(k, 'lead', NULL, NULL, NULL, 'só vai se a visita não for cobrada', 'quinta às 18h, responder antes se a visita é cobrada');
  ASSERT r->>'detalhe' LIKE 'o horário é o mesmo, e a pessoa disse mais.%visita não for cobrada%', 'a condição não chegou: ' || COALESCE(r::text, 'nulo');
  ASSERT (SELECT dor LIKE 'luz%' AND objecoes LIKE 'só vai se%' AND acrescimos = 1 FROM ml.fichas_passagem WHERE contato_id = k), 'a ficha perdeu o que já tinha';
  -- A segunda avisa; a terceira só guarda.
  ASSERT ml.gravar_ficha(k, 'lead', NULL, NULL, 'a esposa vai junto', NULL, 'quinta às 18h') IS NOT NULL, 'o segundo acréscimo não avisou';
  ASSERT ml.gravar_ficha(k, 'lead', NULL, NULL, 'a esposa e o arquiteto', NULL, 'quinta às 18h') IS NULL, 'avisou mais de 2 vezes';
  ASSERT (SELECT quem_decide = 'a esposa e o arquiteto' FROM ml.fichas_passagem WHERE contato_id = k), 'o terceiro acréscimo não foi guardado';
  -- O dado de saúde continua fora; outro horário continua avisando.
  PERFORM ml.gravar_ficha(k, 'lead', NULL, NULL, NULL, 'está em tratamento de câncer', 'quinta às 18h');
  ASSERT (SELECT objecoes LIKE 'só vai se%' FROM ml.fichas_passagem WHERE contato_id = k), 'o dado de saúde entrou';
  r := ml.gravar_ficha(k, 'lead', NULL, NULL, NULL, NULL, 'sexta, 08/01, às 9h');
  ASSERT r->>'detalhe' LIKE 'o horário mudou%', 'o horário novo não avisou';
END
$t$;
ROLLBACK;
