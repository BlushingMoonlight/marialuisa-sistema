#!/usr/bin/env bash
# O trecho do Compose da cópia do banco (instalacao/copia.compose.yml, DEC-624, DEC-625) num Docker de verdade: a cópia, a prova, a cópia estragada, o
# banco reiniciado, o fim no meio e a volta inteira, com quem saiu e quem foi esquecido depois da cópia. À mão, não roda na CI, quando o copia.sh, o
# trecho ou a imagem mudar. Só mexe no projeto "mcop-casa" do Docker; só dados inventados. Uso: bash testes/copia/docker.sh   (precisa de 2,5 GB livres)
set -euo pipefail
cd "$(dirname "$0")/../.."
P=mcop-casa T=$(mktemp -d) IMAGEM=${IMAGEM:-postgres:16-alpine}
export POSTGRES_USER=dono_inventado POSTGRES_PASSWORD=inventada_sem_valor POSTGRES_DB=n8n_inventado
B=$P-maria-banco-1 C=$P-maria-copia-1 erros=0
dc() { docker compose -p "$P" -f "$T/compose.yml" "$@"; }
fim() { dc down -v --remove-orphans >/dev/null 2>&1 || true; rm -r "${T:?}"; }
trap fim EXIT
[ -z "$(docker ps -aq --filter "label=com.docker.compose.project=$P")" ] || { echo "já existe o projeto $P"; trap - EXIT; exit 1; }
{ cat <<YML
services:
  maria-banco:
    image: postgres:16-alpine
    restart: unless-stopped
    environment:
      POSTGRES_USER: \${POSTGRES_USER:?falta}
      POSTGRES_PASSWORD: \${POSTGRES_PASSWORD:?falta}
      POSTGRES_DB: \${POSTGRES_DB:?falta}
    volumes: ['maria-banco-dados:/var/lib/postgresql/data']
    networks: [maria-interna]
    mem_limit: 768m
    healthcheck:
      test: ['CMD-SHELL', 'pg_isready -h 127.0.0.1 -U "\$\$POSTGRES_USER" -d "\$\$POSTGRES_DB"']
      interval: 5s
      retries: 12
      start_period: 1m
YML
  cat instalacao/copia.compose.yml
  printf 'volumes:\n  maria-banco-dados:\n  maria-copias:\nnetworks:\n  maria-interna:\n    internal: true\n'; } | sed "s#image: postgres:16-alpine#image: $IMAGEM#" > "$T/compose.yml"
ok() { if [ "$1" = 0 ]; then echo "✅ $2"; else echo "❌ $2"; erros=$((erros + 1)); docker logs --tail 15 "$C" 2>&1 | sed 's/^/     /'; fi; }
sql() { local b=$1; shift; docker exec -i "$B" psql -X -qAt -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$b" "$@"; }
dela() { docker exec -i -e PGOPTIONS='-c role=ml_n8n' "$B" psql -X -qAt -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d ml "$@"; }
copia() { docker exec "$C" sh /copia.sh "$@" 2>&1; }
espera() { local i; for i in $(seq 1 90); do if eval "$1"; then return 0; fi; sleep 2; done; return 1; }
avisa() { dela -c "SELECT ml.vigiar_copia(((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '10:00') AT TIME ZONE 'America/Sao_Paulo')" >/dev/null; }
avisos() { dela -c "SELECT count(*) FROM ml.falhas_a_avisar WHERE evento = '$1'"; }

dc up -d --wait maria-banco >/dev/null 2>&1
# O banco dela, como no passo 1.1 e no scripts/testar_banco.sh, e um n8n de mentira.
sql postgres <<SQL
CREATE ROLE ml_n8n LOGIN PASSWORD 'inventada_sem_valor'; CREATE ROLE ml_leitura LOGIN PASSWORD 'inventada_sem_valor'; CREATE ROLE ml_consulta LOGIN NOINHERIT PASSWORD 'inventada_sem_valor';
CREATE DATABASE ml OWNER ml_n8n; REVOKE ALL ON DATABASE ml FROM PUBLIC; GRANT CONNECT ON DATABASE ml TO ml_leitura;
SQL
sql ml <<'SQL'
CREATE SCHEMA ml AUTHORIZATION ml_n8n; REVOKE ALL ON SCHEMA public FROM PUBLIC;
ALTER ROLE ml_n8n IN DATABASE ml SET search_path = ml, public;
ALTER DEFAULT PRIVILEGES FOR ROLE ml_n8n REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION pg_advisory_lock(bigint), lo_create(oid) FROM PUBLIC;
SQL
sql "$POSTGRES_DB" -c "CREATE TABLE workflow_entity (id text); INSERT INTO workflow_entity VALUES ('w1'); CREATE TABLE execution_data (dado text); INSERT INTO execution_data VALUES ('nao-pode-sair')"
for f in sql/[0-9]*.sql; do { echo "SET search_path = ml, public; SET client_min_messages = warning;"; cat "$f"; } | docker exec -i -e PGOPTIONS='-c role=ml_n8n' "$B" psql -X -q -1 -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d ml >/dev/null; done
H=$(printf '%064d' 1); I=$(printf '%064d' 2); J=$(printf '%064d' 3) K=$(printf '%064d' 4) L=$(printf '%064d' 5) M=$(printf '%064d' 6) O=$(printf '%064d' 7) Q=$(printf '%064d' 8) R=$(printf '%064d' 10) S=$(printf '%064d' 11) U=$(printf '%064d' 12)
dela <<SQL >/dev/null
UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
WITH m AS (INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel, papel_negocio, negocio, janela)
  VALUES ('em_andamento', 'Teste da cópia', 'ninguém', 'o Jean', false, 'jean', 'orcamento', NULL, NULL, '{"dias":[1,2,3,4,5,6,7]}') RETURNING id)
