-- 103_credenciais_painel_e_saidas.sql — O painel de TV e as saídas da AVX e do RXSync construídos (DEC-298; DEC-296 e
-- DEC-297; travas 70, 93 e 94). As credenciais existem no n8n dela: o 84 entra no banco como o ml_painel, pela
-- "Banco da Maria Luísa (painel)", e o 94 avisa a AVX e o RXSync, cada um com a sua credencial x-ml-chave. Os três touch
-- points passam a construídos e continuam desligados: cada um liga só pelo comando do Jean, com o "pode" (trava 87).
-- Quem usa: o 84 (ml.painel_pedido, pelo geral.painel) e o 94 (pela ml.saida_ligada, pelo avx.saida e o rxsync.saida).
-- Pode rodar de novo: sim. O UPDATE só muda o touch point que ainda não está construído, e nunca liga nenhum.
-- O que é:
--   - geral.painel, avx.saida e rxsync.saida: construido = true, com o texto de agora; ligado fica como está (falso).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.touch_points SET construido = true, mudado_em = now(), mudado_por = 'pr',
       o_que = 'o painel de TV (DEC-219, DEC-296): a página no GitHub Pages lê os totais pelo 84, que entra no banco como o ml_painel'
WHERE nome = 'geral.painel' AND NOT construido;
UPDATE ml.touch_points SET construido = true, mudado_em = now(), mudado_por = 'pr',
       o_que = 'o "pessoa.saiu" de volta à AVX (o "pare" e o "esquecer"; o 94, com a credencial x-ml-chave da AVX, DEC-279, DEC-298)'
WHERE nome = 'avx.saida' AND NOT construido;
UPDATE ml.touch_points SET construido = true, mudado_em = now(), mudado_por = 'pr',
       o_que = 'o "pessoa.saiu" de volta à RXSync (o "pare" e o "esquecer"; o 94, com a credencial x-ml-chave do RXSync, DEC-279, DEC-298)'
WHERE nome = 'rxsync.saida' AND NOT construido;
