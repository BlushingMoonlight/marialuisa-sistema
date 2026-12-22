#!/usr/bin/env bash
# Teste: duas rodadas do 01 ao mesmo tempo pegam um aviso só (DEC-550, trava 167). Precisa de duas conexões; por isso fica fora do
# .sql de mesmo número. Usa o banco que o scripts/testar_banco.sh montou: SQL="psql ..." bash testes/banco/297_duas_rodadas.sh
set -euo pipefail
S="${SQL:?diga o comando do psql em SQL}"; TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
$S -c "DELETE FROM ml.falhas_a_avisar; INSERT INTO ml.falhas_a_avisar (evento, detalhe, criado_em) VALUES ('falha', '90 - API - Receber eventos (Erro) no nó Gravar o evento', now() - interval '3 minutes')"
# A primeira pega e segura a transação aberta; a segunda chega no meio.
$S -At -c "BEGIN" -c "SELECT count(*) FROM ml.falhas_da_rodada()" -c "SELECT pg_sleep(3)" -c "COMMIT" > "$TMP/a" &
sleep 1; b=$($S -At -c "SELECT count(*) FROM ml.falhas_da_rodada()"); wait
c=$($S -At -c "SELECT count(*) FROM ml.falhas_da_rodada()"); a=$(head -1 "$TMP/a"); $S -c "DELETE FROM ml.falhas_a_avisar"
[ "$a$b$c" = 100 ] || { echo "as duas rodadas: $a, $b e depois $c"; exit 1; }
