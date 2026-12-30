-- 165_melhorias_so_comentam.sql — Os pedidos de melhoria da Maria ficam só como Issue ou comentário; a rodada diária
-- de PR saiu (DEC-382, seção 3.13 de docs/fluxo/negocios.md).
--
-- O que é: decisão do Jean (11/12/2026). O 85 continua abrindo a Issue (ou comentando a aberta) com o texto do banco,
--   sem dado de terceiro; não lê nem marca PR e não pede ok de PR ao Jean. O que muda aqui é só o texto do touch point
--   geral.melhorias (o que ele liga), para o painel e a "Ler estado" dizerem o que vale; o estado (ligado ou não) fica
--   como o Jean deixou. As funções do ok de PR (ml.prs_que_esperam e as de marcar) ficam sem quem as chame.
-- Quem usa: a "Ler estado" e o painel (o o_que do touch point).
-- Pode rodar de novo: sim. UPDATE só quando o texto é outro.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.touch_points
SET o_que = 'os pedidos de melhoria dela só como Issue ou comentário, sem dado de terceiro; o orquestrador lê (seção 3.13; o 85; DEC-382)',
    mudado_em = now(), mudado_por = 'pr'
WHERE nome = 'geral.melhorias'
  AND o_que IS DISTINCT FROM 'os pedidos de melhoria dela só como Issue ou comentário, sem dado de terceiro; o orquestrador lê (seção 3.13; o 85; DEC-382)';
