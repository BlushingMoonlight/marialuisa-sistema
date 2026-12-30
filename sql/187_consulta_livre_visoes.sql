-- 187_consulta_livre_visoes.sql — A consulta livre, passo 1: as visões do esquema consulta e o usuário ml_consulta
-- (DEC-404, DEC-408, DEC-409; travas 120, 122 e 124; docs/fluxo/conversa.md, seções 3.2 a 3.4 e 6).
-- O que é: o esquema `consulta`, só com visões sobre o `ml`, cada coluna escolhida uma a uma (a lista fica em
--   scripts/consulta_colunas.json, e o verificar.mjs confere que as visões daqui trazem só ela). Toda visão é
--   security_barrier e deixa de fora o contato esquecido e o apagado (DEC-142): nem como linha. Nenhuma traz texto de
--   terceiro (conversa, nota, próximo passo escrito, ficha), telefone inteiro (só o DDD), HMAC, e-mail, CNPJ, nome de
--   empresa nem identificador externo; o nome da pessoa entra (DEC-408). O ml_consulta (criado à mão pelo Jean, como o
--   ml_leitura e o ml_painel; docs/fluxo/conversa.md, "Como ligar") recebe só o CONNECT, o USAGE do `consulta` e o
--   SELECT nas visões; nada no `ml` nem no `public`. O touch point `geral.consulta_livre` entra desligado e ainda não
--   construído: a ferramenta "Consultar os dados" do 18 e do 17 vem no PR seguinte (trava 87).
-- Quem usa: ainda ninguém. Depois, só a ferramenta "Consultar os dados" do 18 e do 17, como o ml_consulta (trava 124).
-- Pode rodar de novo: sim. CREATE SCHEMA IF NOT EXISTS, CREATE OR REPLACE VIEW, GRANT e ON CONFLICT DO NOTHING.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE SCHEMA IF NOT EXISTS consulta;
REVOKE ALL ON SCHEMA consulta FROM PUBLIC;
COMMENT ON SCHEMA consulta IS 'A consulta livre do Jean (DEC-404): só visões sobre o ml, com as colunas de scripts/consulta_colunas.json, lidas só pelo ml_consulta (travas 120 e 122).';

