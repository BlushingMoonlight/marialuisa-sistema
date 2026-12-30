# A cópia do banco (DEC-624, DEC-625). Roda no contêiner maria-copia, da mesma imagem do maria-banco: o pg_dump é o da versão dele. Chega lá pelo
# trecho do Compose (instalacao/copia.compose.yml, gerado daqui: node scripts/copia_compose.mjs --gravar). O passo a passo: docs/copia-do-banco.md.
#   sh /copia.sh                a tarefa: a lista de quem saiu e, a cada 2 dias, a cópia
#   sh /copia.sh laco           a tarefa de hora em hora, sem parar; é o que o contêiner roda
#   sh /copia.sh listar         as cópias que existem
#   sh /copia.sh provar         põe a última cópia num banco à parte, confere e apaga esse banco
#   sh /copia.sh voltar [AAAAMMDD]   põe a cópia (sem a data, a mais nova) num banco novo, sem tocar no atual
#   sh /copia.sh usar NOME      troca o banco atual pelo que voltou; o atual fica guardado com outro nome
#   sh /copia.sh apagar NOME    apaga o banco que sobrou de uma volta
set -u
umask 077
P=/copias BANCO=ml DONO=ml_n8n LISTA=/copias/saidas.json PROVA=/copias/.prova
export PGCONNECT_TIMEOUT=10
exec 3>&2
# No laço, o erro do Postgres não vai para o log, nem o daqui nem o do banco: ele pode citar uma linha com dado de contato. À mão, aparece.
if [ -n "${CALADO:-}" ]; then exec 2>/dev/null; export PGOPTIONS="-c log_min_messages=fatal"; fi
diz() { echo "$*"; }
erro() { echo "ERRO: $*" >&3; exit 1; }
sql() { b=$1; shift; psql -X -q -A -t -v ON_ERROR_STOP=1 -d "$b" "$@"; }        # como o dono do Postgres
do_dono() { b=$1; shift; PGOPTIONS="${PGOPTIONS:-} -c role=$DONO" psql -X -q -A -t -v ON_ERROR_STOP=1 -d "$b" "$@"; }   # as funções dela, com as permissões do usuário dela
conta() { do_dono "$BANCO" -c "SELECT ml.copia_registrar('$1', '${2:-}')" >/dev/null; }
falhou() { conta falha "$1" 2>/dev/null; erro "$2"; }
existe() { [ "$(sql postgres -c "SELECT 1 FROM pg_database WHERE datname = '$1'")" = 1 ]; }
nome_ok() { echo "$1" | grep -Eq '^ml_(volta|antes)_[0-9]{14}$' || erro "o nome tem de ser ml_volta_ ou ml_antes_ e 14 números"; }
novas() { ls "$P" | grep -E '^ml-[0-9]{8}\.dump$' | sort -r; }
agora() { sql postgres -c "SELECT to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS')"; }

# Precisa sobrar o tamanho dos bancos e mais 2 GB: o disco é o mesmo do banco, e cheio ele para.
folga() { [ "$(df -Pk "$P" | awk 'NR == 2 {print $4}')" -gt $(($1 + 2097152)) ]; }   # KB que vão ser usados
# As permissões e os ajustes do próprio banco: ficam fora do arquivo da cópia.
do_banco() {
  sql postgres -c "SELECT COALESCE((SELECT string_agg(a::text, ' ' ORDER BY a::text) FROM unnest(d.datacl) a), '') || ' ' || COALESCE((SELECT string_agg(s.setrole::text || ':' || array_to_string(s.setconfig, ','), ' ' ORDER BY s.setrole) FROM pg_db_role_setting s WHERE s.setdatabase = d.oid), '') FROM pg_database d WHERE d.datname = '$1'"
}

lista() { do_dono "$BANCO" -c "SELECT ml.copia_saidas()" > "$LISTA.parcial" && [ -s "$LISTA.parcial" ] && mv "$LISTA.parcial" "$LISTA"; }

