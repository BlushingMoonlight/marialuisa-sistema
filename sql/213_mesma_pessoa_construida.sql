-- 213_mesma_pessoa_construida.sql — O touch point `geral.mesma_pessoa` passa a construído, ainda desligado (DEC-452;
-- travas 87 e 133; seção 11 do docs/fluxo/crm.md).
-- O que é: o último PR da mesma pessoa com outro número. A base no banco (sql/209, sql/211), a sugestão pelo 21, o aviso
-- pelo 30, o relógio pelo 02, as frases do Jean pelo 17 e a ficha do site pelo 93 (sql/212) saíram, todos atrás deste
-- touch point; com isso, ele está construído. Continua desligado: desligado, toda função da mesma pessoa devolve
-- "desligado" antes de tudo, e nada muda. Só o Jean liga, com "liga geral.mesma_pessoa" e o "pode" (trava 87).
-- Quem usa: o comando de ligar touch point (só liga o que está construído).
-- Pode rodar de novo: sim. UPDATE só do que falta.
-- Muda dado: só a marca construido do geral.mesma_pessoa. Nada é apagado, e o ligado não muda.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.touch_points SET construido = true WHERE nome = 'geral.mesma_pessoa' AND NOT construido;