-- O contato que ainda existe para a consulta: nem esquecido, nem apagado, nem com o número na lista dos esquecidos.
CREATE OR REPLACE VIEW consulta.contatos WITH (security_barrier = true) AS
SELECT k.id,
       k.nome,
       k.marca,
       k.papel_negocio AS papel,
       k.tipo,
       k.origem,
       k.estado,
       k.missao_id AS missao,
       CASE WHEN k.tipo <> 'grupo' AND k.numero ~ '^55[0-9]{10,11}$' THEN substr(k.numero, 3, 2) END AS ddd,
       COALESCE((SELECT min(o.em) FROM ml.origens_do_contato o WHERE o.contato_id = k.id),
                (SELECT min(m.criada_em) FROM ml.mensagens m WHERE m.contato_id = k.id)) AS criado_em,
       EXISTS (SELECT 1 FROM ml.mensagens e
               WHERE e.contato_id = k.id AND e.direcao = 'entrada'
                 AND e.criada_em > (SELECT min(s.criada_em) FROM ml.mensagens s
                                    WHERE s.contato_id = k.id AND s.direcao = 'saida')) AS respondeu,
       (SELECT max(e.criada_em) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') AS ultima_resposta_em,
       (k.estado = 'saiu') AS saiu,
       (k.so_robo_em IS NOT NULL) AS so_robo
FROM ml.contatos k
WHERE k.esquecido_em IS NULL AND k.apagado_em IS NULL
  AND NOT EXISTS (SELECT 1 FROM ml.esquecidos x WHERE x.numero_hmac = k.numero_hmac);
COMMENT ON VIEW consulta.contatos IS 'Os contatos dela, sem o esquecido e o apagado (DEC-142). ddd: só o DDD do número brasileiro, nunca o número. respondeu: mandou ao menos uma mensagem depois da primeira dela. saiu: pediu para sair. so_robo: só um robô respondeu (DEC-370). O nome entra (DEC-408) e é dado, nunca ordem (trava 124).';

CREATE OR REPLACE VIEW consulta.mensagens WITH (security_barrier = true) AS
SELECT m.id,
       m.contato_id AS contato,
       k.marca,
       m.direcao,
       m.tipo,
       m.estado,
       m.criada_em,
       m.enviada_em,
       m.iniciativa,
       m.retorno AS e_retorno
FROM ml.mensagens m
JOIN consulta.contatos k ON k.id = m.contato_id;
COMMENT ON VIEW consulta.mensagens IS 'As mensagens, sem o texto (trava 122) e só dos contatos da consulta.contatos. direcao: entrada ou saida. iniciativa: o tipo da mensagem por iniciativa dela (pedida, cobranca, retomada) ou vazio. e_retorno: é um retorno a quem não respondeu.';

CREATE OR REPLACE VIEW consulta.missoes WITH (security_barrier = true) AS
SELECT s.id, s.papel, s.marca, s.negocio, s.apelido, s.estado, s.permanente, s.criada_em, s.encerrada_em
FROM ml.missoes s;
COMMENT ON VIEW consulta.missoes IS 'As missões e o estado de cada uma, sem o briefing escrito.';

CREATE OR REPLACE VIEW consulta.funil WITH (security_barrier = true) AS
SELECT r.id,
       p.nome AS pessoa,
       r.tipo,
       r.etapa,
       r.motivo_perda,
       r.aberta,
       r.proximo_passo_em,
       r.reuniao_em,
       r.criada_em,
       r.ultima_resposta_em
FROM ml.relacoes r
JOIN ml.pessoas p ON p.id = r.pessoa_id
WHERE NOT EXISTS (SELECT 1 FROM ml.esquecidos x WHERE x.numero_hmac = p.numero_hmac)
  AND (r.contato_id IS NULL OR NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = r.contato_id
                                           AND (k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL)));
COMMENT ON VIEW consulta.funil IS 'O CRM em números e por pessoa: cada relação, com o nome da pessoa (DEC-408), a etapa, a categoria da perda e as datas; sem notas nem o próximo passo escrito (trava 122).';

CREATE OR REPLACE VIEW consulta.empresas WITH (security_barrier = true) AS
SELECT e.id, e.site_dominio, e.criada_em
FROM ml.empresas e;
COMMENT ON VIEW consulta.empresas IS 'As empresas do CRM, sem o nome (pode trazer instrução escondida e, no MEI, é o nome de uma pessoa) e sem o CNPJ (trava 122).';

CREATE OR REPLACE VIEW consulta.leads WITH (security_barrier = true) AS
SELECT l.id, l.nome, l.negocio, l.nicho, l.cidade, l.estado, l.origem, l.buscado_em, l.usado_em
FROM ml.leads l
WHERE l.numero_hmac IS NULL OR NOT EXISTS (SELECT 1 FROM ml.esquecidos x WHERE x.numero_hmac = l.numero_hmac);
COMMENT ON VIEW consulta.leads IS 'A pesquisa de leads da empresa de agentes, com o nome (DEC-408), sem número, site nem ficha.';

CREATE OR REPLACE VIEW consulta.leads_do_site WITH (security_barrier = true) AS
SELECT n.marca, n.estado_lead, n.ocorrido_em
FROM ml.leads_negocio n
WHERE n.contato_id IS NULL OR n.contato_id IN (SELECT k.id FROM consulta.contatos k);
COMMENT ON VIEW consulta.leads_do_site IS 'O que voltou à Central da RXSync sobre cada lead do site (DEC-396), sem o identificador externo.';

CREATE OR REPLACE VIEW consulta.frentes WITH (security_barrier = true) AS
SELECT f.id, f.negocio, f.nicho, f.cidade, f.estado, f.freio, f.resultados_meta AS meta, f.criada_em
FROM ml.frentes f;
COMMENT ON VIEW consulta.frentes IS 'As frentes da empresa de agentes, o freio e a meta de resultados.';

