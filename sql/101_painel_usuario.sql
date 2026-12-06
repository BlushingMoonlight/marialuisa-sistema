-- 101_painel_usuario.sql — O usuário próprio do painel de TV, o `ml_painel` (DEC-296; travas 70 e 94; seção "Como ligar"
-- de `docs/fluxo/painel.md`). O papel não nasce aqui: o Jean o cria no terminal do Postgres, com a senha do gerenciador
-- de senhas, nunca no SQL nem no chat. Este arquivo roda de novo os GRANTs do 083 e do 092 e dá o CONNECT no banco: se
-- o `ml_painel` existir, ele entra no banco, usa o esquema `ml` e executa só a porta (`ml.painel_pedido`) e os totais
-- (`ml.totais_do_painel`); nenhuma tabela, sequência nem outra função. Sem o papel, não faz nada.
-- O que é: o CONNECT, o USAGE e o EXECUTE do ml_painel, se ele existir.
-- Quem usa: o 84 (a credencial "Banco da Maria Luísa (painel)", no PR pequeno depois de o Jean criar o papel); o Jean
--   roda o mesmo bloco à mão no passo 1 do "Como ligar", porque o papel nasce depois do Merge.
-- Pode rodar de novo: sim. Só REVOKE e GRANT.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O público não executa função nenhuma do esquema (como no 002); cada usuário recebe só o que usa.
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;

DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_painel') THEN
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO ml_painel', current_database());
    EXECUTE 'GRANT USAGE ON SCHEMA ml TO ml_painel';
    EXECUTE 'GRANT EXECUTE ON FUNCTION ml.painel_pedido(text, text) TO ml_painel';
    EXECUTE 'GRANT EXECUTE ON FUNCTION ml.totais_do_painel() TO ml_painel';
  END IF;
END
$do$;
