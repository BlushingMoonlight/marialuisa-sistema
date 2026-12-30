-- 204_estado_da_rxsync_construido.sql — O touch point `rxsync.estado` passa a construído, ainda desligado (DEC-440,
-- DEC-439, travas 87 e 132; seção 3.22 de docs/fluxo/negocios.md).
-- O que é: o PR da credencial do sql/203. A credencial "Estado da RXSync (x-ml-chave de leitura)" está no nó
--   "Perguntar à RXSync" do workflow 97, e o 97 fica ligado no n8n; com isso a pergunta à RXSync está construída. O
--   touch point continua desligado: desligado, a ml.estados_a_consultar devolve a lista vazia e o gatilho
--   estado_rxsync_antes não segura nada, então o 97 roda de minuto em minuto sem perguntar nada. Só o Jean liga, com
--   "liga rxsync.estado" e o "pode", depois que a RXSync ligar o lado dela (trava 87).
-- Quem usa: o comando de ligar touch point (só liga o que está construído) e o "Ler estado".
-- Pode rodar de novo: sim. UPDATE só do que falta.
-- Muda dado: só a marca construido do rxsync.estado. Nada é apagado, e o ligado não muda.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.touch_points SET construido = true WHERE nome = 'rxsync.estado' AND NOT construido;
