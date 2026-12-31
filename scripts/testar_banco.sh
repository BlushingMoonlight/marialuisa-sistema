#!/usr/bin/env bash
# Testa os sql/ num Postgres de teste, nunca no banco de verdade (Action "Testar o banco", DEC-040).
# Monta o banco igual ao passo 1.1 do plano da Fase 2 (o banco ml, o ml_n8n dono, o ml_leitura, o esquema ml), aplica os
# sql/ em ordem como o ml_n8n (cada arquivo numa transação, como o workflow 00), duas vezes (todo arquivo pode
# rodar de novo), e roda os testes de testes/banco/: os de nome leitura_* como o ml_leitura,
# os que terminam em ml_consulta.sql como o ml_consulta (o usuário da consulta
# livre, que o Jean cria no "Como ligar" de docs/fluxo/conversa.md; o CONNECT e o SELECT vêm do sql/187), os outros
# como o ml_n8n.
# No fim, roda a régua (testes/regua/regua.sql, DEC-299, trava 88). Com SO_REGUA=1 (a Action
# "Régua", em todo PR), aplica os sql/ uma vez só e roda só a régua.
# Uso: PGHOST=... PGPORT=... PGUSER=postgres bash scripts/testar_banco.sh   (apaga e recria o banco ml desse Postgres)
set -euo pipefail
export PGOPTIONS="-c client_min_messages=warning"
cd "$(dirname "$0")/.."
SENHA_TESTE="teste_local_sem_valor"   # só do Postgres de teste, que nasce e morre na Action
ADM=(psql -v ON_ERROR_STOP=1 -q -X -U "${PGUSER:-postgres}")

"${ADM[@]}" -d postgres <<SQL
DROP DATABASE IF EXISTS ml;
DROP ROLE IF EXISTS ml_leitura;
DROP ROLE IF EXISTS ml_painel;
DROP ROLE IF EXISTS ml_consulta;
DROP ROLE IF EXISTS ml_n8n;
-- O passo 1.1 do plano (colagens A, B e C), com a senha de teste no lugar do \password.
CREATE ROLE ml_n8n LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD '${SENHA_TESTE}';
CREATE ROLE ml_leitura LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD '${SENHA_TESTE}';
-- O ml_consulta da consulta livre (docs/fluxo/conversa.md, "Como ligar"; trava 120), sem o CONNECT: ele vem do sql/187.
CREATE ROLE ml_consulta LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT CONNECTION LIMIT 1 PASSWORD '${SENHA_TESTE}';
ALTER ROLE ml_consulta SET statement_timeout = '5s';
ALTER ROLE ml_consulta SET lock_timeout = '1s';
ALTER ROLE ml_consulta SET default_transaction_read_only = on;
CREATE DATABASE ml OWNER ml_n8n;
REVOKE ALL ON DATABASE ml FROM PUBLIC;
GRANT CONNECT ON DATABASE ml TO ml_leitura;
SQL
"${ADM[@]}" -d ml <<'SQL'
CREATE SCHEMA ml AUTHORIZATION ml_n8n;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
ALTER ROLE ml_n8n IN DATABASE ml SET search_path = ml, public;
ALTER DEFAULT PRIVILEGES FOR ROLE ml_n8n REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
-- O passo 2 do "Como ligar" da consulta livre (docs/fluxo/conversa.md, seção 3.7): as funções de sessão fora do PUBLIC.
REVOKE EXECUTE ON FUNCTION pg_advisory_lock(bigint), pg_advisory_lock(integer, integer),
  pg_advisory_lock_shared(bigint), pg_advisory_lock_shared(integer, integer),
  pg_try_advisory_lock(bigint), pg_try_advisory_lock(integer, integer),
  pg_try_advisory_lock_shared(bigint), pg_try_advisory_lock_shared(integer, integer),
  lo_create(oid), lo_creat(integer), lo_from_bytea(oid, bytea) FROM PUBLIC;
SQL

COMO_N8N=(env PGPASSWORD="$SENHA_TESTE" psql -v ON_ERROR_STOP=1 -q -X -U ml_n8n -d ml)
COMO_LEITURA=(env PGPASSWORD="$SENHA_TESTE" psql -v ON_ERROR_STOP=1 -q -X -U ml_leitura -d ml)
COMO_CONSULTA=(env PGPASSWORD="$SENHA_TESTE" psql -v ON_ERROR_STOP=1 -q -X -U ml_consulta -d ml)