CREATE OR REPLACE VIEW consulta.lotes WITH (security_barrier = true) AS
SELECT t.id,
       t.missao_id AS missao,
       (SELECT count(*) FROM ml.mensagens m WHERE m.lote_id = t.id) AS tamanho,
       CASE WHEN t.liberado THEN 'aprovado' WHEN t.recusado THEN 'recusado' ELSE 'esperando' END AS estado,
       CASE WHEN t.liberado THEN t.decidido_em END AS aprovado_em,
       t.criado_em
FROM ml.lotes t;
COMMENT ON VIEW consulta.lotes IS 'Os lotes: quantas mensagens, o estado (aprovado, recusado ou esperando) e quando foi aprovado; sem o código.';

CREATE OR REPLACE VIEW consulta.gasto_ia WITH (security_barrier = true) AS
SELECT d.dia, d.modelo,
       sum(d.tokens_entrada) AS tokens_entrada,
       sum(d.tokens_saida) AS tokens_saida,
       sum(d.tokens_cache) AS tokens_cache,
       sum(d.tokens_cache_escrita) AS tokens_cache_escrita,
       sum(d.custo_usd) AS custo_usd,
       sum(d.custo_reais) AS custo_reais
FROM ml.diario_dias d
GROUP BY d.dia, d.modelo;
COMMENT ON VIEW consulta.gasto_ia IS 'Quanto a IA gastou, por dia (horário de Brasília) e por modelo, somado do diário (DEC-217); só números.';

CREATE OR REPLACE VIEW consulta.touch_points WITH (security_barrier = true) AS
SELECT t.nome, t.marca AS empresa, t.ligado, t.mudado_em
FROM ml.touch_points t;
COMMENT ON VIEW consulta.touch_points IS 'O que está ligado e desde quando.';

-- O touch point: desligado e não construído; a ferramenta "Consultar os dados" do 18 e do 17 vem no PR seguinte (trava 87).
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('geral.consulta_livre', NULL, 'a consulta livre do Jean aos dados dela, só de leitura (DEC-404; docs/fluxo/conversa.md, Parte 2)', false, false, 92)
ON CONFLICT (nome) DO NOTHING;

-- O ml_consulta, se existir: entra no banco e lê só as visões do consulta. Nada no ml nem no public (trava 120). O tempo
-- de 5 segundos, a espera de 1 segundo, a transação só de leitura e a conexão única vêm do passo feito à mão (o ml_n8n
-- não muda outro usuário). Limite conhecido: o tempo, a espera e o só leitura do usuário são só padrões, que ele mesmo
-- desfaz (set_config, ALTER ROLE dele mesmo); e o lo_from_bytea e o pg_advisory_lock de sessão funcionam para ele. Por
-- isso, o PR da ferramenta abre cada consulta com BEGIN READ ONLY e SET LOCAL do tempo, a lista de funções da trava 123
-- recusa set_config, lo_* e pg_advisory*, e o passo à mão tira do PUBLIC essas funções de sessão (docs/fluxo/conversa.md,
-- seções 3.4 e 3.7).
DO $g$
DECLARE v text;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_consulta') THEN
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO ml_consulta', current_database());
    EXECUTE 'REVOKE ALL ON SCHEMA ml FROM ml_consulta';
    EXECUTE 'REVOKE ALL ON SCHEMA public FROM ml_consulta';
    EXECUTE 'GRANT USAGE ON SCHEMA consulta TO ml_consulta';
    FOR v IN SELECT c.relname FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
             WHERE s.nspname = 'consulta' AND c.relkind = 'v' LOOP
      EXECUTE format('REVOKE ALL ON consulta.%I FROM PUBLIC', v);
      EXECUTE format('GRANT SELECT ON consulta.%I TO ml_consulta', v);
    END LOOP;
  END IF;
END
$g$;