# Uma cópia: o arquivo só ganha o nome de cópia depois de terminar e de ser lido inteiro.
copiar() { # banco, arquivo, opções do pg_dump
  b=$1 f=$2; shift 2
  nice -n 10 pg_dump -Fc -d "$b" -f "$f.parcial" "$@" && pg_restore -f /dev/null "$f.parcial" && sync "$f.parcial" && mv "$f.parcial" "$f" && return 0
  rm -f "${f:?}.parcial"; return 1
}

tarefa() {
  dias=$(sql postgres -c "SELECT to_char(d, 'YYYYMMDD') || ' ' || to_char(d - 1, 'YYYYMMDD') || ' ' || to_char(d - 8, 'YYYYMMDD') FROM (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS d) x") || erro "o banco não respondeu"
  hoje=${dias%% *} velha=${dias##* } ontem=${dias#* }; ontem=${ontem%% *}
  # O prazo de guarda vale mesmo quando a cópia nova falha.
  rm -f /copias/*.parcial
  for f in $(ls "$P" | grep -E '^(ml|n8n)-[0-9]{8}\.dump$'); do
    d=${f#*-}; [ "${d%.dump}" -gt "$velha" ] || rm -f "/copias/${f:?}"
  done
  conta sinal || erro "o banco $BANCO não respondeu"
  lista || falhou lista "a lista de quem saiu não foi gravada"
  ultima=$(novas | head -n 1); ultima=${ultima#ml-}; ultima=${ultima%.dump}
  if [ "${ultima:-0}" -ge "$ontem" ]; then diz "Em dia: a última cópia é de $ultima."; return 0; fi
  tamanho=$(sql postgres -c "SELECT ((pg_database_size('$BANCO') + pg_database_size('$BANCO_N8N')) / 1024)::bigint") || falhou copia_n8n "o banco do n8n não foi achado"
  folga "$tamanho" || falhou espaco "falta espaço no servidor"
  # As execuções do n8n ficam fora; e a foto que espera a resposta, que nunca volta numa restauração, também.
  copiar "$BANCO_N8N" "$P/n8n-$hoje.dump" --exclude-table-data='public.execution*' || falhou copia_n8n "a cópia do banco do n8n não terminou"
  copiar "$BANCO" "$P/ml-$hoje.dump" --no-unlogged-table-data || falhou copia_ml "a cópia do banco não terminou"
  conta boa || erro "a cópia foi feita, mas não ficou anotada"
  diz "Cópia feita e lida: ml-$hoje.dump e n8n-$hoje.dump. Guardadas: $(novas | grep -c .)."
}

# A prova usa um banco de volta com esta marca: interrompida de vez, a rodada seguinte apaga o que sobrou. O de uma volta de verdade não a tem.
MARCA='prova da copia'
tira_provas() {
  for b in $(sql postgres -c "SELECT datname FROM pg_database WHERE datname ~ '^ml_volta_[0-9]{14}$' AND shobj_description(oid, 'pg_database') = '$MARCA'"); do
    sql postgres -c "DROP DATABASE $b WITH (FORCE)"
  done
}
provar() {
  de_prova=1; tira_provas; trap tira_provas EXIT; trap 'exit 1' INT TERM
  voltar ""
  arquivo=$f
  tira_provas && ! existe "$NOVO" || erro "a volta funciona, mas o banco da prova não saiu: $NOVO"
  conta prova_boa || erro "a volta funciona, mas a prova não ficou anotada"
  echo "boa $arquivo" > "$PROVA"
  diz "A volta funciona. O banco da prova já foi apagado."
}

# O laço do contêiner: espera o banco, roda a tarefa, prova cada cópia nova uma vez e dorme 1 hora. O fim do contêiner chega a todos, para nada
# ficar pela metade.
laco() {
  export CALADO=1
  trap 'trap "" TERM INT; kill -TERM -1 2>/dev/null; wait; sleep 1; exit 0' TERM INT
  espera() { "$@" & wait $!; }
  chmod 700 "$P"
  while :; do
    ate=0
    until espera pg_isready -q; do [ $((ate % 60)) -ne 0 ] || diz "O banco não responde; tento de novo a cada 10 segundos."; ate=$((ate + 1)); espera sleep 10; done
    diz "$(TZ=UTC+3 date '+%d/%m %H:%M')"
    espera sh "$0" tarefa
    nova=$(novas | head -n 1)
    if [ -n "$nova" ] && ! grep -Eq "^(boa|falhou) $nova$" "$PROVA" 2>/dev/null; then
      espera sh "$0" provar; r=$?   # 75: alguém está usando o copia.sh à mão; a prova fica para a rodada seguinte
      case $r in
        0 | 75) ;;
        *) diz "A PROVA DA VOLTA FALHOU com $nova."; conta prova_falha 2>/dev/null && echo "falhou $nova" > "$PROVA" ;;
      esac
    fi
    espera sleep 3600
  done
}

contas="SELECT 'contatos ' || (SELECT count(*) FROM ml.contatos) || ', mensagens ' || (SELECT count(*) FROM ml.mensagens) || ', saídas ' || (SELECT count(*) FROM ml.bloqueios) || ', tabelas ' || (SELECT count(*) FROM pg_tables WHERE schemaname = 'ml')"
voltar() { # deixa o nome do banco novo em $NOVO
  if [ -n "${1:-}" ]; then f=ml-$1.dump; else f=$(novas | head -n 1); fi
  [ -n "$f" ] && [ -f "$P/$f" ] || erro "essa cópia não existe; veja com: sh $0 listar"
  lista 2>/dev/null || diz "O banco atual não respondeu: vale a lista de quem saiu guardada, de até 1 hora antes."
  [ -s "$LISTA" ] || erro "falta a lista de quem saiu ($LISTA)"
  if existe "$BANCO"; then tamanho=$(sql postgres -c "SELECT (pg_database_size('$BANCO') / 1024)::bigint"); else tamanho=$(($(wc -c < "$P/$f") / 1024 * 10)); fi
  folga "$tamanho" || erro "falta espaço no servidor para a volta; nada mudou"
  NOVO=ml_volta_$(agora) || erro "o banco não respondeu"
  sql postgres -c "CREATE DATABASE $NOVO OWNER $DONO TEMPLATE template0" || erro "não deu para criar o banco da volta"
  [ -z "${de_prova:-}" ] || sql postgres -c "COMMENT ON DATABASE $NOVO IS '$MARCA'" || erro "o banco da prova não foi marcado: $NOVO"
  # O que é do próprio banco, como na instalação (docs/fase2/plano.md, passo 1.1).
  if sql postgres -c "REVOKE ALL ON DATABASE $NOVO FROM PUBLIC; GRANT CONNECT ON DATABASE $NOVO TO ml_leitura, ml_consulta; ALTER ROLE $DONO IN DATABASE $NOVO SET search_path = ml, public;" &&
     pg_restore --exit-on-error -d "$NOVO" "$P/$f" && feito=$(do_dono "$NOVO" <<SQL
\\set saidas \`cat $LISTA\`
BEGIN;
SELECT 'quem saiu depois dela, ' || (r->>'saidas') || '; esquecidos que saíram de novo, ' || (r->>'esquecidos') || '; mensagens da fila descartadas, ' || (r->>'fila')
  FROM ml.copia_voltar(:'saidas'::jsonb, to_timestamp($(stat -c %Y "$P/$f"))) r;
COMMIT;
SQL
  ) && [ "$(sql "$NOVO" -c "SELECT count(*) FROM ml.estado_geral WHERE parado")" = 1 ]; then
    diz "Voltou: $f, no banco $NOVO, com o parar tudo ligado."
    diz "Refeito: $feito."
    diz "Na cópia: $(sql "$NOVO" -c "$contas")."
    diz "Agora:    $(sql "$BANCO" -c "$contas" 2>/dev/null || echo 'o banco atual não respondeu')."
    if existe "$BANCO" && [ "$(do_banco "$BANCO")" != "$(do_banco "$NOVO")" ]; then
      diz "ATENÇÃO: o banco atual tem uma permissão ou um ajuste a mais, que não veio. Confira antes do usar."; diz "Atual: $(do_banco "$BANCO")"; diz "Volta: $(do_banco "$NOVO")"
    fi
  else
    sql postgres -c "DROP DATABASE $NOVO WITH (FORCE)"; erro "a cópia não voltou; o banco atual não mudou"
  fi
}

# Interrompida no meio, a troca nunca deixa o banco fechado: reabre o que estiver valendo.
reabre() {
  for b in "$BANCO" "${antes:-}"; do [ -z "$b" ] || sql postgres -c "ALTER DATABASE $b ALLOW_CONNECTIONS true" >/dev/null 2>&1; done
}
usar() {
  nome_ok "${1:-}"; existe "$1" || erro "o banco $1 não existe"
  [ "$(sql "$1" -c "SELECT count(*) FROM ml.copia_banco")" = 1 ] || erro "o banco $1 não está inteiro"
  # Quem saiu ou foi esquecido depois do banco pedido não pode se perder na troca.
  quando=$(sql postgres -c "SELECT to_timestamp('$(echo "$1" | sed 's/.*_//')', 'YYYYMMDDHH24MISS')::timestamp AT TIME ZONE 'UTC'") && [ -n "$quando" ] || erro "o nome $1 não tem uma data que existe"
  if existe "$BANCO"; then
    m=$(sql "$BANCO" -c "SELECT COALESCE(GREATEST((SELECT max(quando) FROM ml.bloqueios), (SELECT max(em) FROM ml.esquecidos), (SELECT max(incluido_em) FROM ml.nao_responder)) >= '$quando'::timestamptz, false)" 2>/dev/null) || diz "O banco atual não respondeu: não deu para conferir quem saiu depois."
    [ "$m" != t ] || erro "alguém pediu para sair ou foi esquecido depois do $1: rode o voltar de novo e use o banco novo"
  fi
  antes=ml_antes_$(agora)
  # Fechado para conexão nova, o n8n não entra no meio da troca; a troca dos dois nomes é uma coisa só.
  existe "$BANCO" && troca="ALTER DATABASE $BANCO RENAME TO $antes;" || { troca=; antes=; }
  trap reabre EXIT; trap 'exit 1' INT TERM; trap '' HUP
  [ -z "$antes" ] || sql postgres -c "ALTER DATABASE $BANCO ALLOW_CONNECTIONS false" || erro "não deu para fechar o banco atual"
  if sql postgres -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname IN ('$BANCO', '$1')" >/dev/null && sleep 1 &&
     sql postgres -c "BEGIN; $troca ALTER DATABASE $1 RENAME TO $BANCO; COMMIT;"; then
    reabre
    diz "Pronto: a Maria usa a cópia que voltou.${antes:+ O banco de antes ficou guardado como $antes.}"
  else
    erro "a troca não aconteceu; o banco atual continua valendo; pode rodar de novo"
  fi
}

apagar() { nome_ok "${1:-}"; existe "$1" || erro "o banco $1 não existe"; sql postgres -c "DROP DATABASE $1 WITH (FORCE)" && diz "Apagado: $1."; }

listar() {
  ls -lh "$P" | grep -E '\.dump$' || diz "Nenhuma cópia ainda."
  diz "Prova da volta: $(cat "$PROVA" 2>/dev/null || echo 'ainda não')."
  sobras=$(sql postgres -c "SELECT datname FROM pg_database WHERE datname ~ '^ml_(antes|volta)_' ORDER BY 1")
  [ -z "$sobras" ] || diz "Bancos que sobraram de uma volta:" $sobras
}

# Sem o volume, a cópia sumiria no próximo Deploy.
grep -q " $P " /proc/mounts || erro "o volume das cópias não está ligado"
[ "${1:-}" != laco ] || laco
exec 9> "$P/.trava"; flock -n 9 || { echo "Já tem uma cópia ou uma volta rodando; espere terminar." >&3; exit 75; }
case ${1:-tarefa} in
  tarefa) tarefa ;;
  listar) listar ;;
  provar) provar ;;
  voltar) voltar "${2:-}" && diz "O banco atual não mudou. Para usar o que voltou: sh $0 usar $NOVO" ;;
  usar) usar "${2:-}" ;;
  apagar) apagar "${2:-}" ;;
  *) erro "não conheço \"$1\"" ;;
esac