# Duas vezes, em grupos: o arquivo com "-- Recomeço:" no cabeçalho tira o que os de antes criaram, e nenhum deles roda depois dele (DEC-617).
VEZES=(1 2); [ "${SO_REGUA:-}" = 1 ] && VEZES=(1)
aplicar_grupo() {
  local vez f
  for vez in "${VEZES[@]}"; do for f in "$@"; do
    "${COMO_N8N[@]}" -1 -f "sql/$f"
    [ "$vez" = 1 ] && echo "aplicado: $f" || echo "aplicado de novo: $f"
  done; done
}
GRUPO=()
for f in $(ls sql/ | grep -E '^[0-9]{3}_[a-z0-9_]+\.sql$' | sort); do
  if grep -q '^-- Recomeço:' "sql/$f"; then aplicar_grupo "${GRUPO[@]}"; GRUPO=(); fi
  GRUPO+=("$f")
done
aplicar_grupo "${GRUPO[@]}"

# O dia de hoje não muda o resultado dos testes: em 24, 25 e 31/12 e 1º/01 nada sai por iniciativa dela (DEC-521), e um
# teste de retorno falharia só por rodar nesses dias, ou perto deles. A função de verdade fica guardada com outro nome,
# e o teste 270 a usa.
"${COMO_N8N[@]}" <<'SQL'
ALTER FUNCTION ml.dia_sem_iniciativa(date) RENAME TO dia_sem_iniciativa_de_verdade;
CREATE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT false $$;
-- O mesmo com o fim de semana e o feriado no retorno da venda da RXSync (DEC-603); o teste 343 usa a de verdade.
ALTER FUNCTION ml.hoje_tem_retorno() RENAME TO hoje_tem_retorno_de_verdade;
CREATE FUNCTION ml.hoje_tem_retorno() RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT true $$;
SQL

# O preço de tabela e os fatos são só o que cada marca publicou (DEC-573, DEC-631): os testes rodam com uma publicação inventada de cada uma
# (testes/banco/fatos_publicados.json). O 318 e o 370 conferem sem ela.
"${COMO_N8N[@]}" <<'SQL'
\set fatos `cat testes/banco/fatos_publicados.json`
INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, textos, fatos) VALUES ('avx', 'abc3700', 'Publicação de teste.', '{}', 0,
  :'fatos'::jsonb->'avx_textos', :'fatos'::jsonb->'avx');
INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, fatos) VALUES ('rxsync', 'abc3180', 'Publicação de teste.',
  '{"essencial.mensal": 299, "essencial.parcelado": 269.1, "essencial.avista": 2990, "gestao.mensal": 599, "gestao.parcelado": 539.1, "gestao.avista": 5990, "implantacao": 999}', 0, :'fatos'::jsonb->'rxsync');
SQL

falhas=0
TESTES=$(ls testes/banco/ | grep -E '\.sql$' | sort); [ "${SO_REGUA:-}" = 1 ] && TESTES=""
for t in $TESTES; do
  if [[ "$t" == leitura_* ]]; then quem=("${COMO_LEITURA[@]}")
  elif [[ "$t" == *ml_consulta.sql ]]; then quem=("${COMO_CONSULTA[@]}")
  else quem=("${COMO_N8N[@]}"); fi
  if "${quem[@]}" -f "testes/banco/$t" > /tmp/teste_saida.txt 2>&1; then echo "✅ $t"
  else echo "❌ $t"; sed 's/^/   /' /tmp/teste_saida.txt; falhas=$((falhas + 1)); fi
done
# As duas rodadas ao mesmo tempo (DEC-550): duas conexões, por isso fora dos .sql.
if [ "${SO_REGUA:-}" != 1 ]; then
  if SQL="${COMO_N8N[*]}" bash testes/banco/297_duas_rodadas.sh > /tmp/teste_saida.txt 2>&1; then echo "✅ 297_duas_rodadas.sh"
  else echo "❌ 297_duas_rodadas.sh"; sed 's/^/   /' /tmp/teste_saida.txt; falhas=$((falhas + 1)); fi
fi
if "${COMO_N8N[@]}" -f testes/regua/regua.sql > /tmp/teste_saida.txt 2>&1; then echo "✅ a régua (testes/regua/)"
else echo "❌ a régua (testes/regua/)"; sed 's/^/   /' /tmp/teste_saida.txt; falhas=$((falhas + 1)); fi
[ "$falhas" = 0 ] || { echo "$falhas teste(s) falharam."; exit 1; }
echo "Todos os testes do banco passaram."
