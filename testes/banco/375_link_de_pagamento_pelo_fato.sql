-- Teste do sql/375 (DEC-633; trava 85): só passa o link de cobrança que começa como a RXSync publicou; nenhum endereço parecido passa; sem o fato, ou
-- com um começo que não serve, nada passa; e a correção da frase velha da agenda sai depois de acertar a missão aberta. Dados inventados.
BEGIN;
DO $t$
DECLARE v text; f text;
BEGIN
  FOREACH v IN ARRAY ARRAY['https://www.asaas.com/i/inventada1', 'https://asaas.com/i/inventada1', 'https://www.asaas.com/i/a_b-9'] LOOP
    ASSERT ml.link_de_pagamento_oficial('rxsync', v), 'recusou ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['https://asaas.com.golpe.com/i/inventada1', 'https://www.asaas.com.golpe.com/i/inventada1', 'https://www.asaas.com' || '@golpe.com/i/inventada1', 'https://golpe.com' || '@www.asaas.com/i/inventada1', 'https://golpe.com/https://www.asaas.com/i/inventada1',
      'https://sandbox.asaas.com/i/inventada1', 'https://www.www.asaas.com/i/inventada1', 'http://www.asaas.com/i/inventada1', 'https://meuasaas.com/i/inventada1', 'https://wwwxasaas.com/i/inventada1', 'https://asaasxcom/i/inventada1', 'https://www.asaas.com:8443/i/inventada1',
      'https://www.asaas.com/i/', 'https://www.asaas.com/i/abc', 'https://www.asaas.com/i/inventada1/x', 'https://www.asaas.com/i/../golpe', 'https://www.asaas.com/i/inventada1?u=x', 'https://www.asaas.com/i/inventada1#x', 'https://www.asaas.com/login', 'https://WWW.ASAAS.COM/i/inventada1',
      ' https://www.asaas.com/i/inventada1', 'https://www.asaas.com/i/inventada1 ', E'https://www.asaas.com/i/inventada1\n', E'https://www.asaas.com/i/inventada1\nhttps://golpe.com', 'www.asaas.com/i/inventada1', '', 'https://www.asaas.com/i/' || repeat('a', 81)] LOOP
    ASSERT NOT ml.link_de_pagamento_oficial('rxsync', v), 'aceitou ' || v;
  END LOOP;
  ASSERT ml.link_de_pagamento_oficial('rxsync', NULL) IS FALSE AND ml.link_de_pagamento_oficial('avx', 'https://www.asaas.com/i/inventada1') IS FALSE
     AND ml.link_de_pagamento_oficial(NULL, 'https://www.asaas.com/i/inventada1') IS FALSE, 'sem o link, a marca que não cobra ou sem a marca';

  -- A RXSync trocou de quem cobra: vale o novo na hora, e o de antes deixa de passar.
  UPDATE ml.conhecimento SET fatos = fatos || '{"link_pagamento": "https://cobra.exemplo.com.br/fatura/"}' WHERE marca = 'rxsync' AND atual;
  ASSERT ml.link_de_pagamento_oficial('rxsync', 'https://cobra.exemplo.com.br/fatura/inventada1') AND ml.link_de_pagamento_oficial('rxsync', 'https://www.cobra.exemplo.com.br/fatura/inventada1')
     AND NOT ml.link_de_pagamento_oficial('rxsync', 'https://www.asaas.com/i/inventada1') AND NOT ml.link_de_pagamento_oficial('rxsync', 'https://cobraxexemplo.com.br/fatura/inventada1'), 'a troca';
  -- O começo que não serve não libera nada, nem o link igual a ele.
  FOREACH f IN ARRAY ARRAY['https://www.asaas.com', 'https://www.asaas.com/i', 'http://www.asaas.com/i/', 'www.asaas.com/i/', 'https://', 'https://www.', 'https://asaas/', 'https://x' || '@asaas.com/i/', 'https://.*/', 'https://www.asaas.com/i/?x=/', '/', 'texto'] LOOP
    UPDATE ml.conhecimento SET fatos = fatos || jsonb_build_object('link_pagamento', f) WHERE marca = 'rxsync' AND atual;
    ASSERT NOT ml.link_de_pagamento_oficial('rxsync', f || 'inventada1') AND NOT ml.link_de_pagamento_oficial('rxsync', 'https://www.asaas.com.golpe.com/i/inventada1') AND NOT ml.link_de_pagamento_oficial('rxsync', 'https://www.asaas.com/i/inventada1'), 'o começo ' || f;
  END LOOP;
  UPDATE ml.conhecimento SET fatos = fatos - 'link_pagamento' WHERE marca = 'rxsync' AND atual;
  ASSERT NOT ml.link_de_pagamento_oficial('rxsync', 'https://www.asaas.com/i/inventada1'), 'sem o fato';
  UPDATE ml.conhecimento SET fatos = fatos || '{"link_pagamento": "https://www.asaas.com/i/"}' WHERE marca = 'rxsync' AND atual;
END
$t$;

-- A correção da agenda: o banco como era (o sql/277), com uma missão aberta e uma encerrada de antes do gatilho, e o arquivo duas vezes.
\ir ../../sql/277_nota_do_chat_e_agenda.sql
ALTER TABLE ml.missoes DISABLE TRIGGER pode_dizer_agenda_certa;
INSERT INTO ml.missoes (papel, estado, negocio, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
SELECT 'prospeccao', e, 'rxsync', 'Teste 375 ' || e, 'teste', 'a RXSync', false, ARRAY['Um', 'Se usa Google Agenda ou Reservio, a assistente conecta direto.', 'Três'] FROM unnest(ARRAY['pausada', 'encerrada']) e;
ALTER TABLE ml.missoes ENABLE TRIGGER pode_dizer_agenda_certa;
\ir ../../sql/375_link_de_pagamento_pelo_fato.sql
\ir ../../sql/375_link_de_pagamento_pelo_fato.sql
DO $t$
BEGIN
  ASSERT (SELECT pode_dizer[1] = 'Um' AND pode_dizer[2] LIKE 'só com o Reservio%' AND pode_dizer[3] = 'Três' AND cardinality(pode_dizer) = 3 AND estado = 'pausada' FROM ml.missoes WHERE objetivo = 'Teste 375 pausada'), 'a missão aberta';
  ASSERT (SELECT pode_dizer[2] LIKE 'Se usa Google%' FROM ml.missoes WHERE objetivo = 'Teste 375 encerrada'), 'mexeu na encerrada';
  ASSERT to_regprocedure('ml.corrigir_agenda_do_google(text)') IS NULL AND to_regprocedure('ml.pode_dizer_agenda_certa()') IS NULL
     AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'pode_dizer_agenda_certa'), 'a correção ficou';
END
$t$;
ROLLBACK;