INSERT INTO ml.contatos (missao_id, nome, tipo, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
SELECT m.id, x.n, 'pessoa', x.t, x.h, 'site', 'teste', 'legitimo_interesse', 'respondeu' FROM m, (VALUES ('Fulana Inventada', '5547900000001', '$H'), ('Beltrana Inventada', '5547900000002', '$I'), ('Sicrana Inventada', '5547900000003', '$J')) x(n, t, h);
INSERT INTO ml.contatos (missao_id, nome, tipo, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
VALUES (ml.missao_permanente('rxsync'), 'Deltrana Inventada', 'pessoa', '5547900000004', '$K', 'site', 'teste', 'legitimo_interesse', 'respondeu');
UPDATE ml.contatos SET ref_externa = 'CLI-INVENTADA' WHERE numero_hmac = '$K';
-- Duas pessoas no mesmo código: a Ana é esquecida, a Bia fica. O par Q e R, pela RXSync; o par S e U, pelo Jean.
INSERT INTO ml.contatos (missao_id, nome, tipo, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ref_externa)
SELECT ml.missao_permanente('rxsync'), x.n, 'pessoa', x.t, x.h, 'site', 'teste', 'legitimo_interesse', 'respondeu', x.r
FROM (VALUES ('Ana Um', '5547900000011', '$Q', 'clinica-x'), ('Bia Um', '5547900000012', '$R', 'clinica-x'),
             ('Ana Dois', '5547900000013', '$S', 'clinica-y'), ('Bia Dois', '5547900000014', '$U', 'clinica-y')) x(n, t, h, r);
-- Duas pessoas com retorno marcado: a M diz não depois da cópia; a O tinha dito antes e voltou a querer.
INSERT INTO ml.contatos (missao_id, nome, tipo, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, negocio_interesse)
SELECT ml.missao_permanente('rxsync'), 'Emes Inventada', 'pessoa', '5547900000006', '$M', 'site', 'teste', 'legitimo_interesse', 'interessado', 'rxsync'
UNION ALL SELECT ml.missao_permanente('rxsync'), 'Ostrana Inventada', 'pessoa', '5547900000007', '$O', 'site', 'teste', 'legitimo_interesse', 'interessado', 'rxsync';
INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, etapa) SELECT k.pessoa_id, 'venda_rxsync', k.id, 'lead' FROM ml.contatos k
WHERE k.numero_hmac IN ('$M', '$O') AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.contato_id = k.id AND r.tipo = 'venda_rxsync');
INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES ('$O', 'rxsync', now() + interval '3 months');
UPDATE ml.relacoes r SET retornos_parados = false, retorno_em = now() + interval '1 day' FROM ml.contatos k WHERE k.id = r.contato_id AND k.numero_hmac IN ('$M', '$O');
-- A fila do lead novo, por todas as chaves: o telefone nas duas marcas, o contato, o código do negócio, e quem nem contato tem na cópia. A última fica.
INSERT INTO ml.leads_novos (marca, entrada, chave, nome) VALUES
  ('rxsync', 'chat', ml.chave_do_lead('rxsync', '$I'), 'Beltrana'), ('avx', 'formulario', ml.chave_do_lead('avx', '$I'), 'Beltrana'),
  ('rxsync', 'chat', ml.chave_do_lead('rxsync', 'contato:' || (SELECT id FROM ml.contatos WHERE numero_hmac = '$I')), 'Beltrana'),
  ('rxsync', 'cadastro', ml.chave_do_lead('rxsync', 'CLI-INVENTADA'), 'Deltrana'), ('rxsync', 'chat', ml.chave_do_lead('rxsync', '$L'), 'Semcontato'),
  ('rxsync', 'cadastro', ml.chave_do_lead('rxsync', 'CLI-EVENTO'), 'Semcontato'), ('rxsync', 'chat', ml.chave_do_lead('rxsync', '$H'), 'Outra'),
  ('rxsync', 'chat', ml.chave_do_lead('rxsync', '$Q'), 'Ana'), ('rxsync', 'chat', ml.chave_do_lead('rxsync', '$S'), 'Ana'),
  ('rxsync', 'cadastro', ml.chave_do_lead('rxsync', 'clinica-x'), 'Bia'), ('rxsync', 'cadastro', ml.chave_do_lead('rxsync', 'clinica-y'), 'Bia');
INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, corpo, estado)
SELECT 'rxsync', gen_random_uuid(), 'ficha.iniciada', x.h, x.r, x.h, jsonb_build_object('pessoa', jsonb_build_object('nome', x.n)), 'a_trabalhar'
FROM (VALUES ('Ana', '$Q', 'clinica-x'), ('Bia', '$R', 'clinica-x'), ('Ana', '$S', 'clinica-y'), ('Bia', '$U', 'clinica-y')) x(n, h, r);
INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, corpo, estado)
VALUES ('rxsync', gen_random_uuid(), 'ficha.iniciada', '$L', 'CLI-EVENTO', '$L', '{"pessoa": {"nome": "Semcontato"}}', 'a_trabalhar');
INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) SELECT id, numero_hmac, 'entrada', 'Frase inventada de ' || nome, 'texto', 'recebida' FROM ml.contatos;
INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) SELECT id, numero_hmac, 'saida', 'Resposta inventada', 'texto', 'na_fila' FROM ml.contatos WHERE numero_hmac = '$J';
SQL
avisa; [ "$(avisos copia_com_problema)" = 0 ]; ok $? 'hoje, sem o contêiner: nenhum aviso'

# 1) Ligar
antes=$(docker inspect -f '{{.Id}} {{.State.StartedAt}}' "$B")
dc up -d >/dev/null 2>&1
espera 'docker logs "$C" 2>&1 | grep -q "A volta funciona"' && r=0 || r=1; ok $r 'ligou: a primeira cópia sai e é provada sozinha'
docker logs "$C" 2>&1 | sed 's/^/     /'
[ "$antes" = "$(docker inspect -f '{{.Id}} {{.State.StartedAt}}' "$B")" ] && r=0 || r=1; ok $r 'ligar não reinicia o banco'
docker exec "$C" cat /copia.sh | cmp -s - instalacao/copia.sh && r=0 || r=1; ok $r 'o copia.sh chega inteiro, letra por letra'
[ "$(dela -c "SELECT copia_em IS NOT NULL AND falha = '' AND prova_em IS NOT NULL AND prova_falha_em IS NULL AND ml.copia_problema() IS NULL FROM ml.copia_banco")" = t ] && r=0 || r=1; ok $r 'a cópia e a prova ficam anotadas, sem aviso'
[ "$(sql postgres -c "SELECT count(*) FROM pg_database WHERE datname LIKE 'ml\_%'")" = 0 ] && r=0 || r=1; ok $r 'nenhum banco sobra da prova'
[ "$(docker exec "$C" sh -c "stat -c '%a %U' /copias /copias/*.dump /copias/saidas.json" | sort -u | tr '\n' ,)" = '600 root,700 root,' ] && r=0 || r=1; ok $r 'a pasta e os arquivos são só do root'
docker logs "$C" 2>&1 | grep -qi 'Inventad\|inventada_sem_valor' && r=1 || r=0; ok $r 'o log não tem dado nem senha'
docker exec "$C" sh -c 'pg_restore -f - /copias/n8n-*.dump' > "$T/n8n.sql"; grep -q w1 "$T/n8n.sql" && ! grep -q nao-pode-sair "$T/n8n.sql" && r=0 || r=1; ok $r 'o n8n vai sem as execuções'
copia | grep -q 'Em dia' && r=0 || r=1; ok $r 'rodar de novo não copia de novo'

# 2) O banco reinicia; o fim no meio
docker restart "$B" >/dev/null; espera 'copia | grep -q "Em dia"' && r=0 || r=1; ok $r 'o banco reiniciou: o contêiner continua'

# 3) A volta: depois da cópia, uma pessoa pede para sair e outra é esquecida
dela <<SQL >/dev/null
SELECT ml.registrar_saida('$H');
SELECT ml.esquecer(jsonb_build_object('contato_id', id, 'final', '0002', 'nao_responder', false, 'agradecer', false)) FROM ml.contatos WHERE numero_hmac = '$I';
SELECT ml.api_esquecer_pessoa('rxsync', 'CLI-INVENTADA', '$K');
SELECT ml.api_esquecer_pessoa('rxsync', NULL, '$Q');
SELECT ml.esquecer(jsonb_build_object('contato_id', id, 'final', '0013', 'nao_responder', false, 'agradecer', false)) FROM ml.contatos WHERE numero_hmac = '$S';
INSERT INTO ml.esquecidos (numero_hmac) VALUES ('$L');
INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES ('$M', 'rxsync', now() + interval '6 months');
INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES ('$(printf '%064d' 9)', '0009', 'inventado');
SQL
s=$(copia voltar); echo "$s" | sed 's/^/     /'; N=$(echo "$s" | grep -o 'ml_volta_[0-9]*' | head -n 1)
echo "$s" | grep -q 'ATENÇÃO' && r=1 || r=0; ok $r 'as permissões e os ajustes do banco vieram iguais'
[ "$(sql "$N" -c "SELECT (SELECT count(*) FROM ml.contatos WHERE numero_hmac IN ('$I', '$K')) || '|' || (SELECT count(*) FROM ml.mensagens WHERE texto ~ 'Beltrana|Deltrana') || '|' || (SELECT count(*) FROM ml.bloqueios WHERE numero_hmac = '$H') || '|' || (SELECT count(*) FROM ml.nao_responder) || '|' || (SELECT parado FROM ml.estado_geral) || '|' || (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila') || '|' || (SELECT count(*) FROM ml.contatos)")" = '0|0|1|1|true|0|6' ] && r=0 || r=1; ok $r 'na volta: quem foi esquecida pelo Jean e pela RXSync não está, o bloqueio e a lista valem, o parar tudo ligado, a fila vazia'
v=$(sql "$N" -c "SELECT string_agg(nome, ',' ORDER BY nome) || '|' || (SELECT count(*) FROM ml.api_eventos WHERE (corpo IS NOT NULL OR ref_externa IS NOT NULL OR estado = 'a_trabalhar') AND corpo->'pessoa'->>'nome' IS DISTINCT FROM 'Bia') FROM ml.leads_novos WHERE nome <> 'Bia'"); echo "     na fila do lead novo: $v"
[ "$v" = 'Emes,Ostrana,Outra|0' ] && r=0 || r=1; ok $r 'e sai da fila do lead novo e dos eventos, pelo telefone, pelo contato e pelo código, também sem contato na cópia'
v=$(sql "$N" -c "SELECT (SELECT string_agg(nome || ' ' || ref_externa, ',' ORDER BY nome) FROM ml.contatos WHERE nome ~ '^(Ana|Bia)') || '|' || (SELECT string_agg(texto, ',' ORDER BY texto) FROM ml.mensagens WHERE texto ~ '(Ana|Bia) ') || '|' || (SELECT count(*) FROM ml.leads_novos WHERE nome = 'Bia') || '|' || (SELECT count(*) FROM ml.api_eventos WHERE corpo->'pessoa'->>'nome' = 'Bia' AND ref_externa LIKE 'clinica-_' AND telefone_hmac IN ('$R', '$U') AND estado = 'a_trabalhar') || '|' || (SELECT count(*) FROM ml.esquecidos WHERE numero_hmac IN ('$R', '$U'))"); echo "     no mesmo código: $v"
[ "$v" = 'Bia Dois clinica-y,Bia Um clinica-x|Frase inventada de Bia Dois,Frase inventada de Bia Um|2|2|0' ] && r=0 || r=1; ok $r 'a outra pessoa do mesmo código fica inteira: contato, conversa, lead e evento, e fora dos esquecidos'
[ "$(sql "$N" -c "SELECT estado || '|' || ativo FROM ml.contatos WHERE numero_hmac = '$H'")" = 'saiu|false' ] && r=0 || r=1; ok $r 'quem pediu para sair volta como saiu'
[ "$(sql "$N" -c "SELECT string_agg(k.nome || ' ' || r.retornos_parados || ' ' || (r.retorno_em IS NOT NULL), ',' ORDER BY k.nome) FROM ml.relacoes r JOIN ml.contatos k ON k.id = r.contato_id WHERE k.numero_hmac IN ('$M', '$O')")" = 'Emes Inventada true false,Ostrana Inventada false true' ] && r=0 || r=1; ok $r 'quem disse não depois da cópia não recebe retorno; quem tinha voltado a querer, sim'
[ "$(dela -c 'SELECT parado FROM ml.estado_geral')" = f ] && r=0 || r=1; ok $r 'o banco atual não mudou'
perm="SELECT x FROM (SELECT p.oid::regprocedure || COALESCE(p.proacl, acldefault('f', p.proowner))::text || p.proowner::regrole FROM pg_proc p WHERE p.pronamespace = 'ml'::regnamespace OR p.proname IN ('pg_advisory_lock', 'lo_create') UNION ALL SELECT c.oid::regclass || COALESCE(c.relacl, CASE c.relkind WHEN 'S' THEN acldefault('s', c.relowner) ELSE acldefault('r', c.relowner) END)::text || c.relowner::regrole FROM pg_class c WHERE c.relnamespace IN ('ml'::regnamespace) AND c.relkind IN ('r', 'v', 'S', 'i') UNION ALL SELECT tgname || tgrelid::regclass FROM pg_trigger WHERE NOT tgisinternal) t(x) ORDER BY 1"
sql ml -c "$perm" > "$T/a"; sql "$N" -c "$perm" > "$T/b"; diff "$T/a" "$T/b" | head -8 | cut -c1-300 || true; cmp -s "$T/a" "$T/b" && r=0 || r=1; ok $r 'donos, permissões, índices e gatilhos iguais aos de agora'
sleep 1; dela -c "INSERT INTO ml.bloqueios (numero_hmac) VALUES ('$J')"
{ copia usar "$N" || true; } | grep -q 'rode o voltar de novo' && r=0 || r=1; ok $r 'alguém saiu entre o voltar e o usar: a troca recusa'
copia apagar "$N" >/dev/null; sleep 1; N=$(copia voltar | grep -o 'ml_volta_[0-9]*' | head -n 1)
copia usar "$N" | sed 's/^/     /'; [ "$(dela -c "SELECT parado || '|' || (SELECT count(*) FROM ml.bloqueios) FROM ml.estado_geral")" = 'true|2' ] && r=0 || r=1; ok $r 'a troca: o banco ml é o que voltou'
[ "$(docker exec -e PGPASSWORD=inventada_sem_valor "$B" psql -h 127.0.0.1 -U ml_n8n -d ml -XqAt -c 'SELECT count(*) > 0 FROM contatos')" = t ] && r=0 || r=1; ok $r 'o usuário do n8n entra, com o caminho do esquema'
A=$(copia listar | grep -o 'ml_antes_[0-9]*'); sleep 1; dela -c "INSERT INTO ml.bloqueios (numero_hmac) VALUES ('$L')"
{ copia usar "$A" || true; } | grep -q 'rode o voltar de novo' && r=0 || r=1; ok $r 'voltar ao banco de antes, com alguém que saiu depois: recusa'
sql postgres -c 'CREATE DATABASE ml_antes_20261399999999'
[ "$(dela -c 'SELECT ml.copia_problema() IS NULL')" = t ] && r=0 || r=1; ok $r 'um banco com data que não existe no nome não derruba a vigilância'
{ copia usar ml_antes_20261399999999 || true; } | grep -q 'não tem uma data que existe\|não está inteiro' && r=0 || r=1; ok $r 'e não entra no lugar do atual'
copia apagar ml_antes_20261399999999 >/dev/null
sql postgres -c 'CREATE DATABASE ml_antes_20200101000000'
[ "$(dela -c "SELECT ml.copia_problema() LIKE 'sobrou %'")" = t ] && r=0 || r=1; ok $r 'o banco esquecido de uma volta é visto'
copia apagar ml_antes_20200101000000 >/dev/null; copia apagar "$A" >/dev/null; [ "$(sql postgres -c "SELECT count(*) FROM pg_database WHERE datname LIKE 'ml\_%'")" = 0 ] && r=0 || r=1; ok $r 'o banco de antes sai com o apagar'
avisa; [ "$(avisos copia_com_problema)" = 0 ] && r=0 || r=1; ok $r 'depois da volta, a cópia continua em dia'

# 4) A cópia estragada
docker exec "$C" sh -c 'f=$(ls /copias/ml-*.dump); head -c 60000 "$f" > /copias/x && mv /copias/x "$f"; rm /copias/.prova'
docker restart -t 20 "$C" >/dev/null; espera 'docker logs "$C" 2>&1 | grep -q "A PROVA DA VOLTA FALHOU"' && r=0 || r=1; ok $r 'a cópia estragada: a prova falha'
espera '[ "$(sql postgres -c "SELECT count(*) FROM pg_database WHERE datname LIKE '"'ml\\_%'"'")" = 0 ]' && r=0 || r=1; ok $r 'e não deixa banco nenhum para trás'
avisa; avisa; [ "$(avisos copia_com_problema)" = 1 ] && r=0 || r=1; ok $r 'o Jean é avisado uma vez'

# 5) A cópia seguinte, 2 dias depois, conserta; o que passou de 8 dias sai
docker exec "$C" sh -c 'cd /copias; mv ml-*.dump ml-20200101.dump; touch ml-20200102.dump.parcial'
copia | grep -q 'Cópia feita e lida' && r=0 || r=1; ok $r 'a cópia nova sai'
docker exec "$C" sh -c '[ ! -e /copias/ml-20200101.dump ] && [ ! -e /copias/ml-20200102.dump.parcial ]' && r=0 || r=1; ok $r 'a velha e a pela metade saem'
copia provar | grep -q 'A volta funciona' && r=0 || r=1; ok $r 'a prova passa'
avisa; [ "$(avisos copia_em_dia)" = 1 ] && r=0 || r=1; ok $r 'e o Jean sabe que voltou'

# 6) O atraso, com o banco sem deixar copiar
dela -c "UPDATE ml.copia_banco SET copia_em = now() - interval '4 days', falha = 'espaco'" ; avisa
[ "$(avisos copia_com_problema)" = 2 ] && r=0 || r=1; ok $r 'o atraso é avisado'
# 7) O fim no meio não deixa nada pela metade
docker exec "$C" sh -c 'rm /copias/.prova'; docker restart -t 20 "$C" >/dev/null; sleep 4; docker stop -t 30 "$C" >/dev/null; docker start "$C" >/dev/null
espera 'docker exec "$C" grep -q "^boa" /copias/.prova 2>/dev/null' && [ "$(sql postgres -c "SELECT count(*) FROM pg_database WHERE datname LIKE 'ml\_%'")" = 0 ] && r=0 || r=1; ok $r 'parado no meio da prova: a rodada seguinte limpa e prova'
docker stats --no-stream --format '     memória do contêiner: {{.MemUsage}}' "$C"
[ "$erros" = 0 ] && echo 'Tudo certo.' || { echo "$erros erro(s)."; exit 1; }
