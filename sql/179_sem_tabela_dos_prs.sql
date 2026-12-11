-- 179_sem_tabela_dos_prs.sql — Sai a tabela dos PRs que esperavam o ok do Jean (Q-149 → DEC-395).
--
-- O que é: a ml.melhorias_prs (do sql/099, com as colunas do sql/100) guardava os PRs de risco alto da rodada diária,
--   com o "pode" ou o "não" do Jean. A rodada saiu na DEC-382, e as funções que liam e gravavam nela saíram no sql/178
--   (DEC-394). Antes deste arquivo, a busca em sql/, n8n/, scripts/ e testes/ não achou nada que leia ou grave a
--   tabela fora dos SQL antigos já aplicados (o 099, o 100 e o 104) e do 178, que tira as funções deles.
--   Fica o valor ok_do_jean na lista de comandos de ml.ordens_pendentes: tirar o valor é apagar as ordens antigas, e o
--   ok do Jean foi só para a tabela.
-- Quem usa: ninguém (nenhum workflow, script nem função cita a tabela).
-- Pode rodar de novo: sim. DROP TABLE IF EXISTS.
-- Apaga dado: sim, só a tabela ml.melhorias_prs, com o ok do Jean (11/12/2026) e o snapshot da Hostinger do dia.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Sem CASCADE: se algo ainda depender da tabela (uma visão, uma chave), o arquivo falha e nada sai.
DROP TABLE IF EXISTS ml.melhorias_prs;
